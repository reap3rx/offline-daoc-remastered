extends RefCounted
## The world's weather (owner 2026-11-29: weather with memory that "feels like a true year", more rain in spring, bright
## summers with isolated storms that pass through, autumn overcast and light rain all day, severe weather rare enough to
## notice). Worked out alike here and on the server (DOL.GS.WeatherModel, the same table: content/weather/
## weather-climates.json; claude-work/wx2/model.py is the reference both are tested against), from the real clock and
## where you stand - you, your companion and every bot see the same sky with nothing sent between them.
##
##   - the realm's weather is a chain (Metropolis-Hastings, ten real minutes a step): each kind has its natural
##     successors and its wish to carry on, and over time the kinds come out in the month's shares from Irish, British
##     and Norwegian climate records; fog at dawn, showers and storms on warm afternoons
##   - severe weather: its chance starts at 1% after each one and grows a little every half hour it doesn't come
##   - the systems drift east (a zone in about 18 minutes): where you stand is shifted in time by how far east you are,
##     so the sky to the west shows what's coming
##   - each zone reads the realm's weather through its climate: a front is drizzle in the bog, rain on the coast, snow
##     in the mountains
##   - summer afternoons raise isolated storm cells that drift across the land and die within twelve minutes
## Kinds: 0 clear, 1 fair, 2 overcast, 3 mist, 4 drizzle, 5 showers, 6 rain, 7 thunder, 8 flurries, 9 snow,
## 10 blizzard, 11 gale, 12 severe storm, 13 storm gale.

## The day a brand new world begins: the first day of spring, Year 1 (the server's WorldCalendar.FirstDay;
## owner 2026-12-02). That day and the week before it are clear.
const FIRST_DAY := 78

const Clock := preload("res://game/world_clock.gd")
const KINDS := ["clear", "fair", "overcast", "mist", "drizzle", "showers", "rain", "thunder", "flurries", "snow",
		"blizzard", "gale", "severe storm", "storm gale"]
const SEASONS := ["spring", "summer", "autumn", "winter"]
const M32 := 0xFFFFFFFF
const NS := 8

## What each kind looks like
const LOOK := [
	{"cover": 0.08, "storm": 0.0, "rain": 0.0, "snow": 0.0, "mist": 0.0, "wind": 0.7, "bolt": 0.0, "severe": 0.0},   # clear
	{"cover": 0.42, "storm": 0.05, "rain": 0.0, "snow": 0.0, "mist": 0.0, "wind": 1.0, "bolt": 0.0, "severe": 0.0},  # fair
	{"cover": 0.88, "storm": 0.3, "rain": 0.0, "snow": 0.0, "mist": 0.1, "wind": 1.15, "bolt": 0.0, "severe": 0.0},  # overcast
	{"cover": 0.62, "storm": 0.15, "rain": 0.0, "snow": 0.0, "mist": 1.0, "wind": 0.4, "bolt": 0.0, "severe": 0.0},  # mist
	{"cover": 0.92, "storm": 0.35, "rain": 0.22, "snow": 0.0, "mist": 0.45, "wind": 0.9, "bolt": 0.0, "severe": 0.0},  # drizzle
	{"cover": 0.62, "storm": 0.32, "rain": 0.7, "snow": 0.0, "mist": 0.1, "wind": 1.25, "bolt": 0.0, "severe": 0.0},  # showers
	{"cover": 0.95, "storm": 0.6, "rain": 0.75, "snow": 0.0, "mist": 0.25, "wind": 1.4, "bolt": 0.0, "severe": 0.0},  # rain
	{"cover": 1.0, "storm": 0.92, "rain": 0.95, "snow": 0.0, "mist": 0.2, "wind": 2.0, "bolt": 0.7, "severe": 0.0},  # thunder
	{"cover": 0.78, "storm": 0.25, "rain": 0.0, "snow": 0.32, "mist": 0.1, "wind": 1.0, "bolt": 0.0, "severe": 0.0},  # flurries
	{"cover": 0.95, "storm": 0.45, "rain": 0.0, "snow": 0.75, "mist": 0.3, "wind": 1.2, "bolt": 0.0, "severe": 0.0},  # snow
	{"cover": 1.0, "storm": 0.85, "rain": 0.0, "snow": 1.0, "mist": 0.75, "wind": 3.0, "bolt": 0.0, "severe": 0.0},  # blizzard
	{"cover": 0.95, "storm": 0.55, "rain": 0.55, "snow": 0.0, "mist": 0.1, "wind": 3.0, "bolt": 0.0, "severe": 0.0},  # gale
	{"cover": 1.0, "storm": 1.0, "rain": 1.0, "snow": 0.0, "mist": 0.25, "wind": 3.4, "bolt": 1.0, "severe": 1.0},   # severe storm
	{"cover": 1.0, "storm": 0.8, "rain": 0.85, "snow": 0.0, "mist": 0.2, "wind": 4.2, "bolt": 0.15, "severe": 1.0},  # storm gale
]


static func data() -> Dictionary:
	return Clock.data()


# ---------------------------------------------------------------- the shared arithmetic (WeatherModel.cs matches it)

static func h32(x: int) -> int:
	x &= M32
	x ^= x >> 16
	x = _mul32(x, 0x7feb352d)
	x ^= x >> 15
	x = _mul32(x, 0x846ca68b)
	x ^= x >> 16
	return x


## (x * c) mod 2^32 without passing 2^63: two 16-bit halves of c.
static func _mul32(x: int, c: int) -> int:
	return ((x * (c & 0xFFFF)) + (((x * (c >> 16)) & 0xFFFF) << 16)) & M32


static func u01(a: int, b: int, c: int) -> float:
	return float(h32((a & M32) ^ h32((b & M32) ^ h32(c & M32)))) / 4294967296.0


static func weather_region(zone_id: int) -> int:
	if zone_id < 100:
		return 1
	if zone_id < 180:
		return 2
	if zone_id < 250:
		return 3
	return 4


static func climate_name(zone_id: int) -> String:
	var d := data()
	return String(d.get("zones", {}).get(str(zone_id), d.get("default", "temperate")))


static func climate(zone_id: int) -> Dictionary:
	var c = data().get("climates", {}).get(climate_name(zone_id), {})
	return c if c is Dictionary else {"snow": [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]}


static func step_s() -> float:
	return float(data().chain.step_s)


static func front_units_s() -> float:
	return float(Clock.clock().front_units_s)


static var _mids := []


static func month_pi(doy_f: float) -> Array:
	if _mids.is_empty():
		var acc := 0.0
		for n in Clock.MONTH_DAYS:
			_mids.append(acc + float(n) / 2.0)
			acc += float(n)
	var pm: Array = data().chain.month
	var i := 11
	for m in 12:
		if doy_f >= float(_mids[m]):
			i = m
	var a := float(_mids[i])
	if doy_f < float(_mids[0]):
		a = float(_mids[11]) - 365.0
		i = 11
	var b := float(_mids[(i + 1) % 12]) + (365.0 if i == 11 and doy_f >= float(_mids[0]) else 0.0)
	var t := (doy_f - a) / (b - a)
	var j := (i + 1) % 12
	var out := []
	for s in NS:
		out.append(float(pm[i][s]) * (1.0 - t) + float(pm[j][s]) * t)
	return out


static func hour_bias(state: int, hour: float, warm: float) -> float:
	if state == 3:
		return 1.8 if hour >= 3.0 and hour < 10.0 else 0.6
	if state == 4 or state == 6:
		return (1.0 + 0.9 * warm) if hour >= 12.0 and hour < 19.0 else (1.0 - 0.4 * warm)
	if state == 0:
		return 1.2 if (hour >= 20.0 or hour < 6.0) else 1.0
	return 1.0


static func pick(weights: Array, u: float) -> int:
	var acc := 0.0
	for i in weights.size():
		acc += float(weights[i])
		if u < acc:
			return i
	return weights.size() - 1


static func _target(pi: Array, hour: float, warm: float) -> Array:
	var stay: Array = data().chain.stay
	var t := []
	var tot := 0.0
	for j in NS:
		var v := float(pi[j]) * hour_bias(j, hour, warm) * (1.0 - float(stay[j]))
		t.append(v)
		tot += v
	if tot <= 0.0:
		tot = 1.0
	for j in NS:
		t[j] = float(t[j]) / tot
	return t


## The rainy states (showery, front, stormy, gale).
static func _wet(s: int) -> bool:
	return s >= 4 and s <= 7


static func _step(prev: int, pi: Array, hour: float, warm: float, u_stay: float, u_prop: float, u_acc: float, dry: int = 99, run: int = 0) -> int:
	var ch: Dictionary = data().chain
	var tp0: Dictionary = ch.get("taper", {})
	# a spell wears out: past its second step it holds a little less each step, clear and fair the slowest (owner 2026-12-03)
	var fade := float(tp0.get("fade_good", 0.92)) if prev == 0 or prev == 1 else float(tp0.get("fade", 0.8))
	var stay := float(ch.stay[prev]) * pow(fade, float(maxi(0, run - int(tp0.get("fade_after", 2)))))
	if u_stay < stay:
		return prev
	var q: Array = ch.next[prev]
	var qs := 0.0
	for v in q:
		qs += float(v)
	var qn := []
	for v in q:
		qn.append(float(v) / qs)
	var j := pick(qn, u_prop)
	var tg := _target(pi, hour, warm)
	var qj: Array = ch.next[j]
	var qjs := 0.0
	for v in qj:
		qjs += float(v)
	var back := float(qj[prev]) / qjs
	var fwd := float(q[j]) / qs
	var a := (float(tg[j]) * back) / maxf(float(tg[prev]) * fwd, 1e-12)
	if _wet(j) and not _wet(prev):      # (owner 2026-11-30: rain comes back slowly after a dry spell)
		var tp: Dictionary = ch.get("taper", {})
		var fl := float(tp.get("dry_floor", 0.2))
		a *= minf(1.0, fl + (1.0 - fl) * float(dry) / float(tp.get("dry_steps", 3)))
		var th := int(tp.get("thirst_after", 18))
		if dry > th:                     # (owner 2026-12-03: after a long dry spell, rain is owed)
			a *= minf(float(tp.get("thirst_max", 3.0)), 1.0 + float(tp.get("thirst_gain", 0.06)) * float(dry - th))
	return j if u_acc < a else prev


## The realm's chain from its anchor (whole blocks of steps back) to the end of k's block: {k0, states[]}.
static func _run(reg: int, k_to: int) -> Dictionary:
	var ch: Dictionary = data().chain
	var sev: Dictionary = data().severe
	var block := int(ch.block)
	var k0 := (int(floor(float(k_to) / float(block))) - int(ch.back)) * block
	var st := step_s()
	var d := Clock.date_of(float(k0) * st)
	var pi0 := month_pi(float(d.doy) + float(d.hour) / 24.0)
	var w0 := []
	for p in pi0:
		w0.append(float(p) / 100.0)
	var s := pick(w0, u01(reg, k0, 11))
	var pressure := float(sev.start)
	var severe_left := 0
	var wet_run := 0
	var dry := 99
	var run := 0
	var last := -1
	var tp: Dictionary = ch.get("taper", {"after_wet_steps": 4, "chance": 0.45, "clearing": [0.5, 0.35, 0.1, 0.05, 0, 0, 0, 0]})
	var clearing := []
	for v in tp.clearing:
		clearing.append(float(v))
	var states := []
	for k in range(k0, k_to + 1):
		d = Clock.date_of(float(k) * st)
		var doy_f := float(d.doy) + float(d.hour) / 24.0
		var pi := []
		for p in month_pi(doy_f):
			pi.append(float(p) / 100.0)
		var warm := maxf(0.0, cos(TAU * (doy_f - 200.0) / 365.0))
		var dno := int(d.dayno)
		if (dno >= FIRST_DAY - 7 and dno <= FIRST_DAY) or (dno == FIRST_DAY + 1 and float(d.hour) < 3.0):
			s = 0           # (owner 2026-11-30: a new world's first day is clear - and the days before it, which the far east still sees)
			severe_left = 0
			wet_run = 0
			dry = 0
		elif severe_left > 0:
			severe_left -= 1
			s = 8 if severe_left > 0 else pick([0.0, 0.2, 0.1, 0.25, 0.3, 0.1, 0.0, 0.05], u01(reg, k, 12))
		elif s == 9:
			s = pick(clearing, u01(reg, k, 26))          # after the drizzle at a rain's end: it clears
		elif _wet(s) and wet_run >= int(tp.after_wet_steps) and u01(reg, k, 25) < float(tp.chance):
			s = 9                                        # a long rain tapers off to drizzle
		else:
			s = _step(s, pi, float(d.hour), warm, u01(reg, k, 13), u01(reg, k, 17), u01(reg, k, 18), dry, run)
			if posmod(k, int(sev.cycle)) == 0:
				if u01(reg, k, 14) < pressure * float(sev.month[int(d.month)]):
					s = 8
					severe_left = 1 + (1 if u01(reg, k, 15) < 0.4 else 0)
					pressure = float(sev.start)
				else:
					pressure += float(sev.grow[0]) + (float(sev.grow[1]) - float(sev.grow[0])) * u01(reg, k, 16)
		if _wet(s):
			wet_run += 1
			dry = 0
		else:
			wet_run = 0
			dry = 0 if s == 8 or s == 9 else dry + 1
		run = run + 1 if s == last else 1          # (how many steps this kind has held)
		last = s
		states.append(s)
	return {"k0": k0, "states": states}


static var _cache := {}


## The realm's weather (0 high .. 7 gale, 8 severe, 9 clearing) at step k.
static func chain_at(reg: int, k: int) -> int:
	var block := int(data().chain.block)
	var blk := int(floor(float(k) / float(block)))
	var key := "%d:%d" % [reg, blk]
	if not _cache.has(key):
		if _cache.size() > 24:
			_cache.clear()
		_cache[key] = _run(reg, (blk + 1) * block - 1)
	var r: Dictionary = _cache[key]
	return int(r.states[k - int(r.k0)])


## How warm the realm is at step k, 0..1 (owner 2026-11-30: snow or rain by the temperature, not by chance each step):
## a day-to-day swing eased across the days, and each day's warm afternoon and cold small hours. It snows where this
## is below the climate's share for the month.
static func warmth(reg: int, k: int) -> float:
	var d := Clock.date_of(float(k) * step_s())
	var hour := float(d.hour)
	var t := hour / 24.0
	t = t * t * (3.0 - 2.0 * t)
	var day := int(d.dayno)
	var n0 := u01(reg, day, 24) * 2.0 - 1.0
	var n1 := u01(reg, day + 1, 24) * 2.0 - 1.0
	return 0.5 + 0.30 * (n0 + (n1 - n0) * t) + 0.15 * cos(TAU * (hour - 15.0) / 24.0)


## What a zone makes of its realm's weather at step k.
static func local_kind(zone_id: int, k: int) -> int:
	var reg := weather_region(zone_id)
	var s := chain_at(reg, k)
	var name := climate_name(zone_id)
	var base := name.replace("_north", "")
	var d := Clock.date_of(float(k) * step_s())
	var share := float((climate(zone_id).get("snow", []) as Array)[int(d.month)]) if (climate(zone_id).get("snow", []) as Array).size() == 12 else 0.0
	var snowy := warmth(reg, k) < share
	var wet_place := base in ["bog", "dark", "moor"]
	var hour := float(d.hour)
	if base == "volcanic":
		return [0, 1, 2, 3, 1, 2, 7, 2, 7, 1][s]
	match s:
		9:
			return 8 if snowy else 4
		0:
			return 3 if wet_place and hour >= 4.0 and hour < 9.0 else 0
		1:
			return 3 if base == "dark" else 1
		2:
			return 3 if wet_place and u01(reg, k, 22) < 0.5 else 2
		3:
			return 3
		4:
			return 8 if snowy else (4 if base == "dark" else 5)
		5:
			if snowy:
				return 9
			if wet_place:
				return 4
			return 6 if base == "coast" or u01(reg, k, 23) >= 0.35 else 4
		6:
			return 9 if snowy else (6 if base == "bog" else 7)
		7:
			if snowy:
				return 10 if base in ["highland", "snow"] else 9
			return 6 if base in ["forest", "dark"] else 11
	if snowy and (base in ["highland", "snow"] or share >= 0.5):
		return 10
	return 12 if int(d.month) >= 4 and int(d.month) <= 8 else 13


static func is_severe(zone_id: int, k: int) -> bool:
	return chain_at(weather_region(zone_id), k) == 8


## The storm cells alive at this time within reach (game units) of (x, y): [[cx, cy, radius, strength, thunder]].
static func cells_near(zone_id: int, x: float, y: float, unix: float, reach: float) -> Array:
	var reg := weather_region(zone_id)
	var c: Dictionary = data().cells
	var g := float(c.grid)
	var sub := float(c.sub_s)
	var life := float(c.life_s)
	var v := float(c.speed)
	var out := []
	var n_hi := int(floor(unix / sub))
	var n_lo := int(floor((unix - life) / sub))
	var drift := v * life
	var gx0 := int(floor((x - reach - drift) / g))
	var gx1 := int(floor((x + reach) / g))
	var gy0 := int(floor((y - reach - drift * 0.6) / g))
	var gy1 := int(floor((y + reach + drift * 0.6) / g))
	var st := step_s()
	var fr := front_units_s()
	for n in range(n_lo, n_hi + 1):
		var born := float(n) * sub
		var age := unix - born
		if age < 0.0 or age > life:
			continue
		var d := Clock.date_of(born)
		var mf := float(c.months[int(d.month)])
		if mf <= 0.0 or not (float(d.hour) >= 11.0 and float(d.hour) < 20.0):
			continue
		for gx in range(gx0, gx1 + 1):
			for gy in range(gy0, gy1 + 1):
				var key := ((gx * 73856093) ^ (gy * 19349663)) & M32
				if u01(reg + 40, key, n) >= float(c.chance) * mf:
					continue
				var bx := (float(gx) + u01(reg + 41, key, n)) * g
				var by := (float(gy) + u01(reg + 42, key, n)) * g
				var kb := int(floor((born - bx / fr) / st))
				if not (chain_at(reg, kb) in [0, 1, 4]):
					continue
				var ang := (u01(reg + 43, key, n) - 0.5) * 1.0
				var cx := bx + cos(ang) * v * age
				var cy := by + sin(ang) * v * age
				var r := float(c.radius[0]) + (float(c.radius[1]) - float(c.radius[0])) * u01(reg + 44, key, n)
				var strength := pow(sin(PI * age / life), 0.7)
				var thunder := u01(reg + 45, key, n) < 0.55
				if (cx - x) * (cx - x) + (cy - y) * (cy - y) <= (reach + r) * (reach + r):
					out.append([cx, cy, r, strength, thunder])
	return out


## The weather where you stand: {kind, prev, next, f (0..1 through this step), severe, next_severe, k, cell, cell_thunder}
static func at(zone_id: int, x: float, y: float, unix: float) -> Dictionary:
	var ft := unix - x / front_units_s()
	var k := int(floor(ft / step_s()))
	var w := {"kind": local_kind(zone_id, k), "prev": local_kind(zone_id, k - 1), "next": local_kind(zone_id, k + 1),
			"f": ft / step_s() - float(k), "severe": is_severe(zone_id, k), "next_severe": is_severe(zone_id, k + 1),
			"k": k, "ft": ft, "cell": 0.0, "cell_thunder": false}
	for cl in cells_near(zone_id, x, y, unix, 0.0):
		var dd := Vector2(float(cl[0]) - x, float(cl[1]) - y).length()
		var infl := clampf((float(cl[2]) - dd) / (float(cl[2]) * 0.6), 0.0, 1.0) * float(cl[3])
		if infl > float(w.cell):
			w.cell = infl
			w.cell_thunder = bool(cl[4])
	return w


# ---------------------------------------------------------------- client side: the look

static func look(kind: int) -> Dictionary:
	return (LOOK[clampi(kind, 0, LOOK.size() - 1)] as Dictionary).duplicate()


static func mix_look(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var out := {}
	for key in a:
		out[key] = lerpf(float(a[key]), float(b[key]), t)
	return out


## The look where you stand: blended into the next step over its last fifth (the front passing over); showers in bursts
## with sunny gaps (rainbows in them); a storm cell overhead; the next and last steps' cover and storm for the sky.
static func now_look(zone_id: int, x: float, y: float, unix: float) -> Dictionary:
	var w := at(zone_id, x, y, unix)
	var here := look(int(w.kind))
	var nxt := look(int(w.next))
	var prv := look(int(w.prev))
	var f := float(w.f)
	var t := smoothstep(0.8, 1.0, f)
	var l := mix_look(here, nxt, t)
	l.rainbow = 0.0
	var reg := weather_region(zone_id)
	if int(w.kind) in [5, 8] or int(w.next) in [5, 8]:
		var sub := float(w.ft) / 300.0
		var s := int(floor(sub))
		var on_a := 1.0 if u01(reg, s, 7) > 0.42 else 0.0
		var on_b := 1.0 if u01(reg, s + 1, 7) > 0.42 else 0.0
		var on_p := 1.0 if u01(reg, s - 1, 7) > 0.42 else 0.0
		var sf := sub - float(s)
		var burst := lerpf(on_a, on_b, smoothstep(0.75, 1.0, sf))
		if sf < 0.15:
			burst = lerpf(on_p, burst, smoothstep(0.0, 0.15, sf))
		var share := (1.0 - t) if int(w.kind) in [5, 8] else t
		if int(w.kind) in [5, 8] and int(w.next) in [5, 8]:
			share = 1.0
		l.rain = float(l.rain) * lerpf(1.0, burst, share)
		l.snow = float(l.snow) * lerpf(1.0, burst, share)
		l.cover = float(l.cover) * lerpf(1.0, lerpf(0.55, 1.0, burst), share)
		l.storm = float(l.storm) * lerpf(1.0, lerpf(0.35, 1.0, burst), share)
		if on_a < 0.5 and on_p > 0.5 and sf < 0.6 and share > 0.5:
			l.rainbow = smoothstep(0.0, 0.08, sf) * (1.0 - smoothstep(0.4, 0.6, sf))
	if int(w.kind) <= 1 and int(w.prev) in [5, 6, 7, 12] and f < 0.3:
		l.rainbow = maxf(float(l.rainbow), smoothstep(0.0, 0.04, f) * (1.0 - smoothstep(0.18, 0.3, f)))
	# a storm cell overhead: its downpour, its dark belly, its lightning
	var cell := float(w.cell)
	if cell > 0.0:
		var ck := look(7 if bool(w.cell_thunder) else 6)
		for key in ["cover", "storm", "rain", "wind"]:
			l[key] = lerpf(float(l[key]), maxf(float(l[key]), float(ck[key])), cell)
		l.bolt = maxf(float(l.bolt), float(ck.bolt) * smoothstep(0.4, 0.8, cell))
	l.cell = cell
	l.kind = int(w.kind) if t < 0.5 else int(w.next)
	l.prev_kind = int(w.prev)
	l.next_kind = int(w.next)
	l.severe_now = bool(w.severe) if t < 0.5 else bool(w.next_severe)
	l.f = f
	l.next_cover = float(nxt.cover)
	l.next_storm = float(nxt.storm)
	l.next_bolt = float(nxt.bolt)
	l.prev_cover = float(prv.cover)
	l.prev_storm = float(prv.storm)
	l.here_cover = float(here.cover)
	l.here_storm = float(here.storm)
	return l


## How much snow lies on the ground (0..1) at a place (x: the region's game units east - the weather comes in fronts from
## the west): snow building it up and the warmth melting it - slowly in winter, fast in rain and summer. Each zone's
## snowfall is worked out step by step and kept (_snow_end), looking back far enough that the deepest snow has melted
## to nothing (owner 2026-12-02: it lay eight hours' worth, then vanished at once when the snowfall dropped out of that).
static var _snow_hist := {}              # zone id -> {"k0": the first step kept, "c": the snow after each step}
const SNOW_BACK := 300                   # steps looked back (the deepest snow in the coldest month melts in ~250)


static func snow_cover(zone_id: int, x: float, unix: float) -> float:
	var ft := unix - x / front_units_s()
	var k := int(floor(ft / step_s()))
	var f := ft / step_s() - float(k)
	return clampf(_snow_end(zone_id, k - 1) + _snow_rate(zone_id, k) * f, 0.0, 1.0)


## A step's change to the snow lying: what falls, else what melts.
static func _snow_rate(zone_id: int, k: int) -> float:
	var kn := local_kind(zone_id, k)
	match kn:
		8: return 0.05
		9: return 0.16
		10: return 0.25
	if kn in [4, 5, 6, 7, 11, 12, 13]:
		return -0.12
	var sn: Array = climate(zone_id).get("snow", [])
	var share := float(sn[int(Clock.date_of(float(k) * step_s()).month)]) if sn.size() == 12 else 0.0
	return -lerpf(0.08, 0.004, share)              # (cold months: it lies for days)


## The snow lying at the end of step k in a zone.
static func _snow_end(zone_id: int, k: int) -> float:
	var h: Dictionary = _snow_hist.get(zone_id, {})
	if h.is_empty() or k < int(h.k0) + SNOW_BACK or k - (int(h.k0) + (h.c as PackedFloat32Array).size()) > 3000:
		h = {"k0": k - SNOW_BACK - 60, "c": PackedFloat32Array()}     # (from bare ground, far enough back)
		_snow_hist[zone_id] = h
	var c: PackedFloat32Array = h.c
	var k0 := int(h.k0)
	if k - k0 >= c.size():
		var prev := c[c.size() - 1] if c.size() > 0 else 0.0
		while k0 + c.size() <= k:
			prev = clampf(prev + _snow_rate(zone_id, k0 + c.size()), 0.0, 1.0)
			c.append(prev)
		h.c = c
	return c[k - k0]


## The look of the year for the trees and grass, by day of year (keyframes eased between): [day, leaf colour, how
## far, bare share, grass colour, how far] - buds in April, deep green in summer, turning in late September, the
## colours at their best mid-October, falling through November, bare from December to March.
const YEAR_LOOK := [
	[0, Color(0.78, 0.6, 0.4), 0.6, 0.96, Color(0.92, 0.86, 0.68), 0.6],
	[75, Color(0.78, 0.6, 0.4), 0.55, 0.92, Color(0.92, 0.95, 0.72), 0.45],
	[105, Color(0.82, 1.1, 0.6), 0.45, 0.35, Color(0.9, 1.1, 0.76), 0.3],
	[130, Color(0.82, 1.08, 0.62), 0.3, 0.0, Color(0.92, 1.1, 0.78), 0.25],
	[170, Color(0.92, 1.0, 0.8), 0.08, 0.0, Color(1.0, 1.0, 0.9), 0.05],
	[240, Color(0.95, 0.98, 0.75), 0.12, 0.0, Color(1.08, 1.0, 0.75), 0.2],
	[265, Color(1.15, 0.85, 0.3), 0.45, 0.02, Color(1.2, 1.0, 0.55), 0.4],
	[288, Color(1.32, 0.58, 0.16), 0.85, 0.12, Color(1.3, 1.0, 0.48), 0.6],
	[310, Color(1.2, 0.5, 0.18), 0.8, 0.5, Color(1.1, 0.92, 0.55), 0.6],
	[335, Color(0.9, 0.55, 0.3), 0.65, 0.9, Color(0.95, 0.85, 0.62), 0.62],
	[365, Color(0.78, 0.6, 0.4), 0.6, 0.96, Color(0.92, 0.86, 0.68), 0.6],
]


static func year_look(doy_f: float) -> Dictionary:
	var a: Array = YEAR_LOOK[0]
	var b: Array = YEAR_LOOK[1]
	for i in YEAR_LOOK.size() - 1:
		if doy_f >= float(YEAR_LOOK[i][0]) and doy_f <= float(YEAR_LOOK[i + 1][0]):
			a = YEAR_LOOK[i]
			b = YEAR_LOOK[i + 1]
			break
	var t := smoothstep(float(a[0]), float(b[0]), doy_f)
	return {"leaf": (a[1] as Color).lerp(b[1], t), "leaf_a": lerpf(a[2], b[2], t), "bare": lerpf(a[3], b[3], t),
			"grass": (a[4] as Color).lerp(b[4], t), "grass_a": lerpf(a[5], b[5], t)}
