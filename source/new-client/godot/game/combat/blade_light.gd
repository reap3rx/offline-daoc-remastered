extends RefCounted
## The magics on a weapon of our own classes (the server's "#BLADE|whose|which"): what a Caliburn's blade gives next, the mist on
## a Veilblade's, the oath on a Geisbound's spear. (Ryan, 25 Dec: "giving it one of the in-game glows that we had made for
## weapon effects ... they only stay on the blade, rather than turning the hilt and everything else the shaded color".) They are
## the remastered weapon effects (SpellRemaster) on the business end alone - flame, frost, blood - and new ones made the same
## way for stone, gale and dreams. Each is made once for a weapon and then lit and put out: the turn passes at every blow.
const Remaster := preload("res://game/combat/spell_remaster.gd")
## stone, flame, frost, gale, blood, dreams (1 .. 6), a Veilblade's mist (7), a Geisbound's oath (8), the riastrad (9), a
## Banneret's decree: war, mercy, the wall (10 .. 12); a Hammer-Heir's iron hot and white-hot (13, 14)
const COLORS := [Color(0, 0, 0), Color(0.95, 0.66, 0.3), Color(1.0, 0.42, 0.1), Color(0.5, 0.82, 1.0), Color(0.78, 1.0, 0.86), Color(1.0, 0.12, 0.18),
		Color(0.85, 0.45, 1.0), Color(0.62, 0.95, 0.9), Color(1.0, 0.8, 0.36), Color(1.0, 0.16, 0.06),
		Color(1.0, 0.55, 0.2), Color(0.7, 1.0, 0.5), Color(0.55, 0.78, 1.0), Color(1.0, 0.45, 0.12), Color(1.0, 0.82, 0.5)]
const NAMES := ["", "STONE", "FLAME", "FROST", "GALE", "BLOOD", "DREAMS"]
const WARDS := ["", "ABSORBS", "BURNS BACK", "SLOWS", "TURNS BLOWS", "HEALS", "DAZES"]


## Light magic on the weapon in hand among these (Player / Npc's hung weapons); 0: none.
static func light(held: Array, magic: int) -> void:
	for a in held:
		if not is_instance_valid(a) or not (a is BoneAttachment3D) or not String((a as BoneAttachment3D).bone_name).ends_with("Held"):
			continue
		for h in (a as Node).get_children():
			if h is Node3D and String(h.name).begins_with("Weapon_"):
				_turn(h as Node3D, magic)


static func _turn(h: Node3D, magic: int) -> void:
	var want := "Brand_%d" % magic
	var found := false
	for c in h.get_children():
		var nm := String(c.name)
		if nm.begins_with("Brand_"):
			_set_on(c as Node3D, nm == want)
			found = found or nm == want
		elif nm == "WeaponEffect":
			(c as Node3D).visible = magic <= 0                 # (its own glow gives way)
	if magic > 0 and not found:
		_make(h, magic)


static func _set_on(fx: Node3D, on: bool) -> void:
	if bool(fx.get_meta("on", true)) == on:
		return
	fx.set_meta("on", on)
	for c in fx.find_children("*", "", true, false):
		if c is GPUParticles3D:
			(c as GPUParticles3D).emitting = on                # (what's in the air finishes: the last magic trails off)
		elif c is OmniLight3D or c is MeshInstance3D:
			(c as Node3D).visible = on
			c.set_process(on)


static func _make(h: Node3D, magic: int) -> void:
	var pts := WeaponModels._blade_points(h, 7)
	if pts.is_empty():
		return
	var fx := Node3D.new()
	fx.name = "Brand_%d" % magic
	h.add_child(fx)
	_build.call_deferred(h, fx, magic, pts)


static func _build(h: Node3D, fx: Node3D, magic: int, pts: PackedVector3Array) -> void:
	if not is_instance_valid(h) or not is_instance_valid(fx) or not fx.is_inside_tree():
		return
	var col: Color = COLORS[magic]
	var kind: String = ["", "", "flame", "frost", "", "blood", "", "", "glow", "flame", "", "", "", "", ""][magic]
	Remaster._weapon_build(h, fx, kind if kind != "" else "none", col, pts, "firesprk" if magic == 2 else "")
	var m := fx.global_basis.get_scale().x
	if m <= 0.0:
		return
	var u := 1.0 / m                                          # (a metre in the weapon's frame)
	var head := float(fx.get_meta("head", 0.22))
	var reach := 0.0
	for p in pts:
		reach = maxf(reach, p.length())
	var blade := PackedVector3Array()
	for p in pts:
		if p.length() >= reach * (head + 0.05):
			blade.append(p)
	if blade.is_empty():
		return
	var img := Image.create(blade.size(), 1, false, Image.FORMAT_RGBF)
	for i in blade.size():
		img.set_pixel(i, 0, Color(blade[i].x, blade[i].y, blade[i].z))
	var tex := ImageTexture.create_from_image(img)
	var n := blade.size()
	match magic:
		1:                                                    # stone: seams of ember in it, grit and dust falling off it
			Remaster._weapon_shell(h, fx, Color(1.0, 0.55, 0.18), 0.75, 0.008 * u, reach)
			var chips := Remaster._weapon_particles(fx, tex, n, 16, 0.8, Remaster._smoke_dark_mat(Color(0.2, 0.15, 0.1)), 0.035)
			var cm := chips.process_material as ParticleProcessMaterial
			cm.gravity = Vector3(0, -5.0, 0)
			cm.scale_min = 0.5
			cm.scale_max = 1.6
			var dust := Remaster._weapon_particles(fx, tex, n, 12, 1.1, Remaster._glow_mat("smoke", Color(0.62, 0.45, 0.28), 0.45), 0.16)
			(dust.process_material as ParticleProcessMaterial).gravity = Vector3(0, -0.5, 0)
			(dust.process_material as ParticleProcessMaterial).scale_curve = Remaster._curve([0.4, 1.0, 1.4])
			Remaster._weapon_particles(fx, tex, n, 8, 0.7, Remaster._glow_mat("spark", Color(1.0, 0.62, 0.25), 3.0), 0.025)
		2, 9:                                                 # flame: the steel itself red-hot, and the fire thick along it
			Remaster._weapon_shell(h, fx, Color(1.0, 0.32, 0.05) if magic == 2 else Color(1.0, 0.1, 0.04), 1.1, 0.008 * u, reach)
			var fire := Remaster._weapon_particles(fx, tex, n, 70, 0.4, Remaster._wflame_mat(col), 0.17)
			var fm := fire.process_material as ParticleProcessMaterial
			fm.gravity = Vector3(0, 3.0, 0)
			fm.scale_curve = Remaster._curve([0.5, 1.0, 0.2])
		4:                                                    # gale: two ribbons of wind winding up it without rest
			Remaster._weapon_shell(h, fx, col, 0.55, 0.008 * u, reach)
			_coil(fx, tip(pts), reach, head, u, col, 0.075, 3.0, 9.0)
			var air := Remaster._weapon_particles(fx, tex, n, 14, 0.6, Remaster._glow_mat("smoke", Color(0.8, 1.0, 0.9), 0.45), 0.14)
			(air.process_material as ParticleProcessMaterial).gravity = Vector3(0, 0.7, 0)
		5:                                                    # blood: a dark red heart to it besides the drops
			Remaster._weapon_shell(h, fx, Color(1.0, 0.06, 0.1), 0.9, 0.009 * u, reach)
			var haze := Remaster._weapon_particles(fx, tex, n, 12, 0.9, Remaster._glow_mat("smoke", Color(0.8, 0.03, 0.06), 0.6), 0.13)
			(haze.process_material as ParticleProcessMaterial).gravity = Vector3(0, -0.35, 0)
		6:                                                    # dreams: violet, a slow ribbon of rose about it, stars let go
			Remaster._weapon_shell(h, fx, col, 1.0, 0.012 * u, reach)
			_coil(fx, tip(pts), reach, head, u, Color(1.0, 0.5, 0.9), 0.06, 1.6, 2.4)
			var st := Remaster._weapon_particles(fx, tex, n, 14, 1.2, Remaster._star_mat(Color(1.0, 0.75, 1.0), 4.0), 0.05)
			(st.process_material as ParticleProcessMaterial).gravity = Vector3(0, 0.3, 0)
		7:                                                    # the veil: mist running off it, hardly there
			Remaster._weapon_shell(h, fx, col, 0.7, 0.008 * u, reach)
			var mist := Remaster._weapon_particles(fx, tex, n, 22, 1.0, Remaster._glow_mat("smoke", Color(0.75, 0.95, 0.92), 0.6), 0.13)
			(mist.process_material as ParticleProcessMaterial).gravity = Vector3(0, 0.35, 0)
			(mist.process_material as ParticleProcessMaterial).scale_curve = Remaster._curve([0.4, 1.0, 1.5])
	if magic >= 13:                                           # iron out of the forge: it glows through, and spits
		var white := magic == 14
		Remaster._weapon_shell(h, fx, Color(1.0, 0.30, 0.05) if not white else Color(1.0, 0.52, 0.16), 0.9 if not white else 1.25, 0.008 * u, reach)
		var spit := Remaster._weapon_particles(fx, tex, n, 14 if not white else 34, 0.7, Remaster._glow_mat("spark", col, 3.2), 0.03)
		(spit.process_material as ParticleProcessMaterial).gravity = Vector3(0, -2.5, 0)
		var heat := Remaster._weapon_particles(fx, tex, n, 10 if not white else 24, 0.45, Remaster._wflame_mat(col), 0.12)
		(heat.process_material as ParticleProcessMaterial).gravity = Vector3(0, 2.4, 0)
	elif magic >= 10:                                           # a decree: the steel shines, and motes of it go up off the blade
		Remaster._weapon_shell(h, fx, col, 0.6, 0.008 * u, reach)
		var motes := Remaster._weapon_particles(fx, tex, n, 12, 1.1, Remaster._star_mat(col.lightened(0.2), 4.0), 0.045)
		(motes.process_material as ParticleProcessMaterial).gravity = Vector3(0, 0.8, 0)
	if not bool(fx.get_meta("on", true)):                    # (put out again before it was made)
		fx.set_meta("on", true)
		_set_on(fx, false)


## The point of the weapon (its holder's frame).
static func tip(pts: PackedVector3Array) -> Vector3:
	var far := Vector3.ZERO
	for p in pts:
		if p.length() > far.length():
			far = p
	return far


static func tip_of(h: Node3D) -> Vector3:
	if not h.has_meta("blade_tip"):
		h.set_meta("blade_tip", tip(WeaponModels._blade_points(h, 7)))
	return h.get_meta("blade_tip")


static func _coil(fx: Node3D, end: Vector3, reach: float, head: float, u: float, col: Color, wide: float, turns: float, speed: float) -> void:
	var mi := MeshInstance3D.new()
	mi.name = "Coil"
	var ax := end.normalized()
	var s0 := ax.cross(Vector3.UP if absf(ax.y) < 0.9 else Vector3.RIGHT).normalized()
	var s1 := ax.cross(s0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a0 := reach * (head + 0.06)
	var a1 := end.length()
	for r in 2:
		var last := []
		for i in 49:
			var x := i / 48.0
			var a := x * TAU * turns + PI * r
			var rad := wide * u * (1.0 - 0.55 * x)
			var c := ax * lerpf(a0, a1, x) + (s0 * cos(a) + s1 * sin(a)) * rad
			var w := ax * 0.018 * u
			var now := [[c - w, Vector2(0, x + r)], [c + w, Vector2(1, x + r)]]
			if not last.is_empty():
				for v in [last[0], last[1], now[1], last[0], now[1], now[0]]:
					st.set_uv(v[1])
					st.add_vertex(v[0])
			last = now
	mi.mesh = st.commit()
	var m := ShaderMaterial.new()
	m.shader = load("res://game/combat/blade_coil.gdshader")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("speed", speed)
	m.set_shader_parameter("axis", ax)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 1.0
	fx.add_child(mi)
