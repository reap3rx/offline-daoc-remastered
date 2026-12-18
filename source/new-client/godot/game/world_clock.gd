extends RefCounted
## The world's calendar and clock (owner 2026-11-29: "a true 365 day calendar, with realm specific dates", "real world
## day lengths", the moon on its monthly cycle, the stars turning with the night). Worked out from the real clock - the
## same here and on the server (DOL.GS.WorldCalendar, the same table: content/weather/weather-climates.json) - so the
## date and hour are the same on every computer and carry on across restarts.
##   - a game day is 53 min 20 s of real time (the clock runs 27 times as fast), a year 365 days (about 13.5 real days)
##   - the sun rises and sets as it does at the realm's latitude through the year (Hibernia 53.5 N: 7.5 hours of light
##     at midwinter, 17 at midsummer; Midgard 60 N: 6 to 19), at clock times kept to the sun (noon is 12:00)
##   - the moon goes round in 29.5 game days, rising and setting with its phase; the stars turn with the hour and year

const PATH := "res://content/weather/weather-climates.json"
const MONTH_DAYS := [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
const OBL := 0.40910517666747087            # 23.44 degrees

## the month and weekday names, and the feast days, of each realm
const MONTHS := {
	"hib": ["Eanáir", "Feabhra", "Márta", "Aibreán", "Bealtaine", "Meitheamh", "Iúil", "Lúnasa", "Meán Fómhair",
			"Deireadh Fómhair", "Samhain", "Nollaig"],
	"alb": ["Aftera Yule", "Solmonath", "Hrethmonath", "Eostremonath", "Thrimilce", "Aerra Litha", "Aftera Litha",
			"Weodmonath", "Haligmonath", "Winterfylleth", "Blotmonath", "Aerra Yule"],
	"mid": ["Torsmånad", "Göjemånad", "Vårmånad", "Gräsmånad", "Blomstermånad", "Sommarmånad", "Hömånad",
			"Skördemånad", "Höstmånad", "Slaktmånad", "Vintermånad", "Julmånad"],
}
const WEEKDAYS := {
	"hib": ["Dé Luain", "Dé Máirt", "Dé Céadaoin", "Déardaoin", "Dé hAoine", "Dé Sathairn", "Dé Domhnaigh"],
	"alb": ["Monandaeg", "Tiwesdaeg", "Wodnesdaeg", "Thunresdaeg", "Frigedaeg", "Saeternesdaeg", "Sunnandaeg"],
	"mid": ["Mánadagr", "Týsdagr", "Óðinsdagr", "Þórsdagr", "Frjádagr", "Laugardagr", "Sunnudagr"],
}
## [month (1-12), day, name]
const FEASTS := {
	"hib": [[2, 1, "Imbolc"], [3, 20, "Equinox"], [5, 1, "Bealtaine"], [6, 21, "Midsummer"], [8, 1, "Lúnasa"],
			[9, 22, "Equinox"], [11, 1, "Samhain"], [12, 21, "Midwinter"]],
	"alb": [[2, 2, "Candlemas"], [3, 20, "Eostre"], [5, 1, "May Day"], [6, 21, "Midsummer"], [8, 1, "Lammas"],
			[9, 29, "Michaelmas"], [10, 31, "Hallows Eve"], [12, 21, "Yule"]],
	"mid": [[2, 2, "Dísablót"], [3, 20, "Equinox"], [4, 30, "Valborg"], [6, 21, "Midsommar"], [8, 1, "Freysblót"],
			[10, 14, "Winter Nights"], [12, 21, "Jól"]],
}

## Meteor showers (owner 2026-11-29: "if we can see the meteor showers in the sky that would be awesome, and maybe the
## calendar can let you know when they're likely"): the real ones, on their real dates - [name, doy of the peak (0 = 1
## January), how strong at its peak (1 = the Perseids), how many days either side it builds and fades, the radiant's
## right ascension (hours) and declination (degrees)]. Around the peak, on a dark clear night, shooting stars come far
## more often, streaking away from the radiant (sky_system.gd).
const SHOWERS := [
	["Quadrantids", 2, 0.8, 0.7, 15.3, 49.0],
	["Lyrids", 111, 0.3, 1.2, 18.1, 34.0],
	["Eta Aquariids", 125, 0.2, 2.5, 22.5, -1.0],
	["Perseids", 223, 1.0, 2.5, 3.2, 58.0],
	["Orionids", 293, 0.35, 2.0, 6.3, 16.0],
	["Leonids", 320, 0.25, 1.2, 10.2, 22.0],
	["Geminids", 347, 1.1, 1.6, 7.5, 33.0],
]
## The first days of the seasons (the equinoxes and solstices): [doy, season (0 spring .. 3 winter), name]
const SEASON_DAYS := [[78, 0, "First day of spring (the equinox)"], [171, 1, "First day of summer (midsummer, the longest day)"],
		[264, 2, "First day of autumn (the equinox)"], [354, 3, "First day of winter (midwinter, the shortest day)"]]
const WEEKDAYS_SHORT := {
	"hib": ["Lu", "Má", "Cé", "Dé", "Ao", "Sa", "Do"],
	"alb": ["Mo", "Ti", "Wo", "Th", "Fr", "Sa", "Su"],
	"mid": ["Má", "Tý", "Óð", "Þó", "Fr", "La", "Su"],
}
const MOON_NAMES := ["New moon", "Waxing crescent", "First quarter", "Waxing gibbous", "Full moon", "Waning gibbous",
		"Last quarter", "Waning crescent"]

## How far the world's clock runs ahead of the real one, in real seconds: resting at a campfire, a GM's /time. The
## server keeps it (DOL.GS.WorldCalendar.OffsetS) and sends it ("#WCLK|s", "#REST|s|..."); everything here takes the
## world's time, so it moves the date, the sky and the weather together.
static var offset_s := 0.0

static var _d := {}


## The world's clock now (Unix seconds): the real one plus the offset.
static func now() -> float:
	return Time.get_unix_time_from_system() + offset_s


static func data() -> Dictionary:
	if _d.is_empty():
		var j = JSON.parse_string(FileAccess.get_file_as_string(PATH)) if FileAccess.file_exists(PATH) else null
		_d = j if j is Dictionary else {}
		if not _d.has("clock"):
			_d["clock"] = {"epoch_unix": 1796014800, "epoch_game_s": 28792800, "rate": 27, "front_units_s": 60,
					"synodic": 29.530588, "new_moon_day": 320.0, "lat": {"alb": 52.0, "mid": 60.0, "hib": 53.5, "other": 53.0}}
	return _d


static func clock() -> Dictionary:
	return data().clock


## Game seconds since the first day of year 0, at a real time.
static func game_s(unix: float) -> float:
	var c := clock()
	return float(c.epoch_game_s) + (unix - float(c.epoch_unix)) * float(c.rate)


## {year, doy (0-364), month (0-11), day (1-31), hour (0-24), dayno, weekday (0-6)}
static func date_of(unix: float) -> Dictionary:
	var g := game_s(unix)
	var day := int(floor(g / 86400.0))
	var year := int(floor(float(day) / 365.0))
	var doy := day - year * 365
	var m := 0
	var dd := doy
	while dd >= int(MONTH_DAYS[m]):
		dd -= int(MONTH_DAYS[m])
		m += 1
	return {"year": year, "doy": doy, "month": m, "day": dd + 1, "hour": (g - float(day) * 86400.0) / 3600.0,
			"dayno": day, "weekday": posmod(day, 7)}


static func lat(realm: String) -> float:
	var l: Dictionary = clock().get("lat", {})
	return float(l.get(realm, l.get("other", 53.0)))


static func sun_lon(doy_f: float) -> float:
	return TAU * (doy_f - 79.0) / 365.0


static func declination(doy_f: float) -> float:
	return asin(sin(OBL) * sin(sun_lon(doy_f)))


## [sunrise, sunset] clock hours at a latitude on a day (the sun's top edge on the horizon, with the air's bending).
static func daylight(lat_deg: float, doy_f: float) -> Array:
	var phi := deg_to_rad(lat_deg)
	var dec := declination(doy_f)
	var c := (sin(deg_to_rad(-0.833)) - sin(phi) * sin(dec)) / (cos(phi) * cos(dec))
	var h0 := rad_to_deg(acos(clampf(c, -1.0, 1.0))) / 15.0
	return [12.0 - h0, 12.0 + h0]


## The moon's phase: 0 new, 0.25 first quarter, 0.5 full, 0.75 last quarter.
static func moon_phase(unix: float) -> float:
	var c := clock()
	return fposmod((game_s(unix) / 86400.0 - float(c.new_moon_day)) / float(c.synodic), 1.0)


## A body's direction (x east, y up, z south - north is -Z) from its hour angle and declination.
static func sky_dir(ha: float, dec: float, lat_deg: float) -> Vector3:
	var phi := deg_to_rad(lat_deg)
	var P := Vector3(0.0, sin(phi), -cos(phi))
	var M := Vector3(0.0, cos(phi), sin(phi))
	var W := Vector3(-1.0, 0.0, 0.0)
	return (M * (cos(dec) * cos(ha)) + W * (cos(dec) * sin(ha)) + P * sin(dec)).normalized()


## {sun, moon (directions), phase, lst (sidereal hours, for the stars), rise, set, solar (the hour as the old sky reads
## it: 6 at sunrise, 12 at noon, 18 at sunset), date}
static func sky_at(unix: float, lat_deg: float) -> Dictionary:
	var d := date_of(unix)
	var doy_f := float(d.doy) + float(d.hour) / 24.0
	var ha := (float(d.hour) - 12.0) / 24.0 * TAU
	var ls := sun_lon(doy_f)
	var ph := moon_phase(unix)
	var rs := daylight(lat_deg, doy_f)
	return {
		"sun": sky_dir(ha, asin(sin(OBL) * sin(ls)), lat_deg),
		"moon": sky_dir(ha - TAU * ph, asin(sin(OBL) * sin(ls + TAU * ph)), lat_deg),
		"phase": ph,
		"lst": fposmod((float(d.hour) - 12.0) + (doy_f - 79.0) * 24.0 / 365.0, 24.0),
		"rise": rs[0], "set": rs[1],
		"solar": solar_hour(float(d.hour), rs[0], rs[1]),
		"date": d,
	}


static func solar_hour(hour: float, rise: float, set_: float) -> float:
	if hour >= rise and hour < set_:
		return 6.0 + 12.0 * (hour - rise) / (set_ - rise)
	var night := 24.0 - (set_ - rise)
	var since := fposmod(hour - set_, 24.0)
	return fposmod(18.0 + 12.0 * since / night, 24.0)


## The season for the look of things (0 spring .. 3 winter), by month: Mar-May, Jun-Aug, Sep-Nov, Dec-Feb.
static func season_of(month: int) -> int:
	return [3, 3, 0, 0, 0, 1, 1, 1, 2, 2, 2, 3][clampi(month, 0, 11)]


## "Dé Luain, 30th of Samhain" / "2:24 PM"
static func date_text(d: Dictionary, realm: String) -> String:
	var r := realm if MONTHS.has(realm) else "hib"
	var day := int(d.day)
	var suf := "th"
	if day % 100 < 11 or day % 100 > 13:
		suf = ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][day % 10]
	return "%s, %d%s of %s" % [WEEKDAYS[r][int(d.weekday)], day, suf, MONTHS[r][int(d.month)]]


static func time_text(hour: float) -> String:
	var h := int(floor(hour))
	var m := int(floor((hour - float(h)) * 60.0))
	var h12 := h % 12
	if h12 == 0:
		h12 = 12
	return "%d:%02d %s" % [h12, m, "AM" if h < 12 else "PM"]


## The feast on this day, or "".
static func feast(d: Dictionary, realm: String) -> String:
	for f in FEASTS.get(realm, FEASTS.hib):
		if int(f[0]) == int(d.month) + 1 and int(f[1]) == int(d.day):
			return String(f[2])
	return ""


## The world's Unix time at an hour of a day of the calendar (the inverse of date_of).
static func unix_at(dayno: int, hour: float) -> float:
	var c := clock()
	return float(c.epoch_unix) + (float(dayno) * 86400.0 + hour * 3600.0 - float(c.epoch_game_s)) / float(c.rate)


static func month_start(month: int) -> int:
	var d := 0
	for m in clampi(month, 0, 11):
		d += int(MONTH_DAYS[m])
	return d


static func moon_name(phase: float) -> String:
	return MOON_NAMES[int(floor(fposmod(phase + 1.0 / 16.0, 1.0) * 8.0)) % 8]


## A meteor shower's strength on a night (0 none .. about 1.1 the Geminids' peak): [strength, the shower] - the
## strongest one under way.
static func shower_at(doy_f: float) -> Array:
	var best := [0.0, []]
	for sh in SHOWERS:
		var dd := fposmod(doy_f - float(sh[1]) + 182.5, 365.0) - 182.5
		var a := float(sh[2]) * exp(-pow(dd / float(sh[3]), 2.0))
		if a > float(best[0]):
			best = [a, sh]
	return best


## What happens on a day of the calendar, for the map's calendar: [[kind, text], ...] - kind "season" (with the season
## as "season0".."season3"), "feast", "full", "new", "shower" (the peak) or "shower_near" (a good night either side).
static func day_events(year: int, doy: int, realm: String) -> Array:
	var out := []
	var dayno := year * 365 + doy
	var d := {"month": 0, "day": 1}
	var m := 0
	var dd := doy
	while dd >= int(MONTH_DAYS[m]):
		dd -= int(MONTH_DAYS[m])
		m += 1
	d.month = m
	d.day = dd + 1
	for sd in SEASON_DAYS:
		if int(sd[0]) == doy:
			out.append(["season%d" % int(sd[1]), String(sd[2])])
	var f := feast(d, realm)
	if f != "" and not (not out.is_empty() and f in ["Equinox", "Midsummer", "Midwinter"]):
		out.append(["feast", f])                          # (an equinox or solstice is already the season's first day)
	var p0 := moon_phase(unix_at(dayno, 0.0))
	var p1 := p0 + 1.0 / float(clock().synodic)
	if p0 < 0.5 and p1 >= 0.5:
		out.append(["full", "Full moon"])
	elif p1 >= 1.0:
		out.append(["new", "New moon"])
	# the wonders the calendar knows ahead (RealmPhenomena.cs): an eclipse at midday, a blood moon, the northern lights
	# over Midgard; and on full-moon nights the faerie rings of Hibernia, Albion's ghost knights
	if eclipse_day(dayno):
		out.append(["eclipse", "An eclipse of the sun at midday"])
	if blood_moon(dayno):
		var put := false
		for i in out.size():
			if String(out[i][0]) == "full":
				out[i] = ["blood", "Full moon - a blood moon tonight: the dead grow stronger"]
				put = true
		if not put:
			out.append(["blood", "A blood moon tonight: the dead grow stronger"])
	elif full_night(dayno):
		if realm == "hib":
			out.append(["wonder", "Faerie rings may spring up under tonight's full moon"])
		elif realm == "alb":
			out.append(["wonder", "Ghost knights may ride Salisbury Plains under tonight's full moon"])
	if realm == "mid" and aurora(dayno) > 0.0:
		out.append(["aurora", "Northern lights likely tonight, if the sky is clear"])
	for sh in SHOWERS:
		var off := int(round(fposmod(float(doy) - float(sh[1]) + 182.5, 365.0) - 182.5))
		if off == 0:
			out.append(["shower", "The %s peak tonight: watch for shooting stars after dark" % String(sh[0])])
		elif absi(off) <= int(ceil(float(sh[3]) * 0.6)) and float(sh[2]) >= 0.3:
			out.append(["shower_near", "The %s: more shooting stars than usual tonight" % String(sh[0])])
	return out


# ---------------------------------------------------------------- the wonders on the calendar (RealmPhenomena.cs has the same)

## (the integer hash the weather uses - WeatherModel.cs H32 / U01, weather_model.gd)
const M32 := 0xFFFFFFFF


static func _h32(x: int) -> int:
	x &= M32
	x ^= x >> 16
	x = ((x * (0x7feb352d & 0xFFFF)) + (((x * (0x7feb352d >> 16)) & 0xFFFF) << 16)) & M32
	x ^= x >> 15
	x = ((x * (0x846ca68b & 0xFFFF)) + (((x * (0x846ca68b >> 16)) & 0xFFFF) << 16)) & M32
	x ^= x >> 16
	return x


static func u01(a: int, b: int, c: int) -> float:
	return float(_h32((a & M32) ^ _h32((b & M32) ^ _h32(c & M32)))) / 4294967296.0


## The night a moment belongs to: from one noon to the next (the number of the day whose evening it is).
static func night_no(unix: float) -> int:
	return int(floor(game_s(unix) / 86400.0 - 0.5))


static func full_night(night: int) -> bool:
	return absf(moon_phase(unix_at(night + 1, 0.0)) - 0.5) <= 0.5 / float(clock().synodic)


static func new_moon_day(day: int) -> bool:
	var ph := moon_phase(unix_at(day, 12.0))
	return minf(ph, 1.0 - ph) <= 0.5 / float(clock().synodic)


## Blood moons (owner 2026-11-30, "blood moons and the like"): some full moons; the dead are stronger that night.
static func blood_moon(night: int) -> bool:
	return full_night(night) and u01(night, 901, 7) < 0.25


## Eclipses of the sun: some new moons, at midday.
static func eclipse_day(day: int) -> bool:
	return new_moon_day(day) and u01(day, 902, 7) < 0.3


## How much of the sun the moon covers (0 .. 1 at midday of an eclipse day).
static func eclipse_at(unix: float) -> float:
	var d := date_of(unix)
	if not eclipse_day(int(d.dayno)):
		return 0.0
	return clampf(1.0 - absf(float(d.hour) - 12.0) / 1.1, 0.0, 1.0)


const AURORA_CHANCE := [0.45, 0.4, 0.3, 0.15, 0.0, 0.0, 0.0, 0.05, 0.2, 0.3, 0.4, 0.45]


## The northern lights' strength on a night (0 none, 0.55 .. 1): Midgard's winter nights, some of them.
static func aurora(night: int) -> float:
	var doy := posmod(night, 365)
	var m := 0
	while doy >= int(MONTH_DAYS[m]):
		doy -= int(MONTH_DAYS[m])
		m += 1
	return 0.55 + 0.45 * u01(night, 904, 7) if u01(night, 903, 7) < float(AURORA_CHANCE[m]) else 0.0


## (claude 2026-12-11, bug doc: northern lights) The northern lights further south - Albion's and Hibernia's northernmost
## zones (SkySystem.AURORA_SOUTH_ZONES): only in the winter months (November - February), on about a third of
## Midgard's aurora nights, and fainter (0.6 of Midgard's that night) - a rare treat low in the north.
const AURORA_SOUTH_MONTHS := [10, 11, 0, 1]


static func aurora_south(night: int) -> float:
	var doy := posmod(night, 365)
	var m := 0
	while doy >= int(MONTH_DAYS[m]):
		doy -= int(MONTH_DAYS[m])
		m += 1
	if not (m in AURORA_SOUTH_MONTHS) or u01(night, 905, 7) >= 0.35:
		return 0.0
	return aurora(night) * 0.6


## Fireflies (owner 2026-11-30: "only appear in months you'd expect them, so like the late spring to summer months"):
## from mid-May, most through June and July, gone by mid-September.
static func firefly_season(doy_f: float) -> float:
	return smoothstep(125.0, 150.0, doy_f) * (1.0 - smoothstep(228.0, 258.0, doy_f))
