extends RefCounted
## The world's weather, version 4 (owner 2026-12-18: "tie the weather to the game day ... make the weather feel
## realistic in the game, based on the realm, season, time of day, what weather has already happened, and how weather
## works and what weather phenomena tends to follow each other ... mask the hard zone lines"). Worked out alike here and
## on the server (DOL.GS.WeatherModel; claude-work/wx4/model.py is the reference both follow, line for line), from the
## game clock and where you stand - you, your companion and every bot see the same sky with nothing sent between them.
##   - a realm's weather is a run of weather SYSTEMS: a high, a fair spell, a warm front, its warm sector, the cold
##     front, the showery air behind it, a grey spell, a deep low, a thundery spell, a cold snap - each lasting hours to
##     days and following one another the way real ones do, at the realm's seasonal odds (British, Irish, Norwegian)
##   - they drift across the land from the west-south-west, a zone an hour: the sky to the west shows what's coming
##   - inside a system, the hour of the day: fog forming on still, clear nights and lifting after sunrise, cumulus and
##     showers building through warm afternoons, skies clearing in the evening
##   - a temperature (the realm's month, the system's air, the hour, the cloud, the place's climate and its height):
##     rain or snow by it, snow lying and melting, the ground wet after rain
##   - near a zone's edge its neighbour's climate shades in, so no line is crossed
## Kinds (for names, icons, the bots and the wonders): 0 clear, 1 fair, 2 overcast, 3 mist, 4 drizzle, 5 showers, 6 rain,
## 7 thunder, 8 flurries, 9 snow, 10 blizzard, 11 gale, 12 severe storm, 13 storm gale.

const Clock := preload("res://game/world_clock.gd")
const KINDS := ["clear", "fair", "overcast", "mist", "drizzle", "showers", "rain", "thunder", "flurries", "snow",
		"blizzard", "gale", "severe storm", "storm gale"]
const TYPES := ["high", "fair", "warm front", "warm sector", "cold front", "showery", "grey", "deep low", "thundery",
		"cold snap"]
const SEASONS := ["spring", "summer", "autumn", "winter"]
const M32 := 0xFFFFFFFF
const NT := 10
const MONTH_DAYS := [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
## Each system through its life: cover, rain (large-scale), conv (showers' potential), fog, wind, t (its air, C), base
## (the cloud base: 0 on the hills .. 1 high), bolt (frontal thunder) - at phase 0, .25, .5, .75, 1.
const PKEYS := ["cover", "rain", "conv", "fog", "wind", "t", "base", "bolt"]
const PROF := [
	[[.22, .12, .08, .10, .18], [0, 0, 0, 0, 0], [.15, .15, .15, .15, .15], [0, 0, 0, 0, 0], [.7, .5, .4, .5, .6], [.5, 1, 1.2, 1, .5], [1, 1, 1, 1, 1], [0, 0, 0, 0, 0]],
	[[.35, .4, .42, .4, .45], [0, 0, 0, 0, 0], [.35, .35, .35, .35, .35], [0, 0, 0, 0, 0], [1, 1, 1, 1, 1.05], [0, 0, 0, 0, 0], [.9, .9, .9, .9, .9], [0, 0, 0, 0, 0]],
	[[.4, .68, .9, 1, 1], [0, 0, .25, .55, .6], [0, 0, 0, 0, 0], [0, 0, .15, .35, .45], [.9, 1.1, 1.3, 1.4, 1.3], [0, 0, .5, 1, 1.5], [1, .8, .5, .3, .25], [0, 0, 0, 0, 0]],
	[[.95, .9, .85, .88, .95], [.14, .08, .05, .08, .14], [.1, .1, .1, .1, .1], [.6, .5, .45, .5, .6], [1.1, 1.1, 1.1, 1.1, 1.1], [2.5, 2.5, 2.5, 2.5, 2.5], [.2, .2, .2, .2, .2], [0, 0, 0, 0, 0]],
	[[.95, 1, 1, .8, .45], [.35, .8, .9, .4, .05], [.2, .3, .3, .4, .5], [.1, .1, .1, .05, 0], [1.3, 1.6, 1.9, 1.5, 1.3], [2, 1, 0, -1.5, -2.5], [.4, .4, .4, .4, .4], [0, .3, .4, .1, 0]],
	[[.5, .5, .5, .5, .5], [0, 0, 0, 0, 0], [.7, .75, .7, .6, .5], [0, 0, 0, 0, 0], [1.6, 1.5, 1.3, 1.1, 1.0], [-2.5, -2.5, -2.5, -2.5, -2.5], [.6, .6, .6, .6, .6], [0, 0, 0, 0, 0]],
	[[.95, .95, .95, .95, .95], [.035, .035, .035, .035, .035], [0, 0, 0, 0, 0], [.45, .55, .55, .55, .45], [.4, .4, .4, .4, .4], [0, 0, 0, 0, 0], [.35, .35, .35, .35, .35], [0, 0, 0, 0, 0]],
	[[1, 1, 1, 1, 1], [.6, .9, .95, .8, .6], [.2, .2, .2, .2, .2], [.1, .1, .1, .1, .1], [2, 3, 3.6, 3.2, 2.4], [0, 0, 0, 0, 0], [.3, .3, .3, .3, .3], [0, .15, .25, .15, 0]],
	[[.3, .35, .45, .6, .75], [0, 0, 0, 0, 0], [.6, .75, .9, 1, .9], [.2, .1, .1, .1, .15], [.6, .6, .6, .6, .6], [4, 4, 4, 4, 4], [.8, .8, .8, .8, .8], [0, 0, 0, 0, 0]],
	[[.15, .15, .15, .15, .15], [0, 0, 0, 0, 0], [.15, .15, .15, .15, .15], [.05, .05, .05, .05, .05], [1.2, .8, .5, .5, .6], [-7, -7, -7, -7, -7], [1, 1, 1, 1, 1], [0, 0, 0, 0, 0]],
]
## Where each system's wind blows to (radians: 0 east, PI/2 south): a high's light north-easterly, a warm front's
## south-easterly, the warm sector's south-westerly, the cold front's westerly, the showery north-westerly behind it,
## a cold snap's easterly ...
const WIND_TO := [2.36, 0.0, -2.36, -0.79, 0.0, 0.79, -1.57, -0.79, -1.57, 2.85]
const CLIM_KEYS := ["t", "mar", "wet", "fog", "wind", "conv", "snowless"]

static var _w := {}
static var _mids := []
static var _sys := {}
static var _ground := {}
static var _nb := {}
static var _dx := 1.0
static var _dy := 0.0
static var _speed := 18.0


const FIRST_H := 80.0 * 24.0


static func data() -> Dictionary:
	return Clock.data()


static func wx() -> Dictionary:
	if _w.is_empty():
		var d := data()
		_w = d.get("wx", {})
		if _w.is_empty():
			push_warning("weather-climates.json: no wx table")
			return _w
		var acc := 0.0
		_mids = []
		for n in MONTH_DAYS:
			_mids.append(acc + float(n) / 2.0)
			acc += float(n)
		_speed = float(_w.drift.speed)
		var a := deg_to_rad(float(_w.drift.angle))
		_dx = cos(a)
		_dy = -sin(a)
	return _w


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


static func _smooth(e0: float, e1: float, x: float) -> float:
	var t := clampf((x - e0) / (e1 - e0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


# ---------------------------------------------------------------- the clock and the year

static func game_s(unix: float) -> float:
	return Clock.game_s(unix)


static func doy_of_h(hours: float) -> int:
	var day := int(floorf(hours / 24.0))
	return day - int(floorf(float(day) / 365.0)) * 365


static func month_of_doy(doy: int) -> int:
	var m := 0
	var dd := doy
	while m < 11 and dd >= int(MONTH_DAYS[m]):
		dd -= int(MONTH_DAYS[m])
		m += 1
	return m


## A monthly value eased between the months' middles.
static func month_val(doy_f: float, arr: Array) -> float:
	var r := _month_ij(doy_f)
	return float(arr[r[0]]) * (1.0 - r[2]) + float(arr[r[1]]) * r[2]


## A monthly row eased between the months' middles.
static func month_row(doy_f: float, arr: Array) -> Array:
	var r := _month_ij(doy_f)
	var x: Array = arr[r[0]]
	var y: Array = arr[r[1]]
	var out := []
	for k in x.size():
		out.append(float(x[k]) * (1.0 - r[2]) + float(y[k]) * r[2])
	return out


static func _month_ij(doy_f: float) -> Array:
	wx()
	var i := 11
	for m in 12:
		if doy_f >= float(_mids[m]):
			i = m
	var a := float(_mids[i])
	if doy_f < float(_mids[0]):
		a = float(_mids[11]) - 365.0
		i = 11
	var j := (i + 1) % 12
	var b := float(_mids[j]) + (365.0 if i == 11 and doy_f >= float(_mids[0]) else 0.0)
	return [i, j, (doy_f - a) / (b - a)]


# ---------------------------------------------------------------- places

static func weather_region(zone_id: int) -> int:
	if zone_id < 100:
		return 1
	if zone_id < 180:
		return 2
	if zone_id < 250:
		return 3
	return 4


static func climate_name(zone_id: int) -> String:
	var w := wx()
	return String(w.get("zones", {}).get(str(zone_id), w.get("default", "temperate")))


static func realm(reg: int) -> Dictionary:
	return wx().realms[str(reg)]


static func zone_rect(zone_id: int) -> Array:
	var z = wx().get("zone_r", {}).get(str(zone_id))
	return z if z is Array else []


## The zones of the same region within blend_u of this one's edge: [[id, x, y, w, h], ...] (kept).
static func neighbours(zone_id: int) -> Array:
	if _nb.has(zone_id):
		return _nb[zone_id]
	var r := zone_rect(zone_id)
	var out := []
	if not r.is_empty():
		var bu := float(wx().blend_u)
		var zr: Dictionary = wx().zone_r
		for zk in zr:
			var z: Array = zr[zk]
			if int(zk) == zone_id or int(z[4]) != int(r[4]):
				continue
			var zx := float(z[0])
			var zy := float(z[1])
			var zw := float(z[2])
			var zh := float(z[3])
			if zx - bu < float(r[0]) + float(r[2]) and zx + zw + bu > float(r[0]) and zy - bu < float(r[1]) + float(r[3]) and zy + zh + bu > float(r[1]):
				out.append([int(zk), zx, zy, zw, zh])
	_nb[zone_id] = out
	return out


## [[climate name, weight], ...]: this zone's, and within blend_u of an edge its neighbours' too.
static func climate_mix(zone_id: int, x: float, y: float) -> Array:
	var name := climate_name(zone_id)
	var names := [name]
	var ws := [1.0]
	var bu := float(wx().blend_u)
	for nb in neighbours(zone_id):
		var ddx := maxf(maxf(float(nb[1]) - x, 0.0), x - (float(nb[1]) + float(nb[3])))
		var ddy := maxf(maxf(float(nb[2]) - y, 0.0), y - (float(nb[2]) + float(nb[4])))
		var dist := sqrt(ddx * ddx + ddy * ddy)
		if dist < bu:
			var w := 1.0 - _smooth(0.0, bu, dist)
			var n := climate_name(int(nb[0]))
			var i := names.find(n)
			if i < 0:
				names.append(n)
				ws.append(w)
			elif i > 0 and w > float(ws[i]):
				ws[i] = w
	var tot := 0.0
	for v in ws:
		tot += float(v)
	var out := []
	for i in names.size():
		out.append([names[i], float(ws[i]) / tot])
	return out


static func clim(mix: Array) -> Dictionary:
	var out := {}
	for k in CLIM_KEYS:
		out[k] = 0.0
	var cl: Dictionary = wx().climates
	for m in mix:
		var c: Dictionary = cl.get(String(m[0]), cl.get("temperate", {}))
		for k in CLIM_KEYS:
			out[k] = float(out[k]) + float(c.get(k, 0.0 if k in ["t", "mar", "snowless"] else 1.0)) * float(m[1])
	return out


# ---------------------------------------------------------------- the systems

static func _pick(weights: Array, u: float) -> int:
	var tot := 0.0
	for v in weights:
		tot += float(v)
	var acc := 0.0
	for i in weights.size():
		acc += float(weights[i]) / tot
		if u < acc:
			return i
	return weights.size() - 1


static func _clim_w(reg: int, hours: float) -> Array:
	return month_row(float(doy_of_h(hours)) + (hours - floorf(hours / 24.0) * 24.0) / 24.0, realm(reg).w)


## The systems of block b: [[start hour, type, seed slot], ...] covering it (the first may start before).
static func _block(reg: int, b: int) -> Array:
	var key := "%d:%d" % [reg, b]
	if _sys.has(key):
		return _sys[key]
	var w := wx()
	var sh := float(w.slot_h)
	var block := int(w.block_slots)
	var j0 := b * block - int(w.warm_slots)
	var j1 := (b + 1) * block
	var stay: Array = w.stay
	var nxt: Array = w.next
	var bias: Array = w.get("bias", [1, 1, 1, 1, 1, 1, 1, 1, 1, 1])
	var force := float(w.force)
	var t := _pick(_clim_w(reg, float(j0) * sh), u01(reg, j0, 32))
	if float(j0) * sh < FIRST_H:
		t = 0                                       # (a new world's first day is fine: model.py FIRST_H)
	var segs := [[float(j0) * sh, t, j0]]
	for j in range(j0, j1):
		var at := (float(j) + 0.15 + 0.7 * u01(reg, j, 31)) * sh
		var cw := _clim_w(reg, at)
		for k in NT:
			cw[k] = float(cw[k]) * float(bias[k]) * (1.0 - float(stay[k]))
		var nw := -1
		if u01(reg, j, 33) < force:
			nw = _pick(cw, u01(reg, j, 34))
		elif u01(reg, j, 35) >= float(stay[t]):
			var ws := []
			for k in NT:
				ws.append(float(nxt[t][k]) * float(cw[k]))
			nw = _pick(ws, u01(reg, j, 34))
		if at < FIRST_H:
			nw = -1
		if nw >= 0 and nw != t:
			t = nw
			segs.append([at, t, j])
	var start := float(b * block) * sh
	var out := []
	for i in segs.size():
		var end := float(segs[i + 1][0]) if i + 1 < segs.size() else 1e18
		if end > start:
			out.append(segs[i])
	if _sys.size() > 64:
		_sys.clear()
	_sys[key] = out
	return out


## {type, start, end, prev, next, seed, phase, prev_start} of the system over system hour h.
static func system_at(reg: int, h: float) -> Dictionary:
	var w := wx()
	var bh := float(w.block_slots) * float(w.slot_h)
	var b := int(floorf(h / bh))
	var segs := _block(reg, b)
	var i := 0
	for k in segs.size():
		if float(segs[k][0]) <= h:
			i = k
	var s: Array = segs[i]
	var nx = null
	if i + 1 < segs.size():
		nx = segs[i + 1]
	else:
		var nb := _block(reg, b + 1)
		for k in nb.size():
			if float(nb[k][0]) > h and int(nb[k][1]) != int(s[1]):
				nx = nb[k]
				break
		if nx == null:
			nx = [float(s[0]) + 48.0, s[1], int(s[2]) + 1]
	var pv = null
	if i > 0:
		pv = segs[i - 1]
	else:
		var pb := _block(reg, b - 1)
		for k in pb.size():
			if float(pb[k][0]) < float(s[0]) and int(pb[k][1]) != int(s[1]):
				pv = pb[k]
		if pv == null:
			pv = [float(s[0]) - 24.0, s[1], int(s[2]) - 1]
	var dur := maxf(float(nx[0]) - float(s[0]), 0.5)
	return {"type": int(s[1]), "start": float(s[0]), "end": float(nx[0]), "prev": int(pv[1]), "next": int(nx[1]),
			"seed": int(s[2]), "phase": clampf((h - float(s[0])) / dur, 0.0, 1.0), "prev_start": float(pv[0])}


static func _prof(typ: int, phase: float, ki: int) -> float:
	var k: Array = PROF[typ][ki]
	var x := phase * 4.0
	var i := mini(int(floorf(x)), 3)
	return lerpf(float(k[i]), float(k[i + 1]), x - float(i))


## The system's own air at system hour h: cover, rain, conv, fog, wind, t, base, bolt, severe, type, inten, sys.
static func air(reg: int, h: float) -> Dictionary:
	var s := system_at(reg, h)
	var inten := u01(reg, int(s.seed), 36)
	var typ := int(s.type)
	var out := {}
	for ki in PKEYS.size():
		out[PKEYS[ki]] = _prof(typ, float(s.phase), ki)
	var e := 2.0
	if h - float(s.start) < e:
		var w := 0.5 - 0.5 * (h - float(s.start)) / e
		for ki in PKEYS.size():
			out[PKEYS[ki]] = lerpf(float(out[PKEYS[ki]]), _prof(int(s.prev), 1.0, ki), w)
	if float(s.end) - h < e:
		var w2 := 0.5 - 0.5 * (float(s.end) - h) / e
		for ki in PKEYS.size():
			out[PKEYS[ki]] = lerpf(float(out[PKEYS[ki]]), _prof(int(s.next), 0.0, ki), w2)
	if typ == 0:
		var doy_f := float(doy_of_h(h)) + (h - floorf(h / 24.0) * 24.0) / 24.0
		var cold_k := clampf((10.0 - month_val(doy_f, realm(reg).t)) / 8.0, 0.0, 1.0)
		out.cover = float(out.cover) + 0.45 * cold_k * (0.4 + 0.6 * u01(reg, int(s.seed), 38))
	if typ in [2, 3, 4, 7]:
		out.rain = float(out.rain) * (0.7 + 0.6 * inten)
	if typ in [4, 7, 5]:
		out.wind = float(out.wind) * (0.8 + 0.5 * inten)
	if typ in [5, 8]:
		out.conv = float(out.conv) * (0.75 + 0.5 * inten)
	if typ in [3, 6, 2]:
		out.fog = float(out.fog) * (0.6 + 0.8 * inten)
	if typ == 4:
		out.bolt = float(out.bolt) * _smooth(0.45, 0.85, inten)
	out.severe = 1.0 if (typ == 7 and inten > 0.82) or (typ == 8 and inten > 0.86) else 0.0
	out.type = typ
	out.inten = inten
	out.sys = s
	return out


# ---------------------------------------------------------------- noise and the shower cells

static func vnoise(reg: int, x: float, y: float, scale: float, salt: int) -> float:
	var gx := x / scale
	var gy := y / scale
	var ix := int(floorf(gx))
	var iy := int(floorf(gy))
	var fx := gx - float(ix)
	var fy := gy - float(iy)
	fx = fx * fx * (3.0 - 2.0 * fx)
	fy = fy * fy * (3.0 - 2.0 * fy)
	var a := u01(reg + salt, (ix * 73856093) & M32, (iy * 19349663) & M32)
	var b := u01(reg + salt, ((ix + 1) * 73856093) & M32, (iy * 19349663) & M32)
	var c := u01(reg + salt, (ix * 73856093) & M32, ((iy + 1) * 19349663) & M32)
	var d := u01(reg + salt, ((ix + 1) * 73856093) & M32, ((iy + 1) * 19349663) & M32)
	return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fy)


static func sun_hours(reg: int, doy_f: float) -> Array:
	return Clock.daylight(float(realm(reg).lat), doy_f)


## The system hour at a place: the hour of the systems now passing over it (they drift from the west).
static func local_h(gs: float, x: float, y: float) -> float:
	wx()
	return (gs - (x * _dx + y * _dy) / _speed) / 3600.0


static func conv_now(a: Dictionary, hour: float, rise: float, set_: float, warm: float) -> float:
	var day := _smooth(rise + 2.0, rise + 6.0, hour) * (1.0 - _smooth(set_ - 2.5, set_ + 1.0, hour))
	var heat := 0.35 + 0.65 * day * (0.45 + 0.55 * warm)
	if int(a.type) == 8:
		heat = 0.15 + 0.85 * day
	return float(a.conv) * heat


## Shower and storm cells within reach of (x, y) at game second gs: [[cx, cy, r, strength, thunder]]. cl: the
## place's climate, rise/set_/warm: the day's (for where each is born).
static func _cells(reg: int, x: float, y: float, gs: float, reach: float, cl: Dictionary, rise: float, set_: float, warm: float) -> Array:
	if gs / 3600.0 < FIRST_H:
		return []                                  # (a new world's first day: no showers either)
	var c: Dictionary = wx().cells
	var g := float(c.grid)
	var sub := float(c.sub_h) * 3600.0
	var life := float(c.life_h) * 3600.0
	var v := _speed
	var chance := float(c.chance)
	var out := []
	var n_hi := int(floorf(gs / sub))
	var n_lo := int(floorf((gs - life) / sub))
	var drift := v * life
	var gx0 := int(floorf((x - reach - drift - g) / g))
	var gx1 := int(floorf((x + reach + g) / g))
	var gy0 := int(floorf((y - reach - drift * 0.6 - g) / g))
	var gy1 := int(floorf((y + reach + drift * 0.6 + g) / g))
	var head := atan2(_dy, _dx)
	for n in range(n_lo, n_hi + 1):
		var born := float(n) * sub
		var age := gs - born
		if age < 0.0 or age > life:
			continue
		for gx in range(gx0, gx1 + 1):
			for gy in range(gy0, gy1 + 1):
				var key := ((gx * 73856093) ^ (gy * 19349663)) & M32
				var u := u01(reg + 40, key, n)
				if u >= chance:
					continue
				var bx := (float(gx) + u01(reg + 41, key, n)) * g
				var by := (float(gy) + u01(reg + 42, key, n)) * g
				var b := air(reg, local_h(born, bx, by))
				var hb := born / 3600.0
				hb = hb - floorf(hb / 24.0) * 24.0
				var cv := clampf(conv_now(b, hb, rise, set_, warm) * float(cl.conv), 0.0, 1.0)
				if u >= chance * cv:
					continue
				var ang := (u01(reg + 43, key, n) - 0.5) * 0.9 + head
				var cx := bx + cos(ang) * v * age
				var cy := by + sin(ang) * v * age
				var r := float(c.radius[0]) + (float(c.radius[1]) - float(c.radius[0])) * u01(reg + 44, key, n)
				var strength := pow(sin(PI * age / life), 0.7) * (0.55 + 0.45 * cv)
				var thunder := 1 if u01(reg + 45, key, n) < (cv - 0.45) * 1.3 else 0
				if (cx - x) * (cx - x) + (cy - y) * (cy - y) <= (reach + r) * (reach + r):
					out.append([cx, cy, r, strength, thunder])
	return out


## The shower and storm cells within reach of a place now (for the sky): [[cx, cy, r, strength, thunder]].
static func cells_near(zone_id: int, x: float, y: float, z_m: float, unix: float, reach: float) -> Array:
	var reg := weather_region(zone_id)
	var gs := game_s(unix)
	var hours := gs / 3600.0
	var day := floorf(hours / 24.0)
	var doy := int(day) - int(floorf(day / 365.0)) * 365
	var doy_f := float(doy) + (hours - day * 24.0) / 24.0
	var rs := sun_hours(reg, doy_f)
	var warm := clampf((month_val(doy_f, realm(reg).t) - 4.0) / 12.0, 0.0, 1.0)
	return _cells(reg, x, y, gs, reach, clim(climate_mix(zone_id, x, y)), float(rs[0]), float(rs[1]), warm)


# ---------------------------------------------------------------- the weather at a place and a moment

## The weather at a place (x, y: the region's game units; z_m: height in metres) at a real moment (unix seconds).
static func at(zone_id: int, x: float, y: float, z_m: float, unix: float, cells := true) -> Dictionary:
	var reg := weather_region(zone_id)
	return at_gs(zone_id, reg, x, y, z_m, game_s(unix), cells, [])


## All continuous: cover, rain, snow, wind, mist, fog, valley (still-night fog in the hollows), sea, deck (the hill
## fog), base, cap, bolt, temp (C), cell, thunder, severe, storm, conv; the kind; the system and the day's hours.
static func at_gs(zone_id: int, reg: int, x: float, y: float, z_m: float, gs: float, cells := true, mix: Array = []) -> Dictionary:
	var w := wx()
	var hours := gs / 3600.0
	var day := floorf(hours / 24.0)
	var hour := hours - day * 24.0
	var doy := int(day) - int(floorf(day / 365.0)) * 365
	var doy_f := float(doy) + hour / 24.0
	var sh := local_h(gs, x, y)
	var a := air(reg, sh)
	var rm := realm(reg)
	var cl := clim(mix if not mix.is_empty() else climate_mix(zone_id, x, y))
	var rs := sun_hours(reg, doy_f)
	var rise := float(rs[0])
	var set_ := float(rs[1])
	var t_mean := month_val(doy_f, rm.t)
	var t_range := month_val(doy_f, rm.dr)
	var warm := clampf((t_mean - 4.0) / 12.0, 0.0, 1.0)
	var cover := float(a.cover)
	var conv := conv_now(a, hour, rise, set_, warm) * float(cl.conv)
	cover = clampf(cover + 0.35 * conv * (1.0 - cover), 0.0, 1.0)
	var rng := t_range * (1.0 - 0.6 * cover) * (1.0 - 0.45 * float(cl.mar))
	var diurnal := 0.5 * rng * cos(TAU * (hour - 15.0) / 24.0)
	var night := 1.0 if (hour < rise or hour >= set_) else 0.0
	var t_air := float(a.t)
	if int(a.type) == 9:
		t_air *= 0.4 + 0.6 * (1.0 - warm)
	if int(a.type) == 8:
		t_air *= 0.3 + 0.7 * warm
	var lapse := float(w.lapse)
	var temp := t_mean + t_air + float(cl.t) + diurnal - lapse * (z_m - float(w.ref_h)) / 100.0
	temp -= night * (1.0 - cover) * clampf(1.2 - float(a.wind) * 0.6, 0.0, 1.0) * 2.5
	var patch := vnoise(reg, x - _dx * _speed * gs, y - _dy * _speed * gs, 26000.0, 7)
	var rain := float(a.rain) * float(cl.wet)
	if int(a.type) in [3, 6]:
		rain *= _smooth(0.35, 0.75, patch) * 1.6
	else:
		rain *= 0.8 + 0.4 * patch
	var cell := 0.0
	var thunder := 0.0
	if cells:
		for cc in _cells(reg, x, y, gs, 0.0, cl, rise, set_, warm):
			var dd := sqrt((float(cc[0]) - x) * (float(cc[0]) - x) + (float(cc[1]) - y) * (float(cc[1]) - y))
			var infl := clampf((float(cc[2]) - dd) / (float(cc[2]) * 0.6), 0.0, 1.0) * float(cc[3])
			if infl > cell:
				cell = infl
				thunder = infl if int(cc[4]) != 0 else 0.0
	rain = maxf(rain, cell * (0.55 + 0.45 * conv))
	cover = maxf(cover, cell * 0.95)
	var bolt := maxf(float(a.bolt) * warm * 1.4, thunder * (1.0 if warm > 0.3 else 0.3))
	var snowf := 1.0 - _smooth(0.0, 2.5, temp)
	snowf *= 1.0 - float(cl.snowless)
	var snow := rain * snowf
	rain = rain * (1.0 - snowf)
	var wind := float(a.wind) * float(cl.wind) * (1.0 + clampf((z_m - float(w.ref_h)) / 400.0, -0.2, 0.6))
	var fog := float(a.fog) * float(cl.fog) * (0.55 + 0.9 * vnoise(reg, x, y, 18000.0, 9))
	var dayk := _smooth(rise + 1.0, rise + 5.0, hour) * (1.0 - _smooth(set_ - 3.0, set_, hour))
	fog *= 1.0 - 0.6 * dayk * (0.35 + 0.65 * warm) * (1.0 - 0.5 * float(cl.mar))
	var moist := clampf(0.35 + 0.4 * (1.0 - warm) + 0.5 * rain, 0.0, 1.0)
	var calm := clampf(1.3 - float(a.wind), 0.0, 1.0)
	var clear := clampf(1.0 - float(a.cover) * 1.2, 0.0, 1.0)
	var night_len := 24.0 - (set_ - rise)
	var since_set := hour - set_
	if since_set < 0.0:
		since_set += 24.0
	var ftime := 0.0
	if hour >= set_ or hour < rise:
		ftime = _smooth(1.5, night_len - 0.5, since_set)
	elif hour < rise + 3.0:
		ftime = 1.0 - _smooth(rise + 0.5, rise + 3.0, hour)
	var night_k := u01(reg, int(floorf((hours - 12.0) / 24.0)), 37)
	var valley := calm * clear * ftime * moist * float(cl.fog) * (0.4 + 0.9 * night_k)
	if int(a.type) == 9:
		valley *= 1.3
	valley = clampf(valley, 0.0, 1.0)
	var sea := float(cl.mar) * clampf(float(a.fog) * 1.6 + (0.5 if int(a.type) in [3, 6] else 0.0) * warm + valley * 0.6, 0.0, 1.0)
	var deck := clampf((1.0 - float(a.base)) * float(a.cover) * 1.1 + fog * 0.4, 0.0, 1.0) * (0.6 + 0.4 * float(cl.fog))
	var cap := clampf((rain + snow) * 0.7 + (0.25 if wind > 2.0 else 0.0), 0.0, 1.0) * (1.0 if float(a.cover) > 0.6 else 0.4)
	var mist := clampf(fog + 0.35 * rain * (1.0 - snowf) * (1.0 if int(a.type) in [3, 6] else 0.3) + 0.5 * snow * _smooth(1.5, 3.0, wind), 0.0, 1.0)
	var severe := float(a.severe)
	if int(a.type) == 8:
		severe = severe * cell
	var storm := clampf(cover * 0.45 + rain * 0.35 + snow * 0.25 + bolt * 0.3 + (wind - 1.5) * 0.12, 0.0, 1.0)
	var out := {"cover": cover, "rain": rain, "snow": snow, "wind": wind, "mist": mist, "fog": fog, "valley": valley,
			"sea": sea, "deck": deck, "base": float(a.base), "cap": cap, "bolt": bolt, "temp": temp, "cell": cell,
			"thunder": thunder, "severe": severe, "storm": storm, "conv": conv, "type": int(a.type),
			"inten": float(a.inten), "sys": a.sys, "hour": hour, "rise": rise, "set": set_, "doy": doy}
	out.kind = kind_of(out)
	out.wind_az = float(WIND_TO[int(a.type)])          # (the client's: where the wind blows to, x east / y south)
	return out


## The weather's name (KINDS index).
static func kind_of(w: Dictionary) -> int:
	if float(w.severe) > 0.5:
		return 13 if float(w.wind) > 2.8 and float(w.bolt) < 0.3 else 12
	if float(w.snow) > 0.05 and float(w.snow) >= float(w.rain):
		if float(w.snow) > 0.6 and float(w.wind) > 2.3:
			return 10
		return 9 if float(w.snow) > 0.3 else 8
	if float(w.rain) > 0.07:
		if float(w.bolt) > 0.25 or float(w.thunder) > 0.3:
			return 7
		if float(w.wind) > 2.6:
			return 11
		if float(w.cell) > 0.25:
			return 5
		return 6 if float(w.rain) > 0.35 else 4
	if float(w.wind) > 2.8:
		return 11
	if maxf(float(w.mist), float(w.valley)) > 0.5:
		return 3
	if float(w.cover) > 0.72:
		return 2
	return 1 if float(w.cover) > 0.3 else 0


# ---------------------------------------------------------------- the ground: snow lying, wet

## {snow (0..1 lying), wet (0..1)} in a zone at a height (m): worked out two hours at a time (kept per zone and per 25 m
## of height), looking back far enough that the deepest snow has melted.
static func ground(zone_id: int, z_m: float, unix: float) -> Dictionary:
	var reg := weather_region(zone_id)
	var hb := int(floorf(game_s(unix) / 7200.0))
	var band := int(floorf(z_m / 25.0))
	var lo := _ground_band(zone_id, reg, band, hb)
	var hi := _ground_band(zone_id, reg, band + 1, hb)
	var f := (z_m - float(band) * 25.0) / 25.0
	return {"snow": lerpf(lo[0], hi[0], f), "wet": lerpf(lo[1], hi[1], f)}


## The snow lying (0..1) where the snow map wants it (a zone and a height).
static func snow_cover(zone_id: int, z_m: float, unix: float) -> float:
	return float(ground(zone_id, z_m, unix).snow)


static func _ground_band(zone_id: int, reg: int, band: int, hb: int) -> Array:
	var key := "%d:%d" % [zone_id, band]
	var back := int(float(wx().ground_back_h) / 2.0)
	var c = _ground.get(key)
	var r := zone_rect(zone_id)
	var cx := float(r[0]) + float(r[2]) * 0.5 if not r.is_empty() else 0.0
	var cy := float(r[1]) + float(r[3]) * 0.5 if not r.is_empty() else 0.0
	if c == null or hb < int(c[0]) or hb - int(c[0]) > back:
		c = [hb - back, 0.0, 0.0, climate_mix(zone_id, cx, cy)]
	while int(c[0]) < hb:
		c[0] = int(c[0]) + 1
		var w := at_gs(zone_id, reg, cx, cy, float(band) * 25.0, float(c[0]) * 7200.0 + 3600.0, false, c[3])
		var snow := float(c[1])
		var wet := float(c[2])
		var fall := float(w.snow) + float(w.conv) * 0.25 * (1.0 if float(w.temp) < 1.0 else 0.0)
		snow += fall * 0.1
		if float(w.temp) > 0.0:
			var sun := (1.0 - float(w.cover)) * (1.0 if (float(w.hour) > float(w.rise) and float(w.hour) < float(w.set)) else 0.0)
			snow -= 0.012 * float(w.temp) + 0.06 * float(w.rain) + 0.008 * sun
		snow = clampf(snow, 0.0, 1.0)
		wet += float(w.rain) * 0.6 + float(w.mist) * 0.04
		var dry := 0.07 * (1.0 + maxf(float(w.temp), 0.0) / 12.0) * (1.0 + (1.0 - float(w.cover)) * 0.8) * (0.6 + 0.2 * float(w.wind))
		wet = clampf(wet - dry, 0.0, 1.0)
		c[1] = snow
		c[2] = wet
	if _ground.size() > 256:
		_ground.clear()
	_ground[key] = c
	return [float(c[1]), float(c[2])]


# ---------------------------------------------------------------- forecasts (the calendar, /weather)

## The next day at a place, every three hours: [{gs, kind, temp, rain, snow, wind, type}], from now.
static func forecast(zone_id: int, x: float, y: float, z_m: float, unix: float, hours := 27.0, step := 3.0) -> Array:
	var reg := weather_region(zone_id)
	var gs := game_s(unix)
	var mix := climate_mix(zone_id, x, y)
	var out := []
	var t := 0.0
	while t <= hours:
		var w := at_gs(zone_id, reg, x, y, z_m, gs + t * 3600.0, false, mix)
		out.append({"gs": gs + t * 3600.0, "kind": int(w.kind), "temp": float(w.temp), "rain": float(w.rain),
				"snow": float(w.snow), "wind": float(w.wind), "type": int(w.type), "conv": float(w.conv)})
		t += step
	return out


const PHRASE := ["clear skies", "fair weather", "cloud thickening", "mist", "drizzle", "showers", "rain",
		"thunderstorms", "snow flurries", "snow", "a blizzard", "a gale", "a severe storm", "a storm-force gale"]


## What sort of weather a kind is, for telling one spell from the next: 0 dry, 1 fog, 2 wet, 3 stormy, 4 snowy.
static func kind_group(k: int) -> int:
	if k in [0, 1, 2]:
		return 0
	if k == 3:
		return 1
	if k in [4, 5, 6]:
		return 2
	if k in [8, 9, 10]:
		return 4
	return 3


## The part of the day an hour falls in, from now (hour of day now, hours ahead): "this afternoon", "tonight",
## "tomorrow morning" ...
static func when_text(now_hour: float, ahead: float) -> String:
	var at := now_hour + ahead
	var day := int(floorf(at / 24.0))
	var h := at - float(day) * 24.0
	var part := "morning" if h >= 5.0 and h < 12.0 else ("afternoon" if h >= 12.0 and h < 17.0 else ("evening" if h >= 17.0 and h < 21.0 else "night"))
	if ahead < 1.5:
		return "soon"
	if day == 0:
		return "tonight" if part == "night" else "this " + part
	if day == 1 and part == "night" and h < 5.0 and now_hour >= 17.0:
		return "overnight"
	if day == 1 and part == "night" and h < 5.0:
		return "tonight"
	return ("tomorrow " + part) if part != "night" else "tomorrow night"


## A day's outlook where you stand: {now (kind), temp, high, low, lines: ["Rain moving in this evening.", ...],
## spans: [[kind, hours from now], ...]} - what the calendar shows and the folk (and bots) talk about.
static func outlook(zone_id: int, x: float, y: float, z_m: float, unix: float) -> Dictionary:
	var fc := forecast(zone_id, x, y, z_m, unix, 30.0, 1.5)
	if fc.is_empty():
		return {}
	var now_k := int(fc[0].kind)
	var hour := fmod(game_s(unix) / 3600.0, 24.0)
	var lines := []
	var spans := [[now_k, 0.0]]
	var g := kind_group(now_k)
	var hi := -999.0
	var lo := 999.0
	for i in fc.size():
		var e: Dictionary = fc[i]
		if float(i) * 1.5 <= 24.0:
			hi = maxf(hi, float(e.temp))
			lo = minf(lo, float(e.temp))
		var k := int(e.kind)
		var gk := kind_group(k)
		if gk != g or (gk == 3 and k != int(spans[-1][0])):
			# (a change that holds: at least two of the next three looks agree)
			var hold := 0
			for j in range(i, mini(i + 3, fc.size())):
				if kind_group(int(fc[j].kind)) == gk:
					hold += 1
			if hold < 2:
				continue
			spans.append([k, float(i) * 1.5])
			var w := when_text(hour, float(i) * 1.5)
			var txt := ""
			match gk:
				0:
					txt = ("Clearing " if k <= 1 else "Drying out ") + w
				1:
					txt = "Mist forming " + w
				2:
					txt = PHRASE[k].capitalize() + (" moving in " if g == 0 or g == 1 else " following ") + w
				3:
					txt = PHRASE[k].capitalize() + " " + w
				4:
					txt = PHRASE[k].capitalize() + " " + w
			lines.append(txt + ".")
			g = gk
			if lines.size() >= 3:
				break
	if lines.is_empty():
		lines.append("More of the same through tomorrow." if g != 0 else "Settled through tomorrow.")
	return {"now": now_k, "temp": float(fc[0].temp), "high": hi, "low": lo, "lines": lines, "spans": spans}


# ---------------------------------------------------------------- the look (the client's)

## The look where you stand, for the sky: the weather here, and the sky's front (the cover and storm six hours on and
## six hours ago here - what the sky shows coming in from the west and going away east).
static func now_look(zone_id: int, x: float, y: float, z_m: float, unix: float) -> Dictionary:
	var reg := weather_region(zone_id)
	var gs := game_s(unix)
	var mix := climate_mix(zone_id, x, y)
	var l := at_gs(zone_id, reg, x, y, z_m, gs, true, mix)
	var nx := at_gs(zone_id, reg, x, y, z_m, gs + 6.0 * 3600.0, false, mix)
	var pv := at_gs(zone_id, reg, x, y, z_m, gs - 6.0 * 3600.0, false, mix)
	var p1 := at_gs(zone_id, reg, x, y, z_m, gs - 3.0 * 3600.0, false, mix)
	l.here_cover = float(l.cover)
	l.here_storm = float(l.storm)
	l.next_cover = float(nx.cover)
	l.next_storm = float(nx.storm)
	l.next_bolt = float(nx.bolt)
	l.prev_cover = float(pv.cover)
	l.prev_storm = float(pv.storm)
	l.next_kind = int(nx.kind)
	l.f = 0.5
	l.severe_now = float(l.severe) > 0.5
	l.rainbow = 0.0
	l.was_rain = float(p1.rain)
	return l


## The weather before this one here (looking back up to a day, an hour at a time): what the HUD shows as "before".
static func prev_kind(zone_id: int, x: float, y: float, z_m: float, unix: float, now: int) -> int:
	var reg := weather_region(zone_id)
	var gs := game_s(unix)
	var mix := climate_mix(zone_id, x, y)
	return _last_other(zone_id, reg, x, y, z_m, gs, now, mix)


static func _last_other(zone_id: int, reg: int, x: float, y: float, z_m: float, gs: float, now: int, mix: Array) -> int:
	var t := 1.0
	while t <= 24.0:
		var k := int(at_gs(zone_id, reg, x, y, z_m, gs - t * 3600.0, false, mix).kind)
		if k != now:
			return k
		t += 1.0
	return now


## A kind held for previews (/weather preview, tests): its typical look.
static func look(kind: int) -> Dictionary:
	var base := {"cover": 0.1, "storm": 0.0, "rain": 0.0, "snow": 0.0, "mist": 0.0, "wind": 0.7, "bolt": 0.0, "severe": 0.0,
			"valley": 0.0, "sea": 0.0, "deck": 0.0, "cap": 0.0, "temp": 12.0, "base": 1.0}
	var set_ := [
		{},
		{"cover": 0.45, "wind": 1.0},
		{"cover": 0.9, "storm": 0.3, "wind": 1.1, "deck": 0.3},
		{"cover": 0.7, "storm": 0.15, "mist": 1.0, "wind": 0.4, "valley": 0.8, "deck": 0.6, "sea": 0.8, "base": 0.2},
		{"cover": 0.95, "storm": 0.35, "rain": 0.22, "mist": 0.45, "wind": 0.9, "deck": 0.6, "base": 0.25},
		{"cover": 0.65, "storm": 0.35, "rain": 0.7, "mist": 0.1, "wind": 1.3, "cap": 0.4},
		{"cover": 0.97, "storm": 0.6, "rain": 0.75, "mist": 0.25, "wind": 1.5, "cap": 0.5, "deck": 0.4},
		{"cover": 1.0, "storm": 0.92, "rain": 0.95, "mist": 0.2, "wind": 2.0, "bolt": 0.7, "cap": 0.5},
		{"cover": 0.8, "storm": 0.25, "snow": 0.3, "mist": 0.1, "wind": 1.0, "temp": -2.0},
		{"cover": 0.95, "storm": 0.45, "snow": 0.75, "mist": 0.3, "wind": 1.2, "temp": -4.0, "cap": 0.5},
		{"cover": 1.0, "storm": 0.85, "snow": 1.0, "mist": 0.75, "wind": 3.0, "temp": -9.0, "cap": 0.85},
		{"cover": 0.95, "storm": 0.55, "rain": 0.55, "mist": 0.1, "wind": 3.0, "cap": 0.5},
		{"cover": 1.0, "storm": 1.0, "rain": 1.0, "mist": 0.25, "wind": 3.4, "bolt": 1.0, "severe": 1.0, "cap": 0.6},
		{"cover": 1.0, "storm": 0.8, "rain": 0.85, "mist": 0.2, "wind": 4.2, "bolt": 0.15, "severe": 1.0, "cap": 0.6},
	]
	var k := clampi(kind, 0, set_.size() - 1)
	for key in set_[k]:
		base[key] = set_[k][key]
	base.kind = k
	return base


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
