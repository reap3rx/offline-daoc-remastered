extends RefCounted
## The Banneret's look (Ryan, 25 Dec 2026: "if the Banneret used some sort of warhorn or shouting or something to direct the
## attacks mentioned, that would be cool"). A call: the horn at his lips and the sword up, the order over his head for all to
## read, the sword brought down on the spot - and the court is there in a fall of gold, under his banner. The server only says
## what happened (Banneret.cs):
##   "#COURT|call|lord|who|x|y|z"   who: 1 archers 2 shields 3 the chaplain 4 the vanguard
##   "#COURT|shout|lord|words"      "#COURT|decree|lord|which"  (0 lifted, 1 war, 2 mercy, 3 the wall)
##   "#COURT|flight|lord|x|y|z|archer|archer..."   "#COURT|wall|lord|x|y|z|heading|ms"
##   "#COURT|heal|whom|chaplain"    "#COURT|trample|foe|guardsman"
## The horns are ours (combat/sounds, pipeline/make_horns.py): each order has its own call.
const Fx := preload("res://game/combat/class_fx.gd")
const Remaster := preload("res://game/combat/spell_remaster.gd")
const BladeLight := preload("res://game/combat/blade_light.gd")
const GOLD := Color(1.0, 0.8, 0.36)
const HORNS := ["horn_decree", "horn_volley", "horn_wall", "horn_chaplain", "horn_vanguard"]
const DECREES := ["", "WAR", "MERCY", "THE WALL"]
const DECREE_COLORS := [GOLD, Color(1.0, 0.42, 0.18), Color(0.62, 1.0, 0.5), Color(0.5, 0.74, 1.0)]
static var _streams := {}


static func receive(w: Node, p: PackedStringArray) -> void:
	match p[1]:
		"call":
			_call(w, w._view_of(int(p[2])) as Node3D, int(p[3]), w.scene_pos(float(p[4]), float(p[5]), float(p[6])))
		"shout":
			shout(w, w._view_of(int(p[2])) as Node3D, p[3])
		"decree":
			_decree(w, w._view_of(int(p[2])) as Node3D, int(p[2]), int(p[3]))
		"flight":
			var from := []
			for i in range(6, p.size()):
				var a = w._view_of(int(p[i]))
				if a is Node3D:
					from.append(a)
					if a is Npc:                                      # (another arrow to the string)
						(a as Npc).get_tree().create_timer(0.3).timeout.connect(func():
							if is_instance_valid(a) and (a as Npc).visible:
								(a as Npc).bow_draw())
			_flight(w, w._view_of(int(p[2])) as Node3D, from, _ground(w.scene_pos(float(p[3]), float(p[4]), float(p[5]))))
		"wall":
			_wall(w, w._view_of(int(p[2])) as Node3D, _ground(w.scene_pos(float(p[3]), float(p[4]), float(p[5]))), int(p[7]) / 1000.0)
		"arrive":
			var kn = w._view_of(int(p[2]))
			if kn is Npc:
				arrive(w, kn)
		"heal":
			_heal(w, w._view_of(int(p[2])) as Node3D, w._view_of(int(p[3])) as Node3D)
		"trample":
			_trample(w, w._view_of(int(p[2])) as Node3D, w._view_of(int(p[3])) as Node3D)


static func _ground(at: Vector3) -> Vector3:
	var h: float = Remaster._ground_at(at.x, at.z, at.y)
	if not is_nan(h) and absf(h - at.y) < 4.0:
		at.y = h
	return at


# ================================================================ the horn, the order, the sword
static func horn(v: Node3D, which: int) -> void:
	var f := "res://game/combat/sounds/%s.wav" % HORNS[clampi(which, 0, HORNS.size() - 1)]
	if not _streams.has(f):
		_streams[f] = AudioStreamWAV.load_from_file(ProjectSettings.globalize_path(f)) if FileAccess.file_exists(f) else null
	if _streams[f] == null:
		return
	var a := AudioStreamPlayer3D.new()
	a.stream = _streams[f]
	a.bus = "Effects" if AudioServer.get_bus_index("Effects") >= 0 else "Master"
	a.unit_size = 12.0
	a.max_distance = 80.0
	a.pitch_scale = randf_range(0.985, 1.015)
	a.position = Vector3(0, 1.7, 0)
	v.add_child(a)
	a.play()
	a.finished.connect(a.queue_free)


static func _call(w: Node, v: Node3D, who: int, spot: Vector3) -> void:
	if not is_instance_valid(v) or not v.is_inside_tree():
		return
	horn(v, who)
	w.court_due = [Time.get_ticks_msec(), who]
	if not Fx.near(v):
		return
	var to := spot + Vector3(0, 0.8, 0) - (v.global_position + Vector3(0, 1.4, 0))
	pose(v, to, true)
	_sound_rings(w, v, to)
	await v.get_tree().create_timer(0.5).timeout
	if not is_instance_valid(v) or not v.is_inside_tree():
		return
	# the sword comes down on the spot: the light runs from its point to where it points
	var tip := Fx.tip_at(v)
	var f := Fx.at(w, tip, 1.4)
	Fx.flash(f, Vector3.ZERO, GOLD, 0.8, 0.25)
	Fx.streak(f, tip, tip + (spot + Vector3(0, 0.6, 0) - tip).limit_length(9.0), GOLD, 0.16, 0.4)
	var ahead := (to * Vector3(1, 0, 1)).normalized()         # (the banner off to the side: never between you and your camera)
	if who == 1 or who == 4:
		var g := Fx.at(w, _ground(spot), 1.8)
		_mark(g, GOLD, 5.2 if who == 1 else 2.6, 1.6)
	elif who == 3:
		banner(w, _ground(v.global_position + ahead * 0.9 + ahead.cross(Vector3.UP) * 3.4), 7.0, 2)
	if who == 1:
		banner(w, _ground(v.global_position + ahead * 0.4 + ahead.cross(Vector3.UP) * 3.4), 5.4, 1)


## The sword up and then down along `to` (world), a horn at the lips meanwhile.
static func pose(v: Node3D, to: Vector3, with_horn: bool) -> void:
	var fig = v.get("_model") if v is Player else v.get("model")
	if not (fig is Fig3Figure):
		return
	brandish(v)
	Fx.raise(v)
	(fig as Fig3Figure).raise_point(to.normalized(), with_horn)


## The sword drawn for it, if it is put away.
static func brandish(v: Node3D) -> void:
	if v is Player:
		(v as Player).brandish(2.2)
	elif v is Npc and v.state:
		v.state.combat_until = maxi(v.state.combat_until, Time.get_ticks_msec() + 2500)
		v.state.fighting = true
		if not bool(v.get("_weapons_drawn")):
			v.call("_hang_weapons", true)


## The call going out: rings of it opening from the horn's mouth.
static func _sound_rings(w: Node, v: Node3D, to: Vector3) -> void:
	var ahead := (to * Vector3(1, 0, 1)).normalized()
	var f := Fx.at(w, v.global_position + Vector3(0, Fx._tall(v) * 1.02, 0) + ahead * 0.75, 1.6, null)
	var o := Vector3.ZERO
	for i in 3:
		Fx.shock(f, o, Color(0.95, 0.8, 0.45), 0.55 + 0.4 * i, 0.5, 0.1 + 0.16 * i)


static func shout(w: Node, v: Node3D, words: String) -> void:
	if not is_instance_valid(v) or not v.is_inside_tree() or not Fx.near(v):
		return
	var old = v.get_node_or_null("Order")
	if old:
		old.name = "OrderOld"
		old.queue_free()
	var l := Label3D.new()
	l.name = "Order"
	l.text = words.to_upper()
	l.font = UiArt.font()
	l.font_size = 72
	l.outline_size = 18
	l.pixel_size = 0.0028
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.render_priority = 6
	l.outline_render_priority = 5
	l.modulate = Color(1.0, 0.9, 0.6, 0.0)
	l.outline_modulate = Color(0.24, 0.08, 0.02, 0.0)
	v.add_child(l)
	var y := Fx._tall(v) + 0.62
	l.position = Vector3(0, y - 0.15, 0)
	l.scale = Vector3.ONE * 0.6
	var tw := l.create_tween()
	tw.tween_property(l, "scale", Vector3.ONE, 0.16).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tw.parallel().tween_property(l, "modulate:a", 1.0, 0.08)
	tw.parallel().tween_property(l, "outline_modulate:a", 0.9, 0.08)
	tw.parallel().tween_property(l, "position:y", y, 0.2)
	tw.tween_interval(1.25)
	tw.tween_property(l, "modulate:a", 0.0, 0.35)
	tw.parallel().tween_property(l, "outline_modulate:a", 0.0, 0.3)
	tw.parallel().tween_property(l, "position:y", y + 0.25, 0.35)
	tw.tween_callback(l.queue_free)


# ================================================================ marks and banners
static func _shader_mat(path: String, args: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://game/combat/%s.gdshader" % path)
	for k in args:
		m.set_shader_parameter(k, args[k])
	return m


## A mark of command on the ground: two rings, and four swords laid point to point.
static func _mark(f: Node3D, col: Color, size: float, secs: float) -> void:
	var m := _shader_mat("command_ring", {"tint": col, "t": 0.0})
	var q := Remaster._ground_quad(f, size, m)
	q.position.y += 0.04
	Remaster._conform(q as MeshInstance3D, 0.06)
	var tw := q.create_tween()
	tw.tween_method(func(x: float): m.set_shader_parameter("t", x), 0.0, 1.0, secs)
	tw.tween_callback(q.queue_free)


## His banner, driven into the ground: it drops out of the light, the cloth takes the wind, and it goes as it came.
static func banner(w: Node, at: Vector3, secs: float, device := 0) -> void:
	var f := Fx.at(w, at, secs + 0.6)
	var stand := Node3D.new()
	f.add_child(stand)
	var cam := f.get_viewport().get_camera_3d()
	if cam:                                                 # (its face toward whoever looks on, a little aside)
		var d := cam.global_position - at
		stand.rotation.y = atan2(d.x, d.z) + 0.35
	var pole := MeshInstance3D.new()
	var cy := CylinderMesh.new()
	cy.top_radius = 0.022
	cy.bottom_radius = 0.028
	cy.height = 3.3
	cy.radial_segments = 8
	pole.mesh = cy
	pole.position.y = 1.5
	pole.material_override = _plain(Color(0.33, 0.2, 0.1), 0.0, 0.8)
	stand.add_child(pole)
	var gold := _plain(Color(0.95, 0.72, 0.28), 0.9, 0.3)
	var point := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.05
	cone.height = 0.24
	cone.radial_segments = 4
	point.mesh = cone
	point.position.y = 3.27
	point.material_override = gold
	stand.add_child(point)
	var bar := MeshInstance3D.new()
	var cb := CylinderMesh.new()
	cb.top_radius = 0.016
	cb.bottom_radius = 0.016
	cb.height = 1.1
	cb.radial_segments = 6
	bar.mesh = cb
	bar.rotation.z = PI * 0.5
	bar.position = Vector3(0, 3.02, 0.03)
	bar.material_override = gold
	stand.add_child(bar)
	var cloth := MeshInstance3D.new()
	var qm := PlaneMesh.new()
	qm.orientation = PlaneMesh.FACE_Z
	qm.size = Vector2(1.0, 1.55)
	qm.subdivide_depth = 14
	qm.subdivide_width = 8
	cloth.mesh = qm
	cloth.position = Vector3(0, 2.235, 0.05)
	cloth.material_override = _shader_mat("banner_cloth", {"device": device, "seed": randf() * 6.0})
	stand.add_child(cloth)
	stand.position.y = 1.5
	stand.scale = Vector3(0.2, 1.0, 0.2)
	var tw := stand.create_tween()
	tw.tween_property(stand, "position:y", -0.12, 0.2).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.parallel().tween_property(stand, "scale", Vector3.ONE, 0.18)
	tw.tween_callback(func():
		Fx.dust(f, Vector3(0, 0.1, 0), Color(0.6, 0.5, 0.38, 0.6), 8, 0.6, 0.9, 1.5)
		Fx.shock(f, Vector3(0, 0.25, 0), GOLD, 1.8, 0.35)
		Fx.bits(f, Vector3(0, 2.2, 0), "spark", GOLD, 18, 0.045, 0.9, 1.2, 0.6, 180.0, Vector3.UP, 0.5))
	tw.tween_interval(maxf(0.2, secs - 0.4))
	tw.tween_callback(func(): Fx.bits(f, Vector3(0, 1.9, 0), "spark", GOLD, 26, 0.05, 0.9, 0.8, -1.0, 180.0, Vector3.UP, 0.7))
	tw.tween_property(stand, "scale", Vector3(0.02, 1.0, 0.02), 0.22)
	Fx.beam(f, at, GOLD, 6.0, 0.7, 0.5)


static func _plain(col: Color, metal: float, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = metal
	m.roughness = rough
	return m


# ================================================================ they come, they go
static func arrive(w: Node, v: Npc) -> void:
	if not Fx.near(v):
		return
	var f := Fx.at(w, v.global_position, 1.6)
	Fx.beam(f, v.global_position, GOLD, 4.2, 0.95, 0.5)
	Fx.flash(f, Vector3(0, 1.0, 0) + Fx.fore(f, 0.3), GOLD, 1.3, 0.26, 1.8)
	Fx.bits(f, Vector3(0, 0.9, 0), "spark", GOLD, 14, 0.045, 0.8, 1.3, -0.8, 180.0, Vector3.UP, 0.45)
	Fx.dust(f, Vector3(0, 0.08, 0), Color(0.62, 0.53, 0.4, 0.45), 5, 0.55, 0.8, 1.2)
	var due: Array = w.court_due
	if due.size() == 2 and int(due[1]) == 4 and Time.get_ticks_msec() - int(due[0]) < 2500:
		_dust_trail(w, v)                                    # (the charge raises the dust)


static func _dust_trail(w: Node, v: Npc) -> void:
	var f := Fx.at(w, v.global_position, 4.0, v)
	var p := Remaster._particles(f, 22, 0.9, Remaster._smoke_dark_mat(Color(0.40, 0.38, 0.34, 0.34)), 0.7, false)
	p.position = Vector3(0, 0.15, 0)
	p.local_coords = false
	var pm := p.process_material as ParticleProcessMaterial
	pm.direction = Vector3.UP
	pm.spread = 60.0
	pm.initial_velocity_min = 0.3
	pm.initial_velocity_max = 0.9
	pm.gravity = Vector3(0, 0.2, 0)
	pm.scale_curve = Remaster._curve([0.3, 0.9, 1.2, 0.0])


static func depart(w: Node, pos: Vector3) -> void:
	var f := Fx.at(w, pos, 1.6)
	Fx.flash(f, Vector3(0, 1.0, 0), GOLD, 1.5, 0.3, 1.8)
	Fx.bits(f, Vector3(0, 0.95, 0), "spark", GOLD, 24, 0.05, 1.1, 0.8, -1.4, 180.0, Vector3.UP, 0.55)


# ================================================================ the archers
static var _arrow: ArrayMesh = null

static func _arrow_mesh() -> ArrayMesh:
	if _arrow:
		return _arrow
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tube := func(z0: float, r0: float, z1: float, r1: float, c: Color):
		for i in 5:
			var a := TAU * i / 5.0
			var b := TAU * (i + 1) / 5.0
			var q := [Vector3(cos(a) * r0, sin(a) * r0, z0), Vector3(cos(b) * r0, sin(b) * r0, z0), Vector3(cos(b) * r1, sin(b) * r1, z1), Vector3(cos(a) * r1, sin(a) * r1, z1)]
			for k in [0, 1, 2, 0, 2, 3]:
				st.set_color(c)
				st.add_vertex(q[k])
	tube.call(0.0, 0.008, -0.68, 0.008, Color(0.45, 0.3, 0.16))
	tube.call(-0.68, 0.02, -0.78, 0.0, Color(0.75, 0.78, 0.82))
	for i in 3:
		var a := TAU * i / 3.0
		var o := Vector3(cos(a), sin(a), 0)
		var q := [o * 0.006 + Vector3(0, 0, -0.02), o * 0.045 + Vector3(0, 0, 0.02), o * 0.045 + Vector3(0, 0, -0.1), o * 0.006 + Vector3(0, 0, -0.16)]
		for k in [0, 1, 2, 0, 2, 3]:
			st.set_color(Color(0.92, 0.88, 0.8) if i else Color(0.8, 0.14, 0.1))
			st.add_vertex(q[k])
	st.generate_normals()
	_arrow = st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.emission_enabled = true
	m.emission = Color(1.0, 0.75, 0.35)
	m.emission_energy_multiplier = 0.12
	_arrow.surface_set_material(0, m)
	return _arrow


class Volley extends Node3D:
	var shafts := []                         # [node, from, top, to, delay, landed, tail]
	var t := 0.0
	var world: Node
	const FLY := 0.56

	func _process(dt: float) -> void:
		t += dt
		for s in shafts:
			var x := clampf((t - float(s[4])) / FLY, 0.0, 1.0)
			var n := s[0] as Node3D
			if x <= 0.0 or bool(s[5]):
				continue
			n.visible = true
			var a: Vector3 = s[1]
			var b: Vector3 = s[2]
			var c: Vector3 = s[3]
			var p := a.lerp(b, x).lerp(b.lerp(c, x), x)
			var d := (b - a).lerp(c - b, x)
			n.global_position = p
			if d.length() > 0.01 and absf(d.normalized().y) < 0.999:
				n.look_at(p + d, Vector3.UP)
			if x >= 1.0:
				s[5] = true
				(s[6] as Node3D).visible = false
				# (its head in the ground, its feathers up)
				n.global_position = c - d.normalized() * 0.52
				var f := Fx.at(world, c, 1.0)
				Fx.bits(f, Vector3(0, 0.05, 0), "spark", Color(1.0, 0.78, 0.4), 5, 0.035, 0.35, 2.2, 6.0)
				if randf() < 0.6:
					Fx.dust(f, Vector3(0, 0.05, 0), Color(0.6, 0.5, 0.38, 0.55), 4, 0.4, 0.6, 1.0)
		if t > 3.4:
			queue_free()
		elif t > 2.8:
			for s in shafts:
				(s[0] as Node3D).scale = Vector3.ONE * maxf(0.01, (3.4 - t) / 0.6)


## A flight: four arrows from each bow, up and over, raining about the spot.
static func _flight(w: Node, lord: Node3D, from: Array, spot: Vector3) -> void:
	if not is_instance_valid(lord) or not Fx.near(lord):
		return
	if from.is_empty():
		from = [lord]
	var v := Volley.new()
	v.world = w
	w.add_child(v)
	var tail_mat := _shader_mat("arrow_tail", {"tint": Color(1.0, 0.8, 0.45)})
	for a in from:
		var bow: Vector3 = (a as Node3D).global_position + Vector3(0, 1.45, 0)
		for i in 4:
			var r := sqrt(randf()) * 2.1
			var ang := randf() * TAU
			var to := _ground(spot + Vector3(cos(ang) * r, 0, sin(ang) * r))
			var top := bow.lerp(to, 0.5) + Vector3(0, 2.6 + bow.distance_to(to) * 0.42, 0)
			var n := MeshInstance3D.new()
			n.mesh = _arrow_mesh()
			n.visible = false
			n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			v.add_child(n)
			var tail := MeshInstance3D.new()
			var tq := QuadMesh.new()
			tq.size = Vector2(0.07, 1.9)
			tail.mesh = tq
			tail.material_override = tail_mat
			tail.rotation = Vector3(PI * 0.5, 0, 0)
			tail.position = Vector3(0, 0, 0.75)
			tail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			n.add_child(tail)
			var tail2 := tail.duplicate() as MeshInstance3D
			tail2.rotation = Vector3(PI * 0.5, 0, PI * 0.5)
			tail.add_child(tail2)
			tail2.transform = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3.ZERO)
			v.shafts.append([n, bow, top, to, randf() * 0.09, false, tail])
	var snd: CharacterSounds = Fx._snd(w, from[0])
	if snd and snd.has_method("bow_shot"):
		snd.call("bow_shot")


# ================================================================ the shields
static func _wall(w: Node, lord: Node3D, spot: Vector3, secs: float) -> void:
	if not is_instance_valid(lord) or not Fx.near(lord):
		return
	var out := spot - lord.global_position
	out.y = 0.0
	out = out.normalized() if out.length() > 0.05 else Vector3.FORWARD
	banner(w, _ground(spot - out * 1.0 + out.cross(Vector3.UP) * 1.9), secs - 0.2, 3)
	var f := Fx.at(w, spot, secs + 0.5)
	f.rotation.y = atan2(out.x, out.z)
	# the light that stands before their shields: a bowed screen of it
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var last := []
	for i in 33:
		var x := i / 32.0
		var a := (x - 0.5) * 1.35
		var c := Vector3(sin(a) * 3.0, 0, cos(a) * 3.0 - 2.25)
		var now := [[c + Vector3(0, -0.25, 0), Vector2(x, 1)], [c + Vector3(0, 2.35, 0), Vector2(x, 0)]]
		if not last.is_empty():
			for q in [last[0], last[1], now[1], last[0], now[1], now[0]]:
				st.set_uv(q[1])
				st.add_vertex(q[0])
		last = now
	var screen := MeshInstance3D.new()
	screen.mesh = st.commit()
	var m := _shader_mat("shield_wall", {"tint": Color(0.72, 0.85, 1.0), "edge": GOLD, "t": 0.0, "life": secs})
	screen.material_override = m
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.add_child(screen)
	var tw := screen.create_tween()
	tw.tween_method(func(x: float): m.set_shader_parameter("t", x), 0.0, secs, secs)
	tw.tween_callback(screen.queue_free)
	# they set their feet, and it is felt
	Fx.shock(f, Vector3(0, 0.9, 0.6), GOLD, 4.6, 0.45)
	Fx.dust(f, Vector3(0, 0.1, 0.5), Color(0.6, 0.52, 0.4, 0.7), 16, 0.9, 1.1, 3.0)
	Fx.light(f, Vector3(0, 1.4, 0.9), Color(0.8, 0.88, 1.0), 2.0, 5.0, 1.0)
	SpellFx.sound(Fx._snd(w, lord), 18, "hit")


# ================================================================ the chaplain
static func _heal(w: Node, v: Node3D, by: Node3D) -> void:
	if not Fx.near(v):
		return
	var pale := Color(1.0, 0.93, 0.68)
	var feet := v.global_position
	var f := Fx.at(w, feet, 1.8, v)
	Fx.beam(f, feet, pale, 5.0, 0.9, 0.7)
	Fx.swirl(f, Vector3(0, 0.95, 0), pale, 0.5, 1.8, 0.8, 2, 1.2, 0.07)
	Fx.bits(f, Vector3(0, 0.6, 0), "star", pale, 10, 0.09, 1.0, 0.8, -1.2, 60.0, Vector3.UP, 0.4)
	Fx.light(f, Vector3(0, 1.3, 0), pale, 1.6, 3.5, 0.7)
	_mark(f, pale, 1.9, 0.9)
	if by and is_instance_valid(by) and by != v:
		Fx.streak(f, by.global_position + Vector3(0, 1.7, 0), v.global_position + Vector3(0, 1.1, 0), pale, 0.09, 0.4)
	SpellFx.sound(Fx._snd(w, v), 2, "hit")


# ================================================================ the vanguard
static func _trample(w: Node, v: Node3D, by: Node3D) -> void:
	if not Fx.near(v):
		return
	var c := Fx._chest(v)
	var f := Fx.at(w, c, 1.8)
	var o := Fx.fore(f)
	var along := Vector3.FORWARD
	if by and is_instance_valid(by):
		along = by.global_basis.z.normalized()
	Fx.flash(f, o, Color(1.0, 0.86, 0.6), 1.3, 0.16, 4.0)
	Fx.shock(f, o, GOLD, 2.6, 0.36)
	var side := along.cross(Vector3.UP).normalized()
	Fx.streak(f, c + o + side * 0.95 + Vector3(0, 0.7, 0), c + o - side * 0.95 - Vector3(0, 0.55, 0), Color(1.0, 0.9, 0.7), 0.17, 0.24)
	Fx.bits(f, o, "spark", Color(1.0, 0.8, 0.45), 22, 0.05, 0.55, 5.0, 7.0)
	Fx.dust(f, Vector3(0, 0.15, 0) + v.global_position - c, Color(0.58, 0.5, 0.38, 0.75), 12, 0.95, 1.0, 2.6)
	SpellFx.sound(Fx._snd(w, v), 18, "hit")


# ================================================================ the decrees
static func _decree(w: Node, v: Node3D, oid: int, which: int) -> void:
	if not is_instance_valid(v) or not v.is_inside_tree():
		return
	which = clampi(which, 0, 3)
	if which == 0:
		w._blade(oid, 0)
		return
	horn(v, 0)
	w._blade(oid, 9 + which)
	if not Fx.near(v):
		return
	brandish(v)
	Fx.raise(v)
	var col: Color = DECREE_COLORS[which]
	var f := Fx.at(w, v.global_position, 2.4, v)
	await v.get_tree().create_timer(0.16).timeout
	if not is_instance_valid(v) or not is_instance_valid(f) or not v.is_inside_tree():
		return
	var tip := Fx.tip_at(v)
	Fx.beam(f, tip, col, 6.0, 0.7, 0.6)
	Fx.flash(f, tip - f.global_position, col.lightened(0.3), 1.2, 0.3)
	_mark(f, col, 7.0, 1.5)
	Fx.shock(f, Vector3(0, 0.9, 0), col, 5.0, 0.6)
	Fx.light(f, Vector3(0, 2.0, 0), col, 2.6, 7.0, 0.8)
	match which:
		1:
			Fx.bits(f, Vector3(0, 1.0, 0), "spark", col, 34, 0.05, 1.0, 3.4, 2.0)
		2:
			Fx.swirl(f, Vector3(0, 1.0, 0), col, 0.9, 2.2, 1.0, 3, 1.2, 0.1)
			Fx.bits(f, Vector3(0, 0.5, 0), "star", col, 18, 0.1, 1.2, 1.2, -1.0, 70.0, Vector3.UP, 0.9)
		3:
			Fx.shock(f, Vector3(0, 0.9, 0), col, 3.2, 0.5, 0.12)
			Fx.bits(f, Vector3(0, 0.9, 0), "star", col.lightened(0.3), 16, 0.09, 1.0, 1.0, 0.4, 180.0, Vector3.UP, 0.8)
