extends RefCounted

# A level-15 source can affect a visible face through up to 14 intervening cells.
const HALO := 15
const MAX_LEVEL := 15

var _origin: Vector3i
var _width: int
var _height: int
var _depth: int
var _layer: int
var _blocked := PackedByteArray()
var _sky := PackedByteArray()
var _block := PackedByteArray()

func _init(bounds: Rect2i, bottom: int, top: int, cells: Dictionary, clear_tiles: Array, emitters: Dictionary, ground: Dictionary = {}, edits: Dictionary = {}) -> void:
	_origin = Vector3i(bounds.position.x, bottom, bounds.position.y)
	_width = bounds.size.x
	_height = top - bottom + 1
	_depth = bounds.size.y
	_layer = _width * _depth
	var count := _layer * _height
	_blocked.resize(count)
	_sky.resize(count)
	_block.resize(count)
	for column: Vector2i in ground:
		var offset := column - bounds.position
		var first := offset.y * _width + offset.x
		var last := mini(ground[column] - bottom + 1, _height)
		for y in last:
			_blocked[y * _layer + first] = 1
	var block_queue := PackedInt32Array()
	for cell: Vector3i in cells:
		var tile: int = cells[cell]
		var index := _index(cell)
		if index < 0:
			continue
		_blocked[index] = int(tile not in clear_tiles)
		if emitters.has(tile):
			_block[index] = emitters[tile]
			block_queue.append(index)
	# Carved cells can be below ground, including outside the mesh halo.
	for cell: Vector3i in edits:
		if edits[cell] == -1:
			var index := _index(cell)
			if index >= 0:
				_blocked[index] = 0
	_propagate(_block, block_queue)
	_fill_sky()

func _index(cell: Vector3i) -> int:
	var local := cell - _origin
	if local.x < 0 or local.x >= _width or local.y < 0 or local.y >= _height or local.z < 0 or local.z >= _depth:
		return -1
	return local.y * _layer + local.z * _width + local.x

func sky_at(cell: Vector3i) -> int:
	var index := _index(cell)
	return _sky[index] if index >= 0 else (MAX_LEVEL if cell.y >= _origin.y + _height else 0)

func block_at(cell: Vector3i) -> int:
	var index := _index(cell)
	return _block[index] if index >= 0 else 0

func occludes(cell: Vector3i) -> bool:
	var index := _index(cell)
	return index >= 0 and _blocked[index] != 0

func _fill_sky() -> void:
	var first_sky := PackedInt32Array()
	first_sky.resize(_layer)
	for column in _layer:
		var y := _height - 1
		while y >= 0:
			var index := y * _layer + column
			if _blocked[index]:
				break
			_sky[index] = MAX_LEVEL
			y -= 1
		first_sky[column] = y + 1
	var queue := PackedInt32Array()
	for column in _layer:
		var start := first_sky[column]
		var x := column % _width
		var highest := start
		if x > 0:
			highest = maxi(highest, first_sky[column - 1])
		if x + 1 < _width:
			highest = maxi(highest, first_sky[column + 1])
		if column >= _width:
			highest = maxi(highest, first_sky[column - _width])
		if column + _width < _layer:
			highest = maxi(highest, first_sky[column + _width])
		for y in range(start, highest):
			queue.append(y * _layer + column)
	_propagate(_sky, queue)

func _propagate(levels: PackedByteArray, queue: PackedInt32Array) -> void:
	var head := 0
	while head < queue.size():
		var index := queue[head]
		head += 1
		var level := levels[index] - 1
		if level <= 0:
			continue
		var column := index % _layer
		var x := column % _width
		if x > 0:
			_spread(levels, queue, index - 1, level)
		if x + 1 < _width:
			_spread(levels, queue, index + 1, level)
		if column >= _width:
			_spread(levels, queue, index - _width, level)
		if column + _width < _layer:
			_spread(levels, queue, index + _width, level)
		if index >= _layer:
			_spread(levels, queue, index - _layer, level)
		if index + _layer < levels.size():
			_spread(levels, queue, index + _layer, level)

func _spread(levels: PackedByteArray, queue: PackedInt32Array, index: int, level: int) -> void:
	if not _blocked[index] and levels[index] < level:
		levels[index] = level
		queue.append(index)
