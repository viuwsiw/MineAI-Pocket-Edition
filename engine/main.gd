extends Node3D

const Resources = preload("res://engine/resources.gd")
const Generator = preload("res://engine/world_generator.gd")
const ChunkStream = preload("res://engine/chunk_stream.gd")
const COMMANDS := "help / pause / resume / reload / pack / seed N / goto X Z / cruise"
const Monitor = preload("res://engine/monitor.gd")
const PACK := "user://resource_pack"

var resources := Resources.new()
var monitor := Monitor.new()
var material := StandardMaterial3D.new()
var stream := ChunkStream.new()
var camera := Camera3D.new()
var status := Label.new()
var console := VBoxContainer.new()
var output := Label.new()
var command := LineEdit.new()
var paused := false
var ticks := 0
var angle := 0.65
var refresh := 0.0
var touch := -1
var world_seed := 2026
var generator := Generator.new(world_seed)
var focus := Vector2.ZERO
var overview_height := 8.0
var cruising := false

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(PACK)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_reload()
	stream.material = material
	add_child(stream)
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
	overview_height = generator.column(0, 0).x
	_position_camera(0.0)

func _reload() -> void:
	resources.reload(PACK)
	material.albedo_texture = resources.atlas

func _physics_process(delta: float) -> void:
	if not paused:
		ticks += 1
		angle += delta * 0.14
		if cruising:
			_shift_focus(Vector2(1.0, 0.35) * delta * 6.0)

func _process(delta: float) -> void:
	stream.request(focus, world_seed)
	_position_camera(delta)
	refresh += delta
	if refresh >= 0.5:
		refresh = 0.0
		var chunk := Generator.chunk_at(focus)
		status.text = "VOXEL FOUNDRY / ALPHA 0.2.0\n%d FPS   CPU %s   RAM %s\nTick %d   Chunks %d   Faces %d   Pack %d/%d\nSeed %d   X %.0f   Z %.0f   Chunk %d, %d" % [
			Engine.get_frames_per_second(), monitor.cpu_load(), monitor.ram_usage(),
			ticks, stream.chunks.size(), stream.faces, resources.imported, Resources.KEYS.size(),
			world_seed, focus.x, focus.y, chunk.x, chunk.y
		]

func _position_camera(delta: float) -> void:
	var surface := generator.column(floori(focus.x), floori(focus.y))
	overview_height = lerpf(overview_height, surface.x, 1.0 - exp(-delta * 5.0))
	var target := Vector3(focus.x, overview_height, focus.y)
	camera.position = target + Vector3(cos(angle) * 17, 24, sin(angle) * 17)
	camera.look_at(target)

func _shift_focus(displacement: Vector2) -> void:
	var boundary := Vector2.ONE * Generator.WORLD_LIMIT
	focus = (focus + displacement).clamp(-boundary, boundary)

func _drag(relative: Vector2) -> void:
	angle -= relative.x * 0.006
	_shift_focus(Vector2(cos(angle), sin(angle)) * relative.y * 0.17)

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
	output.text = COMMANDS
	console.add_child(command)
	command.custom_minimum_size = Vector2(280, 44)
	command.placeholder_text = "Enter command"
	command.text_submitted.connect(_run_command)
	console.hide()

func _run_command(value: String) -> void:
	command.clear()
	var words := value.strip_edges().to_lower().split(" ", false)
	if words.is_empty():
		return
	match words[0]:
		"help":
			output.text = COMMANDS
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
		"seed":
			if words.size() != 2 or not words[1].is_valid_int() or words[1].to_int() < -2147483648 or words[1].to_int() > 2147483647:
				output.text = "Usage: seed <signed 32-bit integer>"
			else:
				world_seed = words[1].to_int()
				generator = Generator.new(world_seed)
				output.text = "World seed: %d" % world_seed
		"goto":
			if words.size() != 3 or not words[1].is_valid_int() or not words[2].is_valid_int():
				output.text = "Usage: goto <integer x> <integer z>"
			else:
				var boundary := Vector2.ONE * Generator.WORLD_LIMIT
				focus = Vector2(words[1].to_int(), words[2].to_int()).clamp(-boundary, boundary)
				overview_height = generator.column(floori(focus.x), floori(focus.y)).x
				output.text = "Moved to %.0f, %.0f" % [focus.x, focus.y]
		"cruise":
			cruising = not cruising
			output.text = "Cruise %s" % ("enabled" if cruising else "disabled")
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
		_drag(event.screen_relative)
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_drag(event.relative)
