extends RefCounted
## The Warlock's look (class 59 made over, 25 Dec 2026; the server's Chambers.cs): the spirits it holds go round it, a hollow face
## each in the colour of its hex; loosed, one screams across to its foe. Loosed as its omen comes true it is a great deal bigger.
##   "#HEX|load|who|hex|omen"  "|omen|who|omen"  "|kept|who|hex|omen|hex|omen..."  "|loose|who|foe|hex|rank|true|omen|ms"
##   "|calling|who|foe|how many"            hex: 0 bite 1 worms 2 breath 3 debt 4 fetter 5 dread; omen: 1 strikes 2 casts 3 flees
const Fx := preload("res://game/combat/class_fx.gd")
const Remaster := preload("res://game/combat/spell_remaster.gd")
const SEIDR := Color(0.62, 0.42, 1.0)
const COLORS := [Color(0.5, 0.82, 1.0), Color(0.62, 0.95, 0.3), Color(0.95, 0.72, 0.25), Color(1.0, 0.18, 0.2), Color(0.82, 0.86, 1.0), Color(0.72, 0.35, 1.0)]
const NAMES := ["BITE", "WORMS", "BREATH", "DEBT", "THREAD", "DREAD"]
const OMENS := ["", "STRIKES", "CASTS", "FLEES"]
static var held := {}                         # who -> Spirits


static func receive(w: Node, p: PackedStringArray) -> void:
	var v := w._view_of(int(p[2])) as Node3D
	match p[1]:
		"load":
			_load(w, v, int(p[3]))
		"omen":
			_omen(w, v, int(p[3]))
		"kept":
			_kept(w, v, int(p[2]), p.slice(3))
		"loose":
			_loose(w, v, int(p[2]), w._view_of(int(p[3])) as Node3D, clampi(int(p[4]), 0, 5), int(p[5]), int(p[6]) > 0, int(p[8]) / 1000.0)
		"calling":
			_calling(w, v, int(p[4]))


static func wraith_mat(col: Color, energy := 1.6) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://game/combat/wraith.gdshader")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("seed", randf())
	return m


static func _face(parent: Node3D, col: Color, size: float, energy := 1.6) -> MeshInstance3D:
	return Remaster._billboard(parent, wraith_mat(col, energy), size)


## Those it holds, in a crown over its head.
class Spirits extends Node3D:
	var who: Node3D
	var faces: Array[MeshInstance3D] = []
	var hexes: Array[int] = []
	var t := randf() * 6.0
	var glow := {}

	func _process(dt: float) -> void:
		if who == null or not is_instance_valid(who) or not who.is_inside_tree():
			queue_free()
			return
		t += dt
		visible = who.visible
		global_position = who.global_position
		for i in faces.size():
			var f := faces[i]
			# in a crown over its head, never between the bearer's own eyes and the fight
			var a := (i - (faces.size() - 1) * 0.5) * 0.85 + 0.12 * sin(t * 0.9 + i)
			var yaw := (float(who.get("char_yaw")) if who is Player else who.rotation.y)
			var tall := Fx._tall(who)
			var at := Vector3(sin(a) * 0.72, tall - 0.16 + cos(a) * 0.62 + 0.05 * sin(t * 2.1 + i * 2.0), -0.22).rotated(Vector3.UP, yaw)
			f.position = f.position.lerp(at, minf(1.0, dt * 6.0))
			var m := f.material_override as ShaderMaterial
			m.set_shader_parameter("drift", Vector2(0.35 * sin(t * 1.3 + i), 1.0))
			var cam := get_viewport().get_camera_3d()
			if cam:
				m.set_shader_parameter("fade", smoothstep(0.7, 1.9, cam.global_position.distance_to(f.global_position)))
			m.set_shader_parameter("cry", 0.18 + 0.14 * sin(t * 3.0 + i * 1.7) + float(glow.get(i, 0.0)))

	func out_of(hex: int) -> Vector3:
		for i in hexes.size():
			if hexes[i] == hex:
				return faces[i].global_position
		return global_position + Vector3(0, 1.7, 0)


static func _kept(w: Node, v: Node3D, oid: int, p: PackedStringArray) -> void:
	var s = held.get(oid)
	if v == null or not is_instance_valid(v):
		return
	if not (is_instance_valid(s) and s is Spirits) or s.who != v:
		if is_instance_valid(s) and s is Spirits:
			(s as Node).queue_free()
		if p.size() < 2:
			held.erase(oid)
			return
		s = Spirits.new()
		s.who = v
		w.add_child(s)
		held[oid] = s
	var want: Array[int] = []
	for i in range(0, p.size() - 1, 2):
		want.append(clampi(int(p[i]), 0, 5))
	# what left goes; what came is added last
	var i := 0
	while i < s.hexes.size():
		if i >= want.size() or s.hexes[i] != want[i]:
			(s.faces[i] as Node).queue_free()
			s.faces.remove_at(i)
			s.hexes.remove_at(i)
		else:
			i += 1
	while s.hexes.size() < want.size():
		var h: int = want[s.hexes.size()]
		var f := _face(s, COLORS[h].lerp(COLORS[h] * COLORS[h], 0.55), 0.36 if s.who is Player else 0.5, 1.25)
		f.position = Vector3(0, 1.4, 0.4)
		f.scale = Vector3.ONE * 0.05
		f.create_tween().tween_property(f, "scale", Vector3.ONE, 0.45).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
		s.faces.append(f)
		s.hexes.append(h)


static func ring(f: Node3D, col: Color, size: float, secs: float, full := 1.0) -> void:
	var m := ShaderMaterial.new()
	m.shader = load("res://game/combat/seidr_ring.gdshader")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("t", 0.0)
	m.set_shader_parameter("full", full)
	var q := Remaster._ground_quad(f, size, m)
	q.position.y += 0.05
	var tw := q.create_tween()
	tw.tween_method(func(x: float): m.set_shader_parameter("t", x), 0.0, 1.0, secs)
	tw.tween_callback(q.queue_free)


static func _load(w: Node, v: Node3D, hex: int) -> void:
	if not Fx.near(v):
		return
	var col: Color = COLORS[clampi(hex, 0, 5)]
	var f := Fx.at(w, v.global_position, 2.2, v)
	ring(f, col.lerp(SEIDR, 0.45), 2.9, 1.5)
	Fx.swirl(f, Vector3(0, 0.95, 0), col, 0.62, 1.9, 0.8, 2, -1.3, 0.09)
	Fx.flash(f, Vector3(0, 1.5, 0), col, 0.9, 0.35, 2.5)
	Fx.light(f, Vector3(0, 1.4, 0), col, 1.6, 4.0, 0.7)
	Fx.wav(v, "hex_load", -4.0, [1.0, 0.89, 0.75, 1.12, 1.26, 0.67][clampi(hex, 0, 5)])


static func _omen(w: Node, v: Node3D, omen: int) -> void:
	if not Fx.near(v):
		return
	var f := Fx.at(w, v.global_position, 1.4, v)
	ring(f, SEIDR, 1.7, 0.9, 0.0)
	Fx.shock(f, Vector3(0, Fx._tall(v) * 0.92, 0), SEIDR, 1.0, 0.35)
	Fx.bits(f, Vector3(0, Fx._tall(v), 0), "star", SEIDR.lightened(0.3), 8, 0.07, 0.8, 0.7, -0.5)
	Fx.wav(v, "hex_omen", -5.0, [1.0, 0.8, 1.0, 1.25][clampi(omen, 0, 3)])


## One on its way: the face first, its smoke after it.
class Sent extends Node3D:
	var foe: Node3D
	var from := Vector3.ZERO
	var side := Vector3.ZERO
	var on := Vector3.ZERO
	var last := Vector3.ZERO
	var secs := 0.4
	var t := 0.0
	var face: MeshInstance3D
	var land: Callable

	func _process(dt: float) -> void:
		t = minf(t + dt / secs, 1.0)
		if foe and is_instance_valid(foe) and foe.is_inside_tree():
			last = foe.global_position + on
		var x := t * t * (1.6 - 0.6 * t)
		var p := from.lerp(last, x) + side * sin(t * PI)
		var way := p - global_position
		global_position = p
		var m := face.material_override as ShaderMaterial
		var cam := get_viewport().get_camera_3d()
		if cam and way.length() > 0.001:
			way = way.normalized()
			m.set_shader_parameter("drift", Vector2(-cam.global_basis.x.dot(way), cam.global_basis.y.dot(way) + 0.1))
		m.set_shader_parameter("cry", 0.3 + 0.7 * t)
		if t >= 1.0:
			set_process(false)
			land.call()
			queue_free()


static func _loose(w: Node, v: Node3D, oid: int, foe: Node3D, hex: int, rank: int, told: bool, secs: float) -> void:
	if foe == null or not is_instance_valid(foe) or not (Fx.near(foe) or Fx.near(v)):
		return
	var col: Color = COLORS[hex]
	var s = held.get(oid)
	var from: Vector3 = (s as Spirits).out_of(hex) if is_instance_valid(s) and s is Spirits else (v.global_position + Vector3(0, 1.6, 0) if v else foe.global_position)
	if v and is_instance_valid(v):
		SpellFx.hands_out(v)
		Fx.wav(v, "hex_loose", -2.0 if told else -5.0, 0.9 if told else 1.1)
		var g := Fx.at(w, from, 0.8)
		Fx.flash(g, Vector3.ZERO, col, 1.0 if told else 0.6, 0.25)
	var n := Sent.new()
	n.foe = foe
	n.from = from
	n.on = Fx._chest(foe) - foe.global_position
	n.last = foe.global_position + n.on
	n.secs = maxf(secs, 0.1)
	var way := n.last - from
	n.side = way.cross(Vector3.UP).normalized() * randf_range(-0.5, 0.5) + Vector3(0, 0.35, 0)
	n.face = _face(n, col, 1.7 if told else 0.95, 2.2 if told else 1.7)
	w.add_child(n)
	n.global_position = from
	var trail := Remaster._particles(n, 34 if told else 20, 0.5, Remaster._glow_mat("smoke", col, 0.75), 0.6 if told else 0.34, false)
	trail.local_coords = false
	n.land = func():
		if is_instance_valid(foe) and foe.is_inside_tree():
			struck(w, foe, hex, rank, told)
	if told:
		ring(Fx.at(w, foe.global_position, 2.0, foe), col.lerp(SEIDR, 0.35), 3.4, 1.3)


## The hex on its foe: each its own way of hurting, and told true, the spirit itself stands up out of it and screams.
static func struck(w: Node, v: Node3D, hex: int, rank: int, told: bool) -> void:
	if not Fx.near(v):
		return
	var col: Color = COLORS[hex]
	var c := Fx._chest(v)
	var tall := Fx._tall(v)
	var f := Fx.at(w, c, 2.6)
	var o := Fx.fore(f)
	var k := (1.35 if told else 0.8) * clampf(tall / 1.8, 0.8, 1.5)
	var feet := v.global_position - c
	Fx.flash(f, o, col.lightened(0.25), 1.2 * k, 0.22, 3.5)
	Fx.shock(f, o, col, 2.6 * k, 0.4)
	match hex:
		0:                                                    # Hel's Bite: the grave's cold
			Fx.bits(f, o, "star", col, 18 if told else 10, 0.13, 0.8, 2.6 * k, 1.0)
			Fx.bits(f, o, "smoke", Color(0.8, 0.93, 1.0), 10, 0.6 * k, 0.9, 1.2, 0.6)
			for i in 7 if told else 4:
				var a := TAU * i / 7.0 + randf() * 0.5
				Fx.streak(f, c + feet + Vector3(cos(a), 0, sin(a)) * 0.9 * k, c + feet + Vector3(cos(a) * 0.35, 1.5 * k, sin(a) * 0.35), col, 0.22, 0.5)
		1:                                                    # worms: green, and never still
			for i in 3:
				Fx.swirl(f, feet + Vector3(0, 0.35 + 0.45 * i, 0), col, 0.42 + 0.1 * i, 0.7, 0.9 + 0.2 * i, 2, 2.4 * (1 if i % 2 else -1), 0.12)
			Fx.bits(f, o, "smoke", Color(0.4, 0.62, 0.16), 14, 0.55 * k, 1.1, 1.0, -0.3)
			Fx.bits(f, o, "spark", col, 22, 0.05, 0.9, 2.0, 5.0)
		2:                                                    # the dragon's breath: out over the ground
			var g := Fx.at(w, v.global_position, 2.4)
			Fx.dust(g, Vector3(0, 0.3, 0), Color(0.62, 0.5, 0.16, 0.75), 26, 1.7 * k, 1.3, 3.8 * k)
			Fx.bits(g, Vector3(0, 0.5, 0), "fire", Color(1.0, 0.8, 0.2), 26, 0.8 * k, 0.8, 4.2 * k, -0.6, 85.0)
			Fx.bits(g, Vector3(0, 0.4, 0), "spark", col, 26, 0.06, 0.9, 5.0, 4.0, 85.0)
			load("res://game/combat/hammer_fx.gd")._wave(g, col, 7.0 if told else 5.2, 0.6)
		3:                                                    # what is owed: it comes back to who is owed
			var e := SpellFx.effect(662 if told else 704)
			Remaster.shrink = 0.7 * k
			SpellFx.play(int(e.get("target", 0)), v, tall)
			Remaster.shrink = 1.0
			for oid in held:
				var s = held[oid]
				if is_instance_valid(s) and s is Spirits and is_instance_valid(s.who) and s.who.global_position.distance_to(v.global_position) < 42.0:
					for i in 5 if told else 3:
						Fx.streak(f, c + Vector3(randf_range(-0.3, 0.3), randf_range(-0.4, 0.4), 0), s.who.global_position + Vector3(randf_range(-0.2, 0.2), 1.1, 0), col, 0.12, 0.45 + 0.1 * i)
					break
		4:                                                    # the thread: wound round, and drawn tight
			for i in 4:
				Fx.swirl(f, feet + Vector3(0, 0.4 + 0.35 * i, 0), Color(0.9, 0.93, 1.0), 0.95 - 0.12 * i, 0.12, 1.3 if told else 0.9, 1, 1.0, 0.05)
			if told:
				for i in 6:
					var a := TAU * i / 6.0
					Fx.streak(f, c + feet + Vector3(cos(a), 0.02, sin(a)) * 1.5, c + Vector3(0, 0.1, 0), Color(0.9, 0.93, 1.0), 0.07, 1.0)
			Fx.bits(f, o, "star", col, 12, 0.08, 0.9, 1.2, 0.5)
		5:                                                    # dread
			Fx.bits(f, o, "smoke", Color(0.35, 0.1, 0.55), 16, 0.8 * k, 1.1, 1.3, -0.4)
			Fx.bits(f, Vector3(0, tall * 0.4, 0) + o, "star", col.lightened(0.25), 12, 0.1, 0.9, 1.4, -0.6)
			Fx.shock(f, Vector3(0, tall * 0.35, 0) + o, col, 1.5 * k, 0.6, 0.12)
	SpellFx.sound(Fx._snd(w, v), [6, 9, 18, 9, 16, 27][hex], "hit")
	if not told:
		return
	Fx.wav(v, "hex_true", 0.0, [1.0, 0.84, 0.75, 0.94, 1.12, 0.67][hex])
	Fx.light(f, o, col, 3.5, 6.5, 0.8)
	var rise := _face(f, col, 1.4 * k, 2.4)
	rise.position = Vector3(0, tall * 0.3, 0) + o * 0.6
	var m := rise.material_override as ShaderMaterial
	var tw := rise.create_tween()
	tw.tween_property(rise, "scale", Vector3.ONE * 1.9, 0.55).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(rise, "position:y", tall * 0.3 + 1.15 * k, 0.75).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_method(func(x: float): m.set_shader_parameter("cry", x), 0.2, 1.0, 0.3)
	tw.parallel().tween_method(func(x: float): m.set_shader_parameter("fade", x), 1.0, 0.0, 0.5).set_delay(0.4)
	tw.tween_callback(rise.queue_free)


static func _calling(w: Node, v: Node3D, many: int) -> void:
	if not Fx.near(v):
		return
	var f := Fx.at(w, v.global_position, 3.6, v)
	Fx.wav(v, "hex_calling", 1.0)
	SpellFx.hands_out(v)
	ring(f, SEIDR, 8.0, 2.8)
	Fx.shock(f, Vector3(0, 1.2, 0), SEIDR, 6.0, 0.7)
	Fx.light(f, Vector3(0, 1.8, 0), SEIDR, 3.0, 9.0, 1.6)
	Fx.beam(f, v.global_position, SEIDR, 8.0, 1.6, 0.9)
	# the dead rise all about, look up, and go in
	for i in 9:
		var a := TAU * i / 9.0
		var d := _face(f, SEIDR.lerp(Color(0.6, 0.9, 1.0), randf()), 0.95, 1.5)
		d.position = Vector3(cos(a) * 3.0, -0.5, sin(a) * 3.0)
		var m := d.material_override as ShaderMaterial
		m.set_shader_parameter("fade", 0.0)
		var tw := d.create_tween()
		tw.tween_interval(0.05 * i + 0.001)
		tw.tween_method(func(x: float): m.set_shader_parameter("fade", x), 0.0, 1.0, 0.25)
		tw.parallel().tween_property(d, "position:y", 1.7, 0.7).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_method(func(x: float): m.set_shader_parameter("cry", x), 0.0, 1.0, 0.7)
		tw.tween_property(d, "position", Vector3(0, 1.8, 0), 0.5).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		tw.parallel().tween_method(func(x: float): m.set_shader_parameter("fade", x), 1.0, 0.0, 0.5)
		tw.tween_callback(d.queue_free)
