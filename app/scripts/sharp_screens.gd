extends CanvasLayer
## Sharp displays. The cockpit is drawn smaller than the window and stretched back (upscale.gd), which broke up the
## small lettering on the screens. Here the screens alone are drawn once more at the window's full resolution and laid
## over that picture. They are the same surfaces with the same materials, lights and tone curve. What stands in front
## of a screen (a side stick, a lever, a bezel) is taken from the depth of the main picture, so it stays in front.

const LAYER := 1 << 9                  # a render layer of its own for the second drawing
const DepthTap := preload("res://scripts/depth_tap.gd")

var _main: Camera3D
var _world: Environment
var _environment: Environment
var _view := SubViewport.new()
var _camera := Camera3D.new()
var _picture := TextureRect.new()
var _tap: CompositorEffect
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
	for material in _materials:
		material.set_shader_parameter("front", front)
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
	var blend := CanvasItemMaterial.new()
	blend.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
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
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	_picture.visible = on and _wait <= 0


func _fit() -> void:
	var size := get_window().size
	if size.x < 16 or size.y < 16:
		return
	_view.size = size
	_picture.size = get_viewport().get_visible_rect().size
	# the depth is only needed about as finely as the main picture is drawn
	_tap.wanted = Vector2i(size.x / 2, size.y / 2)


func _process(_delta: float) -> void:
	if not active:
		return
	_camera.global_transform = _main.global_transform
	_camera.fov = _main.fov
	_camera.near = _main.near
	_camera.far = _main.far
	_camera.keep_aspect = _main.keep_aspect
	for property: String in ["tonemap_exposure", "ambient_light_energy", "adjustment_enabled", "adjustment_contrast",
			"fog_enabled", "fog_light_color", "fog_density"]:
		_environment.set(property, _world.get(property))
	if _wait > 0 and _tap.ready:
		_wait -= 1
		if _wait == 0:
			_picture.visible = true
