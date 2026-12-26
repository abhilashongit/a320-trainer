extends SceneTree
## Packs the rebuilt maps the way the graphics card reads them (BPTC with mipmaps), once, so the app only loads them.
## godot --headless --path <app> -s <this> -- <folder of PNGs>

func _initialize() -> void:
	var from: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute("res://data/pbr")
	for file: String in DirAccess.get_files_at(from):
		if not file.ends_with(".png"):
			continue
		var image := Image.load_from_file(from.path_join(file))
		var normal := file.ends_with("_n.png")
		image.convert(Image.FORMAT_RGB8)
		image.generate_mipmaps(normal)
		var error := image.compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_NORMAL if normal else Image.COMPRESS_SOURCE_GENERIC)
		if error == OK:
			error = ResourceSaver.save(ImageTexture.create_from_image(image),
					"res://data/pbr/%s.res" % file.get_basename(), ResourceSaver.FLAG_COMPRESS)
		print(file, " ", image.get_format(), " ", image.get_data().size() / 1048576, " MB  error ", error)
	quit()
