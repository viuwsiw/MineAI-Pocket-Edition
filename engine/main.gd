extends Node3D

const Resources = preload("res://engine/resources.gd")
const Generator = preload("res://engine/world_generator.gd")
const ChunkStream = preload("res://engine/chunk_stream.gd")
const Player = preload("res://engine/player.gd")
const TouchControls = preload("res://engine/touch_controls.gd")
const Atmosphere = preload("res://engine/atmosphere.gd")
const OPAQUE = preload("res://engine/terrain_opaque.gdshader")
const TRANSPARENT = preload("res://engine/terrain_transparent.gdshader")
const Catalog = preload("res://engine/catalog.gd")
const Inventory = preload("res://engine/inventory.gd")
const Store = preload("res://engine/world_store.gd")
const ItemDrops = preload("res://engine/item_drops.gd")
const SessionUI = preload("res://engine/session_ui.gd")
const AUTOSAVE_SECONDS := 20.0
const COMMANDS := "help / pause / resume / reload / pack / seed N / goto X Z / cruise / overview / tile N / distance N / time 0..1 / save / worlds"
const Monitor = preload("res://engine/monitor.gd")
const PACK := "user://resource_pack"

var resources := Resources.new()
var monitor := Monitor.new()
var material := ShaderMaterial.new()
var water := ShaderMaterial.new()
var atmosphere := Atmosphere.new()
var player := Player.new()
var touch_enabled := OS.has_feature("mobile") and not OS.has_feature("windows")
var controls: TouchControls
var session := SessionUI.new()
var inventory := Inventory.new()
var store := Store.new()
var drops := ItemDrops.new()
var world_id := ""
var world_name := ""
var autosave_elapsed := 0.0
var hud := CanvasLayer.new()
var crosshair := Label.new()
var overview := false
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
	get_tree().auto_accept_quit = false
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
	stream.block_broken.connect(_drop_mined_block)
	drops.world = stream
	drops.surface = material
	add_child(drops)
	add_child(camera)
	player.world = stream
	player.position = _spawn_at(focus)
	add_child(player)
	player.camera.current = true
	_create_hud()
	overview_height = generator.column(0, 0).x
	_position_camera(0.0)
	_show_worlds()

func _reload() -> void:
	resources.reload(PACK)
	for surface in [material, water]:
		surface.set_shader_parameter("atlas", resources.atlas)
		surface.set_shader_parameter("tile_count", float(Resources.KEYS.size()))
	if session.is_inside_tree():
		_refresh_inventory()

func _set_distance(radius: int) -> void:
	stream.set_radius(radius)
	atmosphere.set_radius(stream.radius, Generator.SIZE)
	var far_distance := float((stream.radius + 2) * Generator.SIZE)
	camera.far = far_distance
	player.camera.far = far_distance

func _physics_process(delta: float) -> void:
	if world_id.is_empty() or paused:
		return
	ticks += 1
	atmosphere.tick(delta)
	if overview:
		angle += delta * 0.14
		if cruising:
			_shift_focus(Vector2(1.0, 0.35) * delta * 6.0)
		return
	var movement: Vector2 = player.joystick
	if _controlling_player():
		movement += Vector2(
			float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
			float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
		)
		if controls:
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
		if drops.step(delta, player, inventory):
			_refresh_inventory()

func _process(delta: float) -> void:
	if world_id.is_empty():
		return
	autosave_elapsed += delta
	if autosave_elapsed >= AUTOSAVE_SECONDS:
		_save_world()
	if not overview:
		focus = Vector2(player.position.x, player.position.z)
	stream.request(focus, world_seed)
	if overview:
		_position_camera(delta)
	atmosphere.position = camera.global_position if overview else player.camera.global_position
	player.update_target(_controlling_player())
	refresh += delta
	if refresh >= 0.5:
		refresh = 0.0
		var chunk := Generator.chunk_at(focus)
		status.text = "VOXEL FOUNDRY / ALPHA 0.5.0\n%d FPS   CPU %s   RAM %s\nTick %d   Chunks %d   Quads %d\nSeed %d   X %.0f   Z %.0f   Chunk %d, %d\nPack %d   Assets %d   Block %s" % [
			Engine.get_frames_per_second(), monitor.cpu_load(), monitor.ram_usage(),
			ticks, stream.chunks.size(), stream.faces, world_seed, focus.x, focus.y, chunk.x, chunk.y,
			resources.imported, resources.bundled, Catalog.name_of(inventory.item())
		]

func _spawn_at(point: Vector2) -> Vector3:
	return _spawn_for(generator, point)

func _spawn_for(world_generator: Generator, point: Vector2) -> Vector3:
	var x := floori(point.x)
	var z := floori(point.y)
	var surface := world_generator.column(x, z).x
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
	_update_interfaces()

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
	add_child(hud)
	if touch_enabled:
		controls = TouchControls.new()
		controls.player = player
		hud.add_child(controls)
		controls.look_drag.connect(player.look)
		controls.action_requested.connect(_edit)
	crosshair.text = "+"
	crosshair.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	crosshair.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.add_child(crosshair)
	var panel := VBoxContainer.new()
	panel.position = Vector2(18, 18)
	hud.add_child(panel)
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
	output.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	output.custom_minimum_size.x = 365
	console.add_child(command)
	command.custom_minimum_size = Vector2(280, 44)
	command.placeholder_text = "Enter command"
	command.text_submitted.connect(_run_command)
	console.hide()
	var overlay := CanvasLayer.new()
	overlay.layer = 2
	add_child(overlay)
	session.mobile = touch_enabled
	overlay.add_child(session)
	session.create_requested.connect(_create_from_form)
	session.open_requested.connect(_open_world)
	session.exit_requested.connect(_leave_world)
	session.slot_requested.connect(_select_slot)
	session.item_requested.connect(_bind_item)
	session.drop_requested.connect(_throw_item)
	session.inventory.visibility_changed.connect(_update_interfaces)
	_refresh_inventory()

func _toggle_console() -> void:
	console.visible = not console.visible
	if console.visible:
		session.show_inventory(false)
	_update_interfaces()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _controlling_player() -> bool:
	return not world_id.is_empty() and not overview and not console.visible and not session.inventory.visible

func _update_interfaces() -> void:
	var active := not world_id.is_empty()
	hud.visible = active
	status.visible = console.visible
	if controls:
		controls.reset_input()
		controls.visible = _controlling_player()
	crosshair.visible = _controlling_player()
	session.set_actions_enabled(active and not overview and not console.visible)
	if session.inventory.visible:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _edit(place: bool) -> void:
	if _controlling_player() and not paused:
		player.edit_block(place, inventory.item())

func _select_slot(slot: int) -> void:
	inventory.select(slot)
	_refresh_inventory()

func _bind_item(id: int) -> void:
	inventory.bind(id)
	_refresh_inventory()

func _refresh_inventory() -> void:
	session.update_inventory(inventory, resources.atlas)

func _drop_mined_block(id: int, cell: Vector3i) -> void:
	drops.spawn(id, Vector3(cell) + Vector3.ONE * 0.5, Vector3.UP * 1.4)

func _throw_item() -> void:
	if world_id.is_empty() or overview or console.visible or paused:
		return
	var direction := -player.camera.global_basis.z
	var point := player.camera.global_position
	if drops.spawn(inventory.item(), point, direction * 3.2 + Vector3.UP * 0.55):
		inventory.remove_one(inventory.item())
		_refresh_inventory()
		session.notify("Dropped " + Catalog.name_of(inventory.item()))
	else:
		session.notify("Item limit reached. Pick up items first.")

func _show_worlds(note := "") -> void:
	session.show_home(store.worlds(), note)
	_update_interfaces()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _create_from_form(name: String, seed_text: String) -> void:
	var title := name.strip_edges()
	var input := seed_text.strip_edges()
	if title.is_empty() or title.length() > Store.MAX_NAME:
		session.message.text = "Enter a world name of up to 40 characters."
		return
	if not input.is_empty() and not _valid_seed(input):
		session.message.text = "Enter a signed 32-bit seed."
		return
	var seed_value := randi_range(-2147483648, 2147483647) if input.is_empty() else input.to_int()
	_create_world(title, seed_value)

func _valid_seed(input: String) -> bool:
	return input.is_valid_int() and input.to_int() >= -2147483648 and input.to_int() <= 2147483647

func _create_world(title: String, seed_value: int, point := Vector2.ZERO) -> bool:
	if not world_id.is_empty() and not _save_world():
		return false
	var id := store.new_id()
	var next_generator := Generator.new(seed_value)
	var start := _spawn_for(next_generator, point)
	var data := store.blank(title, seed_value, start)
	var result := store.save(id, data)
	if result != OK:
		var note := "Cannot create world. " + error_string(result)
		session.message.text = note
		session.notify(note)
		return false
	_enter_world(id, data)
	return true

func _open_world(id: String) -> bool:
	if not world_id.is_empty() and world_id == id:
		return true
	var loaded := store.load_world(id)
	if loaded.data.is_empty():
		session.message.text = loaded.error
		return false
	if not world_id.is_empty() and not _save_world():
		return false
	_enter_world(id, loaded.data)
	if loaded.recovered:
		session.notify("Recovered the latest valid backup.")
	return true

func _enter_world(id: String, data: Dictionary) -> void:
	world_id = id
	world_name = data.name
	world_seed = int(data.seed)
	generator = Generator.new(world_seed)
	stream.reset_world(world_seed, data.edits)
	player.position = Vector3(data.position[0], data.position[1], data.position[2])
	player.rotation = Vector3(0, data.yaw, 0)
	player.camera.rotation = Vector3(data.pitch, 0, 0)
	player.velocity = Vector3.ZERO
	player.height = Player.CROUCH_HEIGHT if data.crouched else Player.STANDING_HEIGHT
	player.crouch = false
	player.sprint = false
	if controls:
		controls.clear_toggles()
	player.camera.position.y = player.height - 0.16
	player.grounded = false
	player.swimming = false
	player.set_flying(data.flying)
	if controls:
		controls.set_flight_indicator(player.flying)
	player.jump_requested = false
	focus = Vector2(player.position.x, player.position.z)
	overview = false
	cruising = false
	paused = false
	ticks = 0
	autosave_elapsed = 0.0
	atmosphere.phase = data.phase
	atmosphere.refresh()
	player.camera.make_current()
	inventory.restore(data.inventory)
	drops.restore(data.drops)
	_refresh_inventory()
	console.hide()
	session.show_game()
	_update_interfaces()

func _save_world() -> bool:
	autosave_elapsed = 0.0
	if world_id.is_empty():
		return true
	var point := player.position
	var data := {
		"name": world_name, "seed": world_seed, "generator": Store.GENERATOR_VERSION,
		"mode": "creative", "position": [point.x, point.y, point.z], "yaw": wrapf(player.rotation.y, -PI, PI),
		"pitch": clampf(player.camera.rotation.x, -1.55, 1.55), "phase": atmosphere.phase,
		"crouched": player.height < Player.STANDING_HEIGHT, "flying": player.flying,
		"inventory": inventory.pack(), "edits": stream.pack_edits(), "drops": drops.pack()
	}
	var result := store.save(world_id, data)
	if result != OK:
		var error := "World save failed. " + error_string(result)
		session.notify(error)
		output.text = error
	return result == OK

func _leave_world() -> bool:
	if not _save_world():
		return false
	world_id = ""
	stream.reset_world(world_seed)
	drops.restore([])
	console.hide()
	_show_worlds()
	return true

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		_save_world()
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		if _save_world():
			get_tree().quit()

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
			if words.size() != 2 or not _valid_seed(words[1]):
				output.text = "Usage: seed <signed 32-bit integer>"
			elif _create_world("Seed " + words[1], words[1].to_int(), focus):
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
			if words.size() == 2 and words[1].is_valid_int() and Catalog.item_exists(words[1].to_int()):
				_bind_item(words[1].to_int())
				output.text = "Selected " + Catalog.name_of(inventory.item())
			else:
				output.text = "Tile IDs: 0 grass, 2 dirt, 3 stone, 4 sand, 5 wood, 6 leaves, 7 water, 8 lava, 9 glass, 10 lamp"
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
		"save":
			if _save_world():
				output.text = "World saved."
		"worlds":
			_leave_world()
		_:
			output.text = "Unknown command."

func _input(event: InputEvent) -> void:
	if not touch_enabled and (event is InputEventScreenTouch or event is InputEventScreenDrag):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch and not event.pressed and touch == event.index:
		touch = -1

func _unhandled_input(event: InputEvent) -> void:
	if world_id.is_empty():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			if session.inventory.visible:
				session.show_inventory(false)
			elif console.visible:
				_toggle_console()
			else:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			return
		if not console.visible and not overview:
			if event.physical_keycode in range(KEY_1, KEY_8 + 1):
				_select_slot(event.physical_keycode - KEY_1)
			elif event.physical_keycode == KEY_I:
				session.show_inventory(not session.inventory.visible)
			elif event.physical_keycode == KEY_Q:
				_throw_item()
			elif event.physical_keycode == KEY_F and _controlling_player() and not paused:
				player.set_flying(not player.flying)
				session.notify("Flight on" if player.flying else "Flight off")
	if console.visible or session.inventory.visible:
		return
	if not overview:
		_handle_desktop_input(event)
		return
	if not touch_enabled and (event is InputEventScreenTouch or event is InputEventScreenDrag):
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
