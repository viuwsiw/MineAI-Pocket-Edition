extends Control

signal look_drag(relative: Vector2)
signal action_requested(place: bool)

var player: Node
var _stick := -1
var _look := -1
var _origin := Vector2.ZERO
var _offset := Vector2.ZERO
var _jump := false
var _jump_touch := -1
var _fly: Button
var _buttons := HBoxContainer.new()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_buttons)
	_buttons.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_buttons.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_buttons.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_buttons.offset_right = -20
	_buttons.offset_bottom = -18
	for title in ["Run", "Crouch", "Fly", "Jump", "Break", "Place"]:
		var button := Button.new()
		button.text = title
		button.custom_minimum_size = Vector2(57, 48)
		button.focus_mode = Control.FOCUS_NONE
		if OS.has_feature("mobile"):
			button.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_buttons.add_child(button)
		match title:
			"Run":
				button.toggle_mode = true
				button.toggled.connect(func(on: bool): player.sprint = on)
			"Crouch":
				button.toggle_mode = true
				button.toggled.connect(func(on: bool): player.crouch = on)
			"Fly":
				_fly = button
				button.toggle_mode = true
				button.toggled.connect(player.set_flying)
			"Jump":
				button.button_down.connect(func(): _jump = true; player.jump_requested = true)
				button.button_up.connect(func(): _jump = false)
			"Break":
				button.pressed.connect(func(): action_requested.emit(false))
			"Place":
				button.pressed.connect(func(): action_requested.emit(true))

func update_jump() -> void:
	if _jump:
		player.jump_requested = true

func set_flight_indicator(enabled: bool) -> void:
	_fly.set_pressed_no_signal(enabled)

func clear_toggles() -> void:
	for button: Button in _buttons.get_children():
		if button.toggle_mode:
			button.set_pressed_no_signal(false)

func reset_input() -> void:
	_stick = -1
	_look = -1
	_jump = false
	_jump_touch = -1
	_offset = Vector2.ZERO
	player.joystick = Vector2.ZERO
	queue_redraw()

func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventScreenTouch:
		return
	if event.pressed:
		for button: Button in _buttons.get_children():
			if button.get_global_rect().has_point(event.position):
				_activate_touch_button(button, event.index)
				get_viewport().set_input_as_handled()
				return
		return
	if event.index == _jump_touch:
		_jump_touch = -1
		_jump = false
	if event.index == _stick:
		_stick = -1
		_offset = Vector2.ZERO
		player.joystick = Vector2.ZERO
		queue_redraw()
	elif event.index == _look:
		_look = -1

func _activate_touch_button(button: Button, index: int) -> void:
	match button.text:
		"Run", "Crouch", "Fly":
			button.button_pressed = not button.button_pressed
		"Jump":
			_jump_touch = index
			_jump = true
			player.jump_requested = true
		"Break", "Place":
			action_requested.emit(button.text == "Place")

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch and event.pressed:
		if event.position.x < size.x * 0.46 and event.position.y > size.y * 0.42 and _stick == -1:
			_stick = event.index
			_origin = event.position
			queue_redraw()
		elif _look == -1:
			_look = event.index
	elif event is InputEventScreenDrag:
		if event.index == _stick:
			_offset = (event.position - _origin).limit_length(48.0)
			player.joystick = _offset / 48.0
			queue_redraw()
		elif event.index == _look:
			look_drag.emit(event.screen_relative)

func _draw() -> void:
	var center := _origin if _stick >= 0 else Vector2(94, size.y - 87)
	draw_circle(center, 43.0, Color(0.06, 0.10, 0.16, 0.40), true, -1, true)
	draw_arc(center, 43.0, 0.0, TAU, 48, Color(0.87, 0.93, 1.0, 0.54), 2.0, true)
	draw_circle(center + _offset, 16.0, Color(0.87, 0.93, 1.0, 0.64), true, -1, true)
