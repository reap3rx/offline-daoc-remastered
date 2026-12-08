extends Node3D
## The realms' wonders, drawn (owner 2026-11-30: "Unique realm phenomena ... Not frequent, so it's a pleasant surprise
## when it happens"; the server's RealmPhenomena.cs decides when and where, and sends "#PHEN|id|x|y|z|extra..." to
## everyone of the realm who can see it - ServerWorld hands the line here):
##   angel     a column of light through the clouds, a winged figure coming down into it, gold motes falling
##   lady      mist rising where the Lady of the Lake stands (a ghostly figure the server places), a sword of light
##   wisps     pale lights that lead you, waiting when you lag, to a cache (extra: the cache's x|y|z|object id)
##   knights   a cold mist round you while the ghost knights (the server's) charge past
##   thor      a lightning bolt into the ground beside you: the flash, the thunder (the sky's), sparks, a scorch
##   ravens    two ravens gliding in to land beside you, then away
##   valkyries three shining riders crossing the evening sky
##   faeries   tiny lights swirling round someone (extra: their object id), then darting off
##   ring      a ring of glowing mushrooms under the full moon (extra: how many seconds it stays)
##   banshee   mist and a cold, flickering light where the Banshee (the server's) keens
##   gold      a rainbow coming down to a pot of gold (extra: the pot's object id)
##   star      a falling star streaking down, its flash, then the fragment's glow until it's picked up (extra: its id)
## (the northern lights, eclipses and blood moons are the sky's own - SkySystem, from world_clock.gd's calendar)
## Every effect keeps its points in this node's space; ServerWorld.rebase moves them with the world.

const ANGEL_LIFE := 16.0

var sw: Node                                   # the ServerWorld: scene_pos, ground_at, objects, the viewer
var _fx: Array = []                            # {kind, root, t, life, ...}
var _dot: Texture2D
var _angel_tex: Texture2D
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_dot = _soft_dot()


## "#PHEN|id|x|y|z|extra..." (fields split on "|").
func play(f: PackedStringArray) -> void:
	if f.size() < 5 or sw == null:
		return
	var id := String(f[1])
	var at: Vector3 = sw.scene_pos(float(f[2]), float(f[3]), float(f[4]))
	var ex: Array = []
	for i in range(5, f.size()):
		ex.append(String(f[i]))
	if "--phen-log" in OS.get_cmdline_user_args():
		print("[phen] %s at %s %s" % [id, at, ex])
	match id:
		"angel":
			_angel(_on_ground(at))
		"lady":
			_mist_place(_on_ground(at), 24.0, Color(0.75, 0.88, 1.0), true)
		"wisps":
			if ex.size() >= 4:
				_wisps(_on_ground(at), _on_ground(sw.scene_pos(float(ex[0]), float(ex[1]), float(ex[2]))), int(ex[3]))
		"knights":
			_mist_place(_me(), 26.0, Color(0.7, 0.8, 1.0), false, 14.0)
		"thor":
			_thor(_on_ground(at))
		"ravens":
			_ravens(_me())
		"valkyries":
			_valkyries(_me())
		"faeries":
			_faeries(int(ex[0]) if ex.size() > 0 else 0, at)
		"ring":
			_ring(_on_ground(at), float(ex[0]) if ex.size() > 0 else 300.0)
		"banshee":
			_mist_place(_on_ground(at), 20.0, Color(0.85, 0.88, 0.95), false)
		"gold":
			_gold(_on_ground(at), int(ex[0]) if ex.size() > 0 else 0)
		"star":
			_star(_on_ground(at), int(ex[0]) if ex.size() > 0 else 0)


func rebase(d: Vector3) -> void:
	for e in _fx:
		for k in (e as Dictionary).keys():
			if e[k] is Vector3:
				e[k] = (e[k] as Vector3) - d
		if e.root is Node3D and is_instance_valid(e.root):
			(e.root as Node3D).position -= d


func _process(delta: float) -> void:
	for i in range(_fx.size() - 1, -1, -1):
		var e: Dictionary = _fx[i]
		e.t = float(e.t) + delta
		var done := float(e.t) >= float(e.life)
		if not done:
			done = not bool(call("_tick_" + String(e.kind), e, delta))
		if done:
			if e.root is Node and is_instance_valid(e.root):
				(e.root as Node).queue_free()
			_fx.remove_at(i)


# ---------------------------------------------------------------- where

func _me() -> Vector3:
	var v = sw.get("viewer") if sw else null
	if v and v.get("player"):
		return to_local((v.player as Node3D).global_position)
	return Vector3.ZERO


func _ground(p: Vector3) -> float:
	var g: float = sw.ground_at(p) if sw and sw.has_method("ground_at") else -INF
	return g if g > -INF else p.y


func _on_ground(p: Vector3) -> Vector3:
	var g: float = sw.ground_at(p + Vector3(0, 3, 0)) if sw and sw.has_method("ground_at") else -INF
	return Vector3(p.x, g, p.z) if g > -INF and absf(g - p.y) < 25.0 else p


func _obj_alive(oid: int) -> bool:
	if oid <= 0:
		return true
	var objs = sw.get("objects")
	return objs is Dictionary and (objs as Dictionary).has(oid)


func _add(kind: String, root: Node3D, life: float, more := {}) -> Dictionary:
	add_child(root)
	var e := {"kind": kind, "root": root, "t": 0.0, "life": life}
	e.merge(more)
	_fx.append(e)
	return e


# ---------------------------------------------------------------- pieces

static func _soft_dot() -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.3, Color(1, 1, 1, 0.7))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 32
	t.height = 32
	return t


func _add_mat(tex: Texture2D, col: Color, billboard := BaseMaterial3D.BILLBOARD_ENABLED) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = billboard
	m.albedo_texture = tex
	m.albedo_color = col
	m.disable_fog = true
	m.no_depth_test = false
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _quad(size: Vector2, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = size
	q.material = mat
	mi.mesh = q
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _light(col: Color, energy: float, reach: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = energy
	l.omni_range = reach
	l.omni_attenuation = 1.4
	l.shadow_enabled = false
	l.light_volumetric_fog_energy = 0.4
	return l


## Glowing motes: amount, how long each lives, their colour; emission a box (half extents) or a ring; drift and gravity.
func _motes(amount: int, life: float, col: Color, box: Vector3, vel := Vector3.ZERO, grav := Vector3.ZERO, size := 0.07,
		ring := 0.0, local := false, glow := true) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.local_coords = local
	p.randomness = 0.6
	p.visibility_aabb = AABB(Vector3(-40, -10, -40), Vector3(80, 120, 80))
	var pm := ParticleProcessMaterial.new()
	if ring > 0.0:
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		pm.emission_ring_axis = Vector3.UP
		pm.emission_ring_radius = ring
		pm.emission_ring_inner_radius = ring * 0.85
		pm.emission_ring_height = box.y
	else:
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		pm.emission_box_extents = box
	pm.direction = vel.normalized() if vel.length() > 0.0 else Vector3.UP
	pm.spread = 35.0
	pm.initial_velocity_min = vel.length() * 0.5
	pm.initial_velocity_max = vel.length()
	pm.gravity = grav
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.6
	pm.turbulence_influence_min = 0.02
	pm.turbulence_influence_max = 0.08
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.2, Color(1, 1, 1, 1))
	g.add_point(0.75, Color(1, 1, 1, 0.8))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var m := _add_mat(_dot, Color(col.r * 2.0, col.g * 2.0, col.b * 2.0, col.a), BaseMaterial3D.BILLBOARD_PARTICLES)
	if not glow:                                           # (mist: soft, see-through puffs, lit by nothing)
		m.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
		m.albedo_color = col
		m.proximity_fade_enabled = true
		m.proximity_fade_distance = 1.5
	m.vertex_color_use_as_albedo = true
	q.material = m
	p.draw_pass_1 = q
	return p


## A burst of sparks, once.
func _burst(amount: int, col: Color, speed: float, life := 0.9) -> GPUParticles3D:
	var p := _motes(amount, life, col, Vector3(0.2, 0.1, 0.2), Vector3(0, speed, 0), Vector3(0, -6, 0), 0.08)
	(p.process_material as ParticleProcessMaterial).spread = 80.0
	p.one_shot = true
	p.explosiveness = 0.95
	return p


## The angel's (and the Valkyries') figure: a glowing body, a head, two great feathered wings - drawn once.
func _angel_texture() -> Texture2D:
	if _angel_tex:
		return _angel_tex
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var u := (x + 0.5) / n * 2.0 - 1.0
			var v := (y + 0.5) / n * 2.0 - 1.0                   # (-1 top .. 1 bottom)
			var body := exp(-(pow(u / 0.12, 2.0) + pow((v - 0.18) / 0.42, 2.0)))
			body *= 1.0 - smoothstep(0.55, 0.85, v)
			var head := exp(-(u * u + pow(v + 0.38, 2.0)) / 0.006)
			var au := absf(u)
			var wing := 0.0
			if au > 0.06:
				var wx := (au - 0.06) / 0.9
				var top := -0.55 + 0.35 * wx * wx - 0.25 * wx           # the wing's upper edge sweeps up then out
				var bottom := 0.05 + 0.25 * wx                          # its lower edge, the long feathers
				if v > top and v < bottom and wx < 1.0:
					var feather := 0.7 + 0.3 * sin(wx * 40.0 + v * 6.0)
					wing = smoothstep(top, top + 0.06, v) * (1.0 - smoothstep(bottom - 0.12, bottom, v)) * feather
					wing *= 1.0 - smoothstep(0.75, 1.0, wx)
			var a := clampf(body * 1.2 + head + wing * 0.75, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 0.97, 0.88, a))
	_angel_tex = ImageTexture.create_from_image(img)
	return _angel_tex


# ---------------------------------------------------------------- the angel

func _angel(p: Vector3) -> void:
	var root := Node3D.new()
	root.position = p
	# the column of light, from the clouds to the ground
	var col := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 3.2
	cyl.bottom_radius = 1.4
	cyl.height = 80.0
	cyl.radial_segments = 24
	cyl.rings = 1
	cyl.cap_top = false
	cyl.cap_bottom = false
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform float fade = 0.0;
varying float h;
void vertex() { h = VERTEX.y / 80.0 + 0.5; }
void fragment() {
	float edge = pow(abs(dot(NORMAL, VIEW)), 1.5);
	float shimmer = 0.8 + 0.2 * sin(TIME * 3.0 + h * 25.0);
	ALBEDO = vec3(1.0, 0.88, 0.6) * 0.7;
	ALPHA = fade * edge * shimmer * (0.2 + 0.8 * (1.0 - h)) * smoothstep(0.0, 0.03, h) * (1.0 - smoothstep(0.75, 1.0, h)) * 0.3;
}"""
	var cm := ShaderMaterial.new()
	cm.shader = sh
	cyl.material = cm
	col.mesh = cyl
	col.position.y = 40.0
	col.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(col)
	# the figure
	var fig := Node3D.new()
	fig.position.y = 30.0
	var bmat := _add_mat(_angel_texture(), Color(1.0, 0.97, 0.88, 0.0), BaseMaterial3D.BILLBOARD_FIXED_Y)
	bmat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX              # (seen against a bright day sky too, not only at night)
	var body := _quad(Vector2(3.6, 3.6), bmat)
	fig.add_child(body)
	var halo := _quad(Vector2(5.0, 5.0), _add_mat(_dot, Color(1.0, 0.85, 0.5, 0.0)))
	fig.add_child(halo)
	var l := _light(Color(1.0, 0.9, 0.65), 0.0, 22.0)
	fig.add_child(l)
	root.add_child(fig)
	var motes := _motes(70, 6.0, Color(1.0, 0.85, 0.45), Vector3(5, 0.5, 5), Vector3(0, -0.3, 0), Vector3(0, -0.25, 0), 0.08)
	motes.position.y = 7.0
	motes.emitting = false
	root.add_child(motes)
	_add("angel", root, ANGEL_LIFE, {"col": cm, "fig": fig, "body": (body.mesh as PrimitiveMesh).material, "halo": (halo.mesh as PrimitiveMesh).material,
			"light": l, "motes": motes})


func _tick_angel(e: Dictionary, _dt: float) -> bool:
	var t := float(e.t)
	var cf := smoothstep(0.0, 1.5, t) * (1.0 - smoothstep(13.0, ANGEL_LIFE, t))
	(e.col as ShaderMaterial).set_shader_parameter("fade", cf)
	var fig := e.fig as Node3D
	var y := 30.0
	if t < 5.5:
		y = lerpf(30.0, 2.6, 1.0 - pow(1.0 - clampf((t - 1.0) / 4.5, 0.0, 1.0), 3.0))
	elif t < 11.0:
		y = 2.6 + 0.25 * sin((t - 5.5) * 1.6)
	else:
		y = lerpf(2.6, 32.0, pow(clampf((t - 11.0) / 3.5, 0.0, 1.0), 2.0))
	fig.position.y = y
	var ff := smoothstep(0.8, 2.5, t) * (1.0 - smoothstep(12.5, 14.5, t))
	(e.body as StandardMaterial3D).albedo_color.a = ff
	(e.halo as StandardMaterial3D).albedo_color.a = ff * 0.45
	(e.light as OmniLight3D).light_energy = ff * 6.0
	(e.motes as GPUParticles3D).emitting = t > 4.5 and t < 11.5
	return true


# ---------------------------------------------------------------- mist (the Lady, the ghost knights, the Banshee)

func _mist_place(p: Vector3, life: float, col: Color, sword: bool, reach := 3.0) -> void:
	var root := Node3D.new()
	root.position = p
	var mist := _motes(70 if reach < 10.0 else 140, 6.0, Color(col.r * 0.8, col.g * 0.8, col.b * 0.8, 0.09), Vector3(reach, 0.3, reach),
			Vector3(0, 0.25, 0), Vector3.ZERO, 3.2, 0.0, false, false)
	mist.position.y = 0.3
	root.add_child(mist)
	var l := _light(col, 0.0, 12.0 if reach < 10.0 else 30.0)
	l.position.y = 1.8
	root.add_child(l)
	var e := {"light": l, "mist": mist, "flicker": not sword}
	if sword:
		var blade := _quad(Vector2(0.09, 1.3), _add_mat(_dot, Color(1.6, 1.9, 2.4, 0.0), BaseMaterial3D.BILLBOARD_FIXED_Y))
		blade.position.y = 3.5
		root.add_child(blade)
		var glint := _quad(Vector2(1.6, 1.6), _add_mat(_dot, Color(0.8, 0.9, 1.0, 0.0)))
		glint.position.y = 4.0
		root.add_child(glint)
		e["blade"] = (blade.mesh as PrimitiveMesh).material
		e["glint"] = (glint.mesh as PrimitiveMesh).material
	_add("mist", root, life, e)


func _tick_mist(e: Dictionary, _dt: float) -> bool:
	var t := float(e.t)
	var f := smoothstep(0.0, 2.5, t) * (1.0 - smoothstep(float(e.life) - 4.0, float(e.life), t))
	var l := e.light as OmniLight3D
	l.light_energy = f * (2.2 if not bool(e.flicker) else 1.2 + 0.8 * sin(t * 13.0) * sin(t * 7.3))
	(e.mist as GPUParticles3D).emitting = t < float(e.life) - 5.0
	if e.has("blade"):
		var s := smoothstep(3.0, 5.0, t) * (1.0 - smoothstep(14.0, 18.0, t))
		(e.blade as StandardMaterial3D).albedo_color.a = s
		(e.glint as StandardMaterial3D).albedo_color.a = s * (0.5 + 0.5 * sin(t * 4.0))
	return true


# ---------------------------------------------------------------- the will-o'-the-wisps

func _wisps(from: Vector3, to: Vector3, oid: int) -> void:
	var root := Node3D.new()
	var list := []
	for i in 4:
		var w := Node3D.new()
		var core := _quad(Vector2(0.16, 0.16), _add_mat(_dot, Color(1.2, 2.2, 1.9, 1.0)))
		w.add_child(core)
		var halo := _quad(Vector2(0.7, 0.7), _add_mat(_dot, Color(0.4, 1.0, 0.85, 0.3)))
		w.add_child(halo)
		if i % 2 == 0:
			w.add_child(_light(Color(0.5, 1.0, 0.85), 1.1, 6.0))
		root.add_child(w)
		w.position = from + Vector3(_rng.randf_range(-3, 3), 1.4, _rng.randf_range(-3, 3))
		list.append(w)
	var glow := _motes(24, 3.0, Color(0.5, 1.0, 0.85), Vector3(0.6, 0.2, 0.6), Vector3(0, 0.3, 0), Vector3.ZERO, 0.06)
	glow.position = to + Vector3(0, 0.4, 0)
	glow.emitting = false
	root.add_child(glow)
	var lead := from + (to - from).normalized() * 3.0
	_add("wisps", root, 6.0 * 60.0, {"list": list, "lead": lead, "to": to, "oid": oid, "glow": glow, "gy": _ground(lead),
			"gt": 0.0, "fade": 1.0, "arrived": false})


func _tick_wisps(e: Dictionary, dt: float) -> bool:
	var t := float(e.t)
	var lead: Vector3 = e.lead
	var to: Vector3 = e.to
	if not _obj_alive(int(e.oid)) or float(e.life) - t < 3.0:
		e.fade = maxf(0.0, float(e.fade) - dt * 0.5)            # (the cache taken, or the night over: they go out)
		if float(e.fade) <= 0.0:
			return false
	var me := _me()
	var flat := Vector2(to.x - lead.x, to.z - lead.z)
	if flat.length() > 0.8:
		# on toward the cache while you keep up (within 14 m of the leader); waiting, bobbing, when you lag
		if Vector2(me.x - lead.x, me.z - lead.z).length() < 14.0:
			var step := flat.normalized() * minf(2.2 * dt, flat.length())
			var wob := Vector2(-flat.normalized().y, flat.normalized().x) * sin(t * 0.8) * 0.6 * dt
			lead += Vector3(step.x + wob.x, 0.0, step.y + wob.y)
	else:
		e.arrived = true
	e.gt = float(e.gt) + dt
	if float(e.gt) > 0.5:
		e.gt = 0.0
		e.gy = _ground(lead)
	lead.y = float(e.gy)
	e.lead = lead
	(e.glow as GPUParticles3D).emitting = bool(e.arrived) and float(e.fade) > 0.5
	var list: Array = e.list
	for i in list.size():
		var w := list[i] as Node3D
		var want: Vector3
		if bool(e.arrived):
			var a := t * 0.9 + i * TAU / list.size()
			want = to + Vector3(cos(a) * 1.2, 1.1 + 0.3 * sin(t * 2.0 + i), sin(a) * 1.2)
		else:
			var back := (Vector3(lead.x - to.x, 0, lead.z - to.z)).normalized() * (i * 1.3)
			want = lead + back + Vector3(0, 1.3 + 0.35 * sin(t * 1.7 + i * 1.9), 0)
		w.position = w.position.lerp(want, minf(1.0, dt * 1.8))
		w.scale = Vector3.ONE * maxf(float(e.fade), 0.01)
	return true


# ---------------------------------------------------------------- Thor's lightning

func _thor(p: Vector3) -> void:
	var root := Node3D.new()
	root.position = p
	var bolt := MeshInstance3D.new()
	bolt.mesh = _bolt_mesh()
	var bm := _add_mat(null, Color(2.2, 2.5, 3.2, 1.0), BaseMaterial3D.BILLBOARD_DISABLED)
	bm.albedo_texture = null
	bolt.material_override = bm
	bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(bolt)
	var flash := _light(Color(0.75, 0.85, 1.0), 20.0, 70.0)
	flash.position.y = 12.0
	root.add_child(flash)
	var scorch := _light(Color(1.0, 0.55, 0.2), 3.0, 6.0)
	scorch.position.y = 0.4
	root.add_child(scorch)
	var sparks := _burst(80, Color(0.8, 0.9, 1.0), 7.0)
	sparks.position.y = 0.2
	root.add_child(sparks)
	sparks.emitting = true
	var mark := _quad(Vector2(2.2, 2.2), _add_mat(_dot, Color(1.0, 0.45, 0.15, 0.8), BaseMaterial3D.BILLBOARD_DISABLED))
	mark.rotation.x = -PI / 2.0
	mark.position.y = 0.06
	root.add_child(mark)
	_add("thor", root, 7.0, {"bolt": bolt, "flash": flash, "scorch": scorch, "mark": (mark.mesh as PrimitiveMesh).material})
	# the sky's own flash and the thunder after it (SkySystem.lightning -> ZoneAudio)
	var v = sw.get("viewer") if sw else null
	var sky = v.get("sky") if v else null
	if sky:
		sky.set("_flash", 1.6)
		if sky.has_signal("lightning"):
			sky.emit_signal("lightning", 1.6)


func _bolt_mesh() -> ArrayMesh:
	var pts := PackedVector3Array()
	var top := Vector3(_rng.randf_range(-6, 6), 90.0, _rng.randf_range(-6, 6))
	var n := 18
	for i in n + 1:
		var f := float(i) / n
		var base := top.lerp(Vector3.ZERO, f)
		var j := (1.0 - f) * 2.6 + 0.3
		if i == n:
			j = 0.0
		pts.append(base + Vector3(_rng.randf_range(-j, j), 0.0, _rng.randf_range(-j, j)))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_ribbons(st, pts, 0.32)
	# two branches off the upper half
	for b in 2:
		var at := _rng.randi_range(3, 9)
		var br := PackedVector3Array([pts[at]])
		var dirb := Vector3(_rng.randf_range(-1, 1), -1.2, _rng.randf_range(-1, 1)).normalized()
		for k in 6:
			br.append(br[br.size() - 1] + dirb * 3.0 + Vector3(_rng.randf_range(-1, 1), 0.0, _rng.randf_range(-1, 1)))
		_ribbons(st, br, 0.16)
	return st.commit()


## A jagged line as two crossed flat ribbons (seen from any side).
static func _ribbons(st: SurfaceTool, pts: PackedVector3Array, w: float) -> void:
	for axis in [Vector3(1, 0, 0), Vector3(0, 0, 1)]:
		for i in pts.size() - 1:
			var a := pts[i]
			var b := pts[i + 1]
			var o: Vector3 = axis * w * 0.5
			st.add_vertex(a - o)
			st.add_vertex(a + o)
			st.add_vertex(b + o)
			st.add_vertex(a - o)
			st.add_vertex(b + o)
			st.add_vertex(b - o)


func _tick_thor(e: Dictionary, _dt: float) -> bool:
	var t := float(e.t)
	var on := t < 0.12 or (t > 0.2 and t < 0.3) or (t > 0.42 and t < 0.55)
	(e.bolt as Node3D).visible = on
	(e.flash as OmniLight3D).light_energy = (20.0 if on else 3.0) * (1.0 - smoothstep(0.0, 0.9, t))
	(e.scorch as OmniLight3D).light_energy = 3.0 * (1.0 - smoothstep(0.5, 7.0, t))
	(e.mark as StandardMaterial3D).albedo_color.a = 0.8 * (1.0 - smoothstep(1.0, 7.0, t))
	return true


# ---------------------------------------------------------------- Odin's ravens

func _raven() -> Node3D:
	var b := Node3D.new()
	var black := StandardMaterial3D.new()
	black.albedo_color = Color(0.015, 0.015, 0.02)
	black.roughness = 0.75
	black.metallic_specular = 0.25
	var body := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.07
	cap.height = 0.34
	cap.material = black
	body.mesh = cap
	body.rotation.x = PI / 2.0
	b.add_child(body)
	var head := MeshInstance3D.new()
	var hs := SphereMesh.new()
	hs.radius = 0.055
	hs.height = 0.11
	hs.material = black
	head.mesh = hs
	head.position = Vector3(0, 0.05, -0.19)
	b.add_child(head)
	var beak := MeshInstance3D.new()
	var bk := CylinderMesh.new()
	bk.top_radius = 0.0
	bk.bottom_radius = 0.02
	bk.height = 0.07
	bk.material = black
	beak.mesh = bk
	beak.rotation.x = -PI / 2.0
	beak.position = Vector3(0, 0.04, -0.26)
	b.add_child(beak)
	for side in [-1.0, 1.0]:
		var hinge := Node3D.new()
		hinge.name = "WingL" if side < 0.0 else "WingR"
		hinge.position = Vector3(side * 0.05, 0.03, -0.02)
		var w := MeshInstance3D.new()
		var bx := BoxMesh.new()
		bx.size = Vector3(0.36, 0.012, 0.16)
		bx.material = black
		w.mesh = bx
		w.position = Vector3(side * 0.18, 0, 0)
		hinge.add_child(w)
		b.add_child(hinge)
	var tail := MeshInstance3D.new()
	var tb := BoxMesh.new()
	tb.size = Vector3(0.09, 0.01, 0.14)
	tb.material = black
	tail.mesh = tb
	tail.position = Vector3(0, 0.01, 0.22)
	b.add_child(tail)
	return b


func _ravens(me: Vector3) -> void:
	var root := Node3D.new()
	var birds := []
	var a0 := _rng.randf() * TAU
	for i in 2:
		var r := _raven()
		var land := me + Vector3(cos(a0 + i * 0.9) * 2.4, 0, sin(a0 + i * 0.9) * 2.4)
		land.y = _ground(land)
		var from := me + Vector3(cos(a0 + 0.4) * 38.0, 16.0 + i * 2.0, sin(a0 + 0.4) * 38.0)
		var away := me + Vector3(cos(a0 + PI + i) * 45.0, 22.0, sin(a0 + PI + i) * 45.0)
		r.position = from
		root.add_child(r)
		birds.append({"node": r, "from": from, "land": land, "away": away, "delay": i * 0.6})
	_add("ravens", root, 22.0, {"birds": birds})


func _tick_ravens(e: Dictionary, _dt: float) -> bool:
	var t := float(e.t)
	for b in e.birds:
		var n := b.node as Node3D
		var tt := t - float(b.delay)
		var from: Vector3 = b.from
		var land: Vector3 = b.land
		var away: Vector3 = b.away
		var p := from
		var flap := 0.0
		var prev := n.position
		if tt < 6.0:
			var f := smoothstep(0.0, 6.0, tt)
			p = from.lerp(land, f)
			p.y += sin(f * PI) * 3.0 * (1.0 - f)
			flap = 1.0 if f < 0.75 else 0.5
		elif tt < 15.0:
			p = land + Vector3(0, absf(sin(tt * 2.3)) * 0.06 if fmod(tt, 3.0) < 0.6 else 0.0, 0)   # a hop now and then
			flap = 0.0
		else:
			var f2 := smoothstep(15.0, 21.0, tt)
			p = land.lerp(away, f2)
			flap = 1.0
		n.position = p
		var dir := p - prev
		if dir.length() > 0.001:
			var flat := Vector3(dir.x, 0, dir.z)
			if flat.length() > 0.001:
				n.look_at(n.global_position + flat.normalized(), Vector3.UP)
		var ang := (sin(t * 14.0) * 0.9 if flap > 0.75 else (sin(t * 6.0) * 0.25 if flap > 0.0 else -0.15))
		(n.get_node("WingL") as Node3D).rotation.z = -ang
		(n.get_node("WingR") as Node3D).rotation.z = ang
	return true


# ---------------------------------------------------------------- the Valkyries

func _valkyries(me: Vector3) -> void:
	var root := Node3D.new()
	var a := _rng.randf() * TAU
	var dir := Vector3(cos(a), 0, sin(a))
	var side := Vector3(-dir.z, 0, dir.x)
	var riders := []
	for i in 3:
		var r := Node3D.new()
		var wings := _quad(Vector2(6.0, 6.0), _add_mat(_angel_texture(), Color(1.3, 1.25, 1.1, 0.0)))
		r.add_child(wings)
		var core := _quad(Vector2(2.4, 2.4), _add_mat(_dot, Color(1.4, 1.2, 0.8, 0.0)))
		r.add_child(core)
		var l := _light(Color(1.0, 0.85, 0.6), 0.0, 40.0)
		r.add_child(l)
		root.add_child(r)
		var trail := _motes(120, 2.2, Color(1.0, 0.78, 0.35), Vector3(0.6, 0.6, 0.6), Vector3.ZERO, Vector3(0, -0.6, 0), 0.14)
		root.add_child(trail)
		var off := side * (float(i) - 1.0) * 14.0 - dir * absf(float(i) - 1.0) * 10.0
		riders.append({"node": r, "trail": trail, "a": me - dir * 170.0 + off + Vector3(0, 55.0, 0),
				"b": me + dir * 170.0 + off + Vector3(0, 80.0, 0), "mats": [(wings.mesh as PrimitiveMesh).material, (core.mesh as PrimitiveMesh).material],
				"light": l, "delay": float(i) * 0.5})
	_add("valkyries", root, 18.0, {"riders": riders})


func _tick_valkyries(e: Dictionary, _dt: float) -> bool:
	var t := float(e.t)
	for r in e.riders:
		var tt := t - float(r.delay)
		var f := clampf(tt / 15.0, 0.0, 1.0)
		var a: Vector3 = r.a
		var b: Vector3 = r.b
		var p := a.lerp(b, f) + Vector3(0, sin(f * PI) * 25.0 + sin(tt * 1.3) * 1.5, 0)
		(r.node as Node3D).position = p
		(r.trail as GPUParticles3D).position = p
		(r.trail as GPUParticles3D).emitting = f > 0.0 and f < 1.0
		var vis := smoothstep(0.0, 0.12, f) * (1.0 - smoothstep(0.85, 1.0, f))
		var mats: Array = r.mats
		(mats[0] as StandardMaterial3D).albedo_color.a = vis * 0.9
		(mats[1] as StandardMaterial3D).albedo_color.a = vis * 0.8
		(r.light as OmniLight3D).light_energy = vis * 4.0
	return true


# ---------------------------------------------------------------- the faeries

func _faeries(oid: int, fallback: Vector3) -> void:
	var root := Node3D.new()
	var list := []
	for i in 7:
		var col := Color.from_hsv(_rng.randf(), 0.55, 1.0)
		var f := Node3D.new()
		f.add_child(_quad(Vector2(0.13, 0.13), _add_mat(_dot, Color(col.r * 3.0, col.g * 3.0, col.b * 3.0, 1.0))))
		f.add_child(_quad(Vector2(0.55, 0.55), _add_mat(_dot, Color(col.r, col.g, col.b, 0.35))))
		if i % 3 == 0:
			f.add_child(_light(col, 1.2, 5.0))
		var tr := _motes(20, 0.8, col, Vector3(0.02, 0.02, 0.02), Vector3(0, -0.2, 0), Vector3(0, -0.4, 0), 0.04)
		f.add_child(tr)
		root.add_child(f)
		list.append({"node": f, "r": _rng.randf_range(0.8, 1.7), "h": _rng.randf_range(0.5, 2.2), "w": _rng.randf_range(2.2, 4.2) * (1.0 if i % 2 == 0 else -1.0),
				"a": _rng.randf() * TAU, "out": Vector3(_rng.randf_range(-1, 1), _rng.randf_range(0.4, 1.0), _rng.randf_range(-1, 1)).normalized()})
	_add("faeries", root, 8.0, {"list": list, "oid": oid, "at": fallback, "out_from": Vector3.ZERO})


func _tick_faeries(e: Dictionary, _dt: float) -> bool:
	var t := float(e.t)
	var c: Vector3 = e.at
	var v: Vector3 = sw.call("_view_pos", int(e.oid)) if sw and sw.has_method("_view_pos") and int(e.oid) > 0 else Vector3.INF
	if v != Vector3.INF:
		c = to_local(sw.to_global(v)) if int(e.oid) != int(Server.me_oid) else _me()
		e.at = c
	for f in e.list:
		var n := f.node as Node3D
		var a := float(f.a) + t * float(f.w)
		var p := c + Vector3(cos(a) * float(f.r), float(f.h) + 0.3 * sin(t * 3.0 + float(f.a)), sin(a) * float(f.r))
		if t > 5.5:
			var k := (t - 5.5) / 2.5
			p += (f.out as Vector3) * k * k * 12.0
			n.scale = Vector3.ONE * maxf(1.0 - k, 0.01)
		n.position = p
	return true


# ---------------------------------------------------------------- the faerie ring

func _ring(p: Vector3, life: float) -> void:
	var root := Node3D.new()
	root.position = p
	var caps := []
	var stem_m := StandardMaterial3D.new()
	stem_m.albedo_color = Color(0.85, 0.82, 0.7)
	stem_m.emission_enabled = true
	stem_m.emission = Color(0.25, 0.3, 0.25)
	var n := 11
	for i in n:
		var a := TAU * i / n + _rng.randf_range(-0.12, 0.12)
		var r := 2.4 + _rng.randf_range(-0.2, 0.2)
		var at := Vector3(cos(a) * r, 0, sin(a) * r)
		at.y = _ground(p + at) - p.y
		var m := Node3D.new()
		m.position = at
		var h := _rng.randf_range(0.16, 0.3)
		var stem := MeshInstance3D.new()
		var cy := CylinderMesh.new()
		cy.top_radius = 0.03
		cy.bottom_radius = 0.045
		cy.height = h
		cy.material = stem_m
		stem.mesh = cy
		stem.position.y = h * 0.5
		m.add_child(stem)
		var cap := MeshInstance3D.new()
		var sp := SphereMesh.new()
		var cr := _rng.randf_range(0.09, 0.15)
		sp.radius = cr
		sp.height = cr * 1.1
		sp.is_hemisphere = true
		var cm := StandardMaterial3D.new()
		cm.albedo_color = Color(0.55, 0.85, 0.8)
		cm.emission_enabled = true
		cm.emission = Color(0.3, 1.0, 0.75)
		cm.emission_energy_multiplier = 0.0
		sp.material = cm
		cap.mesh = sp
		cap.position.y = h
		m.add_child(cap)
		m.scale = Vector3.ONE * 0.01
		root.add_child(m)
		caps.append({"node": m, "mat": cm, "ph": _rng.randf() * TAU})
	var motes := _motes(40, 4.0, Color(0.5, 1.0, 0.8), Vector3(0.1, 0.1, 0.1), Vector3(0, 0.5, 0), Vector3.ZERO, 0.06, 2.2)
	motes.position.y = 0.2
	root.add_child(motes)
	var l := _light(Color(0.5, 1.0, 0.8), 0.0, 8.0)
	l.position.y = 0.8
	root.add_child(l)
	_add("ring", root, life, {"caps": caps, "light": l, "motes": motes})


func _tick_ring(e: Dictionary, _dt: float) -> bool:
	var t := float(e.t)
	var f := smoothstep(0.0, 3.0, t) * (1.0 - smoothstep(float(e.life) - 3.0, float(e.life), t))
	for c in e.caps:
		(c.node as Node3D).scale = Vector3.ONE * maxf(f, 0.01)
		(c.mat as StandardMaterial3D).emission_energy_multiplier = f * (1.2 + 0.6 * sin(t * 1.5 + float(c.ph)))
	(e.light as OmniLight3D).light_energy = f * 1.6
	(e.motes as GPUParticles3D).emitting = f > 0.5
	return true


# ---------------------------------------------------------------- the rainbow's end

func _gold(pot: Vector3, oid: int) -> void:
	# the end of a great rainbow (owner 2026-12-07, Bugs & Fixes: "it looks odd with it being a small, complete bow. It
	# would look better if it were just the end of the rainbow, large, and going up into the sky where it fades out, and
	# creating a rainbow light at the foot of it"): a broad band rising from the pot, curving away up into the sky and
	# fading there, and the colours of it glowing on the ground round the pot
	var root := Node3D.new()
	root.position = pot
	var me := _me()
	var away := Vector3(pot.x - me.x, 0, pot.z - me.z)
	away = away.normalized() if away.length() > 0.1 else Vector3(1, 0, 0)
	var side := Vector3(-away.z, 0, away.x)                  # the bow's plane faces you: it spans across your view
	if _rng.randf() < 0.5:
		side = -side                                         # (it curves off to the left or the right)
	var bow := MeshInstance3D.new()
	bow.mesh = _bow_mesh(side, 230.0, 16.0, deg_to_rad(78.0))
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform float fade = 0.0;
vec3 bands(float x) {
	vec3 c = mix(vec3(0.55, 0.2, 0.85), vec3(0.2, 0.35, 1.0), smoothstep(0.0, 0.22, x));
	c = mix(c, vec3(0.2, 0.9, 0.35), smoothstep(0.22, 0.45, x));
	c = mix(c, vec3(1.0, 0.95, 0.25), smoothstep(0.45, 0.65, x));
	c = mix(c, vec3(1.0, 0.55, 0.15), smoothstep(0.65, 0.82, x));
	return mix(c, vec3(1.0, 0.18, 0.15), smoothstep(0.82, 1.0, x));
}
void fragment() {
	float edge = smoothstep(0.0, 0.18, UV.x) * (1.0 - smoothstep(0.82, 1.0, UV.x));
	// its foot sits in the pot's glow; up along it, it thins away into the sky
	float foot = smoothstep(0.0, 0.015, UV.y);
	float sky = 1.0 - smoothstep(0.3, 1.0, UV.y);
	float bright = 1.0 + 0.6 * (1.0 - smoothstep(0.0, 0.12, UV.y));
	ALBEDO = bands(UV.x) * bright;
	ALPHA = fade * 0.4 * edge * foot * sky * sky;
}"""
	var bm := ShaderMaterial.new()
	bm.shader = sh
	bow.material_override = bm
	bow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bow.extra_cull_margin = 300.0
	root.add_child(bow)
	var shine := _motes(40, 2.4, Color(1.0, 0.85, 0.3), Vector3(0.5, 0.25, 0.5), Vector3(0, 0.7, 0), Vector3.ZERO, 0.06)
	shine.position.y = 0.3
	root.add_child(shine)
	var l := _light(Color(1.0, 0.85, 0.4), 0.0, 6.0)
	l.position.y = 0.8
	root.add_child(l)
	# the rainbow's light at its foot: its colours turning slowly round the pot
	var hues: Array = []
	for i in 3:
		var hl := _light(Color.from_hsv(float(i) / 3.0, 0.85, 1.0), 0.0, 9.0)
		hl.position = Vector3(cos(TAU * i / 3.0) * 1.6, 1.2, sin(TAU * i / 3.0) * 1.6)
		root.add_child(hl)
		hues.append(hl)
	_add("gold", root, 6.0 * 60.0, {"bow": bm, "light": l, "hues": hues, "shine": shine, "oid": oid, "fade": 1.0})


## A band of a circle standing on the ground: its foot here, its centre R away along side, rising `arc` radians of the
## way round (PI: the whole half-circle, its other foot 2R away). UV.x across the band, UV.y along it from the foot.
static func _bow_mesh(side: Vector3, r: float, w: float, arc := PI) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c := side * (r - w * 0.5)                            # (the band's foot centred on here)
	var n := 64
	for i in n:
		var a0 := arc * float(i) / n
		var a1 := arc * float(i + 1) / n
		var d0 := -side * cos(a0) + Vector3.UP * sin(a0)
		var d1 := -side * cos(a1) + Vector3.UP * sin(a1)
		var in0 := c + d0 * (r - w)
		var out0 := c + d0 * r
		var in1 := c + d1 * (r - w)
		var out1 := c + d1 * r
		var v0 := float(i) / n
		var v1 := float(i + 1) / n
		st.set_uv(Vector2(0, v0)); st.add_vertex(in0)
		st.set_uv(Vector2(1, v0)); st.add_vertex(out0)
		st.set_uv(Vector2(1, v1)); st.add_vertex(out1)
		st.set_uv(Vector2(0, v0)); st.add_vertex(in0)
		st.set_uv(Vector2(1, v1)); st.add_vertex(out1)
		st.set_uv(Vector2(0, v1)); st.add_vertex(in1)
	return st.commit()


func _tick_gold(e: Dictionary, dt: float) -> bool:
	var t := float(e.t)
	if not _obj_alive(int(e.oid)):
		e.fade = maxf(0.0, float(e.fade) - dt * 0.4)
		if float(e.fade) <= 0.0:
			return false
	var bow_f := smoothstep(0.0, 6.0, t) * (1.0 - smoothstep(150.0, 200.0, t)) * float(e.fade)   # (the bow fades in three minutes)
	(e.bow as ShaderMaterial).set_shader_parameter("fade", bow_f)
	(e.light as OmniLight3D).light_energy = 1.2 * float(e.fade) * (0.8 + 0.2 * sin(t * 3.0))
	var hues: Array = e.get("hues", [])
	for i in hues.size():
		var hl := hues[i] as OmniLight3D
		hl.light_color = Color.from_hsv(fposmod(t * 0.07 + float(i) / hues.size(), 1.0), 0.8, 1.0)
		hl.light_energy = 1.6 * float(e.fade) * maxf(0.35, bow_f)
	(e.shine as GPUParticles3D).emitting = float(e.fade) > 0.5
	return true


# ---------------------------------------------------------------- the falling star

func _star(p: Vector3, oid: int) -> void:
	var root := Node3D.new()
	var a := _rng.randf() * TAU
	var from := p + Vector3(cos(a) * 260.0, 230.0, sin(a) * 260.0)
	var head := Node3D.new()
	head.add_child(_quad(Vector2(2.2, 2.2), _add_mat(_dot, Color(1.6, 1.8, 2.2, 1.0))))
	var hl := _light(Color(0.8, 0.9, 1.0), 6.0, 60.0)
	head.add_child(hl)
	head.position = from
	root.add_child(head)
	var trail := _motes(260, 1.6, Color(0.75, 0.85, 1.0), Vector3(0.4, 0.4, 0.4), Vector3.ZERO, Vector3.ZERO, 0.9)
	trail.position = from
	root.add_child(trail)
	var glow := Node3D.new()
	glow.position = p + Vector3(0, 0.35, 0)
	var gl := _light(Color(0.6, 0.8, 1.0), 0.0, 7.0)
	glow.add_child(gl)
	var tw := _motes(16, 1.5, Color(0.7, 0.85, 1.0), Vector3(0.25, 0.1, 0.25), Vector3(0, 0.5, 0), Vector3.ZERO, 0.07)
	tw.emitting = false
	glow.add_child(tw)
	root.add_child(glow)
	_add("star", root, 10.0 * 60.0, {"head": head, "hl": hl, "trail": trail, "from": from, "to": p, "glow": gl, "tw": tw, "oid": oid,
			"hit": false, "fade": 1.0})


func _tick_star(e: Dictionary, dt: float) -> bool:
	var t := float(e.t)
	const FALL := 2.4
	var head := e.head as Node3D
	if t < FALL:
		var f := pow(t / FALL, 1.6)
		var from: Vector3 = e.from
		var to: Vector3 = e.to
		var p := from.lerp(to, f)
		head.position = p
		(e.trail as GPUParticles3D).position = p
		(e.trail as GPUParticles3D).emitting = true
	elif not bool(e.hit):
		e.hit = true
		head.visible = false
		(e.trail as GPUParticles3D).emitting = false
		var b := _burst(90, Color(0.75, 0.85, 1.0), 9.0, 1.2)
		b.position = (e.to as Vector3) + Vector3(0, 0.3, 0)
		(e.root as Node3D).add_child(b)
		b.emitting = true
		e["flash"] = 12.0
		(e.tw as GPUParticles3D).emitting = true
	if bool(e.hit):
		e.flash = maxf(0.0, float(e.get("flash", 0.0)) - dt * 14.0)
		if not _obj_alive(int(e.oid)):
			e.fade = maxf(0.0, float(e.fade) - dt * 0.6)
			if float(e.fade) <= 0.0:
				return false
		(e.glow as OmniLight3D).light_energy = float(e.flash) + float(e.fade) * (1.3 + 0.4 * sin(t * 4.0))
		(e.tw as GPUParticles3D).emitting = float(e.fade) > 0.5
	return true
