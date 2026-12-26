extends CanvasLayer
## Sharp displays. The cockpit is drawn smaller than the window and stretched back (upscale.gd), which broke up the
## small lettering on the screens. Here the screens alone are drawn once more at the window's full resolution and laid
## over that picture. They are the same surfaces with the same materials, lights and tone curve. What stands in front
## of a screen (a side stick, a lever, a bezel) is found while the two are laid together, by comparing the depth of
## both pictures of this very frame. Along such an edge the main picture alone shows, so the edge is the same as every
## other edge in the cockpit and holds still when the head moves.

const LAYER := 1 << 9                  # a render layer of its own for the second drawing
const DepthTap := preload("res://scripts/depth_tap.gd")

const EDGES := """
shader_type canvas_item;
render_mode blend_premul_alpha, unshaded;

uniform sampler2D front : filter_nearest, repeat_disable;   // main picture: distance to the nearest thing
uniform sampler2D own : filter_nearest, repeat_disable;     // the screens alone: their distance
uniform float drawn = 0.6;                                  // the size the main picture is drawn at, of the window's

float nearness(vec2 uv) {
	return 1.0 / max(textureLod(own, uv, 0.0).r, 0.001);
}

void fragment() {
	vec4 colour = texture(TEXTURE, UV);
	if (colour.a <= 0.0) {
		discard;
	}
	// A screen is flat, so one over its distance changes evenly across the picture. Of the two neighbours in each
	// direction the closer in value is used, so that the screen's own rim does not count.
	vec2 px = 1.0 / vec2(textureSize(own, 0));
	float here = nearness(UV);
	float left = here - nearness(UV - vec2(px.x, 0.0));
	float right = nearness(UV + vec2(px.x, 0.0)) - here;
	float up = here - nearness(UV - vec2(0.0, px.y));
	float down = nearness(UV + vec2(0.0, px.y)) - here;
	vec2 slope = vec2(abs(left) < abs(right) ? left : right, abs(up) < abs(down) ? up : down) / px;

	vec2 size = floor(vec2(textureSize(front, 0)) * drawn);    // the main picture in its own texels
	float texel_step = dot(abs(slope), 1.0 / size) / (here * here);
	float slack = 0.0008 + 0.6 * texel_step;
	int close = 0;
	int wide = 0;
	for (int ring = 0; ring <= 2; ring++) {
		for (int y = -1; y <= 1; y++) {
			for (int x = -1; x <= 1; x++) {
				vec2 at = (floor(UV * size + vec2(float(x), float(y)) * float(ring) * 1.5) + 0.5) / size;
				float expected = 1.0 / max(here + dot(slope, at - UV), 0.001);
				if (textureLod(front, at, 0.0).r < expected - slack) {
					if (ring < 2) {
						close++;
					} else {
						wide++;
					}
				}
			}
		}
	}
	COLOR = colour * (close > 0 ? 0.0 : 1.0 - clamp(float(wide) / 3.0, 0.0, 1.0));
}
"""

var _main: Camera3D
var _world: Environment
var _environment: Environment
var _view := SubViewport.new()
var _camera := Camera3D.new()
var _picture := TextureRect.new()
var _tap: CompositorEffect        # depth of the main picture
var _own: CompositorEffect        # depth of the screens alone
var _materials: Array[ShaderMaterial] = []
var _wait := 4                          # frames until the first depth picture is there
var active := true


## `places` are [name, mesh] for every drawn screen; `environment` is the cockpit's own.
func setup(eye: Camera3D, environment: Environment, places: Array) -> void:
	# without a rendering device (headless runs) there is no depth to read: the screens stay as they were
	if RenderingServer.get_rendering_device() == null:
		active = false
		return
	_main = eye
	_world = environment
	layer = -1                          # over the cockpit, under every label and panel
	process_priority = 1000             # after the head has moved
	var done := {}
	for place: Array in places:
		var mi: MeshInstance3D = place[1]
		if done.has(mi):
			continue
		done[mi] = true
		for i in mi.mesh.get_surface_count():
			var material := mi.get_surface_override_material(i) as ShaderMaterial
			if material == null:
				continue
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays((mi.mesh as ArrayMesh).surface_get_primitive_type(i), mi.mesh.surface_get_arrays(i))
			mesh.surface_set_material(0, material)
			var copy := MeshInstance3D.new()
			copy.name = "Sharp"
			copy.mesh = mesh
			copy.layers = LAYER
			copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			copy.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			mi.add_child(copy)
			_materials.append(material)
	if _materials.is_empty():
		active = false
		return
	_main.cull_mask &= ~LAYER
	# For the daylight and the reflections on the glass, the sun and the reflection probe are shared with this layer. The
	# cockpit lamps are left out: their shine on the dark glass is next to nothing and cost a quarter of the frame rate.
	for node: Node in get_tree().root.find_children("*", "VisualInstance3D", true, false):
		if node is DirectionalLight3D or node is ReflectionProbe:
			(node as VisualInstance3D).layers |= LAYER
	var front := Texture2DRD.new()
	_tap = DepthTap.new()
	_tap.texture = front
	var compositor := Compositor.new()
	var effects: Array[CompositorEffect] = [_tap]
	compositor.compositor_effects = effects
	_main.compositor = compositor
	var mine := Texture2DRD.new()
	_own = DepthTap.new()
	_own.texture = mine
	var second := Compositor.new()
	var second_effects: Array[CompositorEffect] = [_own]
	second.compositor_effects = second_effects
	_camera.compositor = second
	_environment = environment.duplicate()
	_environment.ssao_enabled = false
	_environment.ssil_enabled = false
	_environment.ssr_enabled = false
	_environment.glow_enabled = false
	_view.transparent_bg = true
	_view.positional_shadow_atlas_size = 0
	_view.msaa_3d = Viewport.MSAA_2X     # smooth edges where a screen meets its frame
	_view.texture_mipmap_bias = -0.35
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_view)
	_camera.cull_mask = LAYER
	_camera.environment = _environment
	_view.add_child(_camera)
	_camera.current = true
	var shader := Shader.new()
	shader.code = EDGES
	var blend := ShaderMaterial.new()
	blend.shader = shader
	blend.set_shader_parameter("front", front)
	blend.set_shader_parameter("own", mine)
	_picture.material = blend
	_picture.texture = _view.get_texture()
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_picture.visible = false
	add_child(_picture)
	_fit()
	get_window().size_changed.connect(_fit)
	_process(0.0)


## The second drawing of the screens can be switched off; the screens then show in the main picture alone.
func enable(on: bool) -> void:
	if _materials.is_empty():
		return
	active = on
	_tap.enabled = on
	_own.enabled = on
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	_picture.visible = on and _wait <= 0


func _fit() -> void:
	var size := get_window().size
	if size.x < 16 or size.y < 16:
		return
	_view.size = size
	_picture.size = get_viewport().get_visible_rect().size
	# both depth pictures keep the window's size: resizing them when the drawing size changes cost a frame
	_tap.wanted = size
	_own.wanted = size


func _process(_delta: float) -> void:
	if not active:
		return
	_camera.global_transform = _main.global_transform
	_camera.fov = _main.fov
	_camera.near = _main.near
	_camera.far = _main.far
	_camera.keep_aspect = _main.keep_aspect
	(_picture.material as ShaderMaterial).set_shader_parameter("drawn", get_viewport().scaling_3d_scale)
	for property: String in ["tonemap_exposure", "ambient_light_energy", "adjustment_enabled", "adjustment_contrast",
			"fog_enabled", "fog_light_color", "fog_density"]:
		_environment.set(property, _world.get(property))
	if _wait > 0 and _tap.ready and _own.ready:
		_wait -= 1
		if _wait == 0:
			_picture.visible = true
