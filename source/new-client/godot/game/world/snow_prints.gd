extends Node3D
## FOOTPRINTS IN THE SNOW (owner 2026-12-18: "limit how high it builds up so a simple footprint system would suffice"):
## where snow lies (SkySystem's snow cover where you are, the same the ground's snow is drawn from), everyone walking
## near you - you, your companion, the folk and the bots about - leaves a trail of prints: a decal at each stride,
## left and right of the way they go, pressed into the snow (the ground's snow risen round their feet: terrain.gdshader
## DEEP SNOW), fading over a minute and a half - sooner while fresh snow falls into them.
## Made by SkySystem with the remastered look; idle (no decals, no work past a check a second) without snow.

const REACH_M := 38.0               # figures this near the camera leave prints
const STRIDE_M := 0.66              # one print per this much walked (each foot every other)
const LIFE_S := 90.0
const POOL := 180                   # prints at most (the oldest go first)
const MIN_SNOW := 0.28              # snow lying under which nothing shows

var sky: Node
var _prints: Array[Decal] = []
var _born: PackedFloat64Array = PackedFloat64Array()
var _next := 0
var _track := {}                    # figure instance id -> [last print position, left foot next]
var _tex: Texture2D
var _check := 0.0
var _active := false


func setup(s: Node) -> void:
	sky = s


func _ready() -> void:
	_tex = _print_texture()


func _snow() -> float:
	if sky == null or not bool(sky.get("remastered")) or bool(sky.get("dungeon")):
		return 0.0
	return float(sky.get("snow_cover"))


func _process(delta: float) -> void:
	var snow := _snow()
	var now := Time.get_ticks_msec() / 1000.0
	if snow < MIN_SNOW:
		if _active:
			_check -= delta
			if _check <= 0.0:
				_check = 1.0
				_fade_all(now, snow)
		return
	_active = true
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var eye := cam.global_position
	var falling := float(sky.call("snow_amount")) if sky.has_method("snow_amount") else 0.0
	var life := LIFE_S * (1.0 - 0.55 * clampf(falling, 0.0, 1.0))
	var strength := smoothstep(MIN_SNOW, 0.7, snow)
	for f in get_tree().get_nodes_in_group("fig3_figures"):
		var n := f as Node3D
		if n == null or not n.is_visible_in_tree():
			continue
		var p := n.global_position
		if p.distance_squared_to(eye) > REACH_M * REACH_M:
			continue
		var id := n.get_instance_id()
		var t = _track.get(id)
		if t == null:
			_track[id] = [p, true]
			continue
		var last: Vector3 = t[0]
		var flat := Vector2(p.x - last.x, p.z - last.z)
		var d := flat.length()
		if d > 6.0 or absf(p.y - last.y) > 3.0:       # (a port, a fall: start over)
			_track[id] = [p, true]
			continue
		if d < STRIDE_M:
			continue
		var dir := flat / d
		var side := Vector3(-dir.y, 0.0, dir.x) * (0.11 if t[1] else -0.11)
		var at := p + side
		_place(at, atan2(dir.x, dir.y), now, strength)
		_track[id] = [p, not bool(t[1])]
	# the old prints: fading as they age (or fill with falling snow)
	_check -= delta
	if _check <= 0.0:
		_check = 0.5
		_fade_all(now, snow, life)
		if _track.size() > 400:
			_track.clear()


func _place(at: Vector3, yaw: float, now: float, strength: float) -> void:
	var dcl: Decal
	if _prints.size() < POOL:
		dcl = Decal.new()
		dcl.size = Vector3(0.17, 0.55, 0.33)
		dcl.texture_albedo = _tex
		dcl.albedo_mix = 1.0
		dcl.upper_fade = 0.2
		dcl.lower_fade = 0.2
		dcl.distance_fade_enabled = true
		dcl.distance_fade_begin = REACH_M
		dcl.distance_fade_length = 12.0
		dcl.cull_mask = 1
		add_child(dcl)
		_prints.append(dcl)
		_born.append(now)
	else:
		dcl = _prints[_next]
		_born[_next] = now
		_next = (_next + 1) % POOL
	dcl.global_position = at + Vector3(0.0, 0.08, 0.0)
	dcl.rotation = Vector3(0.0, yaw, 0.0)
	dcl.modulate = Color(1, 1, 1, strength)
	dcl.set_meta("k", strength)
	dcl.visible = true


func _fade_all(now: float, snow: float, life := LIFE_S) -> void:
	var gone := snow < MIN_SNOW
	var any := false
	for i in _prints.size():
		var dcl := _prints[i]
		if not dcl.visible:
			continue
		var age := now - _born[i]
		var k := float(dcl.get_meta("k", 1.0)) * (1.0 - smoothstep(life * 0.5, life, age))
		if gone or k <= 0.01:
			dcl.visible = false
			continue
		any = true
		dcl.modulate = Color(1, 1, 1, k)
	if not any and gone:
		_active = false
		_track.clear()


## A boot print: the sole and the heel pressed in - shaded blue-grey in the snow, darker at the rims.
static func _print_texture() -> Texture2D:
	var w := 32
	var h := 64
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var u := (x + 0.5) / w * 2.0 - 1.0          # -1 .. 1 across
			var v := (y + 0.5) / h                       # 0 toe .. 1 heel
			var a := 0.0
			# the sole: a rounded shape, widest at the ball of the foot
			var half := 0.78 * (0.75 + 0.25 * sin(clampf(v / 0.62, 0.0, 1.0) * PI * 0.9)) if v < 0.64 else 0.0
			if v > 0.04 and v < 0.64:
				a = 1.0 - smoothstep(half - 0.22, half, absf(u))
				a *= smoothstep(0.04, 0.12, v) * (1.0 - smoothstep(0.56, 0.64, v))
			# the heel
			if v > 0.7 and v < 0.97:
				var hu := absf(u) / 0.62
				var hv := absf(v - 0.835) / 0.135
				a = maxf(a, 1.0 - smoothstep(0.75, 1.0, sqrt(hu * hu + hv * hv)))
			var rim := smoothstep(0.25, 0.75, a) * (1.0 - smoothstep(0.75, 1.0, a))
			var c := Color(0.58, 0.63, 0.72).lerp(Color(0.48, 0.52, 0.6), rim)
			img.set_pixel(x, y, Color(c.r, c.g, c.b, a * 0.75))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
