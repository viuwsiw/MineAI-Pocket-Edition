extends RefCounted

const DIRECTIONS := [Vector3i.RIGHT, Vector3i.LEFT, Vector3i.UP, Vector3i.DOWN, Vector3i.BACK, Vector3i.FORWARD]
const CORNERS := [
	[Vector3(1,1,1), Vector3(1,1,0), Vector3(1,0,0), Vector3(1,0,1)],
	[Vector3(0,1,0), Vector3(0,1,1), Vector3(0,0,1), Vector3(0,0,0)],
	[Vector3(0,1,0), Vector3(1,1,0), Vector3(1,1,1), Vector3(0,1,1)],
	[Vector3(0,0,1), Vector3(1,0,1), Vector3(1,0,0), Vector3(0,0,0)],
	[Vector3(0,1,1), Vector3(1,1,1), Vector3(1,0,1), Vector3(0,0,1)],
	[Vector3(1,1,0), Vector3(0,1,0), Vector3(0,0,0), Vector3(1,0,0)]
]
const UVS := [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]
const TRIANGLES := [0, 1, 2, 0, 2, 3]

static func sample() -> Dictionary:
	var cells := {}
	for z in range(-16, 16):
		for x in range(-16, 16):
			var height := 3 + roundi(1.7 * sin(x * 0.23) + 1.5 * cos(z * 0.31) + sin((x + z) * 0.42))
			for y in range(-3, height + 1):
				var tile := 3
				if y == height:
					tile = 4 if height <= 2 else 0
				elif y >= height - 2:
					tile = 2
				cells[Vector3i(x, y, z)] = tile
	return cells

static func mesh_data(cells: Dictionary) -> Dictionary:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var tiles := PackedInt32Array()
	var corners := PackedVector2Array()
	for cell: Vector3i in cells:
		for side in DIRECTIONS.size():
			var direction: Vector3i = DIRECTIONS[side]
			if cells.has(cell + direction):
				continue
			var tile: int = cells[cell]
			if tile == 0 and side != 2:
				tile = 2 if side == 3 else 1
			for corner in TRIANGLES:
				vertices.append(Vector3(cell) + CORNERS[side][corner])
				normals.append(Vector3(direction))
				tiles.append(tile)
				corners.append(UVS[corner])
	return {"vertices": vertices, "normals": normals, "tiles": tiles, "corners": corners}
