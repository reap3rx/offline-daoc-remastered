extends Control
## The quest compass (claude 2026-12-06; owner: "an Elder Scrolls style compass at the top, replacing the current DAoC
## compass. There, tracked quests would appear as like the mini map dots and rotate along the compass depending on if
## you're facing it or not, and be smaller and dimmer the farther away you are from it (to a maximum smallness and
## dimness) and then get bigger and more opaque the closer you are. Events could function similar, and when you're in the
## event area, it highlights the compass. Whatever quest/event you're pointing at will have the objective text printed
## under the compass. The compass can be bigger than what DAoC's compass is, make it bigger and more transparent").
## A strip showing the half circle in front of you: N E S W and the points between, your tracked quests' goals as their
## numbered pins (QuestPins), the zone's events as diamonds. Something behind you waits, faint, at the strip's end on the
## side you'd turn to. Lives in the "compass" window (game_ui), so the HUD places it, EDIT UI moves it, and the old key
## shows and hides it.

const W := 620.0
const BAR_H := 34.0
const FOV := 180.0                          # degrees across the strip
const NEAR_M := 25.0                        # nearer than this: full size, full strength
const FAR_M := 600.0                        # farther than this: the smallest and faintest
const POINT_DEG := 9.0                      # within this of straight ahead: "pointed at", its goal written under

var player: Node3D
var _glow := 0.0                            # inside an event: the strip's light (eases in and out)
var _f: Font


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(W, BAR_H + 40.0)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var inside := _inside_event() != {}
	_glow = move_toward(_glow, 1.0 if inside and UiArt.anim("compass_glow") else 0.0, delta * 2.5)
	queue_redraw()


## Where you're looking: 0 north, 90 east - the camera's way, not the character's (owner 2026-12-06: "I want it to
## follow the camera's look direction, not the character's facing direction. it becomes hard to follow when strafing,
## running backwards"). No camera: the character's yaw, as the old strip read it.
func _heading() -> float:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam:
		var fwd := -cam.global_transform.basis.z
		if Vector2(fwd.x, fwd.z).length() > 0.01:
			return fposmod(rad_to_deg(atan2(fwd.x, -fwd.z)), 360.0)
	var yaw: float = player.get("char_yaw") if player and player.get("char_yaw") != null else 0.0
	return fposmod(-rad_to_deg(yaw), 360.0)


func _me() -> Vector3:
	return player.global_position if player else Vector3.ZERO


static func _bearing(from: Vector3, to: Vector3) -> float:
	return fposmod(rad_to_deg(atan2(to.x - from.x, -(to.z - from.z))), 360.0)


func _rel(bearing: float) -> float:
	return wrapf(bearing - _heading(), -180.0, 180.0)


func _x_of(rel: float) -> float:
	return W * 0.5 + rel / FOV * W


func _zone() -> int:
	return Server.current_zone_id() if Server.active else int(get_meta("zone", -1))   # (a probe, offline, names it)


## The zone's events worth pointing at: [{title, line, at (metres), r, state}].
func _events() -> Array:
	var out := []
	var z := _zone()
	var tracker = preload("res://game/ui/event_tracker.gd")
	for e in tracker.in_zone(z):
		var st := String(e.get("state", "active"))
		if st in ["active", "next", "occupied", "dormant"]:
			var title := String(e.get("hint", "")) if st == "dormant" else String(e.get("title", ""))
			var line := "" if st == "dormant" else String(e.get("objective", ""))
			if st == "next":
				# the breather between stages (owner 2026-12-08: "for the catch your breath phase ... be on the compass
				# info part if you're in that event range"): what comes next and when, counting down here between updates
				var left := maxi(0, int(e.get("time_left", 0)) - int((Time.get_ticks_msec() - int(tracker.received_ms)) / 1000))
				line = "Catch your breath - next: %s in %d s" % [String(e.get("stage", "")), left]
			out.append({"title": title, "line": line, "at": Vector3(float(e.x), 0.0, float(e.y)), "r": float(e.get("r", 60.0)),
					"state": st, "near": bool(e.get("near", false))})
	return out


func _inside_event() -> Dictionary:
	var me := _me()
	for e in _events():
		if String(e.state) == "next" and bool(e.near):
			return e                                     # (resting: anywhere about it - the server's near, 100 m)
		if String(e.state) != "dormant" and Vector2(me.x - e.at.x, me.z - e.at.z).length() <= float(e.r):
			return e
	return {}


func _draw() -> void:
	if _f == null:
		_f = UiArt.font(true)
	var hd := _heading()
	var mid := W * 0.5
	# the strip: a solid band inside its border (owner 2026-12-06: "Make it a solid background contained in the border,
	# and the player can make the compass transparent if they like" - UI SETTINGS: COMPASS), warm-lit inside an event
	_backing()
	# the points of the compass and a tick every 15 degrees
	var names := {0: "N", 45: "NE", 90: "E", 135: "SE", 180: "S", 225: "SW", 270: "W", 315: "NW"}
	for deg in range(0, 360, 15):
		var rel := wrapf(float(deg) - hd, -180.0, 180.0)
		if absf(rel) > FOV * 0.5:
			continue
		var x := _x_of(rel)
		var fade := 1.0 - pow(absf(rel) / (FOV * 0.5), 2.0)
		if names.has(deg):
			var big := deg % 90 == 0
			var fs := 21 if big else 14
			var t: String = names[deg]
			var tw := _f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var col := Color(1.0, 0.86, 0.5, fade) if deg == 0 else Color(0.97, 0.94, 0.88, fade * (1.0 if big else 0.9))
			draw_string_outline(_f, Vector2(x - tw * 0.5, BAR_H * 0.5 + fs * 0.36), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0, 0, 0, 0.6 * fade))
			draw_string(_f, Vector2(x - tw * 0.5, BAR_H * 0.5 + fs * 0.36), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
		else:
			draw_line(Vector2(x, 10), Vector2(x, BAR_H - 10), Color(0.95, 0.92, 0.85, 0.6 * fade), 1.5)
	_frame()
	# straight ahead
	draw_colored_polygon(PackedVector2Array([Vector2(mid - 5, 0), Vector2(mid + 5, 0), Vector2(mid, 6)]), Color(1.0, 0.86, 0.5, 0.9))
	# the marks: events (diamonds), then your quests' goals (numbered pins) on top
	var me := _me()
	var pointed := {}
	var best := POINT_DEG
	for e in _events():
		var d := Vector2(e.at.x - me.x, e.at.z - me.z).length()
		var rel := _rel(_bearing(me, e.at))
		var here := d <= float(e.r) and String(e.state) != "dormant"
		var col := Color(1.0, 0.55, 0.1) if String(e.state) != "occupied" else Color(0.9, 0.12, 0.1)
		if String(e.state) == "dormant":
			col = Color(0.95, 0.85, 0.45)
		var diamond := func(at: Vector2, s: float, a: float) -> void:
			var r := 7.0 * s
			var pts := PackedVector2Array([at + Vector2(0, -r), at + Vector2(r, 0), at + Vector2(0, r), at + Vector2(-r, 0)])
			draw_colored_polygon(pts, Color(col.r, col.g, col.b, a))
			draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color(0.08, 0.04, 0.0, a), 1.5)
		_mark(rel, d, diamond, here)
		if not here and absf(rel) < best:
			best = absf(rel)
			pointed = {"title": String(e.title), "line": String(e.line), "d": d, "col": col, "n": 0}
	var pins = preload("res://game/quests/quest_pins.gd")
	var z := _zone()
	var pin_won := false
	var placed := []
	for pin in pins.numbered():
		var lp: Vector3 = pins.local(pin, z)
		if lp != Vector3.INF:
			placed.append([pin, lp, Vector2(lp.x - me.x, lp.z - me.z).length()])
	placed.sort_custom(func(x, y): return float(x[2]) > float(y[2]))     # far first: the near ones drawn on top
	for pl in placed:
		var pin: Dictionary = pl[0]
		var lp: Vector3 = pl[1]
		var d: float = pl[2]
		var rel := _rel(_bearing(me, lp))
		var n := int(pin.n)
		var here := float(pin.r) > 0.0 and d <= float(pin.r)
		var pin_at := func(at: Vector2, s: float, a: float) -> void:
			pins.draw_pin(self, at, n, s * 0.95, a)
		_mark(rel, d, pin_at, here)
		var score := absf(rel) + d / 400.0               # (in a tie, the nearer; a quest goal before an event)
		if absf(rel) < POINT_DEG and score < (best if pin_won else best + 2.0):
			pin_won = true
			best = score
			pointed = {"title": String(pin.title), "line": String(pin.goal), "d": d, "col": pins.colour(n), "n": n,
					"here": here}
	# under the strip: what you're pointing at; else the event you're in
	if pointed.is_empty():
		var ev := _inside_event()
		if not ev.is_empty():
			pointed = {"title": String(ev.title), "line": String(ev.line), "d": -1.0, "col": Color(1.0, 0.55, 0.1), "n": 0}
	if not pointed.is_empty():
		var head := String(pointed.title)
		if float(pointed.d) >= 0.0:
			head += "   " + ("here" if bool(pointed.get("here", false)) else "%d m" % int(round(float(pointed.d))))
		_text(head, BAR_H + 13.0, 13, pointed.col)
		if String(pointed.line) != "":
			_text(String(pointed.line), BAR_H + 29.0, 11, Color(0.95, 0.93, 0.88))


## The strip's border (owner 2026-12-06: "a nice border around the compass as well"): a long, pointed frame - a
## metal rule along its top and bottom, drawn in to a point at each end with a small finial, a crest over straight
## ahead - in the compass's UI style: gold on parchment, gold-inlaid dark iron on Classic Stone, a pale glass line on
## Simple. Lit warm inside an event.
func _frame() -> void:
	var st := String(preload("res://game/ui/ui_skin.gd").style_of("compass"))
	var metal := Color(0.86, 0.66, 0.3)
	var shade := Color(0.12, 0.07, 0.02, 0.85)
	var hi := Color(1.0, 0.9, 0.62)
	if st == "stone":
		metal = Color(0.55, 0.53, 0.5)
		shade = Color(0.05, 0.05, 0.05, 0.9)
		hi = Color(0.86, 0.68, 0.34)
	elif st == "simple":
		metal = Color(0.82, 0.86, 0.95, 0.55)
		shade = Color(0, 0, 0, 0.35)
		hi = Color(1, 1, 1, 0.45)
	if _glow > 0.0:
		metal = metal.lerp(Color(1.0, 0.62, 0.2), 0.5 * _glow)
	var mid := W * 0.5
	var cy := BAR_H * 0.5
	var tip := 14.0                                        # how far in the ends draw to their points
	var top := 2.0
	var bot := BAR_H - 2.0
	var outline := PackedVector2Array([Vector2(3, cy), Vector2(3 + tip, top), Vector2(W - 3 - tip, top),
			Vector2(W - 3, cy), Vector2(W - 3 - tip, bot), Vector2(3 + tip, bot), Vector2(3, cy)])
	draw_polyline(outline, shade, 4.0, true)
	draw_polyline(outline, metal, 1.8, true)
	# a thin inner rule, inset, for a moulded edge
	var inner := PackedVector2Array([Vector2(3 + tip, top + 3.5), Vector2(W - 3 - tip, top + 3.5)])
	draw_polyline(inner, Color(metal.r, metal.g, metal.b, metal.a * 0.35), 1.0, true)
	draw_polyline(PackedVector2Array([Vector2(3 + tip, bot - 3.5), Vector2(W - 3 - tip, bot - 3.5)]), Color(metal.r, metal.g, metal.b, metal.a * 0.35), 1.0, true)
	draw_line(Vector2(3 + tip + 2, top + 0.6), Vector2(W - 3 - tip - 2, top + 0.6), Color(hi.r, hi.g, hi.b, hi.a * 0.5), 1.0, true)
	# the finials: a small diamond on each point
	for x in [3.0, W - 3.0]:
		var d := PackedVector2Array([Vector2(x, cy - 5), Vector2(x + 4, cy), Vector2(x, cy + 5), Vector2(x - 4, cy)])
		draw_colored_polygon(d, metal)
		draw_polyline(PackedVector2Array([d[0], d[1], d[2], d[3], d[0]]), shade, 1.2, true)
	# the crest over straight ahead: a small raised cartouche the pointer hangs from
	var crest := PackedVector2Array([Vector2(mid - 22, top), Vector2(mid - 12, top - 2), Vector2(mid - 7, -1.5),
			Vector2(mid + 7, -1.5), Vector2(mid + 12, top - 2), Vector2(mid + 22, top)])
	draw_polyline(crest, shade, 4.0, true)
	draw_polyline(crest, metal, 1.8, true)
	# and a short one under it, below the strip
	draw_line(Vector2(mid - 10, bot + 1.5), Vector2(mid + 10, bot + 1.5), metal, 1.5, true)


## The band inside the border: the style's sheet colour - dark leather-brown on parchment, dark stone, smoked glass -
## shaded darker along its edges, as solid as UI SETTINGS: COMPASS has it.
func _backing() -> void:
	var st := String(preload("res://game/ui/ui_skin.gd").style_of("compass"))
	var a: float = load("res://game/ui/ui_opacity.gd").value("compass")
	var base := Color(0.16, 0.11, 0.07)
	if st == "stone":
		base = Color(0.17, 0.17, 0.18)
	elif st == "simple":
		base = Color(0.05, 0.06, 0.08)
		a *= 0.85
	var cy := BAR_H * 0.5
	var tip := 14.0
	var band := PackedVector2Array([Vector2(3, cy), Vector2(3 + tip, 2), Vector2(W - 3 - tip, 2), Vector2(W - 3, cy),
			Vector2(W - 3 - tip, BAR_H - 2), Vector2(3 + tip, BAR_H - 2)])
	draw_colored_polygon(band, Color(base, a))
	# a soft light along its middle and shade along its edges, so it reads as a rounded band
	draw_rect(Rect2(3 + tip, cy - 6, W - 6 - 2 * tip, 12), Color(1, 1, 1, 0.05 * a))
	draw_rect(Rect2(3 + tip, 2, W - 6 - 2 * tip, 4), Color(0, 0, 0, 0.25 * a))
	draw_rect(Rect2(3 + tip, BAR_H - 6, W - 6 - 2 * tip, 4), Color(0, 0, 0, 0.2 * a))
	if _glow > 0.0:
		draw_colored_polygon(band, Color(1.0, 0.55, 0.15, 0.16 * _glow))


## A mark at rel degrees, d metres off: big and bright near, small and faint far; behind you, faint at the strip's end
## on the side you'd turn to. Inside its ground (an area to search, an event you're in), it pulses.
func _mark(rel: float, d: float, drawer: Callable, here: bool) -> void:
	var t := clampf((d - NEAR_M) / (FAR_M - NEAR_M), 0.0, 1.0)
	var s := lerpf(1.25, 0.6, t)
	var a := lerpf(1.0, 0.45, t)
	var x := _x_of(rel)
	if absf(rel) > FOV * 0.5:
		x = W - 10.0 if rel > 0.0 else 10.0
		a *= 0.55
		s *= 0.85
	if here:
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 220.0)
		draw_circle(Vector2(x, BAR_H * 0.5), 13.0 * s, Color(1, 1, 1, 0.18 * pulse))
	drawer.call(Vector2(x, BAR_H * 0.5), s, a)


func _text(t: String, y: float, fs: int, col: Color) -> void:
	var s := UiArt.fit(_f, t, fs, W - 20.0)
	var tw := _f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var at := Vector2(W * 0.5 - tw * 0.5, y)
	draw_string_outline(_f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.75))
	draw_string(_f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
