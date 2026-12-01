extends CanvasLayer
## The storybook page (owner 2026-12-01: "like a piece of parchment paper ... bright, readable, looks like an old
## storybook" - away from the old client's frames). Talking to an NPC who has something for you opens it: their name
## and what they are under a round medallion, their greeting, and what you can do with them as choices - browse their
## wares, train, the quests they offer, their [keywords] (a teleporter's destinations, a healer's services) - with
## Goodbye at the foot. An NPC with only a line to say still just speaks it over their head (server_world.gd). A story
## quest's moments (StoryDialog "#DLG|": its offer, a question answered, a decision, its reward, its end) are pages too:
## the offer is the quest page - its title, the giver's words, Objectives, Rewards, ACCEPT and DECLINE.
## Each button shows its keyboard key and its controller button (owner: "show the button for each UI mode"): the
## numbers pick a choice, Space accepts, Esc closes; on the pad the pointer starts on the first choice and stays on the
## page (Pad keeps to the newest "ui_modal"), A picks, B closes.
## One under the scene root ("ParchmentPage"), made the first time something opens it (of()).

const StoryDialogScript := preload("res://game/ui/story_dialog.gd")

static func of(from: Node) -> Node:
	var tree := from.get_tree()
	if tree == null:
		return null
	var p: Node = tree.root.get_node_or_null("ParchmentPage")
	if p == null:
		p = load("res://game/ui/parchment_page.gd").new()
		p.name = "ParchmentPage"
		tree.root.add_child(p)
	return p


# ---------------------------------------------------------------- the look

const INK := Color(0.30, 0.13, 0.07)
const INK_SOFT := Color(0.36, 0.22, 0.12)
const LINK := Color(0.55, 0.12, 0.06)
const PAPER := Color(0.95, 0.88, 0.70)
const BANNER := Color(0.83, 0.72, 0.52)
const RED := Color(0.62, 0.21, 0.14)
const GREY := Color(0.62, 0.58, 0.52)

const PAPER_SHADER := """shader_type canvas_item;
uniform vec2 px_size = vec2(500.0, 600.0);
uniform vec3 paper : source_color = vec3(0.95, 0.88, 0.70);
uniform vec3 burn : source_color = vec3(0.45, 0.27, 0.12);
uniform float edge = 26.0;
uniform float seed = 0.0;

float h21(vec2 p) {
	uvec2 q = uvec2(ivec2(floor(p)) + ivec2(8192));
	uint h = (q.x * 1597334677u) ^ (q.y * 3812015801u);
	h = (h ^ (h >> 15u)) * 2246822519u;
	h ^= h >> 13u;
	return float(h) * (1.0 / 4294967295.0);
}
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { float v = 0.0; float a = 0.5; for (int k = 0; k < 5; k++) { v += a * vn(p); p *= 2.03; a *= 0.5; } return v; }

void fragment() {
	vec2 p = UV * px_size;
	vec2 q = abs(p - px_size * 0.5) - (px_size * 0.5 - edge * 0.6);
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);           // < 0 inside
	float rag = (fbm(p * 0.045 + seed) - 0.5) * edge * 0.9 + (fbm(p * 0.21 + seed * 2.0) - 0.5) * 5.0;
	float e = d + rag;
	if (e > 0.0) { COLOR = vec4(0.0); }
	else {
		float n = fbm(p * 0.006 + seed) * 0.6 + fbm(p * 0.03) * 0.3 + h21(floor(p * 0.7)) * 0.1;
		vec3 c = paper * (0.9 + 0.16 * n);
		float stain = smoothstep(0.62, 0.8, fbm(p * 0.008 + 11.0 + seed));
		c = mix(c, c * vec3(0.86, 0.76, 0.6), stain * 0.55);
		float near = smoothstep(-edge * 1.6, 0.0, e);                    // the edge browned, burnt at the very rim
		c = mix(c, burn, near * near * 0.7);
		c = mix(c, burn * 0.55, smoothstep(-3.0, 0.0, e) * 0.85);
		COLOR = vec4(c, smoothstep(0.0, -1.5, e));
	}
}
"""

var _root: Control
var _page: Control
var _k := 1.0
var _w := 480.0


func _ready() -> void:
	layer = 39
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)


func _view() -> Vector2:
	return get_viewport().get_visible_rect().size


static var _faces := {}


static func face(bold: bool) -> Font:
	var key := "b" if bold else "r"
	if not _faces.has(key):
		var f := FontVariation.new()
		f.base_font = UiArt._file("alegreya.ttf")
		f.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 760 if bold else 480}
		_faces[key] = f
	return _faces[key]


func _label(text: String, px: float, col := INK, bold := false, width := 0.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.horizontal_alignment = align
	l.add_theme_font_override("font", face(bold))
	l.add_theme_font_size_override("font_size", int(round(px * _k)))
	l.add_theme_color_override("font_color", col)
	if width > 0.0:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = width
	return l


## Their words: paragraphs apart, each [keyword] in dark red, clickable.
func _words(t: String, px: float, width: float, col := INK) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.custom_minimum_size = Vector2(width, 0)
	r.mouse_filter = Control.MOUSE_FILTER_PASS
	r.add_theme_font_override("normal_font", face(false))
	r.add_theme_font_override("bold_font", face(true))
	r.add_theme_font_size_override("normal_font_size", int(round(px * _k)))
	r.add_theme_font_size_override("bold_font_size", int(round(px * _k)))
	r.add_theme_color_override("default_color", col)
	r.add_theme_constant_override("line_separation", int(3 * _k))
	var re := RegEx.create_from_string("\\[([^\\]]+)\\]")
	r.text = re.sub(t.strip_edges().replace("\n", "\n\n").replace("\n\n\n\n", "\n\n"),
			"[url=$1][b][color=#%s]$1[/color][/b][/url]" % LINK.to_html(false), true)
	r.meta_clicked.connect(func(m): _pick_word(String(m)))
	return r


## A section's name on a tan band: "Objectives", "Rewards".
func _banner(t: String, width: float) -> Control:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(BANNER, 0.75)
	sb.set_corner_radius_all(int(3 * _k))
	sb.content_margin_left = 8.0 * _k
	sb.content_margin_top = 1.0 * _k
	sb.content_margin_bottom = 1.0 * _k
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size = Vector2(width * 0.5, 0)
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	p.add_child(_label(t, 17, INK, true))
	return p


## A key or a pad button, drawn as a little cap: [Space], (A).
func _chip(t: String, pad := false) -> Control:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	var cols := {"A": Color(0.22, 0.55, 0.2), "B": Color(0.7, 0.18, 0.14), "X": Color(0.2, 0.38, 0.75), "Y": Color(0.8, 0.6, 0.1)}
	sb.bg_color = cols.get(t, Color(0.2, 0.2, 0.2)) if pad else Color(0.16, 0.13, 0.1, 0.85)
	sb.set_corner_radius_all(int((9 if pad else 3) * _k))
	sb.content_margin_left = (5.0 if pad else 5.0) * _k
	sb.content_margin_right = sb.content_margin_left
	sb.content_margin_top = 0.0
	sb.content_margin_bottom = 0.0
	p.add_theme_stylebox_override("panel", sb)
	var l := Label.new()
	l.text = t
	l.add_theme_font_override("font", face(true))
	l.add_theme_font_size_override("font_size", int(round(13 * _k)))
	l.add_theme_color_override("font_color", Color(0.98, 0.95, 0.88))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(l)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return p


class PageButton extends Button:
	var actions: Array = []

	func pad_actions() -> Array:
		return actions


## A wide button at the page's foot - red for what it's for (ACCEPT), grey for the way out - its key and pad button
## shown at its left.
func _action(text: String, primary: bool, key: String, padb: String, on: Callable) -> Button:
	var b := PageButton.new()
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(0, 38.0 * _k)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var base := RED if primary else GREY
	for st in ["normal", "hover", "focus", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = base.lightened(0.12) if st in ["hover", "focus"] else (base.darkened(0.15) if st == "pressed" else base)
		sb.border_color = Color(1.0, 0.86, 0.5) if st in ["hover", "focus"] else base.darkened(0.35)
		sb.set_border_width_all(int(2 * _k))
		sb.set_corner_radius_all(int(3 * _k))
		b.add_theme_stylebox_override(st, sb)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", int(6 * _k))
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 8.0 * _k
	b.add_child(row)
	row.add_child(_chip(padb, true))
	row.add_child(_chip(key))
	var l := _label(text, 18, Color(0.99, 0.95, 0.86), true)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	b.pressed.connect(on)
	b.actions = [["a", text.to_upper()], ["b", "CLOSE"]]
	return b


## A choice on the page: its number key, a mark and its words; a soft band when the pointer is on it.
func _choice(text: String, n: int, on: Callable, mark := "»") -> Button:
	var b := PageButton.new()
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(_w - 74.0 * _k, 30.0 * _k)
	var none := StyleBoxEmpty.new()
	var lit := StyleBoxFlat.new()
	lit.bg_color = Color(BANNER, 0.55)
	lit.border_color = Color(LINK, 0.6)
	lit.border_width_left = int(3 * _k)
	lit.set_corner_radius_all(int(3 * _k))
	b.add_theme_stylebox_override("normal", none)
	b.add_theme_stylebox_override("hover", lit)
	b.add_theme_stylebox_override("focus", lit)
	b.add_theme_stylebox_override("pressed", lit)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", int(8 * _k))
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 6.0 * _k
	b.add_child(row)
	if n <= 9:
		row.add_child(_chip(str(n)))
	var m := _label(mark, 18, LINK, true)
	m.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(m)
	var l := _label(text, 18, INK, false)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.clip_text = true
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	b.pressed.connect(on)
	b.actions = [["a", "CHOOSE"], ["b", "CLOSE"]]
	return b


# ---------------------------------------------------------------- the medallion

## What an NPC is, for its medallion: from what it offered (wares, training, a quest) or its title.
static func role_of(services: Array, guild: String, has_quest: bool) -> String:
	var g := guild.to_lower()
	if has_quest:
		return "quest"
	if "shop" in services:
		return "merchant"
	if "train" in services or g.contains("trainer") or g.contains("master") or g.contains("mentor"):
		return "trainer"
	if g.contains("healer"):
		return "healer"
	if g.contains("teleport") or g.contains("channeler") or g.contains("stable") or g.contains("porter"):
		return "travel"
	if g.contains("vault") or g.contains("bank") or g.contains("guild"):
		return "keeper"
	if g.contains("guard"):
		return "guard"
	return "talk"


class Medallion extends Control:
	var role := "talk"
	var k := 1.0

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5
		draw_circle(c, r, Color(0.36, 0.22, 0.12))
		draw_circle(c, r * 0.9, Color(0.93, 0.85, 0.66))
		draw_arc(c, r * 0.8, 0, TAU, 40, Color(0.36, 0.22, 0.12, 0.55), 1.2 * k)
		var ink := Color(0.32, 0.15, 0.08)
		var s := r * 0.5
		match role:
			"merchant":                                     # a purse with its tie, a coin
				draw_circle(c + Vector2(0, s * 0.25), s * 0.75, ink)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.45, -s * 0.35), c + Vector2(s * 0.45, -s * 0.35),
						c + Vector2(s * 0.25, -s * 0.8), c + Vector2(-s * 0.25, -s * 0.8)]), ink)
				draw_line(c + Vector2(-s * 0.5, -s * 0.38), c + Vector2(s * 0.5, -s * 0.38), Color(0.93, 0.85, 0.66), 2.0 * k)
				draw_circle(c + Vector2(s * 0.75, s * 0.75), s * 0.32, Color(0.75, 0.55, 0.15))
			"trainer":                                      # crossed swords
				for sg in [-1.0, 1.0]:
					var a := c + Vector2(-s * sg, s)
					var b := c + Vector2(s * sg, -s)
					draw_line(a, b, ink, 3.0 * k)
					var cross := (b - a).orthogonal().normalized() * s * 0.3
					var at := a.lerp(b, 0.22)
					draw_line(at - cross, at + cross, ink, 3.0 * k)
			"quest":                                        # a scroll with its mark
				draw_rect(Rect2(c + Vector2(-s * 0.6, -s * 0.8), Vector2(s * 1.2, s * 1.6)), ink, false, 2.5 * k)
				draw_line(c + Vector2(-s * 0.8, -s * 0.8), c + Vector2(s * 0.8, -s * 0.8), ink, 4.0 * k)
				draw_line(c + Vector2(-s * 0.8, s * 0.8), c + Vector2(s * 0.8, s * 0.8), ink, 4.0 * k)
				draw_line(c + Vector2(0, -s * 0.45), c + Vector2(0, s * 0.2), Color(0.6, 0.14, 0.06), 3.5 * k)
				draw_circle(c + Vector2(0, s * 0.45), 2.2 * k, Color(0.6, 0.14, 0.06))
			"healer":                                       # a cross
				draw_rect(Rect2(c + Vector2(-s * 0.22, -s * 0.85), Vector2(s * 0.44, s * 1.7)), ink)
				draw_rect(Rect2(c + Vector2(-s * 0.85, -s * 0.22), Vector2(s * 1.7, s * 0.44)), ink)
			"travel":                                       # a winding road to a star
				draw_arc(c + Vector2(-s * 0.3, s * 0.3), s * 0.6, PI * 0.5, PI * 1.6, 12, ink, 2.5 * k)
				draw_arc(c + Vector2(s * 0.3, -s * 0.2), s * 0.5, -PI * 0.4, PI * 0.6, 12, ink, 2.5 * k)
				draw_circle(c + Vector2(s * 0.65, -s * 0.75), s * 0.18, Color(0.6, 0.14, 0.06))
			"keeper":                                       # a key
				draw_arc(c + Vector2(-s * 0.45, 0), s * 0.38, 0, TAU, 20, ink, 2.5 * k)
				draw_line(c + Vector2(-s * 0.07, 0), c + Vector2(s * 0.9, 0), ink, 3.0 * k)
				draw_line(c + Vector2(s * 0.6, 0), c + Vector2(s * 0.6, s * 0.35), ink, 3.0 * k)
				draw_line(c + Vector2(s * 0.85, 0), c + Vector2(s * 0.85, s * 0.3), ink, 3.0 * k)
			"guard":                                        # a shield
				draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.7, -s * 0.8), c + Vector2(s * 0.7, -s * 0.8),
						c + Vector2(s * 0.65, s * 0.1), c + Vector2(0, s * 0.9), c + Vector2(-s * 0.65, s * 0.1)]), ink)
			_:                                              # a speech bubble
				draw_circle(c + Vector2(0, -s * 0.1), s * 0.75, ink)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.3, s * 0.5), c + Vector2(-s * 0.55, s * 0.95),
						c + Vector2(s * 0.05, s * 0.55)]), ink)
				for i in 3:
					draw_circle(c + Vector2((float(i) - 1.0) * s * 0.38, -s * 0.1), s * 0.1, Color(0.93, 0.85, 0.66))


# ---------------------------------------------------------------- an NPC's page

var _npc := {}            # oid, name, guild, text, words [], services [[label, Callable]], quests [], at (ms)
var _flush_at := 0
var _npc_open := false


## An NPC's words (SayTo: the popup) - kept for its page; [keywords] become choices.
func npc_words(oid: int, who: String, guild: String, text: String, sid := "") -> void:
	_gather(oid, who, guild)
	if sid != "":
		_npc.sid = sid
	var t := String(_npc.get("text", ""))
	_npc.text = (t + "\n" + text) if t != "" else text
	for m in RegEx.create_from_string("\\[([^\\]]+)\\]").search_all(text):
		var w := m.get_string(1).strip_edges()
		if w != "" and not (_npc.words as Array).has(w):
			(_npc.words as Array).append(w)
	_soon()


## Something the NPC offers (its wares, training): a choice that opens it.
func npc_service(oid: int, who: String, guild: String, kind: String, label: String, open: Callable) -> void:
	_gather(oid, who, guild)
	for s in _npc.services:
		if String(s[0]) == kind:
			s[2] = open
			_soon()
			return
	(_npc.services as Array).append([kind, label, open])
	_soon()


## Whether a line with no choices goes over the NPC's head (true) or onto its page (it has one coming / open).
func wants_words(oid: int) -> bool:
	return not _npc.is_empty() and int(_npc.get("oid", -1)) == oid and Time.get_ticks_msec() - int(_npc.get("at", 0)) < 1500


func _gather(oid: int, who: String, guild: String) -> void:
	var now := Time.get_ticks_msec()
	if _npc.is_empty() or int(_npc.get("oid", -1)) != oid or now - int(_npc.get("at", 0)) > 1500:
		_npc = {"oid": oid, "sid": "srv%d" % oid, "name": who, "guild": guild, "text": "", "words": [], "services": [], "at": now}
	_npc.at = now


func _soon() -> void:
	_flush_at = Time.get_ticks_msec() + 220                  # (a moment for the rest of what it sends)


func _process(_d: float) -> void:
	if _flush_at > 0 and Time.get_ticks_msec() >= _flush_at:
		_flush_at = 0
		_show_npc()


func _open_service(open: Callable) -> void:
	_npc = {}
	close()
	open.call()


func _greeting() -> String:
	var t := String(_npc.text).strip_edges()
	if t != "":
		return t
	var kinds := (_npc.services as Array).map(func(s): return String(s[0]))
	if "shop" in kinds:
		return "Welcome, traveller. Have a look at my wares - you'll find nothing finer this side of the frontier."
	if "train" in kinds:
		return "Ready to learn, are you? Step up, and I will see what I can teach you."
	return "Well met."


func _show_npc() -> void:
	if _npc.is_empty():
		return
	var choices := []
	for s in _npc.services:
		choices.append([String(s[1]), _open_service.bind(s[2] as Callable), "»"])
	for w in _npc.words:
		var word := String(w)
		choices.append([word.substr(0, 1).to_upper() + word.substr(1), _pick_word.bind(word), "»"])
	var role := role_of((_npc.services as Array).map(func(s): return String(s[0])), String(_npc.guild), false)
	_open(String(_npc.name), String(_npc.guild), role)
	var body: VBoxContainer = _page.get_meta("body")
	body.add_child(_words(_greeting(), 19, _w - 50.0 * _k))
	var first := _choices(body, choices)
	var foot: HBoxContainer = _page.get_meta("foot")
	var bye := _action("Goodbye", false, "Esc", "B", close)
	foot.add_child(bye)
	_npc_open = true
	_finish(first if first else bye)


func _choices(body: VBoxContainer, choices: Array) -> Control:
	if choices.is_empty():
		return null
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 6.0 * _k)
	body.add_child(sp)
	var first: Control = null
	var n := 1
	for c in choices:
		var b := _choice(String(c[0]), n, c[1], String(c[2]))
		body.add_child(b)
		if first == null:
			first = b
		n += 1
	_page.set_meta("choices", choices)
	return first


## A [keyword] picked: whispered to the NPC (as clicking the word always did); its answer makes a page of its own.
func _pick_word(word: String) -> void:
	var nd = _ui_get("npc_dialog")
	if nd and nd.has_signal("keyword") and not _npc.is_empty() and not _story:
		var sid := String(_npc.get("sid", ""))
		_npc = {}
		close()
		nd.keyword.emit(sid, word)
	else:
		Server.command("/whisper " + word)


func _ui_get(n: String):
	var sc := get_tree().current_scene
	var ui = sc.get("ui") if sc else null
	return ui.get(n) if ui else null


# ---------------------------------------------------------------- the page itself

var _story := false


## A fresh page: shade, paper, the header (medallion, name, what they are), a body column and the foot.
func _open(title: String, sub: String, role: String) -> void:
	close()
	var v := _view()
	_k = clampf(v.y / 1080.0, 0.7, 2.0)
	_w = 520.0 * _k
	_page = Control.new()
	_page.name = "Page"
	_page.set_anchors_preset(Control.PRESET_FULL_RECT)
	_page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_page)
	var shade := ColorRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0, 0, 0, 0.25)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	shade.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			close())
	_page.add_child(shade)
	var paper := ColorRect.new()
	paper.mouse_filter = Control.MOUSE_FILTER_STOP
	var m := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = PAPER_SHADER
	m.shader = sh
	m.set_shader_parameter("seed", randf() * 50.0)
	m.set_shader_parameter("edge", 22.0 * _k)
	paper.material = m
	_page.add_child(paper)
	_page.set_meta("paper", paper)
	var pad := 30.0 * _k
	var col := VBoxContainer.new()
	col.position = Vector2(pad, pad)
	col.custom_minimum_size = Vector2(_w - pad * 2.0, 0)
	col.add_theme_constant_override("separation", int(8 * _k))
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	paper.add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", int(12 * _k))
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(head)
	var med := Medallion.new()
	med.role = role
	med.k = _k
	med.custom_minimum_size = Vector2(52.0 * _k, 52.0 * _k)
	med.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(med)
	var names := VBoxContainer.new()
	names.add_theme_constant_override("separation", 0)
	names.alignment = BoxContainer.ALIGNMENT_CENTER
	names.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(names)
	names.add_child(_label(title, 26, INK, true, _w - pad * 2.0 - 70.0 * _k))
	if sub != "":
		names.add_child(_label(sub, 15, INK_SOFT, false))
	var rule := ColorRect.new()
	rule.color = Color(INK, 0.35)
	rule.custom_minimum_size = Vector2(_w - pad * 2.0, maxf(1.0, 1.5 * _k))
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(rule)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(_w - pad * 2.0, 60.0 * _k)
	col.add_child(scroll)
	var body := VBoxContainer.new()
	body.custom_minimum_size = Vector2(_w - pad * 2.0 - 10.0 * _k, 0)
	body.add_theme_constant_override("separation", int(8 * _k))
	scroll.add_child(body)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", int(12 * _k))
	foot.custom_minimum_size = Vector2(_w - pad * 2.0, 0)
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(foot)
	_page.set_meta("body", body)
	_page.set_meta("scroll", scroll)
	_page.set_meta("foot", foot)
	_page.set_meta("col", col)
	_page.add_to_group("ui_modal")
	_page.visible = false                                  # (shown once laid out: _finish)


## Laid out: the page as tall as it needs (to most of the screen, then its body scrolls), on the left of the view,
## the pointer on `first`.
func _finish(first: Control) -> void:
	await get_tree().process_frame
	if _page == null or not is_instance_valid(_page):
		return
	var v := _view()
	var pad := 30.0 * _k
	var body: VBoxContainer = _page.get_meta("body")
	var scroll: ScrollContainer = _page.get_meta("scroll")
	var col: VBoxContainer = _page.get_meta("col")
	var paper: ColorRect = _page.get_meta("paper")
	var others := col.get_combined_minimum_size().y - scroll.custom_minimum_size.y
	var want := body.get_combined_minimum_size().y
	var room := v.y * 0.86 - pad * 2.0 - others
	scroll.custom_minimum_size.y = clampf(want, 40.0 * _k, room)
	await get_tree().process_frame
	if _page == null or not is_instance_valid(_page):
		return
	var h := col.get_combined_minimum_size().y + pad * 2.0
	paper.size = Vector2(_w, h)
	paper.position = Vector2(maxf(20.0, v.x * 0.16), (v.y - h) * 0.45)
	(paper.material as ShaderMaterial).set_shader_parameter("px_size", paper.size)
	_page.visible = true
	_point(first)


func _point(c: Control) -> void:
	if c == null or not is_instance_valid(c):
		return
	var pad: Node = get_tree().root.get_node_or_null("Pad")
	if pad and bool(pad.get("active")):
		pad.call_deferred("_point_at", c)
	else:
		c.call_deferred("grab_focus")


func is_open() -> bool:
	return _page != null and is_instance_valid(_page) and _page.visible


func close() -> void:
	if _page and is_instance_valid(_page):
		if _page.is_in_group("ui_modal"):
			_page.remove_from_group("ui_modal")
		_page.queue_free()
	_page = null
	_npc_open = false
	_story = false


func _input(event: InputEvent) -> void:
	if not is_open():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).keycode
		if k == KEY_ESCAPE:
			close()
			get_viewport().set_input_as_handled()
		elif k == KEY_SPACE and _page.has_meta("accept"):
			(_page.get_meta("accept") as Callable).call()
			get_viewport().set_input_as_handled()
		elif k >= KEY_1 and k <= KEY_9 and _page.has_meta("choices"):
			var cs: Array = _page.get_meta("choices")
			var i := int(k - KEY_1)
			if i < cs.size():
				(cs[i][1] as Callable).call()
				get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- a story quest's moments (StoryDialog "#DLG|")

var _msg := {}
var _asks: Array = []


func story(json: String) -> void:
	var d = JSON.parse_string(json)
	if not (d is Dictionary):
		return
	var kind := String(d.get("kind", "talk"))
	var q: Dictionary = d.get("quest", {}) if d.get("quest") is Dictionary else {}
	if kind == "topic" and is_open() and _story and String(_msg.get("kind", "")) == "offer" and int(d.get("oid", 0)) == int(_msg.get("oid", -1)):
		var body: VBoxContainer = _page.get_meta("body")
		var at := int(_page.get_meta("insert_at", 1))
		var ans := _words(String(d.get("text", "")), 18, _w - 70.0 * _k, INK_SOFT)
		body.add_child(ans)
		body.move_child(ans, at)
		_page.set_meta("insert_at", at + 1)
		for o in d.get("options", []):
			if not _asks.any(func(a): return String(a.kw).to_lower() == String(o.kw).to_lower()):
				_asks.append(o)
		return
	_msg = d
	_asks = (d.get("options", []) as Array).duplicate()
	var title := String(d.get("name", ""))
	var sub := ""
	if kind in ["offer", "reward", "end", "choice"] and not q.is_empty():
		title = String(q.get("title", title))
		sub = "Level %d quest%s  -  from %s" % [int(q.get("level", 0)), "  -  group" if bool(q.get("group", false)) else "", String(d.get("name", ""))]
	_open(title, sub, "quest" if not q.is_empty() else "talk")
	_story = true
	var body: VBoxContainer = _page.get_meta("body")
	var foot: HBoxContainer = _page.get_meta("foot")
	var bw := _w - 70.0 * _k
	match kind:
		"end":
			var sad := bool(d.get("tragic", false))
			body.add_child(_banner("A Sad End" if sad else "Quest Complete", bw))
		"reward":
			body.add_child(_banner("Quest Complete", bw))
		"choice":
			body.add_child(_banner("A Decision", bw))
	if kind == "offer" and d.get("chain") is Dictionary:
		_chain_lines(body, d.chain, bw)                    # (owner 2026-12-01: what you've done in the chain so far)
	body.add_child(_words(String(d.get("text", "")), 19, bw))
	_page.set_meta("insert_at", body.get_child_count())
	var first: Control = null
	if kind == "offer" and not q.is_empty():
		if String(q.get("summary", "")) != "":
			body.add_child(_banner("Objectives", bw))
			body.add_child(_words(String(q.summary), 18, bw))
		_reward_lines(body, d.get("rewards", {}) if d.get("rewards") is Dictionary else {}, false, bw)
	elif kind == "reward":
		_reward_lines(body, d.get("rewards", {}) if d.get("rewards") is Dictionary else {}, true, bw)
	elif not q.is_empty() and String(q.get("goal", "")) != "" and kind in ["talk", "idle"]:
		body.add_child(_banner("Now", bw))
		body.add_child(_words(String(q.goal), 17, bw, INK_SOFT))
	# the asks and the decisions as choices; ACCEPT at the foot
	var accept_kw := ""
	var choices := []
	for o in _asks:
		var role := String(o.get("role", "ask"))
		var kw := String(o.get("kw", ""))
		if role == "reward":
			continue
		if role == "accept":
			accept_kw = kw
			continue
		var cap := ("Ask about " + kw) if role == "ask" and kind in ["offer", "topic"] else kw.substr(0, 1).to_upper() + kw.substr(1)
		choices.append([cap, _answer.bind(kw), "?" if role == "ask" and kind == "offer" else "»"])
	first = _choices(body, choices)
	if accept_kw != "":
		var acc := _action("Accept", true, "Space", "A", _answer.bind(accept_kw, true))
		foot.add_child(acc)
		_page.set_meta("accept", _answer.bind(accept_kw, true))
		first = acc
	if kind in ["offer", "talk", "idle", "end", "topic", "reward"]:
		var bye := _action("Decline" if kind == "offer" else ("Close" if kind in ["end", "reward"] else "Goodbye"), false, "Esc", "B", close)
		foot.add_child(bye)
		if first == null:
			first = bye
	_finish(first)


func _answer(kw: String, done := false) -> void:
	Server.command("/whisper " + kw)
	if done:
		close()


func _reward_lines(body: VBoxContainer, rw: Dictionary, choosing: bool, bw: float) -> void:
	if rw.is_empty():
		return
	body.add_child(_banner("Rewards", bw))
	var parts := []
	if int(rw.get("xp", 0)) > 0:
		parts.append("%s experience" % StoryDialogScript._num(int(rw.xp)))
	if int(rw.get("copper", 0)) > 0:
		parts.append(StoryDialogScript._money(int(rw.copper)))
	if int(rw.get("marks", 0)) > 0:
		parts.append("%d Marks of Valor" % int(rw.marks))
	if not parts.is_empty() and not choosing:
		body.add_child(_label("   ".join(PackedStringArray(parts)), 17, INK, true, bw))
	if not choosing:
		for it in rw.get("items", []):
			body.add_child(_item(it, false))
	var choice: Array = rw.get("choice", [])
	if not choice.is_empty():
		var note := "Choose one:" if choosing else ("And one of these - which, depends on how it ends:" if int(rw.get("endings", 1)) > 1 else "And choose one of these:")
		body.add_child(_label(note, 16, INK_SOFT, false, bw))
		for it in choice:
			body.add_child(_item(it, choosing))


## A reward item: its icon, its name in the colour it cons to you, its slot, level and first bonuses; its lore on
## hover. One to choose is a button: A / a click takes it.
func _item(it: Dictionary, choosing: bool) -> Control:
	var b := PageButton.new()
	b.focus_mode = Control.FOCUS_ALL if choosing else Control.FOCUS_NONE
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.custom_minimum_size = Vector2(_w - 74.0 * _k, 44.0 * _k)
	var card := StyleBoxFlat.new()
	card.bg_color = Color(1.0, 0.97, 0.88, 0.45)
	card.border_color = Color(INK, 0.3)
	card.set_border_width_all(1)
	card.set_corner_radius_all(int(3 * _k))
	var lit := card.duplicate() as StyleBoxFlat
	lit.border_color = Color(LINK, 0.9)
	lit.set_border_width_all(int(2 * _k))
	b.add_theme_stylebox_override("normal", card)
	b.add_theme_stylebox_override("hover", lit if choosing else card)
	b.add_theme_stylebox_override("focus", lit)
	b.add_theme_stylebox_override("pressed", lit)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 6.0 * _k
	row.add_theme_constant_override("separation", int(8 * _k))
	b.add_child(row)
	var icon := TextureRect.new()
	icon.texture = ItemDb.icon(Server.item_icon(int(it.get("model", 0))))
	icon.custom_minimum_size = Vector2(34.0 * _k, 34.0 * _k)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(icon)
	var txt := VBoxContainer.new()
	txt.add_theme_constant_override("separation", 0)
	txt.alignment = BoxContainer.ALIGNMENT_CENTER
	txt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(txt)
	var con: Color = ItemTooltip.con_color(int(it.get("level", 0)), PlayerData.level)
	txt.add_child(_label(String(it.get("name", "")), 17, con.darkened(0.45), true))
	var bon: Array = it.get("lines", [])
	var sub := "%s  -  level %d" % [String(it.get("slot", "")), int(it.get("level", 0))]
	if not bon.is_empty():
		sub += "  -  " + ", ".join(bon.slice(0, 3).map(func(l): return String(l).strip_edges()))
	var sl := _label(sub, 14, INK_SOFT)
	sl.clip_text = true
	sl.custom_minimum_size.x = _w - 140.0 * _k
	txt.add_child(sl)
	var lines := []
	for l in bon:
		lines.append(String(l))
	if String(it.get("lore", "")) != "":
		lines.append("")
		lines.append(String(it.lore))
	b.tooltip_text = String(it.get("name", "")) + "\n" + "\n".join(PackedStringArray(lines))
	if choosing:
		var nm := String(it.get("name", ""))
		b.pressed.connect(func(): _answer(nm, true))
		b.actions = [["a", "CHOOSE THIS"], ["b", "CLOSE"]]
	return b


## A chain's story so far on a quest's offer (JournalBook.ChainInfo): its name and part, then each quest of it you've
## done with its recap (a placeholder until they're written).
func _chain_lines(body: VBoxContainer, chain: Dictionary, bw: float) -> void:
	var quests: Array = chain.get("quests", [])
	body.add_child(_banner("%s  -  part %d of %d" % [String(chain.get("name", "")), quests.size(), int(chain.get("count", quests.size()))], bw))
	var before := quests.filter(func(q): return String(q.get("state", "")) == "done")
	if before.is_empty():
		return
	body.add_child(_label("The story so far", 16, LINK, true))
	for q in before:
		body.add_child(_label("+  " + String(q.get("title", "")), 16, INK, true, bw))
		var r := String(q.get("recap", "")).strip_edges()
		body.add_child(_label(r if r != "" else "A summary of this part of the story is still to be written.", 15,
				INK_SOFT if r != "" else GREY.darkened(0.25), false, bw))
