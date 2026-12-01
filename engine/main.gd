extends Node3D

const Resources = preload("res://engine/resources.gd")
const Generator = preload("res://engine/world_generator.gd")
const ChunkStream = preload("res://engine/chunk_stream.gd")
const Player = preload("res://engine/player.gd")
const TouchControls = preload("res://engine/touch_controls.gd")
const Atmosphere = preload("res://engine/atmosphere.gd")
const OPAQUE = preload("res://engine/terrain_opaque.gdshader")
const TRANSPARENT = preload("res://engine/terrain_transparent.gdshader")
const COMMANDS := "help / pause / resume / reload / pack / seed N / goto X Z / cruise / overview / tile N / distance N / time 0..1"
const Monitor = preload("res://engine/monitor.gd")
const PACK := "user://resource_pack"

var resources := Resources.new()
var monitor := Monitor.new()
var material := ShaderMaterial.new()
var water := ShaderMaterial.new()
var atmosphere := Atmosphere.new()
var player := Player.new()
var controls := TouchControls.new()
var crosshair := Label.new()
var overview := false
var selected_tile := Generator.Tile.STONE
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
	material.shader = OPAQUE
	water.shader = TRANSPARENT
	atmosphere.materials.assign([material, water])
	add_child(atmosphere)
	_set_distance(ChunkStream.RADIUS)
	_reload()
	stream.material = material
	stream.water_material = water
	add_child(stream)
	add_child(camera)
	player.world = stream
	player.position = _spawn_at(focus)
	add_child(player)
	player.camera.current = true
	_create_hud()
	overview_height = generator.column(0, 0).x
	_position_camera(0.0)

func _reload() -> void:
	resources.reload(PACK)
	for surface in [material, water]:
		surface.set_shader_parameter("atlas", resources.atlas)
		surface.set_shader_parameter("tile_count", float(Resources.KEYS.size()))

func _set_distance(radius: int) -> void:
	stream.set_radius(radius)
	atmosphere.set_radius(stream.radius, Generator.SIZE)
	var far_distance := float((stream.radius + 2) * Generator.SIZE)
	camera.far = far_distance
	player.camera.far = far_distance

func _physics_process(delta: float) -> void:
	if paused:
		return
	ticks += 1
	atmosphere.tick(delta)
	if overview:
		angle += delta * 0.14
		if cruising:
			_shift_focus(Vector2(1.0, 0.35) * delta * 6.0)
		return
	var movement: Vector2 = player.joystick
	if not console.visible:
		movement += Vector2(
			float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
			float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
		)
		controls.update_jump()
		if Input.is_physical_key_pressed(KEY_SPACE):
			player.jump_requested = true
		var touch_sprint: bool = player.sprint
		var touch_crouch: bool = player.crouch
		player.sprint = touch_sprint or Input.is_physical_key_pressed(KEY_SHIFT)
		player.crouch = touch_crouch or Input.is_physical_key_pressed(KEY_CTRL)
		player.step(delta, movement.limit_length())
		player.sprint = touch_sprint
		player.crouch = touch_crouch

func _process(delta: float) -> void:
	if not overview:
		focus = Vector2(player.position.x, player.position.z)
	stream.request(focus, world_seed)
	if overview:
		_position_camera(delta)
	atmosphere.position = camera.global_position if overview else player.camera.global_position
	player.update_target(not overview and not console.visible)
	refresh += delta
	if refresh >= 0.5:
		refresh = 0.0
		var chunk := Generator.chunk_at(focus)
		status.text = "VOXEL FOUNDRY / ALPHA 0.4.0\n%d FPS   CPU %s   RAM %s\nTick %d   Chunks %d   Quads %d\nSeed %d   X %.0f   Z %.0f   Chunk %d, %d\nPack %d   Assets %d   Block %s" % [
			Engine.get_frames_per_second(), monitor.cpu_load(), monitor.ram_usage(),
			ticks, stream.chunks.size(), stream.faces, world_seed, focus.x, focus.y, chunk.x, chunk.y,
			resources.imported, resources.bundled, Resources.KEYS[selected_tile]
		]

func _spawn_at(point: Vector2) -> Vector3:
	var x := floori(point.x)
	var z := floori(point.y)
	var surface := generator.column(x, z).x
	return Vector3(
		clampf(x + 0.5, -Generator.WORLD_LIMIT + 0.5, Generator.WORLD_LIMIT - 0.5),
		maxf(surface + 7, Generator.WATER_LEVEL + 2),
		clampf(z + 0.5, -Generator.WORLD_LIMIT + 0.5, Generator.WORLD_LIMIT - 0.5)
	)

func _teleport(point: Vector2) -> void:
	focus = point
	player.position = _spawn_at(point)
	player.velocity = Vector3.ZERO
	player.grounded = false
	overview_height = generator.column(floori(focus.x), floori(focus.y)).x

func _set_overview(enabled: bool) -> void:
	overview = enabled
	focus = Vector2(player.position.x, player.position.z) if enabled else focus
	if enabled:
		camera.make_current()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		_teleport(focus)
		player.camera.make_current()
	controls.reset_input()
	controls.visible = not enabled and not console.visible
	crosshair.visible = controls.visible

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
	controls.player = player
	layer.add_child(controls)
	controls.look_drag.connect(player.look)
	controls.action_requested.connect(_edit)
	crosshair.text = "+"
	crosshair.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	crosshair.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(crosshair)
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
	button.pressed.connect(_toggle_console)
	panel.add_child(button)
	panel.add_child(console)
	console.add_child(output)
	output.text = COMMANDS
	console.add_child(command)
	command.custom_minimum_size = Vector2(280, 44)
	command.placeholder_text = "Enter command"
	command.text_submitted.connect(_run_command)
	console.hide()

func _toggle_console() -> void:
	console.visible = not console.visible
	controls.reset_input()
	controls.visible = not console.visible and not overview
	crosshair.visible = controls.visible
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _edit(place: bool) -> void:
	if not overview and not paused and not console.visible:
		player.edit_block(place, selected_tile)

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
				_teleport(focus)
				output.text = "World seed: %d" % world_seed
		"goto":
			if words.size() != 3 or not words[1].is_valid_int() or not words[2].is_valid_int():
				output.text = "Usage: goto <integer x> <integer z>"
			else:
				var boundary := Vector2.ONE * Generator.WORLD_LIMIT
				_teleport(Vector2(words[1].to_int(), words[2].to_int()).clamp(-boundary, boundary))
				output.text = "Moved to %.0f, %.0f" % [focus.x, focus.y]
		"cruise":
			if not overview:
				_set_overview(true)
			cruising = not cruising
			output.text = "Cruise %s" % ("enabled" if cruising else "disabled")
		"overview":
			_set_overview(not overview)
		"tile":
			if words.size() == 2 and words[1].is_valid_int() and words[1].to_int() in [0, 2, 3, 4, 5, 6, 8, 9, 10]:
				selected_tile = words[1].to_int()
				output.text = "Selected " + Resources.KEYS[selected_tile]
			else:
				output.text = "Tile IDs: 0 grass, 2 dirt, 3 stone, 4 sand, 5 wood, 6 leaves, 8 lava, 9 glass, 10 light"
		"distance":
			if words.size() == 2 and words[1].is_valid_int() and words[1].to_int() in range(1, ChunkStream.MAX_RADIUS + 1):
				_set_distance(words[1].to_int())
				output.text = "Render distance: %d chunks." % stream.radius
			else:
				output.text = "Usage: distance 1–%d" % ChunkStream.MAX_RADIUS
		"time":
			if words.size() == 2 and words[1].is_valid_float() and words[1].to_float() >= 0.0 and words[1].to_float() <= 1.0:
				atmosphere.phase = fposmod(words[1].to_float(), 1.0)
				atmosphere.refresh()
				output.text = "Day phase: %.2f" % atmosphere.phase
			else:
				output.text = "Usage: time 0–1 (0.25 midday, 0.75 midnight)"
		_:
			output.text = "Unknown command."

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and not event.pressed and touch == event.index:
		touch = -1

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if console.visible:
			_toggle_console()
		else:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	if console.visible:
		return
	if not overview:
		_handle_desktop_input(event)
		return
	if event is InputEventScreenTouch:
		if event.pressed and touch == -1:
			touch = event.index
	elif event is InputEventScreenDrag and event.index == touch:
		_drag(event.screen_relative)
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_drag(event.relative)

func _handle_desktop_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			if event.button_index == MOUSE_BUTTON_LEFT and not OS.has_feature("mobile"):
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		elif event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
			_edit(event.button_index == MOUSE_BUTTON_RIGHT)
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		player.look(event.screen_relative)
