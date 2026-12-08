class_name Quickbar
extends ClassicWindow

const SongWheelScript := preload("res://game/ui/song_wheel.gd")
## One of the client's three quickbars (hbar_horz 372x33 / hbar_vert 32x372). The 32 px end square of the art holds
## (measured on the bitmaps, original pixels):
##   the move handle (0,0)-(11,11), the orientation button (19,0)-(32,11) which turns the bar vertical / horizontal,
##   the previous / next bank arrows (0,11)-(16,32) and (16,11)-(32,32).
## Then 10 slots of 34 px, 10 banks each. Drag an item, skill or spell onto a slot; drag a slot off the bar or
## right-click it to clear it. Slot keys come from Keybinds (bar 1 = 1-0 as in the client).

const ORIENT := Rect2(19, 0, 13, 11)
const PREV := Rect2(0, 11, 16, 21)
const NEXT := Rect2(16, 11, 16, 21)

var bar := 0
var vertical := false
## Buttons to a row (owner 2026-12-06: "Allow for adjusting how many buttons are on a row and a column"): 2..10 lies
## them in rows of that many (10 one row, 5 two rows of five ...); a turned bar (vertical) is one column.
var per_row := 10


func cols() -> int:
	return 1 if vertical else clampi(per_row, 2, 10)


func rows() -> int:
	return ceili(10.0 / cols())


## The sheet round the buttons and the buttons' own size (UI SETTINGS: HOTBAR FRAME / BUTTON SIZE - owner 2026-12-06:
## "They need a slightly thicker border. When you make it more than 1 row, the squares exit the background ... a
## background size and button size slider"): every row inside the sheet, whatever the two are.
var margin := 7.0
var btn := 31.0
const GAP := 3.0


## A button's room on the bar: the normal 31 px button's, whatever size the buttons are (owner 2026-12-06: "Button
## size ... should only resize the buttons inside") - a smaller button sits in the middle of it; only one too big
## for it makes the room, and the bar, bigger.
func cell() -> float:
	return maxf(31.0, btn) + GAP


## The end square (the grip, the turn arrow, the page) sits in the sheet's top-left corner, this far in.
func _end_origin() -> Vector2:
	return Vector2(margin, margin)


## Where the buttons start.
func _slots_origin() -> Vector2:
	if vertical:
		return Vector2(margin + (maxf(32.0, cell() - GAP) - (cell() - GAP)) * 0.5, margin + 34.0)
	var h := rows() * cell() - GAP
	return Vector2(margin + 34.0, margin + maxf(0.0, (32.0 - h) * 0.5))


func set_metrics(m: float, b: float) -> void:
	margin = clampf(m, 3.0, 16.0)
	btn = clampf(b, 24.0, 48.0)
	set_frame(frame_name)
	_layout()


## Shown (UI SETTINGS: HOTBARS > BAR n ON): bars 1 and 2 stand by the orb unless turned off; bar 3 is a window you open.
func enabled() -> bool:
	if bar >= 2:
		return visible
	return bool(UiArt.load_settings().get_value("hotbars", "enabled_%d" % bar, true))


func set_enabled(on: bool) -> void:
	_keep("enabled_%d" % bar, on)
	if bar >= 2:
		if visible != on:
			toggle_window()
	else:
		visible = on
var _slots: Array = []
var _bank_label: Label

# (claude 2026-12-06, the modernization pass - owner: "Cooldown sweeps with seconds left, Range and power greying,
# Keybind labels on the slots, Drag-and-drop locking, Extra bars you can show or hide, Resizable slots, Paging between
# bars, A combat/peace swap ... The combat/peace swap could be a toggle per hotbar, and share the same keybinds. That
# way a player could put buffs or something on it that are castable out of combat, and it would swap to offensive or
# healing spells once they're in combat"): the bar stands on the UI style's sheet (hotbar_look.gd), and its far end
# holds a lock (no dragging slots off or on) and the swap (two pages, peace and combat, on the same keys).
const Look := preload("res://game/ui/hotbar_look.gd")
const END_W := 14.0                      # the strip at the far end: the lock and the swap
const SWAP_GRACE_MS := 3000              # combat over: the peace page comes back this long after
var locked := false
var swap := false                        # a combat page of its own
var combat_bank := 1
var view := -1                           # -1 as the fighting goes, 0 held on the peace page, 1 on the combat page
var _fighting := false
var _fight_until := 0
var _last_hp := 1.0
var _shown_bank := -1
var _lock_btn: Button
var _swap_btn: Button



## The macro / pet command button: an opaque dark stone square with a gold rim and its name in bright letters - the old
## client's solid text icons (owner 2026-10-15: our see-through ones were hard to read).
static var _plate_style: StyleBoxFlat


static func text_plate() -> StyleBoxFlat:
	if _plate_style == null:
		_plate_style = StyleBoxFlat.new()
		_plate_style.bg_color = Color(0.17, 0.15, 0.12)
		_plate_style.border_color = Color(0.72, 0.6, 0.34)
		_plate_style.set_border_width_all(1)
		_plate_style.shadow_color = Color(0, 0, 0, 0.5)
		_plate_style.shadow_size = 1
	return _plate_style

static var _world_hooked := false


func build() -> void:
	if not _world_hooked:                                  # (one listener for every slot: QuickSlot.on_world)
		_world_hooked = true
		Server.world.connect(func(kind: String, d: Dictionary): QuickSlot.on_world(kind, d))
	movable = true
	closable = false
	var cfg := UiArt.load_settings()
	locked = bool(cfg.get_value("hotbars", "lock_%d" % bar, false))
	swap = bool(cfg.get_value("hotbars", "swap_%d" % bar, false))
	combat_bank = int(cfg.get_value("hotbars", "combat_bank_%d" % bar, (PlayerData.quickbar_bank[bar] + 1) % PlayerData.BANKS))
	per_row = clampi(int(cfg.get_value("hotbars", "per_row_%d" % bar, 10)), 2, 10)
	margin = clampf(float(cfg.get_value("hotbars", "margin", 7.0)), 3.0, 16.0)
	btn = clampf(float(cfg.get_value("hotbars", "button", 31.0)), 24.0, 48.0)
	# (the sheet was cut at setup, before these were read: a bar of two rows came back with one row's sheet after a
	# log-in - owner 2026-12-06. Cut again now to the rows and sizes kept)
	if frame_name != "":
		set_frame(frame_name)
	apply_size(float(cfg.get_value("hotbars", "size", 1.0)))
	_bank_label = UiArt.label("1", 7, UiArt.GOLD_HI)
	_bank_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bank_label.position = Vector2(10, 0)
	_bank_label.size = Vector2(10, 10)
	add_child(_bank_label)
	_ends.append([_hot(ORIENT, "TURN THE BAR", func(): set_vertical(not vertical)), ORIENT])
	_ends.append([_hot(PREV, "PREVIOUS BAR", func(): set_bank(PlayerData.quickbar_bank[bar] - 1)), PREV])
	_ends.append([_hot(NEXT, "NEXT BAR", func(): set_bank(PlayerData.quickbar_bank[bar] + 1)), NEXT])
	_lock_btn = _hot(Rect2(), "", func(): set_locked(not locked))
	_swap_btn = _hot(Rect2(), "", _swap_click)
	_swap_btn.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT:
			set_swap(not swap)
			_swap_btn.accept_event())
	for i in 10:
		var s := QuickSlot.new()
		s.bar = bar
		s.slot = i
		s.size = Vector2(31, 31)
		add_child(s)
		_slots.append(s)
	_layout()
	Keybinds.changed.connect(_refresh)
	PlayerData.changed.connect(_refresh)
	if Server.active:
		PlayerData.hook(self, Server.skills_changed, _refresh)   # (an ability's icon taken again from the list)
	_refresh()


var _ends: Array = []                    # the end square's buttons: [button, rect from its corner]


func _hot(r: Rect2, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.position = r.position
	b.size = r.size
	b.tooltip_text = tip
	for k in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(k, StyleBoxEmpty.new())
	b.pressed.connect(cb)
	add_child(b)
	return b


## The bar's own sheet in the UI style chosen for hotbars, a little bigger than its slots.
func set_frame(_frame_bitmap: String, _frame_rect := Rect2()) -> void:
	frame_name = _frame_bitmap
	if frame:
		frame.queue_free()
	var o := _slots_origin()
	if not vertical:
		size = Vector2(o.x + cols() * cell() + END_W + margin, maxf(margin * 2.0 + rows() * cell() - GAP, margin * 2.0 + 32.0))
	else:
		size = Vector2(margin * 2.0 + maxf(32.0, cell() - GAP), o.y + 10.0 * cell() + END_W + margin)
	var st := Look.style()
	frame = load("res://game/ui/ui_skin.gd").sheet(st, size) if st != "parchment" \
			else load("res://game/ui/parchment_skin.gd").paper(size)
	if st == "parchment":
		(frame.material as ShaderMaterial).set_shader_parameter("edge", 3.0)
	add_child(frame)
	move_child(frame, 0)
	if _face == null:
		_face = Control.new()
		_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_face.draw.connect(_draw_face)
		add_child(_face)
	_face.size = size
	move_child(_face, 1)
	_face.queue_redraw()
	set_meta("ui_id", "hotbars")
	load("res://game/ui/ui_opacity.gd").apply(self)


## The bars' size (UI SETTINGS: HOTBAR SIZE): every bar the same, the modern HUD laying them out again round the stand.
func apply_size(k: float) -> void:
	scale = Vector2.ONE * clampf(k, 0.7, 1.5)


func set_locked(on: bool) -> void:
	locked = on
	_keep("lock_%d" % bar, on)
	PlayerData.message.emit("Quickbar %d %s." % [bar + 1, "locked: its slots stay put" if on else "unlocked"], "system")
	_refresh()


func set_swap(on: bool) -> void:
	swap = on
	view = -1
	_keep("swap_%d" % bar, on)
	PlayerData.message.emit(("Quickbar %d: its combat page is page %d - it shows when you fight, on the same keys." % [bar + 1, combat_bank + 1]) if on else "Quickbar %d: one page again." % (bar + 1), "system")
	_refresh()


## The swap icon clicked: hold the bar on the other page (to set it up), click again to let the fighting decide.
func _swap_click() -> void:
	if not swap:
		set_swap(true)
		return
	if view == -1:
		view = 0 if _in_combat() else 1
	else:
		view = -1
	_refresh()


func _keep(k: String, v) -> void:
	var cfg := UiArt.load_settings()
	cfg.set_value("hotbars", k, v)
	UiArt.save_settings(cfg)


## The page the bar shows now: its own, or (with the swap on) its combat page while you fight.
func shown_bank() -> int:
	if swap:
		var combat := _in_combat() if view == -1 else view == 1
		return combat_bank if combat else PlayerData.quickbar_bank[bar]
	return PlayerData.quickbar_bank[bar]


func _in_combat() -> bool:
	return _fighting


func _process(_delta: float) -> void:
	if not swap:
		return
	var now := Time.get_ticks_msec()
	var p = get_parent().get_parent().get("player") if get_parent() and get_parent().get_parent() else null
	var hit := PlayerData.health < _last_hp - 0.001
	_last_hp = PlayerData.health
	if (p != null and bool(p.get("in_combat"))) or hit:
		_fight_until = now + SWAP_GRACE_MS
	var f := now < _fight_until
	if f != _fighting:
		_fighting = f
	if shown_bank() != _shown_bank:
		_refresh()


func _gui_input(event: InputEvent) -> void:
	# the wheel over the bar turns its page (owner: "Paging between bars")
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_page(-1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
		accept_event()
		return
	super._gui_input(event)


func _page(d: int) -> void:
	if swap and shown_bank() == combat_bank and (view == 1 or (view == -1 and _in_combat())):
		combat_bank = posmod(combat_bank + d, PlayerData.BANKS)
		_keep("combat_bank_%d" % bar, combat_bank)
		_refresh()
	else:
		set_bank(PlayerData.quickbar_bank[bar] + d)


## (The bar's own draw is under its sheet - a child - so the sockets, grip and end buttons go on a face over it.)
var _face: Control


func _draw() -> void:
	if _face:
		_face.queue_redraw()


func _draw_face() -> void:
	var ci := _face
	var st := Look.style()
	for s in _slots:
		Look.socket(ci, Rect2((s as Control).position, (s as Control).size * (s as Control).scale), st)
	var f := UiArt.font(true)
	var ink := Color(0.3, 0.17, 0.07) if st == "parchment" else Color(0.95, 0.9, 0.78)
	var gold := Color(0.55, 0.3, 0.08) if st == "parchment" else Look.GOLD_HI
	# the end square: the grip, the turn arrow, the page between its arrows
	ci.draw_set_transform(_end_origin())
	for i in 3:
		for j in 3:
			ci.draw_rect(Rect2(3 + i * 3, 3 + j * 3, 1.5, 1.5), Color(ink, 0.6))
	var tc := Vector2(26, 6)
	ci.draw_arc(tc, 3.5, -PI * 0.2, PI * 1.3, 10, Color(ink, 0.8), 1.2)
	ci.draw_colored_polygon(PackedVector2Array([tc + Vector2(3.5, -2.5), tc + Vector2(5.5, 1.0), tc + Vector2(1.5, 0.5)]), Color(ink, 0.8))
	var page := str(shown_bank() + 1)
	var pw := f.get_string_size(page, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	ci.draw_string(f, Vector2(16 - pw * 0.5, 27), page, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, gold)
	ci.draw_colored_polygon(PackedVector2Array([Vector2(3, 22), Vector2(7, 18.5), Vector2(7, 25.5)]), Color(ink, 0.75))
	ci.draw_colored_polygon(PackedVector2Array([Vector2(29, 22), Vector2(25, 18.5), Vector2(25, 25.5)]), Color(ink, 0.75))
	ci.draw_set_transform(Vector2.ZERO)
	# the far end: the lock and the swap
	var lr := _end_rect(0)
	var lc := lr.get_center()
	var lcol := gold if locked else Color(ink, 0.45)
	ci.draw_rect(Rect2(lc + Vector2(-3.5, -0.5), Vector2(7, 5.5)), lcol)
	ci.draw_arc(lc + Vector2(0, -1), 2.6, PI, TAU, 8, lcol, 1.3)
	if not locked:
		ci.draw_line(lc + Vector2(2.6, -1), lc + Vector2(2.6, -2.5), Color(0, 0, 0, 0))
	var sr := _end_rect(1)
	var sc := sr.get_center()
	if swap:
		var fighting := shown_bank() == combat_bank
		var col := Color(0.95, 0.3, 0.2) if fighting else Color(0.35, 0.8, 0.35)
		if fighting:                                       # a sword
			ci.draw_line(sc + Vector2(-3, 3), sc + Vector2(3, -3), col, 1.6)
			ci.draw_line(sc + Vector2(-3.5, 0.5), sc + Vector2(-0.5, 3.5), col, 1.3)
		else:                                              # a leaf
			ci.draw_colored_polygon(PackedVector2Array([sc + Vector2(-3, 3), sc + Vector2(-2, -1), sc + Vector2(3, -3), sc + Vector2(2, 1)]), col)
		if view != -1:
			ci.draw_rect(sr.grow(-1.0), Color(gold, 0.8), false, 1.0)   # held on this page
		ci.draw_rect(Rect2(Vector2.ZERO, size), Color(col, 0.55), false, 1.5)   # the rim says which page shows
	else:
		ci.draw_arc(sc, 3.0, 0.0, TAU, 10, Color(ink, 0.35), 1.0)


## The far end's two buttons: 0 the lock, 1 the swap.
func _end_rect(i: int) -> Rect2:
	var o := _slots_origin()
	if not vertical:
		return Rect2(o.x + cols() * cell(), margin + i * 16, END_W, 15)
	return Rect2(margin + i * 16, o.y + 10.0 * cell(), 15, END_W)


## Buttons to a row (UI SETTINGS: HOTBARS), kept per bar.
func set_per_row(n: int) -> void:
	per_row = clampi(n, 2, 10)
	_keep("per_row_%d" % bar, per_row)
	set_frame(frame_name)
	_layout()


func set_vertical(v: bool) -> void:
	vertical = v
	set_frame("hbar_vert" if vertical else "hbar_horz")
	_layout()
	var area := get_parent_area_size()                     # keep the whole turned bar on the screen
	position = position.clamp(Vector2.ZERO, (area - size).max(Vector2.ZERO))
	var cfg := UiArt.load_settings()
	cfg.set_value("interface", "quickbar%d_vertical" % (bar + 1), vertical)
	UiArt.save_settings(cfg)
	save_position()


func _layout() -> void:
	var o := _slots_origin()
	for i in _slots.size():
		var c := i % cols()
		var r := i / cols()
		_slots[i].scale = Vector2.ONE * (btn / 31.0)       # (a slot is drawn at 31 and scaled to the button size)
		var inset := Vector2.ONE * (cell() - GAP - btn) * 0.5   # (a small button in the middle of its room)
		_slots[i].position = o + inset + (Vector2(c * cell(), r * cell()) if not vertical else Vector2(0, i * cell()))
	for e in _ends:
		(e[0] as Button).position = _end_origin() + (e[1] as Rect2).position
	if _lock_btn:
		var a := _end_rect(0)
		_lock_btn.position = a.position
		_lock_btn.size = a.size
		var b := _end_rect(1)
		_swap_btn.position = b.position
		_swap_btn.size = b.size
	queue_redraw()


func set_bank(b: int) -> void:
	PlayerData.quickbar_bank[bar] = posmod(b, PlayerData.BANKS)
	PlayerData.save_character()
	_refresh()


func entry_at(i: int) -> Dictionary:
	return _slots[i].entry() if i >= 0 and i < _slots.size() else {}


func use_slot(i: int) -> void:
	_slots[i].use()


## What using a slot's entry does (a quickbar slot, a controller slot): an item is used, a pet command given, a macro
## typed, a skill used.
static func use_entry(e: Dictionary) -> void:
	var from := hold_from
	hold_from = ""
	if e.is_empty():
		return
	hold_from = from
	if String(e.get("kind", "")) == "item":
		PlayerData.use_item(String(e.get("id", "")))
	elif String(e.get("kind", "")) == "petcmd":          # a pet window command dragged onto the bar
		PlayerData.pet_command(String(e.get("id", "")))
	elif String(e.get("kind", "")) == "macro":           # /macro: its command, as if typed
		PlayerData.macro_run.emit(String(e.get("id", "")))
	elif String(e.get("kind", "")) == "acstyle":         # a combat-style button: as its old key did (ActionCombat)
		var ac = Pad.ac
		if ac != null and is_instance_valid(ac) and ac.has_method("use_style"):
			ac.use_style(String(e.get("id", "")).trim_prefix("acstyle:"))
	elif String(e.get("kind", "")) == "order":           # one of the group's orders (PlayerPartyOrders)
		var cmd := Look.order_command(String(e.get("id", "")))
		if cmd != "":
			Server.command(cmd)
	elif String(e.get("kind", "")) == "orderwheel":      # the orders wheel: open while its button is held
		var pb = Pad.bar
		if pb != null and is_instance_valid(pb):
			if hold_from.begins_with("pad:"):
				pb.radial_open(pb.ORDERS, "ORDERS")       # (a controller button: the sticks point, letting go gives it)
				pb.set("pad_hold", hold_from)
			else:
				pb.radial_open_mouse(pb.ORDERS, "ORDERS", hold_from if hold_from != "" else "mouse")
	else:
		PlayerData.use_skill.emit(e)                        # spells, styles, abilities
	hold_from = ""


## What is holding the button that used an entry now (the orders wheel stays open while it is down): a key binding's
## id ("qb1_3"), "mouse" (the slot clicked), "pad:<input>" (a controller slot) - set just before use_entry.
static var hold_from := ""


## The client's hover text for a bar (game.dll 0x4d7e4f: "Quickbar %d" over "Modifier - None / Alt / Ctrl"),
## taken from the bar's actual keys so a rebinding shows up.
func bar_tooltip() -> String:
	var keys: Array = Keybinds.bindings.get("qb%d_1" % (bar + 1), [])
	var k := String(keys[0]) if keys.size() > 0 else ""
	var mod := "NONE"
	if k == "":
		mod = "UNBOUND"
	elif k.begins_with("Ctrl+"):
		mod = "CTRL"
	elif k.begins_with("Alt+"):
		mod = "ALT"
	elif k.begins_with("Shift+"):
		mod = "SHIFT"
	return "QUICKBAR %d\nMODIFIER - %s" % [bar + 1, mod]


func _refresh() -> void:
	_shown_bank = shown_bank()
	_bank_label.text = ""                                  # (the page is drawn: _draw)
	tooltip_text = bar_tooltip()
	if _lock_btn:
		_lock_btn.tooltip_text = "UNLOCK THE BAR" if locked else "LOCK THE BAR: NO DRAGGING SLOTS OFF OR ONTO IT"
		_swap_btn.tooltip_text = ("COMBAT SWAP ON: PAGE %d WHEN YOU FIGHT, PAGE %d AT PEACE, ON THE SAME KEYS.\nCLICK: HOLD THE OTHER PAGE TO SET IT UP (AGAIN: LET THE FIGHTING DECIDE). RIGHT-CLICK: SWAP OFF" % [combat_bank + 1, PlayerData.quickbar_bank[bar] + 1]) \
				if swap else "COMBAT SWAP: CLICK TO GIVE THIS BAR A COMBAT PAGE (RIGHT-CLICK TURNS IT OFF)"
	for s in _slots:
		s.refresh()
	queue_redraw()


class QuickSlot extends Control:
	var bar := 0
	var slot := 0
	var pad := false                                     # a controller slot (PlayerData.pad_bars), not the keyboard's
	var _icon: TextureRect
	var _key: Label
	var _border: TextureRect
	var _text: Label                                     # a pet command: its name in the slot (no icon)
	var _plate: Panel
	var _cool: ColorRect                                 # the server's reuse timer (DisableSkills): darkened + seconds
	var _cool_text: Label
	var _smart: Label                                    # a smart heal (Server.smart_heal): a small gold cross in the corner

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		_icon = TextureRect.new()
		_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_icon.stretch_mode = TextureRect.STRETCH_SCALE
		_icon.set_anchors_preset(Control.PRESET_FULL_RECT)
		_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_icon)
		_border = TextureRect.new()                     # spells / styles: the icons.csv border overlay
		_border.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_border.stretch_mode = TextureRect.STRETCH_SCALE
		_border.set_anchors_preset(Control.PRESET_FULL_RECT)
		_border.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_border)
		_key = UiArt.label("", 7, UiArt.CREAM)
		_key.position = Vector2(1, 21)
		add_child(_key)
		_plate = Panel.new()                            # a macro's / pet command's solid button (as the old client's)
		_plate.add_theme_stylebox_override("panel", Quickbar.text_plate())
		_plate.set_anchors_preset(Control.PRESET_FULL_RECT)
		_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_plate.visible = false
		add_child(_plate)
		_text = UiArt.label("", 7, UiArt.CREAM)
		_text.set_anchors_preset(Control.PRESET_FULL_RECT)
		_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		add_child(_text)
		_smart = UiArt.label("+", 10, UiArt.GOLD_HI)
		_smart.position = Vector2(23, -3)
		_smart.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_smart.visible = false
		add_child(_smart)
		_cool = ColorRect.new()
		_cool.color = Color(0, 0, 0, 0.6)
		_cool.set_anchors_preset(Control.PRESET_FULL_RECT)
		_cool.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_cool.visible = false
		add_child(_cool)
		_cool_text = UiArt.label("", 9, UiArt.CREAM)
		_cool_text.set_anchors_preset(Control.PRESET_FULL_RECT)
		_cool_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_cool_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_cool.add_child(_cool_text)
		_key.visible = false                            # (the key is drawn on the slot's corner, always: _draw_over)
		_over = Control.new()                           # over the icon: the sweep, the greying, the key, the glow
		_over.set_anchors_preset(Control.PRESET_FULL_RECT)
		_over.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_over.draw.connect(_draw_over)
		add_child(_over)

	var _over: Control
	var _cd_frac := 0.0
	var _cd_left := 0.0
	var _why := ""
	var _why_at := 0
	var _used_at := -100000
	static var _last_spell: WeakRef = null            # the spell slot pressed last: its flash waits for the spell to go
	static var _last_spell_at := -100000
	var _hooked := false

	## The server: a spell of yours went off (its effect, ServerWorld "spell_effect") - the slot pressed for it flashes.
	static func on_world(kind: String, d: Dictionary) -> void:
		if kind != "spell_effect" or int(d.get("caster", -1)) != Server.me_oid or _last_spell == null:
			return
		if Time.get_ticks_msec() - _last_spell_at > 12000:
			return
		var s = _last_spell.get_ref()
		_last_spell = null
		if s != null and is_instance_valid(s):
			s._used_at = Time.get_ticks_msec()
			if s._over:
				s._over.queue_redraw()

	func _fired(id: String) -> void:
		if String(entry().get("id", "")) == id and Time.get_ticks_msec() - _used_at > 600:
			_used_at = Time.get_ticks_msec()
			if _over:
				_over.queue_redraw()
	static var _cd_total := {}                         # an id's reuse time, the longest seen since it started

	func _draw_over() -> void:
		var r := Rect2(Vector2.ZERO, size)
		if _why != "" and _cd_left <= 0.0:
			Look.unusable(_over, r, _why)
		Look.cooldown(_over, r, _cd_frac, _cd_left)
		if not pad:
			var keys: Array = Keybinds.bindings.get("qb%d_%d" % [bar + 1, slot + 1], [])
			Look.key_label(_over, r, String(keys[0]) if keys.size() > 0 else "")
		var e := entry()
		if String(e.get("kind", "")) == "acstyle":
			_draw_acstyle(r, String(e.get("id", "")).trim_prefix("acstyle:"))
		Look.pop(_over, r, _pop_tex if _pop_tex else _icon.texture, float(Time.get_ticks_msec() - _used_at))

	var _pop_tex: Texture2D                            # (a combat-style button's flash: the style that went)
	var _ac_hooked: Object = null

	## A combat-style button: while its kind is lit, the style a press would use over its own picture, its kind's
	## colour breathing round it; dark, its picture dimmed.
	func _draw_acstyle(r: Rect2, kind: String) -> void:
		var ac = Pad.ac
		var have: bool = ac != null and is_instance_valid(ac) and ac.has_method("style_icon")
		var info: Array = Look.AC_KINDS.get(kind, ["", Look.GOLD_HI])
		if have and bool(ac.call("style_lit", kind)):
			var icon := int(ac.call("style_icon", kind))
			if icon >= 0 and ItemDb.icon(icon):
				_over.draw_texture_rect(ItemDb.icon(icon), r, false)
				var bd := int(ac.call("style_border", kind))
				if bd >= 0 and ItemDb.border(bd):
					_over.draw_texture_rect(ItemDb.border(bd), r, false)
				_pop_tex = ItemDb.icon(icon)
			Look.glow(_over, r, info[1], 1.0 if UiArt.anim("style_glow") else 0.0)
		else:
			_over.draw_rect(r, Color(0, 0, 0, 0.32))

	func _process(_delta: float) -> void:
		if not _hooked:
			_hooked = true
			Server.skill_fired.connect(_fired)
		var redraw := Time.get_ticks_msec() - _used_at < 400
		var ac = Pad.ac
		if ac != null and is_instance_valid(ac) and _ac_hooked != ac and ac.has_signal("style_used"):
			_ac_hooked = ac
			ac.style_used.connect(func(kind: String):     # (a combat-style button flashes when its kind goes)
				var e2 := entry()
				if String(e2.get("kind", "")) == "acstyle":
					var mine := String(e2.get("id", "")).trim_prefix("acstyle:")
					if mine == kind or (mine == "auto" and kind in ["reactive", "chain", "position", "anytime"]):
						_used_at = Time.get_ticks_msec())
		if Engine.get_process_frames() % 6 == 0 and String(entry().get("kind", "")) == "acstyle":
			redraw = true                               # (its light comes and goes with the server's)
		if Server.active:
			var e := entry()
			var id := String(e.get("id", ""))
			var left := Server.reuse_left(id) if not e.is_empty() else 0.0
			if left > 0.0:
				_cd_total[id] = maxf(float(_cd_total.get(id, 0.0)), left)
				_cd_frac = left / maxf(float(_cd_total[id]), 0.01)
				redraw = true
			elif _cd_left > 0.0:
				_cd_total.erase(id)
				_cd_frac = 0.0
				redraw = true
			_cd_left = left
			var now := Time.get_ticks_msec()
			if now >= _why_at:                          # (a spell's power and reach, four times a second)
				_why_at = now + 250
				var w: String = Look.why_not(e)
				if w != _why:
					_why = w
					redraw = true
		if redraw and _over:
			_over.queue_redraw()

	func entry() -> Dictionary:
		if pad:
			return PlayerData.pad_bars[bar][slot]
		return PlayerData.quickbars[bar][_bank()][slot]

	func _bank() -> int:
		var q = get_parent()
		return q.shown_bank() if q != null and q.has_method("shown_bank") else PlayerData.quickbar_bank[bar]

	func _locked() -> bool:
		var q = get_parent()
		if q != null and q.get("locked") != null:
			return bool(q.locked)
		return pad and bool(UiArt.load_settings().get_value("hotbars", "lock_pad", false))

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_ENTER and Server.active:
			Server.prefetch_skill(entry())                 # the server's delve text, ready for the hover box

	func _make_custom_tooltip(_for_text: String) -> Object:
		return ItemTooltip.skill(entry())

	func refresh() -> void:
		var e := entry()
		_pop_tex = null
		_icon.texture = ItemDb.icon(int(e.get("icon", -1))) if not e.is_empty() else null
		if String(e.get("art", "")) != "":
			_icon.texture = Look.art(String(e.art))        # (a combat-style button: its own picture)
		_border.texture = ItemDb.border(int(e.get("border", -1))) if not e.is_empty() else null
		_text.text = String(e.get("name", "")).to_upper() if String(e.get("kind", "")) in ["petcmd", "macro"] 				or (not e.is_empty() and int(e.get("icon", -1)) < 0 and String(e.get("art", "")) == "") else ""      # (an ability without an icon: its name)
		_plate.visible = _text.text != ""
		_smart.visible = String(e.get("id", "")).begins_with("srv:smart:")
		var keys: Array = Keybinds.bindings.get("qb%d_%d" % [bar + 1, slot + 1], [])
		var k := String(keys[0]) if keys.size() > 0 else ""
		# the art already shows 1-10 over each slot; only a rebound key is written in the slot
		_key.text = k.to_upper() if k != "" and k != str((slot + 1) % 10) else ""
		# an empty slot shows the bar's own hover text (quickbar number + modifier), as the client's bar does
		tooltip_text = String(e.get("name", "")).to_upper() if not e.is_empty() else (get_parent().bar_tooltip() if get_parent().has_method("bar_tooltip") else "")
		if _over:
			_over.queue_redraw()                        # (its key in the corner too - a rebinding, this character's keys)

	func use() -> void:
		var e := entry()
		if e.is_empty():
			return
		# the flash: a style, an ability, an item goes as you press; a spell when it's cast (its reuse timer starts:
		# Server.skill_fired), or as you press when it has no reuse timer to say so
		var id := String(e.get("id", ""))
		if String(e.get("kind", "")) == "acstyle":
			pass                                         # (it flashes when the style goes: Pad.ac.style_used)
		elif not id.begins_with("srv:spell:") and not id.begins_with("srv:smart:"):
			_used_at = Time.get_ticks_msec()
		else:
			_last_spell = weakref(self)
			_last_spell_at = Time.get_ticks_msec()
		Quickbar.use_entry(e)

	## The pad's buttons on this slot (Pad): A uses it, X tells what it is, Y picks it up to move (B: the usual close).
	func pad_actions() -> Array:
		var e := entry()
		if e.is_empty():
			return []
		return [["a", "USE", use], ["x", "INFO", _info], ["y", "MOVE", func(): Pad.call("_pick_up", self)]]

	func _info() -> void:
		var e := entry()
		if String(e.get("kind", "")) == "item":
			PlayerData.delve.emit(ItemDb.item(String(e.get("id", ""))))
		elif String(e.get("kind", "")) != "macro":
			PlayerData.skill_info.emit(e)

	func _get_drag_data(_pos: Vector2) -> Variant:
		var e := entry()
		if e.is_empty() or _locked():
			return null
		set_drag_preview(_preview(e))
		_assign(Dictionary())
		return {"kind": "quickslot", "entry": e}

	## What a slot's entry looks like on the mouse pointer: its icon (and border), or a macro's / pet command's name.
	func _preview(e: Dictionary) -> Control:
		var size := Vector2(32, 32) * get_global_transform().get_scale()
		if String(e.get("art", "")) != "":
			var pic := TextureRect.new()
			pic.texture = Look.art(String(e.art))
			pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pic.size = size
			return pic
		if int(e.get("icon", -1)) < 0:
			var panel := Panel.new()
			panel.size = size
			panel.add_theme_stylebox_override("panel", Quickbar.text_plate())
			var l := UiArt.label(String(e.get("name", "")).to_upper(), 7, UiArt.CREAM)
			l.size = size
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			panel.add_child(l)
			return panel
		var prev := TextureRect.new()
		prev.texture = ItemDb.icon(int(e.get("icon", -1)))
		prev.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		prev.size = size
		if int(e.get("border", -1)) >= 0:
			var b := TextureRect.new()
			b.texture = ItemDb.border(int(e.get("border", -1)))
			b.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			b.size = size
			prev.add_child(b)
		return prev

	func _can_drop_data(_pos: Vector2, data: Variant) -> bool:
		return not _locked() and data is Dictionary and String(data.get("kind", "")) in ["item", "quickslot", "skill", "spell", "style", "ability", "petcmd", "macro", "acstyle", "order", "orderwheel"]

	func _drop_data(_pos: Vector2, data: Variant) -> void:
		var e: Dictionary = data.get("entry", {}) if data.kind == "quickslot" else \
				{"kind": data.kind, "id": data.get("id", ""), "icon": data.get("icon", -1), "name": data.get("name", ""),
				"border": data.get("border", -1)}
		if String(data.get("art", "")) != "":
			e["art"] = String(data.art)
		var old := entry()
		_assign(e)
		# what was in the slot goes onto the mouse pointer, as the old client did (owner 2026-10-14: a replaced spell
		# was simply gone): click another slot to put it there, or click off the bar to throw it away
		if not old.is_empty() and old != e:
			_hold.call_deferred(old)

	func _hold(e: Dictionary) -> void:
		force_drag({"kind": "quickslot", "entry": e}, _preview(e))

	# one left click uses the slot, as the 1.65 quickbar (was: double-click only - most clicks did nothing, owner
	# 2026-10-10); right-click shows what it is; drag it off the bar to clear it
	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_LEFT and not event.double_click and SongWheelScript.is_wheel(entry()) \
					and SongWheelScript.me:
				SongWheelScript.me.press(entry(), "m%d" % MOUSE_BUTTON_LEFT)   # (tap: a song; hold: the wheel)
				accept_event()
			elif event.button_index == MOUSE_BUTTON_LEFT and not event.double_click:
				Server.channel_press(entry(), "m%d" % MOUSE_BUTTON_LEFT)   # (a spell held on the button: channelled)
				if not pad:
					Quickbar.hold_from = "mouse"
				use()
				accept_event()
			elif event.button_index == MOUSE_BUTTON_RIGHT:
				var e := entry()
				if e.is_empty():
					return
				if String(e.get("kind", "")) == "item":
					PlayerData.delve.emit(ItemDb.item(String(e.get("id", ""))))
				elif String(e.get("kind", "")) == "macro":
					PlayerData.message.emit("Macro %s: %s" % [String(e.get("name", "")), String(e.get("id", ""))], "system")
				else:
					PlayerData.skill_info.emit(e)
				accept_event()

	func _assign(e: Dictionary) -> void:
		if pad:
			PlayerData.pad_bars[bar][slot] = e
		else:
			PlayerData.quickbars[bar][_bank()][slot] = e
		PlayerData.save_character()
		refresh()
		PlayerData.changed.emit()                          # (the Hero panel's copy of the bars redraws too, and back)
