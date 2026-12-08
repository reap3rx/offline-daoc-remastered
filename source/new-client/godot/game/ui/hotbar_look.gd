extends RefCounted
## How the hotbars look (claude 2026-12-06; owner: "The only thing we need to update on the modern parchment UI that is
## left is the keyboard hotbars. They need a modernization pass, including look and function" ... "make sure the
## functions and style also get wrapped up into the controller hotbar as well"). Shared by the keyboard bars
## (quickbar.gd) and the controller's diamonds (pad_bar.gd), so both match the UI style chosen for "hotbars" in UI
## SETTINGS: a sunken socket per slot, the key on its corner, the reuse timer as a clock sweep, a slot you can't use
## now greyed (not enough power) or reddened (out of range), and the style buttons' glow. (No class_name: preloaded.)

const SkinLib := preload("res://game/ui/ui_skin.gd")
const GOLD := Color(0.86, 0.68, 0.32)
const GOLD_HI := Color(1.0, 0.86, 0.5)


static func style() -> String:
	return SkinLib.style_of("hotbars")


## A slot's socket: sunk into the bar - dark well, a lip catching the light along its bottom, the style's rim.
static func socket(ci: CanvasItem, r: Rect2, st := "") -> void:
	if st == "":
		st = style()
	var well := Color(0.06, 0.05, 0.045, 0.92)
	var rim := GOLD.darkened(0.25)
	match st:
		"parchment":
			well = Color(0.16, 0.11, 0.07, 0.88)
			rim = Color(0.55, 0.38, 0.18)
		"stone":
			well = Color(0.07, 0.07, 0.075, 0.95)
			rim = Color(0.62, 0.5, 0.28)
		"simple":
			well = Color(0.02, 0.025, 0.035, 0.65)
			rim = Color(0.8, 0.85, 0.95, 0.45)
	ci.draw_rect(r.grow(2.0), Color(0, 0, 0, 0.35))
	ci.draw_rect(r, well)
	ci.draw_rect(Rect2(r.position, Vector2(r.size.x, 2.0)), Color(0, 0, 0, 0.5))          # the shadow under its top lip
	ci.draw_rect(Rect2(r.position + Vector2(0, r.size.y - 1.0), Vector2(r.size.x, 1.0)), Color(1, 1, 1, 0.12))
	ci.draw_rect(r.grow(1.0), rim, false, 1.0)


## A sheet in the hotbars' style (the parchment, the carved stone, the glass) sized to fill `size` - for a shape cut
## from it (the controller's cross and tags: pad_bar.gd).
static func sheet(size: Vector2, st := "") -> ColorRect:
	if st == "":
		st = style()
	var r: ColorRect = load("res://game/ui/parchment_skin.gd").paper(size) if st == "parchment" else SkinLib.sheet(st, size)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if r.material is ShaderMaterial:
		(r.material as ShaderMaterial).set_shader_parameter("fade", load("res://game/ui/ui_opacity.gd").value("hotbars"))
		if st == "parchment":
			(r.material as ShaderMaterial).set_shader_parameter("edge", 0.0)
	return r


## The rule round a shape cut from that sheet, and the writing colour on it.
static func edge_colour(st := "") -> Color:
	if st == "":
		st = style()
	match st:
		"parchment": return Color(0.42, 0.26, 0.12)
		"stone": return Color(0.66, 0.53, 0.3)
	return Color(0.82, 0.87, 0.96, 0.5)


static func ink(st := "", lit := false) -> Color:
	if st == "":
		st = style()
	if st == "parchment":
		return Color(0.55, 0.12, 0.06) if lit else Color(0.3, 0.15, 0.08)
	return GOLD_HI if lit else Color(0.95, 0.91, 0.82)


## The combat-style buttons you put on a bar (owner 2026-12-06: "would they work better as 'abilities' that you can
## just put on your hotbar? ... the buttons you drag to have a default icon ... that have kind of like that greenish
## background"): position, reactive, chain and "auto" (STYLE: whichever a press would fire). Each its own picture
## (art/ac_<kind>.png, hud/acicons/make.py), the style it would use drawn over it while it's lit, in its kind's colour.
const AC_KINDS := {"position": ["POSITION STYLE", Color(0.45, 0.85, 1.0)], "reactive": ["REACTIVE STYLE", Color(1.0, 0.8, 0.3)],
		"chain": ["CHAIN STYLE", Color(0.8, 0.55, 1.0)], "auto": ["STYLE (WHICHEVER IS LIT)", Color(1.0, 0.5, 0.3)]}


static func ac_entry(kind: String) -> Dictionary:
	return {"kind": "acstyle", "id": "acstyle:" + kind, "icon": -1, "border": -1, "name": String(AC_KINDS[kind][0]),
			"art": "ac_" + kind}


## The group's orders as hotbar buttons (owner 2026-12-06: "We need ones for group orders ... the Group Orders Wheel (You
## drag it onto your hotbar, and then you hold that button to get the entire wheel. When you let go it goes away like
## normal) ... all of the individual components of the group orders in it as draggable buttons"; purple pictures - "a
## different color, like purple"). The same orders as the wheel's (pad_bar.gd ORDERS).
const ORDER_KINDS := [["pull", "PULL", "/pull"], ["follow", "FOLLOW", "/order follow"], ["column", "COLUMN", "/order formation column"],
		["line", "LINE", "/order formation line"], ["spread", "SPREAD OUT", "/order formation spread"],
		["wait", "WAIT", "/order wait"], ["rest", "REST", "/order rest"], ["camp", "CAMP", "/order camp"],
		["buff", "BUFF", "/order buff"], ["grind", "GRIND", "/order grind"], ["run", "RUN!", "/order run"]]


static func order_entry(k: String) -> Dictionary:
	for o in ORDER_KINDS:
		if String(o[0]) == k:
			return {"kind": "order", "id": "order:" + k, "icon": -1, "border": -1, "name": "ORDER: " + String(o[1]),
					"art": "order_" + k}
	return {}


static func order_command(id: String) -> String:
	for o in ORDER_KINDS:
		if "order:" + String(o[0]) == id:
			return String(o[2])
	return ""


static func wheel_entry() -> Dictionary:
	return {"kind": "orderwheel", "id": "orderwheel", "icon": -1, "border": -1, "name": "GROUP ORDERS WHEEL",
			"art": "order_wheel"}


## A small plate in a UI style (the spell charge's - game_ui.gd ChannelBar): parchment, carved stone with a gold inlay
## and a rivet each end, or dark glass; `a` how solid.
static func plate(ci: CanvasItem, r: Rect2, st: String, a: float) -> void:
	match st:
		"parchment":
			ci.draw_rect(r, Color(0.86, 0.77, 0.58, 0.94 * a))
			ci.draw_rect(Rect2(r.position, Vector2(r.size.x, 2)), Color(1.0, 0.95, 0.8, 0.5 * a))
			ci.draw_rect(Rect2(r.position + Vector2(0, r.size.y - 2), Vector2(r.size.x, 2)), Color(0.45, 0.3, 0.15, 0.4 * a))
			ci.draw_rect(r, Color(0.42, 0.27, 0.12, 0.9 * a), false, 1.5)
			ci.draw_rect(r.grow(-3.0), Color(0.55, 0.38, 0.18, 0.45 * a), false, 1.0)
		"stone":
			ci.draw_rect(r, Color(0.15, 0.15, 0.16, 0.95 * a))
			ci.draw_rect(Rect2(r.position, Vector2(r.size.x, 2)), Color(1, 1, 1, 0.14 * a))
			ci.draw_rect(Rect2(r.position + Vector2(0, r.size.y - 2), Vector2(r.size.x, 2)), Color(0, 0, 0, 0.5 * a))
			ci.draw_rect(r.grow(-3.0), Color(0.78, 0.62, 0.3, 0.55 * a), false, 1.0)
			ci.draw_rect(r, Color(0.04, 0.04, 0.04, 0.95 * a), false, 1.5)
			for x in [r.position.x + 7.0, r.end.x - 7.0]:
				ci.draw_circle(Vector2(x, r.get_center().y), 2.2, Color(0.78, 0.62, 0.3, 0.9 * a))
		_:
			ci.draw_rect(r, Color(0.02, 0.025, 0.035, 0.62 * a))
			ci.draw_rect(Rect2(r.position, Vector2(r.size.x, 1)), Color(1, 1, 1, 0.18 * a))
			ci.draw_rect(r, Color(0.8, 0.85, 0.95, 0.4 * a), false, 1.0)


## An order's picture by its command (the orders wheel draws them): "" for a command that isn't an order.
static func order_art(cmd: String) -> String:
	for o in ORDER_KINDS:
		if String(o[2]) == cmd:
			return "order_" + String(o[0])
	return ""


## The kinds of our own buttons (no server skill behind them): used here, dropped on any bar.
const OWN_KINDS := ["acstyle", "order", "orderwheel"]


static var _art := {}


## A picture of our own in game/ui/art (loaded from the file, as the emblems are).
static func art(name: String) -> Texture2D:
	if name == "":
		return null
	if not _art.has(name):
		var img := Image.load_from_file(ProjectSettings.globalize_path("res://game/ui/art/%s.png" % name))
		_art[name] = ImageTexture.create_from_image(img) if img else null
	return _art[name]


## The key a slot answers to, small in its top-left corner ("1", "S2" for Shift+2, "C3", "A4", "M4" a mouse button).
static func key_text(k: String) -> String:
	if k == "":
		return ""
	var out := k.to_upper()
	for pair in [["SHIFT+", "S"], ["CTRL+", "C"], ["ALT+", "A"], ["MOUSE ", "M"], ["NUMPAD ", "N"], ["KP ", "N"]]:
		out = out.replace(String(pair[0]), String(pair[1]))
	return out.substr(0, 4)


static func key_label(ci: CanvasItem, r: Rect2, k: String) -> void:
	var t := key_text(k)
	if t == "":
		return
	var f := UiArt.font(true)
	var at := r.position + Vector2(2, 9)
	ci.draw_string_outline(f, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, 3, Color(0, 0, 0, 0.9))
	ci.draw_string(f, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(1.0, 0.95, 0.85))


## The reuse timer: the slot darkened by a sweep like a clock's hand going round (frac = how much of it is left), the
## seconds in the middle, a bright line on the hand.
static func cooldown(ci: CanvasItem, r: Rect2, frac: float, secs: float) -> void:
	if frac <= 0.0:
		return
	var c := r.get_center()
	var rad := r.size.length() * 0.5 + 1.0
	var sweep := TAU * clampf(frac, 0.0, 1.0)
	var start := -PI * 0.5 + TAU - sweep          # (the hand goes round clockwise; dark from it on round to twelve)
	# the wedge still to run, cut to the slot's square (Geometry2D: no clamped, doubled-up corner points)
	var wedge := PackedVector2Array([c])
	var n := 32
	for i in n + 1:
		var a := start + sweep * float(i) / n
		wedge.append(c + Vector2(cos(a), sin(a)) * rad * 1.5)
	var box := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	if frac >= 0.999:
		ci.draw_rect(r, Color(0, 0, 0, 0.7))
	else:
		for poly in Geometry2D.intersect_polygons(wedge, box):
			if (poly as PackedVector2Array).size() >= 3:
				ci.draw_colored_polygon(poly, Color(0, 0, 0, 0.7))
	var hand := c + Vector2(cos(start), sin(start)) * rad
	ci.draw_line(c, Vector2(clampf(hand.x, r.position.x, r.end.x), clampf(hand.y, r.position.y, r.end.y)), Color(1, 0.9, 0.6, 0.6), 1.0)
	var t := "%d" % ceili(secs) if secs < 60.0 else "%dm" % ceili(secs / 60.0)
	var f := UiArt.font(true)
	var fs := 14 if secs < 10.0 else 12
	var w := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var at := c + Vector2(-w * 0.5, fs * 0.38)
	ci.draw_string_outline(f, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0, 0, 0, 0.95))
	ci.draw_string(f, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.96, 0.82))


## A slot you can't use right now: greyed for want of power, a red wash when your target is out of its reach.
static func unusable(ci: CanvasItem, r: Rect2, why: String) -> void:
	if why == "power":
		ci.draw_rect(r, Color(0.05, 0.08, 0.25, 0.55))
	elif why == "range":
		ci.draw_rect(r, Color(0.55, 0.04, 0.03, 0.45))


## A lit border that breathes - a style ready to go (gold), a slot just used (a flash that fades).
static func glow(ci: CanvasItem, r: Rect2, col: Color, strength := 1.0) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	var b := (0.7 + 0.3 * sin(t * 5.0)) * strength
	for i in 4:
		var g := 1.0 + i * 1.6
		ci.draw_rect(r.grow(g), Color(col.r, col.g, col.b, 0.32 * b / (1.0 + i)), false, 1.6)
	ci.draw_rect(r.grow(0.5), Color(col.r, col.g, col.b, 0.95 * b), false, 1.5)


## The flash when a slot's skill goes (owner 2026-12-06: "When you use a style, or successfully cast a spell on your
## bar, a nice animation would be it like flashing bigger quickly and then fading out quickly"): over POP_MS the icon
## leaps out to half again its size and fades, a white flash on the slot itself, a bright ring going out with it.
const POP_MS := 280.0


static func pop(ci: CanvasItem, r: Rect2, tex: Texture2D, since_ms: float, col := Color(1.0, 0.92, 0.65), key := "hotbar_flash") -> void:
	if since_ms < 0.0 or since_ms >= POP_MS or not UiArt.anim(key):
		return
	var t := since_ms / POP_MS
	var e := 1.0 - pow(1.0 - t, 3.0)                   # (fast out, slowing)
	var g := r.grow(r.size.x * 0.5 * e)
	if t < 0.35:
		ci.draw_rect(r, Color(1, 1, 1, 0.55 * (1.0 - t / 0.35)))
	if tex:
		ci.draw_texture_rect(tex, g, false, Color(1, 1, 1, 0.85 * (1.0 - t) * (1.0 - t)))
	ci.draw_rect(g, Color(col.r, col.g, col.b, 0.9 * (1.0 - t)), false, 2.0)


## What a quickbar entry needs and whether you have it now: "" (fine), "power" or "range".
static func why_not(e: Dictionary) -> String:
	if e.is_empty() or not Server.active:
		return ""
	var id := String(e.get("id", ""))
	if not id.begins_with("srv:spell:"):
		return ""
	var f := id.split(":")
	if f.size() < 4:
		return ""
	var s: Dictionary = Server._spell_of(int(f[2]), int(f[3]))
	if s.is_empty():
		return ""
	var cost := int(s.get("power", s.get("cost", 0)))
	if cost > 0 and PlayerData.power_pts < cost and PlayerData.max_power > 0:
		return "power"
	var tgt := String(s.get("target", ""))
	if tgt in ["Self", "Group", "Pet"] or int(s.get("range", 0)) <= 0:
		return ""
	var v = Server.viewer()
	if v == null or v.player == null or v.get("npcs") == null or v.npcs.target == null or not is_instance_valid(v.npcs.target):
		return ""
	var reach := float(s.get("range", 0)) * 0.025
	if v.player.global_position.distance_to(v.npcs.target.global_position) > reach + 1.0:
		return "range"
	return ""
