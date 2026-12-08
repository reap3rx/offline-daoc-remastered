extends Control
## Dynamic events (owner 2026-11-01: GW2-style events in every zone). The server (scripts/dynamicevents) sends the
## events of your zone every two seconds as a "#EV|" system line: a JSON list of
##   {id, title, stage, kind, objective, line, progress 0..1, time_left s, x, y (zone metres), r (m), zone, levels,
##    near, state: active | next (resting before the next stage) | occupied (a failed event's monsters hold the land
##    until driven out: an "occupy" stage, no time limit) | dormant
##    (a disturbance: hint, waiting for someone to come near) | giver (giver: an NPC who'd lead you) | success | fail}.
## The tracker (top right) shows the events you are at - title, stage, objective, a progress bar and the time left -
## and below them one line for each other event in the zone with its distance and direction; a finished one shows its
## outcome for a few seconds. The map draws them all (MapWindow).
## On parchment and laid out in sections (owner 2026-12-04: "pull the event tracker, quest tracker ... into it [the
## parchment UI] ... making the two trackers easier to read and more organized"): THE ZONE (its rating, rates and
## standing), EVENTS HERE (each in full - its stage, its objective on as many lines as it needs, the bar and the time),
## then ELSEWHERE IN THE ZONE (the nearest five, by distance). One layout pass measures and draws, so the height the
## quest log is placed by is the height drawn.

static var events: Array = []
static var received_ms := 0
## The zone panel over the events (owner 2026-11-20: "The UI would have to have the Zone information (above the Events)
## Where it told you your XP rate at all times and what zone category it was"): the server's "#ZXP|" line every 30 s and
## on a zone change (ZoneRates.cs) - {name, rating, rate, explore, next (minutes to the next drop, -1 none)}.
static var zone_info := {}
static var zone_ms := -1000000
const ZONE_H := 44.0
const RATING_COLOR := {"Peaceful": Color(0.55, 0.9, 0.5), "Wild": Color(0.95, 0.85, 0.4),
		"Dangerous": Color(0.98, 0.6, 0.25), "Deadly": Color(0.95, 0.32, 0.28),
		"Elite": Color(0.78, 0.45, 0.98)}   # (Elite, 2026-11-23: past Deadly - the purple)


static func receive_zone(text: String) -> void:
	var f := text.split("|")
	if f.size() < 5:
		return
	zone_info = {"name": f[0], "rating": f[1], "rate": float(f[2]), "explore": float(f[3]), "next": int(f[4])}
	zone_ms = Time.get_ticks_msec()


## Your standing with the zone's two factions (owner 2026-11-22: reputation "can even be its own 'xp' bar in the Zone
## window"): the server's "#REP|{zone, factions:[{name, rank, points, lo, hi, title}], realm, title}"
## (ReputationService.Push), two thin bars under the rate line - its rank in its colour, how far to the next.
static var rep_info := {}
const REP_ROW := 17.0
const RANK_COLOR := {"Unknown": Color(0.6, 0.57, 0.52), "Familiar": Color(0.93, 0.89, 0.78), "Trusted": Color(0.55, 0.85, 1.0),
		"Honoured": Color(0.6, 1.0, 0.55), "Legend": Color(1.0, 0.85, 0.45)}


static func receive_rep(text: String) -> void:
	var d = JSON.parse_string(text)
	rep_info = d if d is Dictionary else {}


static func _rep_rows() -> Array:
	var f = rep_info.get("factions")
	return f if f is Array else []


## The zone's siege (ZoneSiege.cs, owner 2026-11-22: Dergan Island): "#SIEGE|{name, state, resolve, enemy, line}" every
## few seconds while you're in its zone - a row with its name and the resolve bar (or HELD), and a line under it.
static var siege_info := {}
static var siege_ms := 0


static func receive_siege(text: String) -> void:
	var d = JSON.parse_string(text)
	siege_info = d if d is Dictionary else {}
	siege_ms = Time.get_ticks_msec()


static func _siege_shown() -> bool:
	return not siege_info.is_empty() and Time.get_ticks_msec() - siege_ms < 15000


static func zone_h() -> float:
	return ZONE_H + REP_ROW * _rep_rows().size() + (REP_ROW * 2.0 if _siege_shown() else 0.0)


static func _zone_shown() -> bool:
	return not zone_info.is_empty() and Time.get_ticks_msec() - zone_ms < 95000

const W := 236.0
const GOLD := Color(1.0, 0.82, 0.35)
const CREAM := Color(0.95, 0.92, 0.82)
const DIM := Color(0.75, 0.72, 0.64)
const BAR := Color(0.95, 0.55, 0.12)
const WIN := Color(0.45, 0.95, 0.4)
const LOSE := Color(0.95, 0.35, 0.3)
const HINT := Color(0.95, 0.85, 0.45)                 # a disturbance, waiting for someone to come near
const GIVER := Color(0.35, 0.85, 1.0)                 # someone who'd lead you, if you ask

var player: Node3D
var current_zone := -1


static func receive(text: String) -> void:
	var parsed = JSON.parse_string(text)
	events = parsed if parsed is Array else []
	received_ms = Time.get_ticks_msec()


## The events to draw on a zone's map.
static func in_zone(zone_id: int) -> Array:
	if Time.get_ticks_msec() - received_ms > 8000:
		return []                                       # (the server stopped telling: nothing is running)
	return events.filter(func(e): return int(e.get("zone", -1)) == zone_id and e.has("x"))


## The names of the NPCs who'd lead you into an event now (QuestMarkers rings them).
static func givers() -> Array:
	if Time.get_ticks_msec() - received_ms > 8000:
		return []
	return events.filter(func(e): return String(e.get("state", "")) == "giver").map(func(e): return String(e.get("giver", "")))


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	# its text size (Options > Interface > TEXT AND FONTS: "events"): the tracker drawn bigger as a whole, from its
	# top right corner, so its lines keep their places
	var k := UiArt.text_scale("events")
	if not is_equal_approx(scale.x, k):
		scale = Vector2(k, k)
	pivot_offset = Vector2(W, 0.0)
	if Engine.get_process_frames() % 6 == 0:
		var h := _lay(false)                             # (measured here, not while drawing: the sheet is sized to it)
		_height = h
		if h > 0.0 and size != Vector2(W, h):
			size = Vector2(W, h)
		visible_sheet(h > 0.0)
		queue_redraw()


static func _num(v: float) -> String:
	var s := "%.2f" % v
	while s.ends_with("0"):
		s = s.substr(0, s.length() - 1)
	return s.trim_suffix(".")


func _player_m() -> Vector2:
	if player == null:
		return Vector2.INF
	return Vector2(player.global_position.x, player.global_position.z)   # the current zone sits at the scene origin


static func _dir(v: Vector2) -> String:
	var deg := fposmod(rad_to_deg(atan2(v.x, -v.y)), 360.0)               # north up, clockwise
	return ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][int(round(deg / 45.0)) % 8]


## The height the tracker draws now (the modern HUD's quest log sits under it).
func content_height() -> float:
	return _height * scale.y


var _height := 0.0
var _dressed := false


func _draw() -> void:
	var t_draw := Time.get_ticks_usec()
	_draw_timed()
	Perf.note("drawing: event_tracker", t_draw)


func _draw_timed() -> void:
	if _height > 0.0:
		_lay(true)


## The parchment under it, only while there is something to show.
func visible_sheet(on: bool) -> void:
	if on and not _dressed:
		_dressed = true
		PSkin.dress_panel(self, "events")
	var r := get_node_or_null("Paper") as CanvasItem
	if r:
		r.visible = on


const PAD := 9.0
const PSkin := preload("res://game/ui/parchment_skin.gd")
const INK := Color(0.30, 0.15, 0.08)
const INK_SOFT := Color(0.42, 0.28, 0.16)
const RUBRIC := Color(0.55, 0.12, 0.06)
const AMBER := Color(0.72, 0.40, 0.06)
const GREEN_INK := Color(0.18, 0.42, 0.12)
const RED_INK := Color(0.62, 0.12, 0.08)
const BLUE_INK := Color(0.10, 0.30, 0.50)
const MAX_FAR := 5


## One pass over the tracker: measures it (drawing false) or draws it; the height either way.
func _lay(drawing: bool) -> float:
	# bold throughout, and each part ruled off from the next (owner 2026-12-04: "Bolder text, better spacing.
	# Divisions between Title and XP, reputation, zone event, nearby events, then elsewhere events")
	var font := UiArt.font(true, "events")
	var thin := font
	var y := 0.0
	var any := false
	if _zone_shown():
		any = true
		y = _lay_zone(font, thin, drawing, PAD)
	var live := Time.get_ticks_msec() - received_ms <= 8000 and not events.is_empty()
	if not live:
		return y + PAD if any else 0.0
	var me := _player_m()
	var near: Array = []
	var far: Array = []
	for e in events:
		var st := String(e.get("state", "active"))
		if st in ["success", "fail"] or (st in ["active", "next", "occupied"] and bool(e.get("near", false))):
			near.append(e)
		else:
			far.append(e)
	if near.is_empty() and far.is_empty():
		return y + PAD if any else 0.0
	if any:
		y += 5.0
		if drawing:
			_rule(y, 0.55)
		y += 8.0
	else:
		y = PAD
	if not near.is_empty():
		y = _heading(font, "EVENTS HERE", y, drawing)
		for k in near.size():
			if k > 0:
				if drawing:
					_rule(y - 4.0, 0.2)
				y += 3.0
			y = _lay_event(font, thin, near[k], y, drawing) + 8.0
	if not far.is_empty():
		if not near.is_empty():
			if drawing:
				_rule(y - 2.0, 0.55)
			y += 7.0
		y = _heading(font, "ELSEWHERE IN THE ZONE", y, drawing)
		var rows: Array = []
		for e in far:
			var dist := INF
			if me != Vector2.INF and int(e.get("zone", -1)) == current_zone and e.has("x"):
				dist = (Vector2(float(e.x), float(e.y)) - me).length()
			rows.append([dist, e])
		rows.sort_custom(func(p, q): return p[0] < q[0])
		for i in mini(rows.size(), MAX_FAR):
			var e: Dictionary = rows[i][1]
			var st := String(e.get("state", "active"))
			var where := ""
			if rows[i][0] != INF:
				var d := Vector2(float(e.x), float(e.y)) - me
				where = "%d m %s" % [int(d.length()), _dir(d)]
			# a running one by its title; a disturbance by what you'd notice; a giver by who is asking
			var line := String(e.get("hint", "")) if st in ["dormant", "giver"] else String(e.get("title", ""))
			var col := AMBER if st == "dormant" else (BLUE_INK if st == "giver" else (RED_INK if st == "occupied" else INK))
			if drawing:
				var ww := thin.get_string_size(where, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
				_ink(thin, Vector2(PAD + 4, y + 11), "- " + _fit(thin, line, 10, W - 2 * PAD - 14 - ww), 10, col)
				_ink(thin, Vector2(W - PAD - ww, y + 11), where, 9, INK_SOFT)
			y += 16.0
		if rows.size() > MAX_FAR:
			if drawing:
				_ink(thin, Vector2(PAD + 4, y + 10), "and %d more on the map" % (rows.size() - MAX_FAR), 8, INK_SOFT)
			y += 13.0
	return y + PAD - 4.0


func _heading(font: Font, t: String, y: float, drawing: bool) -> float:
	if drawing:
		_ink(font, Vector2(PAD, y + 9), t, 9, INK_SOFT)
	return y + 16.0


func _rule(y: float, strength := 0.35) -> void:
	draw_line(Vector2(PAD, y), Vector2(W - PAD, y), PSkin.adapt(self, Color(INK, strength)), 1.0)


## The zone: its name and danger rating, what its monsters pay you now (experience and coin) and when that next
## drops, your standing with its factions and its siege.
func _lay_zone(font: Font, thin: Font, drawing: bool, y: float) -> float:
	var z := zone_info
	if drawing:
		_ink(font, Vector2(PAD, y + 12), _fit(font, String(z.name).to_upper(), 12, W - 2 * PAD - 70), 12, RUBRIC)
		var rating := String(z.rating).to_upper()
		var rc: Color = PSkin.pen(self, RATING_COLOR.get(String(z.rating), CREAM))
		_ink(font, Vector2(W - PAD - font.get_string_size(rating, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x, y + 12), rating, 9, rc)
	y += 19.0
	if drawing:
		_rule(y, 0.3)
	y += 5.0
	var rate := float(z.rate)
	var nxt := int(z.next)
	var line := "XP and coin x%s" % _num(rate)
	line += ("  -  drops in %d min" % maxi(1, nxt)) if nxt >= 0 else "  -  well explored today"
	if drawing:
		_ink(thin, Vector2(PAD, y + 10), _fit(thin, line, 10, W - 2 * PAD), 10, GREEN_INK if rate >= 1.2 else (INK if rate >= 1.0 else RED_INK))
	y += 16.0
	if not _rep_rows().is_empty():
		if drawing:
			_rule(y + 1.0, 0.3)
		y += 6.0
	for f in _rep_rows():
		var rank := String(f.get("rank", "Unknown"))
		var bw := 64.0
		if drawing:
			var rc2: Color = PSkin.pen(self, RANK_COLOR.get(rank, CREAM))
			_ink(thin, Vector2(PAD, y + 10), _fit(thin, "%s  -  %s" % [String(f.get("name", "")), rank], 10, W - 2 * PAD - bw - 8), 10, rc2)
			var lo := float(f.get("lo", 0))
			var hi := float(f.get("hi", 0))
			var frac := 1.0 if hi <= lo else clampf((float(f.get("points", 0)) - lo) / (hi - lo), 0.0, 1.0)
			_bar(Rect2(W - PAD - bw, y + 4, bw, 6), frac, rc2)
		y += REP_ROW
	if _siege_shown():
		if drawing:
			_rule(y + 1.0, 0.3)
		y += 6.0
		var st := String(siege_info.get("state", ""))
		var held := st == "held"
		var bw2 := 64.0
		if drawing:
			var sc: Color = GREEN_INK if held else (RUBRIC if st in ["open", "assault"] else INK)
			_ink(font, Vector2(PAD, y + 10), _fit(font, String(siege_info.get("name", "")).to_upper(), 9, W - 2 * PAD - bw2 - 8), 9, sc)
			if held:
				_ink(font, Vector2(W - PAD - font.get_string_size("HELD", HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x, y + 10), "HELD", 9, GREEN_INK)
			else:
				var bar2 := Rect2(W - PAD - bw2, y + 4, bw2, 6)
				_bar(bar2, clampf(float(siege_info.get("resolve", 0)) / 100.0, 0.0, 1.0), AMBER)
				var en := clampf(float(siege_info.get("enemy", 0)) / 100.0, 0.0, 1.0)
				if en > 0.0:                                 # the enemy's strength: a red sliver under it
					draw_rect(Rect2(bar2.position + Vector2(0, bar2.size.y + 1), Vector2(bar2.size.x * en, 2)), RED_INK)
		y += REP_ROW
		var sline := String(siege_info.get("line", ""))
		for l in UiArt.wrap(thin, sline, 10, W - 2 * PAD, 3):
			if drawing:
				_ink(thin, Vector2(PAD, y + 10), String(l), 10, RED_INK if sline.begins_with("Under attack") else INK_SOFT)
			y += 14.0
	return y


## One event you are at: its title (and levels), the stage, its objective in full, the bar and the time left - or how
## it ended.
func _lay_event(font: Font, thin: Font, e: Dictionary, y: float, drawing: bool) -> float:
	var st := String(e.get("state", "active"))
	var lv: Array = e.get("levels", [])
	var tag := "%d-%d" % [int(lv[0]), int(lv[1])] if lv.size() == 2 else ""
	if drawing:
		var tw := thin.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		_ink(font, Vector2(PAD, y + 12), _fit(font, String(e.get("title", "")), 12, W - 2 * PAD - tw - 6), 12, RED_INK if st == "occupied" else RUBRIC)
		if tag != "":
			_ink(thin, Vector2(W - PAD - tw, y + 12), tag, 9, INK_SOFT)
	y += 18.0
	if st in ["success", "fail"]:
		if drawing:
			_ink(font, Vector2(PAD, y + 10), "Event complete" if st == "success" else "Event failed", 10, GREEN_INK if st == "success" else RED_INK)
		return y + 14.0
	var stage := String(e.get("stage", ""))
	if st == "next":
		stage = "Next: " + stage
	if stage != "":
		if drawing:
			_ink(font, Vector2(PAD, y + 10), _fit(font, stage, 10, W - 2 * PAD), 10, INK)
		y += 14.0
	for l in UiArt.wrap(thin, String(e.get("objective", "")), 10, W - 2 * PAD - 6, 5):
		if drawing:
			_ink(thin, Vector2(PAD + 6, y + 10), String(l), 10, INK_SOFT)
		y += 13.0
	y += 2.0
	var t := int(e.get("time_left", 0))
	var clock := "OCCUPIED" if st == "occupied" else "%d:%02d" % [t / 60, t % 60]
	if st != "next":
		if drawing:
			_bar(Rect2(PAD, y + 4, W - 2 * PAD, 8), clampf(float(e.get("progress", 0.0)), 0.0, 1.0), RED_INK if st == "occupied" else AMBER)
		y += 14.0
	if drawing:
		var cw := font.get_string_size(clock, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		_ink(thin, Vector2(PAD, y + 10), _fit(thin, String(e.get("line", "")), 10, W - 2 * PAD - cw - 8), 10, GREEN_INK if st == "next" else INK)
		_ink(font, Vector2(W - PAD - cw, y + 10), clock, 9, INK)
	return y + 14.0


func _bar(r: Rect2, frac: float, col: Color) -> void:
	draw_rect(r, Color(0.62, 0.48, 0.30, 0.35))
	draw_rect(Rect2(r.position, Vector2(r.size.x * frac, r.size.y)), col)
	draw_rect(r, PSkin.adapt(self, Color(INK, 0.55)), false, 1.0)


func _ink(f: Font, at: Vector2, s: String, fs: int, col: Color) -> void:
	draw_string(f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, PSkin.adapt(self, col))   # (light on stone or glass)


static func _fit(f: Font, s: String, fs: int, w: float) -> String:
	return UiArt.fit(f, s, fs, w)
