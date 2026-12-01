extends RefCounted

# IDs are serialized. Existing terrain and atlas IDs retain their old values.
const BLOCKS := {
	0: ["grass", "Grass"], 2: ["dirt", "Dirt"], 3: ["stone", "Stone"],
	4: ["sand", "Sand"], 5: ["oak_log", "Oak log"], 6: ["oak_leaves", "Oak leaves"],
	7: ["water", "Water"], 8: ["lava", "Lava"], 9: ["glass", "Glass"], 10: ["lamp", "Lamp"]
}
const WOOD := 5
const WOOD_X := 12
const WOOD_Z := 13
const DEFAULT_HOTBAR := [3, 0, 2, 4, 5, 6, 9, 10]
const STACK_LIMIT := 64
const SLOT_COUNT := 8

static func block_exists(id: int) -> bool:
	return BLOCKS.has(id) or id in [WOOD_X, WOOD_Z]

static func item_exists(id: int) -> bool:
	return BLOCKS.has(id)

static func name_of(id: int) -> String:
	return BLOCKS[id][1]

static func is_solid(id: int) -> bool:
	return id not in [-1, 7, 8]

static func item_for_block(id: int) -> int:
	return WOOD if id in [WOOD_X, WOOD_Z] else id

static func placement_state(id: int, face: Vector3i) -> int:
	if id == WOOD:
		if face.x != 0:
			return WOOD_X
		if face.z != 0:
			return WOOD_Z
	return id

static func log_axis(id: int) -> int:
	match id:
		WOOD_X:
			return Vector3i.AXIS_X
		WOOD:
			return Vector3i.AXIS_Y
		WOOD_Z:
			return Vector3i.AXIS_Z
	return -1
