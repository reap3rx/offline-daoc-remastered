extends Control
## The controller bar (owner 2026-11-10: "a UI element ... that basically replaces the default hotbars"): while the pad
## is the device in use and Action Combat is on, two diamonds take the quickbars' place at the bottom of the screen -
## the d-pad on the left, the face buttons on the right, with what the triggers and bumpers do down their outer sides.
## Each button shows its binding (Pad.bindings) for the bumpers held now: a quickbar slot is the slot itself (its icon,
## its reuse timer, drop a spell or style onto it), anything else a plate with its name. Each diamond runs clockwise
## from the left: d-pad left, up, right, down; X, Y, B, A.
## The two halves are pieces of their own (owner 2026-11-10: "I want every element editable in the Edit UI layout"):
## the modern HUD places them and EDIT UI moves them (ModernHud's controller layout); the classic HUD puts them at the
## bottom centre. Also the menu wheel (the bound button held): the windows round a ring, picked with either stick.

const SLOT := 40.0
const GAP := 4.0
const SPREAD := 178.0                    # each diamond's centre from the screen's centre line (clear of the realm stand)
const BOTTOM := 112.0                    # their centres above the bottom edge (over the name plate's line)
const Look := preload("res://game/ui/hotbar_look.gd")
const TAG_W := 92.0                      # the outer column of trigger / bumper tags
const DIAMOND := SLOT * 3.0 + GAP * 2.0
const CLUSTER := Vector2(DIAMOND + TAG_W + 8.0, DIAMOND)
const OFFSETS := [Vector2(-1, 0), Vector2(0, -1), Vector2(1, 0), Vector2(0, 1)]

var ui: Node
var left: Cluster
var right: Cluster
var _shown := false
var _radial := false
var _radial_pick := -1

## The bot orders wheel (hold d-pad up; owner 2026-11-16: "formation types (like columns, horizontal or vertical line)
## Wait, follow, rest, camp, spread out, buff ... /grind to be one of the radial options"): PlayerPartyOrders on the server.
const ORDERS := [["PULL", "/pull"], ["FOLLOW", "/order follow"], ["COLUMN", "/order formation column"], ["LINE", "/order formation line"],
		["SPREAD OUT", "/order formation spread"], ["WAIT", "/order wait"], ["REST", "/order rest"],
		["CAMP", "/order camp"], ["BUFF", "/order buff"], ["GRIND", "/order grind"], ["RUN!", "/order run"]]
# (owner 2026-11-30: "a 'Run!' option, that causes everyone in the group to try to do what they can to escape" -
# PlayerPartyOrders.Run on the server)
var _mouse_mode := false                 # opened from the keyboard (Keybinds "orders_wheel"): the mouse points
var _mouse_v := Vector2.ZERO
var _wheel: Array = []
var _wheel_title := "MENU"
const WHEEL := [["HERO", "hero"], ["BAGS", "bags"], ["ABILITIES", "skills"], ["STYLES", "ac_styles"], ["MAP", "map"],
		["JOURNAL", "journal"], ["GUILD", "guild"], ["GROUP", "group"], ["OPTIONS", "options"]]


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	left = Cluster.new()
	left.bar = self
	left.side = 0
	right = Cluster.new()
	right.bar = self
	right.side = 1
	for c in [left, right]:
		c.size = CLUSTER
		c.visible = false
		add_child(c)
	Pad.layer_changed.connect(func(_l): _rebuild())
	Pad.bindings_changed.connect(_rebuild)
	PlayerData.changed.connect(_refresh_slots)
	Keybinds.changed.connect(_refresh_slots)
	if get_parent():
		get_parent().move_child.call_deferred(self, mini(2, get_parent().get_child_count() - 1))
	place_default()
	_rebuild()


func shown() -> bool:
	return _shown


## Where the two halves go with nothing moved: either side of the screen's centre at the bottom.
func place_default() -> void:
	var a: Vector2 = ui.area() if ui and ui.has_method("area") else get_viewport_rect().size
	var y := a.y - BOTTOM - DIAMOND * 0.5
	left.position = Vector2(a.x * 0.5 - SPREAD - DIAMOND * 0.5 - (TAG_W + 8.0), y)
	right.position = Vector2(a.x * 0.5 + SPREAD - DIAMOND * 0.5, y)


func _process(_delta: float) -> void:
	var ac = Pad.ac
	var want := Pad.active and ac != null and is_instance_valid(ac) and bool(ac.get("on")) and ui != null \
			and not bool(ui.get("hidden_all"))
	var locked: int = int(ui.modern.get("lock_mode")) if ui and ui.get("modern") else -1
	if locked >= 0:
		want = locked == 1                                 # (EDIT UI on a layout: that layout's bar, whatever is in use)
	if want != _shown:
		_shown = want
		left.visible = want
		right.visible = want
		_take_bars(want)
		if ui.get("modern"):
			ui.modern.set_pad_mode(want)                   # (its controller layout: this bar's place, the pieces moved)
		else:
			place_default()
		_rebuild()
	if _shown:
		for q in ui.quickbars:
			if q.visible:
				q.visible = false                          # (a layout pass may show them again)
		left.queue_redraw()
		right.queue_redraw()
	visible = true
	if _radial and _mouse_mode and not _still_held():
		radial_close()                                     # (its key let go: the order pointed at is given)
	elif _radial and not _mouse_mode:
		_radial_tick()
	queue_redraw()


var _hidden_bars := {}


func _take_bars(on: bool) -> void:
	if on:
		_hidden_bars.clear()
		for q in ui.quickbars:
			_hidden_bars[q] = q.visible
			q.visible = false
	else:
		for q in _hidden_bars:
			if is_instance_valid(q):
				q.visible = bool(_hidden_bars[q])
		_hidden_bars.clear()


func _rebuild() -> void:
	if left:
		left.rebuild()
		right.rebuild()


func _refresh_slots() -> void:
	if left:
		left.refresh_slots()
		right.refresh_slots()


## The cell showing an input ("rb+x") now, if it is on show.
func cell_for(input: String) -> Control:
	for c in [left, right]:
		var cell: Control = c.cells.get(input)
		if cell:
			return cell
	return null


## A slot used from the pad (its action, "qb2_3"): it lights up for a moment.
func flash(action: String) -> void:
	for c in [left, right]:
		for input in c.cells:
			if String(Pad.bindings.get(input, "")) == action:
				var s: Control = c.cells[input]
				s.modulate = Color(1.6, 1.4, 0.8)
				s.create_tween().tween_property(s, "modulate", Color.WHITE, 0.25)


static func _ranged() -> bool:
	return String(PlayerData.active_weapon) == "ranged"


## One half: a diamond of four buttons and the outer column of tags (left: LT, LB, LB+RB - right: RT, RB).
class Cluster extends Control:
	var bar
	var side := 0                           # 0 the d-pad, 1 the face buttons
	var cells := {}                         # input -> its cell (a QuickSlot or a plate)

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _buttons() -> Array:
		return Pad.SLOTS.slice(0, 4) if side == 0 else Pad.SLOTS.slice(4, 8)

	func _diamond_origin() -> Vector2:
		return Vector2(TAG_W + 8.0, 0.0) if side == 0 else Vector2.ZERO

	func _slot_pos(i: int) -> Vector2:
		var c := _diamond_origin() + Vector2(DIAMOND, DIAMOND) * 0.5
		return c + (OFFSETS[i] as Vector2) * (SLOT + GAP) - Vector2(SLOT, SLOT) * 0.5

	## The cells for the bumpers held now: each button's binding.
	func rebuild() -> void:
		for c in get_children():
			c.queue_free()
		cells.clear()
		_plate = null
		var prefix: String = Pad.LAYERS[Pad.layer]
		var buttons := _buttons()
		for i in 4:
			var input := prefix + String(buttons[i])
			var act := String(Pad.bindings.get(input, ""))
			var hold := false
			if act == "":
				act = String(Pad.bindings.get(input + ":hold", ""))
				hold = act != ""
			var cell: Control
			if act.begins_with("qb") and not hold:
				var f := act.trim_prefix("qb").split("_")
				var s := Quickbar.QuickSlot.new()
				s.pad = true                               # (the controller's own slot, not the keyboard bar's)
				s.bar = int(f[0]) - 1
				s.slot = int(f[1]) - 1
				s.size = Vector2(31, 31)
				s.scale = Vector2.ONE * (SLOT / 31.0)
				add_child(s)
				s.refresh()
				s._key.visible = false                     # (the button's glyph is drawn instead)
				s.tooltip_text = ""
				cell = s
			else:
				var p := Panel.new()
				p.add_theme_stylebox_override("panel", Quickbar.text_plate())
				p.size = Vector2(SLOT, SLOT)
				p.mouse_filter = Control.MOUSE_FILTER_IGNORE
				var l := UiArt.label(String(Pad.action_info(act)[2]) if act != "" else "", 7, UiArt.CREAM)
				l.set_anchors_preset(Control.PRESET_FULL_RECT)
				l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
				l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				p.add_child(l)
				if act == "":
					p.modulate = Color(1, 1, 1, 0.45)
				add_child(p)
				cell = p
			cell.position = _slot_pos(i)
			cell.set_meta("act", act)
			cells[input] = cell
		_over = Control.new()                              # over the cells: the style buttons' icons and glow
		_over.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_over.size = size
		_over.draw.connect(_draw_over.bind(_over))   # (its own canvas: an old one still drawing before it goes draws on itself)
		add_child(_over)
		queue_redraw()

	var _over: Control
	var _plate: Control                                  # the cross and the tags, cut from the hotbars' sheet
	var _plate_style := ""

	## (owner 2026-12-06: "it would look better if the + that the buttons form were solid and connected, and have a
	## border in the parchment/stone/simple UI. The other bars that say things like 'rt attack' should also have those
	## stylings"): one piece of the hotbars' sheet - the parchment, the stone or the glass - cut to the cross under the
	## four buttons and to each tag, drawn behind them; its edge ruled in Cluster._draw.
	func _ensure_plate() -> void:
		var st := Look.style()
		if _plate != null and is_instance_valid(_plate) and _plate_style == st:
			return
		if _plate != null and is_instance_valid(_plate):
			_plate.queue_free()
		_plate_style = st
		_plate = Control.new()
		_plate.name = "Plate"
		_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_plate.show_behind_parent = true
		_plate.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
		_plate.size = size
		_plate.draw.connect(func():
			for poly in _plate_shapes():
				_plate.draw_colored_polygon(poly, Color.WHITE))
		var sh := Look.sheet(size + Vector2(12, 12), st)
		sh.position = Vector2(-6, -6)
		sh.size = size + Vector2(12, 12)
		if sh.material is ShaderMaterial:
			(sh.material as ShaderMaterial).set_shader_parameter("px_size", sh.size)
		_plate.add_child(sh)
		add_child(_plate)
		move_child(_plate, 0)

	## The cross under the four buttons, then a tag's plate for each line of the outer column.
	func _plate_shapes() -> Array:
		var c := _diamond_origin() + Vector2(DIAMOND, DIAMOND) * 0.5
		var a := SLOT * 0.5 + 6.0
		var l := SLOT + GAP + SLOT * 0.5 + 6.0
		var ch := 4.0                                      # (its corners cut a little)
		var cross := PackedVector2Array([
			Vector2(c.x - a + ch, c.y - l), Vector2(c.x + a - ch, c.y - l), Vector2(c.x + a, c.y - l + ch), Vector2(c.x + a, c.y - a),
			Vector2(c.x + l - ch, c.y - a), Vector2(c.x + l, c.y - a + ch), Vector2(c.x + l, c.y + a - ch), Vector2(c.x + l - ch, c.y + a),
			Vector2(c.x + a, c.y + a), Vector2(c.x + a, c.y + l - ch), Vector2(c.x + a - ch, c.y + l), Vector2(c.x - a + ch, c.y + l),
			Vector2(c.x - a, c.y + l - ch), Vector2(c.x - a, c.y + a), Vector2(c.x - l + ch, c.y + a), Vector2(c.x - l, c.y + a - ch),
			Vector2(c.x - l, c.y - a + ch), Vector2(c.x - l + ch, c.y - a), Vector2(c.x - a, c.y - a), Vector2(c.x - a, c.y - l + ch)])
		var out := [cross]
		for r in _tag_rects():
			var q: Rect2 = r
			out.append(PackedVector2Array([q.position + Vector2(3, 0), Vector2(q.end.x - 3, q.position.y), Vector2(q.end.x, q.position.y + 3),
				Vector2(q.end.x, q.end.y - 3), Vector2(q.end.x - 3, q.end.y), Vector2(q.position.x + 3, q.end.y),
				Vector2(q.position.x, q.end.y - 3), Vector2(q.position.x, q.position.y + 3)]))
		return out

	func _tag_rects() -> Array:
		var n := 3 if side == 0 else 2
		var x := 0.0 if side == 0 else DIAMOND + 8.0
		var out := []
		for i in n:
			out.append(Rect2(x, 6.0 + i * 24.0, TAG_W, 18))
		return out

	## (claude 2026-12-06: the controller's style buttons as the keyboard's - the icon of the style a press would use,
	## its kind's colour breathing round it while lit: style_row.gd)
	var _flare := {}                                     # style kind -> when it went (the flash)
	var _flare_tex := {}
	var _flare_hooked: Object = null

	func _draw_over(ci: Control) -> void:
		var ac = Pad.ac
		if ac == null or not is_instance_valid(ac) or not ac.has_method("style_icon"):
			return
		if _flare_hooked != ac and ac.has_signal("style_used"):
			_flare_hooked = ac
			ac.style_used.connect(func(kind: String): _flare[kind] = Time.get_ticks_msec())
		var now := Time.get_ticks_msec()
		var buttons := _buttons()
		for i in 4:
			var input := String(Pad.LAYERS[Pad.layer]) + String(buttons[i])
			var cell: Control = cells.get(input)
			var act := String(cell.get_meta("act", "")) if cell else ""
			if not act.begins_with("style_") or act == "style_aoe":
				continue
			var kinds := ["reactive", "chain", "position"] if act == "style_auto" else [act.trim_prefix("style_")]
			var r0 := Rect2(_slot_pos(i), Vector2(SLOT, SLOT))
			for k in kinds:                                # (the flash of a style just gone from this button)
				Look.pop(ci, r0, _flare_tex.get(k), float(now - int(_flare.get(k, -100000))))
			for k in kinds:
				if bool(ac.call("style_lit", k)):
					var r := Rect2(_slot_pos(i), Vector2(SLOT, SLOT))
					var icon := int(ac.call("style_icon", k))
					if icon >= 0 and ItemDb.icon(icon):
						ci.draw_rect(r, Color(0.04, 0.03, 0.02, 0.95))
						ci.draw_texture_rect(ItemDb.icon(icon), r.grow(-2.0), false)
						_flare_tex[k] = ItemDb.icon(icon)
						var bd: int = int(ac.call("style_border", k)) if ac.has_method("style_border") else -1
						if bd >= 0 and ItemDb.border(bd):
							ci.draw_texture_rect(ItemDb.border(bd), r.grow(-2.0), false)
					Look.glow(ci, r, preload("res://game/ui/style_row.gd").INFO.get(k, ["", "", Look.GOLD_HI])[2], 1.0)
					Pad.glyph(ci, r.position + Vector2(SLOT - 3, 3), String(buttons[i]))
					break

	func refresh_slots() -> void:
		for input in cells:
			var c: Control = cells[input]
			if c.has_method("refresh"):
				c.refresh()
				c._key.visible = false
				c.tooltip_text = ""

	func _draw() -> void:
		var font := UiArt.font()
		var buttons := _buttons()
		if _over:
			_over.queue_redraw()
		_ensure_plate()
		var edge := Look.edge_colour(_plate_style)
		for poly in _plate_shapes():                         # (the sheet's edge: a shadow under it, then its rule)
			var closed: PackedVector2Array = poly.duplicate()
			closed.append(poly[0])
			draw_polyline(closed, Color(0, 0, 0, 0.35), 3.5, true)
			draw_polyline(closed, edge, 1.5, true)
		for i in 4:
			var pos := _slot_pos(i)
			var input := String(Pad.LAYERS[Pad.layer]) + String(buttons[i])
			var cell: Control = cells.get(input)
			var act := String(cell.get_meta("act", "")) if cell else ""
			Look.socket(self, Rect2(pos, Vector2(SLOT, SLOT)))   # (every button's socket, in the hotbars' UI style)
			# a style button lights when a press would fire one (the server's lights)
			var lit := ""
			var ac = Pad.ac
			if ac and is_instance_valid(ac) and act.begins_with("style_"):
				var kinds := [["reactive", "R"], ["chain", "C"], ["position", "P"]] if act == "style_auto" \
						else [[act.trim_prefix("style_"), ""]]
				for k in kinds:
					if bool(ac.call("style_lit", k[0])):
						lit += String(k[1]) if k[1] != "" else "*"
			if lit != "":
				if act == "style_auto":
					draw_string(font, pos + Vector2(3, SLOT - 3), lit, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, UiArt.GOLD_HI)
			# the style button held for the sweep: a ring of border fills as it charges, gold and thick when it's ready
			if input == Pad.hold_input_of("style_aoe"):
				var ch: float = Pad.charge_of("style_aoe")
				if ch >= 1.0:
					draw_rect(Rect2(pos - Vector2(3, 3), Vector2(SLOT + 6, SLOT + 6)), Color(1.0, 0.82, 0.3, 0.6 + 0.4 * sin(Time.get_ticks_msec() * 0.015)), false, 3.0)
				elif ch > 0.0:
					draw_rect(Rect2(pos + Vector2(0, SLOT + 2), Vector2(SLOT * ch, 3)), Color(1, 1, 1, 0.8))
			Pad.glyph(self, pos + Vector2(SLOT - 3, 3), String(buttons[i]))
		# the outer column: the trigger, the bumper bars
		var tags := []
		var lay: int = Pad.layer
		if side == 0:
			tags = [["lt", "lt", false], ["lb", "lb+", lay == 1], ["lb+rb", "lb+rb+", lay == 3]]
		else:
			tags = [["rt", "rt", false], ["rb", "rb+", lay == 2]]
		var x := 0.0 if side == 0 else DIAMOND + 8.0
		var y := 6.0
		for t in tags:
			var what := ""
			if String(t[1]).ends_with("+"):
				what = _layer_name(String(t[1]))
			else:
				what = String(Pad.action_info(String(Pad.bindings.get(String(t[1]), "")))[2])
			_tag(Rect2(x, y, TAG_W, 18), Pad.describe(String(t[0])), what, bool(t[2]))
			y += 24.0

	## A bumper layer's name: "BAR 1" when it holds a quickbar's slots, else "MORE".
	static func _layer_name(prefix: String) -> String:
		for b in Pad.SLOTS:
			var a := String(Pad.bindings.get(prefix + String(b), ""))
			if a.begins_with("qb"):
				return "BAR " + a.trim_prefix("qb").split("_")[0]
		return "MORE"

	func _tag(r: Rect2, button: String, what: String, lit: bool) -> void:
		var font := UiArt.font()
		if lit:                                            # (its plate is cut from the sheet: _plate_shapes)
			Look.glow(self, r, Look.GOLD_HI, 0.8)
		var text := button + "  " + what
		draw_string(font, r.position + Vector2(5, 13), text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 8, 9,
				Look.ink(_plate_style, lit))


# ---------------------------------------------------------------- the menu wheel and the windows

## The group, for the controller (owner 2026-11-23: "The controller radial menu needs an option for a Group Window
## menu ... be able to do things like kick them, /buff them"): a menu of your group, the d-pad and A to pick one -
## their own menu comes up (the server's: kick, buff, follow, assist, your companion's window,
## whatever SocialMenuCommandHandler offers for them). Your own entry: your menu (leave the group, ...).
func open_group() -> void:
	if ui == null or ui.get("social_menu") == null:
		return
	var gm: Array = Server.group_members
	if gm.is_empty():
		PlayerData.message.emit("You are not in a group.", "system")
		return
	var entries := []
	for m in gm:
		var oid := int(m.get("oid", 0))
		var me := oid == Server.me_oid
		var label := "%s%s  L%d %s" % ["(YOU) " if me else "", String(m.get("name", "")), int(m.get("level", 0)),
				String(m.get("class_name", ""))]
		entries.append([label, func(): Server.command("/socialmenu %d" % oid if not me else "/socialmenu")])
	ui.social_menu.open("Group", entries)


func radial_shown() -> bool:
	return _radial


func radial_open(items: Array = WHEEL, title := "MENU") -> void:
	_wheel = items
	_wheel_title = title
	_radial = true
	_radial_pick = -1
	_mouse_mode = false


## The wheel from the keyboard and mouse (owner 2026-11-30: "a way to have this radial menu available on keyboard/
## mouse"): held open with its key, the mouse moved toward an order, let go (or click) to give it.
func radial_open_mouse(items: Array, title: String, hold := "orders_wheel") -> void:
	radial_open(items, title)
	_mouse_mode = true
	_mouse_v = Vector2.ZERO
	_hold = hold


## What keeps the keyboard's wheel open (a hotbar's orders wheel button - owner 2026-12-06: "you hold that button to
## get the entire wheel. When you let go it goes away"): a key binding's id, or "mouse" (the button clicked and held).
var _hold := "orders_wheel"
## A controller slot holding the wheel open ("pad:<input>"): Pad lets it go when that button comes up.
var pad_hold := ""


func _still_held() -> bool:
	if _hold == "mouse":
		return Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	return _hold == "" or Keybinds.held(_hold)


func _input(event: InputEvent) -> void:
	if not _radial or not _mouse_mode:
		return
	if event is InputEventMouseMotion:
		_mouse_v = (_mouse_v + (event as InputEventMouseMotion).relative).limit_length(160.0)
		if _mouse_v.length() > 30.0:
			var ang := fposmod(atan2(_mouse_v.x, -_mouse_v.y), TAU)
			_radial_pick = int(round(ang / TAU * _wheel.size())) % maxi(1, _wheel.size())
		get_viewport().set_input_as_handled()            # (the camera stays put while you pick)
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		if (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and _hold == "mouse":
			pass                                          # (the button that opened it is still going down)
		elif (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			radial_close()
		elif (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT:
			_radial_pick = -1                             # (right click: never mind)
			radial_close()
		get_viewport().set_input_as_handled()


## Let go: opens the window picked (true), or nothing when the sticks were left in the middle.
func radial_close() -> bool:
	if not _radial:
		return false
	_radial = false
	_mouse_mode = false
	pad_hold = ""
	queue_redraw()
	if _radial_pick < 0 or _radial_pick >= _wheel.size():
		return false
	var what := String(_wheel[_radial_pick][1])
	if what.begins_with("/"):
		Server.command(what)                               # an order (the bot orders wheel)
	else:
		open_window(what)
	return true


func _radial_tick() -> void:
	var d := Pad.device
	if d < 0:
		return
	var v := Vector2(Input.get_joy_axis(d, JOY_AXIS_LEFT_X), Input.get_joy_axis(d, JOY_AXIS_LEFT_Y))
	var r := Vector2(Input.get_joy_axis(d, JOY_AXIS_RIGHT_X), Input.get_joy_axis(d, JOY_AXIS_RIGHT_Y))
	if r.length() > v.length():
		v = r
	if v.length() < 0.5:
		return                                             # (the last pick stays until another is pointed at)
	var ang := fposmod(atan2(v.x, -v.y), TAU)              # 0 = up, clockwise
	_radial_pick = int(round(ang / TAU * _wheel.size())) % maxi(1, _wheel.size())


func _draw() -> void:
	if not _radial:
		return
	# in the UI's looks (owner 2026-12-06: "Group orders wheel: Needs UI styling" - UI SETTINGS: ORDERS AND MENU WHEEL):
	# the disc a sheet of the style, each choice a wedge of it, the one pointed at lit; an order shows its picture
	var Look = load("res://game/ui/hotbar_look.gd")
	var st: String = load("res://game/ui/ui_skin.gd").style_of("wheel")
	var solid: float = load("res://game/ui/ui_opacity.gd").value("wheel")
	var font := UiArt.font()
	var bold := UiArt.font(true)
	var a: Vector2 = ui.area() if ui and ui.has_method("area") else get_viewport_rect().size
	var c := a * 0.5
	const R_OUT := 172.0
	const R_IN := 50.0
	var face := Color(0.06, 0.055, 0.05)
	var rim := UiArt.GOLD
	var line := Color(0.5, 0.42, 0.25)
	var ink := UiArt.CREAM
	var lit_ink := UiArt.GOLD_HI
	var lit := Color(0.45, 0.36, 0.15)
	match st:
		"parchment":
			face = Color(0.86, 0.77, 0.58)
			rim = Color(0.42, 0.27, 0.12)
			line = Color(0.55, 0.38, 0.18, 0.6)
			ink = Color(0.3, 0.17, 0.07)
			lit_ink = Color(0.55, 0.12, 0.06)
			lit = Color(0.95, 0.82, 0.5)
		"stone":
			face = Color(0.15, 0.15, 0.16)
			rim = Color(0.78, 0.62, 0.3)
			line = Color(0.05, 0.05, 0.05, 0.9)
			lit = Color(0.32, 0.27, 0.16)
		"simple":
			face = Color(0.02, 0.025, 0.035)
			rim = Color(0.8, 0.85, 0.95, 0.6)
			line = Color(0.8, 0.85, 0.95, 0.25)
			lit = Color(0.25, 0.35, 0.5)
	var fa := (0.62 if st == "simple" else 0.94) * solid
	draw_circle(c, R_OUT + 6.0, Color(0, 0, 0, 0.35 * solid))           # (its shadow on the world)
	draw_circle(c, R_OUT, Color(face, fa))
	var n := maxi(1, _wheel.size())
	var step := TAU / n
	for i in _wheel.size():
		var mid := step * i                              # 0 = up, clockwise
		var a0 := mid - step * 0.5 - PI * 0.5
		var a1 := mid + step * 0.5 - PI * 0.5
		if i == _radial_pick:                            # the wedge pointed at
			var poly := PackedVector2Array()
			for k in 13:
				var t := lerpf(a0, a1, k / 12.0)
				poly.append(c + Vector2(cos(t), sin(t)) * (R_OUT - 3.0))
			for k in 13:
				var t2 := lerpf(a1, a0, k / 12.0)
				poly.append(c + Vector2(cos(t2), sin(t2)) * (R_IN + 3.0))
			draw_colored_polygon(poly, Color(lit, 0.9 * maxf(solid, 0.6)))
		draw_line(c + Vector2(cos(a0), sin(a0)) * R_IN, c + Vector2(cos(a0), sin(a0)) * R_OUT, line, 1.0, true)
	# the rims: the outer edge, an inlay inside it, the hub
	if st == "stone":
		draw_arc(c, R_OUT - 1.0, 0.0, TAU, 96, Color(0.04, 0.04, 0.04), 3.0, true)
		draw_arc(c, R_OUT - 6.0, 0.0, TAU, 96, Color(rim, 0.6), 1.2, true)
		for k in 8:                                      # (rivets round it)
			var ang := TAU * (k + 0.5) / 8.0
			draw_circle(c + Vector2(cos(ang), sin(ang)) * (R_OUT - 12.0), 2.4, Color(rim, 0.9))
	elif st == "parchment":
		draw_arc(c, R_OUT - 1.0, 0.0, TAU, 96, rim, 2.5, true)
		draw_arc(c, R_OUT - 6.0, 0.0, TAU, 96, Color(rim, 0.45), 1.0, true)
	else:
		draw_arc(c, R_OUT - 1.0, 0.0, TAU, 96, rim, 1.5, true)
	draw_circle(c, R_IN, Color(face.darkened(0.15) if st != "parchment" else face.lightened(0.05), maxf(fa, 0.85)))
	draw_arc(c, R_IN, 0.0, TAU, 64, rim, 2.0 if st != "simple" else 1.2, true)
	var hint := _wheel_title if _radial_pick < 0 or _radial_pick >= _wheel.size() else String(_wheel[_radial_pick][0])
	var hw := bold.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
	_ink(bold, c + Vector2(-hw * 0.5, 4), hint, 11, lit_ink, st)
	if _mouse_mode and (_radial_pick < 0 or _radial_pick >= _wheel.size()):
		var tip := "MOVE THE MOUSE, LET GO"
		var tw := font.get_string_size(tip, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		draw_string_outline(font, c + Vector2(-tw * 0.5, R_OUT + 24.0), tip, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, 3, Color(0, 0, 0, 0.85))
		draw_string(font, c + Vector2(-tw * 0.5, R_OUT + 24.0), tip, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UiArt.CREAM)
	for i in _wheel.size():
		var ang := step * i
		var at := c + Vector2(sin(ang), -cos(ang)) * 112.0
		var picked := i == _radial_pick
		var text := String(_wheel[i][0])
		var art: String = Look.order_art(String(_wheel[i][1]))
		var tex: Texture2D = Look.art(art) if art != "" else null
		var fs := 10
		var w := bold.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		if tex:
			var isz := 34.0 if picked else 30.0
			var ir := Rect2(at - Vector2(isz * 0.5, isz * 0.5 + 9.0), Vector2(isz, isz))
			draw_texture_rect(tex, ir, false)
			if picked:
				draw_rect(ir.grow(1.5), lit_ink, false, 1.5)
			_ink(bold, Vector2(at.x - w * 0.5, ir.end.y + 12.0), text, fs, lit_ink if picked else ink, st)
		else:
			_ink(bold, Vector2(at.x - w * 0.5, at.y + 4.0), text, fs, lit_ink if picked else ink, st)


## A word on the wheel: ink on parchment, outlined light letters on the dark looks.
func _ink(f: Font, at: Vector2, t: String, fs: int, col: Color, st: String) -> void:
	if st != "parchment":
		draw_string_outline(f, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0, 0, 0, 0.85))
	draw_string(f, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func open_window(id: String) -> void:
	if ui == null:
		return
	match id:
		"group":
			open_group()
		"hero":
			ui.open_hero("equipment")
		"skills":
			ui.open_hero("skills")
		"bags":
			ui.show_sheet("inventory")
		"ac_styles":
			PlayerData.window_toggle.emit("ac_styles")
		"map":
			if ui.map_window:
				ui.map_window.player = ui.player
				ui.map_window.toggle_window()
		"journal":
			if ui.journal:
				ui.journal.toggle_window()
		"guild":
			if ui.get("guild_window"):
				ui.guild_window.toggle_window()
		"options":
			if ui.options:
				ui.options.toggle_window()
