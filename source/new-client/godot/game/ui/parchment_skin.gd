extends RefCounted
## The storybook look for the game's windows (owner 2026-12-01: "get away from DAoC's default UI look as much as
## possible ... this parchment paper look ... would apply to things like the shop ui and others. The Hero panel could
## look like a scroll opened horizontally"). A window on the list below is dressed once it's made (GameUI._add): its
## frame bitmap becomes a sheet of parchment (the NPC page's paper, parchment_page.gd), and everything in it - now and
## whatever it adds later - is re-inked for paper: light text made into dark ink of its own hue (cream to brown, gold
## to deep gold, an item's con colour to its darker shade), dark panels and bands to a tan wash, the old bar buttons
## to paper buttons with a red edge when the pointer is on them, text fields to a pale inset. The window's own code is
## untouched; its pictures (icons, slots, the paperdoll) stay as they are. The Hero panel gets wooden rods at its ends.

const IDS := ["hero", "bags", "journal", "info", "trainer", "merchant", "vault", "exchange", "options", "raid", "benefits",
		"siege", "emblem", "guild", "poisons", "potions", "ac_styles", "events", "guide", "companion_sheet", "map",
		# (owner 2026-12-04: "we don't need ANY of the old UI elements ... if there are any other ones that use the old UI
		# and have not been updated to our new UI, lets fix those too")
		"quiver", "reputation", "tiertune", "zonemark", "warmap", "release", "minigroup", "target", "companion_sell",
		"conc", "minipet"]

const INK := Color(0.30, 0.15, 0.08)
const INK_SOFT := Color(0.42, 0.28, 0.16)
const LINK := Color(0.55, 0.12, 0.06)
const TAN := Color(0.62, 0.48, 0.30)

static var _hooked := false
static var _paper_shader: Shader


static func dress_if(w: ClassicWindow) -> void:
	if w != null and w.window_id in IDS and not w.has_meta("parchment"):
		dress(w)


static func dress(w: ClassicWindow) -> void:
	w.set_meta("parchment", true)
	w.set_frame(w.frame_name)                               # (ClassicWindow.set_frame lays paper for a dressed window)
	if w.window_id == "hero":
		_rods(w)
	w.set_meta("ui_id", w.window_id)                       # (its UI TRANSPARENCY slider: UiOpacity)
	load("res://game/ui/ui_opacity.gd").apply(w)
	w.resized.connect(func():
		if w.frame is ColorRect and w.frame.name == "Paper":
			fit(w.frame, w.size))
	ink_tree(w)
	w.visibility_changed.connect(func():
		if w.visible:
			ink_tree(w))
	if not _hooked and w.is_inside_tree():
		_hooked = true
		w.get_tree().node_added.connect(_on_added)


## Any panel of our own (a menu, a tracker, the chat - not a ClassicWindow) on parchment (owner 2026-12-04: "remember
## that we don't need ANY of the old UI elements"): a sheet laid behind its children, then inked like a dressed
## window - what it adds later too. Its transparency follows the UI TRANSPARENCY slider for its id (UiOpacity).
static func dress_panel(c: Control, id := "") -> ColorRect:
	var r: ColorRect = c.get_node_or_null("Paper")
	if r == null:
		r = paper(c.size)
		r.show_behind_parent = true                          # (under the panel's own drawing too: the trackers draw theirs)
		c.add_child(r)
		c.move_child(r, 0)
		c.resized.connect(func(): fit(r, c.size))
	else:
		fit(r, c.size)
	c.set_meta("parchment", true)
	if id != "":
		c.set_meta("ui_id", id)
		load("res://game/ui/ui_opacity.gd").apply(c)
	ink_tree(c)
	if not _hooked and c.is_inside_tree():
		_hooked = true
		c.get_tree().node_added.connect(_on_added)
	elif not _hooked:
		c.tree_entered.connect(func():
			if not _hooked:
				_hooked = true
				c.get_tree().node_added.connect(_on_added), CONNECT_ONE_SHOT)
	return r


## The sheet of parchment a dressed window stands on (ClassicWindow.set_frame / _fit_frame).
static func paper(size: Vector2) -> ColorRect:
	if _paper_shader == null:
		_paper_shader = Shader.new()
		_paper_shader.code = load("res://game/ui/parchment_page.gd").PAPER_SHADER
	var r := ColorRect.new()
	r.name = "Paper"
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = _paper_shader
	m.set_shader_parameter("edge", 8.0)
	m.set_shader_parameter("seed", randf() * 50.0)
	r.material = m
	fit(r, size)
	return r


static func fit(r: ColorRect, size: Vector2) -> void:
	r.position = Vector2(-3, -3)
	r.size = size + Vector2(6, 6)
	(r.material as ShaderMaterial).set_shader_parameter("px_size", r.size)


## The Hero panel as a scroll opened sideways: a turned wooden rod at each end, its knobs showing.
static func _rods(w: ClassicWindow) -> void:
	for side in [0, 1]:
		var rod := Panel.new()
		rod.name = "Rod%d" % side
		rod.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.40, 0.24, 0.12)
		sb.border_color = Color(0.22, 0.12, 0.05)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(4)
		sb.shadow_color = Color(0, 0, 0, 0.35)
		sb.shadow_size = 3
		rod.add_theme_stylebox_override("panel", sb)
		var hi := ColorRect.new()                           # its turned sheen
		hi.color = Color(1.0, 0.8, 0.55, 0.18)
		hi.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rod.add_child(hi)
		w.add_child(rod)
		var place := func():
			rod.size = Vector2(9, w.size.y + 14)
			rod.position = Vector2(-7 if side == 0 else w.size.x - 2, -7)
			hi.position = Vector2(2, 2)
			hi.size = Vector2(2, rod.size.y - 4)
		place.call()
		w.resized.connect(place)


static func _on_added(n: Node) -> void:
	if not (n is Control):
		return
	var p: Node = n.get_parent()
	while p != null:
		if p is Window:
			return                                          # (a popup of its own - a tooltip: owner 2026-12-02, "tool tips
		if p is ClassicWindow or (p is Control and p.has_meta("parchment")):   # are still transparent": its dark box was
			if p.has_meta("parchment"):                     # washed tan, its cream text inked brown; it keeps its own look)
				_ink_later.call_deferred(n)
			return
		p = p.get_parent()


static func _ink_later(n: Variant) -> void:      # (untyped: it may be gone by then)
	if is_instance_valid(n):
		ink_tree(n as Node)


static func ink_tree(n: Node) -> void:
	if n is Window:
		return                                             # (a tooltip or popup open over it keeps its own look)
	if n is Control:
		ink(n as Control)
	for c in n.get_children():
		ink_tree(c)


## A colour for dark stone made into ink for paper: pale greys and creams become brown ink; a coloured one keeps its
## hue, darkened (gold to deep gold, an item's con colour to its darker shade). Dark colours stay.
static func ink_of(c: Color) -> Color:
	if c.get_luminance() < 0.42:
		return c
	if c.s < 0.28:
		return Color(INK, c.a)
	if c.v >= 0.95 and c.s >= 0.45 and c.h >= 0.07 and c.h <= 0.17:
		return Color(LINK, c.a)                             # (the brightest gold - a lit tab, a heading: red rubric)
	return Color.from_hsv(c.h, clampf(c.s * 1.05, 0.0, 1.0), 0.40, c.a)


## For a window's own drawing (_draw): pen() its text colour, fill() its bands, shade() its text outline - each the
## colour unchanged unless the window stands on parchment.
static func on_paper(ci: CanvasItem) -> bool:
	if ci.has_meta("_paper"):
		return true
	var p: Node = ci
	while p != null:
		if p is Window:
			return false                                    # (a tooltip's own drawing: not on the paper)
		if p is ClassicWindow or (p is Control and p.has_meta("parchment")):
			if p.has_meta("parchment"):
				ci.set_meta("_paper", true)
				return true
			return false
		p = p.get_parent()
	return false


static func pen(ci: CanvasItem, c: Color) -> Color:
	return ink_of(c) if on_paper(ci) else c


static func fill(ci: CanvasItem, c: Color) -> Color:
	if not on_paper(ci):
		return c
	if c.get_luminance() < 0.3:
		return Color(TAN, clampf(c.a * 0.5, 0.06, 0.3))
	return Color(LINK, c.a * 0.6) if c.v >= 0.95 and c.s > 0.4 else Color(INK, c.a * 0.5)


static func shade(ci: CanvasItem, c: Color) -> Color:
	return Color(0, 0, 0, 0) if on_paper(ci) else c


## [color=...] in a text's markup, made into ink.
static var _bb_re: RegEx


static func ink_bbcode(t: String) -> String:
	if not "[color=" in t:
		return t
	if _bb_re == null:
		_bb_re = RegEx.create_from_string("\\[color=([#0-9a-zA-Z_]+)\\]")
	var out := ""
	var at := 0
	for m in _bb_re.search_all(t):
		out += t.substr(at, m.get_start() - at)
		var col := Color.from_string(m.get_string(1), Color(-1, 0, 0))
		out += m.get_string() if col.r < 0 else "[color=#%s]" % ink_of(col).to_html(col.a < 1.0)
		at = m.get_end()
	return out + t.substr(at)


static func ink(c: Control) -> void:
	if c.name == "Paper" or String(c.name).begins_with("Rod") or c.has_meta("no_ink"):
		return                                             # (no_ink: a control that keeps its own colours)
	if c.has_meta("_inking"):
		return
	c.set_meta("_inking", true)
	_ink(c)
	c.remove_meta("_inking")
	if not c.has_meta("_inked"):                              # (a window that sets its colours again later - a lit
		c.set_meta("_inked", true)                            # tab, a refreshed row - is inked again)
		c.theme_changed.connect(_reink.bind(c))
		if c is RichTextLabel:
			c.draw.connect(_ink_text.bind(c))
		if c is NinePatchRect:
			_stone_to_paper(c as NinePatchRect)


static func _reink(c: Control) -> void:
	if is_instance_valid(c) and not c.has_meta("_inking") and not c.has_meta("_reink"):
		c.set_meta("_reink", true)
		_reink_now.call_deferred(c)


static func _reink_now(c: Variant) -> void:
	if is_instance_valid(c):
		(c as Control).remove_meta("_reink")
		ink(c as Control)


static func _ink_text(r: RichTextLabel) -> void:
	if r.bbcode_enabled and r.text != "" and r.get_meta("_bb", "") != r.text:
		var t := ink_bbcode(r.text)
		r.set_meta("_bb", t)
		if t != r.text:
			r.set_deferred("text", t)


## A stone panel of the old art inside a dressed window (the training preview's interact.bmp) laid over with its own
## torn sheet; small pictures stay.
static func _stone_to_paper(np: NinePatchRect) -> void:
	var k: Vector2 = np.get_global_transform().get_scale()
	if np.texture == null or np.size.x * k.x < 120.0 or np.size.y * k.y < 120.0:
		return
	np.self_modulate = Color(1, 1, 1, 0)
	var r := paper(np.size)
	(r.material as ShaderMaterial).set_shader_parameter("edge", 8.0 / maxf(k.x, 0.01))
	r.position = Vector2.ZERO
	r.size = np.size
	(r.material as ShaderMaterial).set_shader_parameter("px_size", r.size)
	np.add_child(r)
	np.resized.connect(func():
		r.size = np.size
		(r.material as ShaderMaterial).set_shader_parameter("px_size", r.size))


static func _ink(c: Control) -> void:
	for key in ["font_color", "default_color", "font_hover_color", "font_focus_color", "font_pressed_color",
			"font_hover_pressed_color", "font_selected_color", "font_placeholder_color", "font_uneditable_color",
			"font_disabled_color"]:
		if c.has_theme_color_override(key):
			var to := ink_of(c.get_theme_color(key))
			if key in ["font_hover_color", "font_hover_pressed_color", "font_focus_color"]:
				to = LINK
			_color(c, key, to)
	if c.has_theme_color_override("font_shadow_color"):
		_color(c, "font_shadow_color", Color(0, 0, 0, 0))
	if c.has_theme_color_override("font_outline_color") and c.get_theme_constant("outline_size") != 0:
		c.add_theme_constant_override("outline_size", 0)
	if c is Label or c is RichTextLabel:
		if not c.has_theme_color_override("font_color") and not c.has_theme_color_override("default_color"):
			c.add_theme_color_override("font_color" if c is Label else "default_color", INK)
	if c is Button:
		_button(c as Button)
	elif c is LineEdit or c is TextEdit or c is SpinBox:
		_field(c)
	elif c is ColorRect:
		var r := c as ColorRect
		if r.get_meta("_col", Color(-1, 0, 0)) != r.color:     # (each colour it's given, inked once)
			if r.color.a > 0.2 and r.color.get_luminance() < 0.3:
				r.color = Color(TAN, clampf(r.color.a * 0.35, 0.08, 0.35))
			elif r.color.a > 0.2 and r.color.get_luminance() > 0.55 and r.size.y <= 3.0:
				r.color = Color(INK, r.color.a * 0.5)          # (a gold rule: a brown one)
			r.set_meta("_col", r.color)
	elif c is PanelContainer or c is Panel or c is ItemList or c is ScrollContainer:
		for key in ["panel", "bg"]:
			if c.has_theme_stylebox_override(key):
				_box(c, key, _wash(c.get_theme_stylebox(key)))


## Set only what differs (each override set tells the control its look changed, and that inks it again).
static func _color(c: Control, key: String, col: Color) -> void:
	if not c.has_theme_color_override(key) or c.get_theme_color(key) != col:
		c.add_theme_color_override(key, col)


static func _box(c: Control, key: String, sb: StyleBox) -> void:
	if not c.has_theme_stylebox_override(key) or c.get_theme_stylebox(key) != sb:
		c.add_theme_stylebox_override(key, sb)


## A dark StyleBoxFlat as a tan wash with a brown edge; a picture box (the old art) as nothing. A box already washed
## (or one of ours) stays as it is.
static var _empty := StyleBoxEmpty.new()


static func _wash(sb: StyleBox) -> StyleBox:
	if sb == null or sb.has_meta("_washed"):
		return sb
	if sb is StyleBoxFlat:
		var f := (sb as StyleBoxFlat).duplicate() as StyleBoxFlat
		if f.bg_color.get_luminance() < 0.35:
			f.bg_color = Color(TAN, clampf(f.bg_color.a * 0.3, 0.0, 0.3))
		f.border_color = Color(INK, clampf(f.border_color.a * 0.6, 0.0, 0.6))
		f.set_meta("_washed", true)
		return f
	if sb is StyleBoxTexture:
		return _empty
	return sb


static var _btn := {}


static func _button_style(state: String) -> StyleBox:
	if not _btn.has(state):
		var sb := StyleBoxFlat.new()
		sb.bg_color = {"normal": Color(0.86, 0.76, 0.56, 0.9), "hover": Color(0.92, 0.83, 0.62, 1.0),
				"pressed": Color(0.74, 0.62, 0.42, 1.0), "disabled": Color(0.8, 0.74, 0.62, 0.5)}.get(state, Color(0.86, 0.76, 0.56))
		sb.border_color = LINK if state in ["hover", "pressed"] else Color(INK, 0.55)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(2)
		sb.content_margin_left = 3
		sb.content_margin_right = 3
		sb.set_meta("_washed", true)
		_btn[state] = sb
	return _btn[state]


## A button of the old bar art as a paper one; its text colours are inked by _ink like any other's (so a lit tab -
## the window's brightest gold - reads in red).
static func _button(b: Button) -> void:
	var textured := false
	for key in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		if b.has_theme_stylebox_override(key) and b.get_theme_stylebox(key) is StyleBoxTexture:
			textured = true
	if textured and b.text != "":
		for key in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			_box(b, key, _button_style("hover" if key == "hover_pressed" else key))
		if not b.has_theme_color_override("font_color"):
			b.add_theme_color_override("font_color", INK)
		_color(b, "font_hover_color", LINK)
		_color(b, "font_pressed_color", LINK)
		_color(b, "font_hover_pressed_color", LINK)
		_color(b, "font_disabled_color", Color(INK, 0.4))
		if b.get_theme_constant("outline_size") != 0:
			b.add_theme_constant_override("outline_size", 0)
	elif b.flat or (b.has_theme_stylebox_override("normal") and b.get_theme_stylebox("normal") is StyleBoxFlat):
		for key in ["normal", "hover", "pressed", "focus"]:
			if b.has_theme_stylebox_override(key):
				_box(b, key, _wash(b.get_theme_stylebox(key)))


static var _field_box: StyleBoxFlat


static func _field(c: Control) -> void:
	if _field_box == null:
		_field_box = StyleBoxFlat.new()
		_field_box.bg_color = Color(1.0, 0.97, 0.88, 0.55)
		_field_box.border_color = Color(INK, 0.45)
		_field_box.set_border_width_all(1)
		_field_box.set_corner_radius_all(2)
		_field_box.content_margin_left = 3
		_field_box.set_meta("_washed", true)
	for key in ["normal", "focus", "read_only"]:
		_box(c, key, _field_box)
	_color(c, "font_color", INK)
	_color(c, "caret_color", INK)
	_color(c, "font_placeholder_color", Color(INK, 0.45))
