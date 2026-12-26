extends RefCounted
## The look of our own classes (Ryan, 25 Dec 2026: "Making sure every hit with the enchanted weapon has a spell effect on the
## enemies, and they can be pulled from the classes the spells are borrowed from ... Things like that will take a class that
## is a nice concept into a class that wow's people. The same sort of principle should apply to all of the classes we make").
## The server only says what happened (ServerWorld hands the lines on):
##   Caliburn    "#LAY|oid|magic|rank" a brand is called down: the blade thrust at the sky, the magic falling onto it
##               "#BRANDHIT|struck|magic|size|rank|by" the magic given: that spell's own hit, a bigger one the higher its rank
##               "#ROCK|struck|x|y|z" a spark off the foe, the ground split where it falls; "#RISE|oid" the rock climbs out
##               "#WARD|oid|magic" the mantle takes a blow; "#DISCHARGE|oid|magic|magic..." the blade let go
##   Veilblade   "#VEIL|cut / burst / cry / dazzle / mist / step|..."
##   Geisbound   "#OATH|swear / stroke / blow / back / bulg / barb / struck / ruin / forswear / kept / riastrad|..."
const Remaster := preload("res://game/combat/spell_remaster.gd")
const EchoMist := preload("res://game/npcs/echo_mist.gd")
const BladeLight := preload("res://game/combat/blade_light.gd")
const FAR_M := 45.0

## The spells each brand is borrowed from, by rank: a Wizard's fire and ice, a Sorcerer's body and mind (client effects). Stone
## and gale are made here (a Theurgist's: the ones there are take the whole screen, or four seconds).
const HITS := {2: [301, 301, 302, 303], 3: [151, 153, 155, 158], 5: [704, 704, 708, 662], 6: [751, 754, 757, 759]}
const SOUNDS := [0, 18, 6, 20, 16, 9, 27]          # (stone .. dreams: the sound sets of the same spells)
const GOLD := Color(1.0, 0.8, 0.36)
const RED := Color(1.0, 0.2, 0.1)
const VOWS := {1: Color(0.55, 0.85, 1.0), 2: Color(1.0, 0.45, 0.2), 4: Color(1.0, 0.86, 0.45), 8: Color(0.6, 1.0, 0.55)}


static func receive(w: Node, text: String) -> bool:
	var p := text.split("|")
	match p[0]:
		"#LAY":
			_lay(w, w._view_of(int(p[1])) as Node3D, int(p[1]), int(p[2]), int(p[3]))
		"#BRANDHIT":
			brand_hit(w, w._view_of(int(p[1])) as Node3D, int(p[2]), int(p[3]), int(p[4]), w._view_of(int(p[5])) as Node3D)
		"#ROCK":
			_rock(w, w._view_of(int(p[1])) as Node3D, w.scene_pos(float(p[2]), float(p[3]), float(p[4])))
		"#WARD":
			_ward(w, w._view_of(int(p[1])) as Node3D, int(p[2]))
		"#DISCHARGE":
			_discharge(w, w._view_of(int(p[1])) as Node3D, p.slice(2))
		"#VEIL":
			_veil(w, p)
		"#OATH":
			_oath(w, p)
		"#COURT":                                            # (a Banneret's: court_fx.gd)
			load("res://game/combat/court_fx.gd").receive(w, p)
		"#HAMMER":                                           # (a Hammer-Heir's)
			load("res://game/combat/hammer_fx.gd").receive(w, p)
		"#HEX":                                              # (a Warlock's)
			load("res://game/combat/hex_fx.gd").receive(w, p)
		_:
			return false
	return true


static func spirits(oid: int):
	var s = load("res://game/combat/hex_fx.gd").held.get(oid)
	return s if is_instance_valid(s) else null


static func near(on: Node3D) -> bool:
	if on == null or not is_instance_valid(on) or not on.is_inside_tree():
		return false
	var cam := on.get_viewport().get_camera_3d()
	return cam == null or cam.global_position.distance_to(on.global_position) < FAR_M


static func _snd(w: Node, on: Node3D) -> CharacterSounds:
	var s: CharacterSounds = w._sounds_of(on)
	return s if s else (w.player.sounds if w.get("player") else null)


static func _tall(on: Node3D) -> float:
	return float(on.get("height")) if on is Npc else 1.8


static func _chest(on: Node3D) -> Vector3:
	return SpellFx.aim_point(on)


## One of our own sounds (combat/sounds, made by pipeline/make_horns.py and make_midgard_sounds.py) from where `on` stands.
static var _wavs := {}

static func wav(on: Node3D, name: String, db := 0.0, pitch := 1.0) -> void:
	if on == null or not is_instance_valid(on) or not on.is_inside_tree():
		return
	var f := "res://game/combat/sounds/%s.wav" % name
	if not _wavs.has(f):
		_wavs[f] = AudioStreamWAV.load_from_file(ProjectSettings.globalize_path(f)) if FileAccess.file_exists(f) else null
	if _wavs[f] == null:
		return
	var a := AudioStreamPlayer3D.new()
	a.stream = _wavs[f]
	a.bus = "Effects" if AudioServer.get_bus_index("Effects") >= 0 else "Master"
	a.unit_size = 12.0
	a.max_distance = 70.0
	a.volume_db = db
	a.pitch_scale = pitch * randf_range(0.97, 1.03)
	on.get_parent().add_child(a)                     # (it rings on where it was, whatever becomes of `on`)
	a.global_position = on.global_position + Vector3(0, 1.2, 0)
	a.play()
	a.finished.connect(a.queue_free)


# ================================================================ small pieces
class Fx extends Node3D:
	var life := 1.0
	var follow: Node3D = null

	func _process(dt: float) -> void:
		life -= dt
		if follow and is_instance_valid(follow) and follow.is_inside_tree():
			global_position = follow.global_position
		if life <= 0.0:
			queue_free()


static func at(w: Node, pos: Vector3, life: float, follow: Node3D = null) -> Fx:
	var f := Fx.new()
	f.life = life
	f.follow = follow
	w.add_child(f)
	f.global_position = pos
	return f


static func flash(f: Node3D, off: Vector3, col: Color, size: float, secs: float, energy := 4.0) -> void:
	var q := Remaster._billboard(f, Remaster._orb_mat(col, energy, false), size)
	q.position = off
	var m := q.material_override as ShaderMaterial
	var tw := q.create_tween()
	tw.tween_method(func(x: float): m.set_shader_parameter("fade", x), 0.0, 1.0, minf(0.05, secs * 0.2))
	tw.tween_method(func(x: float): m.set_shader_parameter("fade", x), 1.0, 0.0, secs).set_ease(Tween.EASE_OUT)
	tw.tween_callback(q.queue_free)


## The air struck: a ring of it bent, opening outward.
static func shock(f: Node3D, off: Vector3, col: Color, size: float, secs: float, delay := 0.0) -> void:
	var q := Remaster._billboard(f, Remaster._shock_mat(col), size)
	q.position = off
	var m := q.material_override as ShaderMaterial
	var tw := q.create_tween()
	tw.tween_interval(maxf(delay, 0.001))
	tw.tween_method(func(x: float): m.set_shader_parameter("t", x), 0.0, 1.0, secs).set_ease(Tween.EASE_OUT)
	tw.tween_callback(q.queue_free)


static func light(f: Node3D, off: Vector3, col: Color, energy: float, reach: float, secs: float) -> void:
	var l := Remaster._light(f, col, energy, reach, secs, false)
	l.position = off


## Bits thrown out: kind "spark" / "star" / "smoke" of light, "chip" dark grit, "fire".
static func bits(f: Node3D, off: Vector3, kind: String, col: Color, amount: int, size: float, life: float, speed: float, fall := 0.0,
		spread := 180.0, dir := Vector3.UP, from := 0.12) -> GPUParticles3D:
	var mat: Material
	match kind:
		"chip": mat = Remaster._smoke_dark_mat(col)
		"star": mat = Remaster._star_mat(col, 4.0)
		"fire": mat = Remaster._fire_mat()
		"smoke": mat = Remaster._glow_mat("smoke", col, 0.8)
		_: mat = Remaster._glow_mat("spark", col, 3.2)
	var p := Remaster._particles(f, maxi(3, int(amount * clampf(Perf.particle_ratio, 0.4, 1.0))), life, mat, size, true)
	p.position = off
	var pm := p.process_material as ParticleProcessMaterial
	pm.emission_sphere_radius = from
	pm.direction = dir
	pm.spread = spread
	pm.initial_velocity_min = speed * 0.5
	pm.initial_velocity_max = speed
	pm.gravity = Vector3(0, -fall, 0)
	pm.damping_min = speed * 0.5 if fall <= 0.0 else 0.2
	pm.damping_max = speed * 0.9 if fall <= 0.0 else 0.6
	pm.scale_curve = Remaster._curve([1.0, 0.8, 0.0])
	return p


static func dust(f: Node3D, off: Vector3, col: Color, amount: int, size: float, life: float, speed: float) -> void:
	var p := Remaster._smoke(f, amount, life, col, size, true)
	p.position = off
	var pm := p.process_material as ParticleProcessMaterial
	pm.emission_sphere_radius = 0.3
	pm.direction = Vector3.UP
	pm.spread = 88.0
	pm.initial_velocity_min = speed * 0.6
	pm.initial_velocity_max = speed * 1.3
	pm.damping_min = speed * 0.8
	pm.damping_max = speed * 1.2
	pm.gravity = Vector3(0, 0.25, 0)


## Real stones, thrown: they tumble and fall.
static var _lump: ArrayMesh = null

static func rocks(f: Node3D, off: Vector3, amount: int, size: float, speed: float, spread := 80.0, life := 1.3) -> void:
	if _lump == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		var vs := [Vector3(0, 0.62, 0.05), Vector3(0.55, 0.12, 0.1), Vector3(0.08, 0.05, 0.58), Vector3(-0.5, 0.18, 0.12), Vector3(-0.1, 0.1, -0.52), Vector3(0.1, -0.5, -0.05)]
		for t in [[0, 2, 1], [0, 3, 2], [0, 4, 3], [0, 1, 4], [5, 1, 2], [5, 2, 3], [5, 3, 4], [5, 4, 1]]:
			var c := rng.randf_range(0.75, 1.15)
			st.set_color(Color(c, c, c))
			for i in t:
				st.set_uv(Vector2.ZERO)
				st.add_vertex(vs[i])
		st.generate_normals()
		_lump = st.commit()
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.42, 0.35, 0.27)
		m.vertex_color_use_as_albedo = true
		m.roughness = 1.0
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_lump.surface_set_material(0, m)
	var p := GPUParticles3D.new()
	p.amount = maxi(3, int(amount * clampf(Perf.particle_ratio, 0.4, 1.0)))
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 0.95
	p.visibility_aabb = AABB(Vector3(-6, -6, -6), Vector3(12, 12, 12))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.18
	pm.direction = Vector3.UP
	pm.spread = spread
	pm.initial_velocity_min = speed * 0.45
	pm.initial_velocity_max = speed
	pm.gravity = Vector3(0, -9.8, 0)
	pm.particle_flag_align_y = true                          # (they turn over as they fall)
	pm.scale_min = size * 0.35
	pm.scale_max = size
	pm.scale_curve = Remaster._curve([1.0, 1.0, 1.0, 0.9, 0.0])
	p.process_material = pm
	p.draw_pass_1 = _lump
	f.add_child(p)
	p.position = off
	p.emitting = true


## Ribbons of light wound about a body, running up it (a gale, a mist, a spasm).
static func swirl(f: Node3D, off: Vector3, col: Color, radius: float, height: float, secs: float, ribbons := 3, turns := 1.4, wide := 0.1) -> void:
	for n in ribbons:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var a0 := TAU * n / ribbons + randf() * 0.6
		var last := []
		for i in 41:
			var x := i / 40.0
			var a := a0 + x * TAU * turns
			var rad := radius * (0.75 + 0.45 * sin(x * PI) + 0.1 * n)
			var c := Vector3(cos(a) * rad, height * (x - 0.5) + 0.12 * sin(a * 2.0), sin(a) * rad)
			var w := Vector3(0, wide * sin(x * PI) * 0.5, 0)
			var now := [[c - w, Vector2(0, x)], [c + w, Vector2(1, x)]]
			if not last.is_empty():
				for v in [last[0], last[1], now[1], last[0], now[1], now[0]]:
					st.set_uv(v[1])
					st.add_vertex(v[0])
			last = now
		var q := MeshInstance3D.new()
		q.mesh = st.commit()
		var m := ShaderMaterial.new()
		m.shader = load("res://game/combat/sky_beam.gdshader")
		m.set_shader_parameter("tint", col)
		m.set_shader_parameter("streak", 1.0)
		m.set_shader_parameter("t", 0.0)
		q.material_override = m
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		f.add_child(q)
		q.position = off
		var tw := q.create_tween()
		tw.tween_interval(0.06 * n + 0.001)
		tw.tween_method(func(x: float): m.set_shader_parameter("t", x), 0.0, 1.0, secs)
		tw.parallel().tween_property(q, "rotation:y", -2.2, secs)
		tw.tween_callback(q.queue_free)


## Toward whoever looks on, by m: a light in the middle of a body is hidden by it.
static func fore(f: Node3D, m := 0.45) -> Vector3:
	var cam := f.get_viewport().get_camera_3d()
	if cam == null:
		return Vector3.ZERO
	return (cam.global_position - f.global_position).normalized() * m


## The ground broken: a few short jagged cracks, lit from within for a moment.
static func crack(f: Node3D, k: float, hot: Color, hold := 0.9) -> void:
	var lines := Remaster._crack_lines(f, k)
	var g := MeshInstance3D.new()
	g.mesh = Remaster._crack_mesh(lines, 0.3 * k)
	var m := ShaderMaterial.new()
	m.shader = Remaster._shader("groove")
	m.set_shader_parameter("noise", Remaster._texture("noise"))
	m.set_shader_parameter("hot", hot)
	m.set_shader_parameter("t", 0.0)
	m.set_shader_parameter("heat", 1.0)
	m.set_shader_parameter("fade", 1.0)
	g.material_override = m
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.add_child(g)
	var tw := g.create_tween()
	tw.tween_method(func(x: float): m.set_shader_parameter("t", x), 0.0, 1.0, 0.12).set_ease(Tween.EASE_OUT)
	tw.tween_interval(hold)
	tw.tween_method(func(x: float): m.set_shader_parameter("heat", x), 1.0, 0.0, 0.5)
	tw.tween_method(func(x: float): m.set_shader_parameter("fade", x), 1.0, 0.0, 0.7)


## A column of light standing on a point, reaching for the sky: it falls, and is gone.
static func beam(f: Node3D, base: Vector3, col: Color, height: float, wide: float, secs: float) -> void:
	var q := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(wide, height)
	q.mesh = qm
	var m := ShaderMaterial.new()
	m.shader = load("res://game/combat/sky_beam.gdshader")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("t", 0.0)
	q.material_override = m
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	q.extra_cull_margin = height
	f.add_child(q)
	q.global_position = base + Vector3(0, height * 0.5, 0)
	var tw := q.create_tween()
	tw.tween_method(func(x: float): m.set_shader_parameter("t", x), 0.0, 1.0, secs)
	tw.tween_callback(q.queue_free)


## A mark of light on the ground: "ogham" (a ring cut with strokes, drawn round), n strokes bright.
static func ogham(f: Node3D, col: Color, size: float, secs: float, strokes := 5) -> void:
	var m := ShaderMaterial.new()
	m.shader = load("res://game/combat/ogham_ring.gdshader")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("strokes", strokes)
	m.set_shader_parameter("t", 0.0)
	var q := Remaster._ground_quad(f, size, m)
	q.position.y += 0.03
	var tw := q.create_tween()
	tw.tween_method(func(x: float): m.set_shader_parameter("t", x), 0.0, 1.0, secs)
	tw.tween_callback(q.queue_free)


## A streak of light from here to there, gone in a moment (a cut, a thrust, a mote's path).
static func streak(f: Node3D, a: Vector3, b: Vector3, col: Color, wide: float, secs: float) -> void:
	var q := MeshInstance3D.new()
	var im := ImmediateMesh.new()
	q.mesh = im
	var m := ShaderMaterial.new()
	m.shader = load("res://game/combat/sky_beam.gdshader")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("streak", 1.0)
	m.set_shader_parameter("t", 0.0)
	q.material_override = m
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.add_child(q)
	q.global_transform = Transform3D.IDENTITY
	var cam := f.get_viewport().get_camera_3d()
	var side := (b - a).cross((cam.global_position if cam else a + Vector3.UP) - a).normalized() * wide * 0.5
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in 9:
		var x := i / 8.0
		var c := a.lerp(b, x)
		var s := side * sin(x * PI)
		im.surface_set_uv(Vector2(0, x)); im.surface_add_vertex(c - s)
		im.surface_set_uv(Vector2(1, x)); im.surface_add_vertex(c + s)
	im.surface_end()
	var tw := q.create_tween()
	tw.tween_method(func(x: float): m.set_shader_parameter("t", x), 0.0, 1.0, secs)
	tw.tween_callback(q.queue_free)


# ================================================================ the Caliburn
const RAISE_PEAK := 0.2                      # (Fig3Figure.Raise: the blade at the top of its thrust)
static var holding := {}                     # oid -> when its blade may take its new light (msec)


## The weapon in hand: [the hand's attachment, the weapon's holder], or [].
static func weapon_of(v: Node3D) -> Array:
	var nodes = v.get("_gear") if v is Player else v.get("_weapon_nodes")
	if not (nodes is Array):
		return []
	for a in nodes:
		if is_instance_valid(a) and a is BoneAttachment3D and String((a as BoneAttachment3D).bone_name) == "Bip01 R Held":
			for h in (a as Node).get_children():
				if h is Node3D and String(h.name).begins_with("Weapon_"):
					return [a, h]
	return []


## The weapon thrust at the sky, once a swing under way has landed. Returns the seconds until it is up.
static func raise(v: Node3D) -> float:
	var held := weapon_of(v)
	if held.is_empty():                                  # (put away: drawn for it - the thrust and its light need the blade)
		load("res://game/combat/court_fx.gd").brandish(v)
		held = weapon_of(v)
	var fig = v.get("_model") if v is Player else v.get("model")
	if held.is_empty() or not (fig is Fig3Figure):
		return 0.05
	var tip := BladeLight.tip_of(held[1])
	if tip == Vector3.ZERO:
		return 0.05
	var axis: Vector3 = ((held[1] as Node3D).transform * tip) - ((held[1] as Node3D).transform * Vector3.ZERO)
	var wait := clampf(float(v.get("_action_left")), 0.0, 0.45) if v.get("_action_left") != null else 0.0
	(fig as Fig3Figure).raise_blade(axis.normalized(), wait)
	return wait + RAISE_PEAK


static func tip_at(v: Node3D) -> Vector3:
	var held := weapon_of(v)
	if held.is_empty():
		return v.global_position + Vector3(0, 2.6, 0)
	return (held[1] as Node3D).global_transform * BladeLight.tip_of(held[1])


static func _lay(w: Node, v: Node3D, oid: int, magic: int, rank: int) -> void:
	if not near(v) or magic < 1 or magic >= BladeLight.COLORS.size():
		return
	var wait := raise(v)
	holding[oid] = Time.get_ticks_msec() + int(wait * 1000.0) + 60
	await v.get_tree().create_timer(maxf(0.01, wait - 0.1)).timeout
	if not is_instance_valid(v) or not v.is_inside_tree():
		return
	SpellFx.sound(_snd(w, v), SOUNDS[magic], "cast")
	var col: Color = BladeLight.COLORS[magic]
	var k := 0.8 + 0.14 * rank
	var tip := tip_at(v)
	var f := at(w, tip, 2.2)
	beam(f, tip, col, 5.5 + rank, 0.55 * k, 0.5)
	# the magic drawn down out of the air into the point of the blade
	var drawn := bits(f, Vector3(0, 0.9, 0), {2: "fire", 3: "star", 1: "chip"}.get(magic, "spark"), col if magic != 1 else Color(0.32, 0.24, 0.15),
			14 + 6 * rank, {2: 0.3, 3: 0.09, 1: 0.07}.get(magic, 0.06), 0.3, 0.1, 0.0, 20.0, Vector3.DOWN, 0.7 * k)
	var pm := drawn.process_material as ParticleProcessMaterial
	pm.radial_accel_min = -9.0
	pm.radial_accel_max = -6.0
	pm.gravity = Vector3(0, -9.0, 0)
	await v.get_tree().create_timer(0.1).timeout
	if not is_instance_valid(v) or not is_instance_valid(f):
		return
	# struck: the point blazes, and the light runs down the steel
	tip = tip_at(v)
	f.global_position = tip
	flash(f, Vector3.ZERO, col.lightened(0.25), 1.1 * k, 0.3)
	shock(f, Vector3.ZERO, col, 2.0 * k, 0.4)
	light(f, Vector3.ZERO, col, 3.0, 6.0, 0.6)
	match magic:
		1:
			dust(f, Vector3.ZERO, Color(0.55, 0.45, 0.33, 0.55), 9, 0.45, 0.8, 1.1)
			rocks(f, Vector3.ZERO, 12, 0.08, 2.4, 100.0, 1.0)
			bits(f, Vector3.ZERO, "spark", col, 10, 0.05, 0.5, 2.2, 4.0)
		2:
			bits(f, Vector3.ZERO, "fire", col, 14, 0.42, 0.5, 1.4, -2.0)
			bits(f, Vector3.ZERO, "spark", Color(1.0, 0.6, 0.2), 20, 0.04, 0.8, 2.6, 3.0)
		3:
			bits(f, Vector3.ZERO, "star", col, 18, 0.12, 0.7, 1.7, 1.0)
			bits(f, Vector3.ZERO, "smoke", Color(0.75, 0.9, 1.0), 8, 0.5, 0.9, 0.7, 0.8)
		4:
			shock(f, Vector3.ZERO, Color(0.9, 1.0, 0.95), 3.0 * k, 0.55, 0.08)
			swirl(f, Vector3(0, -0.7, 0), Color(0.85, 1.0, 0.92), 0.28, 1.7, 0.6, 3, 2.2, 0.09)
		5:
			bits(f, Vector3.ZERO, "smoke", Color(0.9, 0.06, 0.1), 9, 0.4, 0.8, 0.9, 0.6)
			bits(f, Vector3.ZERO, "spark", Color(1.0, 0.1, 0.12), 18, 0.05, 0.7, 1.6, 6.0)
		6:
			shock(f, Vector3.ZERO, Color(1.0, 0.45, 0.95), 1.5 * k, 0.35, 0.1)
			bits(f, Vector3.ZERO, "star", Color(1.0, 0.6, 1.0), 14, 0.11, 0.8, 1.3, -0.4)
	var held := weapon_of(v)
	if not held.is_empty():
		var run := Remaster._billboard(held[1], Remaster._orb_mat(col.lightened(0.3), 4.5, false), 0.4)
		var end := BladeLight.tip_of(held[1])
		run.scale = Vector3.ONE / maxf((held[1] as Node3D).global_basis.get_scale().x, 0.01)
		run.position = end
		var tw := run.create_tween()
		tw.tween_property(run, "position", end * 0.25, 0.16)
		tw.tween_callback(run.queue_free)


## A brand's magic given to what the blade struck. size: 2 the one struck, 1 another of a crowd, 0 the mantle's answer.
static func brand_hit(w: Node, v: Node3D, magic: int, size: int, rank: int, by: Node3D) -> void:
	if not near(v) or magic < 1 or magic >= BladeLight.COLORS.size():
		return
	rank = clampi(rank, 0, 3)
	var k: float = [0.4, 0.5, 0.66][clampi(size, 0, 2)] + (0.05 * rank if size > 0 else 0.0)
	var tall := _tall(v)
	var snd := _snd(w, v)
	if HITS.has(magic):
		# (another of a crowd, a ward: the least of them - five clouds of ice at once hid the fight)
		var e := SpellFx.effect(int(HITS[magic][rank if size == 2 else 0]))
		if by and by != v and is_instance_valid(by):
			Remaster.note_caster(by, v)                       # (blood's stream finds its way to the blade's bearer)
		SpellFx.note_mine(v)
		Remaster.power = 0.15 + 0.15 * rank
		Remaster.shrink = k * {2: 0.85, 3: 0.8 if size == 2 else 0.55}.get(magic, 1.0)
		SpellFx.play(int(e.get("target", 0)), v, tall)
		Remaster.shrink = 1.0
		Remaster.power = 0.5
	else:
		var c := _chest(v)
		var f := at(w, c, 2.4)
		var s := k * clampf(tall / 1.8, 0.8, 1.6)
		if magic == 1:
			_stone(f, s, rank)
		else:
			_gale(f, s, rank, c - (by.global_position + Vector3(0, 1.1, 0)) if by and is_instance_valid(by) else Vector3.FORWARD, v.global_position)
	if size > 0:
		SpellFx.sound(snd, SOUNDS[magic], "hit")


## Stone: rock bursts off it - stones flying, dust, and the sparks of flint.
static func _stone(f: Node3D, s: float, rank: int) -> void:
	var o := fore(f)
	flash(f, o, Color(1.0, 0.7, 0.32), 1.3 * s, 0.2, 3.5)
	shock(f, o, Color(0.95, 0.72, 0.45), 2.8 * s, 0.38)
	for i in 5 + rank:
		var d := Vector3(randf_range(-1, 1), randf_range(-0.5, 1.0), randf_range(-1, 1)).normalized()
		streak(f, f.global_position + o + d * 0.15, f.global_position + o + d * randf_range(0.7, 1.2) * s, Color(1.0, 0.68, 0.3), 0.09 * s, randf_range(0.2, 0.34))
	dust(f, o * 0.6, Color(0.6, 0.5, 0.38, 0.95), 14 + 3 * rank, 0.95 * s, 1.1, 1.5 * s)
	rocks(f, o * 0.7, 14 + 5 * rank, 0.16 * s, 4.4 * s)
	bits(f, o, "spark", Color(1.0, 0.7, 0.3), 16 + 6 * rank, 0.05, 0.5, 4.8 * s, 6.0)
	light(f, o, Color(1.0, 0.7, 0.35), 2.5, 3.5, 0.35)


## Gale: the wind goes through it - the air struck open, white streaks torn past, and ribbons of wind wound up round it.
static func _gale(f: Node3D, s: float, rank: int, along: Vector3, feet: Vector3) -> void:
	var pale := Color(0.82, 1.0, 0.92)
	var o := fore(f)
	flash(f, o, pale, 0.9 * s, 0.18, 2.5)
	shock(f, o, pale, 3.2 * s, 0.42)
	shock(f, o, pale, 2.0 * s, 0.34, 0.08)
	along.y = 0.0
	along = along.normalized() if along.length() > 0.1 else Vector3.FORWARD
	var side := along.cross(Vector3.UP)
	for i in 6 + rank:
		var p := side * randf_range(-0.6, 0.6) * s + Vector3.UP * randf_range(-0.7, 0.6) * s
		var a := f.global_position + p - along * 0.9 * s
		streak(f, a, a + along * randf_range(2.2, 3.4) * s + Vector3.UP * randf_range(-0.1, 0.35), pale, 0.11 * s, randf_range(0.28, 0.48))
	swirl(f, feet - f.global_position + Vector3(0, 1.0 * s, 0), pale, 0.75 * s, 2.0 * s, 0.75, 3, 1.5, 0.11 * s)
	dust(f, feet - f.global_position + Vector3(0, 0.15, 0), Color(0.78, 0.86, 0.8, 0.55), 10, 0.9 * s, 0.9, 2.4)


## A spark struck off the foe falls in an arc, the ground splits where it lands (the rock itself comes a moment after).
static func _rock(w: Node, v: Node3D, spot: Vector3) -> void:
	if not near(v):
		return
	var h: float = Remaster._ground_at(spot.x, spot.z, spot.y)
	if not is_nan(h):
		spot.y = h
	var from := _chest(v)
	var f := at(w, from, 1.0)
	var mote := Remaster._billboard(f, Remaster._orb_mat(Color(1.0, 0.75, 0.35), 5.0, false), 0.28)
	var tail := Remaster._particles(f, 26, 0.35, Remaster._glow_mat("spark", Color(1.0, 0.6, 0.25), 3.5), 0.07, false)
	var top := from.lerp(spot, 0.45) + Vector3(0, 0.75, 0)
	var tw := f.create_tween()
	tw.tween_method(func(x: float): f.global_position = from.lerp(top, x).lerp(top.lerp(spot, x), x), 0.0, 1.0, 0.27).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.tween_callback(func():
		mote.visible = false
		tail.emitting = false
		var g := at(w, spot, 3.2)
		crack(g, 0.42, Color(1.0, 0.6, 0.2), 1.0)
		flash(g, Vector3(0, 0.1, 0), Color(1.0, 0.7, 0.35), 0.9, 0.2)
		light(g, Vector3(0, 0.3, 0), Color(1.0, 0.6, 0.25), 3.0, 3.5, 0.7)
		dust(g, Vector3(0, 0.1, 0), Color(0.5, 0.42, 0.32, 0.75), 14, 0.8, 1.2, 2.2)
		rocks(g, Vector3(0, 0.1, 0), 18, 0.17, 4.8, 38.0)
		SpellFx.sound(_snd(w, v), 18, "cast"))


## The rock climbs out of the split: from below, shouldering up, dust pouring off it. True once its figure stands.
static func rise(w: Node, v: Npc) -> bool:
	var m = v.get("model")
	if not (m is Node3D) or not v.visible:
		return false
	var md := m as Node3D
	var y := md.position.y
	var deep := maxf(v.height, 0.9)
	md.position.y = y - deep
	var tw := v.create_tween()
	tw.tween_property(md, "position:y", y, 0.42).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	var f := at(w, v.global_position, 1.8)
	dust(f, Vector3(0, 0.1, 0), Color(0.5, 0.42, 0.32, 0.6), 10, 0.7, 1.1, 1.4)
	rocks(f, Vector3(0, 0.2, 0), 12, 0.13, 3.2, 50.0)
	return true


## Its time is up: stone again, and falls to pieces.
static func crumble(w: Node, pos: Vector3) -> void:
	var f := at(w, pos, 2.0)
	dust(f, Vector3(0, 0.45, 0), Color(0.5, 0.43, 0.34, 0.7), 12, 0.8, 1.2, 1.2)
	rocks(f, Vector3(0, 0.6, 0), 26, 0.24, 2.2, 110.0, 1.1)


static func _ward(w: Node, v: Node3D, magic: int) -> void:
	if not near(v):
		return
	var f := at(w, _chest(v), 1.4)
	if magic == 1:
		shock(f, Vector3.ZERO, Color(0.9, 0.7, 0.45), 1.9, 0.35)
		rocks(f, fore(f), 14, 0.12, 2.8, 120.0, 1.0)
		dust(f, fore(f), Color(0.6, 0.5, 0.38, 0.7), 6, 0.6, 0.8, 1.2)
	else:
		_gale(f, 0.6, 0, Vector3(randf() - 0.5, 0, randf() - 0.5), v.global_position)
	SpellFx.sound(_snd(w, v), 18 if magic == 1 else 16, "cast")


## The blade driven at the ground, and everything it held goes out in rings, each in its own colour.
static func _discharge(w: Node, v: Node3D, magics: PackedStringArray) -> void:
	if not near(v):
		return
	var f := at(w, v.global_position, 3.4)
	var seen := {}
	for i in magics.size():
		var b := clampi(int(magics[i]), 1, 6)
		if seen.has(b):
			continue
		var col: Color = BladeLight.COLORS[b]
		var d := 0.09 * seen.size()
		seen[b] = true
		Remaster._wave_wall(f, col, 0.4, 7.6, 0.9 - 0.1 * seen.size(), 0.7, d)
		shock(f, Vector3(0, 0.9, 0), col, 5.0, 0.5, d)
		bits(f, Vector3(0, 0.6, 0), {2: "fire", 3: "star"}.get(b, "spark"), col, 26, {2: 0.6, 3: 0.12}.get(b, 0.06), 0.7, 7.5, 1.0, 85.0)
		SpellFx.sound(_snd(w, v), SOUNDS[b], "cast")
	flash(f, Vector3(0, 0.9, 0), Color(1, 0.95, 0.85), 2.2, 0.25)
	crack(f, 0.7, (BladeLight.COLORS[int(magics[0])] as Color) if magics.size() > 0 else GOLD, 0.6)
	light(f, Vector3(0, 1, 0), Color(1, 0.9, 0.75), 6.0, 9.0, 0.6)


# ================================================================ the Veilblade
const MIST := Color(0.8, 0.95, 0.92)
const VEIL := Color(0.62, 0.95, 0.9)


static func _veil(w: Node, p: PackedStringArray) -> void:
	var v := w._view_of(int(p[2])) as Node3D
	if not near(v):
		return
	match p[1]:
		"cut":                                           # an echo's blade goes through it: a pale line, and a shiver of mist
			var from := w._view_of(int(p[3])) as Node3D
			var c := _chest(v)
			var f := at(w, c, 0.9)
			var dir := (c - _chest(from)) if from and is_instance_valid(from) else Vector3(randf() - 0.5, 0, randf() - 0.5)
			dir.y = 0.0
			dir = dir.normalized() if dir.length() > 0.05 else Vector3.FORWARD
			var off := Vector3.UP * randf_range(-0.25, 0.25)
			streak(f, c - dir * 0.75 + off - Vector3.UP * 0.12, c + dir * 0.75 + off + Vector3.UP * 0.12, VEIL, 0.07, 0.24)
			EchoMist._motes(w, c + off, VEIL, 8, 0.08, 1.5, true)
		"burst":                                         # an echo bursts on it: the light folds in, and tears
			var c := _chest(v)
			var f := at(w, c, 1.6)
			EchoMist.bend(w, c, 2.8, 0.55, MIST, -4.0)
			flash(f, Vector3.ZERO, VEIL, 1.4, 0.28)
			shock(f, Vector3.ZERO, VEIL, 3.4, 0.45, 0.05)
			bits(f, Vector3.ZERO, "star", VEIL, 18, 0.13, 0.7, 4.0)
			bits(f, Vector3.ZERO, "smoke", MIST, 10, 0.7, 0.8, 1.6)
			for i in 5:
				var a := randf() * TAU
				var d := Vector3(cos(a), randf_range(-0.4, 0.8), sin(a)).normalized()
				streak(f, c + d * 0.3, c + d * randf_range(1.1, 1.7), VEIL, 0.09, 0.3)
			light(f, Vector3.ZERO, VEIL, 3.0, 5.0, 0.4)
			SpellFx.sound(_snd(w, v), 27, "hit")
		"cry":                                           # an echo cries out: the air rings from its mouth
			var h: Vector3 = w._head_of(v, _tall(v))
			var f := at(w, h, 1.4)
			for i in 3:
				shock(f, Vector3.ZERO, Color(0.85, 0.75, 1.0), 4.2, 0.6, 0.14 * i)
			flash(f, Vector3.ZERO, Color(0.8, 0.7, 1.0), 0.8, 0.4)
			SpellFx.sound(_snd(w, v), 2, "cast")
		"dazzle":                                        # ... and what heard it is taken in
			var h: Vector3 = w._head_of(v, _tall(v))
			EchoMist.sting(w, h, _tall(v) * 0.8)
			SpellFx.note_mine(v)
			Remaster.shrink = 0.7
			SpellFx.play(int(SpellFx.effect(EchoMist.STING_FX).get("target", 0)), v, _tall(v))
			Remaster.shrink = 1.0
		"mist":                                          # Feth Fiada: the mist comes up out of the ground and takes them
			var f := at(w, v.global_position, 4.0)
			EchoMist.bend(w, v.global_position + Vector3(0, 1.0, 0), 4.2, 0.9, MIST, 3.4)
			var s := Remaster._smoke(f, 34, 2.4, Color(0.8, 0.92, 0.9, 0.5), 1.7, true)
			var pm := s.process_material as ParticleProcessMaterial
			pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
			pm.emission_ring_axis = Vector3.UP
			pm.emission_ring_radius = 1.5
			pm.emission_ring_inner_radius = 0.1
			pm.emission_ring_height = 0.4
			pm.emission_shape_offset = Vector3(0, 0.5, 0)
			pm.tangential_accel_min = 1.2
			pm.tangential_accel_max = 2.2
			pm.gravity = Vector3(0, 0.5, 0)
			EchoMist._motes(w, v.global_position + Vector3(0, 0.2, 0), VEIL, 40, 1.0, 1.6, false)
			SpellFx.sound(_snd(w, v), 15, "cast")
		"step":                                          # Mist-step: here the light closes, there it opens, a breath of mist between
			var a: Vector3 = w.scene_pos(float(p[3]), float(p[4]), float(p[5]))
			var b: Vector3 = w.scene_pos(float(p[6]), float(p[7]), float(p[8]))
			var up := Vector3(0, 1.0, 0)
			var f := at(w, a, 1.2)
			EchoMist.bend(w, a + up, 2.6, 0.45, MIST, -4.0)
			EchoMist.bend(w, b + up, 3.0, 0.6, MIST, 4.0)
			EchoMist.puff(w, a, true)
			EchoMist.puff(w, b)
			for i in 6:
				var o := Vector3(randf_range(-0.3, 0.3), randf_range(-0.6, 0.6), randf_range(-0.3, 0.3))
				streak(f, a + up + o, b + up + o * 0.6, VEIL, 0.08, randf_range(0.25, 0.45))
			SpellFx.sound(_snd(w, v), 15, "cast")


# ================================================================ the Geisbound
static func _oath(w: Node, p: PackedStringArray) -> void:
	var v := w._view_of(int(p[2])) as Node3D
	if not near(v):
		return
	var feet := v.global_position
	match p[1]:
		"swear":                                         # the spear raised, the vow cut in light round their feet
			var col: Color = VOWS.get(int(p[3]), GOLD)
			var wait := raise(v)
			SpellFx.sound(_snd(w, v), 5, "cast")
			var f := at(w, feet, 3.2)
			ogham(f, col, 4.4, 2.6)
			EchoMist._motes(w, feet + Vector3(0, 0.1, 0), col, 34, 1.1, 1.8, false)
			await v.get_tree().create_timer(wait).timeout
			if is_instance_valid(v) and v.is_inside_tree():
				var t := at(w, tip_at(v), 1.4)
				flash(t, Vector3.ZERO, col, 1.1, 0.45)
				shock(t, Vector3.ZERO, col, 1.8, 0.5)
				beam(t, tip_at(v), col, 4.5, 0.4, 0.5)
				bits(t, Vector3.ZERO, "star", col, 14, 0.12, 0.8, 1.6)
		"stroke":                                        # a stroke cut: a notch of gold struck off the spear, a ring at the fifth
			var n := int(p[3])
			var tip := tip_at(v)
			var f := at(w, tip, 1.4)
			flash(f, Vector3.ZERO, GOLD, 0.35 + 0.08 * n, 0.3)
			bits(f, Vector3.ZERO, "star", GOLD, 5 + 2 * n, 0.09, 0.6, 1.1)
			var side := (Vector3.UP * 0.32).rotated(Vector3.FORWARD, 0.25)
			streak(f, tip - side, tip + side, GOLD, 0.09, 0.4)
			if n >= 5:
				var g := at(w, feet, 2.0)
				ogham(g, GOLD, 3.4, 1.6)
				shock(f, Vector3.ZERO, GOLD, 3.0, 0.5)
				light(f, Vector3.ZERO, GOLD, 3.0, 5.0, 0.7)
				SpellFx.sound(_snd(w, v), 5, "hit")
		"blow":                                          # the vow in every blow: a stroke of ogham burnt on what it struck
			var n := int(p[3])
			var red := n >= 6
			var col: Color = RED if red else GOLD
			var c := _chest(v)
			var f := at(w, c, 1.0)
			var k := 0.55 + 0.1 * n
			flash(f, Vector3.ZERO, col, 0.5 * k + 0.2, 0.2, 3.0)
			var cam := v.get_viewport().get_camera_3d()
			var side := cam.global_basis.x if cam else Vector3.RIGHT
			var lean := randf_range(-0.5, 0.5)
			var cut := (Vector3.UP * cos(lean) + side * sin(lean)) * 0.75 * k
			streak(f, c - cut, c + cut, col, 0.12 * k, 0.32)
			if n >= 3:
				streak(f, c - cut + side * 0.22, c + cut + side * 0.22, col, 0.1 * k, 0.36)
			bits(f, Vector3.ZERO, "spark", col, 6 + 3 * n, 0.05, 0.5, 2.0 + 0.3 * n, 3.0)
			if red:
				bits(f, Vector3.ZERO, "fire", col, 8, 0.4, 0.4, 1.2, -1.5)
				shock(f, Vector3.ZERO, col, 1.8, 0.3)
		"back":                                          # the Bared Hand: what struck is struck back
			var by := w._view_of(int(p[3])) as Node3D
			var c := _chest(v)
			var f := at(w, c, 0.9)
			if by and is_instance_valid(by):
				streak(f, _chest(by), c, VOWS[8], 0.14, 0.26)
			flash(f, Vector3.ZERO, VOWS[8], 0.6, 0.22)
			bits(f, Vector3.ZERO, "spark", VOWS[8], 10, 0.05, 0.5, 2.4)
		"bulg":                                          # Gae Bulg: a spear of light driven through, and the barbs open in it
			var n := int(p[3])
			var by := w._view_of(int(p[4])) as Node3D
			var c := _chest(v)
			var from := _chest(by) if by and is_instance_valid(by) else c + Vector3.BACK * 2.0
			var dir := (c - from).normalized()
			var k := 0.7 + 0.12 * n
			var f := at(w, c, 2.2)
			streak(f, from - dir * 0.6, c + dir * 1.6 * k, Color(1.0, 0.85, 0.55), 0.34 * k, 0.3)
			streak(f, from, c + dir * 1.2 * k, RED, 0.6 * k, 0.42)
			flash(f, Vector3.ZERO, Color(1.0, 0.5, 0.25), 1.5 * k, 0.3)
			shock(f, Vector3.ZERO, RED, 3.0 * k, 0.45)
			for i in 5 + n * 2:                               # (the barbs)
				var b := (dir * 0.4 + Vector3(randf_range(-1, 1), randf_range(-0.8, 1.0), randf_range(-1, 1))).normalized()
				streak(f, c + b * 0.12, c + b * randf_range(0.7, 1.15) * k, Color(1.0, 0.3, 0.12), 0.1, randf_range(0.35, 0.6))
			bits(f, Vector3.ZERO, "chip", Color(0.35, 0.02, 0.02), 26, 0.07, 0.9, 3.6 * k, 9.0, 60.0, dir)
			bits(f, Vector3.ZERO, "spark", Color(1.0, 0.55, 0.2), 24, 0.05, 0.7, 4.5 * k, 3.0)
			light(f, Vector3.ZERO, Color(1.0, 0.45, 0.2), 4.0, 5.0, 0.5)
			SpellFx.sound(_snd(w, v), 9, "hit")
		"barb":
			var f := at(w, _chest(v), 1.2)
			flash(f, Vector3.ZERO, RED, 0.45, 0.25, 2.5)
			bits(f, Vector3.ZERO, "chip", Color(0.4, 0.02, 0.02), 10, 0.055, 0.8, 1.6, 9.0, 70.0)
		"struck":                                        # one of those a forsworn vow falls on
			var c := _chest(v)
			var f := at(w, c, 1.2)
			flash(f, Vector3.ZERO, Color(1.0, 0.5, 0.2), 0.9, 0.25)
			bits(f, Vector3.ZERO, "spark", GOLD, 18, 0.06, 0.6, 3.4, 4.0)
			bits(f, Vector3.ZERO, "smoke", Color(0.5, 0.1, 0.06), 6, 0.6, 0.7, 0.9)
		"forswear":                                      # the vow thrown down: it breaks on the ground like a wave
			var n := int(p[3])
			var f := at(w, feet, 3.2)
			crack(f, 0.75 + 0.05 * n, Color(1.0, 0.55, 0.15), 0.8)
			Remaster._wave_wall(f, GOLD, 0.4, 8.6, 1.1, 0.65)
			Remaster._wave_wall(f, RED, 0.3, 7.2, 0.7, 0.75, 0.1)
			shock(f, Vector3(0, 0.8, 0), GOLD, 6.0, 0.5)
			dust(f, Vector3(0, 0.2, 0), Color(0.45, 0.38, 0.3, 0.6), 20, 1.1, 1.4, 5.0)
			light(f, Vector3(0, 1, 0), GOLD, 6.0, 9.0, 0.6)
			SpellFx.sound(_snd(w, v), 18, "hit")
		"ruin":                                          # a vow broken: the gold on them shatters, and the dark closes in
			var c := _chest(v)
			var f := at(w, c, 2.4)
			bits(f, Vector3.ZERO, "star", GOLD, 26, 0.13, 1.0, 3.0, 7.0)
			for i in 6:
				var o := Vector3(randf_range(-0.45, 0.45), randf_range(-0.6, 0.7), randf_range(-0.45, 0.45))
				streak(f, c + o, c + o * 2.2 + Vector3.DOWN * 0.5, GOLD, 0.07, 0.45)
			shock(f, Vector3.ZERO, Color(0.5, 0.1, 0.12), 3.4, 0.6)
			var s := Remaster._smoke(f, 16, 1.5, Color(0.12, 0.05, 0.07, 0.65), 1.1, true)
			(s.process_material as ParticleProcessMaterial).gravity = Vector3(0, -0.4, 0)
			SpellFx.sound(_snd(w, v), 9, "cast")
		"kept":                                          # a vow fulfilled gives back what it took
			SpellFx.note_mine(v)
			SpellFx.play(int(SpellFx.effect(823).get("target", 0)), v, _tall(v))
			ogham(at(w, feet, 2.4), GOLD, 3.6, 2.0)
			SpellFx.sound(_snd(w, v), 8, "hit")
		"riastrad":                                      # the warp spasm: fire off the skin, the hero's light over the brow
			var secs := float(p[3]) / 1000.0
			var f := at(w, feet, secs + 0.8, v)
			f.name = "Riastrad"
			var burst := at(w, feet + Vector3(0, 1, 0), 1.6)
			for i in 3:
				shock(burst, Vector3.ZERO, RED, 5.0, 0.55, 0.12 * i)
			flash(burst, Vector3.ZERO, Color(1.0, 0.35, 0.15), 2.4, 0.4)
			Remaster._wave_wall(at(w, feet, 1.2), RED, 0.3, 4.0, 0.8, 0.6)
			bits(burst, Vector3.ZERO, "fire", RED, 24, 0.8, 0.7, 2.4, -2.0)
			var fl := Remaster._particles(f, 34, 0.7, Remaster._wflame_mat(Color(1.0, 0.16, 0.06)), 0.34, false)
			var pm := fl.process_material as ParticleProcessMaterial
			pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
			pm.emission_box_extents = Vector3(0.24, 0.7, 0.2)
			pm.emission_shape_offset = Vector3(0, 0.95, 0)
			pm.gravity = Vector3(0, 2.4, 0)
			pm.scale_curve = Remaster._curve([0.4, 1.0, 0.3])
			var brow := Remaster._billboard(f, Remaster._orb_mat(Color(1.0, 0.72, 0.35), 3.2, false), 0.55)
			brow.position = Vector3(0, _tall(v) * 1.24, 0)
			beam(f, feet + Vector3(0, _tall(v) * 1.2, 0), Color(1.0, 0.45, 0.2), 4.0, 0.35, 0.8)
			var l := Remaster._light(f, Color(1.0, 0.3, 0.12), 1.6, 4.5, 0.0, true)
			l.position = Vector3(0, 1.3, 0)
			f.get_tree().create_timer(secs).timeout.connect(func():
				if is_instance_valid(f):
					fl.emitting = false
					brow.queue_free()
					l.queue_free())
			SpellFx.sound(_snd(w, v), 7, "cast")
