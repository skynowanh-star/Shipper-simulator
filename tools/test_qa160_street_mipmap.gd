extends SceneTree
# The source art deliberately remains immutable, but the runtime shader should
# get cached textures with a real mip chain rather than shimmering near pixels.
const Cache := preload("res://scripts/street_texture_cache.gd")
func _initialize()->void:
	var tex := preload("res://assets/vendor/polyhaven/asphalt_02/albedo.png")
	var normal := preload("res://assets/vendor/polyhaven/asphalt_02/normal.png")
	var a := Cache.get_texture(tex)
	var b := Cache.get_texture(normal,true)
	var ok := a != null and b != null and a == Cache.get_texture(tex) and b == Cache.get_texture(normal,true)
	if DisplayServer.get_name() != "headless":
		ok = ok and a.get_image().has_mipmaps() and b.get_image().has_mipmaps()
	else:
		# Dummy rendering may not expose GPU image bytes. Verify the mip chain
		# when available without pretending to validate actual GPU memory.
		var img := a.get_image()
		var norm := b.get_image()
		if img != null and norm != null and not img.is_empty() and not norm.is_empty():
			ok = ok and img.has_mipmaps() and norm.has_mipmaps()
	print("PASS cached street textures" if ok else "FAIL cached street textures")
	quit(0 if ok else 1)
