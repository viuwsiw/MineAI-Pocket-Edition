extends Node3D

const Resources = preload("res://engine/resources.gd")
const Terrain = preload("res://engine/terrain.gd")
const Monitor = preload("res://engine/monitor.gd")
const PACK := "user://resource_pack"

var resources := Resources.new()
var monitor := Monitor.new()
var material := StandardMaterial3D.new()
var terrain := MeshInstance3D.new()
var camera := Camera3D.new()
var worker := Thread.new()
var status := Label.new()
var console := VBoxContainer.new()
var output := Label.new()
var command := LineEdit.new()
var paused := false
var ticks := 0
var angle := 0.65
var refresh := 0.0
var touch := -1
var faces := 0

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(PACK)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_reload()
	add_child(terrain)
	add_child(camera)
	camera.current = true
	camera.far = 140.0
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-52, -30, 0)
	add_child(light)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color("#d5e7ff")
	world.environment.ambient_light_energy = 0.65
	add_child(world)
	_create_hud()
	if worker.start(_build_data) != OK:
		_install_mesh(_build_data())
	_position_camera()

func _build_data() -> Dictionary:
	return Terrain.mesh_data(Terrain.sample())

func _install_mesh(data: Dictionary) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = data.vertices
	arrays[Mesh.ARRAY_NORMAL] = data.normals
	var uvs := PackedVector2Array()
	uvs.resize(data.vertices.size())
	for i in uvs.size():
		uvs[i] = resources.uv(data.tiles[i], data.corners[i])
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	terrain.mesh = mesh
	faces = uvs.size() / 6

func _reload() -> void:
	resources.reload(PACK)
	material.albedo_texture = resources.atlas

func _physics_process(delta: float) -> void:
	if not paused:
		ticks += 1
		angle += delta * 0.14

func _process(delta: float) -> void:
	if worker.is_started() and not worker.is_alive():
		_install_mesh(worker.wait_to_finish())
	_position_camera()
	refresh += delta
	if refresh >= 0.5:
		refresh = 0.0
		status.text = "VOXEL FOUNDRY / ALPHA 0.1.0\n%d FPS   CPU %s   RAM %s\nTick %d   Faces %d   Pack %d/%d" % [
			Engine.get_frames_per_second(), monitor.cpu_load(), monitor.ram_usage(),
			ticks, faces, resources.imported, Resources.KEYS.size()
		]

func _position_camera() -> void:
	camera.position = Vector3(cos(angle) * 32, 24, sin(angle) * 32)
	camera.look_at(Vector3(0, 1, 0))

func _create_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := VBoxContainer.new()
	panel.position = Vector2(18, 18)
	layer.add_child(panel)
	status.add_theme_color_override("font_shadow_color", Color.BLACK)
	status.add_theme_constant_override("shadow_offset_x", 1)
	status.add_theme_constant_override("shadow_offset_y", 1)
	panel.add_child(status)
	var button := Button.new()
	button.text = "Console"
	button.custom_minimum_size = Vector2(110, 44)
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	button.pressed.connect(func(): console.visible = not console.visible)
	panel.add_child(button)
	panel.add_child(console)
	console.add_child(output)
	output.text = "help / pause / resume / reload / pack"
	console.add_child(command)
	command.custom_minimum_size = Vector2(280, 44)
	command.placeholder_text = "Enter command"
	command.text_submitted.connect(_run_command)
	console.hide()

func _run_command(value: String) -> void:
	command.clear()
	match value.strip_edges().to_lower():
		"help":
			output.text = "help / pause / resume / reload / pack"
		"pause":
			paused = true
			output.text = "Tick loop paused."
		"resume":
			paused = false
			output.text = "Tick loop resumed."
		"reload":
			_reload()
			output.text = "Loaded %d pack textures." % resources.imported
		"pack":
			output.text = ProjectSettings.globalize_path(PACK)
		_:
			output.text = "Unknown command."

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and not event.pressed and touch == event.index:
		touch = -1

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and touch == -1:
			touch = event.index
	elif event is InputEventScreenDrag and event.index == touch:
		angle -= event.screen_relative.x * 0.006
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		angle -= event.relative.x * 0.006

func _exit_tree() -> void:
	if worker.is_started():
		worker.wait_to_finish()
