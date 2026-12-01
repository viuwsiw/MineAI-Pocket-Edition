extends Node3D

const Generator = preload("res://engine/world_generator.gd")
const RADIUS := 2

var chunks := {}
var faces := 0
var material: Material
var seed := 2026

var _center := Vector2i(2147483647, 2147483647)
var _pending: Array[Vector2i] = []
var _worker := Thread.new()
var _generation := 0
var _job_generation := -1

func request(position: Vector2, world_seed: int) -> void:
	var center := Generator.chunk_at(position)
	if seed != world_seed:
		seed = world_seed
		_generation += 1
		for coord: Vector2i in chunks.keys():
			_unload(coord)
		_center = Vector2i(2147483647, 2147483647)
	if center != _center:
		_center = center
		_reconcile()
	if _worker.is_started():
		if _worker.is_alive():
			return
		var data: Dictionary = _worker.wait_to_finish()
		if _job_generation == _generation and _within_view(data.coord):
			_install(data)
	while not _pending.is_empty():
		var coord: Vector2i = _pending.pop_front()
		if chunks.has(coord):
			continue
		var generator := Generator.new(seed)
		_job_generation = _generation
		if _worker.start(func(): return generator.generate(coord)) != OK:
			_install(generator.generate(coord))
		break

func _reconcile() -> void:
	for coord: Vector2i in chunks.keys():
		if not _within_view(coord):
			_unload(coord)
	_pending.clear()
	for z in range(-RADIUS, RADIUS + 1):
		for x in range(-RADIUS, RADIUS + 1):
			var coord := _center + Vector2i(x, z)
			if not chunks.has(coord):
				_pending.append(coord)
	_pending.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.distance_squared_to(_center) < b.distance_squared_to(_center)
	)

func _within_view(coord: Vector2i) -> bool:
	var offset := (coord - _center).abs()
	return offset.x <= RADIUS and offset.y <= RADIUS

func _install(data: Dictionary) -> void:
	var geometry: Dictionary = data.mesh
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = geometry.vertices
	arrays[Mesh.ARRAY_NORMAL] = geometry.normals
	arrays[Mesh.ARRAY_TEX_UV] = geometry.uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = Vector3(data.coord.x * Generator.SIZE, 0, data.coord.y * Generator.SIZE)
	add_child(node)
	var count: int = geometry.vertices.size() / 6
	chunks[data.coord] = {"node": node, "sections": data.sections, "faces": count}
	faces += count

func _unload(coord: Vector2i) -> void:
	var chunk: Dictionary = chunks[coord]
	remove_child(chunk.node)
	chunk.node.queue_free()
	faces -= chunk.faces
	chunks.erase(coord)

func _exit_tree() -> void:
	if _worker.is_started():
		_worker.wait_to_finish()
