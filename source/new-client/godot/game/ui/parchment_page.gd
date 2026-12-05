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
uniform float fade = 1.0;          // (UI TRANSPARENCY: UiOpacity - the shader sets COLOR, so modulate can't fade it)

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
		COLOR = vec4(c, smoothstep(0.0, -1.5, e) * fade);
	}
}
"""

var _root: Control
var _page: Control
var _k := 1.0
var _w := 480.0
var _pw := 480.0             # one page's width (_w: the whole sheet - two pages for a quest's book)
var _book := false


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
	# (each [keyword] a link by its number: a name with a space or an apostrophe in a [url=...] broke the markup - the
	# owner's reward page read "Take what will serve you best [/b],[/b]")
	var re := RegEx.create_from_string("\\[([^\\]]+)\\]")
	var words: Array[String] = []
	var src := t.strip_edges().replace("\n", "\n\n").replace("\n\n\n\n", "\n\n").replace("[/", "(/")
	var out := ""
	var at := 0
	for m in re.search_all(src):
		out += src.substr(at, m.get_start() - at)
		words.append(m.get_string(1))
		out += "[url=k%d][b][color=#%s]%s[/color][/b][/url]" % [words.size() - 1, LINK.to_html(false), m.get_string(1)]
		at = m.get_end()
	out += src.substr(at)
	r.text = out
	r.meta_clicked.connect(func(m):
		var i := int(String(m).substr(1))
		if i >= 0 and i < words.size():
			_pick_word(words[i]))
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
	b.actions = [["a", text.to_upper()], ["b", "CLOSE", close]]
	return b


## A choice on the page: its number key, a mark and its words; a soft band when the pointer is on it. Words too long
## for a line go on to the next (a reply in your own words can run long) and the choice grows to hold them; one
## already asked is drawn fainter.
func _choice(text: String, n: int, on: Callable, mark := "»", dim := false) -> Button:
	var b := PageButton.new()
	b.focus_mode = Control.FOCUS_ALL
	var bw := _pw - 74.0 * _k
	var tw := bw - 62.0 * _k
	var th := face(false).get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, tw, int(round(18 * _k))).y
	b.custom_minimum_size = Vector2(bw, maxf(30.0 * _k, th + 8.0 * _k))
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
	var l := _label(text, 18, Color(INK_SOFT, 0.6) if dim else INK, false, tw)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	b.pressed.connect(on)
	b.actions = [["a", "CHOOSE"], ["b", "CLOSE", close]]
	return b


# ---------------------------------------------------------------- the medallion

## What an NPC is, for its medallion: from what it offered (wares, training, a quest) or its title.
static func role_of(services: Array, guild: String, has_quest: bool) -> String:
	var g := guild.to_lower()
	if has_quest:
		return "quest"
	if services.any(func(s): return String(s).begins_with("craft_")) or ["smith", "enchanter", "alchemist", "spellcraft", "tailor",
			"fletcher", "crafter"].any(func(w): return g.contains(w)):
		return "crafter"                                 # (the crafters' commissions: owner 2026-12-03)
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
			"crafter":                                      # a hammer over an anvil
				draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.85, s * 0.35), c + Vector2(s * 0.85, s * 0.35),
						c + Vector2(s * 0.55, s * 0.6), c + Vector2(s * 0.35, s * 0.95), c + Vector2(-s * 0.35, s * 0.95),
						c + Vector2(-s * 0.55, s * 0.6)]), ink)
				draw_line(c + Vector2(-s * 0.55, s * 0.05), c + Vector2(s * 0.45, -s * 0.85), ink, 3.0 * k)
				draw_colored_polygon(PackedVector2Array([c + Vector2(s * 0.05, -s * 0.95), c + Vector2(s * 0.45, -s * 1.0),
						c + Vector2(s * 0.75, -s * 0.55), c + Vector2(s * 0.4, -s * 0.45)]), ink)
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
	if kinds.any(func(k): return String(k).begins_with("craft_")):
		return "Need something made? I take commissions - name it, and the price."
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
	body.add_child(_words(_greeting(), 19, _pw - 50.0 * _k))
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
		var b := _choice(String(c[0]), n, c[1], String(c[2]), c.size() > 3 and bool(c[3]))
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
## book: two pages, as the Quest Journal (owner 2026-12-04: "turn the quest window into looking like a book like the quest
## journal. The quest text, and dialogue choices would be on the left side, the objective and rewards would be on the
## right") - the right page's column is the page's "side".
func _open(title: String, sub: String, role: String, book := false) -> void:
	close()
	var v := _view()
	_k = clampf(v.y / 1080.0, 0.7, 2.0)
	_book = book
	_pw = 520.0 * _k
	_w = _pw * 2.0 if book else _pw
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
	col.custom_minimum_size = Vector2(_pw - pad * 2.0, 0)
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
	names.add_child(_label(title, 26, INK, true, _pw - pad * 2.0 - 70.0 * _k))
	if sub != "":
		names.add_child(_label(sub, 15, INK_SOFT, false))
	var rule := ColorRect.new()
	rule.color = Color(INK, 0.35)
	rule.custom_minimum_size = Vector2(_pw - pad * 2.0, maxf(1.0, 1.5 * _k))
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(rule)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(_pw - pad * 2.0, 60.0 * _k)
	col.add_child(scroll)
	var body := VBoxContainer.new()
	body.custom_minimum_size = Vector2(_pw - pad * 2.0 - 10.0 * _k, 0)
	body.add_theme_constant_override("separation", int(8 * _k))
	scroll.add_child(body)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", int(12 * _k))
	foot.custom_minimum_size = Vector2(_pw - pad * 2.0, 0)
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(foot)
	_page.set_meta("body", body)
	_page.set_meta("scroll", scroll)
	_page.set_meta("foot", foot)
	_page.set_meta("col", col)
	if book:
		var spine := Spine.new()
		spine.k = _k
		paper.add_child(spine)
		_page.set_meta("spine", spine)
		var rcol := VBoxContainer.new()
		rcol.position = Vector2(_pw + pad, pad)
		rcol.custom_minimum_size = Vector2(_pw - pad * 2.0, 0)
		rcol.add_theme_constant_override("separation", int(8 * _k))
		rcol.mouse_filter = Control.MOUSE_FILTER_IGNORE
		paper.add_child(rcol)
		var sscroll := ScrollContainer.new()
		sscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sscroll.custom_minimum_size = Vector2(_pw - pad * 2.0, 40.0 * _k)
		rcol.add_child(sscroll)
		var side := VBoxContainer.new()
		side.custom_minimum_size = Vector2(_pw - pad * 2.0 - 10.0 * _k, 0)
		side.add_theme_constant_override("separation", int(8 * _k))
		sscroll.add_child(side)
		_page.set_meta("side", side)
		_page.set_meta("side_scroll", sscroll)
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
	if _book:
		# the two pages one height: the right page's column scrolls past the room; a short left page grows (its
		# buttons stay at the foot)
		var side: VBoxContainer = _page.get_meta("side")
		var sscroll: ScrollContainer = _page.get_meta("side_scroll")
		var left_h := others + scroll.custom_minimum_size.y
		var side_h := clampf(side.get_combined_minimum_size().y, 40.0 * _k, v.y * 0.86 - pad * 2.0)
		if side_h > left_h:
			scroll.custom_minimum_size.y += side_h - left_h
			left_h = side_h
		sscroll.custom_minimum_size.y = left_h
	await get_tree().process_frame
	if _page == null or not is_instance_valid(_page):
		return
	var h := col.get_combined_minimum_size().y + pad * 2.0
	paper.size = Vector2(_w, h)
	if _book:
		paper.position = ((v - paper.size) * Vector2(0.5, 0.45)).floor()          # (a book opens in the middle)
		var spine: Control = _page.get_meta("spine")
		spine.position = Vector2(_pw - 16.0 * _k, pad * 0.5)
		spine.size = Vector2(32.0 * _k, h - pad)
	else:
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
	for k in ["goal", "summary", "title"]:
		if q.has(k) and q[k] == null:
			q[k] = ""                                      # (a scene step's page has no goal: JSON null broke String())
	for k in ["button", "cmd"]:
		if d.get(k) == null:
			d[k] = ""
	if kind == "topic" and is_open() and _story and String(_msg.get("kind", "")) == "offer" and int(d.get("oid", 0)) == int(_msg.get("oid", -1)):
		var body: VBoxContainer = _page.get_meta("body")
		var at := int(_page.get_meta("insert_at", 1))
		var ans := _words(String(d.get("text", "")), 18, _pw - 70.0 * _k, INK_SOFT)
		body.add_child(ans)
		body.move_child(ans, at)
		_page.set_meta("insert_at", at + 1)
		for o in d.get("options", []):
			if not _asks.any(func(a): return String(a.kw).to_lower() == String(o.kw).to_lower()):
				_asks.append(o)
		return
	_msg = d
	_asks = (d.get("options", []) as Array).duplicate()
	if kind == "scene":
		_scene(d, q)
		return
	var replies: Array = d.get("replies", []) if d.get("replies") is Array else []
	var title := String(d.get("name", ""))
	var sub := ""
	if kind in ["offer", "reward", "end", "choice"] and not q.is_empty():
		title = String(q.get("title", title))
		sub = "Level %d quest%s  -  from %s" % [int(q.get("level", 0)), "  -  group" if bool(q.get("group", false)) else "", String(d.get("name", ""))]
	var rw: Dictionary = d.get("rewards", {}) if d.get("rewards") is Dictionary else {}
	var book := not q.is_empty() and (String(q.get("summary", "")) != "" or String(q.get("goal", "")) != ""
			or not rw.is_empty() or d.get("chain") is Dictionary)
	_open(title, sub, "quest" if not q.is_empty() else "talk", book)
	_story = true
	var body: VBoxContainer = _page.get_meta("body")
	var foot: HBoxContainer = _page.get_meta("foot")
	var bw := _pw - 70.0 * _k
	# the quest's side of it - the story so far, what to do, what it pays - on the right page of the book
	var side: VBoxContainer = _page.get_meta("side") if book else body
	match kind:
		"end":
			var sad := bool(d.get("tragic", false))
			body.add_child(_banner("A Sad End" if sad else "Quest Complete", bw))
		"reward":
			body.add_child(_banner("Quest Complete", bw))
		"choice":
			body.add_child(_banner("A Decision", bw))
	if kind == "offer" and d.get("chain") is Dictionary:
		_chain_lines(side, d.chain, bw)                    # (owner 2026-12-01: what you've done in the chain so far)
	body.add_child(_words(String(d.get("text", "")), 19, bw))
	_page.set_meta("insert_at", body.get_child_count())
	var first: Control = null
	if kind == "offer" and not q.is_empty():
		if String(q.get("summary", "")) != "":
			side.add_child(_banner("Objectives", bw))
			side.add_child(_words(String(q.summary), 18, bw))
		_reward_lines(side, rw, false, bw)
	elif kind == "reward":
		_reward_lines(side, rw, true, bw)
	elif not q.is_empty() and String(q.get("goal", "")) != "" and kind in ["talk", "idle", "choice"] and (book or replies.is_empty()):
		side.add_child(_banner("Now", bw))
		side.add_child(_words(String(q.goal), 17, bw, INK_SOFT))
		if book:
			_quest_lines(side, q, bw)
			if not rw.is_empty():
				_reward_lines(side, rw, false, bw)
	if not replies.is_empty():
		_converse(d, kind, replies, body, foot)
		return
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


## A conversation's replies (owner 2026-12-04: "the dialogue options you get to choose from should come from your
## character (as if they're talking or asking questions)"): what you can say, numbered, the ones already asked fainter.
## A reply that moves the talk on waits for their answer (the server sends the next page); one that takes the quest,
## finishes this part or ends the talk closes the page - whatever comes next opens its own. Space takes an offer.
func _converse(d: Dictionary, kind: String, replies: Array, body: VBoxContainer, foot: HBoxContainer) -> void:
	var to := String(d.get("reply_to", ""))
	var choices := []
	var accept: Callable
	for r in replies:
		var role := String(r.get("role", "go"))
		var pick := _reply.bind(to, int(r.get("i", 0)), role)
		var mark := "»"
		if role == "accept":
			mark = "+"
			accept = pick
		elif role == "leave":
			mark = "-"
		choices.append([String(r.get("text", "")), pick, mark, bool(r.get("asked", false))])
	var first := _choices(body, choices)
	# (the pointer starts on the first reply not yet asked)
	var btns := body.get_children().filter(func(c): return c is PageButton)
	for k in mini(replies.size(), btns.size()):
		if not bool(replies[k].get("asked", false)):
			first = btns[k]
			break
	if accept.is_valid():
		_page.set_meta("accept", accept)
	var bye := _action("Close", false, "Esc", "B", close)
	foot.add_child(bye)
	_finish(first if first != null else bye)


func _reply(to: String, i: int, role: String) -> void:
	Server.command("/whisper %s %d" % [to, i])
	if role != "go":
		close()


## A moment of the story (StoryDialog.Scene): what you find as you arrive or a fight ends, and what to do now.
func _scene(d: Dictionary, q: Dictionary) -> void:
	var book := String(q.get("goal", "")) != ""
	_open(String(d.get("name", "")), "", "quest", book)
	_story = true
	var body: VBoxContainer = _page.get_meta("body")
	var foot: HBoxContainer = _page.get_meta("foot")
	var bw := _pw - 70.0 * _k
	body.add_child(_words(String(d.get("text", "")), 19, bw))
	if book:
		var side: VBoxContainer = _page.get_meta("side")
		side.add_child(_banner("Now", bw))
		side.add_child(_words(String(q.goal), 17, bw, INK_SOFT))
		_quest_lines(side, q, bw)
	# a scene step's page waits for its button ("I hear someone approaching...", "Turn to fight!"): it sends the server
	# its command; Esc / B only closes (the page comes back - StoryQuestManager.ShowScene)
	var cmd := String(d.get("cmd", ""))
	var label := String(d.get("button", ""))
	var on := func():
		if cmd != "":
			Server.command(cmd)
		close()
	var go := _action(label if label != "" else "Continue", true, "Space", "A", on)
	foot.add_child(go)
	_page.set_meta("accept", on)
	if cmd != "":
		foot.add_child(_action("Close", false, "Esc", "B", close))
	_finish(go)


## The right page under what to do now: what the quest is about (its summary, as the offer showed it).
func _quest_lines(side: VBoxContainer, q: Dictionary, bw: float) -> void:
	if String(q.get("summary", "")) == "":
		return
	side.add_child(_banner("The Quest", bw))
	side.add_child(_words(String(q.summary), 17, bw))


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
	b.custom_minimum_size = Vector2(_pw - 74.0 * _k, 44.0 * _k)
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
	sl.custom_minimum_size.x = _pw - 140.0 * _k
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


# ---------------------------------------------------------------- a crafter's order (Commissions.cs "#CRAFT|")

## (owner 2026-12-03: the crafters take commissions - "use the parchment UI for this new system as well, for
## consistency") The order is a page like the rest: the crafter's medallion, name and guild; what to choose under
## its headings - one of a list (»), several of a list (+), a number (- / +) - and the price with the odds at the foot,
## asked of the server at every change; ORDER (Space / A) and Close (Esc / B). A choice that changes the rest (the piece
## to enchant, the shelf) asks for the form again.

var _craft := {}              # oid, key, name, guild, fields, sel {field id: value ("a,b" for several)}
var _craft_ui := {}           # quote: its words; order: its button; opts: field id -> [[value, button, mark]]


## A "#CRAFT|form|{..}", "#CRAFT|quote|{..}" or "#CRAFT|done|{..}" line (server_world.gd).
func craft(kind: String, json: String) -> void:
	var d = JSON.parse_string(json)
	if not (d is Dictionary):
		return
	match kind:
		"form":
			_craft_form(d)
		"quote":
			if is_open() and _page.has_meta("craft"):
				_craft_quote(d)
		"done":
			_craft_done(d)


func _sel_parse(s: String) -> Dictionary:
	var out := {}
	for part in s.split(";", false):
		var kv := String(part).split("=", true, 1)
		if kv.size() == 2:
			out[kv[0]] = kv[1]
	return out


func _sel_str() -> String:
	var parts := PackedStringArray()
	for k in (_craft.get("sel", {}) as Dictionary):
		parts.append("%s=%s" % [k, String(_craft.sel[k])])
	return ";".join(parts)


func _craft_ask(verb: String) -> void:
	Server.command("/commission %s %d %s %s" % [verb, int(_craft.get("oid", 0)), String(_craft.get("key", "")), _sel_str()])


func _craft_form(d: Dictionary) -> void:
	_craft = d.duplicate(true)
	_craft.sel = _sel_parse(String(d.get("sel", "")))
	_craft_ui = {"opts": {}}
	_open(String(d.get("name", "")), String(d.get("guild", "")), "crafter")
	_page.set_meta("craft", true)
	var body: VBoxContainer = _page.get_meta("body")
	var bw := _pw - 70.0 * _k
	body.add_child(_banner(String(d.get("head", "An Order")), bw))
	if String(d.get("intro", "")) != "":
		body.add_child(_words(String(d.intro), 18, bw))
	var first: Control = null
	for f in d.get("fields", []):
		var fd: Dictionary = f
		body.add_child(_label(String(fd.get("label", "")), 17, LINK, true))
		if String(fd.get("kind", "one")) == "num":
			var st := _stepper(fd)
			body.add_child(st)
			if first == null:
				first = st.get_meta("plus")
			continue
		var opts := []
		for o in fd.get("opts", []):
			var b := _option(fd, o)
			body.add_child(b)
			opts.append([String(o.get("v", "")), b, b.get_meta("mark")])
			if first == null:
				first = b
		_craft_ui.opts[String(fd.get("id", ""))] = opts
		_mark_field(fd)
	# the price, the odds and any warning: under the body, over the buttons
	var col: VBoxContainer = _page.get_meta("col")
	var foot: HBoxContainer = _page.get_meta("foot")
	var q := RichTextLabel.new()
	q.bbcode_enabled = true
	q.fit_content = true
	q.scroll_active = false
	q.custom_minimum_size = Vector2(bw, 0)
	q.mouse_filter = Control.MOUSE_FILTER_IGNORE
	q.add_theme_font_override("normal_font", face(false))
	q.add_theme_font_override("bold_font", face(true))
	q.add_theme_font_size_override("normal_font_size", int(round(17 * _k)))
	q.add_theme_font_size_override("bold_font_size", int(round(19 * _k)))
	q.add_theme_color_override("default_color", INK)
	col.add_child(q)
	col.move_child(q, foot.get_index())
	_craft_ui.quote = q
	var order := _action("Place the order", true, "Space", "A", _craft_order)
	foot.add_child(order)
	_craft_ui.order = order
	_page.set_meta("accept", _craft_order)
	var bye := _action("Close", false, "Esc", "B", close)
	foot.add_child(bye)
	_craft_quote(d.get("quote", {}) if d.get("quote") is Dictionary else {})
	_finish(first if first else bye)


## One of a field's options: its mark, its words and a note on the right (the odds, the price, what it gives).
func _option(f: Dictionary, o: Dictionary) -> Button:
	var b := PageButton.new()
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(_pw - 74.0 * _k, 28.0 * _k)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", int(8 * _k))
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 6.0 * _k
	row.offset_right = -6.0 * _k
	b.add_child(row)
	var m := _label("·", 18, LINK, true)
	m.custom_minimum_size.x = 14.0 * _k
	m.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(m)
	var l := _label(String(o.get("t", "")), 17, INK, false)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.clip_text = true
	row.add_child(l)
	if String(o.get("n", "")) != "":
		var n := _label(String(o.n), 14, INK_SOFT, false)
		n.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(n)
	b.set_meta("mark", m)
	var id := String(f.get("id", ""))
	var v := String(o.get("v", ""))
	b.pressed.connect(_pick_option.bind(f, id, v))
	b.actions = [["a", "CHOOSE"], ["b", "CLOSE"]]
	return b


func _pick_option(f: Dictionary, id: String, v: String) -> void:
	var sel: Dictionary = _craft.sel
	if String(f.get("kind", "one")) == "many":
		var have := Array(String(sel.get(id, "")).split(",", false))
		if v in have:
			have.erase(v)
		elif have.size() < int(f.get("max", 99)):
			have.append(v)
		else:
			return
		sel[id] = ",".join(PackedStringArray(have))
	else:
		if String(sel.get(id, "")) == v:
			return
		sel[id] = v
	_mark_field(f)
	_craft_ask("open" if bool(f.get("refresh", false)) else "quote")


## The field's options drawn as chosen or not: a band and » / + for a chosen one.
func _mark_field(f: Dictionary) -> void:
	var id := String(f.get("id", ""))
	var many := String(f.get("kind", "one")) == "many"
	var chosen: Array = Array(String((_craft.sel as Dictionary).get(id, "")).split(",", false)) if many else [String((_craft.sel as Dictionary).get(id, ""))]
	for e in (_craft_ui.opts as Dictionary).get(id, []):
		var on: bool = String(e[0]) in chosen
		var b: Button = e[1]
		var m: Label = e[2]
		m.text = ("+" if many else "»") if on else "·"
		var lit := StyleBoxFlat.new()
		lit.bg_color = Color(BANNER, 0.55)
		lit.border_color = Color(LINK, 0.7)
		lit.border_width_left = int(3 * _k)
		lit.set_corner_radius_all(int(3 * _k))
		var hover := lit.duplicate() as StyleBoxFlat
		hover.bg_color = Color(BANNER, 0.75 if on else 0.35)
		b.add_theme_stylebox_override("normal", lit if on else StyleBoxEmpty.new())
		b.add_theme_stylebox_override("hover", hover)
		b.add_theme_stylebox_override("focus", hover)
		b.add_theme_stylebox_override("pressed", hover)


## A number to choose: - and + either side of it.
func _stepper(f: Dictionary) -> Control:
	var id := String(f.get("id", ""))
	var lo := int(f.get("min", 1))
	var hi := int(f.get("max", 1))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(10 * _k))
	var val := _label(String((_craft.sel as Dictionary).get(id, str(lo))), 19, INK, true)
	val.custom_minimum_size.x = 44.0 * _k
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var step := func(by: int):
		var n := clampi(int((_craft.sel as Dictionary).get(id, str(lo))) + by, lo, hi)
		if str(n) == String((_craft.sel as Dictionary).get(id, "")):
			return
		_craft.sel[id] = str(n)
		val.text = str(n)
		_craft_ask("quote")
	var minus := _small_button("-", step.bind(-1))
	var plus := _small_button("+", step.bind(1))
	var big_minus := _small_button("-5", step.bind(-5))
	var big_plus := _small_button("+5", step.bind(5))
	if hi - lo >= 10:
		row.add_child(big_minus)
	row.add_child(minus)
	row.add_child(val)
	row.add_child(plus)
	if hi - lo >= 10:
		row.add_child(big_plus)
	row.add_child(_label("(%d - %d)" % [lo, hi], 14, INK_SOFT))
	row.set_meta("plus", plus)
	return row


func _small_button(t: String, on: Callable) -> Button:
	var b := PageButton.new()
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(34.0 * _k, 28.0 * _k)
	for st in ["normal", "hover", "focus", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(BANNER, 0.45 if st == "normal" else 0.8)
		sb.border_color = Color(LINK, 0.8) if st in ["hover", "focus"] else Color(INK, 0.35)
		sb.set_border_width_all(int(maxf(1.0, 1.5 * _k)))
		sb.set_corner_radius_all(int(3 * _k))
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_font_override("font", face(true))
	b.add_theme_font_size_override("font_size", int(round(17 * _k)))
	b.add_theme_color_override("font_color", INK)
	b.add_theme_color_override("font_hover_color", LINK)
	b.add_theme_color_override("font_focus_color", LINK)
	b.text = t
	b.pressed.connect(on)
	b.actions = [["a", "CHANGE"], ["b", "CLOSE"]]
	return b


## The server's price for what's chosen: the price, what you'd get, the odds, a warning in red, or why not.
func _craft_quote(d: Dictionary) -> void:
	var q: RichTextLabel = _craft_ui.get("quote")
	if q == null or not is_instance_valid(q):
		return
	var t := PackedStringArray()
	if String(d.get("price", "")) != "":
		t.append("[b]Price: %s[/b]" % _esc(String(d.price)))
	for l in d.get("lines", []):
		t.append(_esc(String(l)))
	if String(d.get("warn", "")) != "":
		t.append("[color=#%s][b]%s[/b][/color]" % [RED.to_html(false), _esc(String(d.warn))])
	if not bool(d.get("ok", false)) and String(d.get("why", "")) != "":
		t.append("[i]%s[/i]" % _esc(String(d.why)))
	q.text = "\n".join(t)
	var b: Button = _craft_ui.get("order")
	if b and is_instance_valid(b):
		b.disabled = not bool(d.get("ok", false))
		b.modulate = Color(1, 1, 1, 0.5 if b.disabled else 1.0)
		var lab := b.find_children("*", "Label", true, false)
		if not lab.is_empty():
			(lab[lab.size() - 1] as Label).text = String(d.get("button", "Place the order"))
	if _page.visible:
		_finish(null)


static func _esc(s: String) -> String:
	return s.replace("[", "[lb]")


func _craft_order() -> void:
	var b: Button = _craft_ui.get("order")
	if b and is_instance_valid(b) and b.disabled:
		return
	_craft_ask("order")


## How the order went: done (or destroyed, or not done), and another order or Close.
func _craft_done(d: Dictionary) -> void:
	var oid := int(d.get("oid", 0))
	var key := String(d.get("key", ""))
	_open(String(d.get("name", "")), String(d.get("guild", "")), "crafter")
	var body: VBoxContainer = _page.get_meta("body")
	var bw := _pw - 70.0 * _k
	body.add_child(_banner(String(d.get("head", "")), bw))
	body.add_child(_label(String(d.get("text", "")), 19, INK if bool(d.get("ok", false)) else RED.darkened(0.2), false, bw))
	var foot: HBoxContainer = _page.get_meta("foot")
	var again := func(): Server.command("/commission open %d %s" % [oid, key])
	var more := _action("Another order", true, "Space", "A", again)
	foot.add_child(more)
	_page.set_meta("accept", again)
	foot.add_child(_action("Close", false, "Esc", "B", close))
	_finish(more)


## The book's fold (as the Quest Journal's): a soft shadow either side of the gutter and a stitched line down it.
class Spine extends Control:
	var k := 1.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var mid := size.x * 0.5
		for i in 12:
			var a := 0.10 * (1.0 - float(i) / 12.0)
			draw_line(Vector2(mid - i * k, 4), Vector2(mid - i * k, size.y - 4), Color(0.25, 0.13, 0.05, a), maxf(1.0, k))
			draw_line(Vector2(mid + i * k, 4), Vector2(mid + i * k, size.y - 4), Color(0.25, 0.13, 0.05, a), maxf(1.0, k))
		draw_line(Vector2(mid, 2), Vector2(mid, size.y - 2), Color(0.36, 0.20, 0.09, 0.55), 1.4 * k)
		var y := 10.0 * k
		while y < size.y - 10.0 * k:
			draw_line(Vector2(mid - 2 * k, y), Vector2(mid + 2 * k, y + 4 * k), Color(0.45, 0.30, 0.15, 0.5), maxf(1.0, k))
			y += 14.0 * k
