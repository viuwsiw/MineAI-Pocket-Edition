extends RefCounted

const Catalog = preload("res://engine/catalog.gd")

var hotbar: Array = Catalog.DEFAULT_HOTBAR.duplicate()
var selected := 0
var stock := {}

func item() -> int:
	return hotbar[selected]

func select(slot: int) -> void:
	if slot in range(Catalog.SLOT_COUNT):
		selected = slot

func bind(id: int) -> void:
	if Catalog.item_exists(id):
		hotbar[selected] = id

func collect(id: int, amount: int) -> int:
	if amount <= 0 or not Catalog.item_exists(id):
		return 0
	var count: int = stock.get(id, 0)
	var accepted := mini(Catalog.STACK_LIMIT - count, amount)
	if accepted > 0:
		stock[id] = count + accepted
	return accepted

func remove_one(id: int) -> void:
	var count: int = stock.get(id, 0)
	if count > 1:
		stock[id] = count - 1
	else:
		stock.erase(id)

func pack() -> Dictionary:
	var stacks := []
	for id: int in stock:
		stacks.append([id, stock[id]])
	return {"hotbar": hotbar.duplicate(), "selected": selected, "stock": stacks}

func restore(data: Dictionary) -> void:
	hotbar = data.hotbar.duplicate()
	selected = int(data.selected)
	stock.clear()
	for stack: Array in data.stock:
		stock[int(stack[0])] = int(stack[1])
