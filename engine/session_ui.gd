extends Control

signal create_requested(name: String, seed_text: String)
signal open_requested(id: String)
signal exit_requested
signal slot_requested(slot: int)
signal item_requested(id: int)
signal drop_requested

const Catalog = preload("res://engine/catalog.gd")
const Resources = preload("res://engine/resources.gd")
const LANDSCAPE = preload("res://assets/menu_landscape.webp")
const INK := Color("#172529")
const PANEL := Color("#25383a")
const PAPER := Color("#e8ecd7")
const COPPER := Color("#dfa175")

var mobile := false
var home := Control.new()
var inventory := Control.new()
var bar := HBoxContainer.new()
var message := Label.new()
var _worlds := VBoxContainer.new()
var _name := LineEdit.new()
var _seed := LineEdit.new()
var _catalog_buttons := {}
var _slots: Array[Button] = []
var _active_slot: Label
var _active_name: Label
var _active_count: Label
var _active_icon := TextureRect.new()
var _atlas: Texture2D
var _icons := {}
var _notice := Label.new()
var _inventory_button: Button

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = _make_theme()
	_build_home()
	_build_inventory()
	_build_bar()
	show_home([])

func show_home(worlds: Array[Dictionary], note := "") -> void:
	home.show()
	inventory.hide()
	bar.hide()
	_notice.hide()
	message.text = note
	for child in _worlds.get_children():
		_worlds.remove_child(child)
		child.queue_free()
	if worlds.is_empty():
		var empty := PanelContainer.new()
		empty.add_theme_stylebox_override("panel", _box(INK, Color("#415a57"), 20))
		var label := _label("No saved worlds", 17)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.add_child(label)
		_worlds.add_child(empty)
	for entry in worlds:
		var usable: bool = entry.error.is_empty()
		var summary := ""
		if usable:
			summary = "Seed %d" % int(entry.seed)
			if entry.get("recovered", false):
				summary += "  ·  Backup available"
		else:
			summary = entry.error
		var text: String = entry.name if usable else "Unavailable world"
		var button := _button(text + "\n" + summary)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size.y = 57
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.disabled = not usable
		button.tooltip_text = text + "\n" + summary
		if _atlas and usable:
			button.icon = _icon(0)
			button.expand_icon = true
			button.add_theme_constant_override("icon_max_width", 26)
		button.pressed.connect(open_requested.emit.bind(entry.id))
		_worlds.add_child(button)

func show_game() -> void:
	home.hide()
	inventory.hide()
	bar.show()
	_notice.hide()

func show_inventory(enabled: bool) -> void:
	inventory.visible = enabled
	_inventory_button.set_pressed_no_signal(enabled)

func notify(text: String) -> void:
	_notice.text = text
	_notice.visible = not text.is_empty()

func update_inventory(state: RefCounted, atlas: Texture2D) -> void:
	if atlas != _atlas:
		_atlas = atlas
		_icons.clear()
	for slot in _slots.size():
		var id: int = state.hotbar[slot]
		var button := _slots[slot]
		button.icon = _icon(id)
		button.set_pressed_no_signal(slot == state.selected)
		button.tooltip_text = "%d · %s" % [slot + 1, Catalog.name_of(id)]
		button.text = str(state.stock[id]) if state.stock.has(id) else ""
	for id: int in _catalog_buttons:
		var entry: Dictionary = _catalog_buttons[id]
		entry.icon.texture = _icon(id)
		var count: int = state.stock.get(id, 0)
		entry.label.text = "%s · %d" % [Catalog.name_of(id), count] if count else Catalog.name_of(id)
		entry.button.set_pressed_no_signal(id == state.item())
	_active_slot.text = "HOTBAR SLOT %d" % (state.selected + 1)
	_active_name.text = Catalog.name_of(state.item())
	_active_count.text = "%d in stock" % state.stock.get(state.item(), 0)
	_active_icon.texture = _icon(state.item())

func set_actions_enabled(enabled: bool) -> void:
	bar.visible = enabled

func _build_home() -> void:
	add_child(home)
	home.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var background := TextureRect.new()
	background.texture = LANDSCAPE
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	home.add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	fade.colors = PackedColorArray([Color("#101b1dea"), Color("#101b1d68"), Color("#101b1d9a")])
	var tint := GradientTexture2D.new()
	tint.gradient = fade
	var shade := TextureRect.new()
	shade.texture = tint
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	home.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var margins := MarginContainer.new()
	home.add_child(margins)
	margins.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["top", "bottom", "left", "right"]:
		margins.add_theme_constant_override("margin_" + side, 38)
	var layout := HBoxContainer.new()
	layout.add_theme_constant_override("separation", 20)
	margins.add_child(layout)

	var hero_center := CenterContainer.new()
	hero_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.add_child(hero_center)
	var hero := VBoxContainer.new()
	hero.add_theme_constant_override("separation", 12)
	hero_center.add_child(hero)
	var brand := _label("VOXEL\nFOUNDRY", 60, Color("#fff4d7"))
	brand.add_theme_constant_override("line_spacing", -9)
	brand.add_theme_color_override("font_shadow_color", Color("#142122"))
	brand.add_theme_constant_override("shadow_offset_x", 3)
	brand.add_theme_constant_override("shadow_offset_y", 3)
	hero.add_child(brand)
	hero.add_child(_label("CREATIVE SANDBOX", 18, COPPER))

	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 437
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	layout.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	panel.add_child(content)
	content.add_child(_label("Worlds", 31))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 169
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	_worlds.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_worlds.add_theme_constant_override("separation", 6)
	scroll.add_child(_worlds)

	content.add_child(HSeparator.new())
	content.add_child(_label("New world", 20))
	var form := HBoxContainer.new()
	form.add_theme_constant_override("separation", 8)
	content.add_child(form)
	_name.placeholder_text = "World name"
	_name.max_length = 40
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_child(_name)
	_seed.placeholder_text = "Optional seed"
	_seed.max_length = 11
	_seed.custom_minimum_size.x = 132
	form.add_child(_seed)
	var create := _button("Create world")
	create.custom_minimum_size.y = 46
	create.add_theme_stylebox_override("normal", _box(COPPER, Color("#ffd7af")))
	create.add_theme_stylebox_override("hover", _box(Color("#edb78f"), PAPER))
	create.add_theme_color_override("font_color", INK)
	create.add_theme_color_override("font_hover_color", INK)
	create.pressed.connect(func(): create_requested.emit(_name.text, _seed.text))
	_name.text_submitted.connect(func(_value: String): create_requested.emit(_name.text, _seed.text))
	content.add_child(create)
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.add_theme_color_override("font_color", Color("#ffcca4"))
	content.add_child(message)

func _build_inventory() -> void:
	add_child(inventory)
	inventory.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color("#101b1d83")
	inventory.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var centered := CenterContainer.new()
	inventory.add_child(centered)
	centered.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Keep the desktop hotbar in easy reach while assigning items.
	centered.offset_bottom = -48 if not mobile else -98

	var panel := PanelContainer.new()
	centered.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	panel.add_child(content)
	var top := HBoxContainer.new()
	content.add_child(top)
	var title := _label("Creative inventory", 28)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	var close := _button("Close")
	close.pressed.connect(func(): show_inventory(false))
	top.add_child(close)

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	content.add_child(body)
	var selected := PanelContainer.new()
	selected.custom_minimum_size.x = 170
	selected.add_theme_stylebox_override("panel", _box(INK, Color("#59746b"), 12))
	body.add_child(selected)
	var card := VBoxContainer.new()
	card.alignment = BoxContainer.ALIGNMENT_CENTER
	selected.add_child(card)
	_active_slot = _label("", 13, COPPER)
	_active_slot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card.add_child(_active_slot)
	_setup_icon(_active_icon)
	_active_icon.custom_minimum_size.y = 77
	_active_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	card.add_child(_active_icon)
	_active_name = _label("", 19)
	_active_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card.add_child(_active_name)
	_active_count = _label("", 14, Color("#b2c4b8"))
	_active_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card.add_child(_active_count)

	var catalog := VBoxContainer.new()
	body.add_child(catalog)
	catalog.add_child(_label("Choose a block for the selected slot", 16))
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 5)
	catalog.add_child(grid)
	for id: int in Catalog.BLOCKS:
		var item := _button("")
		item.custom_minimum_size = Vector2(87, 77)
		item.tooltip_text = Catalog.name_of(id)
		item.toggle_mode = true
		item.pressed.connect(item_requested.emit.bind(id))
		grid.add_child(item)
		var stack := VBoxContainer.new()
		stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
		item.add_child(stack)
		stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		stack.offset_top = 7
		stack.offset_bottom = -5
		var icon := TextureRect.new()
		_setup_icon(icon)
		stack.add_child(icon)
		var label := _label(Catalog.name_of(id), 13)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		stack.add_child(label)
		_catalog_buttons[id] = {"button": item, "icon": icon, "label": label}

func _setup_icon(icon: TextureRect) -> void:
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_vertical = Control.SIZE_EXPAND_FILL
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE

func _build_bar() -> void:
	add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var base := -72 if mobile else -18
	bar.offset_top = base - 54
	bar.offset_bottom = base
	bar.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	bar.add_theme_constant_override("separation", 4)
	for slot in Catalog.SLOT_COUNT:
		var button := _button("")
		button.custom_minimum_size = Vector2(46, 49)
		button.toggle_mode = true
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 22)
		button.pressed.connect(slot_requested.emit.bind(slot))
		bar.add_child(button)
		_slots.append(button)
	_inventory_button = _button("Items")
	_inventory_button.toggle_mode = true
	_inventory_button.toggled.connect(show_inventory)
	bar.add_child(_inventory_button)
	var drop := _button("Drop")
	drop.pressed.connect(drop_requested.emit)
	bar.add_child(drop)
	var worlds := _button("Worlds")
	worlds.pressed.connect(exit_requested.emit)
	bar.add_child(worlds)
	add_child(_notice)
	_notice.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_notice.offset_top = base - 87
	_notice.offset_bottom = base - 61
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_notice.add_theme_color_override("font_shadow_color", Color.BLACK)
	_notice.add_theme_constant_override("shadow_offset_x", 1)
	_notice.add_theme_constant_override("shadow_offset_y", 1)

func _button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 42
	button.focus_mode = Control.FOCUS_NONE
	return button

func _icon(id: int) -> AtlasTexture:
	if not _icons.has(id):
		var icon := AtlasTexture.new()
		icon.atlas = _atlas
		icon.region = Rect2(id * Resources.TILE, 0, Resources.TILE, Resources.TILE)
		icon.filter_clip = true
		_icons[id] = icon
	return _icons[id]

func _label(text: String, size: int, color := PAPER) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _box(fill: Color, edge: Color, inset := 7) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(2)
	for side in [SIDE_TOP, SIDE_LEFT, SIDE_BOTTOM, SIDE_RIGHT]:
		style.set_content_margin(side, float(inset))
	return style

func _make_theme() -> Theme:
	var custom := Theme.new()
	custom.default_font_size = 16
	custom.set_color("font_color", "Button", PAPER)
	custom.set_color("font_color", "Label", PAPER)
	custom.set_color("font_pressed_color", "Button", Color("#151b19"))
	custom.set_stylebox("normal", "Button", _box(INK, Color("#6a857d")))
	custom.set_stylebox("hover", "Button", _box(PANEL, COPPER))
	custom.set_stylebox("pressed", "Button", _box(COPPER, PAPER))
	custom.set_stylebox("normal", "LineEdit", _box(INK, Color("#6a857d"), 9))
	custom.set_stylebox("focus", "LineEdit", _box(INK, COPPER, 9))
	custom.set_stylebox("panel", "PanelContainer", _box(PANEL, Color("#6a857d"), 18))
	return custom
