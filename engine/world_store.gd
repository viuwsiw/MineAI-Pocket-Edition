extends RefCounted

const Catalog = preload("res://engine/catalog.gd")
const Generator = preload("res://engine/world_generator.gd")
const Inventory = preload("res://engine/inventory.gd")
const SCHEMA := 1
const GENERATOR_VERSION := 2
const MAX_BYTES := 32 * 1024 * 1024
const MAX_DROPS := 512
const MAX_NAME := 40
const LIMIT := Generator.WORLD_LIMIT

var root: String

func _init(path := "user://worlds") -> void:
	root = path

func new_id() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()

func blank(name: String, seed_value: int, start: Vector3) -> Dictionary:
	return {
		"name": name, "seed": seed_value, "generator": GENERATOR_VERSION, "mode": "creative",
		"position": [start.x, start.y, start.z], "yaw": 0.0, "pitch": 0.0, "phase": 0.18, "crouched": false, "flying": false,
		"inventory": Inventory.new().pack(), "edits": [], "drops": []
	}

func worlds() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	if not DirAccess.dir_exists_absolute(root):
		return list
	for id in DirAccess.get_directories_at(root):
		if not _valid_id(id):
			continue
		var loaded := load_world(id)
		if loaded.data.is_empty():
			list.append({"id": id, "name": id, "updated": 0, "error": loaded.error})
		else:
			list.append({
				"id": id, "name": loaded.data.name, "seed": loaded.data.seed,
				"updated": loaded.updated, "error": "", "recovered": loaded.recovered
			})
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.updated > b.updated)
	return list

func load_world(id: String) -> Dictionary:
	var result := _read_world(id)
	return {
		"data": result.get("data", {}), "updated": result.get("updated", 0),
		"recovered": result.get("bad", false), "error": result.get("error", "")
	}

func save(id: String, state: Dictionary) -> Error:
	if not _valid_id(id) or not _valid_state(state):
		return ERR_INVALID_DATA
	var previous := _read_world(id)
	if previous.get("future", false):
		return ERR_UNAVAILABLE
	if previous.get("bad", false) and not previous.has("data"):
		return ERR_FILE_CORRUPT
	var folder := root.path_join(id)
	var creation := DirAccess.make_dir_recursive_absolute(folder)
	if creation != OK:
		return creation
	var payload := JSON.stringify(state, "", true, true)
	var sequence: int = previous.get("sequence", 0) + 1
	var updated := int(Time.get_unix_time_from_system())
	var encoded := JSON.stringify({
		"schema": SCHEMA, "sequence": sequence, "updated": updated, "payload": payload,
		"digest": _digest(sequence, updated, payload)
	}).to_utf8_buffer()
	if encoded.size() > MAX_BYTES:
		return ERR_OUT_OF_MEMORY
	var slot := 1 - int(previous.get("slot", 1))
	var destination := folder.path_join("save%d.json" % slot)
	var staging := folder.path_join("save.tmp")
	var file := FileAccess.open(staging, FileAccess.WRITE)
	if not file:
		return FileAccess.get_open_error()
	file.store_buffer(encoded)
	file.flush()
	var write_result := file.get_error()
	file.close()
	if write_result != OK:
		return write_result
	# Only the inactive slot is replaced. The newest valid snapshot stays untouched.
	if FileAccess.file_exists(destination):
		var removal := DirAccess.remove_absolute(destination)
		if removal != OK:
			return removal
	return DirAccess.rename_absolute(staging, destination)

func _read_world(id: String) -> Dictionary:
	if not _valid_id(id):
		return {"error": "Invalid world ID."}
	var latest := {}
	var damaged := false
	var folder := root.path_join(id)
	for slot in 2:
		var path := folder.path_join("save%d.json" % slot)
		if not FileAccess.file_exists(path):
			continue
		var record := _read_slot(path)
		if record.get("future", false):
			return {"future": true, "error": "This world requires a newer game version."}
		if record.is_empty():
			damaged = true
		elif record.sequence > latest.get("sequence", 0):
			latest = record
			latest.slot = slot
	latest.bad = damaged or (latest.is_empty() and FileAccess.file_exists(folder.path_join("save.tmp")))
	if not latest.has("data"):
		latest.error = "No readable snapshot."
	return latest

func _read_slot(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() > MAX_BYTES:
		return {}
	var parser := JSON.new()
	if parser.parse(file.get_as_text()) != OK:
		return {}
	var header: Variant = parser.data
	if not header is Dictionary or not _int_between(header.get("schema"), 1, 2147483647):
		return {}
	if header.schema > SCHEMA:
		return {"future": true}
	if not _int_between(header.get("sequence"), 1, 1_000_000_000_000) or not _int_between(header.get("updated"), 0, 1_000_000_000_000):
		return {}
	var payload: Variant = header.get("payload")
	if not payload is String or _digest(int(header.sequence), int(header.updated), payload) != header.get("digest"):
		return {}
	if parser.parse(payload) != OK:
		return {}
	var state: Variant = parser.data
	if not state is Dictionary:
		return {}
	if _int_between(state.get("generator"), GENERATOR_VERSION + 1, 2147483647):
		return {"future": true}
	if not _valid_state(state):
		return {}
	return {"sequence": int(header.sequence), "updated": int(header.updated), "data": state}

func _valid_state(state: Dictionary) -> bool:
	var name: Variant = state.get("name")
	if not name is String or name.strip_edges().is_empty() or name.length() > MAX_NAME:
		return false
	if state.get("generator") != GENERATOR_VERSION or state.get("mode") != "creative":
		return false
	if not _int_between(state.get("seed"), -2147483648, 2147483647) or not _position(state.get("position")):
		return false
	if not _number_between(state.get("yaw"), -TAU, TAU) or not _number_between(state.get("pitch"), -1.55, 1.55):
		return false
	if not state.get("crouched") is bool or not state.get("flying") is bool or not _number_between(state.get("phase"), 0, 1) or not _valid_inventory(state.get("inventory")):
		return false
	var edits: Variant = state.get("edits")
	var drops: Variant = state.get("drops")
	if not edits is Array or not drops is Array or drops.size() > MAX_DROPS:
		return false
	for edit in edits:
		if not edit is Array or edit.size() != 4:
			return false
		if not _int_between(edit[0], -LIMIT, LIMIT) or not _int_between(edit[2], -LIMIT, LIMIT):
			return false
		if not _int_between(edit[1], Generator.MIN_Y + 1, Generator.MAX_Y) or not _int_between(edit[3], -1, Catalog.WOOD_Z):
			return false
		if edit[3] != -1 and not Catalog.block_exists(int(edit[3])):
			return false
	for drop in drops:
		if not drop is Array or drop.size() != 4 or not _int_between(drop[0], 0, 10):
			return false
		if not Catalog.item_exists(int(drop[0])) or not _position(drop.slice(1)):
			return false
	return true

func _valid_inventory(value: Variant) -> bool:
	if not value is Dictionary or not _int_between(value.get("selected"), 0, Catalog.SLOT_COUNT - 1):
		return false
	var hotbar: Variant = value.get("hotbar")
	var stock: Variant = value.get("stock")
	if not hotbar is Array or hotbar.size() != Catalog.SLOT_COUNT or not stock is Array or stock.size() > Catalog.BLOCKS.size():
		return false
	for id in hotbar:
		if not _int_between(id, 0, 10) or not Catalog.item_exists(int(id)):
			return false
	var seen := {}
	for stack in stock:
		if not stack is Array or stack.size() != 2 or not _int_between(stack[0], 0, 10):
			return false
		var id := int(stack[0])
		if seen.has(id) or not Catalog.item_exists(id) or not _int_between(stack[1], 1, Catalog.STACK_LIMIT):
			return false
		seen[id] = true
	return true

func _position(value: Variant) -> bool:
	return value is Array and value.size() == 3 and _number_between(value[0], -LIMIT, LIMIT) and _number_between(value[1], Generator.MIN_Y, Generator.MAX_Y + 16) and _number_between(value[2], -LIMIT, LIMIT)

func _number_between(value: Variant, lower: float, upper: float) -> bool:
	return (value is int or value is float) and is_finite(value) and value >= lower and value <= upper

func _int_between(value: Variant, lower: int, upper: int) -> bool:
	return _number_between(value, lower, upper) and int(value) == value

func _valid_id(id: String) -> bool:
	if id.length() != 32:
		return false
	for character in id:
		if not character in "0123456789abcdef":
			return false
	return true

func _digest(sequence: int, updated: int, payload: String) -> String:
	return ("%d:%d:%s" % [sequence, updated, payload]).sha256_text()
