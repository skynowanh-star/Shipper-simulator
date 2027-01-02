extends RefCounted

# The frozen art package intentionally preserves its original imports (some
# have no mipmaps). Cache a small mipmapped copy for oblique road views rather
# than shipping new textures or showing high-frequency aliasing.
static var _cache: Dictionary = {}

static func get_texture(source: Texture2D, normal: bool = false) -> Texture2D:
	if source == null:
		return source
	var key: String = source.resource_path
	if _cache.has(key):
		return _cache[key]
	var img: Image = source.get_image()
	if img == null or img.is_empty():
		return source
	if img.is_compressed() and img.decompress() != OK:
		return source
	if not img.has_mipmaps() and img.generate_mipmaps(normal) != OK:
		return source
	var result := ImageTexture.create_from_image(img)
	_cache[key] = result
	return result

