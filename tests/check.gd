extends SceneTree

const Terrain = preload("res://engine/terrain.gd")
const Generator = preload("res://engine/world_generator.gd")
const ChunkStream = preload("res://engine/chunk_stream.gd")
const Resources = preload("res://engine/resources.gd")
const Scene = preload("res://main.tscn")

var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", label)

func _run() -> void:
	_test_generation()
	var single := Terrain.mesh_data({Vector3i.ZERO: 0})
	var pair := Terrain.mesh_data({Vector3i.ZERO: 0, Vector3i.RIGHT: 3})
	check(single.vertices.size() == 36, "six exposed faces")
	check(pair.vertices.size() == 60, "adjacent faces removed")
	for i in range(0, single.vertices.size(), 3):
		var a: Vector3 = single.vertices[i + 1] - single.vertices[i]
		var b: Vector3 = single.vertices[i + 2] - single.vertices[i]
		check(a.cross(b).dot(single.normals[i]) < 0, "Godot clockwise face winding")
	check(single.tiles[0] == 1 and single.tiles[12] == 0 and single.tiles[18] == 2, "face textures")
	_test_pack()
	var scene := Scene.instantiate()
	root.add_child(scene)
	var started_loading := Time.get_ticks_usec()
	var target_count := (ChunkStream.RADIUS * 2 + 1) ** 2
	await _wait_for_chunks(scene, target_count)
	var initial: Dictionary = scene.stream.chunks.get(Vector2i.ZERO, {})
	check(not initial.is_empty() and scene.player.camera.current, "primary scene has origin mesh and active player camera")
	print("Initial streaming: %d chunks, %d faces, %.2f ms" % [
		scene.stream.chunks.size(), scene.stream.faces, (Time.get_ticks_usec() - started_loading) / 1000.0
	])
	scene._run_command("pause")
	var tick: int = scene.ticks
	await create_timer(0.15).timeout
	check(scene.ticks == tick, "console pause")
	scene._run_command("resume")
	await create_timer(0.15).timeout
	check(scene.ticks > tick, "console resume")
	var atlas: ImageTexture = scene.material.albedo_texture
	scene._run_command("reload")
	check(scene.material.albedo_texture != atlas, "console applies fresh atlas")
	check(scene.resources.bundled == 7, "seven uploaded assets loaded")
	scene._run_command("overview")
	var drag := InputEventScreenDrag.new()
	drag.index = 2
	drag.screen_relative = Vector2(32, 0)
	var press := InputEventScreenTouch.new()
	press.index = 2
	press.pressed = true
	var angle: float = scene.angle
	scene._unhandled_input(press)
	scene._unhandled_input(drag)
	check(scene.angle < angle, "touch drag rotates camera")
	var original_focus: Vector2 = scene.focus
	drag.screen_relative = Vector2(0, 60)
	scene._unhandled_input(drag)
	check(scene.focus.distance_to(original_focus) > 5.0, "vertical swipe travels across world")
	scene._input(InputEventScreenTouch.new())
	scene._run_command("goto -513 1024")
	await process_frame
	await process_frame
	var remote := Vector2i(-33, 64)
	check(not scene.stream.chunks.has(Vector2i.ZERO), "old chunks are unloaded after jump")
	scene._run_command("seed -42")
	await _wait_for_chunks(scene, target_count)
	check(scene.stream.chunks.has(remote), "negative-coordinate chunk loads")
	if scene.stream.chunks.has(remote):
		check(scene.stream.chunks[remote].sections == Generator.new(-42).generate(remote).sections, "in-flight pre-seed work is discarded")
	scene._run_command("seed 2147483648")
	check(scene.world_seed == -42, "out-of-range seed rejected")
	scene._run_command("seed 2026")
	scene._run_command("goto 0 0")
	await _wait_for_chunks(scene, target_count)
	if scene.stream.chunks.has(Vector2i.ZERO) and not initial.is_empty():
		check(scene.stream.chunks[Vector2i.ZERO].sections == initial.sections, "revisited chunks reproduce stored blocks")
	scene._run_command("cruise")
	await create_timer(0.2).timeout
	check(scene.focus.length() > 0.1, "cruise moves focus")
	scene._run_command("cruise")
	var face_total := 0
	for entry: Dictionary in scene.stream.chunks.values():
		face_total += entry.faces
	check(face_total == scene.stream.faces, "face counters match resident chunks")
	scene._run_command("overview")
	scene._run_command("pause")
	_test_player(scene)
	var updated := Vector3i(3, 31, 3)
	var update_deadline := Time.get_ticks_msec() + 3000
	while scene.stream._dirty.has(Vector2i.ZERO) and Time.get_ticks_msec() < update_deadline:
		await process_frame
	check(not scene.stream._dirty.has(Vector2i.ZERO), "edited chunk was remeshed")
	var remeshed: Dictionary = scene.stream.chunks[Vector2i.ZERO]
	check(_block(remeshed, updated.x, updated.y, updated.z) == Generator.Tile.WATER + 1, "remeshed section incorporates edits")
	scene._run_command("goto 1024 1024")
	await _wait_for_chunks(scene, target_count)
	scene._run_command("goto 0 0")
	await _wait_for_chunks(scene, target_count)
	check(scene.stream.block_at(updated) == Generator.Tile.WATER, "edits survive unload and reload")
	scene._run_command("resume")
	if DisplayServer.get_name() != "headless":
		var started := Time.get_ticks_usec()
		var frames := Engine.get_process_frames()
		await create_timer(2.0).timeout
		print("Rendered FPS over sample: %.1f" % (
			(Engine.get_process_frames() - frames) * 1_000_000.0 / (Time.get_ticks_usec() - started)
		))
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		var green_pixels := 0
		for y in range(120, frame.get_height(), 4):
			for x in range(0, frame.get_width(), 4):
				var color := frame.get_pixel(x, y)
				if color.g > color.r + 0.06 and color.g > color.b + 0.06:
					green_pixels += 1
		check(green_pixels > 100, "rendered uploaded and tinted terrain below HUD")
		if OS.get_environment("FOUNDRY_SCREENSHOT") != "":
			check(frame.save_png(OS.get_environment("FOUNDRY_SCREENSHOT")) == OK, "screenshot saved")
	print("Scene telemetry: ", scene.monitor.ram_usage(), ", ", scene.monitor.cpu_load(), ", ", Engine.get_frames_per_second(), " FPS")
	scene.free()
	var early := Scene.instantiate()
	root.add_child(early)
	early.stream.request(Vector2.ZERO, 2026)
	early.free()
	print("Alpha checks: %d failures." % failures)
	quit(1 if failures else 0)

func _test_player(scene: Node) -> void:
	var player: Node = scene.player
	var world: Node = scene.stream
	for x in range(1, 7):
		for z in range(1, 7):
			check(world.set_block(Vector3i(x, 30, z), Generator.Tile.STONE), "test platform block placed")
	for y in [31, 32]:
		check(world.set_block(Vector3i(5, y, 3), Generator.Tile.STONE), "test wall block placed")
	player.position = Vector3(3.5, 33, 3.5)
	player.rotation = Vector3.ZERO
	player.camera.rotation = Vector3.ZERO
	for i in 90:
		player.step(1.0 / 60.0, Vector2.ZERO)
	check(player.grounded and is_equal_approx(roundf(player.position.y), 31.0), "gravity and floor collision")
	player.jump_requested = true
	player.step(1.0 / 60.0, Vector2.ZERO)
	check(player.velocity.y > 0, "jump launches grounded player")
	for i in 90:
		player.step(1.0 / 60.0, Vector2.ZERO)
	var controls: Node = scene.controls
	var touch := InputEventScreenTouch.new()
	touch.index = 3
	touch.pressed = true
	touch.position = Vector2(90, 445)
	controls._unhandled_input(touch)
	var drag := InputEventScreenDrag.new()
	drag.index = 3
	drag.position = touch.position - Vector2(0, 40)
	controls._unhandled_input(drag)
	check(player.joystick.y < -0.5, "touch joystick produces movement")
	touch.index = 7
	touch.position = Vector2(610, 190)
	controls._unhandled_input(touch)
	drag.index = 7
	drag.screen_relative = Vector2(21, 12)
	controls._unhandled_input(drag)
	check(player.rotation.y < 0 and player.camera.rotation.x < 0, "second touch aims while moving")
	controls.reset_input()
	check(player.joystick == Vector2.ZERO, "releasing controls clears joystick")
	player.rotation = Vector3.ZERO
	player.camera.rotation = Vector3.ZERO
	var start_z: float = player.position.z
	player.step(1.0 / 60.0, Vector2.UP)
	var walk: float = absf(player.position.z - start_z)
	player.sprint = true
	start_z = player.position.z
	player.step(1.0 / 60.0, Vector2.UP)
	check(absf(player.position.z - start_z) > walk, "sprint increases horizontal speed")
	player.sprint = false
	player.position.z = 3.5
	player.crouch = true
	player.step(1.0 / 60.0, Vector2.ZERO)
	check(is_equal_approx(player.height, 1.2), "crouch reduces collision height")
	player.crouch = false
	player.step(1.0 / 60.0, Vector2.ZERO)
	for i in 60:
		player.step(1.0 / 60.0, Vector2.RIGHT)
	check(player.position.x < 4.71 and player.position.x > 4.5, "wall blocks horizontal motion")
	player.position = Vector3(3.5, 31.01, 3.5)
	player.rotation.y = -PI * 0.5
	var hit: Dictionary = player.raycast(player.camera.global_position, -player.camera.global_basis.z)
	check(hit.get("cell") == Vector3i(5, 32, 3) and hit.get("normal") == Vector3i.LEFT, "voxel raycast finds wall and hit face")
	check(player.edit_block(true, Generator.Tile.WOOD), "place against selected face")
	check(world.block_at(Vector3i(4, 32, 3)) == Generator.Tile.WOOD, "placed block is queryable immediately")
	check(not player.edit_block(true, Generator.Tile.WOOD), "placement overlapping player is rejected")
	check(player.edit_block(false, Generator.Tile.STONE), "breaking selected block")
	check(world.block_at(Vector3i(4, 32, 3)) == Generator.AIR, "world edit removes voxel")
	check(world.set_block(Vector3i(3, 31, 3), Generator.Tile.WATER), "test water placed")
	player.velocity = Vector3.ZERO
	player.jump_requested = true
	player.step(1.0 / 60.0, Vector2.ZERO)
	check(player.swimming and player.velocity.y > 0.0, "water is traversable and jump input swims upward")
	scene._teleport(Vector2.ZERO)

func _wait_for_chunks(scene: Node, count: int) -> void:
	await process_frame
	await process_frame
	var deadline := Time.get_ticks_msec() + 10000
	while scene.stream.chunks.size() != count and Time.get_ticks_msec() < deadline:
		await process_frame
	check(scene.stream.chunks.size() == count, "view converges to bounded chunk count")

func _block(chunk: Dictionary, x: int, y: int, z: int) -> int:
	var offset := y - Generator.MIN_Y
	return chunk.sections[offset >> 4][((offset & 15) * 16 + z) * 16 + x]

func _test_generation() -> void:
	check(Generator.chunk_at(Vector2(-0.1, -16.1)) == Vector2i(-1, -2), "coordinates floor below zero")
	var generator := Generator.new(2026)
	var started := Time.get_ticks_usec()
	var left := generator.generate(Vector2i(-1, 0))
	var right := generator.generate(Vector2i.ZERO)
	print("Generation and meshing: %.2f ms per chunk (2-chunk sample)" % (
		(Time.get_ticks_usec() - started) / 2000.0
	))
	var reference := Generator.new(2026).generate(Vector2i.ZERO)
	check(right.sections == reference.sections and right.mesh.vertices == reference.mesh.vertices, "deterministic blocks and geometry")
	check(right.sections != Generator.new(-42).generate(Vector2i.ZERO).sections, "seed changes terrain")
	check(right.sections.size() == 4 and right.sections[0].size() == 4096, "four dense subchunks")
	check(_block(right, 0, Generator.MIN_Y, 0) == Generator.Tile.STONE + 1, "underground stone")
	var biomes := {}
	for z in range(-128, 128, 4):
		for x in range(-128, 128, 4):
			biomes[generator.column(x, z).y] = true
	check(biomes.size() == 3, "all three biomes sampled")
	var woodland := generator.generate(Vector2i(1, -1))
	var has_wood := false
	for blocks: PackedByteArray in woodland.sections:
		has_wood = has_wood or blocks.has(Generator.Tile.WOOD + 1)
	check(has_wood, "woodland produces trunks")
	_test_seam(left, right)

func _test_seam(left: Dictionary, right: Dictionary) -> void:
	var visible := {}
	for chunk in [left, right]:
		var positive: bool = chunk.coord.x < 0
		var normal := Vector3.RIGHT if positive else Vector3.LEFT
		var boundary := 16.0 if positive else 0.0
		for geometry in [chunk.mesh, chunk.water]:
			for i in range(0, geometry.vertices.size(), 6):
				var vertex: Vector3 = geometry.vertices[i]
				if vertex.x == boundary and geometry.normals[i] == normal:
					visible[Vector3i(1 if positive else -1, int(vertex.y) - 1, int(vertex.z) - int(positive))] = true
	for z in 16:
		for y in range(Generator.MIN_Y, Generator.MAX_Y + 1):
			var a := _block(left, 15, y, z)
			var b := _block(right, 0, y, z)
			var water := Generator.Tile.WATER + 1
			check(visible.has(Vector3i(1, y, z)) == (a > 0 and (b == 0 or (a != water and b == water))), "left-to-right seam face")
			check(visible.has(Vector3i(-1, y, z)) == (b > 0 and (a == 0 or (b != water and a == water))), "right-to-left seam face")

func _test_pack() -> void:
	var pack := "user://test_pack_%d" % OS.get_process_id()
	var texture_path := pack.path_join("textures")
	DirAccess.make_dir_recursive_absolute(texture_path)
	var image := Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	image.fill(Color.MAGENTA)
	check(image.save_png(texture_path.path_join("custom.png")) == OK, "PNG fixture saved")
	var tga := PackedByteArray([0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 1, 0, 24, 0, 0, 255, 0])
	tga.append_array(PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0]))
	tga.append_array("TRUEVISION-XFILE.".to_ascii_buffer())
	tga.append(0)
	var tga_file := FileAccess.open(texture_path.path_join("green.tga"), FileAccess.WRITE)
	tga_file.store_buffer(tga)
	tga_file.close()
	var manifest := FileAccess.open(texture_path.path_join("terrain_texture.json"), FileAccess.WRITE)
	manifest.store_string(JSON.stringify({"texture_data": {
		"grass_top": {"textures": ["textures/custom"]},
		"grass_side": {"textures": "textures/green.tga"},
		"dirt": {"textures": "textures/../custom"}
	}}))
	manifest.close()
	var resources := Resources.new()
	resources.reload(pack)
	var atlas: Image = resources.atlas.get_image()
	check(resources.imported == 2, "PNG and TGA imported")
	check(atlas.get_pixel(0, 0).is_equal_approx(Color.MAGENTA), "PNG atlas pixel")
	check(atlas.get_pixel(16, 0).is_equal_approx(Color.LIME), "TGA atlas pixel")
	resources.reload("")
	check(resources.imported == 0, "missing pack uses fallback")
	check(atlas.get_pixel(32, 0).is_equal_approx(resources.atlas.get_image().get_pixel(32, 0)), "invalid path uses fallback")
	for file in DirAccess.get_files_at(texture_path):
		DirAccess.remove_absolute(texture_path.path_join(file))
	DirAccess.remove_absolute(texture_path)
	DirAccess.remove_absolute(pack)
