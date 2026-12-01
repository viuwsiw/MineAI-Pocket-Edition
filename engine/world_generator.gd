extends RefCounted

const Terrain = preload("res://engine/terrain.gd")
const Light = preload("res://engine/voxel_light.gd")
const SIZE := 16
const MIN_Y := -16
const MAX_Y := 47
const SECTION_COUNT := 4
const WORLD_LIMIT := 1_000_000
const TREE_RADIUS := 2
const WATER_LEVEL := 5
const AIR := -1

enum Tile { GRASS, GRASS_SIDE, DIRT, STONE, SAND, WOOD, LEAVES, WATER, LAVA, GLASS, GLOW, WOOD_TOP }
const TRANSPARENT := [Tile.WATER, Tile.LAVA, Tile.GLASS]
const EMITTERS := {Tile.LAVA: 15, Tile.GLOW: 15}

enum Biome { MEADOW, WOODLAND, DUNES }

var elevation := FastNoiseLite.new()
var moisture := FastNoiseLite.new()
var vegetation := FastNoiseLite.new()

func _init(world_seed: int) -> void:
	elevation.seed = world_seed
	elevation.frequency = 0.021
	moisture.seed = world_seed ^ 0x2650791f
	moisture.frequency = 0.012
	vegetation.seed = world_seed ^ 0x4ab27f81
	vegetation.frequency = 0.93
	vegetation.fractal_type = FastNoiseLite.FRACTAL_NONE

static func chunk_at(position: Vector2) -> Vector2i:
	return Vector2i(floori(position.x / SIZE), floori(position.y / SIZE))

func column(x: int, z: int) -> Vector2i:
	var wetness := moisture.get_noise_2d(x, z)
	var biome := Biome.MEADOW
	if wetness < -0.16:
		biome = Biome.DUNES
	elif wetness > 0.12:
		biome = Biome.WOODLAND
	var relief := elevation.get_noise_2d(x, z)
	var detail := elevation.get_noise_2d(x * 3 + 73, z * 3 - 61)
	return Vector2i(8 + roundi(relief * 14.0 + detail * 3.0), biome)

func generate(coord: Vector2i, edits: Dictionary = {}) -> Dictionary:
	var origin := coord * SIZE
	var bounds := Rect2i(origin, Vector2i(SIZE, SIZE))
	var halo := bounds.grow(Light.HALO)
	var mesh_halo := bounds.grow(1)
	var ground := {}
	var cells := {}
	var columns := {}
	var growth_bounds := halo.grow(TREE_RADIUS)
	for z in range(growth_bounds.position.y, growth_bounds.end.y):
		for x in range(growth_bounds.position.x, growth_bounds.end.x):
			var surface := column(x, z)
			columns[Vector2i(x, z)] = surface
			if halo.has_point(Vector2i(x, z)):
				ground[Vector2i(x, z)] = surface.x
			if not mesh_halo.has_point(Vector2i(x, z)):
				continue
			for y in range(MIN_Y, surface.x + 1):
				var tile := Tile.STONE
				if y >= surface.x - 3:
					tile = Tile.SAND if surface.y == Biome.DUNES else (Tile.GRASS if y == surface.x else Tile.DIRT)
				cells[Vector3i(x, y, z)] = tile
			for y in range(surface.x + 1, WATER_LEVEL + 1):
				cells[Vector3i(x, y, z)] = Tile.WATER
	for origin_cell: Vector2i in columns:
		var surface: Vector2i = columns[origin_cell]
		var distribution := vegetation.get_noise_2d(origin_cell.x, origin_cell.y)
		if surface.y == Biome.WOODLAND and distribution > 0.65:
			_plant_tree(cells, halo, columns, origin_cell, surface.x)
		elif surface.y == Biome.MEADOW and distribution > 0.67 and surface.x >= WATER_LEVEL and halo.has_point(origin_cell):
			var shrub := Vector3i(origin_cell.x, surface.x + 1, origin_cell.y)
			if not cells.has(shrub):
				cells[shrub] = Tile.LEAVES
	for cell: Vector3i in edits:
		if not halo.has_point(Vector2i(cell.x, cell.z)):
			continue
		if edits[cell] == AIR:
			cells.erase(cell)
		else:
			cells[cell] = edits[cell]
	var sections: Array[PackedByteArray] = []
	for section in SECTION_COUNT:
		var blocks := PackedByteArray()
		blocks.resize(SIZE * SIZE * SIZE)
		sections.append(blocks)
	var local := {}
	var water := {}
	for cell: Vector3i in cells:
		if not bounds.has_point(Vector2i(cell.x, cell.z)):
			continue
		var offset := Vector3i(cell.x - origin.x, cell.y - MIN_Y, cell.z - origin.y)
		var section := offset.y >> 4
		var index := (offset.y & 15) * SIZE * SIZE + offset.z * SIZE + offset.x
		sections[section][index] = cells[cell] + 1
		if cells[cell] in [Tile.WATER, Tile.GLASS]:
			water[cell] = cells[cell]
		else:
			local[cell] = cells[cell]
	var light := Light.new(halo, MIN_Y, MAX_Y + 1, cells, TRANSPARENT, EMITTERS, ground, edits)
	var mesh_origin := Vector3(origin.x, 0, origin.y)
	return {
		"coord": coord, "sections": sections,
		"mesh": Terrain.mesh_data(local, cells, mesh_origin, MIN_Y, TRANSPARENT, light),
		"water": Terrain.mesh_data(water, cells, mesh_origin, MIN_Y, TRANSPARENT, light, true)
	}

func _plant_tree(cells: Dictionary, halo: Rect2i, columns: Dictionary, root: Vector2i, height: int) -> void:
	for y in range(height + 1, height + 5):
		var trunk := Vector3i(root.x, y, root.y)
		if halo.has_point(root) and y > WATER_LEVEL and cells.get(trunk, Tile.LEAVES) == Tile.LEAVES:
			cells[trunk] = Tile.WOOD
	for y in range(height + 3, height + 6):
		var radius := 1 if y == height + 5 else TREE_RADIUS
		for dz in range(-radius, radius + 1):
			for dx in range(-radius, radius + 1):
				if absi(dx) + absi(dz) > radius + 1:
					continue
				var position := root + Vector2i(dx, dz)
				if not halo.has_point(position):
					continue
				var surface: Vector2i = columns[position]
				if y <= maxi(surface.x, WATER_LEVEL):
					continue
				var leaf := Vector3i(position.x, y, position.y)
				if not cells.has(leaf):
					cells[leaf] = Tile.LEAVES
