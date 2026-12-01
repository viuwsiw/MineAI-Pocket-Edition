extends SceneTree

const Terrain = preload("res://engine/terrain.gd")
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
	var start := Time.get_ticks_usec()
	var cells := Terrain.sample()
	var data := Terrain.mesh_data(cells)
	print("Sample: %d blocks, %d faces, %.2f ms" % [
		cells.size(), data.vertices.size() / 6, (Time.get_ticks_usec() - start) / 1000.0
	])
	check(Terrain.sample() == cells, "stable sample")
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
	var deadline := Time.get_ticks_msec() + 2000
	while scene.faces == 0 and Time.get_ticks_msec() < deadline:
		await process_frame
	check(scene.faces == data.vertices.size() / 6, "worker mesh installed on main thread")
	check(scene.terrain.mesh != null and scene.camera.current, "primary scene has mesh and active camera")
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
		check(green_pixels > 100, "rendered green terrain below HUD")
		if OS.get_environment("FOUNDRY_SCREENSHOT") != "":
			check(frame.save_png(OS.get_environment("FOUNDRY_SCREENSHOT")) == OK, "screenshot saved")
	print("Scene telemetry: ", scene.monitor.ram_usage(), ", ", scene.monitor.cpu_load(), ", ", Engine.get_frames_per_second(), " FPS")
	scene.free()
	var early := Scene.instantiate()
	root.add_child(early)
	early.free()
	print("Alpha checks: %d failures." % failures)
	quit(1 if failures else 0)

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
