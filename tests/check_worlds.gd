extends SceneTree

const Avatar = preload("res://engine/player.gd")
const Catalog = preload("res://engine/catalog.gd")
const Generator = preload("res://engine/world_generator.gd")
const Inventory = preload("res://engine/inventory.gd")
const Store = preload("res://engine/world_store.gd")
const Scene = preload("res://main.tscn")

var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", label)

func _run() -> void:
	var path := "user://world-test-" + Crypto.new().generate_random_bytes(6).hex_encode()
	var store := Store.new(path)
	_test_storage(Store.new(path.path_join("storage")))
	_test_inventory()
	await _test_game(store)
	_remove_tree(path)
	print("World checks: %d failures." % failures)
	quit(1 if failures else 0)

func _test_storage(store: Store) -> void:
	check(store.worlds().is_empty(), "fresh store has no worlds")
	var id := store.new_id()
	var state := store.blank("First world", -31337, Vector3(0.5, 15, 0.5))
	check(store.save("../outside", state) == ERR_INVALID_DATA, "world IDs cannot escape the root")
	check(store.save(id, state) == OK, "commit first snapshot")
	state.phase = 0.64
	state.edits = [[0, 25, 0, Catalog.WOOD_Z], [1, 25, 1, Generator.AIR]]
	check(store.save(id, state) == OK, "commit second snapshot")
	var directory := store.root.path_join(id)
	_write(directory.path_join("save.tmp"), "{partial")
	var value := store.load_world(id)
	check(value.data.get("phase") == 0.64 and not value.recovered, "incomplete staging never replaces committed data")
	DirAccess.remove_absolute(directory.path_join("save.tmp"))
	DirAccess.make_dir_absolute(directory.path_join("save.tmp"))
	check(store.save(id, state) != OK, "failed staging write propagates")
	check(store.load_world(id).data.get("phase") == 0.64, "failed write preserves newest committed snapshot")
	DirAccess.remove_absolute(directory.path_join("save.tmp"))
	_write(directory.path_join("save1.json"), "corrupted")
	value = store.load_world(id)
	check(value.recovered and value.data.get("phase") == 0.18, "corruption restores previous snapshot")
	check(store.save(id, state) == OK and not store.load_world(id).recovered, "next save repairs redundant slot")
	state.edits = [[0, 25, 0, 11]]
	check(store.save(id, state) == ERR_INVALID_DATA, "texture-only ID cannot enter world data")
	_write(directory.path_join("save1.json"), '{"schema":2}')
	check(store.load_world(id).data.is_empty(), "newer schema requires a newer reader")
	state.edits = []
	check(store.save(id, state) == ERR_UNAVAILABLE, "old reader cannot overwrite newer schema")
	check(FileAccess.get_file_as_string(directory.path_join("save1.json")) == '{"schema":2}', "future slot stays intact")

func _test_inventory() -> void:
	var inventory := Inventory.new()
	inventory.select(4)
	inventory.bind(Generator.Tile.GLASS)
	check(inventory.item() == Generator.Tile.GLASS, "assign selected quick slot")
	check(inventory.collect(Generator.Tile.GLASS, 100) == 64, "stack capacity")
	check(inventory.collect(Generator.Tile.GLASS, 1) == 0, "full stack refuses pickup")
	inventory.remove_one(Generator.Tile.GLASS)
	var restored := Inventory.new()
	restored.restore(inventory.pack())
	check(restored.stock[Generator.Tile.GLASS] == 63 and restored.selected == 4, "stock and selected slot round trip")

func _test_game(store: Store) -> void:
	var scene := Scene.instantiate()
	scene.store = store
	root.add_child(scene)
	await process_frame
	check(scene.world_id.is_empty() and scene.session.home.visible and scene.stream.chunks.is_empty(), "launch opens world menu")
	check(scene.controls == null and not scene.touch_enabled, "desktop has no touch-control node")
	check(ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch.windows") == false, "Windows touch-to-mouse override")
	if DisplayServer.get_name() != "headless":
		var path := OS.get_environment("FOUNDRY_MENU_SCREENSHOT")
		if not path.is_empty():
			await RenderingServer.frame_post_draw
			check(root.get_texture().get_image().save_png(path) == OK, "world menu screenshot generated")
	scene.session.create_requested.emit("", "777")
	check(scene.world_id.is_empty() and not scene.session.message.text.is_empty(), "world name is required")
	scene.session.create_requested.emit("Garden", "777")
	check(not scene.world_id.is_empty(), "create action enters the world")
	if scene.world_id.is_empty():
		scene.free()
		return
	var first: String = scene.world_id
	await _wait_center(scene)
	scene.session.slot_requested.emit(2)
	scene.session.show_inventory(true)
	check(scene.session.inventory.visible and not scene.crosshair.visible, "inventory captures gameplay input")
	scene.session.item_requested.emit(Generator.Tile.GLASS)
	check(scene.inventory.selected == 2 and scene.inventory.item() == Generator.Tile.GLASS, "catalog fills selected hotbar slot")
	if DisplayServer.get_name() != "headless":
		scene.player.rotation.y = -2.35
		scene.player.camera.rotation.x = -0.57
		var path := OS.get_environment("FOUNDRY_INVENTORY_SCREENSHOT")
		if not path.is_empty():
			await process_frame
			await RenderingServer.frame_post_draw
			check(root.get_texture().get_image().save_png(path) == OK, "inventory screenshot generated")
	scene.session.show_inventory(false)
	var cell := Vector3i(3, 35, 3)
	check(scene.stream.set_block(cell, Catalog.WOOD_X), "oriented log placed")
	scene.player.position = Vector3(0.5, 34, 0.5)
	var flight := InputEventKey.new()
	flight.physical_keycode = KEY_F
	flight.pressed = true
	scene._unhandled_input(flight)
	scene.player.jump_requested = true
	scene.player.step(1.0 / 60.0, Vector2.ZERO)
	check(scene.player.flying and scene.player.position.y > 34.0, "desktop flight key and ascent")
	scene.player.crouch = true
	var altitude: float = scene.player.position.y
	scene.player.step(1.0 / 60.0, Vector2.ZERO)
	check(scene.player.position.y < altitude, "Creative flight can descend")
	scene.player.crouch = false
	scene.player.position = Vector3(0.5, 34, 0.5)
	scene.player.rotation.y = -0.5
	scene.player.camera.rotation.x = 0.21
	scene.atmosphere.phase = 0.62
	scene.session.drop_requested.emit()
	check(scene.drops.items.size() == 1, "hotbar can throw a Creative item")
	var loose: Dictionary = scene.drops.items[0]
	loose.delay = 0.0
	loose.node.position = scene.player.position + Vector3.UP * 0.65
	check(scene.drops.step(1.0 / 60.0, scene.player, scene.inventory), "nearby item is picked up")
	check(scene.inventory.stock.get(Generator.Tile.GLASS) == 1 and scene.drops.items.is_empty(), "pickup increases stock")
	scene.session.drop_requested.emit()
	check(not scene.inventory.stock.has(Generator.Tile.GLASS), "drop transfers collected stock")
	check(scene.stream.break_block(cell) and scene.drops.items.size() == 2, "breaking blocks produces a collectible item")
	check(scene.drops.items[1].id == Catalog.WOOD, "horizontal log drops the canonical item")
	check(scene.stream.set_block(cell, Catalog.WOOD_Z), "replace with alternate saved state")
	scene.player.height = Avatar.CROUCH_HEIGHT
	scene.autosave_elapsed = 19.999
	scene._process(0.01)
	var autosaved := store.load_world(first)
	check(autosaved.data.get("position") == [0.5, 34.0, 0.5], "periodic save persisted position")
	check(autosaved.data.get("drops", []).size() == 2, "periodic save persisted loose items")
	check(autosaved.data.get("crouched") == true, "crouched height serialized")
	scene.session.exit_requested.emit()
	check(scene.session.home.visible and scene.world_id.is_empty(), "exit saves and returns to menu")
	scene.session.create_requested.emit("Second garden", "777")
	check(scene.world_id != first and scene.stream.edits.is_empty() and scene.drops.items.is_empty(), "same seed worlds are isolated")
	scene.session.exit_requested.emit()
	scene.session.open_requested.emit(first)
	check(scene.world_id == first and scene.player.position == Vector3(0.5, 34, 0.5), "reopen restores player")
	check(is_equal_approx(scene.player.camera.rotation.x, 0.21) and is_equal_approx(scene.atmosphere.phase, 0.62), "camera and sky restored")
	check(scene.player.height == Avatar.CROUCH_HEIGHT and scene.player.flying, "load preserves crouching bounds and flight mode")
	check(scene.stream.block_at(cell) == Catalog.WOOD_Z, "world restores oriented block state")
	check(scene.inventory.item() == Generator.Tile.GLASS and scene.drops.items.size() == 2, "world restores slots and drops")
	await _wait_center(scene)
	check(scene.stream.block_at(cell) == Catalog.WOOD_Z, "streaming preserves restored state")
	scene.free()

func _wait_center(scene: Node) -> void:
	var deadline := Time.get_ticks_msec() + 4000
	while not scene.stream.chunks.has(Vector2i.ZERO) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(scene.stream.chunks.has(Vector2i.ZERO), "center chunk arrived")

func _write(path: String, data: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(data)
	file.close()

func _remove_tree(path: String) -> void:
	for child in DirAccess.get_directories_at(path):
		_remove_tree(path.path_join(child))
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)
