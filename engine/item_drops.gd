extends Node3D

const Catalog = preload("res://engine/catalog.gd")
const Terrain = preload("res://engine/terrain.gd")
const Generator = preload("res://engine/world_generator.gd")
const Store = preload("res://engine/world_store.gd")
const HALF_SIZE := 0.16

var world: Node
var surface: Material
var items: Array[Dictionary] = []
var _meshes := {}

func spawn(id: int, point: Vector3, kick := Vector3.ZERO) -> bool:
	if not Catalog.item_exists(id) or items.size() >= Store.MAX_DROPS:
		return false
	point.x = clampf(point.x, -Generator.WORLD_LIMIT + HALF_SIZE, Generator.WORLD_LIMIT - HALF_SIZE)
	point.z = clampf(point.z, -Generator.WORLD_LIMIT + HALF_SIZE, Generator.WORLD_LIMIT - HALF_SIZE)
	var node := MeshInstance3D.new()
	node.mesh = _mesh(id)
	node.position = point
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	items.append({"id": id, "node": node, "velocity": kick, "delay": 0.8})
	return true

func step(delta: float, player: Node, inventory: RefCounted) -> bool:
	var changed := false
	var pickup: Vector3 = player.position + Vector3.UP * 0.65
	for i in range(items.size() - 1, -1, -1):
		var entry := items[i]
		var node: MeshInstance3D = entry.node
		var point := node.position
		var chunk := Generator.chunk_at(Vector2(point.x, point.z))
		node.visible = world.chunks.has(chunk)
		if not node.visible:
			continue
		entry.delay -= delta
		node.rotate_y(delta * 1.2)
		var velocity: Vector3 = entry.velocity
		velocity.y = maxf(velocity.y - delta * 13.0, -9.0)
		var next := point + velocity * delta
		for axis in [0, 2, 1]:
			var sample := point
			sample[axis] = next[axis]
			var probe := sample - Vector3.UP * HALF_SIZE
			if world.is_solid(Vector3i(probe.floor())):
				velocity[axis] = 0.0
			else:
				point[axis] = sample[axis]
		velocity.x = move_toward(velocity.x, 0.0, delta * 2.0)
		velocity.z = move_toward(velocity.z, 0.0, delta * 2.0)
		point.x = clampf(point.x, -Generator.WORLD_LIMIT + HALF_SIZE, Generator.WORLD_LIMIT - HALF_SIZE)
		point.z = clampf(point.z, -Generator.WORLD_LIMIT + HALF_SIZE, Generator.WORLD_LIMIT - HALF_SIZE)
		node.position = point
		entry.velocity = velocity
		if entry.delay <= 0.0 and pickup.distance_squared_to(point) < 1.65 and inventory.collect(entry.id, 1) == 1:
			node.queue_free()
			items.remove_at(i)
			changed = true
	return changed

func pack() -> Array:
	var result := []
	for entry in items:
		var point: Vector3 = entry.node.position
		result.append([entry.id, point.x, point.y, point.z])
	return result

func restore(data: Array) -> void:
	for entry in items:
		remove_child(entry.node)
		entry.node.queue_free()
	items.clear()
	for drop: Array in data:
		spawn(int(drop[0]), Vector3(drop[1], drop[2], drop[3]))

func _mesh(id: int) -> ArrayMesh:
	if _meshes.has(id):
		return _meshes[id]
	var geometry := Terrain.mesh_data({Vector3i.ZERO: id})
	var positions: PackedVector3Array = geometry.vertices
	for i in positions.size():
		positions[i] = (positions[i] - Vector3.ONE * 0.5) * (HALF_SIZE * 2.0)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = geometry.normals
	arrays[Mesh.ARRAY_TEX_UV] = geometry.uvs
	arrays[Mesh.ARRAY_TEX_UV2] = geometry.tile_uvs
	arrays[Mesh.ARRAY_COLOR] = geometry.colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, surface)
	_meshes[id] = mesh
	return mesh
