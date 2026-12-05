extends CanvasLayer
## The Hardcore world's own windows (owner 2026-11-30; the server's Hardcore.cs and Graveyard.cs):
##   #HCDEATH|seconds|final|cause  the lingering spirit's window: the time left, the bar, Release my spirit (twice:
##                                 it can't be undone) - the old release window stays hidden meanwhile; #HCDEATH|0 closes
##   #HCGHOST|1|id|name             walking among the dead: the world greyed, a line of what you can do; #HCGHOST|0 ends it
##   #EPITAPH|...                   a grave read: a tombstone (a wall's name: a bronze plaque) with who lies here, how
##                                 they lived and fell
##   #MEMIDX|kind|title|sub|args|days    the memorial wall, the ossuary's book or a search opened: the days they fell on
##   #MEMLIST|kind|period|page|pages|total|args|entries   a page of them (a year, a month, a day, or everyone)
##                                 (owner 2026-12-01: an engraved plaque to browse by year, month and day, each of the
##                                 fallen told in full; the controller walks it)
## One of these under the scene's root, made the first time the server sends one of them (handle()).

const ClassicWindowScript := preload("res://game/ui/classic_window.gd")
const WorldClock := preload("res://game/world_clock.gd")

var _root: Control
var _death: Control
var _death_time: Label
var _death_bar: ColorRect
var _death_cause: Label
var _death_btn: Button
var _death_until := 0
var _death_total := 1.0
var _death_armed := 0
var _ghost: Control
var hardcore := false

const MONTHS := ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
		"November", "December"]
const REALMS := ["", "Albion", "Midgard", "Hibernia"]


static func handle(from: Node, text: String) -> void:
	var tree := from.get_tree()
	if tree == null:
		return
	var ui: Node = tree.root.get_node_or_null("HardcoreUI")
	if ui == null:
		ui = load("res://game/ui/hc_ui.gd").new()
		ui.name = "HardcoreUI"
		tree.root.add_child(ui)
	ui.call("on_line", text)


func _ready() -> void:
	layer = 40
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)


func on_line(text: String) -> void:
	var f := text.split("|")
	match String(f[0]):
		"#HCWORLD":
			hardcore = f.size() > 1 and f[1] == "1"
		"#HCDEATH":
			_on_death(f)
		"#HCGHOST":
			_on_ghost(f)
		"#EPITAPH":
			_on_epitaph(f)
		"#MEMIDX":
			_on_memidx(f)
		"#MEMLIST":
			_on_memlist(f)
		"#REGIDX":
			_on_regidx(f)
		"#REGLIST":
			_on_reglist(f)


func _view() -> Vector2:
	return get_viewport().get_visible_rect().size


func _window(id: String, size: Vector2, at: Vector2) -> Control:
	var w = ClassicWindowScript.new()
	w.resizable = true
	w.patch = [6, 19, 13, 33]
	w.size = size
	w.setup(id, "interact", Rect2(), at)
	_root.add_child(w)
	# on parchment like every window (owner 2026-12-04: the Hardcore windows too); its slider: HARDCORE
	load("res://game/ui/parchment_skin.gd").dress(w)
	w.set_meta("ui_id", "hardcore")
	load("res://game/ui/ui_opacity.gd").apply(w)
	w.visible = false
	return w


# ---------------------------------------------------------------- the lingering spirit

func _on_death(f: PackedStringArray) -> void:
	var secs := int(f[1]) if f.size() > 1 else 0
	if secs <= 0:
		if _death:
			_death.visible = false
		_death_until = 0
		_restore_controls()
		return
	if _death == null:
		_build_death()
	var final := f.size() > 2 and f[2] == "1"
	_death_total = float(secs)
	_death_until = Time.get_ticks_msec() + secs * 1000
	_death_cause.text = fate(String(f[3])) if f.size() > 3 and f[3] != "" else ""
	_death_btn.visible = not final
	_death_btn.disabled = false
	_death_armed = 0
	_death_btn.focus_mode = Control.FOCUS_ALL
	_death_btn.call_deferred("grab_focus")             # (a controller's confirm presses it: no cursor needed)
	_death_btn.text = "RELEASE MY SPIRIT"
	(_death.get_node("Title") as Label).text = "DEATH'S SHADOW CLAIMS YOU" if final else "YOUR SPIRIT LINGERS"
	_death.visible = true


func _build_death() -> void:
	var v := _view()
	_death = _window("hc_death", Vector2(300, 122), Vector2(v.x * 0.5 - 150, v.y * 0.3))
	_death.set("closable", false)
	var title := UiArt.label("YOUR SPIRIT LINGERS", 11, UiArt.RED)
	title.name = "Title"
	title.position = Vector2(10, 21)
	title.size = Vector2(280, 16)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_death.add_child(title)
	_death_time = UiArt.label("2:00", 10, UiArt.CREAM)
	_death_time.position = Vector2(10, 38)
	_death_time.size = Vector2(280, 14)
	_death_time.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_death.add_child(_death_time)
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.05, 0.85)
	bg.position = Vector2(40, 55)
	bg.size = Vector2(220, 8)
	_death.add_child(bg)
	_death_bar = ColorRect.new()
	_death_bar.color = Color(0.62, 0.66, 0.78)
	_death_bar.position = Vector2(1, 1)
	_death_bar.size = Vector2(218, 6)
	bg.add_child(_death_bar)
	_death_cause = UiArt.label("", 8, UiArt.DIM, false)
	_death_cause.position = Vector2(10, 66)
	_death_cause.size = Vector2(280, 12)
	_death_cause.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_death.add_child(_death_cause)
	_death_btn = UiArt.button("RELEASE MY SPIRIT", Vector2(170, 20), 9)
	_death_btn.position = Vector2(65, 86)
	_death_btn.pressed.connect(func():
		# letting go can't be undone: the first press asks, the second lets go
		if _death_armed == 0 or Time.get_ticks_msec() > _death_armed:
			_death_armed = Time.get_ticks_msec() + 4000
			_death_btn.text = "PRESS AGAIN TO LET GO"
			return
		_death_btn.disabled = true
		Server.command("/hc release"))
	_death.add_child(_death_btn)


var _no_world_since := 0


## In the world or not (owner 2026-11-30: "After you die, and the screen turns black and white, it says that way even when
## you're creating a new character"): away from the game world (the character screens) everything here is hidden, and
## after a moment let go - the server says again what's true when a character enters. A ghost is never "dead" on this
## side (owner: "When you die with a controller, it disables action camera ... Action cam and moving/interacting should
## still be possible"): the body walks; the server keeps it in its graveyard and tells it what it can't do.
func _world_check() -> bool:
	var sc := get_tree().current_scene
	var in_world: bool = sc != null and sc.get("player") != null and Server.playing
	var now := Time.get_ticks_msec()
	if not in_world:
		if _no_world_since == 0:
			_no_world_since = now
		if _ghost:
			_ghost.visible = false
		if now - _no_world_since > 2500:
			_reset_all()
		return false
	_no_world_since = 0
	if _ghost:
		_ghost.visible = true
		var p = sc.get("player")
		if p and p.get("dead") == true and p.has_method("revive"):
			p.revive()
		if p and p.get("stealth_mult") != null and float(p.get("stealth_mult")) < 1.0:
			p.set("stealth_mult", 1.0)              # (the server hides a ghost from the living; it walks at its own pace)
		if p and p.get("ghost") == false:
			p.set("ghost", true)                    # (and no "wounded" limp: a ghost has no health to speak of)
	return true


func _reset_all() -> void:
	if _ghost:
		_ghost.queue_free()
		_ghost = null
	_death_until = 0
	if _death:
		_death.visible = false
	_close_stone()
	_close_memorial()
	_close_registry()
	grave_mark = {}                                      # (owner 2026-12-01: a mark lasts until you log out)


func _process(_d: float) -> void:
	if not _world_check():
		return
	_check_mark()
	if _death_until > 0 and _death and _death.visible:
		var left := maxf(0.0, float(_death_until - Time.get_ticks_msec()) / 1000.0)
		_death_time.text = "%d:%02d" % [int(left) / 60, int(left) % 60]
		_death_bar.size.x = 218.0 * clampf(left / maxf(_death_total, 1.0), 0.0, 1.0)
		_death_bar.color = Color(0.62, 0.66, 0.78).lerp(Color(0.75, 0.2, 0.18), 1.0 - clampf(left / maxf(_death_total, 1.0), 0.0, 1.0))
		if _death_armed > 0 and Time.get_ticks_msec() > _death_armed:
			_death_armed = 0
			_death_btn.text = "RELEASE MY SPIRIT"
		_hide_release()


## The old release window (game_ui's "release": soulbind / bind stone) has no place while a spirit lingers here.
var _release_win: Control
var _release_look := 0


func _hide_release() -> void:
	if (_release_win == null or not is_instance_valid(_release_win)) and Time.get_ticks_msec() >= _release_look:
		_release_look = Time.get_ticks_msec() + 1000
		_release_win = null
		for w in get_tree().root.find_children("*", "Control", true, false):
			if w.get("window_id") != null and String(w.get("window_id")) == "release":
				_release_win = w
				break
	if _release_win and _release_win.visible:
		_release_win.visible = false


# ---------------------------------------------------------------- the ghost

## A death's leftovers on this side, cleared (owner 2026-12-02: "when you release it still does not let you move around in
## action camera or with the controller. It does when you log back in to that character"): the body standing, the old
## death window shut, nothing focused, no hidden question still holding the pad, the action camera's cursor let go. Three
## seconds on, what still keeps the controls free is written to the log (a ghost that still can't move says why there).
func _restore_controls() -> void:
	var sc := get_tree().current_scene
	if sc == null:
		return
	var p = sc.get("player")
	if p and p.get("dead") == true and p.has_method("revive"):
		p.revive()
	var ui = sc.get("ui")
	if ui and ui.has_method("show_release"):
		ui.show_release(false)
	get_viewport().gui_release_focus()
	for n in get_tree().get_nodes_in_group("ui_modal"):
		if n is CanvasItem and not (n as CanvasItem).is_visible_in_tree():
			n.remove_from_group("ui_modal")
	var ac = sc.get("action_combat")
	if ac:
		ac.set("_toggle_free", false)
		ac.set("_win_free", false)
	get_tree().create_timer(3.0).timeout.connect(_report_controls)


func _report_controls() -> void:
	var sc := get_tree().current_scene
	if sc == null or sc.get("player") == null:
		return
	var p = sc.get("player")
	var ac = sc.get("action_combat")
	var modal := []
	for n in get_tree().get_nodes_in_group("ui_modal"):
		modal.append("%s(%s)" % [n.name, (n as CanvasItem).is_visible_in_tree() if n is CanvasItem else "?"])
	var f := get_viewport().gui_get_focus_owner()
	print("[hc] controls after death: dead=%s input=%s cc='%s' ghost=%s action_on=%s cursor=%s playing=%s focus=%s modal=%s" % [
			p.get("dead"), p.get("input_enabled"), p.get("cc"), p.get("ghost"), ac.get("on") if ac else "-",
			p.get("action_cursor"), Server.playing, f.name if f else "-", modal])

func _on_ghost(f: PackedStringArray) -> void:
	var on := f.size() > 1 and f[1] == "1"
	if not on:
		if _ghost:
			_ghost.queue_free()
			_ghost = null
		var sc := get_tree().current_scene
		var pl = sc.get("player") if sc else null
		if pl and pl.get("ghost") == true:
			pl.set("ghost", false)
		if _death:
			_death.visible = false
		return
	if _death:
		_death.visible = false
	_death_until = 0
	_restore_controls()
	if _ghost:
		return
	_ghost = Control.new()
	_ghost.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_ghost)
	_root.move_child(_ghost, 0)
	var veil := ColorRect.new()
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = """shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear;
void fragment() {
	vec3 c = texture(screen, SCREEN_UV).rgb;
	float g = dot(c, vec3(0.3, 0.59, 0.11));
	vec2 d = SCREEN_UV - 0.5;
	float vig = smoothstep(0.85, 0.25, length(d) * 1.3);
	vec3 ghost = mix(vec3(g) * vec3(0.82, 0.9, 1.05), c, 0.18) * mix(0.55, 1.0, vig);
	COLOR = vec4(ghost, 1.0);
}"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	veil.material = mat
	_ghost.add_child(veil)
	var who := String(f[3]) if f.size() > 3 else ""
	var line := UiArt.label("%s - YOU WALK AMONG THE DEAD" % who.to_upper(), 11, Color(0.8, 0.86, 0.95))
	line.position = Vector2(_view().x * 0.5 - 300, 48)
	line.size = Vector2(600, 18)
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ghost.add_child(line)
	var hint := UiArt.label("Unseen and unheard. Click a grave to read it; the wall by the gate remembers the young.", 9, UiArt.DIM, false)
	hint.position = Vector2(_view().x * 0.5 - 300, 68)
	hint.size = Vector2(600, 14)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ghost.add_child(hint)


# ---------------------------------------------------------------- the memorial's own look (owner 2026-12-01)
# "DAoC's ui elements can be very rough ... maybe the background looks like a plaque, and the text looks engraved. It's
# big enough to read ... designed to navigate with a controller." The wall's book is a bronze plaque, the ossuary's a
# dark stone tablet, a grave's reading a tombstone (a wall name's: a small bronze plaque); the letters are cut into
# them (dark, a light edge below), Cinzel for names and headings, Alegreya for the lines. Sized from the screen.
# The d-pad walks it (Pad keeps to the newest "ui_modal"), A reads or picks, LB / RB turn the pages, B closes.

const PLAQUE_SHADER := """shader_type canvas_item;
uniform vec2 px_size = vec2(800.0, 600.0);
uniform vec3 base_col : source_color = vec3(0.40, 0.27, 0.14);
uniform vec3 hi_col : source_color = vec3(0.86, 0.66, 0.40);
uniform vec3 patina : source_color = vec3(0.22, 0.40, 0.34);
uniform float patina_amt = 0.35;
uniform float grain = 0.0;          // 1: stone (speckle, no sheen)
uniform float arch = 0.0;           // 1: a tombstone's round top
uniform float bevel = 22.0;
uniform float rivets = 1.0;
uniform float moss = 0.0;

float h21(vec2 p) {                 // (an integer hash: a float one breaks into squares where the GPU rounds differently)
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

float shape(vec2 p) {
	vec2 s = px_size;
	if (arch > 0.5) {
		float r = s.x * 0.5;
		if (p.y < r) return length(p - vec2(r, r)) - r;
		return max(abs(p.x - r) - r, p.y - s.y);      // (below the arch: the sides and the foot)
	}
	float c = 14.0;
	vec2 q = abs(p - s * 0.5) - (s * 0.5 - c);
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - c;
}

void fragment() {
	vec2 p = UV * px_size;
	float d = shape(p);
	if (d > 0.5) { COLOR = vec4(0.0); }
	else {
		float n = fbm(p * 0.012) * 0.6 + fbm(p * 0.05) * 0.4;
		vec3 c = base_col * (0.78 + 0.45 * n);
		if (grain > 0.5) {
			float sp = h21(floor(p * 0.9));
			c *= 0.86 + 0.22 * sp;
			c = mix(c, c * vec3(0.8, 0.82, 0.86), step(0.93, sp));
		}
		float pat = smoothstep(0.55, 0.8, fbm(p * 0.02 + 7.0)) * patina_amt;
		c = mix(c, patina * (0.8 + 0.4 * n), pat);
		if (moss > 0.0) {
			float m = smoothstep(0.5, 0.75, fbm(p * 0.03 + 3.0)) * smoothstep(px_size.y * 0.55, px_size.y, p.y) * moss;
			c = mix(c, vec3(0.20, 0.27, 0.12) * (0.7 + 0.6 * n), m);
		}
		// the bevel: lit from the upper left
		float e = clamp(-d / bevel, 0.0, 1.0);
		vec2 g = vec2(dFdx(d), dFdy(d));
		float lit = dot(normalize(g + 1e-5), normalize(vec2(-1.0, -1.0)));
		if (e < 1.0) c *= 1.0 + 0.55 * lit * (1.0 - e) * (grain > 0.5 ? 0.6 : 1.0);
		// a groove cut a little inside the edge
		float gd = abs(-d - bevel - 10.0);
		if (gd < 2.5) c *= mix(0.55, 1.0, gd / 2.5);
		if (abs(-d - bevel - 12.5) < 1.0) c = mix(c, hi_col, 0.25);
		// sheen (metal) and wear on the raised rim
		if (grain < 0.5) c += hi_col * 0.12 * pow(clamp(1.0 - abs(UV.y - 0.25 - UV.x * 0.3), 0.0, 1.0), 6.0);
		// rivets in the corners
		if (rivets > 0.5 && arch < 0.5) {
			float inset = bevel + 26.0;
			vec2 cs[4] = vec2[](vec2(inset), vec2(px_size.x - inset, inset), vec2(inset, px_size.y - inset), px_size - vec2(inset));
			for (int k = 0; k < 4; k++) {
				float r = length(p - cs[k]);
				if (r < 9.0) {
					vec2 nn = (p - cs[k]) / 9.0;
					float dome = sqrt(max(0.0, 1.0 - dot(nn, nn)));
					c = mix(base_col * 0.6, hi_col, clamp(0.35 + 0.65 * dot(normalize(vec3(nn, dome)), normalize(vec3(-0.5, -0.6, 0.6))), 0.0, 1.0));
				}
			}
		}
		COLOR = vec4(c, smoothstep(0.5, -0.5, d));
	}
}
"""

## The looks: [base, highlight, patina, patina amount, stone grain, moss, ink, the ink's light edge]
const LOOK_BRONZE := [Color(0.42, 0.28, 0.14), Color(0.9, 0.7, 0.42), Color(0.22, 0.42, 0.36), 0.38, 0.0, 0.0,
		Color(0.14, 0.08, 0.03), Color(1.0, 0.82, 0.52, 0.42)]
const LOOK_DARKSTONE := [Color(0.25, 0.24, 0.23), Color(0.62, 0.6, 0.56), Color(0.18, 0.22, 0.2), 0.2, 1.0, 0.25,
		Color(0.06, 0.06, 0.06), Color(0.72, 0.7, 0.66, 0.38)]
const LOOK_TOMBSTONE := [Color(0.55, 0.55, 0.53), Color(0.82, 0.82, 0.8), Color(0.34, 0.38, 0.3), 0.18, 1.0, 0.6,
		Color(0.13, 0.13, 0.13), Color(0.92, 0.92, 0.9, 0.5)]

static var _fonts := {}


static func _face(file: String, wght := 0) -> Font:
	var key := "%s/%d" % [file, wght]
	if not _fonts.has(key):
		var f := FontVariation.new()
		f.base_font = UiArt._file(file)
		if wght > 0:
			f.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): wght}
		_fonts[key] = f
	return _fonts[key]


func _k() -> float:
	return clampf(_view().y / 1080.0, 0.6, 2.0)


func _plaque(parent: Control, size: Vector2, look: Array, arch := false) -> ColorRect:
	var r := ColorRect.new()
	r.size = size
	r.mouse_filter = Control.MOUSE_FILTER_STOP
	var m := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = PLAQUE_SHADER
	m.shader = sh
	m.set_shader_parameter("px_size", size)
	m.set_shader_parameter("base_col", look[0])
	m.set_shader_parameter("hi_col", look[1])
	m.set_shader_parameter("patina", look[2])
	m.set_shader_parameter("patina_amt", look[3])
	m.set_shader_parameter("grain", look[4])
	m.set_shader_parameter("moss", look[5])
	m.set_shader_parameter("arch", 1.0 if arch else 0.0)
	m.set_shader_parameter("rivets", 0.0 if arch or float(look[4]) > 0.5 else 1.0)
	m.set_shader_parameter("bevel", 20.0 * _k())
	r.material = m
	parent.add_child(r)
	return r


## A line cut into the plaque: the look's ink, a light edge below it (the cut's lit lower lip).
func _cut(text: String, px: float, look: Array, heading := true, width := 0.0, align := HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.horizontal_alignment = align
	var f := _face("cinzel.ttf", 700) if heading else _face("alegreya.ttf", 500)
	var fs := int(round(px * _k()))
	l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", look[6])
	l.add_theme_color_override("font_shadow_color", look[7])
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", maxi(1, int(round(fs * 0.07))))
	l.add_theme_constant_override("line_spacing", int(fs * 0.12))
	if width > 0.0:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size.x = width
		l.custom_minimum_size.x = width
		var h := f.get_multiline_string_size(text, align, width, fs).y
		var lines := maxf(1.0, roundf(h / maxf(1.0, f.get_height(fs))))
		h += (lines - 1.0) * fs * 0.12
		l.custom_minimum_size.y = h + 2.0
		l.size.y = h + 2.0
	return l


## A thing to pick on the plaque: flat, its letters cut, a soft gold rim when the pointer is on it.
class CutButton extends Button:
	var actions: Array = []

	func pad_actions() -> Array:
		return actions


func _cut_button(text: String, px: float, look: Array, on: Callable, actions := []) -> Button:
	var b := CutButton.new()
	b.text = text
	b.flat = false
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	var fs := int(round(px * _k()))
	b.add_theme_font_override("font", _face("cinzel.ttf", 700))
	b.add_theme_font_size_override("font_size", fs)
	for st in ["font_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(st, look[6])
	b.add_theme_color_override("font_hover_color", Color(0.0, 0.0, 0.0))
	b.add_theme_color_override("font_outline_color", look[7])
	b.add_theme_constant_override("outline_size", 0)
	_rim(b, look)
	b.pressed.connect(on)
	b.actions = actions
	return b


func _rim(b: Control, look: Array) -> void:
	var none := StyleBoxEmpty.new()
	none.content_margin_left = 8.0 * _k()
	none.content_margin_right = 8.0 * _k()
	none.content_margin_top = 3.0 * _k()
	none.content_margin_bottom = 3.0 * _k()
	var on := StyleBoxFlat.new()
	on.bg_color = Color(look[7].r, look[7].g, look[7].b, 0.22)
	on.border_color = Color(1.0, 0.84, 0.45, 0.85)
	on.set_border_width_all(maxi(1, int(2 * _k())))
	on.set_corner_radius_all(int(6 * _k()))
	on.content_margin_left = none.content_margin_left
	on.content_margin_right = none.content_margin_right
	on.content_margin_top = none.content_margin_top
	on.content_margin_bottom = none.content_margin_bottom
	var sel := on.duplicate() as StyleBoxFlat
	sel.bg_color = Color(look[6].r, look[6].g, look[6].b, 0.18)
	sel.border_color = Color(look[6].r, look[6].g, look[6].b, 0.6)
	b.add_theme_stylebox_override("normal", none)
	b.add_theme_stylebox_override("hover", on)
	b.add_theme_stylebox_override("focus", on)
	b.add_theme_stylebox_override("pressed", sel)
	b.add_theme_stylebox_override("hover_pressed", on)
	b.set_meta("sel_style", sel)
	b.set_meta("none_style", none)


func _mark_selected(b: Button, on: bool) -> void:
	b.add_theme_stylebox_override("normal", b.get_meta("sel_style") if on else b.get_meta("none_style"))


func _modal(on: bool, c: Control) -> void:
	if on and not c.is_in_group("ui_modal"):
		c.add_to_group("ui_modal")
	elif not on and c.is_in_group("ui_modal"):
		c.remove_from_group("ui_modal")


func _pad_to(c: Control) -> void:
	var pad: Node = get_tree().root.get_node_or_null("Pad")
	if pad and bool(pad.get("active")) and is_instance_valid(c):
		pad.call_deferred("_point_at", c)
	elif is_instance_valid(c):
		c.call_deferred("grab_focus")


func _shade() -> ColorRect:
	var s := ColorRect.new()
	s.set_anchors_preset(Control.PRESET_FULL_RECT)
	s.color = Color(0.0, 0.0, 0.0, 0.55)
	s.mouse_filter = Control.MOUSE_FILTER_STOP
	return s


# ---------------------------------------------------------------- words

static func fate(cause: String, lower := false) -> String:
	var t := ""
	match cause:
		"@fall", "@self":
			t = "Felled by their own hands"
		"@drown":
			t = "Lost to the dark waters"
		"@lava":
			t = "Consumed by fire"
		"", "unknown causes":
			t = "Taken by fate"
		_:
			t = "Defeated by " + cause
	return (t.substr(0, 1).to_lower() + t.substr(1)) if lower else t


static func ordinal(n: int) -> String:
	var suf := "th"
	if not (n % 100 in [11, 12, 13]):
		suf = {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")
	return "%d%s" % [n, suf]


static func long_date(iso: String) -> String:
	var p := iso.split(" ")[0].split("-")
	if p.size() < 3:
		return iso
	return "%d %s %s" % [int(p[2]), MONTHS[clampi(int(p[1]) - 1, 0, 11)], p[0]]


const REALM_KEYS := ["hib", "alb", "mid", "hib"]


## The world's calendar date of a real moment (WorldClock): "the 14th of Samhain, 802".
static func game_date(unix: int, realm: int) -> String:
	if unix <= 0:
		return ""
	var d := WorldClock.date_of(float(unix) + WorldClock.offset_s)
	var r: String = REALM_KEYS[clampi(realm, 0, 3)]
	return "the %s of %s, year %d" % [ordinal(int(d.day)), WorldClock.MONTHS[r][int(d.month)], int(d.year)]


## How long they adventured, in the world's days (a game day is 53 min 20 s of real time).
static func game_span(from_u: int, to_u: int) -> String:
	if from_u <= 0 or to_u < from_u:
		return ""
	var rate := float(WorldClock.clock().get("rate", 27.0))
	var days := int(floor(float(to_u - from_u) * rate / 86400.0))
	if days < 1:
		return "Adventured for less than a day"
	return "Adventured for %d day%s" % [days, "" if days == 1 else "s"]


## "<name>, the 23rd level Briton Armsman. Their adventure began on 3 November 2026 and ended on 30 November 2026 in
## Lyonesse, defeated by the small hill cat." (owner 2026-12-01's wording, near enough)
static func story(e: Dictionary) -> String:
	var s := "%s, the %s level %s %s. " % [e.name, ordinal(int(e.level)), e.race, e["class"]]
	var began := game_date(int(e.get("created_u", 0)), int(e.realm))
	var ended := game_date(int(e.get("died_u", 0)), int(e.realm))
	if began == "":
		began = long_date(e.created)
		ended = long_date(e.died)
	s += "Their adventure began on %s and ended on %s%s, %s." % [began, ended,
			(" in " + String(e.place)) if String(e.place) != "" else "", fate(String(e.cause), true)]
	return s


static func resting(e: Dictionary) -> String:
	if e.ossuary:
		return "Gathered to the ossuary"
	if int(e.tier) <= 0:
		return "Remembered on the wall"
	return "Rests beneath %s - %s" % [["", "a gravestone", "a monument", "a tomb", "a mausoleum"][clampi(int(e.tier), 0, 4)], e.where]


static func entry(x: PackedStringArray) -> Dictionary:
	if x.size() < 17:
		return {}
	return {"id": String(x[0]), "name": String(x[1]), "race": String(x[2]), "class": String(x[3]), "level": int(x[4]),
			"player": x[5] == "1", "created": String(x[6]), "died": String(x[7]), "cause": String(x[8]), "place": String(x[9]),
			"tier": int(x[10]), "realm": int(x[11]), "ground": int(x[12]), "ossuary": x[13] == "1", "title": String(x[14]),
			"owner": String(x[15]), "where": String(x[16]), "ach": int(x[17]) if x.size() > 17 else 0,
			"rr": int(x[18]) if x.size() > 18 else 0, "created_u": int(x[19]) if x.size() > 19 else 0,
			"died_u": int(x[20]) if x.size() > 20 else 0}


# ---------------------------------------------------------------- the wall, the book, a search

var _mem: Control                     # the shade and the plaque (a "ui_modal" while open)
var _mem_state := {}                  # kind, title, sub, args, days {iso: count}, period, page, pages
var _mem_look: Array = LOOK_BRONZE
var _mem_years: HFlowContainer
var _mem_months: HFlowContainer
var _mem_days: HFlowContainer
var _mem_list: VBoxContainer
var _mem_scroll: ScrollContainer
var _mem_page: Label
var _mem_prev: Button
var _mem_next: Button
var _mem_heading: Label
var _mem_width := 0.0


func _on_memidx(f: PackedStringArray) -> void:
	if f.size() < 6:
		return
	var days := {}
	for d in String(f[5]).split(",", false):
		var kv := String(d).split(":")
		if kv.size() == 2:
			days[kv[0]] = int(kv[1])
	_mem_state = {"kind": String(f[1]), "title": String(f[2]), "sub": String(f[3]), "args": String(f[4]), "days": days,
			"period": "-", "page": 0, "pages": 1, "total": 0}
	_build_memorial()


func _build_memorial() -> void:
	if _mem:
		_mem.queue_free()
	var v := _view()
	var k := _k()
	var kind := String(_mem_state.kind)
	_mem_look = LOOK_DARKSTONE if kind == "book" else LOOK_BRONZE
	_mem = Control.new()
	_mem.name = "Memorial"
	_mem.set_anchors_preset(Control.PRESET_FULL_RECT)
	_mem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_mem)
	var shade := _shade()
	_mem.add_child(shade)
	shade.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_close_memorial())
	var size := Vector2(minf(v.x * 0.84, v.y * 1.42), v.y * 0.88)
	var plaque := _plaque(_mem, size, _mem_look)
	plaque.position = (v - size) * 0.5
	var pad := 46.0 * k
	_mem_width = size.x - pad * 2.0
	var col := VBoxContainer.new()
	col.position = Vector2(pad, pad * 0.8)
	col.size = Vector2(_mem_width, size.y - pad * 1.6)
	col.add_theme_constant_override("separation", int(6 * k))
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plaque.add_child(col)
	col.add_child(_cut(String(_mem_state.title).to_upper(), 44, _mem_look, true, _mem_width))
	col.add_child(_cut(String(_mem_state.sub).to_upper(), 20, _mem_look, true, _mem_width))
	col.add_child(_rule(_mem_width))
	# when they fell: the years, that year's months, that month's days
	_mem_years = _flow()
	_mem_months = _flow()
	_mem_days = _flow()
	for row in [_mem_years, _mem_months, _mem_days]:
		col.add_child(row)
	_mem_heading = _cut("", 22, _mem_look, true, _mem_width)
	col.add_child(_mem_heading)
	_mem_scroll = ScrollContainer.new()
	_mem_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_mem_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_mem_scroll.custom_minimum_size = Vector2(_mem_width, 120.0 * k)
	col.add_child(_mem_scroll)
	_mem_list = VBoxContainer.new()
	_mem_list.custom_minimum_size.x = _mem_width - 14.0 * k
	_mem_list.add_theme_constant_override("separation", int(10 * k))
	_mem_scroll.add_child(_mem_list)
	col.add_child(_rule(_mem_width))
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", int(28 * k))
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(foot)
	var paging := [["lb", "LB / RB: PAGES"]]
	_mem_prev = _cut_button("<  NEWER", 18, _mem_look, func(): _mem_turn(-1), paging + [["a", "NEWER"]])
	_mem_next = _cut_button("OLDER  >", 18, _mem_look, func(): _mem_turn(1), paging + [["a", "OLDER"]])
	_mem_page = _cut("", 18, _mem_look, false)
	var close := _cut_button("CLOSE", 18, _mem_look, _close_memorial, [["a", "CLOSE"], ["b", "CLOSE"]])
	foot.add_child(_mem_prev)
	foot.add_child(_mem_page)
	foot.add_child(_mem_next)
	foot.add_child(close)
	var hint := _cut("A  read their stone     LB / RB  turn the page     B  close", 14, _mem_look, false, _mem_width)
	hint.modulate.a = 0.75
	col.add_child(hint)
	_fill_years()
	_modal(true, _mem)
	_mem.visible = true


func _rule(w: float) -> Control:
	var r := ColorRect.new()
	r.custom_minimum_size = Vector2(w, maxf(2.0, 2.0 * _k()))
	r.color = Color(_mem_look[6].r, _mem_look[6].g, _mem_look[6].b, 0.55)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


func _flow() -> HFlowContainer:
	var f := HFlowContainer.new()
	f.alignment = FlowContainer.ALIGNMENT_CENTER
	f.add_theme_constant_override("h_separation", int(6 * _k()))
	f.add_theme_constant_override("v_separation", int(2 * _k()))
	f.custom_minimum_size.x = _mem_width
	f.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return f


func _counts(prefix: String, chars: int) -> Dictionary:
	var out := {}
	for d in (_mem_state.days as Dictionary):
		if prefix == "" or String(d).begins_with(prefix):
			var key := String(d).substr(0, chars)
			out[key] = int(out.get(key, 0)) + int(_mem_state.days[d])
	return out


func _period_actions() -> Array:
	return [["a", "SHOW"], ["lb", "LB / RB: PAGES"]]


func _fill_years() -> void:
	for c in _mem_years.get_children():
		c.queue_free()
	var years := _counts("", 4)
	var total := 0
	for y in years:
		total += int(years[y])
	var all := _cut_button("ALL  (%d)" % total, 20, _mem_look, func(): _pick_period("-"), _period_actions())
	all.set_meta("period", "-")
	_mem_years.add_child(all)
	var keys := years.keys()
	keys.sort()
	keys.reverse()
	for y in keys:
		var b := _cut_button("%s  (%d)" % [y, years[y]], 20, _mem_look, _pick_period.bind(String(y)), _period_actions())
		b.set_meta("period", String(y))
		_mem_years.add_child(b)
	_fill_months("")
	_pick_period("-", false)                           # (the server sends everyone's first page with the index)


func _fill_months(year: String) -> void:
	for c in _mem_months.get_children():
		c.queue_free()
	for c in _mem_days.get_children():
		c.queue_free()
	if year == "" or year == "-":
		return
	var months := _counts(year, 7)
	var keys := months.keys()
	keys.sort()
	for m in keys:
		var label := "%s  (%d)" % [String(MONTHS[clampi(int(String(m).substr(5, 2)) - 1, 0, 11)]).substr(0, 3).to_upper(), months[m]]
		var b := _cut_button(label, 18, _mem_look, _pick_period.bind(String(m)), _period_actions())
		b.set_meta("period", String(m))
		_mem_months.add_child(b)


func _fill_days(month: String) -> void:
	for c in _mem_days.get_children():
		c.queue_free()
	var days := _counts(month, 10)
	var keys := days.keys()
	keys.sort()
	for d in keys:
		var b := _cut_button("%d" % int(String(d).substr(8, 2)), 17, _mem_look, _pick_period.bind(String(d)), _period_actions())
		b.tooltip_text = "%s - %d fell" % [long_date(String(d)), days[d]]
		b.set_meta("period", String(d))
		_mem_days.add_child(b)


## A year, a month or a day picked (or "-": everyone): its rows below opened, its names asked for.
func _pick_period(period: String, ask := true) -> void:
	var was := String(_mem_state.get("period", "-"))
	_mem_state.period = period
	if period.length() == 4 and not was.begins_with(period):
		_fill_months(period)
	elif period == "-":
		_fill_months("")
	if period.length() == 7 and not was.begins_with(period):
		_fill_days(period)
	elif period.length() == 4:
		for c in _mem_days.get_children():
			c.queue_free()
	await get_tree().process_frame
	for row in [_mem_years, _mem_months, _mem_days]:
		if row == null or not is_instance_valid(row):
			continue
		for b in row.get_children():
			if b is Button and not b.is_queued_for_deletion():
				_mark_selected(b, period.begins_with(String(b.get_meta("period", "?"))) or String(b.get_meta("period", "?")) == period)
	if ask:
		_mem_ask(period, 0)


func _mem_ask(period: String, page: int) -> void:
	var kind := String(_mem_state.kind)
	if kind == "find":
		Server.command("/hc findp %s %d %s" % [period, page, String(_mem_state.args)])
	else:
		Server.command("/hc %s %s %s %d" % ["book" if kind == "book" else "wall", String(_mem_state.args), period, page])


func _mem_turn(by: int) -> void:
	var page := int(_mem_state.get("page", 0)) + by
	if page < 0 or page >= int(_mem_state.get("pages", 1)):
		return
	_mem_ask(String(_mem_state.get("period", "-")), page)


func _on_memlist(f: PackedStringArray) -> void:
	if f.size() < 8 or _mem == null or not is_instance_valid(_mem):
		return
	_mem_state.period = String(f[2])
	_mem_state.page = int(f[3])
	_mem_state.pages = int(f[4])
	_mem_state.total = int(f[5])
	var k := _k()
	for c in _mem_list.get_children():
		c.queue_free()
	var period := String(_mem_state.period)
	var head := "EVERYONE REMEMBERED HERE"
	if period.length() == 4:
		head = "THOSE WHO FELL IN %s" % period
	elif period.length() == 7:
		head = "THOSE WHO FELL IN %s %s" % [String(MONTHS[clampi(int(period.substr(5, 2)) - 1, 0, 11)]).to_upper(), period.substr(0, 4)]
	elif period.length() == 10:
		head = "THOSE WHO FELL ON %s" % long_date(period).to_upper()
	_mem_heading.text = "%s  -  %d" % [head, int(_mem_state.total)]
	var first: Control = null
	var entries := String(f[7]).split(";", false)
	if entries.is_empty():
		_mem_list.add_child(_cut("No names are cut here yet.", 22, _mem_look, false, _mem_width - 20.0 * k))
	for raw in entries:
		var e := entry(String(raw).split("~"))
		if e.is_empty():
			continue
		var b := _entry_button(e)
		_mem_list.add_child(b)
		if first == null:
			first = b
	_mem_page.text = "PAGE %d OF %d" % [int(_mem_state.page) + 1, maxi(1, int(_mem_state.pages))]
	_mem_prev.disabled = int(_mem_state.page) <= 0
	_mem_next.disabled = int(_mem_state.page) + 1 >= int(_mem_state.pages)
	_mem_prev.modulate.a = 0.35 if _mem_prev.disabled else 1.0
	_mem_next.modulate.a = 0.35 if _mem_next.disabled else 1.0
	_mem_scroll.scroll_vertical = 0
	if first:
		_pad_to(first)


## One of the fallen: their name cut large (a star for a player), their story, where they rest. A reads their stone.
func _entry_button(e: Dictionary) -> Button:
	var k := _k()
	var w := _mem_width - 34.0 * k
	var b := CutButton.new()
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	_rim(b, _mem_look)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.position = Vector2(10.0 * k, 6.0 * k)
	box.add_theme_constant_override("separation", int(2 * k))
	var nm := ("+  %s  +" % String(e.name).to_upper()) if e.player else String(e.name).to_upper()
	if String(e.title) != "":
		nm += "  -  " + String(e.title).to_upper()
	var n := _cut(nm, 26, _mem_look, true, w, HORIZONTAL_ALIGNMENT_LEFT)
	var s := _cut(story(e), 21, _mem_look, false, w, HORIZONTAL_ALIGNMENT_LEFT)
	var r := _cut(resting(e) + (("   -   companion to " + String(e.owner)) if String(e.owner) != "" else ""), 17, _mem_look, false, w,
			HORIZONTAL_ALIGNMENT_LEFT)
	r.modulate.a = 0.9
	for l in [n, s, r]:
		box.add_child(l)
	b.add_child(box)
	var h := n.custom_minimum_size.y + s.custom_minimum_size.y + r.custom_minimum_size.y + 4.0 * k + 12.0 * k
	b.custom_minimum_size = Vector2(_mem_width - 14.0 * k, h)
	var id := String(e.id)
	b.pressed.connect(func(): Server.command("/hc grave " + id))
	b.actions = [["a", "READ THEIR STONE"], ["lb", "LB / RB: PAGES"]]
	return b


func _close_memorial() -> void:
	if _mem and is_instance_valid(_mem):
		_modal(false, _mem)
		_mem.queue_free()
	_mem = null


# ---------------------------------------------------------------- a grave read: the tombstone

var _stone: Control


func _on_epitaph(f: PackedStringArray) -> void:
	if f.size() < 18:
		return
	_close_stone()
	var e := {"id": String(f[1]), "name": String(f[2]), "race": String(f[3]), "class": String(f[4]), "level": int(f[5]),
			"realm": int(f[6]), "player": f[7] == "1", "created": String(f[8]), "died": String(f[9]), "span": String(f[10]),
			"title": String(f[11]), "ach": int(f[12]), "achn": int(f[13]), "cause": String(f[14]), "place": String(f[15]),
			"ground": String(f[16]), "tier": int(f[17]), "owner": String(f[18]) if f.size() > 18 else "",
			"ossuary": f.size() > 19 and f[19] == "1", "rr": int(f[20]) if f.size() > 20 else 0,
			"where": String(f[21]) if f.size() > 21 else "", "created_u": int(f[22]) if f.size() > 22 else 0,
			"died_u": int(f[23]) if f.size() > 23 else 0, "zone": int(f[24]) if f.size() > 24 else 0,
			"gx": float(f[25]) if f.size() > 25 else 0.0, "gy": float(f[26]) if f.size() > 26 else 0.0}
	var v := _view()
	var k := _k()
	var plaque := int(e.tier) <= 0 or bool(e.ossuary)         # (a wall's name, the ossuary's: a small bronze plaque)
	var look: Array = LOOK_BRONZE if plaque else LOOK_TOMBSTONE
	_stone = Control.new()
	_stone.name = "Stone"
	_stone.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stone.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_stone)
	var shade := _shade()
	shade.color.a = 0.35 if _mem else 0.55
	_stone.add_child(shade)
	shade.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_close_stone())
	var size := Vector2(minf(v.x * 0.5, v.y * 0.72), v.y * (0.62 if plaque else 0.86))
	var stone := _plaque(_stone, size, look, not plaque)
	stone.position = (v - size) * 0.5 + Vector2(0, v.y * 0.02)
	var w := size.x * (0.76 if not plaque else 0.82)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", int(5 * k))
	col.position = Vector2((size.x - w) * 0.5, size.x * 0.13 if not plaque else 44.0 * k)
	col.size = Vector2(w, size.y - col.position.y - 40.0 * k)
	stone.add_child(col)
	var add := func(t: String, px: float, heading: bool, alpha: float) -> void:
		if t == "":
			return
		var l := _cut(t, px, look, heading, w)
		l.modulate.a = alpha
		col.add_child(l)
	add.call("HERE LIES" if not plaque else ("IN MEMORY OF" if not e.ossuary else "GATHERED HERE"), 18, true, 0.85)
	add.call(String(e.name).to_upper(), 40 if not plaque else 34, true, 1.0)
	add.call(String(e.title), 20, false, 0.9)
	add.call("The %s level %s %s" % [ordinal(int(e.level)), e.race, e["class"]], 22, false, 1.0)
	add.call("+  a hero of %s  +" % REALMS[clampi(int(e.realm), 0, 3)] if e.player else
			(("companion to " + String(e.owner)) if String(e.owner) != "" else "of " + REALMS[clampi(int(e.realm), 0, 3)]), 18, false, 0.85)
	add.call("-  +  -", 18, true, 0.7)
	var gb := game_date(int(e.created_u), int(e.realm))
	if gb != "":                                         # (owner 2026-12-01: the world's dates, its days counted)
		add.call("%s  -  %s" % [gb.substr(4).to_upper(), game_date(int(e.died_u), int(e.realm)).substr(4).to_upper()], 18, true, 1.0)
		add.call(game_span(int(e.created_u), int(e.died_u)), 18, false, 0.85)
		add.call("(fell on %s)" % long_date(String(e.died)), 14, false, 0.65)
	else:
		add.call("%s  -  %s" % [long_date(String(e.created)).to_upper(), long_date(String(e.died)).to_upper()], 19, true, 1.0)
		add.call("Lived %s" % String(e.span), 18, false, 0.85)
	add.call("%s%s" % [fate(String(e.cause)), (" in " + String(e.place)) if String(e.place) != "" else ""], 22, false, 1.0)
	var extra := []
	if int(e.achn) > 0:
		extra.append("%d deeds, %d points" % [int(e.achn), int(e.ach)])
	if int(e.rr) > 1:
		extra.append("realm rank %d" % int(e.rr))
	add.call("   ".join(PackedStringArray(extra)), 16, false, 0.75)
	add.call(String(e.ground) + ((" - " + String(e.where)) if String(e.where) != "" and String(e.where) != "the wall" else ""), 15, false, 0.7)
	var close := _cut_button("CLOSE", 18, look, _close_stone, [["a", "CLOSE"], ["b", "CLOSE"]])
	close.position = Vector2(size.x * 0.5 - 60.0 * k, size.y - 54.0 * k)
	close.custom_minimum_size = Vector2(120.0 * k, 0)
	stone.add_child(close)
	if int(e.zone) > 0:                                  # (owner 2026-12-01: "mark location on map")
		var gname := String(e.name)
		var gz := int(e.zone)
		var gx := float(e.gx) * 0.025
		var gy := float(e.gy) * 0.025
		var on_mark := func() -> void:
			grave_mark = {"zone": gz, "x": gx, "z": gy, "name": gname}
			_toast("The grave of %s is marked on your map." % gname)
		var mark := _cut_button("MARK LOCATION ON MAP", 16, look, on_mark, [["a", "MARK ON MAP"], ["b", "CLOSE"]])
		mark.custom_minimum_size = Vector2(260.0 * k, 0)
		mark.position = Vector2(size.x * 0.5 - 130.0 * k, size.y - 92.0 * k)
		stone.add_child(mark)
	_modal(true, _stone)
	_pad_to(close)


func _close_stone() -> void:
	if _stone and is_instance_valid(_stone):
		_modal(false, _stone)
		_stone.queue_free()
	_stone = null
	if _reg and is_instance_valid(_reg):
		_pad_back_to_registry()
	elif _mem and is_instance_valid(_mem):
		var first: Control = null
		for c in _mem_list.get_children():
			if c is Button:
				first = c
				break
		if first:
			_pad_to(first)


func _input(event: InputEvent) -> void:
	if (_stone == null or not is_instance_valid(_stone)) and (_mem == null or not is_instance_valid(_mem)) \
			and (_reg == null or not is_instance_valid(_reg)):
		return
	var esc: bool = (event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_ESCAPE)
	if esc:
		if _stone and is_instance_valid(_stone):
			_close_stone()
		elif _cal and is_instance_valid(_cal):
			_close_calendar()
		elif _reg and is_instance_valid(_reg):
			_close_registry()
		else:
			_close_memorial()
		get_viewport().set_input_as_handled()
		return
	if _reg and is_instance_valid(_reg) and (_stone == null or not is_instance_valid(_stone)):
		var rb := 0
		if event is InputEventJoypadButton and event.pressed:
			rb = -1 if event.button_index == JOY_BUTTON_LEFT_SHOULDER else (1 if event.button_index == JOY_BUTTON_RIGHT_SHOULDER else 0)
		elif event is InputEventKey and event.pressed and not event.echo:
			rb = -1 if event.keycode == KEY_PAGEUP else (1 if event.keycode == KEY_PAGEDOWN else 0)
		if rb != 0:
			if _cal and is_instance_valid(_cal):
				_cal_step(rb)
			else:
				_reg_turn(rb)
			get_viewport().set_input_as_handled()
		return
	if _mem and is_instance_valid(_mem) and (_stone == null or not is_instance_valid(_stone)):
		var by := 0
		if event is InputEventJoypadButton and event.pressed:
			by = -1 if event.button_index == JOY_BUTTON_LEFT_SHOULDER else (1 if event.button_index == JOY_BUTTON_RIGHT_SHOULDER else 0)
		elif event is InputEventKey and event.pressed and not event.echo:
			by = -1 if event.keycode == KEY_PAGEUP else (1 if event.keycode == KEY_PAGEDOWN else 0)
		if by != 0:
			_mem_turn(by)
			get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- the Graveyard Registry (owner 2026-12-01)
# "a registry of all new deaths" kept by the Gravekeeper: a ledger page of small print, newest first - a grave's mark
# beside those who earned one, where they rest - a calendar of the real days with each day's dead, both grounds or one,
# graves only, a name searched. A name opens their stone (the plaque / tombstone above).

const LOOK_PARCHMENT := [Color(0.80, 0.72, 0.56), Color(0.98, 0.93, 0.8), Color(0.55, 0.44, 0.3), 0.12, 1.0, 0.0,
		Color(0.17, 0.11, 0.06), Color(1.0, 0.96, 0.86, 0.25)]
const MONTH_SHORT := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

var _reg: Control
var _reg_state := {"ground": -1, "graves": 0, "day": "-", "page": 0, "pages": 1, "total": 0, "name": "", "days": {}, "realm": ""}
var _reg_list: VBoxContainer
var _reg_scroll: ScrollContainer
var _reg_page: Label
var _reg_prev: Button
var _reg_next: Button
var _reg_showing: Label
var _reg_search: LineEdit
var _reg_buttons := {}
var _reg_width := 0.0
var _cal: Control
var _cal_month := ""                  # yyyy-MM shown
static var _icon: ImageTexture


## A small grave: an arched grey stone with a cross cut in it.
static func grave_icon() -> ImageTexture:
	if _icon == null:
		var w := 20
		var h := 24
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		for y in h:
			for x in w:
				var cx := float(x) + 0.5 - w * 0.5
				var inside := false
				var edge := false
				var r := w * 0.5 - 1.0
				if float(y) < r + 1.0:
					var dd := Vector2(cx, float(y) - r - 1.0).length()
					inside = dd <= r
					edge = inside and dd > r - 1.6
				else:
					inside = absf(cx) <= r and y < h - 1
					edge = inside and (absf(cx) > r - 1.6 or y >= h - 3)
				if inside:
					var c := Color(0.30, 0.30, 0.31) if edge else Color(0.68, 0.68, 0.66)
					if absf(cx) < 1.2 and y > 5 and y < 17:
						c = Color(0.22, 0.22, 0.23)
					if absf(float(y) - 9.0) < 1.2 and absf(cx) < 4.0:
						c = Color(0.22, 0.22, 0.23)
					img.set_pixel(x, y, c)
		_icon = ImageTexture.create_from_image(img)
	return _icon


func _on_regidx(f: PackedStringArray) -> void:
	if f.size() < 4:
		return
	var days := {}
	for d in String(f[3]).split(",", false):
		var kv := String(d).split(":")
		if kv.size() >= 2:
			days[kv[0]] = [int(kv[1]), int(kv[2]) if kv.size() > 2 else 0]
	_reg_state = {"ground": -1, "graves": 0, "day": "-", "page": 0, "pages": 1, "total": int(f[2]), "name": "", "days": days,
			"realm": String(f[1])}
	_build_registry()


func _build_registry() -> void:
	_close_registry()
	_close_memorial()
	var v := _view()
	var k := _k()
	var look := LOOK_PARCHMENT
	_reg = Control.new()
	_reg.name = "Registry"
	_reg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_reg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_reg)
	_reg.add_child(_shade())
	var size := Vector2(minf(v.x * 0.9, v.y * 1.6), v.y * 0.9)
	var page := _plaque(_reg, size, look)
	(page.material as ShaderMaterial).set_shader_parameter("rivets", 0.0)
	page.position = (v - size) * 0.5
	var pad := 36.0 * k
	_reg_width = size.x - pad * 2.0
	var col := VBoxContainer.new()
	col.position = Vector2(pad, pad * 0.7)
	col.size = Vector2(_reg_width, size.y - pad * 1.4)
	col.add_theme_constant_override("separation", int(5 * k))
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_child(col)
	col.add_child(_cut("THE GRAVEYARD REGISTRY", 34, look, true, _reg_width))
	col.add_child(_cut("%s - %d remembered" % [String(_reg_state.realm).to_upper(), int(_reg_state.total)], 16, look, true, _reg_width))
	col.add_child(_rule_in(look, _reg_width))
	# the filters: which ground, everyone or graves only, the calendar, a name
	var bar := HBoxContainer.new()
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_theme_constant_override("separation", int(8 * k))
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(bar)
	_reg_buttons.clear()
	var acts := [["a", "PICK"], ["lb", "LB / RB: PAGES"]]
	for g in [[-1, "BOTH GROUNDS"], [0, "FIELD OF THE FALLEN"], [1, "VETERANS' GROUND"]]:
		var b := _cut_button(String(g[1]), 14, look, _reg_set.bind("ground", int(g[0])), acts)
		_reg_buttons["g%d" % int(g[0])] = b
		bar.add_child(b)
	bar.add_child(_cut("|", 14, look, false))
	for gv in [[0, "EVERYONE"], [1, "GRAVES ONLY"]]:
		var b2 := _cut_button(String(gv[1]), 14, look, _reg_set.bind("graves", int(gv[0])), acts)
		_reg_buttons["v%d" % int(gv[0])] = b2
		bar.add_child(b2)
	bar.add_child(_cut("|", 14, look, false))
	bar.add_child(_cut_button("CALENDAR", 14, look, _open_calendar, [["a", "OPEN THE CALENDAR"]]))
	_reg_search = LineEdit.new()
	_reg_search.placeholder_text = "Search a name"
	_reg_search.custom_minimum_size = Vector2(170.0 * k, 0)
	_reg_search.add_theme_font_override("font", _face("alegreya.ttf", 500))
	_reg_search.add_theme_font_size_override("font_size", int(15 * k))
	_reg_search.add_theme_color_override("font_color", look[6])
	_reg_search.add_theme_color_override("font_placeholder_color", Color(look[6].r, look[6].g, look[6].b, 0.45))
	var lsb := StyleBoxFlat.new()
	lsb.bg_color = Color(1, 1, 1, 0.18)
	lsb.border_color = Color(look[6].r, look[6].g, look[6].b, 0.5)
	lsb.set_border_width_all(1)
	lsb.set_corner_radius_all(int(4 * k))
	lsb.content_margin_left = 6.0 * k
	_reg_search.add_theme_stylebox_override("normal", lsb)
	_reg_search.add_theme_stylebox_override("focus", lsb)
	_reg_search.text_submitted.connect(func(t): _reg_set("name", t))
	bar.add_child(_reg_search)
	bar.add_child(_cut_button("FIND", 14, look, func(): _reg_set("name", _reg_search.text), [["a", "FIND"]]))
	bar.add_child(_cut_button("CLEAR", 14, look, _reg_clear, [["a", "CLEAR THE SEARCH AND DAY"]]))
	_reg_showing = _cut("", 15, look, false, _reg_width)
	col.add_child(_reg_showing)
	# the columns
	var head := _reg_row_box()
	var heads := ["", "NAME", "LEVEL AND CLASS", "FELL", "HOW", "RESTS"]
	for i in heads.size():
		var l := _cell(String(heads[i]), 12, look, _col_w(i), true)
		l.modulate.a = 0.75
		head.add_child(l)
	col.add_child(head)
	col.add_child(_rule_in(look, _reg_width))
	_reg_scroll = ScrollContainer.new()
	_reg_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_reg_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_reg_scroll.custom_minimum_size = Vector2(_reg_width, 100.0 * k)
	col.add_child(_reg_scroll)
	_reg_list = VBoxContainer.new()
	_reg_list.custom_minimum_size.x = _reg_width - 12.0 * k
	_reg_list.add_theme_constant_override("separation", 0)
	_reg_scroll.add_child(_reg_list)
	col.add_child(_rule_in(look, _reg_width))
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", int(26 * k))
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(foot)
	_reg_prev = _cut_button("<  NEWER", 15, look, func(): _reg_turn(-1), [["a", "NEWER"], ["lb", "LB / RB: PAGES"]])
	_reg_next = _cut_button("OLDER  >", 15, look, func(): _reg_turn(1), [["a", "OLDER"], ["lb", "LB / RB: PAGES"]])
	_reg_page = _cut("", 15, look, false)
	foot.add_child(_reg_prev)
	foot.add_child(_reg_page)
	foot.add_child(_reg_next)
	foot.add_child(_cut_button("CLOSE", 15, look, _close_registry, [["a", "CLOSE"], ["b", "CLOSE"]]))
	var hint := _cut("A  read their stone      LB / RB  turn the page      B  close", 12, look, false, _reg_width)
	hint.modulate.a = 0.7
	col.add_child(hint)
	_reg_marks()
	_modal(true, _reg)


func _rule_in(look: Array, w: float) -> Control:
	var r := ColorRect.new()
	r.custom_minimum_size = Vector2(w, maxf(1.0, 1.5 * _k()))
	r.color = Color(look[6].r, look[6].g, look[6].b, 0.45)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


const COLS := [0.035, 0.21, 0.19, 0.11, 0.25, 0.2]


func _col_w(i: int) -> float:
	return (_reg_width - 30.0 * _k()) * float(COLS[i])


func _reg_row_box() -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", int(4 * _k()))
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return h


## One column's words on a ledger line: printed (not cut), cut short with "..." when too long.
func _cell(text: String, px: float, look: Array, w: float, heading := false) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.custom_minimum_size = Vector2(w, 0)
	l.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	l.add_theme_font_override("font", _face("cinzel.ttf", 700) if heading else _face("alegreya.ttf", 500))
	l.add_theme_font_size_override("font_size", int(round(px * _k())))
	l.add_theme_color_override("font_color", look[6])
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


## The ground / graves buttons that are on, marked as picked.
func _reg_marks() -> void:
	for key in _reg_buttons:
		var on: bool = (String(key) == "g%d" % int(_reg_state.ground)) or (String(key) == "v%d" % int(_reg_state.graves))
		_mark_selected(_reg_buttons[key], on)
	var what: String = ["everyone", "graves only"][clampi(int(_reg_state.graves), 0, 1)]
	var ground: String = ["both grounds", "the Field of the Fallen", "the Veterans' Ground"][clampi(int(_reg_state.ground) + 1, 0, 2)]
	var day := String(_reg_state.day)
	var when := "every day" if day == "-" else ("on " + long_date(day) if day.length() == 10 else day)
	var nm := String(_reg_state.name)
	var named := (", named \"%s\"" % nm) if nm != "" else ""
	if _reg_showing:
		_reg_showing.text = "Showing %s in %s, %s%s  -  %d found" % [what, ground, when, named, int(_reg_state.get("found", 0))]


func _reg_set(key: String, value) -> void:
	_reg_state[key] = value
	_reg_ask(0)


func _reg_clear() -> void:
	_reg_state.name = ""
	_reg_state.day = "-"
	if _reg_search:
		_reg_search.text = ""
	_reg_ask(0)


func _reg_ask(page: int) -> void:
	var nm := String(_reg_state.name).strip_edges()
	Server.command(("/hc reg %d %d %s %d %s" % [int(_reg_state.ground), int(_reg_state.graves), String(_reg_state.day), page, nm]).strip_edges())


func _reg_turn(by: int) -> void:
	var p := int(_reg_state.page) + by
	if p >= 0 and p < int(_reg_state.pages):
		_reg_ask(p)


func _on_reglist(f: PackedStringArray) -> void:
	if f.size() < 9 or _reg == null or not is_instance_valid(_reg):
		return
	_reg_state.ground = int(f[1])
	_reg_state.graves = int(f[2])
	_reg_state.day = String(f[3])
	_reg_state.page = int(f[4])
	_reg_state.pages = int(f[5])
	_reg_state.found = int(f[6])
	_reg_state.name = String(f[7])
	var look := LOOK_PARCHMENT
	for c in _reg_list.get_children():
		c.queue_free()
	var first: Control = null
	var rows := String(f[8]).split(";", false)
	if rows.is_empty():
		_reg_list.add_child(_cut("No one is written here.", 16, look, false, _reg_width))
	for raw in rows:
		var e := entry(String(raw).split("~"))
		if e.is_empty():
			continue
		var b := _reg_row(e, look)
		_reg_list.add_child(b)
		if first == null:
			first = b
	_reg_page.text = "PAGE %d OF %d" % [int(_reg_state.page) + 1, maxi(1, int(_reg_state.pages))]
	_reg_prev.disabled = int(_reg_state.page) <= 0
	_reg_next.disabled = int(_reg_state.page) + 1 >= int(_reg_state.pages)
	_reg_prev.modulate.a = 0.35 if _reg_prev.disabled else 1.0
	_reg_next.modulate.a = 0.35 if _reg_next.disabled else 1.0
	_reg_scroll.scroll_vertical = 0
	_reg_marks()
	if first and (_cal == null or not is_instance_valid(_cal)) and (_stone == null or not is_instance_valid(_stone)):
		_pad_to(first)


## One of the fallen on a ledger line: a grave's mark if they earned one, name, level and class, the day they fell,
## how, and where they rest. A opens their stone.
func _reg_row(e: Dictionary, look: Array) -> Button:
	var k := _k()
	var b := CutButton.new()
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	_rim(b, look)
	b.custom_minimum_size = Vector2(_reg_width - 12.0 * k, 25.0 * k)
	var row := _reg_row_box()
	row.position = Vector2(6.0 * k, 0)
	row.size = Vector2(_reg_width - 24.0 * k, 25.0 * k)
	var grave := int(e.tier) > 0 and not bool(e.ossuary)
	var ic := TextureRect.new()
	ic.texture = grave_icon() if grave else null
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.custom_minimum_size = Vector2(_col_w(0), 20.0 * k)
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ic)
	var nm := ("+ " if e.player else "") + String(e.name) + (("  " + String(e.title)) if String(e.title) != "" else "")
	row.add_child(_cell(nm, 16, look, _col_w(1), true))
	row.add_child(_cell("%d %s %s" % [int(e.level), e.race, e["class"]], 15, look, _col_w(2)))
	var d := String(e.died).split(" ")[0].split("-")
	row.add_child(_cell("%d %s %s" % [int(d[2]), MONTH_SHORT[clampi(int(d[1]) - 1, 0, 11)], d[0]] if d.size() == 3 else String(e.died), 15, look, _col_w(3)))
	row.add_child(_cell(fate(String(e.cause)), 15, look, _col_w(4)))
	var rest := "the ossuary" if e.ossuary else ("the wall" if int(e.tier) <= 0 else
			"%s, %s" % [["", "Gravestone", "Monument", "Tomb", "Mausoleum"][clampi(int(e.tier), 0, 4)], e.where])
	row.add_child(_cell(rest, 15, look, _col_w(5)))
	b.add_child(row)
	var id := String(e.id)
	b.pressed.connect(func(): Server.command("/hc grave " + id))
	b.actions = [["a", "READ THEIR STONE"], ["lb", "LB / RB: PAGES"]]
	b.tooltip_text = story(e)
	return b


func _pad_back_to_registry() -> void:
	for c in _reg_list.get_children():
		if c is Button:
			_pad_to(c)
			return


func _close_registry() -> void:
	_close_calendar()
	if _reg and is_instance_valid(_reg):
		_modal(false, _reg)
		_reg.queue_free()
	_reg = null


# ---------------------------------------------------------------- the calendar

## A month of real days, each with how many fell (and how many of them have graves); a day picked shows its dead.
func _open_calendar() -> void:
	if _cal_month == "":
		var keys := (_reg_state.days as Dictionary).keys()
		keys.sort()
		var today := Time.get_date_string_from_system(true)
		_cal_month = (String(keys[-1]) if not keys.is_empty() else today).substr(0, 7)
	_build_calendar()


func _build_calendar() -> void:
	if _cal and is_instance_valid(_cal):
		_modal(false, _cal)
		_cal.queue_free()
	var v := _view()
	var k := _k()
	var look := LOOK_PARCHMENT
	_cal = Control.new()
	_cal.name = "Calendar"
	_cal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reg.add_child(_cal)
	var sh := _shade()
	sh.color.a = 0.35
	_cal.add_child(sh)
	var size := Vector2(minf(v.x * 0.62, v.y * 1.0), v.y * 0.78)
	var page := _plaque(_cal, size, look)
	(page.material as ShaderMaterial).set_shader_parameter("rivets", 0.0)
	page.position = (v - size) * 0.5
	var pad := 32.0 * k
	var w := size.x - pad * 2.0
	var col := VBoxContainer.new()
	col.position = Vector2(pad, pad * 0.7)
	col.size = Vector2(w, size.y - pad * 1.4)
	col.add_theme_constant_override("separation", int(6 * k))
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_child(col)
	var y := int(_cal_month.substr(0, 4))
	var m := int(_cal_month.substr(5, 2))
	var top := HBoxContainer.new()
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_theme_constant_override("separation", int(20 * k))
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(top)
	var acts := [["a", "PICK"], ["lb", "LB / RB: MONTHS"]]
	top.add_child(_cut_button("<", 22, look, func(): _cal_step(-1), acts))
	var month_total := 0
	for dkey in (_reg_state.days as Dictionary):
		if String(dkey).begins_with(_cal_month):
			month_total += int(_reg_state.days[dkey][0])
	top.add_child(_cut("%s %d  -  %d fell" % [String(MONTHS[m - 1]).to_upper(), y, month_total], 24, look, true, w * 0.6))
	top.add_child(_cut_button(">", 22, look, func(): _cal_step(1), acts))
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", int(4 * k))
	grid.add_theme_constant_override("v_separation", int(4 * k))
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(grid)
	var cw := (w - 6.0 * 4.0 * k) / 7.0
	var ch := (size.y - 200.0 * k) / 6.0
	for wd in ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]:
		var l := _cell(wd, 13, look, cw, true)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		grid.add_child(l)
	var first := Time.get_unix_time_from_datetime_dict({"year": y, "month": m, "day": 1, "hour": 12})
	var wday := int(Time.get_datetime_dict_from_unix_time(int(first)).weekday)   # 0 Sunday
	var lead := (wday + 6) % 7
	var mdays: int = [31, 29 if (y % 4 == 0 and (y % 100 != 0 or y % 400 == 0)) else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][m - 1]
	var busiest := 1
	for dkey in (_reg_state.days as Dictionary):
		if String(dkey).begins_with(_cal_month):
			busiest = maxi(busiest, int(_reg_state.days[dkey][0]))
	for i in lead:
		var blank := Control.new()
		blank.custom_minimum_size = Vector2(cw, ch)
		blank.mouse_filter = Control.MOUSE_FILTER_IGNORE
		grid.add_child(blank)
	var pick: Control = null
	for d in range(1, mdays + 1):
		var key := "%04d-%02d-%02d" % [y, m, d]
		var n: Array = _reg_state.days.get(key, [0, 0])
		var cell := _cut_button("", 14, look, _cal_pick.bind(key), [["a", "SHOW THIS DAY"], ["lb", "LB / RB: MONTHS"]])
		cell.custom_minimum_size = Vector2(cw, ch)
		grid.add_child(cell)
		var heat := ColorRect.new()
		heat.mouse_filter = Control.MOUSE_FILTER_IGNORE
		heat.set_anchors_preset(Control.PRESET_FULL_RECT)
		heat.color = Color(0.45, 0.12, 0.08, 0.08 + 0.4 * float(n[0]) / float(busiest)) if int(n[0]) > 0 else Color(0, 0, 0, 0.04)
		cell.add_child(heat)
		var num := _cell("%d" % d, 16, look, cw - 8.0 * k, true)
		num.position = Vector2(5.0 * k, 2.0 * k)
		cell.add_child(num)
		if int(n[0]) > 0:
			var cnt := _cell("%d fell" % int(n[0]), 14, look, cw - 8.0 * k)
			cnt.position = Vector2(5.0 * k, ch * 0.45)
			cell.add_child(cnt)
			if int(n[1]) > 0:
				var gi := TextureRect.new()
				gi.texture = grave_icon()
				gi.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				gi.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				gi.size = Vector2(14.0 * k, 16.0 * k)
				gi.position = Vector2(cw - 20.0 * k, 4.0 * k)
				gi.mouse_filter = Control.MOUSE_FILTER_IGNORE
				gi.tooltip_text = "%d with graves" % int(n[1])
				cell.add_child(gi)
			if pick == null:
				pick = cell
		else:
			cell.modulate.a = 0.55
		if key == String(_reg_state.day):
			_mark_selected(cell, true)
			pick = cell
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", int(26 * k))
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(foot)
	foot.add_child(_cut_button("EVERY DAY", 15, look, _cal_pick.bind("-"), [["a", "SHOW EVERY DAY"]]))
	foot.add_child(_cut_button("CLOSE", 15, look, _close_calendar, [["a", "CLOSE"], ["b", "CLOSE"]]))
	_modal(true, _cal)
	if pick:
		_pad_to(pick)


func _cal_step(by: int) -> void:
	var y := int(_cal_month.substr(0, 4))
	var m := int(_cal_month.substr(5, 2)) - 1 + by
	y += floori(float(m) / 12.0)
	m = posmod(m, 12) + 1
	_cal_month = "%04d-%02d" % [y, m]
	_build_calendar()


func _cal_pick(day: String) -> void:
	_close_calendar()
	_reg_set("day", day)


func _close_calendar() -> void:
	if _cal and is_instance_valid(_cal):
		_modal(false, _cal)
		_cal.queue_free()
	_cal = null


# ---------------------------------------------------------------- a grave marked on the map

## The one grave marked (owner 2026-12-01: "just one, and it automatically clears once you reach it ... after you log
## out"): {zone, x, z (zone metres), name}. MapWindow draws it (draw_grave_mark).
static var grave_mark := {}


func _check_mark() -> void:
	if grave_mark.is_empty():
		return
	var sc := get_tree().current_scene
	var p = sc.get("player") if sc else null
	var z = sc.get("zone") if sc else null
	if p == null or z == null or not (z.get("info") is Dictionary):
		return
	if int(z.info.get("id", -1)) != int(grave_mark.zone):
		return
	var at: Vector3 = (p as Node3D).global_position
	if Vector2(at.x, at.z).distance_to(Vector2(float(grave_mark.x), float(grave_mark.z))) < 6.0:
		_toast("You have found the grave of %s." % String(grave_mark.name))
		grave_mark = {}


static func draw_grave_mark(ci: CanvasItem, zone_id: int, frac: Callable, area: Vector2) -> void:
	if grave_mark.is_empty() or int(grave_mark.zone) != zone_id:
		return
	var f: Vector2 = frac.call(Vector2(float(grave_mark.x), float(grave_mark.z)) / 0.025)
	if f.x < 0.0 or f.y < 0.0 or f.x > 1.0 or f.y > 1.0:
		return
	var at := f * area
	var pts := PackedVector2Array()
	for i in 9:                                            # an arched stone, 7 wide 9 high
		var a := PI + PI * float(i) / 8.0
		pts.append(at + Vector2(cos(a) * 3.5, -5.0 + sin(a) * 3.5))
	pts.append(at + Vector2(3.5, 4.0))
	pts.append(at + Vector2(-3.5, 4.0))
	var outline := PackedVector2Array()
	for q in pts:
		outline.append(at + (q - at) * 1.35)
	ci.draw_colored_polygon(outline, Color(0.05, 0.04, 0.03))
	ci.draw_colored_polygon(pts, Color(0.86, 0.86, 0.82))
	ci.draw_line(at + Vector2(0, -6.5), at + Vector2(0, 1.5), Color(0.2, 0.2, 0.2), 1.0)
	ci.draw_line(at + Vector2(-2.0, -4.0), at + Vector2(2.0, -4.0), Color(0.2, 0.2, 0.2), 1.0)


var _toast_label: Label


func _toast(text: String) -> void:
	if _toast_label and is_instance_valid(_toast_label):
		_toast_label.queue_free()
	_toast_label = UiArt.label(text, 12, UiArt.GOLD_HI)
	_toast_label.size = Vector2(_view().x, 20)
	_toast_label.position = Vector2(0, _view().y * 0.16)
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.z_index = 10
	_root.add_child(_toast_label)
	var tw := _toast_label.create_tween()
	tw.tween_interval(3.5)
	tw.tween_property(_toast_label, "modulate:a", 0.0, 1.0)
	tw.tween_callback(_toast_label.queue_free)
