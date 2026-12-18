extends Node3D
## Low clouds and valley fog (owner 2026-12-17: "real, volumetric clouds ... out of the sky layer, so sometimes you get
## low clouds that obscure the mountain tops, low fogs in valleys, and other types"; "more occasional ... come with the
## weather that makes sense"; on with Remastered Lighting, with its own toggle). The sky's clouds are drawn in the sky,
## behind everything, and the engine's fog reaches only ~110 m: these are one more pass over the picture
## (low_clouds.gdshader) that marches through the air and stops at the ground, so cloud can sit on a hillside, hide a
## summit or lie in a valley.
##   - the deck: on drizzly, rainy, misty and snowy days a layer of cloud low over the land - its base set from the
##     ground round you (the map's heights), so hills reach into it whatever the zone's own altitude
##   - the valley fog: on calm, clear nights some mornings (spring and autumn most), in the mist weather and after rain,
##     the low ground fills with fog up to a level, burning off a couple of hours after sunrise
## The ground round you is read into a small map (MAP_N cells, MAP_CELL m, in region metres so it survives a zone
## crossing), with the valleys' floor level worked out from it (_valley_level) - rebuilt as you move on.
## SkySystem drives it from its weather (wx), time and light, and thickens its own ground mist when you're inside.

const Clock := preload("res://game/world_clock.gd")
const MAP_N := 128
const MAP_CELL := 24.0                        # m: the map covers MAP_N * MAP_CELL (3 km) round you
const REBUILD_M := 700.0                      # rebuild when you're this far from the map's middle
const SHADER := "res://game/low_clouds.gdshader"

static var enabled := true                    # Graphics "low_clouds"

var sky: SkySystem
var _mi: MeshInstance3D
var _mat: ShaderMaterial
var _map_img: Image
var _build_img: Image                         # (the worker writes here; copied over when it's done)
var _map_tex: ImageTexture
var _map_mid := Vector2.INF                   # the map's middle, region metres
var _map_off := Vector2.ZERO                  # region metres of the current zone's origin when the map was placed
var _building := false
var _build_h := PackedFloat32Array()
var _build_i := 0
var _build_mid := Vector2.ZERO
var _task := -1
var _stats := Vector3(0, 50, 100)             # the ground round you (3 km): median, 90th percentile, highest (m)
var _have_map := false
var _build_stats := Vector3.ZERO
var _map_at := 0
var _min_h := 0.0                             # the lowest surface on the map (water or ground)
var _build_min := 0.0
# the weather's targets and what's shown (eased)
var _deck_now := Vector4(0, 0, 0, 0)          # base (m, world height), thickness (m), cover, density
var _deck_want := Vector4(0, 0, 0, 0)
var _valley_now := Vector2.ZERO               # depth (m), amount
var _valley_want := Vector2.ZERO
var _sea_now := 0.0                           # sea fog: the coast's and the lakes' fog bank, spreading inland (0..1)
var _sea_want := 0.0
var _cap_now := 0.0                           # cloud caps clinging to the summits and ridges in wet, windy weather
var _cap_want := 0.0
var _ground_now := 0.0                        # the patchy mist lying on the land (a warm front's, a grey day's: WeatherModel fog)
var _ground_want := 0.0
var _patch_now := 0.0                         # the themed fog patches near you (FogPatches.active): how thick, how high
var _patch_h := 14.0
var _patch_img: Image                         # their outline on the map (r: 0 outside .. 1 inside)
var _patch_build: Image
var _patch_tex: ImageTexture
var _build_polys: Array = []                  # (the worker's copy: [PackedVector2Array in region metres], ...)
var _sea_frac := 0.0                          # how much of the map is water (a coast or a lake shore: > SEA_MIN)
var _build_sea := 0.0
var _build_w := PackedFloat32Array()
const SEA_MIN := 0.06
var _wind_off := Vector3.ZERO
var inside := 0.0                             # how deep in cloud or fog the camera is now (0..1): SkySystem's mist


func setup(s: SkySystem) -> void:
	sky = s
	name = "LowClouds"
	_mi = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(2, 2)
	_mi.mesh = q
	_mi.extra_cull_margin = 16384.0                      # (never culled: it is the whole screen)
	_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mat = ShaderMaterial.new()
	_mat.shader = load(SHADER)
	_mat.render_priority = 120                           # (after the water and the other see-through things)
	var nt := NoiseTexture3D.new()
	nt.width = 64
	nt.height = 64
	nt.depth = 64
	nt.seamless = true
	var fn := FastNoiseLite.new()
	fn.noise_type = FastNoiseLite.TYPE_PERLIN
	fn.fractal_type = FastNoiseLite.FRACTAL_FBM
	fn.fractal_octaves = 4
	fn.frequency = 0.045
	nt.noise = fn
	nt.normalize = true
	_mat.set_shader_parameter("noise_tex", nt)
	_mi.material_override = _mat
	add_child(_mi)
	_map_img = Image.create(MAP_N, MAP_N, false, Image.FORMAT_RGBAF)
	_build_img = Image.create(MAP_N, MAP_N, false, Image.FORMAT_RGBAF)
	_map_tex = ImageTexture.create_from_image(_map_img)
	_mat.set_shader_parameter("map_tex", _map_tex)
	_patch_img = Image.create(MAP_N, MAP_N, false, Image.FORMAT_RF)
	_patch_build = Image.create(MAP_N, MAP_N, false, Image.FORMAT_RF)
	_patch_tex = ImageTexture.create_from_image(_patch_img)
	_mat.set_shader_parameter("patch_tex", _patch_tex)
	visible = false


## Every frame from SkySystem._remaster_frame (remastered on, not underground). w: the hour's phase weights.
func frame(delta: float, w: Dictionary, sun_dir: Vector3) -> void:
	var on := enabled and sky.zone != null and not sky.dungeon
	if not on:
		visible = false
		inside = 0.0
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var off := _zone_off_m()
	var here := Vector2(cam.global_position.x, cam.global_position.z) + off
	_map_tick(here, off)
	_weather_targets(w)
	var k := clampf(delta / 45.0, 0.0, 1.0)              # (the weather's change shown over a minute or so)
	_deck_now = _deck_now.lerp(_deck_want, k)
	_valley_now = _valley_now.lerp(_valley_want, clampf(delta / 60.0, 0.0, 1.0))
	_sea_now = lerpf(_sea_now, _sea_want, clampf(delta / 90.0, 0.0, 1.0))   # (a fog bank rolls in slowly)
	_cap_now = lerpf(_cap_now, _cap_want, k)
	_ground_now = lerpf(_ground_now, _ground_want, k)
	var pa := _patches_here()
	_patch_now = lerpf(_patch_now, pa, clampf(delta / 8.0, 0.0, 1.0))
	var show := _have_map and (_deck_now.z > 0.02 or _valley_now.y > 0.02 or _sea_now > 0.02 or _cap_now > 0.02
			or _ground_now > 0.02 or _patch_now > 0.02)
	visible = show
	if not show:
		inside = 0.0
		return
	var wind := float(sky.wx.get("wind", 1.0))
	_wind_off += Vector3(-1.0, 0.0, -0.25) * (2.5 + 3.0 * wind) * delta   # (the systems drift east: the noise moves west)
	var base := _deck_now.x
	var top := base + _deck_now.y
	_mat.set_shader_parameter("deck", Vector4(base, top, _deck_now.z, _deck_now.w))
	_mat.set_shader_parameter("valley", Vector4(_valley_now.x, _valley_now.y, _sea_now, SkySystem._t("lc_sea_depth", 25.0)))
	_mat.set_shader_parameter("cap", Vector4(_cap_now, SkySystem._t("lc_cap_h", 60.0), 0, 0))
	_mat.set_shader_parameter("ground", Vector4(_ground_now, SkySystem._t("lc_ground_h", 22.0), _patch_now, _patch_h))
	_mat.set_shader_parameter("wind_off", _wind_off + Vector3(off.x, 0, off.y))
	var origin_w := _map_mid - Vector2.ONE * MAP_N * MAP_CELL * 0.5 - off
	_mat.set_shader_parameter("map_rect", Vector4(origin_w.x, origin_w.y, MAP_N * MAP_CELL, 0))
	var low_fog := _valley_now.y > 0.02 or _sea_now > 0.02 or _ground_now > 0.02 or _patch_now > 0.02
	var lo := _min_h - 10.0 if low_fog else (_stats.y - 20.0 if _cap_now > 0.02 else base - 45.0)
	var hi := _stats.y + 40.0
	if _deck_now.z > 0.02:
		hi = maxf(hi, top + 45.0)
	if _cap_now > 0.02:
		hi = maxf(hi, _stats.z + SkySystem._t("lc_cap_h", 60.0) + 10.0)
	if _ground_now > 0.02 or _patch_now > 0.02:
		hi = maxf(hi, _stats.z + maxf(SkySystem._t("lc_ground_h", 22.0), _patch_h) + 10.0)
	if _deck_now.z > 0.02 and not low_fog and _cap_now <= 0.02:
		lo = base - 45.0
	_mat.set_shader_parameter("lo_y", lo)
	_mat.set_shader_parameter("hi_y", hi)
	# the light: the sky's own cloud light (SkySystem._weather_fx), the haze it fades into far off
	var sm = sky._sky_mat
	var sc = sm.get_shader_parameter("cloud_sun") if sm else null
	var ac = sm.get_shader_parameter("cloud_amb") if sm else null
	var sunv: Vector3 = sc if sc is Vector3 else Vector3(1, 1, 1)
	var ambv: Vector3 = ac if ac is Vector3 else Vector3(0.6, 0.65, 0.7)
	var md: Vector3 = sky.sky_now.get("moon", -sun_dir)
	var lit := sun_dir if sun_dir.y > -0.05 else (md if md.y > 0.0 else Vector3(0, 1, 0))
	_mat.set_shader_parameter("sun_dir", lit)
	# (a low sun lights the fog less: at dawn the valleys glowed brighter than the sky over them)
	var low_sun := lerpf(0.5, 1.0, smoothstep(0.0, 0.3, lit.y))
	_mat.set_shader_parameter("sun_col", sunv * lerpf(0.35, 1.0, sky.sun_open) * low_sun * SkySystem._t("lc_sun", 0.75))
	_mat.set_shader_parameter("amb_col", ambv * SkySystem._t("lc_amb", 0.95))
	var env := sky.environment
	var fc := env.fog_light_color * env.fog_light_energy
	_mat.set_shader_parameter("fog_col", Vector3(fc.r, fc.g, fc.b))
	_mat.set_shader_parameter("fog_range", Vector2(env.fog_depth_begin, maxf(env.fog_depth_end, env.fog_depth_begin + 50.0)))
	_mat.set_shader_parameter("max_dist", clampf(env.fog_depth_end * 1.1, 800.0, 3000.0))
	_mat.set_shader_parameter("steps", SkySystem._t("lc_steps", 40.0))
	_inside_now(cam.global_position, base, top, off)


## The weather's own low cloud and fog (WeatherModel: deck and base - the hill fog and how low the cloud's base hangs;
## valley - a still, clear night's fog filling the hollows, lifting after sunrise; sea - the coast's fog bank; fog - the
## patchy mist of a warm front or a grey day; cap - cloud clinging to the tops in wet, windy weather).
func _weather_targets(_w: Dictionary) -> void:
	var wx: Dictionary = sky.wx
	if wx.is_empty():
		_deck_want.z = 0.0
		_valley_want.y = 0.0
		_sea_want = 0.0
		_cap_want = 0.0
		_ground_want = 0.0
		return
	var spread := maxf(_stats.z - _stats.x, 30.0)          # (how high the hills rise above the median ground here)
	var deck := float(wx.get("deck", 0.0))
	var base := float(wx.get("base", 1.0))
	var d := Vector4(0, 0, 0, 0)
	if deck > 0.08:
		# the cloud's base: low on the hills when the air is saturated (a warm sector, drizzle), higher when it rains
		# from a front's broken cloud
		d = Vector4(spread * lerpf(0.3, 0.95, base), lerpf(70.0, 120.0, deck), clampf(deck * 1.1, 0.0, 0.95), lerpf(0.02, 0.06, deck))
	d.x = _stats.x + maxf(d.x, 30.0)
	if _deck_now.z < 0.02:
		_deck_now.x = d.x
	if d.z > 0.0:
		d.x *= SkySystem._t("lc_deck_h", 1.0)
		d.z = clampf(d.z * SkySystem._t("lc_cover", 1.0), 0.0, 1.0)
	_deck_want = d if d.z > 0.0 else Vector4(_deck_now.x, _deck_now.y, 0.0, _deck_now.w)
	var v := float(wx.get("valley", 0.0))
	v = maxf(v, 0.5 * clampf(sky._steam, 0.0, 1.0))              # (steam off the wet ground after a summer storm)
	var rain := float(wx.get("rain", 0.0))
	if rain > 0.5:
		v *= 0.5
	var sea := float(wx.get("sea", 0.0)) if _sea_frac > SEA_MIN else 0.0
	_sea_want = sea * SkySystem._t("lc_sea", 1.0)
	_cap_want = float(wx.get("cap", 0.0)) * SkySystem._t("lc_cap", 1.0)
	_ground_want = clampf(float(wx.get("fog", 0.0)), 0.0, 1.0) * SkySystem._t("lc_ground", 1.0)
	var depth := clampf(spread * 0.15, 10.0, 40.0) * SkySystem._t("lc_valley_depth", 1.0)
	_valley_want = Vector2(depth if v > 0.0 else _valley_now.x, v * SkySystem._t("lc_valley", 1.0))


## The themed fog patches near you (FogPatches.active, owner 2026-12-18: "keep it regardless of the weather, maybe with
## varying degrees of intensity based on weather and time of day/night"): how thick the nearest one is now (its own
## day / night strength, thicker on a misty, still night, thinner in a wind), and its height.
func _patches_here() -> float:
	var FP := preload("res://game/world/fog_patches.gd")
	var best := 0.0
	for p in FP.active:
		if float(p.strength) > best:
			best = float(p.strength)
			_patch_h = float(p.height)
	return clampf(best, 0.0, 1.5)


## A number for today (by the morning: the night before and its dawn are one), the same for everyone in the realm.
func _day_roll(salt: int) -> float:
	var d := Clock.date_of(sky.now_unix())
	var day := int(d.dayno) + (1 if float(d.hour) >= 12.0 else 0)
	var x := hash(day * 7919 + salt * 104729 + int(sky.zone.info.get("id", 0)) / 50)
	return float(x % 10000) / 10000.0


## How deep in it the camera is: the ground mist thickens to match (SkySystem), so walking into the cloud you're in it.
func _inside_now(p: Vector3, base: float, top: float, off: Vector2) -> void:
	var a := 0.0
	if _deck_now.z > 0.02 and p.y > base and p.y < top:
		var h := (p.y - base) / maxf(top - base, 1.0)
		a = smoothstep(0.0, 0.2, h) * (1.0 - smoothstep(0.7, 1.0, h)) * smoothstep(0.2, 0.7, _deck_now.z)
	if _valley_now.y > 0.02 or _sea_now > 0.02:
		var m := _map_sample(Vector2(p.x, p.z) + off)
		var amt := _valley_now.y + _sea_now * m.a
		var dep := _valley_now.x + SkySystem._t("lc_sea_depth", 25.0) * _sea_now * m.a
		var lvl := m.g + dep
		if p.y < lvl:
			a = maxf(a, minf(amt, 1.0) * smoothstep(0.0, 0.5, (lvl - p.y) / maxf(dep, 1.0)))
	if _ground_now > 0.02 or _patch_now > 0.02:
		var m2 := _map_sample(Vector2(p.x, p.z) + off)
		var above := p.y - m2.r
		var pm := 0.0
		if _patch_now > 0.02:
			var o2 := _map_mid - Vector2.ONE * MAP_N * MAP_CELL * 0.5
			var u2 := (Vector2(p.x, p.z) + off - o2) / MAP_CELL
			pm = _patch_img.get_pixel(clampi(int(u2.x), 0, MAP_N - 1), clampi(int(u2.y), 0, MAP_N - 1)).r
		var g_in := _ground_now * 0.6 * (1.0 - smoothstep(SkySystem._t("lc_ground_h", 22.0) * 0.4, SkySystem._t("lc_ground_h", 22.0), above))
		var p_in := pm * _patch_now * (1.0 - smoothstep(_patch_h * 0.4, _patch_h, above))
		a = maxf(a, maxf(g_in, p_in))
	inside = lerpf(inside, a, 0.1)


func _map_sample(r: Vector2) -> Color:
	var o := _map_mid - Vector2.ONE * MAP_N * MAP_CELL * 0.5
	var u := (r - o) / MAP_CELL
	var ix := clampi(int(u.x), 0, MAP_N - 1)
	var iz := clampi(int(u.y), 0, MAP_N - 1)
	return _map_img.get_pixel(ix, iz)


## The current zone's origin in region metres (everything in the scene is relative to it).
func _zone_off_m() -> Vector2:
	return sky._zone_off_u() * 0.025


## The map: rebuilt when you've moved REBUILD_M from its middle - the ground read a few hundred points a frame
## (region heights), the valley level worked out on a worker thread.
func _map_tick(here: Vector2, off: Vector2) -> void:
	if _task >= 0:
		if WorkerThreadPool.is_task_completed(_task):
			WorkerThreadPool.wait_for_task_completion(_task)
			_task = -1
			_map_img.copy_from(_build_img)
			_patch_img.copy_from(_patch_build)
			_patch_tex.update(_patch_img)
			_stats = _build_stats
			_min_h = _build_min
			_sea_frac = _build_sea
			_map_tex.update(_map_img)
			_map_mid = _build_mid
			_have_map = true
		return
	if _building:
		var n := MAP_N * MAP_N
		var end := mini(_build_i + 1024, n)
		var o := _build_mid - Vector2.ONE * MAP_N * MAP_CELL * 0.5
		for i in range(_build_i, end):
			var rx := o.x + (float(i % MAP_N) + 0.5) * MAP_CELL
			var rz := o.y + (float(i / MAP_N) + 0.5) * MAP_CELL
			var h := sky._ground_y(rx - off.x, rz - off.y)
			_build_h[i] = h if is_finite(h) else NAN
			var wl := -INF
			if sky.region:
				wl = sky.region.water_level_at(rx - off.x, rz - off.y)
			_build_w[i] = wl if is_finite(wl) and wl > -10000.0 else NAN
		_build_i = end
		if end >= n:
			_building = false
			_task = WorkerThreadPool.add_task(_valley_level)
		return
	# (and every two minutes: the zones round you load after you arrive, and their hills count)
	if not _have_map or here.distance_to(_map_mid) > REBUILD_M or Time.get_ticks_msec() - _map_at > 120000:
		_map_at = Time.get_ticks_msec()
		_building = true
		_build_i = 0
		_build_mid = (here / MAP_CELL).round() * MAP_CELL
		_build_h.resize(MAP_N * MAP_N)
		_build_w.resize(MAP_N * MAP_N)
		var FP := preload("res://game/world/fog_patches.gd")
		_build_polys = []
		for p in FP.active_all:
			var poly := PackedVector2Array()
			for q in p.pts:
				poly.append(q + off)
			_build_polys.append(poly)


## (worker) The ground's gaps filled, its median, 90th percentile and top, and the valley fog's floor level: the
## lowest ground within ~50 m, smoothed over ~400 m - in a hollow it lies above the ground, on a ridge below it.
func _valley_level() -> void:
	var n := MAP_N * MAP_N
	var h := _build_h.duplicate()
	var vals := PackedFloat32Array()                          # (the whole 3 km: a deck that stays put as you climb)
	for i in n:
		if not is_nan(h[i]):
			vals.append(h[i])
	if vals.is_empty():
		return
	vals.sort()
	var med := vals[vals.size() / 2]
	for i in n:
		if is_nan(h[i]):
			h[i] = med
	_build_stats = Vector3(med, vals[int(vals.size() * 0.9)], vals[vals.size() - 1])
	# the surface (the water's where there is water: the fog lies flat on it), the water's nearness, the ridges
	var surf := h.duplicate()
	var wet := PackedFloat32Array()
	wet.resize(n)
	var nw := 0
	for i in n:
		if not is_nan(_build_w[i]) and _build_w[i] > h[i]:
			surf[i] = _build_w[i]
			wet[i] = 1.0
			nw += 1
	_build_sea = float(nw) / float(n)
	var lowest := INF
	for i in n:
		lowest = minf(lowest, surf[i])
	_build_min = lowest
	var near := _filter(_filter(wet, 6, false), 6, false)     # (spreading ~300 m inland, thinning)
	var mean := _filter(h, 8, false)
	var mn := _filter(surf, 2, true)
	var lvl := _filter(_filter(mn, 8, false), 8, false)
	for z in MAP_N:
		for x in MAP_N:
			var i := z * MAP_N + x
			_build_img.set_pixel(x, z, Color(surf[i], lvl[i], h[i] - mean[i], clampf(near[i] * 2.0, 0.0, 1.0)))
	# the fog patches' outlines, softened over a cell or two
	var inside := PackedFloat32Array()
	inside.resize(n)
	var o := _build_mid - Vector2.ONE * MAP_N * MAP_CELL * 0.5
	if not _build_polys.is_empty():
		for z in MAP_N:
			for x in MAP_N:
				var pt := o + (Vector2(x, z) + Vector2(0.5, 0.5)) * MAP_CELL
				for poly in _build_polys:
					if Geometry2D.is_point_in_polygon(pt, poly):
						inside[z * MAP_N + x] = 1.0
						break
		inside = _filter(inside, 1, false)
	for z in MAP_N:
		for x in MAP_N:
			_patch_build.set_pixel(x, z, Color(inside[z * MAP_N + x], 0, 0))


## A square filter of radius r cells: the lowest (minimum) or the mean.
func _filter(a: PackedFloat32Array, r: int, minimum: bool) -> PackedFloat32Array:
	var t := PackedFloat32Array()
	t.resize(a.size())
	var out := PackedFloat32Array()
	out.resize(a.size())
	for pass_i in 2:                                          # (rows, then columns)
		var src := a if pass_i == 0 else t
		var dst := t if pass_i == 0 else out
		for line in MAP_N:
			for k in MAP_N:
				var acc := INF if minimum else 0.0
				var cnt := 0
				for j in range(maxi(0, k - r), mini(MAP_N, k + r + 1)):
					var v := src[line * MAP_N + j] if pass_i == 0 else src[j * MAP_N + line]
					if minimum:
						acc = minf(acc, v)
					else:
						acc += v
					cnt += 1
				var res := acc if minimum else acc / float(cnt)
				if pass_i == 0:
					dst[line * MAP_N + k] = res
				else:
					dst[k * MAP_N + line] = res
	return out
