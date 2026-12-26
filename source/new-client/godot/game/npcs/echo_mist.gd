extends RefCounted
## The Veilblade's mist and light (ServerWorld, "#ECHO" / "#STING"): an echo gathers where the light folds over itself and
## opens again on it (owner 2026-12-24: "it would be nice if we got a sound effect and spell effect when they spawn ... there
## was like a void bending effect we made with the eldritch that kind of bent light"), goes in a puff of mist, and what
## struck it has its head wrung ("attacking them should damage the attacker ... with a spell effect that hurts their head").
const Fx := preload("res://game/combat/spell_remaster.gd")
const LIFE := 0.9
const MIST := Color(0.8, 0.93, 0.9)
const WRUNG := Color(0.72, 0.5, 1.0)
const GATHER_SOUND := 27                     # (Ryan, 26 Dec 2026: "one of the more mind coded sounds, like the mez sound": the mesmerize spells' own)
const STING_FX := 901                        # Confuse Mind: the client's swirl about the head, and its sound


## An echo gathers.
static func gather(parent: Node, at: Vector3) -> void:
	bend(parent, at + Vector3(0, 0.95, 0), 2.7, 0.75, MIST, 2.6)
	puff(parent, at)
	_motes(parent, at + Vector3(0, 0.15, 0), MIST, 26, 0.55, 1.6, false)


## It is struck, or bursts, or its time is up: the light closes on it.
static func gone(parent: Node, at: Vector3) -> void:
	puff(parent, at, true)
	bend(parent, at + Vector3(0, 0.95, 0), 2.0, 0.4, MIST, -1.8)


## What struck it: the light wrung about its head, splinters of it thrown out.
static func sting(parent: Node, head: Vector3, size: float) -> void:
	bend(parent, head, clampf(size * 0.8, 0.9, 3.0), 0.7, WRUNG, 5.0)
	_motes(parent, head, WRUNG, 22, 0.12, 2.4, true)


## The picture behind twisted, pinched and split in its colours on a card that faces you, easing back to nothing.
static func bend(parent: Node, at: Vector3, size: float, secs: float, tint: Color, turn: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var q := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(size, size)
	q.mesh = qm
	var m := ShaderMaterial.new()
	m.shader = load("res://game/npcs/echo_fold.gdshader")
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("turn", turn)
	m.set_shader_parameter("t", 0.0)
	q.material_override = m
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(q)
	q.global_position = at
	var tw := q.create_tween()
	tw.tween_method(func(x: float): m.set_shader_parameter("t", x), 0.0, 1.0, secs)
	tw.tween_callback(q.queue_free)


## strong: a burst (an echo gone) against a gathering.
static func puff(parent: Node, at: Vector3, strong := false) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var n := Node3D.new()
	parent.add_child(n)
	n.global_position = at + Vector3(0, 0.9, 0)
	var body := Fx._smoke(n, 16 if strong else 12, LIFE, Color(MIST, 0.5 if strong else 0.36), 0.95 if strong else 0.8, true)
	var pm := body.process_material as ParticleProcessMaterial
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.22, 0.75, 0.22)
	pm.direction = Vector3.UP
	pm.spread = 180.0 if strong else 35.0
	pm.initial_velocity_min = 0.5 if strong else 0.1
	pm.initial_velocity_max = 1.5 if strong else 0.45
	pm.damping_min = 1.0
	pm.damping_max = 2.0
	body.emitting = true
	_free_later(n, LIFE + 0.4)


## Points of light: rising about an echo, or thrown out from a wrung head.
static func _motes(parent: Node, at: Vector3, col: Color, amount: int, ring: float, speed: float, out: bool) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var p := GPUParticles3D.new()
	p.amount = amount
	p.one_shot = true
	p.explosiveness = 0.95 if out else 0.6
	p.lifetime = 0.7
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE if out else ParticleProcessMaterial.EMISSION_SHAPE_RING
	if out:
		pm.emission_sphere_radius = ring
	else:
		pm.emission_ring_axis = Vector3.UP
		pm.emission_ring_radius = ring
		pm.emission_ring_inner_radius = ring * 0.6
		pm.emission_ring_height = 0.1
	pm.direction = Vector3.UP
	pm.spread = 180.0 if out else 12.0
	pm.initial_velocity_min = speed * 0.6
	pm.initial_velocity_max = speed * 1.3
	pm.gravity = Vector3.ZERO
	pm.damping_min = 1.0
	pm.damping_max = 2.2
	pm.scale_min = 0.5
	pm.scale_max = 1.2
	var fade := Curve.new()
	fade.add_point(Vector2(0, 1))
	fade.add_point(Vector2(1, 0))
	var ct := CurveTexture.new()
	ct.curve = fade
	pm.scale_curve = ct
	p.process_material = pm
	var qm := QuadMesh.new()
	qm.size = Vector2(0.05, 0.05) if out else Vector2(0.04, 0.04)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.albedo_color = Color(col.r * 1.8, col.g * 1.8, col.b * 1.8, 1.0)
	mat.albedo_texture = _dot()
	qm.material = mat
	p.draw_pass_1 = qm
	parent.add_child(p)
	p.global_position = at
	p.emitting = true
	_free_later(p, 1.2)


static var _dot_tex: GradientTexture2D = null

static func _dot() -> Texture2D:
	if _dot_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color.WHITE)
		g.set_color(1, Color(1, 1, 1, 0))
		_dot_tex = GradientTexture2D.new()
		_dot_tex.gradient = g
		_dot_tex.fill = GradientTexture2D.FILL_RADIAL
		_dot_tex.fill_from = Vector2(0.5, 0.5)
		_dot_tex.fill_to = Vector2(1.0, 0.5)
		_dot_tex.width = 32
		_dot_tex.height = 32
	return _dot_tex


static func _free_later(n: Node, secs: float) -> void:
	n.get_tree().create_timer(secs).timeout.connect(func():
		if is_instance_valid(n):
			n.queue_free())
