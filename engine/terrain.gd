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

const Resources = preload("res://engine/resources.gd")

static func mesh_data(cells: Dictionary, neighbors: Dictionary = {}, origin := Vector3.ZERO, floor_y := -2147483648, transparent_tile := -1) -> Dictionary:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var tiles := PackedInt32Array()
	var corners := PackedVector2Array()
	var occupancy := cells if neighbors.is_empty() else neighbors
	for cell: Vector3i in cells:
		for side in DIRECTIONS.size():
			var direction: Vector3i = DIRECTIONS[side]
			var neighbor: int = occupancy.get(cell + direction, -1)
			if (cell.y == floor_y and side == 3) or (neighbor != -1 and neighbor != transparent_tile):
				continue
			var tile: int = cells[cell]
			if tile == 0 and side != 2:
				tile = 2 if side == 3 else 1
			for corner in TRIANGLES:
				vertices.append(Vector3(cell) - origin + CORNERS[side][corner])
				normals.append(Vector3(direction))
				tiles.append(tile)
				corners.append(Resources.uv(tile, UVS[corner]))
	return {"vertices": vertices, "normals": normals, "tiles": tiles, "uvs": corners}
