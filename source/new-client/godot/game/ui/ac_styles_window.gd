extends ClassicWindow
## Action Combat Styles (owner 2026-10-30): which style each action-combat move fires - the held attack (an anytime
## style), the reaction after you parry, block or dodge, and the front / side / back positionals. Each slot's button
## shows its pick; click it for the styles you know for that slot (hover one: its delve) or BEST AVAILABLE (the old
## automatic choice, the default). Chains need no pick: the chain button fires whichever follows. The server keeps
## the picks on the character (ActionCombat.SetPick) and only follows a pick the weapon in hand can do.
## Opened from the COMBAT sheet's ACTION COMBAT STYLES button.

const BODY := Vector2(236, 318)
const AC := preload("res://game/combat/action_combat.gd")
const ORDER_WORDS := {"chain": "CHAIN", "position": "POSITION", "reactive": "REACTION", "anytime": "ANYTIME"}
const TILES := 62.0                     # the combat-style buttons' row, over the picks
const Look := preload("res://game/ui/hotbar_look.gd")
const SLOTS := [
	["anytime", "POWER ATTACK"],
	["parry", "AFTER A PARRY"],
	["block", "AFTER A BLOCK"],
	["dodge", "AFTER A DODGE"],
	["front", "FRONT POSITIONAL"],
	["side", "SIDE POSITIONAL"],
	["back", "BACK POSITIONAL"],
]

var _rows: Control
var _chooser: Control
var _buttons := {}
var _choosing := ""
var _order_buttons: Array = []


func build() -> void:
	closable = true
	var title := UiArt.label("ACTION COMBAT STYLES", 10, UiArt.GOLD_HI)
	title.position = Vector2(8, 4)
	title.size = Vector2(BODY.x - 16, 14)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(title)
	# the combat-style buttons to drag onto a bar (owner 2026-12-06: "would they work better as 'abilities' that you can
	# just put on your hotbar? Kind of like the smart heal"): POSITION, REACTIVE, CHAIN and STYLE (whichever is lit)
	var drag := UiArt.label("DRAG ONTO A HOTBAR", 7, UiArt.DIM)
	drag.position = Vector2(8, 20)
	drag.size = Vector2(BODY.x - 16, 10)
	drag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(drag)
	var kinds := ["position", "reactive", "chain", "auto"]
	for i in kinds.size():
		var t := AcTile.new()
		t.kind = String(kinds[i])
		t.position = Vector2(14 + i * 54, 32)
		add_child(t)
	_rows = Control.new()
	_rows.position = Vector2(0, 24 + TILES)
	_rows.size = Vector2(BODY.x, BODY.y - 30 - TILES)
	add_child(_rows)
	for i in SLOTS.size():
		var y := float(i) * 24.0
		var l := UiArt.label(String(SLOTS[i][1]), 7, UiArt.CREAM)
		l.position = Vector2(10, y + 3)
		l.size = Vector2(84, 12)
		_rows.add_child(l)
		var b := UiArt.button("...", Vector2(128, 16), 8)
		b.position = Vector2(98, y)
		var slot := String(SLOTS[i][0])
		b.pressed.connect(func(): _choose(slot))
		_rows.add_child(b)
		_buttons[slot] = b
	# the STYLE button's order (owner 2026-12-08, Bugs & Fixes: "favor Chain styles -> Positional -> Reactionary. let
	# the player choose what to prioritize in the Action Combat Styles window"): it fires the first lit, left to right;
	# click one to move it a place earlier
	var oy := float(SLOTS.size()) * 24.0 + 6.0
	var ol := UiArt.label("STYLE BUTTON FIRES THE FIRST LIT:", 7, UiArt.CREAM)
	ol.position = Vector2(10, oy)
	ol.size = Vector2(BODY.x - 20, 12)
	_rows.add_child(ol)
	for i in 4:
		var ob := UiArt.button("", Vector2(52, 16), 7)
		ob.position = Vector2(10 + i * 54, oy + 14)
		var at := i
		ob.pressed.connect(func(): _move_earlier(at))
		ob.tooltip_text = "CLICK TO MOVE IT EARLIER"
		_rows.add_child(ob)
		_order_buttons.append(ob)
	_show_order()
	var hint := UiArt.label("CHAINS FOLLOW ON THEIR OWN", 7, UiArt.DIM)
	hint.position = Vector2(8, BODY.y - 20)
	hint.size = Vector2(BODY.x - 16, 10)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(hint)
	set_window_size(BODY)
	visibility_changed.connect(func():
		if visible:
			_choosing = ""
			Server.command("/ac styles"))
	if visible:                                            # (left open last time: its lists now)
		Server.command.call_deferred("/ac styles")
	refresh()


func _show_order() -> void:
	var order: Array = AC.style_order()
	for i in _order_buttons.size():
		(_order_buttons[i] as Button).text = "%d %s" % [i + 1, ORDER_WORDS.get(String(order[i]), String(order[i]).to_upper())]


func _move_earlier(i: int) -> void:
	var order: Array = AC.style_order().duplicate()
	if i <= 0 or i >= order.size():
		return
	var k = order[i]
	order[i] = order[i - 1]
	order[i - 1] = k
	AC.set_style_order(order)
	_show_order()


## The style's place among the server's skills (its icon and delve text), or -1.
static func _skill_index(style_name: String) -> int:
	var first := PanelSheets._first_skill()
	for i in Server.skills.size():
		var sk: Dictionary = Server.skills[i]
		if int(sk.page) == 2 and String(sk.name) == style_name:
			return i - first
	return -1


func _name_of(slot: String, id: int) -> String:
	for o in (Server.ac_styles.get(slot, {}).get("options", []) as Array):
		if int(o.id) == id:
			return String(o.name)
	return ""


func refresh() -> void:
	if _rows == null:
		return
	for s in SLOTS:
		var slot := String(s[0])
		var b: Button = _buttons[slot]
		var info: Dictionary = Server.ac_styles.get(slot, {})
		var opts: Array = info.get("options", [])
		var picked := _name_of(slot, int(info.get("picked", 0)))
		b.disabled = opts.is_empty()
		b.text = "NO STYLE AVAILABLE" if opts.is_empty() else (picked.to_upper() if picked != "" else "BEST AVAILABLE")
		b.tooltip_text = "" if picked == "" else picked.to_upper()
	if _choosing != "":
		_choose(_choosing)


## The list of styles for one slot, over the rows; a click picks one.
func _choose(slot: String) -> void:
	_choosing = slot
	if _chooser:
		_chooser.queue_free()
	_rows.visible = false
	_chooser = Control.new()
	_chooser.position = Vector2(0, 22 + TILES)
	_chooser.size = Vector2(BODY.x, BODY.y - 46 - TILES)
	add_child(_chooser)
	var info: Dictionary = Server.ac_styles.get(slot, {})
	var head := UiArt.label(_title_of(slot), 8, UiArt.GOLD_HI)
	head.position = Vector2(10, 0)
	head.size = Vector2(150, 12)
	_chooser.add_child(head)
	var back := UiArt.button("BACK", Vector2(50, 14), 8)
	back.position = Vector2(BODY.x - 62, -1)
	back.pressed.connect(_close_chooser)
	_chooser.add_child(back)
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(10, 16)
	scroll.size = Vector2(BODY.x - 20, _chooser.size.y - 18)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_chooser.add_child(scroll)
	var list := VBoxContainer.new()
	list.custom_minimum_size = Vector2(BODY.x - 28, 0)
	list.add_theme_constant_override("separation", 1)
	scroll.add_child(list)
	var picked := int(info.get("picked", 0))
	list.add_child(_option_row(slot, 0, "BEST AVAILABLE (AUTOMATIC)", picked == 0))
	for o in (info.get("options", []) as Array):
		list.add_child(_option_row(slot, int(o.id), String(o.name), picked == int(o.id)))


func _title_of(slot: String) -> String:
	for s in SLOTS:
		if String(s[0]) == slot:
			return String(s[1])
	return slot.to_upper()


func _option_row(slot: String, id: int, style_name: String, chosen: bool) -> Control:
	var row: Control
	var idx := _skill_index(style_name) if id > 0 else -1
	if idx >= 0:
		var sk: Dictionary = Server.skills[idx + PanelSheets._first_skill()]
		row = PanelSheets._server_row("style", "srv:skill:%d" % idx, style_name, "style", int(sk.icon), "")
	else:
		row = PanelSheets._text_row(style_name, "")
		row.mouse_filter = Control.MOUSE_FILTER_STOP
	if chosen:
		var mark := ColorRect.new()
		mark.color = Color(1.0, 0.8, 0.3, 0.18)
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mark.set_anchors_preset(Control.PRESET_FULL_RECT)
		row.add_child(mark)
		row.move_child(mark, 0)
	row.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			Server.command("/ac pick %s %s" % [slot, str(id) if id > 0 else "auto"])
			_close_chooser())
	return row


func _close_chooser() -> void:
	_choosing = ""
	if _chooser:
		_chooser.queue_free()
		_chooser = null
	_rows.visible = true


## One combat-style button to drag onto a hotbar: its picture, its name under it. (Quickbar.QuickSlot takes it.)
class AcTile extends Control:
	var kind := "position"

	func _init() -> void:
		size = Vector2(46, 46)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_DRAG

	func _ready() -> void:
		tooltip_text = String(Look.AC_KINDS[kind][0]) + ": LIT WHEN A PRESS WOULD FIRE ONE - IT SHOWS THE STYLE IT WOULD USE. DRAG IT ONTO A HOTBAR."

	func _get_drag_data(_p: Vector2) -> Variant:
		var pic := TextureRect.new()
		pic.texture = Look.art("ac_" + kind)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.size = Vector2(32, 32)
		set_drag_preview(pic)
		return Look.ac_entry(kind)

	func _draw() -> void:
		var r := Rect2(7, 0, 32, 32)
		var tex := Look.art("ac_" + kind)
		if tex:
			draw_texture_rect(tex, r, false)
		var f := UiArt.font(true)
		var words: String = ["POSITION", "REACTIVE", "CHAIN", "STYLE"][["position", "reactive", "chain", "auto"].find(kind)]
		var col: Color = Look.AC_KINDS[kind][1]
		var on_paper: bool = String(load("res://game/ui/parchment_skin.gd")._sheet(self)) == "paper"
		draw_string(f, Vector2(0, 43), words, HORIZONTAL_ALIGNMENT_CENTER, size.x, 7, col.darkened(0.5) if on_paper else col)

