extends RefCounted

const TILE := 16
const MAX_IMAGE_BYTES := 1024 * 1024
const KEYS := ["grass_top", "grass_side", "dirt", "stone", "sand", "log_oak", "leaves_oak"]
const PALETTE := [
	Color("#64aa76"), Color("#598875"), Color("#93624d"),
	Color("#8193aa"), Color("#e5ba79"), Color("#9b704d"), Color("#3d8953")
]

var atlas: ImageTexture
var imported := 0

func reload(pack: String) -> void:
	var image := Image.create_empty(TILE * KEYS.size(), TILE, false, Image.FORMAT_RGBA8)
	var entries: Dictionary = {}
	imported = 0
	if not pack.is_empty():
		var manifest := FileAccess.open(pack.path_join("textures/terrain_texture.json"), FileAccess.READ)
		if manifest and manifest.get_length() <= MAX_IMAGE_BYTES:
			var data: Variant = JSON.parse_string(manifest.get_as_text())
			if data is Dictionary and data.get("texture_data") is Dictionary:
				entries = data["texture_data"]
	for index in KEYS.size():
		var tile := _load_tile(pack, entries.get(KEYS[index]))
		if tile:
			imported += 1
		else:
			tile = _fallback(index)
		image.blit_rect(tile, Rect2i(0, 0, TILE, TILE), Vector2i(index * TILE, 0))
	atlas = ImageTexture.create_from_image(image)

func _load_tile(pack: String, entry: Variant) -> Image:
	if not entry is Dictionary:
		return null
	var path: Variant = entry.get("textures")
	if path is Array and not path.is_empty():
		path = path[0]
	if not path is String:
		return null
	var safe := RegEx.create_from_string("^[a-zA-Z0-9_/-]+(\\.(png|tga))?$")
	if not path.begins_with("textures/") or not safe.search(path):
		return null
	var candidates := [path] if not path.get_extension().is_empty() else [path + ".png", path + ".tga"]
	for candidate in candidates:
		var file := FileAccess.open(pack.path_join(candidate), FileAccess.READ)
		if not file or file.get_length() > MAX_IMAGE_BYTES:
			continue
		var bytes := file.get_buffer(file.get_length())
		var size_valid := false
		if candidate.ends_with(".png") and bytes.size() >= 24 and bytes.slice(12, 16).get_string_from_ascii() == "IHDR":
			var width := bytes[16] * 16777216 + bytes[17] * 65536 + bytes[18] * 256 + bytes[19]
			var height := bytes[20] * 16777216 + bytes[21] * 65536 + bytes[22] * 256 + bytes[23]
			size_valid = width > 0 and width <= 512 and height > 0 and height <= 512
		elif candidate.ends_with(".tga") and bytes.size() >= 18:
			size_valid = bytes.decode_u16(12) in range(1, 513) and bytes.decode_u16(14) in range(1, 513)
		if not size_valid:
			continue
		var image := Image.new()
		var result := image.load_png_from_buffer(bytes) if candidate.ends_with(".png") else image.load_tga_from_buffer(bytes)
		if result == OK:
			image.convert(Image.FORMAT_RGBA8)
			image.resize(TILE, TILE, Image.INTERPOLATE_NEAREST)
			return image
	return null

func _fallback(index: int) -> Image:
	var image := Image.create_empty(TILE, TILE, false, Image.FORMAT_RGBA8)
	var random := RandomNumberGenerator.new()
	random.seed = 702 + index
	for y in TILE:
		for x in TILE:
			var base: Color = PALETTE[index]
			if index == 1 and y >= 4:
				base = PALETTE[2]
			var shade := random.randf_range(0.83, 1.16)
			image.set_pixel(x, y, Color(base.r * shade, base.g * shade, base.b * shade))
	return image

static func uv(index: int, corner: Vector2) -> Vector2:
	var pixel := Vector2(index * TILE, 0) + Vector2(0.5, 0.5) + corner * (TILE - 1)
	return pixel / Vector2(TILE * KEYS.size(), TILE)
