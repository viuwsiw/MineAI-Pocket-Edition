extends Node3D

const Catalog = preload("res://engine/catalog.gd")
const Generator = preload("res://engine/world_generator.gd")
const HALF_WIDTH := 0.30
const STANDING_HEIGHT := 1.80
const CROUCH_HEIGHT := 1.20
const REACH := 6.0
const FLIGHT_CEILING := Generator.MAX_Y + 10

var world: Node
var camera := Camera3D.new()
var velocity := Vector3.ZERO
var joystick := Vector2.ZERO
var sprint := false
var crouch := false
var jump_requested := false
var grounded := false
var swimming := false
var flying := false
var height := STANDING_HEIGHT
var target := {}
var _outline := MeshInstance3D.new()

func _ready() -> void:
	add_child(camera)
	camera.position.y = height - 0.16
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for axis in 3:
		for a in 2:
			for b in 2:
				var start := Vector3.ZERO
				start[(axis + 1) % 3] = a
				start[(axis + 2) % 3] = b
				var end := start
				end[axis] = 1.0
				mesh.surface_add_vertex((start - Vector3.ONE * 0.5) * 1.006)
				mesh.surface_add_vertex((end - Vector3.ONE * 0.5) * 1.006)
	mesh.surface_end()
	var outline_material := StandardMaterial3D.new()
	outline_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	outline_material.albedo_color = Color.BLACK
	_outline.mesh = mesh
	_outline.material_override = outline_material
	_outline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_outline.top_level = true
	outline_material.disable_fog = true
	add_child(_outline)
	_outline.hide()

func look(relative: Vector2) -> void:
	rotation.y -= relative.x * 0.004
	camera.rotation.x = clampf(camera.rotation.x - relative.y * 0.004, -1.55, 1.55)

func set_flying(enabled: bool) -> void:
	flying = enabled
	velocity.y = 0.0

func step(delta: float, input_vector: Vector2) -> void:
	var coordinate := Generator.chunk_at(Vector2(position.x, position.z))
	if not world.chunks.has(coordinate):
		return
	var desired_height := CROUCH_HEIGHT if crouch and not flying else STANDING_HEIGHT
	if not _collides(position, desired_height):
		height = desired_height
	camera.position.y = height - 0.16
	swimming = not flying and world.block_at(Vector3i((position + Vector3.UP * 0.85).floor())) == Generator.Tile.WATER
	var speed := 4.5
	if flying:
		speed = 11.0 if sprint else 7.0
	elif swimming or height == CROUCH_HEIGHT:
		speed = 2.3
	elif sprint:
		speed = 7.0
	var move := basis * Vector3(input_vector.x, 0.0, input_vector.y)
	velocity.x = move.x * speed
	velocity.z = move.z * speed
	if flying:
		velocity.y = (float(jump_requested) - float(crouch)) * 6.0
	elif swimming:
		var ascent := 3.0 if jump_requested else -0.75
		velocity.y = move_toward(velocity.y, ascent, 16.0 * delta)
	else:
		if jump_requested and grounded:
			velocity.y = 7.0
		velocity.y = maxf(velocity.y - 20.0 * delta, -32.0)
	jump_requested = false
	grounded = false
	var displacement := velocity * delta
	var steps := maxi(1, ceili(displacement.length() / 0.18))
	for i in steps:
		for axis in [0, 2, 1]:
			var amount: float = displacement[axis] / steps
			if is_zero_approx(amount):
				continue
			var next := position
			next[axis] += amount
			if next.y > FLIGHT_CEILING or _blocked(next):
				if axis == 1 and amount < 0:
					grounded = true
				velocity[axis] = 0.0
				displacement[axis] = 0.0
			else:
				position = next

func _blocked(feet: Vector3) -> bool:
	var start := Generator.chunk_at(Vector2(feet.x - HALF_WIDTH, feet.z - HALF_WIDTH))
	var end := Generator.chunk_at(Vector2(feet.x + HALF_WIDTH, feet.z + HALF_WIDTH))
	if absf(feet.x) > Generator.WORLD_LIMIT or absf(feet.z) > Generator.WORLD_LIMIT:
		return true
	for z in range(start.y, end.y + 1):
		for x in range(start.x, end.x + 1):
			if not world.chunks.has(Vector2i(x, z)):
				return true
	return _collides(feet, height)

func _collides(feet: Vector3, body_height: float) -> bool:
	var start := Vector3i((feet + Vector3(-HALF_WIDTH, 0.001, -HALF_WIDTH)).floor())
	var end := Vector3i((feet + Vector3(HALF_WIDTH, body_height - 0.001, HALF_WIDTH)).floor())
	for x in range(start.x, end.x + 1):
		for y in range(start.y, end.y + 1):
			for z in range(start.z, end.z + 1):
				if world.is_solid(Vector3i(x, y, z)):
					return true
	return false

func update_target(enabled: bool) -> void:
	target = raycast(camera.global_position, -camera.global_basis.z) if enabled else {}
	_outline.visible = not target.is_empty()
	if _outline.visible:
		_outline.global_position = Vector3(target.cell) + Vector3.ONE * 0.5

func raycast(origin: Vector3, direction: Vector3) -> Dictionary:
	var cell := Vector3i(origin.floor())
	var increments := Vector3i(signf(direction.x), signf(direction.y), signf(direction.z))
	var boundary := Vector3(INF, INF, INF)
	var spacing := Vector3(INF, INF, INF)
	for axis in 3:
		if increments[axis] != 0:
			var edge := cell[axis] + (1 if increments[axis] > 0 else 0)
			boundary[axis] = (edge - origin[axis]) / direction[axis]
			spacing[axis] = absf(1.0 / direction[axis])
	var normal := Vector3i.ZERO
	var distance := 0.0
	while distance <= REACH:
		if world.is_solid(cell) or world.block_at(cell) == Generator.Tile.LAVA:
			return {"cell": cell, "normal": normal}
		var axis := boundary.min_axis_index()
		distance = boundary[axis]
		boundary[axis] += spacing[axis]
		cell[axis] += increments[axis]
		normal = Vector3i.ZERO
		normal[axis] = -increments[axis]
	return {}

func edit_block(place: bool, tile: int) -> bool:
	update_target(true)
	if target.is_empty():
		return false
	var cell: Vector3i = target.cell
	if not place:
		return world.break_block(cell)
	var normal: Vector3i = target.normal
	if normal == Vector3i.ZERO:
		return false
	cell += normal
	var body := AABB(position - Vector3(HALF_WIDTH, 0.0, HALF_WIDTH), Vector3(HALF_WIDTH * 2.0, height, HALF_WIDTH * 2.0))
	if body.intersects(AABB(Vector3(cell), Vector3.ONE)):
		return false
	return world.set_block(cell, Catalog.placement_state(tile, normal))
