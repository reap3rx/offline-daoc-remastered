extends RefCounted
## The Hammer-Heir's look (class 68, 25 Dec 2026; the server's Hammers.cs): his own hammer flies - end over end, out of his hand
## into his foe, and stands where it fell, hotter with every fist he lands, until it tears loose and flies home or he leaps to it.
##   "#HAMMER|throw|who|foe|x|y|z|ms|model"   "|home|who|x|y|z|ms|heat"   "|hand|who" (back without a flight)
##   "|leap|who|x|y|z|ms|heat"  "|slam|who|x|y|z|heat"  "|ring|who|x|y|z|heat|lying"  "|white|who|ms"
##   "|long|who|from|to|ms|model"  "|hit|foe|heat"  "|fist|foe|who|heat"  "|sparks|foe|heat"  "|state|who|out|heat|white"
const Fx := preload("res://game/combat/class_fx.gd")
const Remaster := preload("res://game/combat/spell_remaster.gd")
const BladeLight := preload("res://game/combat/blade_light.gd")
const HOT := [Color(1.0, 0.75, 0.45), Color(1.0, 0.6, 0.25), Color(1.0, 0.5, 0.16), Color(1.0, 0.45, 0.1), Color(1.0, 0.58, 0.2), Color(1.0, 0.85, 0.55)]
const STORM := Color(0.62, 0.82, 1.0)
static var out := {}                          # who -> their hammer in the world (Flying)


static func receive(w: Node, p: PackedStringArray) -> void:
	var v := w._view_of(int(p[2])) as Node3D
	match p[1]:
		"throw":
			_throw(w, v, int(p[2]), w._view_of(int(p[3])) as Node3D, _at(w, p, 4), int(p[7]) / 1000.0, int(p[8]))
		"home":
			_home(w, v, int(p[2]), _at(w, p, 3), int(p[6]) / 1000.0, int(p[7]))
		"hand":
			_in_hand(w, v, int(p[2]))
		"leap":
			_leap(w, v, int(p[2]), _at(w, p, 3), int(p[6]) / 1000.0)
		"slam":
			_in_hand(w, v, int(p[2]))
			_slam(w, v, _at(w, p, 3), int(p[6]))
		"ring":
			_ring(w, v, int(p[2]), _at(w, p, 3), int(p[6]), int(p[7]) > 0)
		"white":
			_white(w, v, int(p[3]) / 1000.0)
		"long":
			_long(w, v, int(p[2]), w._view_of(int(p[3])) as Node3D, w._view_of(int(p[4])) as Node3D, int(p[5]) / 1000.0, int(p[6]))
		"hit":
			struck(w, v, int(p[3]))
		"fist":
			_fist(w, v, w._view_of(int(p[3])) as Node3D, int(p[4]))
		"sparks":
			_sparks(w, v, int(p[3]))
		"state":
			_state(w, v, int(p[2]), int(p[3]) > 0, int(p[4]), int(p[5]) > 0)


static func _at(w: Node, p: PackedStringArray, i: int) -> Vector3:
	var at: Vector3 = w.scene_pos(float(p[i]), float(p[i + 1]), float(p[i + 2]))
	var h: float = Remaster._ground_at(at.x, at.z, at.y)
	if not is_nan(h) and absf(h - at.y) < 4.0:
		at.y = h
	return at


## The hammer itself, out of its owner's hand: it flies from place to place, or stands in the ground.
class Flying extends Node3D:
	var body: Node3D                          # the weapon (turning in here)
	var tip := Vector3.UP                     # its head, from the grip
	var from := Vector3.ZERO
	var to := Vector3.ZERO
	var to_who: Node3D = null                 # (someone moving: it follows)
	var aim := Vector3.ZERO                   # (where on them)
	var secs := 0.5
	var t := 0.0
	var arc := 0.0
	var spin := 22.0
	var turned := 0.0
	var flying := false
	var landed: Callable
	var trail: GPUParticles3D
	var heat := 0
	var ribbon: MeshInstance3D
	var was: Array[Vector3] = []
	var mark: MeshInstance3D                  # where it lies, for its owner (through whoever stands about it)
	var mine := false

	func _mark(on: bool) -> void:
		if not mine:
			return
		if mark == null and on:
			mark = MeshInstance3D.new()
			var q := QuadMesh.new()
			q.size = Vector2(0.34, 0.34)
			mark.mesh = q
			var m := ShaderMaterial.new()
			m.shader = load("res://game/combat/hammer_mark.gdshader")
			mark.material_override = m
			mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mark)
			mark.position = Vector3(0, 1.75, 0)
		if mark:
			mark.visible = on
			(mark.material_override as ShaderMaterial).set_shader_parameter("tint", HOT[clampi(heat, 0, 5)] if heat > 0 else Color(0.8, 0.88, 1.0))

	func fly(a: Vector3, b: Vector3, who: Node3D, on: Vector3, s: float, up: float, then: Callable) -> void:
		from = a
		to = b
		to_who = who
		aim = on
		secs = maxf(s, 0.05)
		arc = up
		t = 0.0
		landed = then
		flying = true
		was.clear()
		global_position = a
		_mark(false)
		if trail:
			trail.emitting = true

	func _process(dt: float) -> void:
		if flying:
			t = minf(t + dt / secs, 1.0)
			var b := to_who.global_position + aim if to_who and is_instance_valid(to_who) and to_who.is_inside_tree() else to
			var p := from.lerp(b, t) + Vector3(0, arc * 4.0 * t * (1.0 - t), 0)
			var way := b - from
			global_position = p
			turned += spin * dt
			if way.length() > 0.05:
				# end over end, along its flight, about its own middle
				var side := way.cross(Vector3.UP).normalized() if absf(way.normalized().y) < 0.98 else Vector3.RIGHT
				var basis_to := Basis(Quaternion(tip.normalized(), Vector3.UP))
				var size := body.scale
				body.basis = Basis(side, -turned) * basis_to * Basis.from_scale(size)
				body.position = -(body.basis * tip) * 0.55
			was.append(p)
			if was.size() > 11:
				was.remove_at(0)
			if t >= 1.0:
				flying = false
				if trail:
					trail.emitting = false
				if landed.is_valid():
					landed.call()
		elif not was.is_empty():
			was.remove_at(0)
		_draw_ribbon()

	func _draw_ribbon() -> void:
		if ribbon == null:
			return
		var im := ribbon.mesh as ImmediateMesh
		im.clear_surfaces()
		if was.size() < 3:
			return
		var cam := get_viewport().get_camera_3d()
		if cam == null:
			return
		ribbon.global_transform = Transform3D.IDENTITY
		im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for i in was.size():
			var x := i / float(was.size() - 1)
			var d := (was[mini(i + 1, was.size() - 1)] - was[maxi(i - 1, 0)])
			var s := d.cross(cam.global_position - was[i]).normalized() * (0.05 + 0.27 * x)
			im.surface_set_color(Color(1, 1, 1, x * x))
			im.surface_set_uv(Vector2(0, x)); im.surface_add_vertex(was[i] - s)
			im.surface_set_uv(Vector2(1, x)); im.surface_add_vertex(was[i] + s)
		im.surface_end()

	## Its head driven into the ground, its handle up and leaning back the way it came.
	func stand(at: Vector3, came: Vector3) -> void:
		flying = false
		global_position = at
		came.y = 0.0
		var lean := Vector3.DOWN
		if came.length() > 0.05:
			lean = (Vector3.DOWN + came.normalized() * 0.34).normalized()
		var size := body.scale
		body.basis = Basis(Quaternion(tip.normalized(), lean)) * Basis.from_scale(size)
		body.position = -(body.basis * tip) * 0.93
		_mark(true)


## The hammer taken out of `v`'s hand into the world; the one that is out already, if there is one.
static func _take(w: Node, v: Node3D, oid: int, model: int) -> Flying:
	var had = out.get(oid)
	if is_instance_valid(had) and had is Flying:
		return had
	var held := Fx.weapon_of(v) if v else []
	var f := Flying.new()
	var b: Node3D = null
	var size := Vector3.ONE
	if not held.is_empty():
		var h := held[1] as Node3D
		b = Node3D.new()
		b.name = String(h.name)                                     # ("Weapon_<model>": blade_light.gd knows it)
		for c in h.get_children():
			if String(c.name).begins_with("Brand_") or String(c.name) == "WeaponEffect" or not (c is Node3D):
				continue
			b.add_child(c.duplicate())
		size = h.global_basis.get_scale()
	else:
		b = WeaponModels.make(model)
		# (a weapon's own units are its bearer's skeleton's)
		var fig = (v.get("_model") if v is Player else v.get("model")) if v else null
		if fig is Node3D:
			for sk in (fig as Node3D).find_children("*", "Skeleton3D", true, false):
				size = (sk as Node3D).global_basis.get_scale()
	if b == null:
		b = Node3D.new()
	f.body = b
	w.add_child(f)
	f.add_child(b)
	b.scale = size
	f.tip = BladeLight.tip_of(b) if b.get_child_count() > 0 else Vector3(0, 0.8, 0)
	if f.tip.length() < 0.01:
		f.tip = Vector3(0, 0.8, 0)
	f.trail = Remaster._particles(f, 30, 0.45, Remaster._glow_mat("spark", HOT[1], 3.0), 0.06, false)
	(f.trail.process_material as ParticleProcessMaterial).gravity = Vector3(0, -2.0, 0)
	f.trail.local_coords = false
	f.ribbon = MeshInstance3D.new()
	f.ribbon.mesh = ImmediateMesh.new()
	f.ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.ribbon.top_level = true
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(0.75, 0.85, 1.0, 0.55)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.disable_fog = true
	f.ribbon.material_override = m
	f.add_child(f.ribbon)
	f.mine = oid == Server.me_oid
	out[oid] = f
	return f


## The hammer off his back and into his hand, before anything is done with it.
static func _draw(v: Node3D) -> void:
	load("res://game/combat/court_fx.gd").brandish(v)


static func _hand(v: Node3D) -> Vector3:
	var held := Fx.weapon_of(v)
	return (held[1] as Node3D).global_position if not held.is_empty() else v.global_position + Vector3(0, 1.3, 0)


static func _drop(oid: int) -> void:
	var f = out.get(oid)
	out.erase(oid)
	if is_instance_valid(f) and f is Flying:
		(f as Node).queue_free()


static func _set_out(v: Node3D, is_out: bool) -> void:
	if v and is_instance_valid(v) and v.has_method("set_hammer_out"):
		v.call("set_hammer_out", is_out)


static func _in_hand(w: Node, v: Node3D, oid: int) -> void:
	_drop(oid)
	_set_out(v, false)


# ================================================================ out
static func _throw(w: Node, v: Node3D, oid: int, foe: Node3D, spot: Vector3, secs: float, model: int) -> void:
	if not Fx.near(v):
		_set_out(v, true)
		return
	_draw(v)
	if v is Player:
		(v as Player).swing((v as Player).weapon_stance())
	elif v is Npc:
		(v as Npc).play_attack()
	var f := _take(w, v, oid, model)
	var a := _hand(v)
	_set_out(v, true)
	Fx.wav(v, "hammer_throw", 0.0)
	Fx.flash(Fx.at(w, a, 0.6), Vector3.ZERO, STORM, 0.7, 0.2)
	var chest := Fx._chest(foe) - foe.global_position if foe and is_instance_valid(foe) else Vector3(0, 1, 0)
	var b := foe.global_position if foe and is_instance_valid(foe) else spot
	f.fly(a, b + chest, foe, chest, secs, 0.25 + 0.04 * a.distance_to(b), func():
		if not is_instance_valid(f):
			return
		struck(w, foe, 2)
		# off its foe and into the ground
		f.spin = 14.0
		f.fly(f.global_position, spot, null, Vector3.ZERO, 0.2, 0.35, func():
			if not is_instance_valid(f):
				return
			f.stand(spot, spot - a)
			f.spin = 22.0
			Fx.wav(f, "hammer_land", 0.0)
			var g := Fx.at(w, spot, 3.0)
			Fx.crack(g, 0.36, Color(1.0, 0.6, 0.25), 0.6)
			Fx.dust(g, Vector3(0, 0.1, 0), Color(0.55, 0.47, 0.36, 0.7), 12, 0.75, 1.0, 2.0)
			Fx.rocks(g, Vector3(0, 0.1, 0), 12, 0.13, 3.6, 45.0)
			Fx.shock(g, Vector3(0, 0.3, 0), HOT[1], 2.2, 0.35)))


## Struck by the thrown iron: a hard white flash, sparks; hot, it splashes fire; at its hottest, lightning.
static func struck(w: Node, v: Node3D, heat: int) -> void:
	if not Fx.near(v):
		return
	var c := Fx._chest(v)
	var f := Fx.at(w, c, 1.6)
	var o := Fx.fore(f)
	var col: Color = HOT[clampi(heat, 0, 5)]
	Fx.flash(f, o, Color(1, 0.96, 0.88), 1.1 + 0.1 * heat, 0.14, 4.5)
	Fx.shock(f, o, col, 2.4 + 0.2 * heat, 0.34)
	Fx.bits(f, o, "spark", col, 18 + 4 * heat, 0.05, 0.55, 4.6, 7.0)
	if heat >= 3:
		Fx.bits(f, o, "fire", col, 12, 0.42, 0.45, 1.5, -1.5)
		Fx.light(f, o, col, 2.4, 4.0, 0.4)
	if heat >= 5:
		zap(f, c + o + Vector3(randf_range(-0.8, 0.8), 4.0, 0), c + o * 0.5, STORM, 0.12, 0.28)
	Fx.wav(v, "hammer_catch", -2.0, 0.85)


## A stroke of lightning: jagged, from here to there.
static func zap(f: Node3D, a: Vector3, b: Vector3, col: Color, wide: float, secs: float) -> void:
	var n := 7
	var last := a
	var off := a.distance_to(b) * 0.07
	for i in range(1, n + 1):
		var x := i / float(n)
		var p := a.lerp(b, x)
		if i < n:
			p += Vector3(randf_range(-off, off), randf_range(-off, off) * 0.5, randf_range(-off, off))
		Fx.streak(f, last - (p - last) * 0.12, p + (p - last) * 0.12, col, wide, secs * randf_range(0.7, 1.2))
		last = p


# ================================================================ and home
static func _home(w: Node, v: Node3D, oid: int, at: Vector3, secs: float, heat: int) -> void:
	if not Fx.near(v):
		_in_hand(w, v, oid)
		return
	var f := _take(w, v, oid, 0)
	_glow(f, heat)
	var g := Fx.at(w, at, 1.4)
	Fx.dust(g, Vector3(0, 0.1, 0), Color(0.55, 0.47, 0.36, 0.6), 8, 0.6, 0.8, 1.6)
	Fx.rocks(g, Vector3(0, 0.1, 0), 8, 0.1, 3.0, 40.0)
	Fx.wav(v, "hammer_home", 0.0)
	f.spin = 30.0
	f.fly(at + Vector3(0, 0.7, 0), v.global_position + Vector3(0, 1.35, 0), v, Vector3(0, 1.35, 0), secs, 0.3, func():
		if not is_instance_valid(v):
			_drop(oid)
			return
		_in_hand(w, v, oid)
		Fx.wav(v, "hammer_catch", 0.0)
		var c := Fx.at(w, _hand(v), 1.0)
		var col: Color = HOT[clampi(heat, 0, 5)]
		Fx.flash(c, Vector3.ZERO, col if heat else STORM, 0.8 + 0.1 * heat, 0.22)
		Fx.shock(c, Vector3.ZERO, col, 1.5, 0.3)
		Fx.bits(c, Vector3.ZERO, "spark", col, 10 + 4 * heat, 0.04, 0.5, 2.4, 4.0))


static func _leap(w: Node, v: Node3D, oid: int, to: Vector3, secs: float) -> void:
	if v == null or not is_instance_valid(v) or not v.is_inside_tree():
		return
	var from := v.global_position
	if v is Player and oid == Server.me_oid:
		(v as Player).leap_to(to, secs)
	elif v is Npc:
		(v as Npc).hop(to, secs)
	if not Fx.near(v):
		return
	Fx.wav(v, "hammer_throw", -3.0, 0.8)
	var g := Fx.at(w, from, 1.6)
	Fx.dust(g, Vector3(0, 0.1, 0), Color(0.55, 0.47, 0.36, 0.65), 12, 0.8, 0.9, 2.2)
	Fx.shock(g, Vector3(0, 0.4, 0), STORM, 2.6, 0.35)
	# the two of them called together: a thread of storm between hand and hammer
	var z := Fx.at(w, from, 1.0)
	zap(z, from + Vector3(0, 1.3, 0), to + Vector3(0, 0.7, 0), STORM, 0.1, secs)


static func _slam(w: Node, v: Node3D, at: Vector3, heat: int) -> void:
	var g := Fx.at(w, at, 4.0)
	if not Fx.near(g):
		return
	var col: Color = HOT[clampi(heat, 0, 5)]
	var k := 0.8 + 0.08 * heat
	Fx.crack(g, 0.95 * k, col if heat >= 2 else Color(0.7, 0.8, 1.0), 1.2)
	_wave(g, col if heat >= 2 else STORM, 7.5, 0.6)
	Fx.shock(g, Vector3(0, 0.7, 0), Color(1, 0.95, 0.85), 6.0 * k, 0.45)
	Fx.flash(g, Vector3(0, 0.5, 0), col, 2.4 * k, 0.24, 4.0)
	Fx.dust(g, Vector3(0, 0.1, 0), Color(0.55, 0.47, 0.36, 0.8), 26, 1.3, 1.4, 4.6)
	Fx.rocks(g, Vector3(0, 0.1, 0), 30, 0.24, 6.4, 50.0, 1.5)
	Fx.bits(g, Vector3(0, 0.4, 0), "spark", col, 34 + 6 * heat, 0.06, 0.9, 6.0, 8.0)
	Fx.light(g, Vector3(0, 0.9, 0), col, 4.0, 8.0, 0.6)
	if heat >= 3:
		Fx.bits(g, Vector3(0, 0.3, 0), "fire", col, 26, 0.7, 0.7, 4.0, -1.0, 80.0)
	if heat >= 5:
		for i in 4:
			var a := TAU * i / 4.0 + randf()
			zap(g, at + Vector3(cos(a) * 1.4, 6.5, sin(a) * 1.4), at + Vector3(cos(a) * 1.7, 0, sin(a) * 1.7), STORM, 0.2, 0.34)
	Fx.wav(g, "hammer_slam", 2.0)
	var pl = w.get("player")
	if pl is Player and pl.global_position.distance_to(at) < 9.0:
		pl.cam_shake = maxf(pl.cam_shake, 0.012 if v == pl else 0.007)


## A wave going out over the ground.
static func _wave(g: Node3D, col: Color, size: float, secs: float, delay := 0.0) -> void:
	var m := ShaderMaterial.new()
	m.shader = load("res://game/combat/ground_wave.gdshader")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("t", 0.0)
	var q := Remaster._ground_quad(g, size, m)
	q.position.y += 0.05
	var tw := q.create_tween()
	tw.tween_interval(maxf(delay, 0.001))
	tw.tween_method(func(x: float): m.set_shader_parameter("t", x), 0.0, 1.0, secs)
	tw.tween_callback(q.queue_free)


static func _ring(w: Node, v: Node3D, oid: int, at: Vector3, heat: int, lying: bool) -> void:
	var g := Fx.at(w, at, 3.4)
	if not Fx.near(g):
		return
	if not lying and v:
		_draw(v)
		if v is Player:
			(v as Player).swing((v as Player).weapon_stance())
		elif v is Npc:
			(v as Npc).play_attack()
	Fx.wav(g, "hammer_ring", 1.0)
	var col: Color = Color(1.0, 0.86, 0.5) if heat < 3 else HOT[clampi(heat, 0, 5)]
	for i in 3:
		_wave(g, col, 8.5, 0.62, 0.25 + 0.55 * i)
		g.get_tree().create_timer(0.25 + 0.55 * i).timeout.connect(func():
			if not is_instance_valid(g):
				return
			Fx.shock(g, Vector3(0, 0.8, 0), col, 5.4, 0.5)
			Fx.flash(g, Vector3(0, 0.6, 0), Color(1, 0.95, 0.8), 1.2, 0.2)
			Fx.bits(g, Vector3(0, 0.6, 0), "spark", col, 16, 0.05, 0.7, 4.4, 5.0)
			var f = out.get(oid)
			if lying and is_instance_valid(f) and f is Flying and not f.flying:      # (it shivers as it rings)
				var tw := (f as Node3D).create_tween()
				for k in 6:
					tw.tween_property(f, "rotation:z", (0.07 if k % 2 == 0 else -0.07) * (1.0 - k / 6.0), 0.03)
				tw.tween_property(f, "rotation:z", 0.0, 0.03))


static func _white(w: Node, v: Node3D, secs: float) -> void:
	if not Fx.near(v):
		return
	Fx.wav(v, "hammer_white", 0.0)
	var col: Color = HOT[5]
	var f := Fx.at(w, v.global_position, minf(secs, 2.4), v)
	Fx.beam(f, v.global_position, col, 6.0, 1.3, 0.6)
	Fx.swirl(f, Vector3(0, 1.0, 0), Color(1.0, 0.55, 0.18), 0.7, 2.0, 0.9, 4, 1.8, 0.12)
	_wave(f, Color(1.0, 0.6, 0.25), 5.0, 0.6)
	Fx.bits(f, Vector3(0, 0.8, 0), "fire", col, 26, 0.5, 0.7, 1.8, -2.5, 180.0, Vector3.UP, 0.5)
	Fx.bits(f, Vector3(0, 1.0, 0), "spark", col, 40, 0.05, 1.0, 3.6, 2.0)
	Fx.light(f, Vector3(0, 1.4, 0), Color(1.0, 0.65, 0.3), 4.0, 7.0, 0.9)


static func _long(w: Node, v: Node3D, oid: int, from: Node3D, to: Node3D, secs: float, model: int) -> void:
	if not Fx.near(v) or to == null:
		_set_out(v, true)
		return
	var first := from == v
	var a := from.global_position + Vector3(0, 1.1, 0) if from and is_instance_valid(from) else v.global_position + Vector3(0, 1.2, 0)
	if first:
		_draw(v)
		if v is Player:
			(v as Player).swing((v as Player).weapon_stance())
		elif v is Npc:
			(v as Npc).play_attack()
		a = _hand(v)
	var f := _take(w, v, oid, model)
	_set_out(v, true)
	_glow(f, 5)
	f.spin = 34.0
	var chest := Fx._chest(to) - to.global_position
	Fx.wav(v if first else f, "hammer_throw", -2.0, 1.15)
	zap(Fx.at(w, a, 0.8), a, to.global_position + chest, STORM, 0.09, 0.3)
	f.fly(a, to.global_position + chest, to, chest, secs, 0.2, func(): pass)


# ================================================================ fists and heat
static func _fist(w: Node, v: Node3D, by: Node3D, heat: int) -> void:
	if not Fx.near(v):
		return
	var c := Fx._chest(v)
	var f := Fx.at(w, c, 1.0)
	var o := Fx.fore(f)
	var col: Color = HOT[clampi(heat, 0, 5)]
	Fx.flash(f, o, col, 0.55, 0.13, 3.0)
	Fx.shock(f, o, Color(0.95, 0.9, 0.85), 1.1, 0.22)
	Fx.bits(f, o, "spark", col, 7, 0.035, 0.35, 2.6, 5.0)
	# the blow's heat goes to the hammer, wherever it lies
	for oid in out:
		if by and w._view_of(oid) == by and is_instance_valid(out[oid]):
			Fx.streak(f, c + o, (out[oid] as Node3D).global_position + Vector3(0, 0.5, 0), col, 0.06, 0.3)


static func _sparks(w: Node, v: Node3D, heat: int) -> void:
	if not Fx.near(v):
		return
	var c := Fx._chest(v)
	var f := Fx.at(w, c, 1.8)
	var o := Fx.fore(f)
	var k := 0.6 + 0.1 * heat
	Fx.flash(f, o, HOT[5], 1.7 * k, 0.2, 4.0)
	Fx.bits(f, o, "fire", HOT[4], 16 + 3 * heat, 0.55 * k, 0.55, 3.2, -1.0)
	Fx.bits(f, o, "spark", HOT[4], 26 + 8 * heat, 0.055, 0.9, 6.0, 7.0)
	Fx.shock(f, o, HOT[3], 3.6 * k, 0.4)
	Fx.light(f, o, HOT[3], 3.0, 5.0, 0.45)
	Fx.wav(v, "hammer_land", -4.0, 1.25)


static func _glow(f: Flying, heat: int) -> void:
	if f.heat == heat or f.body == null:
		return
	f.heat = heat
	BladeLight._turn(f.body, 0 if heat <= 0 else 13 if heat < 5 else 14)
	var m := f.ribbon.material_override as StandardMaterial3D
	if f.mark:
		f._mark(f.mark.visible)
	m.albedo_color = Color(0.75, 0.85, 1.0, 0.55) if heat <= 0 else Color(HOT[heat], 0.5 + 0.08 * heat)


static func _state(w: Node, v: Node3D, oid: int, is_out: bool, heat: int, white: bool) -> void:
	if oid == Server.me_oid:
		w.hammer = {"out": is_out, "heat": heat, "white": white, "at": Time.get_ticks_msec() if heat != int(w.hammer.get("heat", 0)) else int(w.hammer.get("at", 0))}
	var f = out.get(oid)
	if is_instance_valid(f) and f is Flying:
		if is_out:
			_glow(f, heat)
			if heat > 0 and not f.flying and Fx.near(f):
				var g := Fx.at(w, (f as Node3D).global_position, 1.0)
				Fx.flash(g, Vector3(0, 0.5, 0), HOT[clampi(heat, 0, 5)], 0.5 + 0.12 * heat, 0.25)
				Fx.bits(g, Vector3(0, 0.4, 0), "spark", HOT[clampi(heat, 0, 5)], 6 + 2 * heat, 0.04, 0.6, 2.0, 3.0)
	if not is_out:
		w._blade(oid, 0 if heat <= 0 else 13 if heat < 5 else 14)
