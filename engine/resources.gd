extends RefCounted

const TILE := 16
const MAX_IMAGE_BYTES := 1024 * 1024
const WOOD_SIDE := 5
const WOOD_END := 11
const KEYS := ["grass_top", "grass_side", "dirt", "stone", "sand", "log_oak", "leaves_oak", "water_still", "lava_still", "glass", "glow", "log_oak_top"]
const BUNDLED := [
	"grass_top.png", "grass_side.tga", "dirt.png", "cobblestone.png", "",
	"log_oak.png", "leaves_oak_opaque.png", "water_still.png",
	"lava_still.png", "glass.png", "torch_on.png", "log_oak_top.png"
]
const PALETTE := [
	Color("#64aa76"), Color("#598875"), Color("#93624d"),
	Color("#8193aa"), Color("#e5ba79"), Color("#9b704d"), Color("#3d8953"), Color("#506faf"), Color("#ff6022"), Color("#b7e9ef"), Color("#ffc66a"), Color("#b99462")
]

var atlas: ImageTexture
var imported := 0
var bundled := 0

func reload(pack: String, use_bundled := true) -> void:
	var image := Image.create_empty(TILE * KEYS.size(), TILE, false, Image.FORMAT_RGBA8)
	var entries: Dictionary = {}
	imported = 0
	bundled = 0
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
			tile = _prepare_tile(tile, index)
		elif use_bundled:
			tile = _bundled_tile(index)
			if tile:
				bundled += 1
		if not tile:
			tile = _fallback(index)
		image.blit_rect(tile, Rect2i(0, 0, TILE, TILE), Vector2i(index * TILE, 0))
	atlas = ImageTexture.create_from_image(image)

func _bundled_tile(index: int) -> Image:
	if BUNDLED[index].is_empty():
		return null
	var path := "res://assets/" + String(BUNDLED[index])
	if not ResourceLoader.exists(path):
		return null
	var texture := load(path) as Texture2D
	if texture == null:
		return null
	var image := texture.get_image()
	if image == null or image.is_empty():
		return null
	image = _prepare_tile(image, index)
	if index in [0, 1, 6]:
		var tint := Color(0.65, 1.0, 0.62)
		for y in TILE:
			for x in TILE:
				var pixel := image.get_pixel(x, y)
				image.set_pixel(x, y, pixel * tint)
	if index == 1:
		var soil := _bundled_tile(2)
		if soil == null:
			soil = _fallback(2)
		soil.blend_rect(image, Rect2i(0, 0, TILE, TILE), Vector2i.ZERO)
		return soil
	if index == 10:
		var base := _fallback(index)
		base.blend_rect(image, Rect2i(0, 0, TILE, TILE), Vector2i.ZERO)
		return base
	return image

func _prepare_tile(image: Image, index: int) -> Image:
	if index in [7, 8] and image.get_height() > image.get_width():
		image = image.get_region(Rect2i(0, 0, image.get_width(), image.get_width()))
	image.convert(Image.FORMAT_RGBA8)
	image.resize(TILE, TILE, Image.INTERPOLATE_NEAREST)
	return image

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
			var alpha := 1.0
			if index == 9:
				alpha = 0.75 if x in [0, TILE - 1] or y in [0, TILE - 1] else 0.12
			image.set_pixel(x, y, Color(base.r * shade, base.g * shade, base.b * shade, alpha))
	return image
