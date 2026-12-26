extends SceneTree
## Turns the airport made by build_airport.py into files the trainer loads directly: meshes with a chain of simpler
## versions for greater distances, and compressed textures. Run once, with a window:
##   Godot --path app -s build_airport.gd -- <folder made by the Python step> <output folder>

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var from := a[0]
	var to := a[1]
	DirAccess.make_dir_recursive_absolute(to)
	if a.size() < 3 or a[2] != "textures":
		meshes(from, to)
	if a.size() < 3 or a[2] != "meshes":
		textures(from, to)
	quit()


func meshes(from: String, to: String) -> void:
	var f := FileAccess.open(from + "/airport.bin", FileAccess.READ)
	f.get_32()
	var head: Array = JSON.parse_string(f.get_buffer(f.get_32()).get_string_from_utf8())
	var data := f.get_buffer(f.get_length() - f.get_position())
	for h: Dictionary in head:
		var nv := int(h["nv"])
		var cut := func(key: String, size: int) -> PackedByteArray: return data.slice(int(h[key]), int(h[key]) + size)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = (cut.call("p", nv * 12) as PackedByteArray).to_vector3_array()
		arrays[Mesh.ARRAY_NORMAL] = (cut.call("n", nv * 12) as PackedByteArray).to_vector3_array()
		arrays[Mesh.ARRAY_TEX_UV] = (cut.call("u", nv * 8) as PackedByteArray).to_vector2_array()
		arrays[Mesh.ARRAY_TEX_UV2] = (cut.call("v", nv * 8) as PackedByteArray).to_vector2_array()
		var c: PackedByteArray = cut.call("c", nv * 4)
		var colours := PackedColorArray()
		colours.resize(nv)
		for i in nv:
			colours[i] = Color8(c[i * 4], c[i * 4 + 1], c[i * 4 + 2], c[i * 4 + 3])
		arrays[Mesh.ARRAY_COLOR] = colours
		arrays[Mesh.ARRAY_CUSTOM0] = cut.call("c0", nv * 4)
		arrays[Mesh.ARRAY_CUSTOM1] = cut.call("c1", nv * 4)
		arrays[Mesh.ARRAY_INDEX] = (cut.call("i", int(h["ni"]) * 4) as PackedByteArray).to_int32_array()
		var im := ImporterMesh.new()
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
		im.generate_lods(20.0, 60.0, [])
		var lods := im.get_surface_lod_count(0)
		var last := im.get_surface_lod_indices(0, lods - 1).size() / 3 if lods > 0 else 0
		var mesh := im.get_mesh()
		mesh.resource_name = h["name"]
		print("%s: %d triangles, %d simpler versions, the last with %d, saved: %d" % [h["name"], int(h["ni"]) / 3, lods, last,
				ResourceSaver.save(mesh, to + "/" + h["name"] + ".res", ResourceSaver.FLAG_COMPRESS)])


func picture(path: String, srgb: bool, mode := Image.COMPRESS_BPTC) -> Image:
	var im := Image.load_from_file(path)
	im.convert(Image.FORMAT_RGBA8)
	if path.get_file().begins_with("s") and path.get_file()[1].is_valid_int():
		im.resize(1024, 1024, Image.INTERPOLATE_LANCZOS)
	im.generate_mipmaps()
	if mode >= 0:
		im.compress(mode, Image.COMPRESS_SOURCE_SRGB if srgb else Image.COMPRESS_SOURCE_GENERIC)
	return im


func textures(from: String, to: String) -> void:
	for t: Array in [["apron_a", false], ["apron_b", false], ["ground_a", false], ["ground_b", false], ["far", false],
			["inside", true], ["trees", true], ["skyline", false]]:
		var began := Time.get_ticks_msec()
		var im := picture(from + "/%s.png" % t[0], t[1])
		ResourceSaver.save(ImageTexture.create_from_image(im), to + "/%s.res" % t[0], ResourceSaver.FLAG_COMPRESS)
		print("%s: %d kB, %d ms" % [t[0], im.get_data_size() / 1024, Time.get_ticks_msec() - began])
	for k: String in ["a", "b"]:
		var layers: Array[Image] = []
		for i in 8:
			layers.append(picture(from + "/s%d_%s.png" % [i, k], k == "a"))
		var all := Texture2DArray.new()
		all.create_from_images(layers)
		ResourceSaver.save(all, to + "/skin_%s.res" % k, ResourceSaver.FLAG_COMPRESS)
	var plants := FileAccess.get_file_as_bytes(from + "/trees.bin")
	var file := FileAccess.open(to + "/trees.bin", FileAccess.WRITE)
	file.store_buffer(plants)
	print("done")
