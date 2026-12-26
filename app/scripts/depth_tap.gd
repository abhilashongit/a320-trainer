extends CompositorEffect
## Writes how far away the nearest solid thing is, for every part of the main picture, into a small texture that
## other drawing can read (sharp_screens.gd).

# (with smoothed edges the renderer keeps several depths for each point: the first of them is read)
const CODE := """
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 0) uniform DEPTH_KIND depth;
layout(r32f, set = 0, binding = 1) uniform restrict writeonly image2D distance_out;
layout(push_constant, std430) uniform Params { vec4 turn; ivec2 size; ivec2 pad; } p;
void main() {
	ivec2 at = ivec2(gl_GlobalInvocationID.xy);
	if (at.x >= p.size.x || at.y >= p.size.y) return;
	vec2 uv = (vec2(at) + 0.5) / vec2(p.size);
	float d = texelFetch(depth, ivec2(uv * vec2(textureSize(depth SIZE_LOD))), FETCH).r;
	float z = (p.turn.x * d + p.turn.y) / (p.turn.z * d + p.turn.w);
	imageStore(distance_out, at, vec4(-z));
}
"""

var texture: Texture2DRD
var wanted := Vector2i(1440, 900)
var ready := false
var _rd: RenderingDevice
var _shaders: Array[RID] = []     # plain depth, then the smoothed kind
var _pipelines: Array[RID] = []
var _sampler := RID()
var _target := RID()
var _size := Vector2i.ZERO
var _retired: Array = []      # [texture, frames left]: an old texture lives on until nothing draws with it


func _init() -> void:
	effect_callback_type = CompositorEffect.EFFECT_CALLBACK_TYPE_POST_OPAQUE
	access_resolved_depth = true
	_rd = RenderingServer.get_rendering_device()
	RenderingServer.call_on_render_thread(_build)


func _build() -> void:
	for kind: Array in [["sampler2D", ", 0", "0"], ["sampler2DMS", "", "0"]]:
		var source := RDShaderSource.new()
		source.language = RenderingDevice.SHADER_LANGUAGE_GLSL
		source.source_compute = "#version 450" + CODE.replace("DEPTH_KIND", kind[0]).replace(" SIZE_LOD", kind[1]).replace("FETCH", kind[2])
		var spirv := _rd.shader_compile_spirv_from_source(source)
		if spirv.compile_error_compute != "":
			push_error(spirv.compile_error_compute)
			return
		_shaders.append(_rd.shader_create_from_spirv(spirv))
		_pipelines.append(_rd.compute_pipeline_create(_shaders.back()))
	_sampler = _rd.sampler_create(RDSamplerState.new())


func _resize(size: Vector2i) -> void:
	var format := RDTextureFormat.new()
	format.format = RenderingDevice.DATA_FORMAT_R32_SFLOAT
	format.width = size.x
	format.height = size.y
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	if _target.is_valid():
		_retired.append([_target, 6])
	_target = _rd.texture_create(format, RDTextureView.new(), [])
	_size = size
	texture.texture_rd_rid = _target


func _render_callback(_type: int, render_data: RenderData) -> void:
	if _pipelines.size() < 2:
		return
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	if buffers == null or buffers.get_internal_size().x < 1:
		return
	for i in range(_retired.size() - 1, -1, -1):
		_retired[i][1] -= 1
		if _retired[i][1] <= 0:
			_rd.free_rid(_retired[i][0])
			_retired.remove_at(i)
	if wanted != _size:
		_resize(wanted)
	# from a depth value back to a distance in front of the eye
	var scene := render_data.get_render_scene_data()
	var back := scene.get_cam_projection().inverse()    # as the renderer uses it, depth running backwards
	var push := PackedFloat32Array([back.z.z, back.w.z, back.z.w, back.w.w]).to_byte_array()
	push.append_array(PackedInt32Array([_size.x, _size.y, 0, 0]).to_byte_array())
	var depth := RDUniform.new()
	depth.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	depth.binding = 0
	depth.add_id(_sampler)
	var kind := 0 if buffers.get_msaa_3d() == RenderingServer.VIEWPORT_MSAA_DISABLED else 1
	depth.add_id(buffers.get_depth_layer(0, kind == 1))
	var target := RDUniform.new()
	target.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	target.binding = 1
	target.add_id(_target)
	var set := UniformSetCacheRD.get_cache(_shaders[kind], 0, [depth, target])
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipelines[kind])
	_rd.compute_list_bind_uniform_set(list, set, 0)
	_rd.compute_list_set_push_constant(list, push, push.size())
	_rd.compute_list_dispatch(list, (_size.x + 7) / 8, (_size.y + 7) / 8, 1)
	_rd.compute_list_end()
	ready = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null:
		if texture != null:
			texture.texture_rd_rid = RID()
		for rid: RID in _retired.map(func(e: Array) -> RID: return e[0]) + [_target, _sampler] + _shaders:
			if rid.is_valid():
				_rd.free_rid(rid)
