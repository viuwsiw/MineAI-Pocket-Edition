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
const ALTERNATE := [0, 1, 3, 1, 2, 3]
const Light = preload("res://engine/voxel_light.gd")
const Catalog = preload("res://engine/catalog.gd")
const Resources = preload("res://engine/resources.gd")

static func mesh_data(cells: Dictionary, neighbors: Dictionary = {}, origin := Vector3.ZERO, floor_y := -2147483648, transparent: Array = [], light: Light = null, translucent := false) -> Dictionary:
	var geometry := {
		"vertices": PackedVector3Array(), "normals": PackedVector3Array(),
		"tiles": PackedInt32Array(), "uvs": PackedVector2Array(),
		"tile_uvs": PackedVector2Array(), "colors": PackedColorArray()
	}
	var occupancy := cells if neighbors.is_empty() else neighbors
	for side in DIRECTIONS.size():
		var direction: Vector3i = DIRECTIONS[side]
		var corners: Array = CORNERS[side]
		var across: Vector3i = Vector3i(corners[1] - corners[0])
		var down: Vector3i = Vector3i(corners[3] - corners[0])
		var planes := {}
		for cell: Vector3i in cells:
			var tile: int = cells[cell]
			var neighbor: int = occupancy.get(cell + direction, -1)
			if cell.y == floor_y and side == 3:
				continue
			if neighbor != -1 and (neighbor == tile or not neighbor in transparent):
				continue
			if translucent and neighbor != -1 and tile < neighbor:
				continue
			var rotate_uv := false
			var log_axis := Catalog.log_axis(tile)
			if tile == 0 and side != 2:
				tile = 2 if side == 3 else 1
			elif log_axis >= 0:
				tile = Resources.WOOD_END if direction[log_axis] != 0 else Resources.WOOD_SIDE
				rotate_uv = tile == Resources.WOOD_SIDE and across[log_axis] != 0
			var plane := _dot(cell, direction)
			if not planes.has(plane):
				planes[plane] = {}
			var position := Vector2i(_dot(cell, across), _dot(cell, down))
			planes[plane][position] = {"cell": cell, "tile": tile, "rotate_uv": rotate_uv, "colors": _face_light(cell, side, across, down, light, translucent)}
		for plane in planes.values():
			_emit_plane(plane, geometry, origin, side, Vector3(across), Vector3(down))
	return geometry

static func _dot(a: Vector3i, b: Vector3i) -> int:
	return a.x * b.x + a.y * b.y + a.z * b.z

static func _face_light(cell: Vector3i, side: int, across: Vector3i, down: Vector3i, light: Light, translucent: bool) -> Array[Color]:
	var colors: Array[Color] = []
	var face: Vector3i = cell + DIRECTIONS[side]
	var sky := light.sky_at(face) if light else 15
	var block := maxi(light.block_at(cell), light.block_at(face)) if light else 0
	for corner: Vector2 in UVS:
		var ao := 0
		if light and not translucent:
			var a := across * (1 if corner.x == 1 else -1)
			var b := down * (1 if corner.y == 1 else -1)
			var first := light.occludes(face + a)
			var second := light.occludes(face + b)
			ao = 3 if first and second else int(first) + int(second) + int(light.occludes(face + a + b))
		colors.append(Color(sky / 15.0, block / 15.0, 1.0 - 0.18 * ao))
	return colors

static func _matches(candidate: Dictionary, face: Dictionary) -> bool:
	return not candidate.is_empty() and candidate.tile == face.tile and candidate.rotate_uv == face.rotate_uv and candidate.colors == face.colors

static func _emit_plane(plane: Dictionary, geometry: Dictionary, origin: Vector3, side: int, across: Vector3, down: Vector3) -> void:
	var keys := plane.keys()
	keys.sort()
	for key: Vector2i in keys:
		if not plane.has(key):
			continue
		var face: Dictionary = plane[key]
		var width := 1
		var height := 1
		var colors: Array[Color] = face.colors
		if colors.count(colors[0]) == 4:
			while _matches(plane.get(key + Vector2i(width, 0), {}), face):
				width += 1
			while true:
				var complete := true
				for x in width:
					if not _matches(plane.get(key + Vector2i(x, height), {}), face):
						complete = false
						break
				if not complete:
					break
				height += 1
		for y in height:
			for x in width:
				plane.erase(key + Vector2i(x, y))
		var anchor: Vector3 = Vector3(face.cell) - origin + CORNERS[side][0]
		var triangles := ALTERNATE if colors[0].b + colors[2].b > colors[1].b + colors[3].b else TRIANGLES
		for index in triangles:
			var uv: Vector2 = UVS[index] * Vector2(width, height)
			geometry.vertices.append(anchor + across * uv.x + down * uv.y)
			geometry.normals.append(Vector3(DIRECTIONS[side]))
			geometry.tiles.append(face.tile)
			geometry.uvs.append(Vector2(uv.y, uv.x) if face.rotate_uv else uv)
			geometry.tile_uvs.append(Vector2(face.tile, 0))
			geometry.colors.append(colors[index])
