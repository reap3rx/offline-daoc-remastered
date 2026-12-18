extends Control
## The calendar in the big map (owner 2026-11-29: "a monthly calendar to the map window ... the quests and events and the
## like in the top right, and then a monthly calendar in the bottom right ... buttons allowing you to cycle through the
## months (controller selectable too). Eventually we can use that to show holidays and other events. There would be
## indicators on what the first day of each season is, and other phenomena"; "the calendar can let you know when [meteor
## showers are] likely").
##   - a month of the world's calendar (world_clock.gd), in your realm's names, today ringed; < and > (or the pad's A / X
##     on it, Y back to this month) go through the months
##   - on its days: the first day of each season, the realm's feasts, full and new moons, meteor showers' peaks (and the
##     good nights either side)
##   - point at a day: its date, sunrise and sunset, the moon, and what happens on it

const Clock := preload("res://game/world_clock.gd")
const SEASON_COL := [Color(0.5, 0.88, 0.42), Color(1.0, 0.84, 0.3), Color(0.98, 0.55, 0.22), Color(0.62, 0.86, 1.0)]
const SHOWER_COL := Color(0.62, 0.85, 1.0)
const WONDER_COL := Color(0.82, 0.62, 1.0)
const BLOOD_COL := Color(0.9, 0.18, 0.12)
const AURORA_COL := Color(0.35, 1.0, 0.6)
const HEAD_H := 24.0
const WEEK_H := 14.0
const INFO_H := 62.0
const WeatherModel := preload("res://game/weather_model.gd")

var year := -1                    # the month shown (-1: this month)
var month := 0
var _events := {}                 # "year:month:realm" -> {doy: [[kind, text], ...]}
var _prev: Button
var _next: Button
var _today: Button
var _hover := -1                  # the day of the month under the pointer (1..31), -1 none
var _outlook := {}                # the weather's outlook where you stand (WeatherModel.outlook), kept for a while
var _outlook_at := -100000


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_prev = UiArt.button("<", Vector2(22, 16), 10)
	_prev.pressed.connect(step.bind(-1))
	add_child(_prev)
	_next = UiArt.button(">", Vector2(22, 16), 10)
	_next.pressed.connect(step.bind(1))
	add_child(_next)
	_today = UiArt.button("Today", Vector2(44, 16), 8)
	_today.pressed.connect(this_month)
	add_child(_today)
	resized.connect(_place)


func _place() -> void:
	_prev.position = Vector2(6, 4)
	_next.position = Vector2(size.x - 28.0, 4)
	_today.position = Vector2(size.x - 76.0, 4)


func _sky():
	var v := get_tree().current_scene if is_inside_tree() else null
	return v.get("sky") if v else null


func _realm() -> String:
	var sky = _sky()
	var r := String(sky.call("_realm")) if sky and sky.has_method("_realm") else ""
	return r if Clock.MONTHS.has(r) else "hib"


func _now() -> float:
	var sky = _sky()
	return float(sky.call("now_unix")) if sky and sky.has_method("now_unix") else Clock.now()


func _shown() -> Vector2i:
	if year < 0:
		var d := Clock.date_of(_now())
		return Vector2i(int(d.year), int(d.month))
	return Vector2i(year, month)


func step(by: int) -> void:
	var s := _shown()
	var m := s.y + by
	year = s.x + int(floor(m / 12.0))
	month = posmod(m, 12)
	queue_redraw()


func this_month() -> void:
	year = -1
	queue_redraw()


## The pad on the calendar: A and X through the months, Y back to this one.
func pad_actions() -> Array:
	return [["a", "NEXT MONTH", step.bind(1)], ["x", "PREVIOUS MONTH", step.bind(-1)], ["y", "THIS MONTH", this_month]]


func _month_events(y: int, m: int, realm: String) -> Dictionary:
	var key := "%d:%d:%s" % [y, m, realm]
	if not _events.has(key):
		var out := {}
		var d0 := Clock.month_start(m)
		for i in int(Clock.MONTH_DAYS[m]):
			var ev := Clock.day_events(y, d0 + i, realm)
			if not ev.is_empty():
				out[d0 + i] = ev
		if _events.size() > 24:
			_events.clear()
		_events[key] = out
	return _events[key]


func _grid() -> Rect2:
	return Rect2(6.0, HEAD_H + WEEK_H, size.x - 12.0, size.y - HEAD_H - WEEK_H - INFO_H - 4.0)


func _day_at(p: Vector2, first_wd: int, days: int) -> int:
	var g := _grid()
	if not g.has_point(p):
		return -1
	var col := int((p.x - g.position.x) / (g.size.x / 7.0))
	var row := int((p.y - g.position.y) / (g.size.y / 6.0))
	var day := row * 7 + col - first_wd + 1
	return day if day >= 1 and day <= days else -1


func _process(_d: float) -> void:
	if not is_visible_in_tree():
		return
	var p := get_local_mouse_position()
	if Pad.active and Pad.get("_cursor") != null:
		p = get_global_transform_with_canvas().affine_inverse() * Vector2(Pad._cursor)
	var s := _shown()
	var first_wd := posmod(s.x * 365 + Clock.month_start(s.y), 7)
	var h := _day_at(p, first_wd, int(Clock.MONTH_DAYS[s.y]))
	if h != _hover:
		_hover = h
		queue_redraw()
	elif Engine.get_process_frames() % 60 == 0:
		queue_redraw()                                    # (today moves on)


func _text(f: Font, at: Vector2, s: String, fs: int, col: Color, w := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string_outline(f, at, s, align, w, fs, 2, Color(0, 0, 0, 0.8))
	draw_string(f, at, s, align, w, fs, col)


func _draw() -> void:
	var f := UiArt.font(true)
	var thin := UiArt.font(false)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.02, 0.03, 0.8))
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.45, 0.42, 0.35), false, 1.0)
	var realm := _realm()
	var s := _shown()
	var now_d := Clock.date_of(_now())
	var title := "%s  ·  YEAR %d" % [String(Clock.MONTHS[realm][s.y]).to_upper(), s.x + 1]   # (the world's first year is Year 1)
	_text(f, Vector2(32, 17), title, 12, UiArt.GOLD_HI, size.x - 116.0, HORIZONTAL_ALIGNMENT_CENTER)
	var g := _grid()
	var cw := g.size.x / 7.0
	var ch := g.size.y / 6.0
	var wd: Array = Clock.WEEKDAYS_SHORT.get(realm, Clock.WEEKDAYS_SHORT.hib)
	for i in 7:
		_text(thin, Vector2(g.position.x + cw * i, HEAD_H + 10.0), String(wd[i]), 9, UiArt.DIM, cw, HORIZONTAL_ALIGNMENT_CENTER)
	var days := int(Clock.MONTH_DAYS[s.y])
	var d0 := Clock.month_start(s.y)
	var first_wd := posmod(s.x * 365 + d0, 7)
	var evs := _month_events(s.x, s.y, realm)
	for day in range(1, days + 1):
		var k := first_wd + day - 1
		var r := Rect2(g.position + Vector2(cw * (k % 7), ch * (k / 7)), Vector2(cw, ch)).grow(-1.0)
		var doy := d0 + day - 1
		var ev: Array = evs.get(doy, [])
		var today := int(now_d.year) == s.x and int(now_d.doy) == doy
		var bg := Color(1, 1, 1, 0.035)
		for e in ev:
			if String(e[0]).begins_with("season"):
				bg = SEASON_COL[int(String(e[0]).substr(6))] * Color(1, 1, 1, 0.22)
		if day == _hover:
			bg = Color(1.0, 0.85, 0.45, 0.16)
		draw_rect(r, bg)
		if today:
			draw_rect(r, UiArt.GOLD_HI, false, 1.5)
		var past := s.x < int(now_d.year) or (s.x == int(now_d.year) and doy < int(now_d.doy))
		_text(f, r.position + Vector2(3, 11), str(day), 10, UiArt.DIM if past else UiArt.CREAM)
		# the day's marks, along the bottom of its square
		var mx := r.position.x + 4.0
		var my := r.end.y - 5.0
		for e in ev:
			var kind := String(e[0])
			if kind.begins_with("season"):
				var c: Color = SEASON_COL[int(kind.substr(6))]
				draw_circle(Vector2(mx + 2.5, my), 3.0, c)
			elif kind == "feast":
				var q := Vector2(mx + 2.5, my)
				draw_colored_polygon(PackedVector2Array([q + Vector2(0, -3.5), q + Vector2(3, 0), q + Vector2(0, 3.5), q + Vector2(-3, 0)]), UiArt.GOLD_HI)
			elif kind == "full":
				draw_circle(Vector2(mx + 2.5, my), 3.2, Color(0.97, 0.96, 0.9))
			elif kind == "new":
				draw_circle(Vector2(mx + 2.5, my), 3.2, Color(0.05, 0.05, 0.08))
				draw_arc(Vector2(mx + 2.5, my), 3.2, 0, TAU, 12, Color(0.7, 0.7, 0.75), 1.0)
			elif kind == "shower" or kind == "shower_near":
				var a := 1.0 if kind == "shower" else 0.45
				draw_line(Vector2(mx, my + 3), Vector2(mx + 6, my - 3), SHOWER_COL * Color(1, 1, 1, a), 1.5)
				draw_circle(Vector2(mx + 6, my - 3), 1.3, Color(1, 1, 1, a))
			elif kind in ["eclipse", "blood", "aurora", "wonder"]:
				_wonder_mark(kind, Vector2(mx + 2.5, my))
			else:
				continue
			mx += 8.0
	# the day pointed at (else today, when this is its month)
	var iy := size.y - INFO_H
	draw_line(Vector2(8, iy - 2), Vector2(size.x - 8, iy - 2), Color(0.45, 0.42, 0.35, 0.8), 1.0)
	var sel := _hover
	if sel < 0 and int(now_d.year) == s.x and int(now_d.month) == s.y:
		sel = int(now_d.day)
	if sel < 0:
		_text(thin, Vector2(8, iy + 12), "Point at a day to see it.", 10, UiArt.DIM)
		_legend(thin, iy + 30.0)
		return
	var doy := d0 + sel - 1
	var dd := {"year": s.x, "doy": doy, "month": s.y, "day": sel, "weekday": posmod(s.x * 365 + doy, 7)}
	_text(f, Vector2(8, iy + 12), Clock.date_text(dd, realm), 10, UiArt.GOLD_HI)
	var rs := Clock.daylight(Clock.lat(realm), float(doy) + 0.5)
	var ph := Clock.moon_phase(Clock.unix_at(s.x * 365 + doy, 22.0))
	_text(thin, Vector2(8, iy + 25), "Sunrise %s   Sunset %s   %s" % [Clock.time_text(float(rs[0])), Clock.time_text(float(rs[1])),
			Clock.moon_name(ph)], 9, UiArt.CREAM)
	# today (and tomorrow): the weather's outlook where you stand (owner 2026-12-18: "the calendar can have what you
	# suggested")
	var ol_y := iy + 53.0
	var is_today := int(now_d.year) == s.x and int(now_d.doy) == doy
	var is_tomorrow := int(now_d.year) == s.x and int(now_d.doy) + 1 == doy
	if is_today or is_tomorrow:
		var ol := _get_outlook()
		if not ol.is_empty():
			var txt := ""
			if is_today:
				txt = "%s, %d°.  %s" % [String(WeatherModel.KINDS[int(ol.now)]).capitalize(), int(round(float(ol.temp))),
						" ".join(ol.lines)]
			else:
				var tl := []
				for l in ol.lines:
					if String(l).contains("tomorrow"):
						tl.append(l)
				txt = "Tomorrow: high %d°, low %d°.  %s" % [int(round(float(ol.high))), int(round(float(ol.low))),
						" ".join(tl) if not tl.is_empty() else "No change expected."]
			_text(thin, Vector2(8, ol_y), txt, 9, Color(0.75, 0.88, 1.0), size.x - 14.0)
	var ev2: Array = evs.get(doy, [])
	if ev2.is_empty():
		if not (is_today or is_tomorrow):
			_legend(thin, iy + 40.0)
		return
	var parts := []
	for e in ev2:
		if String(e[0]) not in ["full", "new"]:          # (the moon's line above has it)
			parts.append(String(e[1]))
	var col := UiArt.CREAM
	for e in ev2:
		var k := String(e[0])
		if k in ["eclipse", "blood", "aurora", "wonder"]:
			col = {"blood": Color(1.0, 0.5, 0.42), "aurora": AURORA_COL, "eclipse": Color(1.0, 0.85, 0.4)}.get(k, WONDER_COL)
			break
		if k.begins_with("shower"):
			col = SHOWER_COL
	_text(thin, Vector2(8, iy + 40), "; ".join(parts) if not parts.is_empty() else "", 9, col, size.x - 14.0)


## The weather's outlook where you stand, worked out again every 20 s (WeatherModel.outlook).
func _get_outlook() -> Dictionary:
	if Time.get_ticks_msec() - _outlook_at < 20000:
		return _outlook
	_outlook_at = Time.get_ticks_msec()
	var sky = _sky()
	if sky == null or sky.get("zone") == null or bool(sky.get("dungeon")):
		_outlook = {}
		return _outlook
	var xy: Vector2 = sky.region_xy()
	_outlook = WeatherModel.outlook(int(sky.zone.info.get("id", -1)), xy.x, xy.y, float(sky.height_m()), _now())
	return _outlook


## A wonder's mark (RealmPhenomena): an eclipse (a dark sun ringed in gold), a blood moon, the northern lights (a green
## ripple), a wonder that may come (a violet sparkle).
func _wonder_mark(kind: String, q: Vector2) -> void:
	match kind:
		"eclipse":
			draw_circle(q, 3.4, Color(1.0, 0.85, 0.4))
			draw_circle(q, 2.5, Color(0.03, 0.03, 0.05))
		"blood":
			draw_circle(q, 3.2, BLOOD_COL)
		"aurora":
			draw_polyline(PackedVector2Array([q + Vector2(-3, 2), q + Vector2(-1.5, -2), q + Vector2(0, 1), q + Vector2(1.5, -2.5),
					q + Vector2(3, 1.5)]), AURORA_COL, 1.4, true)
		_:
			for v in [Vector2(0, -3.8), Vector2(3.8, 0), Vector2(0, 3.8), Vector2(-3.8, 0)]:
				draw_line(q, q + v, WONDER_COL, 1.3)
			draw_circle(q, 1.2, Color(1, 1, 1))


## The marks' key, along the bottom.
func _legend(thin: Font, y: float) -> void:
	var x := 8.0
	var items := [["season", "Season"], ["feast", "Feast"], ["full", "Full moon"], ["new", "New moon"], ["shower", "Meteors"],
			["wonder", "Wonders"]]
	for it in items:
		var q := Vector2(x + 3.0, y - 3.5)
		match String(it[0]):
			"season":
				draw_circle(q, 3.0, SEASON_COL[0])
			"feast":
				draw_colored_polygon(PackedVector2Array([q + Vector2(0, -3.5), q + Vector2(3, 0), q + Vector2(0, 3.5), q + Vector2(-3, 0)]), UiArt.GOLD_HI)
			"full":
				draw_circle(q, 3.2, Color(0.97, 0.96, 0.9))
			"new":
				draw_circle(q, 3.2, Color(0.05, 0.05, 0.08))
				draw_arc(q, 3.2, 0, TAU, 12, Color(0.7, 0.7, 0.75), 1.0)
			"shower":
				draw_line(q + Vector2(-3, 3), q + Vector2(3, -3), SHOWER_COL, 1.5)
			"wonder":
				_wonder_mark("wonder", q)
		var t := String(it[1])
		_text(thin, Vector2(x + 9.0, y), t, 8, UiArt.DIM)
		x += 14.0 + thin.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x + 6.0
