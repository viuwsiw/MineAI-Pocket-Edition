extends Node3D

signal block_broken(id: int, cell: Vector3i)

const Catalog = preload("res://engine/catalog.gd")
const Generator = preload("res://engine/world_generator.gd")
const Light = preload("res://engine/voxel_light.gd")
const RADIUS := 2
const MAX_RADIUS := 5

var radius := RADIUS

var chunks := {}
var faces := 0
var material: Material
var water_material: Material
var edits := {}
var _edit_chunks := {}
var _dirty := {}
var seed := 2026

var _center := Vector2i(2147483647, 2147483647)
var _pending: Array[Vector2i] = []
var _worker := Thread.new()
var _generation := 0
var _job_generation := -1

func request(position: Vector2, world_seed: int) -> void:
	var center := Generator.chunk_at(position)
	if seed != world_seed:
		reset_world(world_seed)
	if center != _center:
		_center = center
		_reconcile()
	if _worker.is_started():
		if _worker.is_alive():
			return
		var data: Dictionary = _worker.wait_to_finish()
		if _job_generation == _generation and _within_view(data.coord):
			_install(data)
		elif _within_view(data.coord) and not _pending.has(data.coord):
			_pending.append(data.coord)
	while not _pending.is_empty():
		var coord: Vector2i = _pending.pop_front()
		if chunks.has(coord) and not _dirty.has(coord):
			continue
		var generator := Generator.new(seed)
		_job_generation = _generation
		var bounds := Rect2i(coord * Generator.SIZE, Vector2i.ONE * Generator.SIZE).grow(Light.HALO)
		var snapshot := {}
		for z in range(-1, 2):
			for x in range(-1, 2):
				for cell: Vector3i in _edit_chunks.get(coord + Vector2i(x, z), {}):
					if bounds.has_point(Vector2i(cell.x, cell.z)):
						snapshot[cell] = edits[cell]
		if _worker.start(func(): return generator.generate(coord, snapshot)) != OK:
			_install(generator.generate(coord, snapshot))
		break

func reset_world(world_seed: int, saved_edits: Array = []) -> void:
	seed = world_seed
	edits.clear()
	_edit_chunks.clear()
	_dirty.clear()
	_pending.clear()
	_generation += 1
	for coord: Vector2i in chunks.keys():
		_unload(coord)
	_center = Vector2i(2147483647, 2147483647)
	for edit: Array in saved_edits:
		_record_edit(Vector3i(edit[0], edit[1], edit[2]), int(edit[3]))

func pack_edits() -> Array:
	var result := []
	for cell: Vector3i in edits:
		result.append([cell.x, cell.y, cell.z, edits[cell]])
	return result

func _record_edit(cell: Vector3i, tile: int) -> void:
	var coord := Generator.chunk_at(Vector2(cell.x, cell.z))
	if not _edit_chunks.has(coord):
		_edit_chunks[coord] = {}
	_edit_chunks[coord][cell] = true
	edits[cell] = tile

func break_block(cell: Vector3i) -> bool:
	var original := block_at(cell)
	if original == Generator.AIR or not set_block(cell, Generator.AIR):
		return false
	block_broken.emit(Catalog.item_for_block(original), cell)
	return true

func _reconcile() -> void:
	for coord: Vector2i in chunks.keys():
		if not _within_view(coord):
			_unload(coord)
	_pending.clear()
	for z in range(-radius, radius + 1):
		for x in range(-radius, radius + 1):
			var coord := _center + Vector2i(x, z)
			if not chunks.has(coord) or _dirty.has(coord):
				_pending.append(coord)
	_pending.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.distance_squared_to(_center) < b.distance_squared_to(_center)
	)

func _within_view(coord: Vector2i) -> bool:
	var offset := (coord - _center).abs()
	return offset.x <= radius and offset.y <= radius

func set_radius(value: int) -> void:
	radius = clampi(value, 1, MAX_RADIUS)
	if _center.x != 2147483647:
		_reconcile()

func _install(data: Dictionary) -> void:
	var coord: Vector2i = data.coord
	if chunks.has(coord):
		_unload(coord)
	_dirty.erase(coord)
	var node := Node3D.new()
	node.position = Vector3(coord.x * Generator.SIZE, 0, coord.y * Generator.SIZE)
	add_child(node)
	_add_surface(node, data.mesh, material)
	_add_surface(node, data.water, water_material)
	var count: int = (data.mesh.vertices.size() + data.water.vertices.size()) / 6
	chunks[coord] = {"node": node, "sections": data.sections, "faces": count}
	faces += count

func _add_surface(parent: Node3D, geometry: Dictionary, surface_material: Material) -> void:
	if geometry.vertices.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = geometry.vertices
	arrays[Mesh.ARRAY_NORMAL] = geometry.normals
	arrays[Mesh.ARRAY_TEX_UV] = geometry.uvs
	arrays[Mesh.ARRAY_TEX_UV2] = geometry.tile_uvs
	arrays[Mesh.ARRAY_COLOR] = geometry.colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, surface_material)
	var node := MeshInstance3D.new()
	# Godot frustum-culls each surface against its ArrayMesh bounds.
	node.mesh = mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)

func block_at(cell: Vector3i) -> int:
	if cell.y < Generator.MIN_Y:
		return Generator.Tile.STONE
	if cell.y > Generator.MAX_Y:
		return Generator.AIR
	if edits.has(cell):
		return edits[cell]
	var coord := Generator.chunk_at(Vector2(cell.x, cell.z))
	if not chunks.has(coord):
		return Generator.AIR
	var x := cell.x - coord.x * Generator.SIZE
	var z := cell.z - coord.y * Generator.SIZE
	var y := cell.y - Generator.MIN_Y
	return chunks[coord].sections[y >> 4][((y & 15) * 16 + z) * 16 + x] - 1

func set_block(cell: Vector3i, tile: int) -> bool:
	var coord := Generator.chunk_at(Vector2(cell.x, cell.z))
	if tile != Generator.AIR and not Catalog.block_exists(tile):
		return false
	if not chunks.has(coord) or absi(cell.x) > Generator.WORLD_LIMIT or absi(cell.z) > Generator.WORLD_LIMIT or cell.y <= Generator.MIN_Y or cell.y > Generator.MAX_Y:
		return false
	if block_at(cell) == tile:
		return false
	_record_edit(cell, tile)
	_generation += 1
	for neighbor: Vector2i in chunks:
		var bounds := Rect2i(neighbor * Generator.SIZE, Vector2i.ONE * Generator.SIZE).grow(Light.HALO)
		if bounds.has_point(Vector2i(cell.x, cell.z)):
			_dirty[neighbor] = true
	_reconcile()
	return true

func is_solid(cell: Vector3i) -> bool:
	var tile := block_at(cell)
	return Catalog.is_solid(tile)

func _unload(coord: Vector2i) -> void:
	var chunk: Dictionary = chunks[coord]
	remove_child(chunk.node)
	chunk.node.queue_free()
	faces -= chunk.faces
	chunks.erase(coord)

func _exit_tree() -> void:
	if _worker.is_started():
		_worker.wait_to_finish()
