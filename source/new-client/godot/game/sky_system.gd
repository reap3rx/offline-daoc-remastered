class_name SkySystem
extends Node3D
## Day/night, sky dome, lighting, fog and weather for a zone, driven by the client's sky_*.dat (via
## pipeline/build_sky.py -> content/sky/<sky>.json) and the client's world clock:
##   - one game day = 24 game hours; daytime (06:00-18:00) runs at WORLD_DAY_INCREMENT (24) x real time and night
##     (18:00-06:00) 25% faster, so a full day/night is 30 + 24 = 54 real minutes (server DayNightCycleTimer data)
##   - dawn / day / dusk / night colour sets for ambient light, sun light, distance fog, sky rings and cloud rings,
##     each with a clear and a stormy version, blended by time of day and storm level
##   - the weather from WeatherModel (systems on the game clock - the same as the server's); rain from [rain]
## Gap-fills (mine, not in the files): how the four colour sets blend across the hours, light strength scaling to
## Godot units, rain drawn as thin streak particles, storm ramp time.

const DAY_INCREMENT := 24.0            # world_day_increment in the 1.65 world's server properties
var day_increment := DAY_INCREMENT     # the clock's speed: the server's own (its Time packet) when it sends one
const NIGHT_FACTOR := 1.25             # night runs 25% faster than day
const LIGHT_SCALE := 1.75              # client light amounts (0..1) to Godot light energy
const AMBIENT_SCALE := 1.4
const UNITS := 0.025                   # DAoC units to metres
# when each colour set is at full strength (game hours); between keys the neighbouring sets cross-fade
const PHASE_KEYS := [[0.0, "night"], [4.5, "night"], [6.0, "dawn"], [7.5, "day"], [16.5, "day"], [18.0, "dusk"],
		[19.5, "night"], [24.0, "night"]]

var zone: ZoneLoader
var region: RegionWorld                # seamless zones: every loaded zone gets the night lights and water light
var sky_name := ""
var data: Dictionary
var game_seconds := 10.0 * 3600.0      # time of day in game seconds
var time_scale := 1.0                  # test speed-up on top of the client's rates
var storm := 0.0                       # current storm level 0..1
var storm_target := 0.0
var storm_forced := -1.0               # tests: -1 = let the storm system decide
var server_driven := false             # (no longer used: the weather is WeatherModel's, the same as the server's)
## The world's weather (WeatherModel, owner 2026-11-29): the look where you stand, worked out from the real clock and
## your place - the same sky the server's bots see. Tests: wx_forced a kind, season_forced a season, wx_shift hours on.
var wx := {}
var wx_forced := -1
var season_forced := -1
var snow_forced := -1.0
var wx_shift := 0.0
var _wx_left := 0.0
var _snow_left := 0.0
var snow_cover := 0.0
var _snow_target := 0.0
# the snow map (cloud_shade.gdshaderinc snow_at): the snow lying at points SNOW_MAP_M / SNOW_MAP_N apart round you
const SNOW_MAP_N := 40
const SNOW_MAP_M := 8000.0
var _sm_tex: ImageTexture
var _sm_now: Array[Vector4] = []        # shown (x -1: not yet - takes its value at once): (snow, per m up, per m down, height)
var _sm_want: Array[Vector4] = []       # worked out
var _sm_centre := Vector2.INF            # the map's middle in the region's game units (on its own grid)
var _sm_left := 0.0
var _sm_max := 0.0
var _sm_f := -1.0
var _sm_rect := Vector4.ZERO
var _snow_set := -1.0
var _season_set := Vector4(-1, -1, -1, -1)
static var _zone_index := {}
const WeatherModel := preload("res://game/weather_model.gd")
const Clock := preload("res://game/world_clock.gd")
const LowCloudsS := preload("res://game/world/low_clouds.gd")   # low clouds and valley fog (owner 2026-12-17)
const TreeSwapS := preload("res://game/tree_swap.gd")
const SnowPrintsS := preload("res://game/world/snow_prints.gd")
const ShelterS := preload("res://game/world/shelter.gd")
var shelter: Node3D = null
var snow_prints: Node3D = null
var _snow_seasonal := -1
var low_clouds: Node3D
## The world's calendar (Clock, owner 2026-11-29): the hour and date come from the real clock, the same everywhere;
## _shift_s moves this client's clock for tests (set_hour, set_date) and /weather preview of the time.
var _shift_s := 0.0
var sky_now := {}                      # Clock.sky_at: sun and moon, phase, sidereal time, sunrise and sunset, date
var _steam := 0.0                      # mist rising from wet ground after a summer storm
var _was_rain := 0.0
var _cells_left := 0.0
var _cells := []                       # the storm cells in view (WeatherModel.cells_near), for the sky
var night_level := 0.0                 # 0 day .. 1 night, for lamps and glows (zone lights)
var environment: Environment
var sun: DirectionalLight3D

var _sky_mat: ShaderMaterial
var _tex := {}
var _storm_clock := 0.0
var _storm_seed := RandomNumberGenerator.new()
var _rain: GPUParticles3D
var _rain_ceiling := 10.0              # metres above the player that drops start (sky_*.dat [rain] ceiling)
var _follow: Node3D
var dungeon := false                   # zone.json "dungeon": no sky, sun, day/night or weather (see _setup_dungeon)
var _world: WorldEnvironment


## Zone-only sun shadow splits (owner 2026-10-15: the Grove of Domnann's ground shadows flickered under the canopy as
## you moved - "without modifying all shadows across the whole game"). Measured there at a running pace
## (tests/shadow_flicker_probe.gd, the shadow term alone): the default splits 0.1 / 0.2 / 0.5 jumped 25.9 of 7200
## sampled pixels a step, 0.06 / 0.15 / 0.4 jumped 1.6 (edges about a fifth softer). Every other zone keeps Godot's.
const ZONE_SHADOW_SPLITS := {181: [0.06, 0.15, 0.4]}
const DEFAULT_SHADOW_SPLITS := [0.1, 0.2, 0.5]
## ... and a bigger shadow map there (owner 2026-10-15, after the splits: "there's still shadow flickering" under the
## canopy): the project's 2048 atlas holds the 4 cascades at 1024 each, coarser than the leaf cut-outs whose shadows
## shimmer as the cascades follow you; 4096 doubles every cascade's texels in that zone alone.
const ZONE_SHADOW_ATLAS := {181: 4096}
var _shadow_zone := -1


## The zone you are in now (ZoneViewer, as it changes): its shadow splits on the sun, and its shadow map size.
func set_shadow_zone(zone_id: int) -> void:
	if zone_id == _shadow_zone or sun == null:
		return
	_shadow_zone = zone_id
	var sp: Array = ZONE_SHADOW_SPLITS.get(zone_id, DEFAULT_SHADOW_SPLITS)
	sun.directional_shadow_split_1 = float(sp[0])
	sun.directional_shadow_split_2 = float(sp[1])
	sun.directional_shadow_split_3 = float(sp[2])
	var atlas := int(ZONE_SHADOW_ATLAS.get(zone_id, ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size", 2048)))
	RenderingServer.directional_shadow_atlas_set_size(atlas, bool(ProjectSettings.get_setting(
			"rendering/lights_and_shadows/directional_shadow/16_bits", true)))


func setup(z: ZoneLoader, follow: Node3D, texture_set := "x4plus") -> void:
	zone = z
	_follow = follow
	var skies: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://content/sky/zone_skies.json"))
	sky_name = String(skies.get(str(int(z.info.id)), "sky_default"))
	data = JSON.parse_string(FileAccess.get_file_as_string("res://content/sky/%s.json" % sky_name))
	_storm_seed.seed = int(z.info.id) * 7919
	_texture_set = texture_set

	var shader: Shader = load("res://game/sky.gdshader")
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = shader
	_apply_sky_data()
	_setup_rest(z)


var _texture_set := "x4plus"


## Seamless zones: you crossed into another zone of the region - its fog, and its sky if the client gives it another.
## Both are eased in over ZONE_BLEND_S, not switched (owner 2026-11-18 bugs doc: "gradual blend into the next zone's
## lighting and color scheme rather than instant jarring jump. Big example is the border between Vale of Mularn and
## Muspelheim"): the light, sky and fog colours are read part way between the two zones' skies, and the fog's reach and
## thickness part way between the two zones' fog. Stepping back over the border mid-way turns the blend round.
const ZONE_BLEND_S := 6.0
var _sky_prev: Dictionary = {}          # the sky being left (data is the one coming in)
var _sky_prev_name := ""
var _sky_mix := 1.0                     # 0 all the old sky .. 1 all the new
var _fog_from := Vector2(-1, -1)        # the fog's reach (clip m) and amount as they were on screen at the change
var _fog_mix := 1.0


func set_zone(z: ZoneLoader) -> void:
	var fog_was := _fog_now()
	zone = z
	if dungeon:
		return
	if fog_was.x >= 0.0:
		_fog_from = fog_was
		_fog_mix = 0.0
	apply_view()
	var skies: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://content/sky/zone_skies.json"))
	var nm := String(skies.get(str(int(z.info.id)), "sky_default"))
	if nm != sky_name:
		if _sky_mix < 1.0 and nm == _sky_prev_name:
			var back := _sky_prev                         # (back over the border mid-way: the same blend, turned round)
			_sky_prev = data
			_sky_prev_name = sky_name
			data = back
			_sky_mix = 1.0 - _sky_mix
		else:
			_sky_prev = data
			_sky_prev_name = sky_name
			data = JSON.parse_string(FileAccess.get_file_as_string("res://content/sky/%s.json" % nm))
			_sky_mix = 0.0
		sky_name = nm
		_apply_sky_data()
	_update(0.0)


## The fog's reach and amount on screen now: the zone's, or part way from the last zone's while blending.
func _fog_now() -> Vector2:
	if zone == null:
		return Vector2(-1, -1)
	var to := Vector2(float(zone.info.fog.get("clip_m", 400.0)), float(zone.info.fog.get("amount", 15)))
	if _fog_mix >= 1.0 or _fog_from.x < 0.0:
		return to
	var t := _fog_mix * _fog_mix * (3.0 - 2.0 * _fog_mix)
	return _fog_from.lerp(to, t)


## The zone's fog (the client's clip distance per zone) times Options > VIDEO view distance; dungeons keep theirs.
func apply_view() -> void:
	if dungeon or zone == null or environment == null:
		return
	var clip := _fog_now().x * ZoneLoader.view_mult
	environment.fog_depth_begin = clip * 0.3
	environment.fog_depth_end = clip * 1.6


## A low sun behind a ridge (owner 2026-12-02: "sun appears to glow through the ground at sunrise and sunset, instead
## of creating a shadow from behind the mountain"): the hills far off cast no shadow into the haze (past the shadow
## distance), so the haze round you glowed toward a sun the mountain hides. The ground is walked toward the sun from
## where you are, a few kilometres out; with the sun under that skyline the haze gets no sunlight (a soft edge of a
## couple of degrees). 1 = the sun in the open. Looked again when you've moved or the sun has.
var _hz_at := Vector3.INF
var _hz_dir := Vector3.ZERO
var _hz_k := 1.0


func _sun_over_ridge(sun_dir: Vector3) -> float:
	if dungeon or _follow == null or not is_instance_valid(_follow) or sun_dir.y > 0.5:
		return 1.0
	var p := _follow.global_position
	if _hz_at != Vector3.INF and p.distance_to(_hz_at) < 8.0 and sun_dir.dot(_hz_dir) > 0.9995:
		return _hz_k
	_hz_at = p
	_hz_dir = sun_dir
	var flat := Vector2(sun_dir.x, sun_dir.z)
	if flat.length() < 0.01:
		_hz_k = 1.0
		return _hz_k
	var sun_ang := atan2(sun_dir.y, flat.length())
	flat = flat.normalized()
	var ridge := -PI * 0.5
	var d := 25.0
	while d < 3500.0:
		var h := _ground_y(p.x + flat.x * d, p.z + flat.y * d)
		if not is_nan(h):
			ridge = maxf(ridge, atan2(h - (p.y + 2.0), d))
		d *= 1.17
	_hz_k = clampf((sun_ang - ridge) / deg_to_rad(2.5) + 0.5, 0.0, 1.0)
	return _hz_k


func _ground_y(x: float, z: float) -> float:
	var h := NAN
	if region:
		h = region.height_at(x, z)
	elif zone:
		h = zone.height_at(x - zone.global_position.x, z - zone.global_position.z)
	return h if is_finite(h) and absf(h) < 100000.0 else NAN


## Snow on the ground by place (owner 2026-12-02: "snow wouldn't just fall neatly into one zone. Can it like blend a bit
## into the bordering zones ... can we make it so that you can see it from the distance too even if it's in a different
## zone?"): every half second, while the snow lying was one amount for the whole world (where you stood), so a snowy
## zone looked bare from the next and all of it turned white as you crossed. Now the snow lying is worked out at points
## a couple of hundred metres apart over the zones round you (WeatherModel.snow_cover: by the zone's weather, and its
## fronts coming in from the west - one side of a zone can have had snow and the other not), eased toward as it
## changes (settling and melting over about a minute), and handed to every shader as a small map (snow_map_tex); a
## surface reads its own place on it, the points blended and the edges wavered (cloud_shade.gdshaderinc snow_at). The
## map follows you a few cells at a time; worked out again every 20 s.
func _snow_map_tick(unix: float, zid: int) -> void:
	var n := SNOW_MAP_N
	var off := dungeon or zone == null or _follow == null or not is_instance_valid(_follow)
	if off:
		if _sm_rect.w != 0.0:
			_sm_rect.w = 0.0
			_sm_max = 0.0
			RenderingServer.global_shader_parameter_set("snow_map", _sm_rect)
		_sm_centre = Vector2.INF
		return
	var cell_u := SNOW_MAP_M / float(n) / 0.025
	var here := region_xy()
	var snapped := Vector2(roundf(here.x / cell_u), roundf(here.y / cell_u)) * cell_u
	if _sm_now.size() != n * n:
		_sm_now.resize(n * n)
		_sm_now.fill(Vector4(-1.0, 0.0, 0.0, 0.0))
		_sm_want.resize(n * n)
		_sm_want.fill(Vector4.ZERO)
	var moved := _sm_centre == Vector2.INF or snapped.distance_to(_sm_centre) > cell_u * 5.0
	if moved and _sm_centre != Vector2.INF:
		_sm_shift(int(roundf((snapped.x - _sm_centre.x) / cell_u)), int(roundf((snapped.y - _sm_centre.y) / cell_u)))
	_sm_left -= 0.5
	if moved or _sm_left <= 0.0 or snow_forced >= 0.0:
		_sm_left = 20.0
		if moved:
			_sm_centre = snapped
		_sm_build(unix, zid, cell_u)
	var changed := false
	for i in n * n:
		var c := _sm_now[i]
		var wv := _sm_want[i]
		var v := wv
		if c.x >= 0.0 and snow_forced < 0.0:
			v = Vector4(move_toward(c.x, wv.x, 0.008), move_toward(c.y, wv.y, 0.0002), move_toward(c.z, wv.z, 0.0002), wv.w)
		if v != c:
			_sm_now[i] = v
			changed = true
	var f := _t("snow_cover", 1.0) if _t("seasons", 1.0) > 0.5 else 0.0
	if changed or f != _sm_f or _sm_tex == null:
		_sm_f = f
		var px := PackedFloat32Array()
		px.resize(n * n * 4)
		var mx := 0.0
		for i in n * n:
			var c4 := _sm_now[i]
			px[i * 4] = clampf(c4.x, 0.0, 1.0) * f
			px[i * 4 + 1] = c4.y * f
			px[i * 4 + 2] = c4.z * f
			px[i * 4 + 3] = c4.w
			mx = maxf(mx, clampf((c4.x + maxf(c4.y, 0.0) * 250.0) * f, 0.0, 1.0))   # (the most lying on its highest ground)
		_sm_max = mx
		var img := Image.create_from_data(n, n, false, Image.FORMAT_RGBAF, px.to_byte_array())
		if _sm_tex == null:
			_sm_tex = ImageTexture.create_from_image(img)
			RenderingServer.global_shader_parameter_set("snow_map_tex", _sm_tex)
		else:
			_sm_tex.update(img)
	# where the map lies in the world, every tick: the world moves under you when you cross into another zone
	var mid := (_sm_centre - _zone_off_u()) * 0.025
	var rect := Vector4(mid.x, mid.y, SNOW_MAP_M, 1.0)
	if rect != _sm_rect:
		_sm_rect = rect
		RenderingServer.global_shader_parameter_set("snow_map", rect)


## The current zone's corner in the region's game units (region_xy's offset).
func _zone_off_u() -> Vector2:
	if _zone_index.is_empty():
		region_xy()
	var z: Dictionary = _zone_index.get(str(int(zone.info.get("id", -1))), {})
	return Vector2(float(z.get("x", 0)), float(z.get("y", 0))) * 8192.0


func _sm_build(unix: float, zid: int, cell_u: float) -> void:
	var n := SNOW_MAP_N
	var zoff := _zone_off_u()
	var cache := {}
	var forced_wx := 0.25 * float(wx_forced - 7) if wx_forced in [8, 9, 10] and snow_forced < 0.0 else 0.0
	for j in n:
		for i in n:
			var v := Vector4.ZERO
			if snow_forced >= 0.0:
				v = Vector4(snow_forced, 0.0, 0.0, 0.0)
			else:
				var u := _sm_centre + (Vector2(i, j) + Vector2(0.5 - n * 0.5, 0.5 - n * 0.5)) * cell_u
				var id := zid
				if region:
					var zl: ZoneLoader = region.zone_at((u.x - zoff.x) * 0.025, (u.y - zoff.y) * 0.025)
					if zl:
						id = int(zl.info.get("id", zid))
				if cache.has(id):
					v = cache[id]
				else:
					v = _sm_zone(id, unix)
					cache[id] = v
				v.x = maxf(v.x, forced_wx)
			_sm_want[j * n + i] = v


## A zone's snow lying for the map: (at its middle height, how much more per metre above it, how much less per metre
## below it, that height) - from the snow at its low, middle and high ground (WeatherModel.snow_cover, kept per zone and
## height band): the snow line on the hills, the valleys bare.
func _sm_zone(id: int, unix: float) -> Vector4:
	var zh = WeatherModel.wx().get("zone_h", {}).get(str(id))
	if not (zh is Array):
		var one := WeatherModel.snow_cover(id, 60.0, unix)
		return Vector4(one, 0.0, 0.0, 60.0)
	var lo := float(zh[0])
	var mid := float(zh[1])
	var hi := float(zh[2])
	var s_lo := WeatherModel.snow_cover(id, lo, unix)
	var s_mid := WeatherModel.snow_cover(id, mid, unix)
	var s_hi := WeatherModel.snow_cover(id, hi, unix)
	return Vector4(s_mid, (s_hi - s_mid) / maxf(hi - mid, 5.0), (s_mid - s_lo) / maxf(mid - lo, 5.0), mid)


## The map moved with you by (dx, dy) cells: what's still on it keeps its place; the new edge takes its value at once.
func _sm_shift(dx: int, dy: int) -> void:
	var n := SNOW_MAP_N
	var old := _sm_now.duplicate()
	for j in n:
		for i in n:
			var si := i + dx
			var sj := j + dy
			_sm_now[j * n + i] = old[sj * n + si] if si >= 0 and sj >= 0 and si < n and sj < n else Vector4(-1.0, 0.0, 0.0, 0.0)


func _zones() -> Array:
	if region:
		return region.zones.values()
	return [zone] if zone else []


func _apply_sky_data() -> void:
	var texture_set := _texture_set
	var main: Dictionary = data.get("main", {})
	for pair in [["cloud_top", "cloud_top_texture"], ["cloud_bot", "cloud_bot_texture"], ["cloud_top2", "cloud_top_texture2"],
			["cloud_bot2", "cloud_bot_texture2"], ["sun_disk_tex", "sun_texture"], ["sun_glow_tex", "sunglow_texture"],
			["sun_flare_tex", "sunflare_texture"], ["moon_tex", "moon_texture"], ["moonback_tex", "moonback_texture"],
			["star_tex", "star_texture"]]:
		var file := String(main.get(pair[1], ""))
		if file != "":
			_sky_mat.set_shader_parameter(pair[0], _texture(file, texture_set))
	_sky_mat.set_shader_parameter("cloud_tiles", Vector4(_f(main, "cloud_top_tile", 4), _f(main, "cloud_bot_tile", 5),
			_f(main, "cloud_top_tile2", 4), _f(main, "cloud_bot_tile2", 3)))
	_sky_mat.set_shader_parameter("cloud_speeds", Vector4(_f(main, "cloud_top_speed", 4), _f(main, "cloud_bot_speed", 6),
			_f(main, "cloud_top_speed2", 5), _f(main, "cloud_bot_speed2", 9)))
	_sky_mat.set_shader_parameter("sizes", Vector3(_f(main, "sun_scale", 15), _f(main, "sunglow_scale", 175), _f(main, "sunflare_scale", 175)))
	_sky_mat.set_shader_parameter("moon_size", _f(main, "moon_scale", 15))
	_sky_mat.set_shader_parameter("star_scale", _f(main, "star_scale", 2.5))
	_sky_mat.set_shader_parameter("star_density", _f(main, "max_stars", 700))
	_moon_base = _rgba(main.get("moon_color", [255, 247, 191, 255]))
	_sky_mat.set_shader_parameter("moon_color", _moon_base)
	_sky_mat.set_shader_parameter("moonback_color", _rgba(main.get("moonback_color", [16, 51, 89, 255])))


func _setup_rest(z: ZoneLoader) -> void:
	var sky := Sky.new()
	sky.sky_material = _sky_mat
	sky.process_mode = Sky.PROCESS_MODE_REALTIME
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_white = 6.0
	environment.ssao_enabled = true
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	apply_view()
	environment.fog_sky_affect = 0.2
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	_world = world

	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	# soft, low-detail shadow maps (no ray tracing): trees cast dappled blobs rather than crisp leaf outlines
	sun.directional_shadow_max_distance = 140.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_blend_splits = true
	sun.shadow_blur = 2.5
	sun.light_angular_distance = 1.2
	add_child(sun)
	_build_rain()
	dungeon = bool(z.info.get("dungeon", false))
	if dungeon:
		_setup_dungeon()
		return
	_update(0.0)


## A dungeon (owner 2026-10-10: Darkness Falls "has no proper lighting, it's missing all its atmosphere" - it was lit
## like a field at noon under the realm sky). The client draws a dungeon with no sky and no sun: the pieces' own baked
## light (vertex colours, dark maps), the zone's lights.csv lights, and the dungeon's fog from its sector.dat - Darkness
## Falls / Dodens Gruva / Tur Suil purple at amount 85, 125 m; the classic dungeons a light blue-grey haze (15, 400 m).
## Mine (no client numbers): the ambient level, how fog amount maps to the fog's reach, the lights always full.
func _setup_dungeon() -> void:
	sky_name = "dungeon"
	sun.visible = false
	if _rain:
		_rain.emitting = false
		_rain.visible = false
	if _splash:
		_splash.emitting = false
	var fc: Array = zone.info.fog.get("color", [0, 0, 0])
	var fog_color := Color(float(fc[0]), float(fc[1]), float(fc[2]))
	var amount := clampf(float(zone.info.fog.get("amount", 0)) / 100.0, 0.0, 1.0)
	var clip := float(zone.info.fog.get("clip_m", 400.0))
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = fog_color.darkened(0.5)
	# a cavern with its own sky (zone.json cave_sky: the Underground Forests): past the fog is the fog's own colour,
	# so nothing far away pops against the background as the pieces stream in (owner 2026-11-01: a rock dome round
	# the camera faded in and out as the terrain loaded - "maybe it should just be pure black")
	if zone and zone.info.get("cave_sky") is Dictionary:
		environment.background_color = fog_color
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.82, 0.8, 0.86).lerp(fog_color, 0.12 + 0.2 * amount)
	environment.ambient_light_energy = 0.75
	environment.fog_light_color = fog_color
	environment.fog_light_energy = 1.0
	environment.fog_depth_begin = clip * 0.05
	environment.fog_depth_end = clip * (2.0 - 1.5 * amount)     # amount 85: 90 m to full fog; 15: ~710 m (a haze)
	environment.fog_depth_curve = 1.0
	if zone:
		zone.set_light_level(1.0)                            # the client's lights burn all day underground
	if remastered:
		_remaster_frame()



## Tests (and /weather time): the clock to an hour of today, for this client only.
func set_hour(h: float) -> void:
	var now := float(Clock.date_of(now_unix()).hour)
	var d := fposmod(h - now + 12.0, 24.0) - 12.0
	_shift_s += d * 3600.0 / float(Clock.clock().rate)
	_tick_clock()
	_wx_left = 0.0
	if not dungeon:
		_update(0.0)


## Tests: the clock to a day of the year (0 = the 1st of the first month), the hour kept.
func set_date(doy: int) -> void:
	var now := int(Clock.date_of(now_unix()).doy)
	_shift_s += float(doy - now) * 86400.0 / float(Clock.clock().rate)
	_tick_clock()
	_wx_left = 0.0


## The real time as this client's clock reads it (unix seconds).
func now_unix() -> float:
	return Clock.now() + _shift_s                         # (the world's clock: the real one + resting's offset)


## The world's clock jumped (resting at a campfire, a GM's /time - "#WCLK" / "#REST"): the sky, the weather and the
## snow taken up at once, as they are at the new time, with no slow easing from the old.
func clock_jumped() -> void:
	_tick_clock()
	_wx_left = 0.0
	_snow_left = 0.0
	_cells_left = 0.0
	_steam = 0.0
	_was_rain = 0.0
	if zone == null or dungeon:
		return
	_refresh_wx()
	storm = float(wx.get("storm", storm))
	_update(0.0)


func _tick_clock() -> void:
	var lat := Clock.lat(_realm() if _realm() != "" else "other")
	sky_now = Clock.sky_at(now_unix(), lat)
	game_seconds = float(sky_now.date.hour) * 3600.0


func hour() -> float:
	return game_seconds / 3600.0


## The hour as the old sky's colours read it: 6 at sunrise, 12 at noon, 18 at sunset, whatever the time of year.
func solar_hour() -> float:
	return float(sky_now.get("solar", hour()))


## Night: the sun below the horizon (the realm's latitude, today) - as the server's Region.IsNightTime.
func is_night() -> bool:
	if sky_now.is_empty():
		return hour() < 6.0 or hour() >= 18.0
	return hour() < float(sky_now.rise) or hour() >= float(sky_now.set)


func clock_text() -> String:
	var h := int(hour())
	var m := int(fposmod(game_seconds / 60.0, 60.0))
	return "%02d:%02d" % [h, m]


func _process(delta: float) -> void:
	var t_live := Time.get_ticks_usec()
	_process_timed(delta)
	Perf.proc_add("sky", Time.get_ticks_usec() - t_live)   # (the live log: process by part, and its hitch lines)


func _process_timed(delta: float) -> void:
	_dust_tick(delta)
	if zone and int(zone.info.get("id", -1)) != _look_zone:
		apply_look()
	if _look_mix < 1.0:
		# (every frame, only the values: the whole remastered set-up again twice a second - zone lights, camera
		# settings, the colour grade - stepped the picture and made it blink; owner 2026-12-06)
		_look_mix = minf(1.0, _look_mix + delta / LOOK_BLEND_S)
		if _look_mix >= 1.0:
			finish_look_blend()
		if remastered:
			_look_values()
	if _sky_mix < 1.0:
		_sky_mix = minf(1.0, _sky_mix + delta / ZONE_BLEND_S)
		if _sky_mix >= 1.0:
			_sky_prev = {}
			_sky_prev_name = ""
	if _fog_mix < 1.0:
		_fog_mix = minf(1.0, _fog_mix + delta / ZONE_BLEND_S)
		apply_view()
	if time_scale != 1.0:
		_shift_s += delta * (time_scale - 1.0)              # (tests: the clock run faster)
	_tick_clock()
	if dungeon:                                              # the clock still runs (camp timers, night NPCs)
		_cloud_shadows_off()
		FxLight.day_scale = 1.0
		if remastered:
			_remaster_frame()                                # (the mist follows you)
		if _wet_set > 0.0 or _flash > 0.0:
			_weather_off()                                   # (no rain underground: dry, no lightning)
		return
	_weather(delta * time_scale)
	_update(delta)


func _weather(delta: float) -> void:
	if storm_forced < 0.0 or wx_forced >= 0:
		_wx_left -= delta
		if _wx_left <= 0.0 or wx.is_empty():
			_wx_left = 0.5
			_refresh_wx()
		storm = move_toward(storm, float(wx.get("storm", 0.0)), delta / 20.0)
		return
	var target := storm_forced                                   # (a held storm: tests; the old storm_system's dice are gone)
	storm = move_toward(storm, target, delta / 45.0)          # storms build and clear over ~45 s


## The weather here now (WeatherModel), and the snow lying on the ground (every 20 s).
func _refresh_wx() -> void:
	if zone == null:
		return
	var zid := int(zone.info.get("id", -1))
	var unix := now_unix() + wx_shift * 3600.0
	var xy := region_xy()
	var x := xy.x
	var zm := height_m()
	var l := WeatherModel.now_look(zid, xy.x, xy.y, zm, unix)
	# the weather before this one (the HUD's "before"): looked back for now and then (it changes by the hour)
	_prev_left -= 0.5
	if _prev_left <= 0.0 or int(l.kind) != _prev_for:
		_prev_left = 10.0
		_prev_for = int(l.kind)
		_prev_kind = WeatherModel.prev_kind(zid, xy.x, xy.y, zm, unix, int(l.kind))
	l.prev_kind = _prev_kind
	# a rainbow: the sun back out after rain (a shower passing, a front's tail)
	l.rainbow = smoothstep(0.2, 0.55, float(l.was_rain)) * (1.0 - smoothstep(0.03, 0.12, float(l.rain))) * (1.0 - smoothstep(0.55, 0.8, float(l.cover)))
	if wx_forced >= 0:                                  # (tests and /wx: one kind, held)
		var forced := WeatherModel.look(wx_forced)
		for k in forced:
			l[k] = forced[k]
		for k in ["next_cover", "prev_cover", "here_cover"]:
			l[k] = forced.cover
		for k in ["next_storm", "prev_storm", "here_storm"]:
			l[k] = forced.storm
		l.next_bolt = forced.bolt
		l.kind = wx_forced
		l.severe_now = float(forced.severe) > 0.5
		l.cell = 0.0
		l.rainbow = _t("rainbow_force", 0.0)
		storm = float(l.storm)                           # (held: no easing in)
	# mist rising off the wet ground after a summer downpour, as the sun comes back
	var month := int(Clock.date_of(unix).month)
	var rain_now := float(l.rain)
	if _was_rain > 0.45 and rain_now < 0.1 and month >= 4 and month <= 8 and not is_night():
		_steam = 1.0
	_was_rain = lerpf(_was_rain, rain_now, 0.2)
	_steam = maxf(0.0, _steam - 0.5 / 180.0)                # (three minutes to burn off)
	l.mist = maxf(float(l.mist), 0.3 * _steam)              # (wisps, not a fog bank: 0.7 whited the land out)
	if wx_forced < 0:
		l.heavy = 1.0 if float(l.rain) > 0.8 or float(l.snow) > 0.7 else 0.0
		l.windy = 1.0 if float(l.wind) > 2.2 and float(l.rain) < 0.05 and float(l.snow) < 0.05 else 0.0
	else:
		_character_forced(l)
	wx = l
	# the storm cells in view, for the sky (every two seconds)
	_cells_left -= 0.5
	if _cells_left <= 0.0:
		_cells_left = 2.0
		_cells = WeatherModel.cells_near(zid, xy.x, xy.y, zm, unix, 180000.0) if wx_forced < 0 else []
	_snow_left -= 0.5
	if _snow_left <= 0.0 or snow_forced >= 0.0:
		_snow_left = 20.0
		var gr := WeatherModel.ground(zid, zm, unix)
		_snow_target = snow_forced if snow_forced >= 0.0 else float(gr.snow)
		_ground_wet = float(gr.wet) if wx_forced < 0 else 0.0
		if wx_forced in [8, 9, 10] and snow_forced < 0.0:
			_snow_target = maxf(_snow_target, 0.25 * float(wx_forced - 7))
		# a blizzard or a heavy snowfall piles it up fast (owner 2026-12-03: "high accumulation") - over the model's own
		# slow build, while it lasts; after, it settles back to the model's depth
		if snow_forced < 0.0 and float(l.snow) > 0.7 and float(l.get("heavy", 0.0)) > 0.5:
			_snow_target = maxf(_snow_target, minf(1.0, snow_cover + 0.07))
	# (owner 2026-12-02: the snow on the ground "appeared suddenly ... disappeared suddenly" - it was looked up every
	# 20 s and put down at once; now it settles and melts over about a minute)
	snow_cover = _snow_target if snow_forced >= 0.0 else move_toward(snow_cover, _snow_target, 0.008)
	_snow_map_tick(unix, zid)
	_season_look(unix)


var _ground_wet := 0.0                  # how wet the ground still is here (WeatherModel.ground)
var _prev_left := 0.0
var _prev_for := -1
var _prev_kind := 0


## How high you stand (metres: the terrain's own heights, as the weather's climate reads them).
func height_m() -> float:
	return _follow.global_position.y if _follow and is_instance_valid(_follow) else 60.0


## Where you stand in the region (game units, x east, y south): the fronts come from the west.
func region_xy() -> Vector2:
	if _follow == null or zone == null:
		return Vector2.ZERO
	if _zone_index.is_empty():
		var ix = JSON.parse_string(FileAccess.get_file_as_string("res://content/zones/zones_index.json"))
		_zone_index = ix if ix is Dictionary else {"_": {}}
	var z: Dictionary = _zone_index.get(str(int(zone.info.get("id", -1))), {})
	return Vector2(_follow.global_position.x / 0.025 + float(z.get("x", 0)) * 8192.0,
			_follow.global_position.z / 0.025 + float(z.get("y", 0)) * 8192.0)


func region_x() -> float:
	return region_xy().x


## The year's colours for the trees, grass and leaves (WeatherModel.year_look, by the day of the year): buds in April,
## deep green in summer, turning late September, at their best mid-October, falling through November, bare to March.
## season_forced (tests, /weather season) holds a season's middle.
const SEASON_MID_DOY := [105, 196, 288, 15]


func _season_look(unix: float) -> void:
	var d := Clock.date_of(unix)
	var doy_f := float(d.doy) + float(d.hour) / 24.0
	if season_forced >= 0:
		doy_f = float(SEASON_MID_DOY[season_forced])
	var y := WeatherModel.year_look(doy_f)
	var on := remastered and _t("seasons", 1.0) > 0.5
	if int(on) != _snow_seasonal:
		# (owner 2026-12-18: the permanent snow goes with the weather - the snow caps on rocks and roofs and the frosted
		# pines come and go with the snow lying; Remastered or the seasons off: as painted)
		_snow_seasonal = int(on)
		RenderingServer.global_shader_parameter_set("snow_seasonal", 1.0 if on else 0.0)
		TreeSwapS.seasonal = on
	var leaf: Color = y.leaf
	var leaf_a := float(y.leaf_a) if on else 0.0
	var bare := float(y.bare) if on else 0.0
	var grass: Color = y.grass
	var grass_a := float(y.grass_a) if on else 0.0
	var key := Vector4(leaf_a, bare, grass_a, leaf.r + grass.g)
	if key.is_equal_approx(_season_set):
		return
	_season_set = key
	RenderingServer.global_shader_parameter_set("season_leaf", Color(leaf.r, leaf.g, leaf.b, leaf_a))
	RenderingServer.global_shader_parameter_set("season_bare", bare)
	RenderingServer.global_shader_parameter_set("season_grass", Color(grass.r, grass.g, grass.b, grass_a))


## The season now (0 spring .. 3 winter), for the leaves and fireflies.
func season() -> int:
	if season_forced >= 0:
		return season_forced
	return Clock.season_of(int(Clock.date_of(now_unix()).month))


## For the calendar on the HUD: the date and time in the realm's own names, the sun and moon, the weather before, now
## and to come.
func calendar() -> Dictionary:
	var realm := _realm() if _realm() != "" else "hib"
	var d: Dictionary = sky_now.get("date", Clock.date_of(now_unix()))
	return {"time": Clock.time_text(float(d.hour)), "date": Clock.date_text(d, realm), "feast": Clock.feast(d, realm),
			"hour": float(d.hour), "rise": float(sky_now.get("rise", 6.0)), "set": float(sky_now.get("set", 18.0)),
			"phase": float(sky_now.get("phase", 0.5)), "dungeon": dungeon,
			"prev": int(wx.get("prev_kind", wx.get("kind", 0))), "now": int(wx.get("kind", 0)),
			"next": int(wx.get("next_kind", wx.get("kind", 0))), "severe": bool(wx.get("severe_now", false)),
			"cell": float(wx.get("cell", 0.0)), "temp": float(wx.get("temp", 12.0))}


func _phase_weights(h: float) -> Dictionary:
	var w := {"dawn": 0.0, "day": 0.0, "dusk": 0.0, "night": 0.0}
	for i in PHASE_KEYS.size() - 1:
		var a: Array = PHASE_KEYS[i]
		var b: Array = PHASE_KEYS[i + 1]
		if h >= a[0] and h <= b[0]:
			var t := (h - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.001)
			t = t * t * (3.0 - 2.0 * t)
			w[a[1]] += 1.0 - t
			w[b[1]] += t
			break
	return w


func _blend(section: String, key: String, w: Dictionary) -> Variant:
	var now = _blend_in(data, section, key, w)
	if _sky_mix >= 1.0 or _sky_prev.is_empty():
		return now
	var was = _blend_in(_sky_prev, section, key, w)       # (crossing into another zone's sky: part way between)
	if was == null or now == null or typeof(was) != typeof(now):
		return now
	var t := _sky_mix * _sky_mix * (3.0 - 2.0 * _sky_mix)
	return was.lerp(now, t) if now is Color else lerpf(float(was), float(now), t)


func _blend_in(d: Dictionary, section: String, key: String, w: Dictionary) -> Variant:
	# clear and stormy versions, each weighted over dawn/day/dusk/night
	var out = null
	for weather in [["clear", 1.0 - storm], ["stormy", storm]]:
		var sec: Dictionary = d.get("%s_%s" % [section, weather[0]], d.get("%s_clear" % section, {}))
		for phase in w:
			var weight: float = w[phase] * weather[1]
			if weight <= 0.0:
				continue
			var v = sec.get("%s_%s" % [phase, key], null)
			if v == null:
				continue
			if v is Array:
				var c := _rgba(v)
				out = c * weight if out == null else out + c * weight
			else:
				out = float(v) * weight if out == null else out + float(v) * weight
	return out


var _fire_shadow_t := 0.0


func _update(_delta: float) -> void:
	if sky_now.is_empty():
		_tick_clock()
	var h := solar_hour()
	var w := _phase_weights(h)
	night_level = clampf(float(w.night) + 0.5 * (float(w.dawn) + float(w.dusk)) + storm * 0.3, 0.0, 1.0)
	FxLight.day_scale = lerpf(0.3, 1.0, night_level)          # (spell lights: a third as strong in full sun)
	for zl in _zones():
		(zl as ZoneLoader).set_light_level(night_level)
	_fire_shadow_t -= _delta
	if _fire_shadow_t <= 0.0:
		_fire_shadow_t = 0.3
		var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
		if cam:
			ZoneLoader.share_fire_shadows(_zones(), cam.global_position)
	# the sun and moon where they really are (Clock: the realm's latitude, the day of the year, the hour; the moon by
	# its phase) - a long low winter day, a high summer one; the old sky's colours follow the solar hour above
	var sun_dir: Vector3 = sky_now.get("sun", Vector3.UP)
	var moon_dir: Vector3 = sky_now.get("moon", -sun_dir)
	_sky_mat.set_shader_parameter("sun_dir", sun_dir)
	_sky_mat.set_shader_parameter("moon_dir", moon_dir)

	for ring in ["zenith", "nadir"]:
		var c = _blend("canopy_color", ring, w)
		if c != null:
			_sky_mat.set_shader_parameter("canopy_" + ring, c)
	var cz = _blend("cloud_color", "zenith", w)
	if cz != null:
		_sky_mat.set_shader_parameter("cloud_zenith", cz)
	for side in ["east", "west"]:
		var canopy: Array = []
		var cloud: Array = []
		for i in range(1, 5):
			var c1 = _blend("canopy_color", "%s%d" % [side, i], w)
			canopy.append(c1 if c1 != null else Color.BLACK)
			var c2 = _blend("cloud_color", "%s%d" % [side, i], w)
			cloud.append(c2 if c2 != null else Color(1, 1, 1, 0))
		_sky_mat.set_shader_parameter("canopy_" + side, canopy)
		_sky_mat.set_shader_parameter("cloud_" + side, cloud)

	# sun sprites: dawn/dusk colours, noon colours in the day, storm variants by storm level
	var noon: float = w.day
	for pair in [["sun_disk_color", "sundisk_color"], ["sun_glow_color", "sunglow_color"], ["sun_flare_color", "sunflare_color"]]:
		var c := _sun_sprite(data.get("main", {}), pair[1], noon)
		if _sky_mix < 1.0 and not _sky_prev.is_empty():
			c = _sun_sprite(_sky_prev.get("main", {}), pair[1], noon).lerp(c, _sky_mix * _sky_mix * (3.0 - 2.0 * _sky_mix))
		c.a *= clampf(sun_dir.y * 6.0 + 0.3, 0.0, 1.0)      # fade as it sinks below the horizon
		_sky_mat.set_shader_parameter(pair[0], c)
	_sky_mat.set_shader_parameter("star_visibility", float(w.night) * (1.0 - storm))
	_sky_mat.set_shader_parameter("storm", storm)
	_sky_mat.set_shader_parameter("cloud_time", Time.get_ticks_msec() / 1000.0)

	# lights and fog from the file
	var amb = _blend("lights_and_fog", "ambient_light", w)
	var amb_amount = _blend("lights_and_fog", "ambient_light_amount", w)
	var dyn = _blend("lights_and_fog", "dynamic_light", w)
	var dyn_amount = _blend("lights_and_fog", "dynamic_light_amount", w)
	var fog = _blend("lights_and_fog", "distance_fog", w)
	if amb != null:
		environment.ambient_light_color = amb
		environment.ambient_light_energy = float(amb_amount if amb_amount != null else 0.5) * AMBIENT_SCALE \
				* (_t("ambient", 1.0) if remastered else 1.0)
	if fog != null:
		environment.fog_light_color = fog
	var light_dir := sun_dir if sun_dir.y > -0.05 else (moon_dir if moon_dir.y > 0.0 else Vector3(-sun_dir.x, 0.35, -sun_dir.z).normalized())  # at night the moon lights the world (set: the sky's glow)
	var up := light_dir if light_dir.y > 0.02 else Vector3(light_dir.x, 0.02, light_dir.z).normalized()
	sun.look_at_from_position(Vector3.ZERO, -up, Vector3.UP if absf(up.y) < 0.99 else Vector3.FORWARD)
	if dyn != null:
		sun.light_color = dyn
	var horizon_fade := clampf(absf(light_dir.y) * 5.0, 0.0, 1.0)
	sun.light_energy = float(dyn_amount if dyn_amount != null else 0.6) * LIGHT_SCALE * horizon_fade
	if remastered:
		# overcast (owner 2026-11-30: "sun shafts ... in bad weather they can be blinding"): what of the sun comes
		# through the clouds in its way (sun_open, _sun_through) - under a closed sky little direct light and soft,
		# faint shadows; the light lost goes to the sky's even light, so the land goes flat and grey, not dark
		var open_g := sun_sky if _cs_on else sun_open
		var open_k := lerpf(_t("overcast_sun", 0.12), 1.0, open_g)
		var full_e := sun.light_energy
		sun.light_energy = full_e * open_k
		sun.shadow_opacity = lerpf(_t("overcast_shadow", 0.3), 1.0, open_g)
		if amb != null:
			environment.ambient_light_energy += full_e * (1.0 - open_k) * _t("overcast_fill", 0.35)
	if fog != null:
		for zl in _zones():
			(zl as ZoneLoader).set_water_light(up, sun.light_color, Color(fog).lightened(0.15))
	if _rain:
		var rain_k := 0.0
		if not wx.is_empty():
			rain_k = clampf(float(wx.rain) * _t("rain", 1.0), 0.0, 1.0)
		else:
			rain_k = 0.0 if _snowing() else clampf(storm * 1.2 - 0.15, 0.0, 1.0)   # (snow zones: AmbientLife's snow)
		# (owner 2026-12-03: "heavy, and sometimes at an angle ... with the wind") - the drops' share squared (a drizzle
		# thin, a downpour a wall of water), slanted by the wind and its gusts, falling a little faster in a storm
		rain_k = rain_k * lerpf(rain_k, 1.0, 0.25)
		_rain.amount_ratio = rain_k
		_rain.emitting = rain_k > 0.004
		var blow := clampf(wind_now * _t("rain_slant", 2.4), 0.0, 13.0)         # sideways, metres a second
		var down := _rain_speed * lerpf(1.0, 1.35, rain_k)
		var dir := Vector3(wind_dir.x * blow, -down, wind_dir.y * blow)
		var pm := _rain.process_material as ParticleProcessMaterial
		if dir.distance_to(_rain_dir_set) > 0.25:
			_rain_dir_set = dir
			pm.direction = dir.normalized()
			pm.initial_velocity_min = dir.length()
			pm.initial_velocity_max = dir.length() * 1.15
		if _follow:
			# emit from the client's rain ceiling above the player (following the feet put the emitter at ground
			# level, so every drop fell straight into the terrain and storms showed no rain) - upwind of you by as far
			# as the wind carries a drop on its way down, so it still lands round you
			var upwind := -Vector3(dir.x, 0.0, dir.z) * (_rain_ceiling / down)
			_rain.global_position = _follow.global_position + Vector3(0.0, _rain_ceiling, 0.0) + upwind
		if _splash:
			_splash.amount_ratio = clampf(rain_k * 1.2, 0.0, 1.0)
			_splash.emitting = remastered and rain_k > 0.05 and not dungeon
			_splash.follow = _follow
			_splash.zone = zone
	if remastered:
		_remaster_frame(w, sun_dir)
		_weather_fx(_delta, sun_dir)


## A sun sprite's colour from a sky's [main]: the dawn / dusk one toward the noon one, each toward its storm version.
func _sun_sprite(main: Dictionary, key: String, noon: float) -> Color:
	var low := _rgba(main.get(key, [255, 255, 255, 0])).lerp(_rgba(main.get(key + "_storm", [0, 0, 0, 0])), storm)
	var high := _rgba(main.get(key + "_noon", [255, 255, 255, 0])).lerp(_rgba(main.get(key + "_noon_storm", [0, 0, 0, 0])), storm)
	return low.lerp(high, noon)


func _build_rain() -> void:
	var r: Dictionary = data.get("rain", {})
	_rain = GPUParticles3D.new()
	# (owner 2026-12-03: "it needs heavier rain effects, ones that go more than straight down") - room for a downpour:
	# the share of these drops follows how hard it rains (squared: a drizzle stays thin, a storm is a wall of water)
	_rain.amount = maxi(int(_f(r, "max_drops", 1000)), RAIN_DROPS)
	var speed := _f(r, "velocity", 500) * UNITS
	var ceiling := _f(r, "ceiling", 400) * UNITS
	var floor_y := _f(r, "floor", -200) * UNITS
	var outer := _f(r, "outer_radius", 800) * UNITS
	_rain_ceiling = ceiling
	_rain.lifetime = (ceiling - floor_y) / maxf(speed, 0.1)
	# the emitter sits at the ceiling and drops fall from there to the floor below the player
	_rain.visibility_aabb = AABB(Vector3(-outer, -(ceiling - floor_y) - 1.0, -outer), Vector3(outer * 2, ceiling - floor_y + 2.0, outer * 2))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(outer, 0.1, outer)
	pm.direction = Vector3(0, -1, 0)
	pm.spread = 2.0
	pm.initial_velocity_min = speed
	pm.initial_velocity_max = speed * 1.15
	pm.gravity = Vector3.ZERO
	pm.particle_flag_align_y = true                       # (each streak along its fall: slanted in the wind)
	pm.scale_min = 0.9
	pm.scale_max = 1.25
	# (owner 2026-12-18: shelter) the drops end on whatever is over them - roofs, awnings, crowns: world/shelter.gd's
	# heightfield of everything round you, seen from above
	pm.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	pm.collision_use_scale = false
	_rain.collision_base_size = 0.05
	_rain_speed = speed
	_rain_fall_s = (ceiling - floor_y) / maxf(speed, 0.1)
	_rain.process_material = pm
	_rain.position.y = ceiling
	_rain.local_coords = false
	# two crossed strips (no billboard: the streak keeps the slant its fall gives it, seen from any side)
	var quad := _cross_strip(Vector2(0.022, _f(r, "drop_length", 20) * UNITS * 1.35))
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	# streak colour: top to bottom colours from the file (alpha fades in toward the bottom of each drop)
	var grad := Gradient.new()
	grad.set_color(0, _rgba(r.get("top_color", [160, 160, 160, 0])))
	grad.set_color(1, _rgba(r.get("bot_color", [160, 160, 160, 64])))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0, 1)
	gt.width = 4
	gt.height = 32
	mat.albedo_texture = gt
	mat.albedo_color = Color(1, 1, 1, 1)
	quad.surface_set_material(0, mat)
	_rain.draw_pass_1 = quad
	_rain.emitting = false
	add_child(_rain)
	_build_splashes()


const RAIN_DROPS := 7000
var _rain_speed := 12.5
var _rain_fall_s := 1.2
var _rain_dir_set := Vector3(0, -1, 0)
var _splash                             # (RainSplashes: rain_splashes.gd)


## Two strips crossed at right angles, standing up (a rain streak to align with its fall).
static func _cross_strip(size: Vector2) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := size.x * 0.5
	var hh := size.y * 0.5
	for axis in [Vector3(1, 0, 0), Vector3(0, 0, 1)]:
		var a: Vector3 = -axis * hw + Vector3(0, -hh, 0)
		var b: Vector3 = axis * hw + Vector3(0, -hh, 0)
		var c: Vector3 = axis * hw + Vector3(0, hh, 0)
		var d: Vector3 = -axis * hw + Vector3(0, hh, 0)
		for v in [[a, Vector2(0, 1)], [b, Vector2(1, 1)], [c, Vector2(1, 0)], [a, Vector2(0, 1)], [c, Vector2(1, 0)], [d, Vector2(0, 0)]]:
			st.set_uv(v[1])
			st.add_vertex(v[0])
	return st.commit()


## Splashes round you while it rains (as hard as it rains): on the ground where each lands (RainSplashes).
func _build_splashes() -> void:
	_splash = preload("res://game/rain_splashes.gd").new()
	_splash.name = "RainSplashes"
	_splash.shelter = shelter
	add_child(_splash)


func _texture(file: String, texture_set: String) -> Texture2D:
	var key := file.to_lower().get_basename()
	if _tex.has(key):
		return _tex[key]
	var path := "res://content/sky/textures/%s/%s.png" % [texture_set, key]
	if not FileAccess.file_exists(path):
		path = "res://content/sky/textures/original/%s.png" % key
	var img := Image.load_from_file(path)
	var t: Texture2D = null
	if img:
		img.generate_mipmaps()
		t = ImageTexture.create_from_image(img)
	_tex[key] = t
	return t


static func _f(d: Dictionary, k: String, fallback: float) -> float:
	var v = d.get(k, fallback)
	return float(v) if not (v is Array) else float(v[0])


static func _rgba(v) -> Color:
	if v is Array:
		var a: float = v[3] if v.size() > 3 else 255.0
		return Color(v[0] / 255.0, v[1] / 255.0, v[2] / 255.0, a / 255.0)
	return Color.WHITE


# ---------------------------------------------------------------- remastered lighting

## REMASTERED LIGHTING (owner 2026-10-28, Options > VIDEO; off = the classic look as above): the same sky files and
## zone fog, drawn with the engine's newer tools -
##   - volumetric fog: a lit haze around you that the sun's shadows cut into shafts under trees, that the zone's
##     torches and fires glow in; its colour is the zone's fog colour of the hour, thicker at dawn, at night and in
##     storms; plus a ground mist (a fog volume that follows you, thinning with height) at dawn and at night.
##     Underground: the dungeon's own fog colour, thicker the foggier the dungeon (Darkness Falls' purple).
##   - the AgX tone curve (bright skies and dark rooms both keep their detail), bloom, indirect light (SSIL),
##     auto exposure (eyes adjusting from a dungeon to daylight, within a narrow range), a little sun glow and sky
##     colour in the far distance fog.
##   - colour grading by realm (Albion warm light / cool shade, Midgard cold, Hibernia green and gold), bluer and
##     paler at night, warmer at dawn and dusk, greyer in storms.
## Every number here is mine (gap-fills, tuned on test shots) - the art tuning is still to come.
var remastered := false
var gi := false                        # real-time bounce light (SDFGI) - Graphics "gi", with remastered only
## Test-shot tuning (--tune=exposure:0.9,fog:0.5 ...): any number below by its key, for comparing looks.
static var tune := {}
static var cli_tune := {}                    # --tune test values: on top of every zone's look
## A zone's look eased in, not switched (owner 2026-11-15, "exposure glitch": walking out of Camelot's gate into
## Camelot Hills - a zone with its own tuned look - the light, fill and cloud shade changed in one frame, the whole
## picture a quarter darker at once; along a zone border it flickered between the two). While _look_mix < 1 every
## value is read part way between the two zones' looks; the values set once (exposure, bounce light ...) are set
## again every LOOK_STEP_S.
const LOOK_BLEND_S := 4.0
const LOOK_STEP_S := 0.5
static var _look_from := {}
static var _look_to := {}
static var _look_mix := 1.0
var _look_step := 0.0
const LOOKS_SHIPPED := "res://game/data/zone_looks.json"
const LOOKS_MINE := "user://world/zone_looks.json"   # the look panel's saves (the save sync carries the world folder)
var _look_zone := -2


## Each zone's tuned look (owner 2026-10-29: art tuning): "default" for every zone, then the zone's own, from the
## shipped file and then yours - the look panel (Ctrl+F12) edits yours. Re-applied when you change zone.
static func looks() -> Dictionary:
	var out := {}
	for path in [LOOKS_SHIPPED, LOOKS_MINE]:
		if FileAccess.file_exists(path):
			var d = JSON.parse_string(FileAccess.get_file_as_string(path))
			if d is Dictionary:
				for k in d:
					if not out.has(k):
						out[k] = {}
					(out[k] as Dictionary).merge(d[k], true)
	return out


func apply_look(force := false) -> void:
	var id := int(zone.info.get("id", -1)) if zone else -1
	if id == _look_zone and not force:
		return
	var first := _look_zone == -2
	_look_zone = id
	var all := looks()
	var t := {}
	t.merge(all.get("default", {}), true)
	t.merge(all.get(str(id), {}), true)
	t.merge(cli_tune, true)
	if first or force or not remastered or t == tune:
		finish_look_blend()
		tune = t
		if remastered:
			set_remastered(true)
		return
	# eased from what is on screen now (part way through another blend too) to the new zone's look
	# (a value missing from the old blend's one side is the code's own default, unknown here: its end value then)
	var now := {}
	for k in tune.keys():
		now[k] = _t(k, float(tune[k])) if _look_from.has(k) == _look_to.has(k) else float(tune[k])
	finish_look_blend()
	_look_from = now
	_look_to = t
	tune = t
	_look_mix = 0.0
	_look_step = 0.0


## The look as it will be: any blend in progress ended (the look panel's edits, a forced look).
static func finish_look_blend() -> void:
	_look_mix = 1.0
	_look_from = {}
	_look_to = {}
var _fill_now := Vector3(-1, -1, -1)
var _cam_attr: CameraAttributesPractical
var _mist: FogVolume
var _mist_mat: FogMaterial
var _grade_tex: ImageTexture
var _grade_key := ""
var _grade_at := 0
var _fog_glow := -1.0
var _glow_zones := 0

const REALM_GRADES := {
	# shadow tint, highlight tint, saturation, contrast
	# (the AgX curve is a little paler than the classic one: saturation over 1 gives the colour back)
	"alb": [Color(0.96, 0.98, 1.06), Color(1.04, 1.01, 0.96), 1.15, 1.08],
	"mid": [Color(0.94, 0.99, 1.08), Color(0.99, 1.01, 1.04), 1.05, 1.10],
	"hib": [Color(0.95, 1.04, 1.00), Color(1.05, 1.03, 0.94), 1.22, 1.06],
	"": [Color(1, 1, 1), Color(1, 1, 1), 1.1, 1.06],
}


## Graphics.apply_scene: on / off (and again after any graphics change - the classic settings it overrides).
## The player's own switches (Options > VIDEO > WEATHER AND SKY, GraphicsSettings): over every zone's look.
static var opts := {}


static func _t(key: String, v: float) -> float:
	if opts.has(key):
		return float(opts[key])
	if _look_mix < 1.0 and (_look_from.has(key) or _look_to.has(key)):
		return lerpf(float(_look_from.get(key, v)), float(_look_to.get(key, v)), smoothstep(0.0, 1.0, _look_mix))
	return float(tune.get(key, v))


## The world shader's remastered values (NifMaterials SHADER_BODY): relief, shine, wind, canopy light - tunable.
func _world_look(on: bool) -> void:
	NifMaterials.ensure_globals()
	RenderingServer.global_shader_parameter_set("remaster_fx", 1.0 if on else 0.0)
	Fig3Figure.sway_on = on                                  # (cloaks and ponytails: Fig3Figure.Sway)
	RenderingServer.global_shader_parameter_set("relief_strength", _t("relief", 0.12))
	RenderingServer.global_shader_parameter_set("shine_strength", _t("shine", 0.6))
	RenderingServer.global_shader_parameter_set("wind_strength", _t("wind", 1.0))
	_wind_set = -1.0                                         # (the weather sets it again with the storm's share)
	RenderingServer.global_shader_parameter_set("foliage_light", _t("foliage", 0.7))
	if not on:
		RenderingServer.global_shader_parameter_set("zone_fill", Vector3.ZERO)


## A zone's look part way (the look blend, every frame): the values the remastered set-up sets once, set again from
## _t - nothing turned on or off, nothing made anew. (Exposure, glow, haze and the grade follow _t every frame already.)
func _look_values() -> void:
	if environment == null:
		return
	_world_look(true)
	environment.tonemap_agx_contrast = _t("agx", 1.4)
	if not dungeon:
		environment.fog_aerial_perspective = _t("aerial", 0.3)
	if sun:
		sun.shadow_blur = _t("shadow_blur", 1.2)
	if gi and not dungeon:
		environment.sdfgi_energy = _t("gi", 1.2)
	if _cam_attr:
		_cam_attr.auto_exposure_scale = _t("aescale_dungeon", 0.2) if dungeon else _t("aescale", 0.25)
		_cam_attr.auto_exposure_speed = _t("aespeed", 0.15)


func set_remastered(on: bool) -> void:
	remastered = on
	if environment == null:
		return
	_world_look(on)
	if not on:
		environment.volumetric_fog_enabled = false
		environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		environment.tonemap_white = 6.0
		environment.tonemap_exposure = 1.0
		environment.adjustment_enabled = false
		environment.fog_sun_scatter = 0.0
		environment.fog_aerial_perspective = 0.0
		environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
		environment.sdfgi_enabled = false
		if dungeon:
			environment.ambient_light_energy = 0.75
			environment.fog_light_energy = 1.0
		if sun:
			sun.shadow_blur = 2.5
			sun.shadow_opacity = 1.0
		_cloud_shadows_off()
		if _world:
			_world.camera_attributes = null
		if _mist:
			_mist.visible = false
		if low_clouds:
			low_clouds.visible = false
		_set_extras(false)
		_weather_off()
		if _life:
			_life.off()
		return
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.tonemap_exposure = exposure_now(1.0)
	environment.tonemap_agx_contrast = _t("agx", 1.4)
	environment.glow_enabled = true
	environment.glow_intensity = _t("glow", 0.5)
	environment.glow_strength = 1.0
	environment.glow_bloom = 0.02
	environment.glow_hdr_threshold = 1.05
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	environment.ssil_enabled = _t("ssil", 1.0) > 0.0
	environment.volumetric_fog_enabled = true
	environment.volumetric_fog_length = 110.0
	environment.volumetric_fog_anisotropy = _t("aniso", 0.7)     # light scattered forward: shafts toward the sun
	environment.volumetric_fog_ambient_inject = _t("inject", 0.2)   # the shaded fog still lit by the sky
	environment.volumetric_fog_gi_inject = 1.0
	environment.volumetric_fog_sky_affect = 0.15
	environment.volumetric_fog_detail_spread = 2.0
	environment.fog_sun_scatter = 0.0 if dungeon else _t("scatter", 0.12)
	# darker, more threatening underground (owner 2026-10-28): little ambient light, a dim far fog - the dungeon's own
	# torches and fires do the lighting
	if dungeon:
		environment.ambient_light_energy = _t("dungeon_amb", 0.45)
		environment.fog_light_energy = _t("dungeon_fog", 0.6)
	if sun:
		sun.shadow_blur = _t("shadow_blur", 1.2)            # crisper near the caster, softer far off (its angular size)
	# the engine's bounce light replaces the zone's flat ambient light with what it gathers from the sky and the
	# lit surfaces: by day more depth, but at night and underground the zone's ambient tint (Hibernia's purple nights)
	# is lost and the shade goes near black - an option, off by default (owner to judge)
	environment.sdfgi_enabled = gi and not dungeon
	if gi and not dungeon:
		environment.sdfgi_use_occlusion = true
		environment.sdfgi_read_sky_light = not dungeon
		environment.sdfgi_cascades = 4
		environment.sdfgi_min_cell_size = 0.25
		environment.sdfgi_energy = _t("gi", 1.2)
		environment.sdfgi_bounce_feedback = 0.4
	_set_extras(true)
	environment.fog_aerial_perspective = 0.0 if dungeon else _t("aerial", 0.3)
	if _cam_attr == null:
		_cam_attr = CameraAttributesPractical.new()
		# a narrow window: dark rooms brightened a little, glare toned down a little - not a different picture
		_cam_attr.auto_exposure_min_sensitivity = _t("aemin", 80.0)
		_cam_attr.auto_exposure_max_sensitivity = _t("aemax", 160.0)
	# the engine's eyes-adjusting is off (owner 2026-11-15: it jumped - "an immediate increase in brightness", in the
	# middle of zones; gone with it off): the exposure is fixed per zone, by day and by night (exposure_now). The look
	# panel can still turn it on ("ae") to compare.
	_cam_attr.auto_exposure_enabled = _t("ae", 0.0) > 0.5
	# (0.4, the engine's, made daylight 40% brighter); underground the eyes adjust less - the dark stays dark
	_cam_attr.auto_exposure_scale = _t("aescale_dungeon", 0.2) if dungeon else _t("aescale", 0.25)
	# the eyes adjust over a few seconds, not in blinks (owner 2026-11-12: daylight "blinking" brighter and brighter,
	# over and over - at 0.6 the exposure chased every change in the picture; measured standing still in Lough Derg's
	# daylight it swung a quarter of the picture's brightness, at 0.1 - 0.15 it holds steady)
	_cam_attr.auto_exposure_speed = _t("aespeed", 0.15)
	if _world:
		_world.camera_attributes = _cam_attr
	if low_clouds == null:
		low_clouds = LowCloudsS.new()
		low_clouds.setup(self)
		add_child(low_clouds)
	if snow_prints == null:
		snow_prints = SnowPrintsS.new()                  # footprints in the snow (owner 2026-12-18)
		snow_prints.setup(self)
		add_child(snow_prints)
	if shelter == null:
		shelter = ShelterS.new()                         # shelter from the rain under roofs (owner 2026-12-18)
		shelter.setup(self)
		add_child(shelter)
		if _splash:
			_splash.shelter = shelter
	if _mist == null:
		_mist = FogVolume.new()
		_mist.name = "GroundMist"
		_mist.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
		_mist.size = Vector3(220.0, 40.0, 220.0)
		_mist_mat = FogMaterial.new()
		_mist_mat.height_falloff = 0.35
		_mist_mat.edge_fade = 0.3
		_mist.material = _mist_mat
		add_child(_mist)
	_mist.visible = true
	_grade_key = ""
	_fog_glow = -1.0
	_remaster_frame(_phase_weights(hour()), Vector3.UP)


func _realm() -> String:
	if zone == null or dungeon:
		return ""
	var id := int(zone.info.id)
	if id < 100:
		return "alb"
	if id < 180:
		return "mid"
	if id < 249:
		return "hib"
	return ""


## Every frame while on: the fog of the hour and weather, the mist where you stand, the colour grade.
## The fixed exposure (2026-11-15, instead of the engine's eyes-adjusting): the zone's day value in daylight, its night
## value from dusk to dawn (day: 1 with the sun up, 0 below the horizon), the dungeon value underground. The values
## are what the eyes-adjusting settled on in each zone (tests/exposure_bake.gd -> game/data/zone_looks.json), so the
## world looks as it did, without the jumps.
func exposure_now(day: float) -> float:
	if dungeon:
		return _t("exposure_dungeon", EXPOSURE_DUNGEON)
	return lerpf(_t("exposure_night", EXPOSURE_NIGHT), _t("exposure", EXPOSURE_DAY), clampf(day, 0.0, 1.0))


const EXPOSURE_DAY := 1.07                 # (the median of 98 zones; 70 zones have their own values in zone_looks.json)
const EXPOSURE_NIGHT := 2.12
const EXPOSURE_DUNGEON := 1.65


func _remaster_frame(w: Dictionary = {}, sun_dir := Vector3.UP) -> void:
	if environment == null or zone == null:
		return
	var amount := clampf((float(zone.info.fog.get("amount", 15)) if dungeon else _fog_now().y) / 100.0, 0.0, 1.0)
	var dawn := float(w.get("dawn", 0.0))
	var dusk := float(w.get("dusk", 0.0))
	var night := float(w.get("night", 0.0))
	var mist := 0.0
	if dungeon:
		var fc: Array = zone.info.fog.get("color", [0.3, 0.3, 0.35])
		var col := Color(float(fc[0]), float(fc[1]), float(fc[2]))
		environment.volumetric_fog_density = 0.004 + 0.022 * amount   # Darkness Falls (85): 0.023
		environment.volumetric_fog_albedo = col.lerp(Color(0.8, 0.8, 0.85), 0.35)
		environment.volumetric_fog_emission = col * _t("dungeon_emit", 0.004)
		mist = 0.01 + 0.03 * amount
		if low_clouds:
			low_clouds.visible = false
	else:
		var haze := 0.0015 + 0.00012 * amount * 100.0     # the zone's own fog amount: 15 a light haze, 60 thick
		var wmist := float(wx.get("mist", 0.0)) * _t("wx_mist", 1.0)
		haze *= 1.0 + 2.0 * dawn + 0.5 * night + 0.6 * dusk + 2.0 * storm + 2.5 * wmist   # (the mist's patches: LowClouds' ground fog)
		environment.volumetric_fog_density = clampf(haze * _t("fog", 1.0), 0.0005, 0.04)
		# near-white: the light's own colour tints it (the zone fog's blue-grey made a cyan wash)
		environment.volumetric_fog_albedo = environment.fog_light_color.lerp(Color(1, 1, 1), _t("albedo_white", 0.8)) * _t("albedo", 0.85)
		environment.volumetric_fog_emission = environment.fog_light_color * (0.01 * night)
		mist = 0.05 * dawn + 0.025 * night + 0.015 * dusk + 0.02 * storm + 0.035 * wmist
		if low_clouds:                                       # (in the low cloud or the valley fog: in it, not beside it)
			low_clouds.frame(get_process_delta_time(), w, sun_dir)
			mist += _t("lc_mist", 0.09) * float(low_clouds.inside)
		# sunlight lights the haze strongly (shafts); the moon only faintly, and scattered less toward you - a bright
		# moon washed the whole night sky and the ground's colours out (owner 2026-10-28); bloom softer at night
		var day := clampf((sun_dir.y + 0.05) * 8.0, 0.0, 1.0)
		# the shafts are the sun's light in the haze: only as much as comes through the clouds (sun_open squared - a
		# thin veil already softens them), fewer in falling rain; under a closed sky the haze glows evenly (less
		# forward scattering) instead of one bright beam toward a sun no one can see (owner 2026-11-30)
		var rain_k := (1.0 - 0.6 * clampf(float(wx.get("rain", 0.0)), 0.0, 1.0)) * (1.0 - 0.6 * clampf(float(wx.get("mist", 0.0)), 0.0, 1.0))
		# with the cloud shadows on, the haze's light follows the whole sky's openness and the shaft volume below puts
		# the gaps in it (stage 3b); off, the gap above you lights all of it (stage 2)
		var so := sun_sky if _cs_on else sun_open
		var hz := _sun_over_ridge(sun_dir)
		if sun:
			sun.light_volumetric_fog_energy = lerpf(_t("moonfog", 0.15), _t("sunfog", 1.6) * hz, day) * so * so * rain_k
		environment.volumetric_fog_anisotropy = lerpf(_t("overcast_aniso", 0.15),
				lerpf(_t("moon_aniso", 0.3), _t("aniso", 0.7), day), so * (1.0 - 0.6 * clampf(float(wx.get("mist", 0.0)), 0.0, 1.0)))
		environment.fog_sun_scatter = _t("scatter", 0.12) * sun_open * hz
		# the haze under a closed sky still lit, by the sky's own light (unlit, a thick mist went navy blue)
		environment.volumetric_fog_ambient_inject = _t("inject", 0.2) + _t("overcast_inject", 0.6) * (1.0 - so)
		_shafts_frame()
		environment.glow_intensity = lerpf(_t("glow_night", 0.3), _t("glow", 0.5), day)
		environment.tonemap_exposure = exposure_now(day)
	var glow := 1.0 if dungeon else lerpf(_t("lampday", 0.1), 1.0, night_level)
	var zs := _zones()
	if absf(glow - _fog_glow) > 0.02 or zs.size() != _glow_zones:   # (and newly loaded zones of the region)
		_fog_glow = glow
		_glow_zones = zs.size()
		for zl in zs:
			(zl as ZoneLoader).set_fog_glow(glow)
	mist *= _t("mist", 1.0)
	if _mist and _follow:
		_mist_mat.density = mist
		_mist.visible = mist > 0.002
		_mist.global_position = _follow.global_position + Vector3(0.0, 2.0, 0.0)
		_mist_mat.albedo = environment.volumetric_fog_albedo
	_update_grade(night, dawn + dusk)
	# bounce light (SDFGI) replaces the zone's flat ambient light: the zone's own tint is put back on every world
	# surface as a fill the shader adds (owner 2026-10-29: "a real fix" - nights and shade keep their colour)
	var fill := Vector3.ZERO
	if gi and not dungeon and environment.sdfgi_enabled:
		var a := environment.ambient_light_color * environment.ambient_light_energy * _t("fill", 0.85)
		fill = Vector3(a.r, a.g, a.b)
	if fill != _fill_now:
		_fill_now = fill
		RenderingServer.global_shader_parameter_set("zone_fill", fill)
	_life_tick(sun_dir)


func _update_grade(night: float, twilight: float) -> void:
	var now := Time.get_ticks_msec()
	if now < _grade_at and _grade_key != "":
		return
	_grade_at = now + 250
	var g: Array = REALM_GRADES.get(_realm(), REALM_GRADES[""])
	var shadow: Color = g[0]
	var high: Color = g[1]
	var sat := float(g[2]) * _t("sat", 1.0)
	var con := float(g[3]) * _t("con", 1.0)
	shadow = shadow * Color(1, 1, 1).lerp(Color(0.92, 0.96, 1.10), night)
	high = high * Color(1, 1, 1).lerp(Color(1.06, 1.0, 0.9), twilight).lerp(Color(0.96, 0.98, 1.04), night)
	sat *= lerpf(1.0, 0.85, night) * lerpf(1.0, 0.8, storm)
	con *= lerpf(1.0, 0.97, storm)
	var key := "%.2f %.2f %.2f %.2f %.2f %.2f %.2f %.2f" % [shadow.r, shadow.g, shadow.b, high.r, high.g, high.b, sat, con]
	if key == _grade_key:
		return
	_grade_key = key
	environment.adjustment_enabled = true
	environment.adjustment_saturation = sat
	environment.adjustment_contrast = con
	environment.adjustment_brightness = 1.0
	# a per-channel curve (the engine's 1D colour correction): each channel x -> x * tint(x), the tint going from
	# the shadow colour in the dark end to the highlight colour in the bright end - split toning.
	# Written into the same texture in place (owner 2026-12-06, the zone-border flicker: a GradientTexture1D handed a
	# new gradient rebuilds itself a moment later, and until then the picture went ungraded - bluer, flatter - so every
	# rebuild blinked; the look blend rebuilt it twice a second for its four seconds, measured on the owner's video as
	# the sky flipping between two colours every half second)
	var img := Image.create(256, 1, false, Image.FORMAT_RGB8)
	for i in 256:
		var x := i / 255.0
		var t := shadow.lerp(high, smoothstep(0.0, 1.0, x))
		img.set_pixel(i, 0, Color(clampf(x * t.r, 0.0, 1.0), clampf(x * t.g, 0.0, 1.0), clampf(x * t.b, 0.0, 1.0)))
	if _grade_tex == null:
		_grade_tex = ImageTexture.create_from_image(img)
		environment.adjustment_color_correction = _grade_tex
	else:
		_grade_tex.update(img)
		if environment.adjustment_color_correction != _grade_tex:
			environment.adjustment_color_correction = _grade_tex


const FxLight := preload("res://game/fx_light.gd")


## The rest of the remastered look outside the sky: the player's belt lantern, flickering fires (and their shadows),
## light from spell and weapon effects.
func _set_extras(on: bool) -> void:
	ZoneLoader.flicker_enabled = on
	FxLight.set_enabled(on)
	for zl in _zones():
		(zl as ZoneLoader).set_remastered_lights(on)
	if _follow and _follow.has_method("set_lantern"):
		_follow.set_lantern(on)


# ---------------------------------------------------------------- remastered weather (claude 2026-10-30)
## The sky's ray-marched clouds (sky.gdshader), thickening and darkening with the storm; the wind in the trees rising
## with it; lightning in heavy storms; the ground and stone getting wet in the rain and drying after. All tunable in the
## look panel (WEATHER); none of it in the classic look.
var _cloud_clock := 0.0
## How much of the sun (or the moon) comes through the clouds in its way, 0..1, eased (owner 2026-11-30: sun shafts
## blinding in storms, "they really shouldn't exist in true overcast conditions, and if they do peak through, it
## should come through the cloud layer"). The sky's own cloud map (sky.gdshader cloud_density, without its fine
## detail) sampled along the light through the cloud slab: a gap drifting across the sun brings a sunny spell, shafts
## and shadows, then it closes again. The clouds sit around you (metres from the eye), so it changes with the wind,
## not with where you walk.
var sun_open := 1.0
var _open_target := 1.0
var _open_left := 0.0
## How open the sky is as a whole (no overcast: 1), without where its gaps are - the sun's strength everywhere while
## the cloud shadows (below) put the gaps on the land.
var sun_sky := 1.0
var _sky_target := 1.0
## Cloud shadows (owner 2026-11-30, stage 3a): the clouds are fixed to the world (_cloud_origin: the camera's place in
## the region, metres - the sky shader's cloud_origin), and a map of how much sun gets through them round the camera
## (CS_SIZE across, CS_RES texels, drawn on the GPU from the sky's own cloud map: CLOUD_MAP_SHADER) is handed to every
## lit shader (cloud_shade.gdshaderinc: global cloud_shadow_map / cloud_shadow_tex). Options: CLOUD SHADOWS.
var _cloud_origin := Vector2.ZERO
var _cs_vp: SubViewport
var _cs_mat: ShaderMaterial
var _cs_left := 0.0
var _cs_on := false
var _cs_w := -1.0
const CS_SIZE := 3200.0
## The shafts (stage 3b, owner 2026-12-01): most of the haze moved into a fog volume round the camera whose fog shader
## takes the cloud shadow map along the light - its haze scatters the sun fully under a gap and only a little in a
## cloud's shadow, so the sun shafts drop from the gaps, slanted with the sun, and the buildings' and trees' own
## shadows still cut them (the sun's shadows in the haze). The rest of the haze stays even (the world's fog).
var _shaft_vol: FogVolume
var _shaft_mat: ShaderMaterial
const CS_RES := 256
var _wet := 0.0
var _wet_set := -1.0
var _wind_set := -1.0
var _flash := 0.0
var _flash_next := 6.0
var _flash_pulses := 0
var _flash_rng := RandomNumberGenerator.new()
signal lightning(strength: float)        # a lightning flash (ZoneAudio: the thunder after it)


## How hard it rains now: 0 dry .. 1 the heaviest (the rain particles' share).
func rain_amount() -> float:
	return _rain.amount_ratio if _rain and _rain.emitting else 0.0


func _weather_fx(delta: float, sun_dir: Vector3) -> void:
	if dungeon or _sky_mat == null:
		_weather_off()
		return
	var on := _t("clouds", 1.0) > 0.5
	_sky_mat.set_shader_parameter("remaster_clouds", 1.0 if on else 0.0)
	_sky_mat.set_shader_parameter("cloud_full", _t("cloud_full", 0.0))
	_sky_mat.set_shader_parameter("cloud_jitter", _t("cloud_jitter", 0.4))
	if not on:                                            # (no clouds drawn: how overcast it is, without the gaps)
		var cv := float(wx.get("cover", storm)) if not wx.is_empty() else storm
		sun_open = move_toward(sun_open, 1.0 - smoothstep(0.6, 0.97, cv), delta / 3.0)
		sun_sky = sun_open
		_cloud_shadows_off()
	if on:
		if wx.is_empty():
			_sky_mat.set_shader_parameter("cloud_cover", lerpf(_t("cloud_cover", 0.5), 0.97, storm))
			_sky_mat.set_shader_parameter("front_on", 0.0)
		else:
			# the weather systems laid out across the sky: this one overhead, the next coming in from the west (it
			# reaches you over the last fifth of this one), the last going away east
			_sky_mat.set_shader_parameter("cloud_cover", clampf(float(wx.cover) * _t("cover", 1.0), 0.0, 1.0))
			_sky_mat.set_shader_parameter("front_on", 1.0)
			_sky_mat.set_shader_parameter("front", Vector4(float(wx.here_cover), float(wx.next_cover), float(wx.prev_cover), float(wx.f)))
			_sky_mat.set_shader_parameter("front_storm", Vector3(float(wx.here_storm), float(wx.next_storm), float(wx.prev_storm)))
		_sky_mat.set_shader_parameter("cloud_storm", storm)
		_feed_cells()
		_cloud_clock += delta * (1.0 + 2.5 * storm) * _t("cloud_speed", 1.0)
		_sky_mat.set_shader_parameter("cloud_clock", _cloud_clock)
		_cloud_origin = _cloud_origin_now()
		_sky_mat.set_shader_parameter("cloud_origin", _cloud_origin)
		var md: Vector3 = sky_now.get("moon", -sun_dir)
		var lit_dir := sun_dir if sun_dir.y > -0.05 else (md if md.y > 0.0 else Vector3(-sun_dir.x, 0.35, -sun_dir.z).normalized())
		_sky_mat.set_shader_parameter("cloud_light_dir", lit_dir)
		_sun_through(lit_dir, delta)
		_cloud_shadows(lit_dir, delta)
		var light := Color(0, 0, 0)
		var day := clampf((sun_dir.y + 0.05) * 6.0, 0.0, 1.0)
		if sun:                                                   # (moonlit clouds dimmer than the moonlit ground)
			light = sun.light_color * clampf(sun.light_energy, 0.0, 3.0) * _t("cloud_sun", 0.9) * lerpf(0.4, 1.0, day)
		_sky_mat.set_shader_parameter("cloud_sun", Vector3(light.r, light.g, light.b))
		var zen: Color = _sky_mat.get_shader_parameter("canopy_zenith") if _sky_mat.get_shader_parameter("canopy_zenith") is Color else Color(0.5, 0.6, 0.7)
		var grey := zen.get_luminance()
		var amb := zen.lerp(Color(grey, grey, grey), 0.45) * _t("cloud_shade", 1.1) * lerpf(0.6, 1.0, day)
		_sky_mat.set_shader_parameter("cloud_amb", Vector3(amb.r, amb.g, amb.b))
	# lightning: a heavy storm's flashes, one to three flickers each
	var bolts := _t("lightning", 1.0)
	var severe := bool(wx.get("severe_now", false)) and not _snowing()
	var local_bolts := (float(wx.bolt) > 0.3 or severe) if not wx.is_empty() else (storm > 0.6 and not _snowing())
	_far_lightning(delta, sun_dir)
	if local_bolts and bolts > 0.0:
		_flash_next -= delta
		if _flash_next <= 0.0:
			_lightning_event(severe, sun_dir)
	if _flash > 0.0:
		_flash = maxf(_flash - delta * 7.0, 0.0)
		if _flash == 0.0 and _flash_pulses > 1:
			_flash_pulses -= 1
			_flash = _flash_rng.randf_range(0.4, 0.9)
	_sky_mat.set_shader_parameter("flash", _flash * bolts)
	if _flash > 0.0:
		environment.ambient_light_energy += _flash * bolts * 0.9
	# the wind picks up with the storm - and blows from somewhere, in gusts (owner 2026-12-03: "windy and clear ... the
	# wind is ripping through as a front passes, and the trees are swaying")
	var wind := _t("wind", 1.0) * (1.0 + _t("storm_wind", 1.5) * storm)
	if not wx.is_empty():
		wind = _t("wind", 1.0) * float(wx.wind)
	_wind_tick(delta, wind)
	wind = wind_now
	if absf(wind - _wind_set) > 0.01:
		_wind_set = wind
		RenderingServer.global_shader_parameter_set("wind_strength", wind)
		Fig3Figure.wind = wind
	if wind_dir.distance_to(_wind_dir_set) > 0.01:
		_wind_dir_set = wind_dir
		RenderingServer.global_shader_parameter_set("wind_dir", wind_dir)
		Fig3Figure.wind_dir = wind_dir                  # (claude 2026-12-14, cloak cloth: the breeze in the cloth)
	_water_fx(sun_dir)
	_night_sky(sun_dir)
	# wet in the rain (a minute to soak), dry after it (three minutes)
	var raining := _rain.amount_ratio if _rain and _rain.emitting else 0.0
	var target := clampf(maxf(raining * 1.6, _ground_wet * 0.85), 0.0, 1.0)   # (and the ground still wet after rain)
	_wet = move_toward(_wet, target, delta / (60.0 if target > _wet else 180.0))
	var wet := _wet * _t("wet", 1.0)
	if absf(wet - _wet_set) > 0.004:
		_wet_set = wet
		RenderingServer.global_shader_parameter_set("wetness", wet)
	# snow lying on the ground and on everything facing up (WeatherModel.snow_cover; Options: SEASONS & SNOW)
	var sc := snow_cover * _t("snow_cover", 1.0) if _t("seasons", 1.0) > 0.5 else 0.0
	sc = maxf(sc, _sm_max)                                   # (the shaders' gate: the most lying anywhere on the map)
	if absf(sc - _snow_set) > 0.004:
		_snow_set = sc
		RenderingServer.global_shader_parameter_set("snow_cover", sc)
	# a rainbow: after a shower or a storm has passed, with the sun out and low behind you
	var bow := 0.0
	if not wx.is_empty():
		var sun_up := rad_to_deg(asin(clampf(sun_dir.y, -1.0, 1.0)))
		bow = float(wx.rainbow) * smoothstep(1.0, 6.0, sun_up) * (1.0 - smoothstep(34.0, 42.0, sun_up)) \
				* (1.0 - smoothstep(0.75, 0.95, float(wx.cover))) * _t("rainbow", 1.0)
	_sky_mat.set_shader_parameter("rainbow", bow)
	_sev_shown = move_toward(_sev_shown, 1.0 if bool(wx.get("severe_now", false)) else 0.0, delta / 30.0)
	_sky_mat.set_shader_parameter("severe", _sev_shown * _t("severe_sky", 1.0))


var _sev_shown := 0.0


## The storm cells nearest you into the sky (where they are from you, in metres; how big; how strong).
func _feed_cells() -> void:
	var at := region_xy()
	var list := []
	for c in _cells:
		# (in the sky four times as far off and as wide as on the ground - 0.1 m a unit, not 0.025: the clouds are at
		# real heights, 1.2 to 2.6 km, and a cell a zone across would be a thin column there; this way it stands as a
		# tower on the horizon from afar, in the same direction, and fills the sky once it is over you)
		var d := Vector2(float(c[0]) - at.x, float(c[1]) - at.y) * 0.1
		list.append([d.length(), Vector4(d.x, d.y, float(c[2]) * 0.1, float(c[3]))])
	list.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var arr := []
	for i in mini(list.size(), 4):
		arr.append(list[i][1])
	while arr.size() < 4:
		arr.append(Vector4(0, 0, 1, 0))
	_sky_mat.set_shader_parameter("storm_cells", PackedVector4Array(arr))
	_sky_mat.set_shader_parameter("cells_n", mini(list.size(), 4))


## Life in the air (AmbientLife): fireflies, falling leaves, snow, dungeon dust round the player.
const AmbientLife := preload("res://game/ambient_life.gd")
var _life: AmbientLife


func _snowing() -> bool:
	if not wx.is_empty():
		return remastered and zone != null and not dungeon and float(wx.snow) > 0.01
	return remastered and zone != null and not dungeon and AmbientLife.snowy(int(zone.info.get("id", -1)))


## SNOW ON PEOPLE (owner 2026-12-18: "a dusting on shoulders, heads, anything up facing"): while it snows where you
## are, a dusting gathers on everyone's upward faces (heads, shoulders, the tops of packs) - a couple of minutes to
## build to the snowfall's own, gone in about a minute out of it (or indoors). The figures' shaders read snow_dust.
var snow_dust := 0.0
var _dust_set := -1.0
func _dust_tick(delta: float) -> void:
	var fall := snow_amount() if remastered else 0.0
	var want := clampf(0.35 + fall * 0.9, 0.0, 1.0) if fall > 0.03 and not is_sheltered() else 0.0
	snow_dust = move_toward(snow_dust, want, delta / (120.0 if want > snow_dust else 60.0))
	if dust_forced >= 0.0:
		snow_dust = dust_forced
	if absf(snow_dust - _dust_set) > 0.004 or (snow_dust == 0.0 and _dust_set != 0.0):
		_dust_set = snow_dust
		RenderingServer.global_shader_parameter_set("snow_dust", snow_dust)
## A roof over your head now (world/shelter.gd) - out of the rain and the snow.
func is_sheltered() -> bool:
	return shelter != null and bool(shelter.sheltered)
## (tests) the dusting held at this (-1: the weather's)
var dust_forced := -1.0


## How hard it snows here now (0..1).
func snow_amount() -> float:
	if dungeon or zone == null:
		return 0.0
	if not wx.is_empty():
		return clampf(float(wx.snow) * _t("snow", 1.0), 0.0, 1.0)
	return clampf(storm * 1.3 - 0.1, 0.0, 1.0) if AmbientLife.snowy(int(zone.info.get("id", -1))) else 0.0


## A thunderstorm coming in from the west (the next system's lightning, as its front draws near): far bolts low over
## the western horizon now and then, the thunder long after and faint.
var _far_next := 8.0
var _bolt := 0.0
var _bolt_rng := RandomNumberGenerator.new()


func _far_lightning(delta: float, _sun_dir: Vector3) -> void:
	var coming := 0.0
	if not wx.is_empty():
		coming = float(wx.next_bolt) * 0.6
		if float(wx.bolt) > 0.3:
			coming = maxf(coming, 0.6)                    # (in the storm: bolts in the distance too)
	coming *= _t("far_lightning", 1.0)
	if _bolt > 0.0:
		_bolt = maxf(_bolt - delta * 5.0, 0.0)
		_sky_mat.set_shader_parameter("bolt", Vector4(_bolt_az.x, _bolt_az.y, _bolt_seed, _bolt))
	if coming <= 0.05:
		return
	_far_next -= delta
	if _far_next > 0.0:
		return
	_far_next = _bolt_rng.randf_range(4.0, 14.0) / coming
	var west := float(wx.bolt) <= 0.3                     # (coming: the west; in it: anywhere)
	var az := _bolt_rng.randf_range(-0.9, 0.9) if west else _bolt_rng.randf_range(-PI, PI)
	var dir := Vector2(-cos(az), sin(az)) if west else Vector2(cos(az), sin(az))
	_bolt_az = dir
	_bolt_seed = _bolt_rng.randf_range(0.0, 100.0)
	_bolt = _bolt_rng.randf_range(0.6, 1.0)
	_sky_mat.set_shader_parameter("bolt", Vector4(dir.x, dir.y, _bolt_seed, _bolt))
	far_lightning.emit(_bolt * 0.35, _bolt_rng.randf_range(4.0, 9.0))


var _bolt_az := Vector2(-1, 0)
var _bolt_seed := 0.0


# ---------------------------------------------------------------- the wild weather (owner 2026-12-03)
## "I want it feeling like 'oh shit, it's really bad weather' when the severe weather shows up" - and something of it in
## the ordinary weather: a downpour of a rain, a blustery clear day with a front ripping through, a heavy snowfall.
## The wind has a direction (the weather comes in from the west: it blows east, wandering) and gusts; the rain slants
## with it, the snow drives with it, the trees lean with it; lightning crackles through the clouds and strikes the land
## round you, the nearer the louder (ZoneAudio: the thunder, the rain and the wind).

var wind_dir := Vector2(1, 0)              # where the wind blows to (x east, y south), length 1
var wind_now := 1.0                        # the wind's strength with its gusts this moment
var _wind_dir_set := Vector2(0, 0)
var _wind_t := 0.0
var _windy_mix := 0.0                      # the weather's character, eased in and out over a minute
var _heavy_mix := 0.0
var _windy_want := 0.0
var _heavy_want := 0.0
var _gust := 0.0
var _wind_az := 0.0
signal strike(distance_m: float, strength: float)   # a bolt to the ground (ZoneAudio: its crack and its thunder)
const LightningStrike := preload("res://game/lightning_strike.gd")


## The wind's direction and gusts: east by the fronts, wandering slowly (a quarter turn either way over the hours, and
## a little within a minute); the gusts the stronger the wind, a few seconds each.
func _wind_tick(delta: float, base: float) -> void:
	_wind_t += delta
	var unix := now_unix()
	var az := 0.3 * sin(unix / 2700.0) + 0.2 * sin(unix / 830.0 + 1.3) + 0.12 * sin(_wind_t * 0.21)
	if not wx.is_empty():                                   # (the system's own wind: WeatherModel wind_az)
		_wind_az = lerp_angle(_wind_az, float(wx.get("wind_az", 0.0)), clampf(delta / 40.0, 0.0, 1.0))
		az += _wind_az
	wind_dir = Vector2(cos(az), sin(az))
	var g := 0.5 + 0.5 * sin(_wind_t * 0.37) * sin(_wind_t * 0.113 + 0.7)   # (0..1, a slow beat)
	var spike := maxf(0.0, sin(_wind_t * 0.71 + 2.0 * sin(_wind_t * 0.19)))
	_gust = g * 0.6 + spike * spike * 0.4
	var amp := clampf(0.12 + 0.11 * base, 0.12, 0.6) * _t("gusts", 1.0)
	wind_now = base * (1.0 + amp * (_gust * 2.0 - 0.6))



## /wx with a kind held: that kind at its wildest (tests).
func _character_forced(l: Dictionary) -> void:
	var kind := int(l.get("kind", 0))
	_windy_want = 1.0 if kind in [0, 1, 2] and _t("force_windy", 0.0) > 0.5 else 0.0
	_heavy_want = 1.0 if kind in [5, 6, 7, 9, 10, 11, 12, 13] else 0.0
	_windy_mix = _windy_want
	_heavy_mix = _heavy_want
	_apply_character(l, 0.0)


func _apply_character(l: Dictionary, step_s: float) -> void:
	if step_s > 0.0:
		_windy_mix = move_toward(_windy_mix, _windy_want, step_s / 60.0)
		_heavy_mix = move_toward(_heavy_mix, _heavy_want, step_s / 60.0)
	var wind := float(l.get("wind", 1.0))
	var rain := float(l.get("rain", 0.0))
	var snow := float(l.get("snow", 0.0))
	var mist := float(l.get("mist", 0.0))
	# blustery: the wind ripping through under a clear sky
	wind = lerpf(wind, maxf(wind * 2.8, 2.6), _windy_mix)
	# heavy: rain to the full, the air grey with it; snow to the full, driven, the land whiting out
	if rain > 0.05:
		rain = lerpf(rain, 1.0, _heavy_mix)
		mist = lerpf(mist, maxf(mist, 0.32), _heavy_mix)
		wind = lerpf(wind, maxf(wind, 1.7), _heavy_mix * 0.6)
	if snow > 0.05:
		snow = lerpf(snow, 1.0, _heavy_mix)
		wind = lerpf(wind, maxf(wind, 2.4), _heavy_mix)
		mist = lerpf(mist, maxf(mist, 0.5), _heavy_mix)
	l.wind = wind
	l.rain = rain
	l.snow = snow
	l.mist = mist
	l.windy = _windy_mix
	l.heavy = _heavy_mix


## A lightning flash: in the clouds (a flicker through them, a crackle across the sky) or down to the ground (a bolt
## round you - in severe weather more often and nearer - its thunder by how far off it struck).
func _lightning_event(severe: bool, sun_dir: Vector3) -> void:
	var kind := int(wx.get("kind", 7)) if not wx.is_empty() else 7
	var gale := kind == 13
	_flash_pulses = _flash_rng.randi_range(1, 3)
	if severe and not gale:
		_flash_next = _flash_rng.randf_range(1.2, 4.0)
	elif gale:
		_flash_next = _flash_rng.randf_range(4.0, 11.0)
	else:
		_flash_next = _flash_rng.randf_range(3.5, 10.0) / maxf(storm, 0.6)
	_flash_next /= maxf(_t("lightning_rate", 1.0), 0.1)
	var to_ground := _flash_rng.randf() < (0.55 if severe else 0.35) * _t("strikes", 1.0)
	if not to_ground or _follow == null:
		# in the clouds: the sky lights from within, and a crackle of a bolt runs across it
		_flash = _flash_rng.randf_range(0.45, 0.9) * (1.3 if severe else 1.0)
		lightning.emit(_flash * 0.7)
		var az := _flash_rng.randf_range(-PI, PI)
		_bolt_az = Vector2(cos(az), sin(az))
		_bolt_seed = _flash_rng.randf_range(0.0, 100.0)
		_bolt = _flash_rng.randf_range(0.7, 1.0)
		_sky_mat.set_shader_parameter("bolt", Vector4(_bolt_az.x, _bolt_az.y, _bolt_seed, _bolt))
		return
	# down to the ground
	var near := severe and _flash_rng.randf() < 0.22
	var d := _flash_rng.randf_range(70.0, 220.0) if near else (_flash_rng.randf_range(160.0, 900.0) if severe else _flash_rng.randf_range(350.0, 1600.0))
	var az2 := _flash_rng.randf_range(-PI, PI)
	var me := _follow.global_position
	var at := me + Vector3(cos(az2), 0.0, sin(az2)) * d
	var gy := _ground_y(at.x, at.z)
	if not is_finite(gy):
		gy = me.y
	var cam := get_viewport().get_camera_3d()
	var eye := cam.global_position if cam else me
	var bolt := LightningStrike.new()
	bolt.strength = clampf(1.25 - d / 1600.0, 0.5, 1.2) * _t("lightning", 1.0)
	add_child(bolt)
	bolt.build(Vector3(at.x, gy + _flash_rng.randf_range(380.0, 520.0), at.z), Vector3(at.x, gy, at.z), eye, _flash_rng,
			clampf(d * 0.004, 0.9, 5.0))
	_flash = clampf(1.6 - d / 1200.0, 0.5, 1.6)
	strike.emit(d, _flash)
signal far_lightning(strength: float, delay_s: float)   # ZoneAudio: far thunder, long after


func _life_tick(sun_dir: Vector3) -> void:
	if _life == null:
		_life = AmbientLife.new()
		_life.name = "AmbientLife"
		add_child(_life)
	var at: Vector3                                          # round the camera (what sees them), else the player
	var cam := get_viewport().get_camera_3d()
	if cam:
		at = cam.global_position
	elif _follow:
		at = _follow.global_position
	else:
		return
	var daylight := clampf((sun_dir.y + 0.05) * 6.0, 0.0, 1.0)
	if "--life-log" in OS.get_cmdline_user_args() and Engine.get_process_frames() % 120 == 0:
		print("[life] zone %s storm %.2f snowing %s night %.2f at %s" % [zone.info.get("id"), storm, _snowing(), night_level, at])
	_life.wind_dir = wind_dir                                # (the snow driven with the wind)
	_life.tick(at, _zones(), int(zone.info.get("id", -1)), dungeon, night_level, storm,
			_wind_set if _wind_set > 0.0 else 1.0, daylight, Callable(self, "_t"), _realm(), snow_amount(),
			season() if _t("seasons", 1.0) > 0.5 else 1, _firefly_doy())


## The day of the year for the fireflies (midsummer when the seasons are off; tests: --tune=firefly_doy:N).
func _firefly_doy() -> float:
	if _t("firefly_doy", -1.0) >= 0.0:
		return _t("firefly_doy", 180.0)
	if _t("seasons", 1.0) <= 0.5:
		return 180.0
	var d: Dictionary = sky_now.get("date", {})
	return float(d.get("doy", 180)) + float(d.get("hour", 0.0)) / 24.0 if not d.is_empty() else 180.0


## The night sky (remastered): the moon's phases - 29.5 game days new to new (world_clock.gd), its light waxing and waning -
## and in Midgard (and Snowdonia) the northern lights on some clear nights, stronger on some than others.
var moon_illumination := 1.0


var _moon_base := Color(1.0, 0.97, 0.75)
## (claude 2026-12-11, bug doc: northern lights) Albion's and Hibernia's northernmost zones - Black Mountains North,
## Llyn Barfog; Connacht, Cliffs of Moher - where the northern lights show now and then in winter (Clock.aurora_south).
## (Snowdonia, 12, is a snow zone and already has Midgard's.)
const AURORA_SOUTH_ZONES := [3, 7, 203, 207]
var eclipse_now := 0.0                                      # how much of the sun is covered (Clock.eclipse_at)
var blood_now := 0.0                                        # a blood moon tonight (Clock.blood_moon)


func _night_sky(sun_dir: Vector3) -> void:
	var ph := float(sky_now.get("phase", 0.5))          # (Clock: 29.5 game days new to new)
	if _t("moon_phase", -1.0) >= 0.0:                         # tests: --tune=moon_phase:0.25
		ph = _t("moon_phase", 0.5)
	moon_illumination = (1.0 - cos(ph * TAU)) * 0.5
	_sky_mat.set_shader_parameter("moon_phase_on", 1.0)
	_sky_mat.set_shader_parameter("moon_phase", ph)
	if sun and sun_dir.y <= -0.05:                            # the moon lights the night: less of it, less light, none once set
		var md: Vector3 = sky_now.get("moon", -sun_dir)
		sun.light_energy *= lerpf(_t("newmoon_light", 0.4), 1.0, moon_illumination * clampf(md.y * 5.0 + 0.3, 0.0, 1.0))
	# the northern lights: Midgard's, or a snow zone's, clear nights - the calendar's (Clock.aurora, the same nights the
	# server blesses and the map's calendar marks: winter's, some of them)
	var night := Clock.night_no(now_unix())
	var a := 0.0
	var zid := int(zone.info.get("id", -1)) if zone else -1
	var mid_sky := _realm() == "mid" or AmbientLife.snowy(zid)
	if mid_sky or zid in AURORA_SOUTH_ZONES:
		# (claude 2026-12-11, bug doc: northern lights) Albion's / Hibernia's north: winter only, rarer, fainter
		var strength := Clock.aurora(night) if mid_sky else Clock.aurora_south(night)
		if _t("aurora_force", -1.0) >= 0.0:
			strength = _t("aurora_force", 1.0)
		var dark := clampf(-sun_dir.y * 6.0, 0.0, 1.0)
		a = strength * dark * clampf(1.0 - storm * 2.5, 0.0, 1.0) * _t("aurora", 1.0)
	_sky_mat.set_shader_parameter("aurora", a)
	_sky_mat.set_shader_parameter("aurora_time", Time.get_ticks_msec() / 1000.0)
	_wonders_sky(sun_dir, night)
	_star_sky(sun_dir)


## The calendar's wonders in the sky (RealmPhenomena.cs; world_clock.gd): a blood moon - the moon red, its light on the
## land reddened - and an eclipse of the sun at midday on some new moons - the moon's disc across the sun, the day
## dimming to dusk at totality with the corona round the dark disc and the brightest stars out.
## Tests: --tune=blood_force:1, --tune=eclipse_force:0.95.
func _wonders_sky(sun_dir: Vector3, night: int) -> void:
	var b := 1.0 if Clock.blood_moon(night) else 0.0
	if _t("blood_force", -1.0) >= 0.0:
		b = _t("blood_force", 1.0)
	blood_now = move_toward(blood_now, b, get_process_delta_time() * 0.2)
	_sky_mat.set_shader_parameter("moon_color", _moon_base.lerp(Color(1.0, 0.3, 0.2, _moon_base.a), blood_now * 0.85))
	if sun and sun_dir.y <= -0.05 and blood_now > 0.0:
		sun.light_color = sun.light_color.lerp(Color(1.0, 0.42, 0.35), 0.55 * blood_now)
	var e := Clock.eclipse_at(now_unix())
	if _t("eclipse_force", -1.0) >= 0.0:
		e = _t("eclipse_force", 0.95)
	eclipse_now = e
	_sky_mat.set_shader_parameter("eclipse", e)
	if e > 0.0 and sun and sun_dir.y > -0.05:
		var dark := smoothstep(0.55, 1.0, e)
		sun.light_energy *= lerpf(1.0, 0.06, dark)
		environment.ambient_light_energy *= lerpf(1.0, 0.3, dark)
		_sky_mat.set_shader_parameter("star_visibility", maxf(float(_sky_mat.get_shader_parameter("star_visibility")), 0.55 * smoothstep(0.85, 1.0, e)))


## The real night sky (owner 2026-11-29: "our real sky emphasized ... Make the milky way pop though"): the star map
## (content/sky/starfield.png, every star to magnitude 7.5 and the Milky Way) turned as the real sky turns - for the
## realm's latitude (Midgard's further north), the hour, and the season (one a week: the summer nights show the
## Milky Way's bright heart low in the south, autumn's Cassiopeia and Cygnus overhead, winter's Orion) - its faint
## parts washed out by a bright moon, and now and then a shooting star.
const STAR_LAT := {"hib": 53.5, "alb": 52.0, "mid": 60.0}
const SEASON_LST_H := [13.0, 19.0, 1.0, 7.0]           # the sidereal time at midnight, spring .. winter
var _star_map: Texture2D
var _star_set := false
var _meteor_next := 30.0
var _meteor_t := -1.0
var _meteor_rng := RandomNumberGenerator.new()


func _star_sky(sun_dir: Vector3) -> void:
	var on := _t("star_map", 1.0) > 0.5
	if on and _star_map == null:
		# (read as a plain image - no import step: the star map is a fixed 4096 x 2048 picture, drawn without mipmaps)
		var img := Image.load_from_file("res://content/sky/starfield.png") if FileAccess.file_exists("res://content/sky/starfield.png") else null
		_star_map = ImageTexture.create_from_image(img) if img and not img.is_empty() else null
	on = on and _star_map != null
	_sky_mat.set_shader_parameter("star_map_on", 1.0 if on else 0.0)
	if not on:
		return
	if not _star_set:
		_star_set = true
		_sky_mat.set_shader_parameter("star_map", _star_map)
	_sky_mat.set_shader_parameter("star_lat", deg_to_rad(Clock.lat(_realm() if _realm() != "" else "other")))
	var lst_h := float(sky_now.get("lst", 0.0))          # (Clock: the stars turn with the hour and the year)
	_sky_mat.set_shader_parameter("star_lst", fposmod(lst_h, 24.0) / 24.0 * TAU)
	_sky_mat.set_shader_parameter("star_gain", _t("star_gain", 2.2))
	_sky_mat.set_shader_parameter("milky_gain", _t("milky_gain", 1.7))
	_sky_mat.set_shader_parameter("star_sat", _t("star_sat", 1.35))
	_sky_mat.set_shader_parameter("twinkle", _t("twinkle", 0.5))
	var dark := clampf(-sun_dir.y * 6.0, 0.0, 1.0)
	_sky_mat.set_shader_parameter("moon_wash", 0.035 * moon_illumination * dark * _t("moon_wash", 1.0))
	# a shooting star: on a dark, clear night, one every minute or two
	var dt := get_process_delta_time()
	if _meteor_t >= 0.0:
		_meteor_t += dt / 0.9
		if _meteor_t > 1.3:
			_meteor_t = -1.0
		_sky_mat.set_shader_parameter("meteor_t", _meteor_t)
	elif dark > 0.8 and storm < 0.3 and _t("meteors", 1.0) > 0.0:
		# a meteor shower (Clock.SHOWERS) under way: far more of them, most streaking away from its radiant while it is
		# up - the Perseids' or the Geminids' peak night one every few seconds
		var d: Dictionary = sky_now.get("date", {})
		var sh: Array = Clock.shower_at(float(d.get("doy", 0)) + float(d.get("hour", 0.0)) / 24.0) if not d.is_empty() else [0.0, []]
		var act := float(sh[0]) * _t("shower_gain", 1.0)
		var rad := Vector3.ZERO
		if act > 0.02:
			var lat := Clock.lat(_realm() if _realm() != "" else "other")
			var ha := (float(sky_now.get("lst", 0.0)) - float(sh[1][4])) / 24.0 * TAU
			rad = Clock.sky_dir(ha, deg_to_rad(float(sh[1][5])), lat)
			if rad.y < 0.05:
				act *= 0.15                                   # (the radiant below the horizon: hardly any)
		_meteor_next -= dt * _t("meteors", 1.0) * (1.0 + 11.0 * act)
		if _meteor_next <= 0.0:
			_meteor_next = _meteor_rng.randf_range(45.0, 130.0)
			var a: Vector3
			var b: Vector3
			if act > 0.02 and rad.y >= 0.05 and _meteor_rng.randf() < act / (act + 0.09):
				# a shower meteor: starts 15 to 60 degrees from the radiant, runs straight away from it
				var away := Vector3.UP.cross(rad).normalized() if absf(rad.y) < 0.99 else Vector3.RIGHT
				away = away.rotated(rad, _meteor_rng.randf_range(-PI, PI))
				a = rad.rotated(away.cross(rad).normalized(), deg_to_rad(_meteor_rng.randf_range(15.0, 60.0))).normalized()
				if a.y < 0.25:
					a = Vector3(a.x, 0.25 + _meteor_rng.randf() * 0.3, a.z).normalized()
				var dir := (a - rad * a.dot(rad)).normalized()
				b = (a + dir * _meteor_rng.randf_range(0.25, 0.45)).normalized()
			else:
				var az := _meteor_rng.randf_range(-PI, PI)
				var el := deg_to_rad(_meteor_rng.randf_range(30.0, 70.0))
				a = Vector3(cos(az) * cos(el), sin(el), sin(az) * cos(el))
				var side := Vector3(-sin(az), 0.0, cos(az)) * _meteor_rng.randf_range(-0.6, 0.6)
				b = (a + side * 0.4 + Vector3(0.0, -_meteor_rng.randf_range(0.18, 0.4), 0.0)).normalized()
			_sky_mat.set_shader_parameter("meteor_a", a)
			_sky_mat.set_shader_parameter("meteor_b", b)
			_meteor_t = 0.0
			_sky_mat.set_shader_parameter("meteor_t", 0.0)


## The remastered water (owner 2026-10-31): its sky, rain rings and light, and the murk when the camera is under it.
const UNDERWATER_SHADER := preload("res://game/underwater.gdshader")
var _under: MeshInstance3D
var _under_mat: ShaderMaterial


func _water_fx(sun_dir: Vector3) -> void:
	var zen: Color = _sky_mat.get_shader_parameter("canopy_zenith") if _sky_mat.get_shader_parameter("canopy_zenith") is Color else Color(0.35, 0.5, 0.7)
	var day := clampf((sun_dir.y + 0.05) * 6.0, 0.0, 1.0)
	var lit := lerpf(_t("water_night", 0.22), 1.0, day) * lerpf(1.0, 0.6, storm)
	var murk := Color(0.08, 0.19, 0.19).lerp(Color(0.05, 0.09, 0.1), storm) * lit * _t("murk", 1.0)
	var rain := rain_amount() * _t("ripples", 1.0)
	for zl in _zones():
		(zl as ZoneLoader).set_water_weather(zen, rain, lit, storm, murk)
	_underwater(murk)


## The murk veil in front of the camera while it is below the surface of the water it is in.
func _underwater(murk: Color) -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if _under and not is_instance_valid(_under):           # (it went with a camera that was freed)
		_under = null
	var under := false
	var level := 0.0
	if cam and remastered and not dungeon:
		var p := cam.global_position
		for zl in _zones():
			var z := zl as ZoneLoader
			var lx := p.x - z.global_position.x
			var lz := p.z - z.global_position.z
			var size := float(z.info.get("size_m", 0.0))
			if lx >= 0.0 and lz >= 0.0 and lx < size and lz < size:
				level = z.water_level_at(lx, lz) + z.global_position.y
				under = p.y < level - 0.05
				break
	if under and _under == null:
		_under_mat = ShaderMaterial.new()
		_under_mat.shader = UNDERWATER_SHADER
		_under_mat.render_priority = 100
		_under = MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(1, 1)
		_under.mesh = q
		_under.material_override = _under_mat
		_under.extra_cull_margin = 16384.0
		_under.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _under:
		if under and _under.get_parent() != cam:
			if _under.get_parent():
				_under.get_parent().remove_child(_under)
			cam.add_child(_under)
			_under.position = Vector3(0, 0, -0.5)
		_under.visible = under
		if under:
			_under_mat.set_shader_parameter("murk_color", murk)
			_under_mat.set_shader_parameter("surface_y", level)
			_under_mat.set_shader_parameter("visibility_m", _t("underwater_m", 14.0) * lerpf(1.0, 0.6, storm))


func _weather_off() -> void:
	if _sky_mat:
		_sky_mat.set_shader_parameter("aurora", 0.0)
		_sky_mat.set_shader_parameter("moon_phase_on", 0.0)
		_sky_mat.set_shader_parameter("remaster_clouds", 0.0)
		_sky_mat.set_shader_parameter("flash", 0.0)
		_sky_mat.set_shader_parameter("star_map_on", 0.0)
		_sky_mat.set_shader_parameter("rainbow", 0.0)
		_sky_mat.set_shader_parameter("front_on", 0.0)
		_sky_mat.set_shader_parameter("bolt", Vector4(-1, 0, 0, 0))
		_sky_mat.set_shader_parameter("meteor_t", -1.0)
	_flash = 0.0
	_bolt = 0.0
	if _snow_set != 0.0:
		_snow_set = 0.0
		RenderingServer.global_shader_parameter_set("snow_cover", 0.0)
	if _under and is_instance_valid(_under):
		_under.visible = false
	if _wet_set != 0.0:
		_wet_set = 0.0
		RenderingServer.global_shader_parameter_set("wetness", 0.0)
	_wind_set = -1.0


## sun_open's target (every quarter second) from the clouds the sky draws, eased over a few seconds.
func _sun_through(light_dir: Vector3, delta: float) -> void:
	_open_left -= delta
	if _open_left <= 0.0:
		_open_left = 0.25
		_open_target = _cloud_transmit(light_dir)
	sun_open = move_toward(sun_open, _open_target, delta / _t("sun_open_s", 3.0))
	sun_sky = move_toward(sun_sky, _sky_target, delta / _t("sun_open_s", 3.0))


## The light's way out through the cloud slab (1.2 - 2.6 km up): exp(-density along it), as the sky's march.
func _cloud_transmit(dir: Vector3) -> float:
	var cover := float(_sky_mat.get_shader_parameter("cloud_cover"))
	var cstorm := float(_sky_mat.get_shader_parameter("cloud_storm"))
	var fr := Vector4(0.4, 0.4, 0.4, 0.5)
	var fs := Vector3.ZERO
	var fronts := float(_sky_mat.get_shader_parameter("front_on")) > 0.5
	if fronts:
		fr = _sky_mat.get_shader_parameter("front")
		fs = _sky_mat.get_shader_parameter("front_storm")
	var y := maxf(dir.normalized().y, 0.05)                 # (low sun: a long way through, capped as the sky's)
	var d := dir.normalized()
	var t0 := CLOUD_LO / y
	var t1 := minf(CLOUD_HI / y, 45000.0)
	if t1 <= t0:
		return 1.0
	var n := 10
	var dt := (t1 - t0) / n
	var sum := 0.0
	for i in n:
		var p := d * (t0 + dt * (i + 0.5))
		var cv := cover
		var cs := cstorm
		if fronts:
			var at := _front_at(p.x, fr, fs)
			var here := _front_at(0.0, fr, fs)
			cv = clampf(cover + at.x - here.x, 0.0, 1.0)
			cs = clampf(cstorm + at.y - here.y, 0.0, 1.0)
		sum += _cloud_base(p, cv, cs) * dt
	# a true overcast or a full storm: no sun at all, whatever thin places the map has (the sky's fine detail and
	# lit edges read as grey there, not as gaps)
	var closed := maxf(smoothstep(0.72, 0.9, cover), smoothstep(0.55, 0.9, cstorm))
	_sky_target = 1.0 - closed
	return exp(-lerpf(0.010, 0.022, cstorm) * sum) * (1.0 - closed)


const CLOUD_LO := 1200.0
const CLOUD_HI := 2600.0


func _cloud_base(p: Vector3, cover: float, cstorm: float) -> float:
	var ht := (p.y - CLOUD_LO) / (CLOUD_HI - CLOUD_LO)
	if ht < 0.0 or ht > 1.0:
		return 0.0
	var q := (Vector2(p.x, p.z) + _cloud_origin) * 0.00032 + Vector2(1.0, 0.35) * _cloud_clock * 0.004 + Vector2(37.37, 91.71) \
			+ Vector2(0.11, -0.07) * ht
	var base := _fbm2(q)
	var thr := lerpf(0.6, 0.26, cover)
	var shape := smoothstep(thr, thr + 0.3, base)
	var top := lerpf(0.55, 0.95, cstorm)
	return shape * smoothstep(0.0, 0.3, ht) * (1.0 - smoothstep(top * shape, top * shape + 0.25, ht))


static func _front_at(x: float, fr: Vector4, fs: Vector3) -> Vector2:
	var s := fr.w - x / 26000.0
	var here := Vector2(fr.x, fs.x)
	if s >= 0.8:
		return here.lerp(Vector2(fr.y, fs.y), smoothstep(0.8, 1.0, s))
	if s < 0.0:
		return here.lerp(Vector2(fr.z, fs.z), smoothstep(0.0, -0.2, s))
	return here


## (32-bit unsigned products, as the shader's uint arithmetic, without 64-bit overflow)
static func _mul32(a: int, b: int) -> int:
	return (a * (b & 0xFFFF) + (((a * (b >> 16)) & 0xFFFF) << 16)) & 0xFFFFFFFF


static func _hc2(x: int, y: int) -> float:
	var n := _mul32(x & 0xFFFFFFFF, 1597334677) ^ _mul32(y & 0xFFFFFFFF, 3812015801)
	n = _mul32(n ^ (n >> 16), 2246822519)
	n ^= n >> 13
	n = _mul32(n, 3266489917)
	n ^= n >> 16
	return float(n & 16777215) / 16777216.0


static func _vn2(p: Vector2) -> float:
	var ix := int(floorf(p.x))
	var iy := int(floorf(p.y))
	var fx: float = p.x - floorf(p.x)
	var fy: float = p.y - floorf(p.y)
	fx = fx * fx * (3.0 - 2.0 * fx)
	fy = fy * fy * (3.0 - 2.0 * fy)
	return lerpf(lerpf(_hc2(ix, iy), _hc2(ix + 1, iy), fx), lerpf(_hc2(ix, iy + 1), _hc2(ix + 1, iy + 1), fx), fy)


static func _fbm2(p: Vector2) -> float:
	var s := 0.0
	var a := 0.5
	for i in 5:
		s += a * _vn2(p)
		p = p * 2.03 + Vector2(17.1, 9.2)
		a *= 0.5
	return s / 0.97


## The camera's place in the region (metres, x east, z south): the clouds' origin, so they stay put as you move.
func _cloud_origin_now() -> Vector2:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var c := Vector2(cam.global_position.x, cam.global_position.z) if cam else Vector2.ZERO
	if _follow == null or zone == null:
		return c
	return region_xy() * 0.025 + c - Vector2(_follow.global_position.x, _follow.global_position.z)


## The cloud shadow map, redrawn ten times a second (the clouds drift ~13 m a second): its middle snapped to its
## texels in the region (so the shadows don't shimmer as you move), the shaders told where it lies in the world.
func _cloud_shadows(lit_dir: Vector3, delta: float) -> void:
	var w := _t("cloud_shadows", 1.0) * clampf((lit_dir.y - 0.03) * 10.0, 0.0, 1.0)
	if w <= 0.0:
		_cloud_shadows_off()
		return
	_cs_on = true
	if _cs_vp == null:
		_cs_vp = SubViewport.new()
		_cs_vp.name = "CloudShadowMap"
		_cs_vp.size = Vector2i(CS_RES, CS_RES)
		_cs_vp.disable_3d = true
		_cs_vp.transparent_bg = false
		_cs_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		var r := ColorRect.new()
		r.size = Vector2(CS_RES, CS_RES)
		_cs_mat = ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = CLOUD_MAP_SHADER
		_cs_mat.shader = sh
		r.material = _cs_mat
		_cs_vp.add_child(r)
		add_child(_cs_vp)
		RenderingServer.global_shader_parameter_set("cloud_shadow_tex", _cs_vp.get_texture())
	_cs_left -= delta
	if _cs_left > 0.0:
		return
	_cs_left = 0.1
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var texel := CS_SIZE / float(CS_RES)
	var centre_r := (_cloud_origin / texel).round() * texel
	var centre_g := centre_r - (_cloud_origin - Vector2(cam.global_position.x, cam.global_position.z))
	for k in ["cloud_cover", "cloud_storm", "front_on", "front", "front_storm"]:
		var val = _sky_mat.get_shader_parameter(k)
		if val != null:
			_cs_mat.set_shader_parameter(k, val)
	_cs_mat.set_shader_parameter("centre", centre_r)
	_cs_mat.set_shader_parameter("size", CS_SIZE)
	_cs_mat.set_shader_parameter("eye", _cloud_origin)
	_cs_mat.set_shader_parameter("light_dir", lit_dir)
	_cs_mat.set_shader_parameter("clock", _cloud_clock)
	_cs_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_cs_w = w
	RenderingServer.global_shader_parameter_set("cloud_shadow_map", Vector4(centre_g.x, centre_g.y, CS_SIZE, w))


func _cloud_shadows_off() -> void:
	_cs_on = false
	if _shaft_vol:
		_shaft_vol.visible = false
	if _cs_w != 0.0:
		_cs_w = 0.0
		RenderingServer.global_shader_parameter_set("cloud_shadow_map", Vector4(0.0, 0.0, CS_SIZE, 0.0))


## The cloud shadow map: for each texel (a spot on the land, in the region) the light's way out through the cloud slab
## - the sky shader's cloud map without its fine detail (keep in step with sky.gdshader cloud_density and
## _cloud_base above): r = exp(-density along it).
const CLOUD_MAP_SHADER := """
shader_type canvas_item;
uniform vec2 centre;          // the map's middle (region metres)
uniform float size = 3200.0;
uniform vec2 eye;             // the camera (region metres): the sky's clouds are laid out from it
uniform vec3 light_dir = vec3(0.0, 1.0, 0.0);
uniform float clock = 0.0;
uniform float cloud_cover = 0.4;
uniform float cloud_storm = 0.0;
uniform float front_on = 0.0;
uniform vec4 front = vec4(0.4, 0.4, 0.4, 0.5);
uniform vec3 front_storm = vec3(0.0);

float hc2(ivec2 i) {
	uint n = uint(i.x) * 1597334677u ^ uint(i.y) * 3812015801u;
	n = (n ^ (n >> 16u)) * 2246822519u;
	n ^= n >> 13u;
	n *= 3266489917u;
	n ^= n >> 16u;
	return float(n & 16777215u) / 16777216.0;
}
float vn2(vec2 p) {
	ivec2 i = ivec2(floor(p));
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hc2(i), hc2(i + ivec2(1, 0)), f.x), mix(hc2(i + ivec2(0, 1)), hc2(i + ivec2(1, 1)), f.x), f.y);
}
float fbm2(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		s += a * vn2(p);
		p = p * 2.03 + vec2(17.1, 9.2);
		a *= 0.5;
	}
	return s / 0.97;
}
vec2 front_at(float x) {
	float s = front.w - x / 26000.0;
	vec2 here = vec2(front.x, front_storm.x);
	if (s >= 0.8) return mix(here, vec2(front.y, front_storm.y), smoothstep(0.8, 1.0, s));
	if (s < 0.0) return mix(here, vec2(front.z, front_storm.z), smoothstep(0.0, -0.2, s));
	return here;
}
float density(vec3 p) {            // p: metres from the eye, y above it
	float ht = (p.y - 1200.0) / 1400.0;
	if (ht < 0.0 || ht > 1.0) return 0.0;
	vec2 q = (p.xz + eye) * 0.00032 + vec2(1.0, 0.35) * clock * 0.004 + vec2(37.37, 91.71) + vec2(0.11, -0.07) * ht;
	float base = fbm2(q);
	float cover = cloud_cover;
	float cs = cloud_storm;
	if (front_on > 0.5) {
		vec2 a = front_at(p.x);
		vec2 h = front_at(0.0);
		cover = clamp(cloud_cover + a.x - h.x, 0.0, 1.0);
		cs = clamp(cloud_storm + a.y - h.y, 0.0, 1.0);
	}
	float thr = mix(0.6, 0.26, cover);
	float shape = smoothstep(thr, thr + 0.3, base);
	float top = mix(0.55, 0.95, cs);
	return shape * smoothstep(0.0, 0.3, ht) * (1.0 - smoothstep(top * shape, top * shape + 0.25, ht));
}
void fragment() {
	vec2 w = centre + (UV - 0.5) * size;
	vec3 d = normalize(light_dir);
	float y = max(d.y, 0.05);
	float t0 = 1200.0 / y;
	float t1 = min(2600.0 / y, 45000.0);
	float dt = (t1 - t0) / 10.0;
	float sum = 0.0;
	for (int i = 0; i < 10; i++) {
		vec3 p = vec3(w.x - eye.x, 0.0, w.y - eye.y) + d * (t0 + dt * (float(i) + 0.5));
		sum += density(p) * dt;
	}
	float t = exp(-mix(0.010, 0.022, cloud_storm) * sum);
	COLOR = vec4(t, t, t, 1.0);
}
"""


## The shaft volume each frame (from _remaster_frame, after the haze's density is set): SHAFT_SHARE of the haze into
## the volume, its sun taken from the cloud shadow map along the light. Off with the cloud shadows.
func _shafts_frame() -> void:
	var k := _t("shaft_share", 0.75) if _cs_on and sun != null else 0.0
	if k <= 0.0:
		if _shaft_vol:
			_shaft_vol.visible = false
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	if _shaft_vol == null:
		_shaft_vol = FogVolume.new()
		_shaft_vol.name = "SunShafts"
		_shaft_vol.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
		_shaft_vol.size = Vector3(280.0, 400.0, 280.0)
		_shaft_mat = ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = SHAFT_SHADER
		_shaft_mat.shader = sh
		_shaft_vol.material = _shaft_mat
		add_child(_shaft_vol)
	_shaft_vol.visible = true
	_shaft_vol.global_position = cam.global_position
	var d := environment.volumetric_fog_density
	environment.volumetric_fog_density = d * (1.0 - k)
	var L := sun.global_basis.z.normalized()              # toward the light
	var ly := maxf(L.y, 0.05)
	_shaft_mat.set_shader_parameter("density", d * k)
	_shaft_mat.set_shader_parameter("albedo", environment.volumetric_fog_albedo)
	_shaft_mat.set_shader_parameter("light_slope", Vector4(-L.x / ly, -L.z / ly, cam.global_position.y, _t("shaft_shade", 0.2)))


const SHAFT_SHADER := """
shader_type fog;
// The sun shafts (SkySystem._shafts_frame): this share of the haze scatters the sun where the cloud shadow map says
// it gets through, traced back along the light to the map's level (the camera's height) - columns under the gaps.
global uniform vec4 cloud_shadow_map;
global uniform sampler2D cloud_shadow_tex;
uniform float density = 0.003;
uniform vec3 albedo = vec3(0.8);
uniform vec4 light_slope = vec4(0.0, 0.0, 0.0, 0.2);   // xy: ground step per metre up (-L.xz / L.y), z: the map's level, w: the shade's floor
void fog() {
	vec2 g = WORLD_POSITION.xz + light_slope.xy * (WORLD_POSITION.y - light_slope.z);
	vec2 uv = (g - cloud_shadow_map.xy) / cloud_shadow_map.z + 0.5;
	float t = texture(cloud_shadow_tex, clamp(uv, vec2(0.0), vec2(1.0))).r;
	t = mix(1.0, t, cloud_shadow_map.w);
	DENSITY = density;
	ALBEDO = albedo * mix(light_slope.w, 1.0, t);
}
"""

