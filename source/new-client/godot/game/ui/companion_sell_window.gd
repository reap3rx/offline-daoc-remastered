extends ClassicWindow
## Selling to your companion as at a merchant (owner 2026-12-04: "Companion sell window: ... come up as kind of like a
## merchant window or version of your backpack where you can scroll through the items like your backpack, and sell
## them the same way"). The server (PersonalCompanions.Sell.cs) sends "#CSELL|{name, fee, items:[{slot, pays}]}" -
## what in your bags your companion would take and what they pay (a merchant's price less their tenth); this shows
## them as your bags do, a grid that scrolls, each square with its price under it. Right-click, double-click or the
## pad's A sells it (/companion sell <slot>+, and the server sends the list again). Opens from the companion's
## Interact menu (SELL ITEMS) or an item's own menu, on parchment like every window.

const SIZE := Vector2(300, 330)
const CELL := 34.0
const COLS := 7
const ROWS := 6
const ModernBags := preload("res://game/ui/modern_bags.gd")

static var _last := {}

var _title: Label
var _sum: Label
var _empty: Label
var _grid: GridContainer
var _cells: Array = []
var _items: Array = []                       # [{slot, pays}]


func build() -> void:
	closable = true
	_title = UiArt.label("", 11, UiArt.GOLD_HI)
	_title.position = Vector2(14, 6)
	_title.size = Vector2(SIZE.x - 44, 16)
	_title.clip_text = true
	add_child(_title)
	var x := UiArt.button("X", Vector2(16, 14), 8)
	x.position = Vector2(SIZE.x - 24, 6)
	x.pressed.connect(hide_window)
	add_child(x)
	var hint := UiArt.label("RIGHT-CLICK OR DOUBLE-CLICK AN ITEM TO SELL IT", 7, UiArt.DIM)
	hint.position = Vector2(14, 24)
	hint.size = Vector2(SIZE.x - 28, 12)
	add_child(hint)
	var sc := ScrollContainer.new()
	sc.position = Vector2(12, 40)
	sc.size = Vector2(COLS * CELL + 12, ROWS * (CELL + 12))
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UiArt.themed(sc)
	add_child(sc)
	_grid = GridContainer.new()
	_grid.columns = COLS
	_grid.add_theme_constant_override("h_separation", 4)
	_grid.add_theme_constant_override("v_separation", 2)
	sc.add_child(_grid)
	_empty = UiArt.label("NOTHING IN YOUR BAGS THEY WOULD TAKE", 9, UiArt.CREAM)
	_empty.position = Vector2(12, 120)
	_empty.size = Vector2(SIZE.x - 24, 16)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_empty)
	_sum = UiArt.label("", 9, UiArt.CREAM)
	_sum.position = Vector2(14, SIZE.y - 22)
	_sum.size = Vector2(SIZE.x - 28, 14)
	_sum.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_sum)
	PlayerData.inventory_changed.connect(_refresh_cells)
	tree_exiting.connect(func():
		if PlayerData.inventory_changed.is_connected(_refresh_cells):
			PlayerData.inventory_changed.disconnect(_refresh_cells))
	if not _last.is_empty():
		receive(_last)


## The server's list: the window filled and shown.
func receive(d: Dictionary) -> void:
	_last = d
	_items = d.get("items", []) if d.get("items") is Array else []
	_title.text = "SELL TO %s  (%d%% FEE)" % [String(d.get("name", "YOUR COMPANION")).to_upper(), int(d.get("fee", 10))]
	while _cells.size() < _items.size():
		var c := SellCell.new()
		c.window = self
		c.custom_minimum_size = Vector2(CELL, CELL + 10)
		_grid.add_child(c)
		_cells.append(c)
	var total := 0
	for i in _cells.size():
		var c: SellCell = _cells[i]
		c.visible = i < _items.size()
		if c.visible:
			c.slot = int(_items[i].get("slot", 0))
			c.pays = int(_items[i].get("pays", 0))
			total += c.pays
	_empty.visible = _items.is_empty()
	_sum.text = "" if _items.is_empty() else "%d ITEMS  -  ALL FOR %s" % [_items.size(), SellCell.price_text(total)]
	_refresh_cells()
	if not visible:
		show_window()


func _refresh_cells() -> void:
	for c in _cells:
		if (c as Control).visible:
			(c as SellCell).refresh()


func sell(slot: int) -> void:
	Server.command("/companion sell %d+" % slot)


## One item: the bag's square (its icon, count, frame and hover box, as in your bags) with the price under it.
class SellCell extends Control:
	var window
	var slot := 40
	var pays := 0
	var _bag: SellBag
	var _price: Label

	func _init() -> void:
		_bag = SellBag.new()
		_bag.position = Vector2(2, 0)
		_bag.size = Vector2(30, 30)
		add_child(_bag)
		_price = UiArt.label("", 7, UiArt.CREAM)
		_price.position = Vector2(-4, 31)
		_price.size = Vector2(42, 10)
		_price.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_price.clip_text = true
		add_child(_price)

	func refresh() -> void:
		_bag.slot = slot
		_bag.cell = self
		_bag.refresh()
		_price.text = price_text(pays)

	static func price_text(copper: int) -> String:
		var g := copper / 10000
		var s := (copper / 100) % 100
		var c := copper % 100
		var parts: Array = []
		if g > 0:
			parts.append("%dg" % g)
		if s > 0:
			parts.append("%ds" % s)
		if c > 0 or parts.is_empty():
			parts.append("%dc" % c)
		return " ".join(PackedStringArray(parts))


## The bag square, its clicks selling instead of wearing.
class SellBag extends ModernBags.BagCell:
	var cell

	func _get_drag_data(_p: Vector2) -> Variant:
		return null

	func _drop_data(_p: Vector2, _data: Variant) -> void:
		pass

	func pad_actions() -> Array:
		return [["a", "SELL", func(): _sell()]]

	func _sell() -> void:
		if cell and cell.window:
			cell.window.sell(slot)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and not PlayerData.entry(slot).is_empty():
			if event.button_index == MOUSE_BUTTON_RIGHT or (event.button_index == MOUSE_BUTTON_LEFT and event.double_click):
				_sell()
				accept_event()
