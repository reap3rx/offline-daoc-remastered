extends ClassicWindow
## The GM build tool's window (owner 2026-12-05: "being able to easily scroll through building and prop types,
## selecting a category and being able to cycle through them with the mouse wheel would be great. Easily picking them
## up and rotating them/deleting them, naming them, etc."). Categories on the left, the category's models in the
## middle (click one to pick it up), and on the right what you're holding or have selected: its name, the place it
## belongs to, a note, and its turn / height / size. The world side (the ghost, the clicks, the wheel) is
## world/gm_build_tool.gd, which owns this window.

const BODY := Vector2(660, 440)
const CAT_W := 140.0
const LIST_W := 230.0

var tool_ref                                    # world/gm_build_tool.gd
var _title: Label
var _cat_buttons := {}                       # category -> Button
var _search: LineEdit
var _scroll: ScrollContainer
var _list: VBoxContainer
var _item_buttons: Array = []                # in the list's order: [Button, catalog item]
var _head: Label
var _model: Label
var _name: LineEdit
var _group: LineEdit
var _note: TextEdit
var _clear: Button
var _turn: Label
var _height: Label
var _size: Label
var _move: Button
var _copy: Button
var _delete: Button
var _deselect: Button
var _undo: Button
var _labels: Button
var _status: Label
var _file: Label
var _quiet := false                          # (filling the fields from code: no edits sent back)


func build() -> void:
	closable = true
	_title = UiArt.label("BUILD", 10, UiArt.GOLD_HI)
	_title.position = Vector2(8, 4)
	_title.size = Vector2(BODY.x - 16, 14)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_title)
	# categories
	var ch := UiArt.label("CATEGORY", 8, UiArt.GOLD)
	ch.position = Vector2(10, 24)
	ch.size = Vector2(CAT_W, 12)
	add_child(ch)
	var cats := ScrollContainer.new()
	cats.position = Vector2(8, 38)
	cats.size = Vector2(CAT_W, BODY.y - 98)
	cats.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(cats)
	var cbox := VBoxContainer.new()
	cbox.add_theme_constant_override("separation", 3)
	cats.add_child(cbox)
	for c in tool_ref.categories():
		var b := UiArt.button(String(c), Vector2(CAT_W - 12, 18), 8)
		b.tooltip_text = "%d MODELS" % tool_ref.items_in(String(c)).size()
		b.pressed.connect(func(): tool_ref.set_category(String(c)))
		cbox.add_child(b)
		_cat_buttons[String(c)] = b
	# the category's models
	var x2 := CAT_W + 16.0
	_search = LineEdit.new()
	_search.position = Vector2(x2, 22)
	_search.size = Vector2(LIST_W, 18)
	_search.placeholder_text = "search every category..."
	_style_edit(_search)
	_search.text_changed.connect(func(_t): _fill_list())
	add_child(_search)
	_scroll = ScrollContainer.new()
	_scroll.position = Vector2(x2, 44)
	_scroll.size = Vector2(LIST_W, BODY.y - 104)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 2)
	_scroll.add_child(_list)
	# what you hold / have selected
	var x3 := x2 + LIST_W + 10.0
	var w3 := BODY.x - x3 - 10.0
	_head = UiArt.label("NOTHING SELECTED", 9, UiArt.GOLD_HI)
	_head.position = Vector2(x3, 22)
	_head.size = Vector2(w3, 12)
	add_child(_head)
	_model = UiArt.label("", 8, UiArt.CREAM, false)
	_model.position = Vector2(x3, 36)
	_model.size = Vector2(w3, 24)
	_model.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_model)
	var y := 62.0
	_name = _field("NAME", x3, y, w3, "e.g. Eithne's cottage")
	y += 40.0
	_group = _field("PLACE", x3, y, w3, "e.g. Mag Mell south lane")
	y += 40.0
	var nl := UiArt.label("NOTE", 8, UiArt.GOLD)
	nl.position = Vector2(x3, y)
	nl.size = Vector2(w3, 12)
	add_child(nl)
	_note = TextEdit.new()
	_note.position = Vector2(x3, y + 13)
	_note.size = Vector2(w3, 46)
	_note.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_note.placeholder_text = "Who lives here, what it's for..."
	_style_edit(_note)
	_note.text_changed.connect(func(): _sent("note", _note.text))
	add_child(_note)
	y += 64.0
	_clear = UiArt.button("CLEAR TREES UNDER IT: OFF", Vector2(w3, 18), 8)
	_clear.position = Vector2(x3, y)
	_clear.tooltip_text = "HIDES THE ZONE'S OWN TREES AND ROCKS UNDER THIS PIECE (TAKES EFFECT WHEN IT IS PLACED)"
	_clear.pressed.connect(func(): tool_ref.toggle_clear())
	add_child(_clear)
	y += 24.0
	_turn = _stepper("TURN", x3, y, w3, func(d): tool_ref.nudge("turn", d), 15.0)
	y += 22.0
	_height = _stepper("HEIGHT", x3, y, w3, func(d): tool_ref.nudge("lift", d), 0.1)
	y += 22.0
	_size = _stepper("SIZE", x3, y, w3, func(d): tool_ref.nudge("scale", d), 0.05)
	y += 26.0
	var bw := (w3 - 6.0) / 2.0
	_move = _btn("MOVE", Vector2(x3, y), Vector2(bw, 18), func(): tool_ref.move_selected())
	_copy = _btn("COPY", Vector2(x3 + bw + 6.0, y), Vector2(bw, 18), func(): tool_ref.copy_selected())
	y += 22.0
	_delete = _btn("DELETE", Vector2(x3, y), Vector2(bw, 18), func(): tool_ref.delete_selected())
	_deselect = _btn("PUT DOWN", Vector2(x3 + bw + 6.0, y), Vector2(bw, 18), func(): tool_ref.drop())
	# the bottom: undo, labels, what just happened, the controls
	var by := BODY.y - 54.0
	_undo = _btn("UNDO", Vector2(8, by), Vector2(66, 18), func(): tool_ref.undo())
	_labels = _btn("LABELS: ON", Vector2(80, by), Vector2(90, 18), func(): tool_ref.toggle_labels())
	_status = UiArt.label("", 8, UiArt.CREAM, false)
	_status.position = Vector2(178, by + 3)
	_status.size = Vector2(BODY.x - 188, 12)
	_status.clip_text = true
	add_child(_status)
	var help := UiArt.label("WHEEL: NEXT / PREVIOUS MODEL    SHIFT+WHEEL: TURN 15 (WITH CTRL: 1)    CTRL+WHEEL: RAISE / LOWER" +
			"    ALT+WHEEL: SIZE\nLEFT CLICK: PLACE (HOLD SHIFT TO KEEP PLACING)    ESC / RIGHT CLICK: PUT DOWN    CLICK A PIECE: SELECT" +
			"    DELETE: REMOVE    CTRL+Z: UNDO", 7, UiArt.DIM, false)
	help.position = Vector2(10, by + 22)
	help.size = Vector2(BODY.x - 20, 22)
	add_child(help)
	_file = UiArt.label("", 6, UiArt.DIM, false)
	_file.position = Vector2(10, BODY.y - 12)
	_file.size = Vector2(BODY.x - 20, 10)
	_file.clip_text = true
	add_child(_file)
	set_window_size(BODY)


func _field(caption: String, x: float, y: float, w: float, hint: String) -> LineEdit:
	var l := UiArt.label(caption, 8, UiArt.GOLD)
	l.position = Vector2(x, y)
	l.size = Vector2(w, 12)
	add_child(l)
	var e := LineEdit.new()
	e.position = Vector2(x, y + 13)
	e.custom_minimum_size = Vector2(w, 22)
	e.size = Vector2(w, 22)
	e.placeholder_text = hint
	_style_edit(e)
	var key := "name" if caption == "NAME" else "group"
	e.text_changed.connect(func(t): _sent(key, t))
	e.text_submitted.connect(func(_t): e.release_focus())
	add_child(e)
	return e


func _stepper(caption: String, x: float, y: float, w: float, step: Callable, by: float) -> Label:
	var l := UiArt.label(caption, 8, UiArt.GOLD)
	l.position = Vector2(x, y + 3)
	l.size = Vector2(52, 12)
	add_child(l)
	_btn("-", Vector2(x + 54, y), Vector2(26, 18), func(): step.call(-by))
	var v := UiArt.label("", 8, UiArt.CREAM, false)
	v.position = Vector2(x + 84, y + 3)
	v.size = Vector2(w - 118, 12)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(v)
	_btn("+", Vector2(x + w - 26, y), Vector2(26, 18), func(): step.call(by))
	return v


func _btn(text: String, at: Vector2, s: Vector2, f: Callable) -> Button:
	var b := UiArt.button(text, s, 8)
	b.position = at
	b.pressed.connect(f)
	add_child(b)
	return b


func _sent(key: String, value: String) -> void:
	if not _quiet:
		tool_ref.set_text(key, value)


func _style_edit(c: Control) -> void:
	c.add_theme_font_override("font", UiArt.font(false))
	c.add_theme_font_size_override("font_size", 10)
	c.add_theme_color_override("font_color", UiArt.CREAM)
	c.add_theme_stylebox_override("normal", _box(false))
	c.add_theme_stylebox_override("focus", _box(true))


static func _box(hi: bool) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.05, 0.045, 0.04, 0.95)
	s.border_color = UiArt.GOLD if hi else UiArt.GOLD.darkened(0.45)
	s.set_border_width_all(1)
	s.set_content_margin_all(3)
	return s


# ---------------------------------------------------------------- filled from the tool

## The category's list (or, with words in the search box, every model whose name has them).
func _fill_list() -> void:
	for c in _list.get_children():
		c.queue_free()
	_item_buttons.clear()
	var words := _search.text.strip_edges().to_lower()
	var items: Array = tool_ref.search(words) if words != "" else tool_ref.items_in(tool_ref.category)
	for it in items:
		var b := UiArt.button(String(it.name), Vector2(LIST_W - 14, 16), 8)
		b.tooltip_text = "%s\n%s (ZONE %d)  -  USED %d TIMES IN THE GAME%s" % [String(it.name), String(it.file).get_file(),
				int(it.zone), int(it.get("uses", 0)), "" if words == "" else "\n" + String(it.cat).to_upper()]
		var item: Dictionary = it
		b.pressed.connect(func(): tool_ref.pick_up(item))
		_list.add_child(b)
		_item_buttons.append([b, it])
	refresh()


func show_category() -> void:
	for c in _cat_buttons:
		var b: Button = _cat_buttons[c]
		b.add_theme_color_override("font_color", UiArt.GOLD_HI if c == tool_ref.category else UiArt.CREAM)
	if _search.text != "":
		_search.text = ""
	_fill_list()
	_scroll.scroll_vertical = 0


## Everything that shows the tool's state, now.
func refresh() -> void:
	_title.text = "BUILD  -  %s  (%d PLACED HERE)" % [tool_ref.zone_name().to_upper(), tool_ref.zone_count()]
	var held: Dictionary = tool_ref.current()
	var holding: bool = tool_ref.is_holding()
	var sel: bool = not holding and not held.is_empty()
	_head.text = ("HOLDING" if holding else ("SELECTED" if sel else "NOTHING SELECTED"))
	_model.text = "" if held.is_empty() else "%s  (%s)" % [String(held.get("model", "")), String(held.get("cat", ""))]
	_quiet = true
	for pair in [[_name, "name"], [_group, "group"]]:
		var e: LineEdit = pair[0]
		var v := String(held.get(pair[1], tool_ref.sticky_group if pair[1] == "group" else ""))
		if not e.has_focus() and e.text != v:
			e.text = v
	var nv := String(held.get("note", ""))
	if not _note.has_focus() and _note.text != nv:
		_note.text = nv
	_quiet = false
	var on := not held.is_empty()
	for c in [_name, _group]:
		(c as LineEdit).editable = on
	_note.editable = on
	_clear.text = "CLEAR TREES UNDER IT: %s" % ("ON" if float(held.get("clear", 0.0)) > 0.0 else "OFF")
	_clear.disabled = not on
	_turn.text = "%d" % roundi(float(held.get("yaw", 0.0))) if on else "-"
	_height.text = "%+.1f M" % float(held.get("lift", 0.0)) if on else "-"
	_size.text = "%d%%" % roundi(float(held.get("scale", 1.0)) * 100.0) if on else "-"
	_move.disabled = not sel
	_copy.disabled = not sel
	_delete.disabled = not sel
	_deselect.disabled = not on
	_undo.disabled = not tool_ref.can_undo()
	_labels.text = "LABELS: %s" % ("ON" if tool_ref.labels_on else "OFF")
	_file.text = "SAVED TO " + tool_ref.file_path()
	# the model in hand, lit in the list and scrolled into view
	var cur := String(held.get("file", "")) + "|" + str(held.get("zone", ""))
	for pair in _item_buttons:
		var b: Button = pair[0]
		var it: Dictionary = pair[1]
		var lit := holding and String(it.file) + "|" + str(it.zone) == cur
		b.add_theme_color_override("font_color", UiArt.GOLD_HI if lit else UiArt.CREAM)
		if lit:
			_scroll.ensure_control_visible(b)


func say(text: String) -> void:
	_status.text = text.to_upper()


## A text box has the keyboard (the tool's Delete and Ctrl+Z leave it alone then).
func typing() -> bool:
	return _name.has_focus() or _group.has_focus() or _note.has_focus() or _search.has_focus()


func release_text() -> void:
	for c in [_name, _group, _note, _search]:
		(c as Control).release_focus()
