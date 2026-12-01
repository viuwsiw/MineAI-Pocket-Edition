extends Node3D

const CYCLE_SECONDS := 480.0
const SKY_SHADER = preload("res://engine/sky.gdshader")

var phase := 0.18
var cloud_time := 0.0
var daylight := 0.0
var sun_direction := Vector3.ZERO
var fog_color := Color.BLACK
var fog_start := 0.0
var fog_end := 0.0
var materials: Array[ShaderMaterial] = []
var _sky := ShaderMaterial.new()
var _since_refresh := 0.0

func _ready() -> void:
	_sky.shader = SKY_SHADER
	# A fullscreen sky does not need a radiance cubemap for the unshaded voxel materials.
	var mesh := QuadMesh.new()
	mesh.size = Vector2(2.0, 2.0)
	var background := MeshInstance3D.new()
	background.mesh = mesh
	background.material_override = _sky
	background.extra_cull_margin = 2.0
	background.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(background)
	refresh()

func tick(delta: float) -> void:
	phase = fposmod(phase + delta / CYCLE_SECONDS, 1.0)
	cloud_time += delta * 0.014
	_since_refresh += delta
	if _since_refresh >= 0.1:
		refresh()

func set_radius(radius: int, chunk_size: int) -> void:
	fog_end = radius * chunk_size - 1.0
	fog_start = fog_end * 0.50
	refresh()

func refresh() -> void:
	_since_refresh = 0.0
	var angle := phase * TAU
	sun_direction = Vector3(cos(angle), sin(angle), 0.24).normalized()
	daylight = smoothstep(-0.15, 0.22, sun_direction.y)
	var twilight := 1.0 - smoothstep(0.02, 0.32, absf(sun_direction.y))
	fog_color = Color("#181c36").lerp(Color("#9bc4e3"), daylight).lerp(Color("#c07c6d"), twilight * 0.55)
	var zenith := Color("#071129").lerp(Color("#4b8ad0"), daylight)
	var cloud_color := Color("#38445e").lerp(Color("#f4f4fa"), daylight)
	_sky.set_shader_parameter("horizon", fog_color)
	_sky.set_shader_parameter("zenith", zenith)
	_sky.set_shader_parameter("cloud_color", cloud_color)
	_sky.set_shader_parameter("cloud_time", cloud_time)
	_sky.set_shader_parameter("daylight", daylight)
	_sky.set_shader_parameter("sun_direction", sun_direction)
	for material in materials:
		material.set_shader_parameter("fog_color", fog_color)
		material.set_shader_parameter("fog_start", fog_start)
		material.set_shader_parameter("fog_end", fog_end)
		material.set_shader_parameter("daylight", daylight)
		material.set_shader_parameter("sun_direction", sun_direction)
