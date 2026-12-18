extends Node3D
## The rain's splashes on the ground round you (owner 2026-12-04: they "hit at the plane on which the player is
## standing, rather than respecting the ground ... the squares for the bouncing hail/rain, make them a bit smaller, and
## maybe vary their shape a bit so it doesn't look samey"). Each splash starts on the ground where it is - the zone's
## terrain under that spot, or the water over it - not at the height of your feet, hops and falls back, and fades. Three
## shapes in turn - a round bead, a smaller one, a short upright sliver - each a little different in size, in place of
## the one square. Counted by how hard it rains (amount_ratio), as the particle system it replaces was.

const COUNT := 720                              # splashes at the hardest rain, over the three shapes
const REACH := 14.0                             # metres round you
const GRAVITY := 7.0
const SHAPES := [Vector2(0.052, 0.052), Vector2(0.034, 0.034), Vector2(0.02, 0.07)]

var zone: Node                                  # the ZoneLoader (its height_at / water_level_at)
var follow: Node3D
var shelter: Node                               # (world/shelter.gd: splashes land on the roofs, none under them)
var emitting := false
var amount_ratio := 1.0

var _mm: Array = []                             # one MultiMesh for each shape
var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _age := PackedFloat32Array()
var _life := PackedFloat32Array()
var _size := PackedFloat32Array()
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	var dot := GradientTexture2D.new()            # a soft round bead (the sliver uses it too, stretched)
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.set_offset(0, 0.8)
	dot.gradient = g
	dot.fill = GradientTexture2D.FILL_RADIAL
	dot.fill_from = Vector2(0.5, 0.5)
	dot.fill_to = Vector2(1.0, 0.5)
	dot.width = 32
	dot.height = 32
	var each := COUNT / SHAPES.size()
	for k in SHAPES.size():
		var q := QuadMesh.new()
		q.size = SHAPES[k]
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED          # (turned to the camera here, each frame: _process)
		m.vertex_color_use_as_albedo = true
		m.albedo_texture = dot
		q.material = m
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = q
		mm.instance_count = each
		mm.visible_instance_count = 0
		var inst := MultiMeshInstance3D.new()
		inst.multimesh = mm
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		inst.custom_aabb = AABB(Vector3(-100000, -100000, -100000), Vector3(200000, 200000, 200000))
		add_child(inst)
		_mm.append(mm)
	var n := each * SHAPES.size()
	_pos.resize(n)
	_vel.resize(n)
	_age.resize(n)
	_life.resize(n)
	_size.resize(n)
	for i in n:
		_age[i] = 1.0
		_life[i] = _rng.randf_range(0.0, 0.4)       # (they don't all start at once)


## The ground (or the water over it) at a spot; the height of your feet where there is no zone to ask.
func _ground(x: float, z: float, feet: float) -> float:
	if zone == null or not is_instance_valid(zone) or not zone.has_method("height_at"):
		return feet
	var y := float(zone.height_at(x, z))
	if zone.has_method("water_level_at"):
		y = maxf(y, float(zone.water_level_at(x, z)))
	# (past the zone's edge its grid gives its border's height: far off yours there, the splash keeps to your feet)
	return y if absf(y - feet) < 30.0 else feet


func _process(delta: float) -> void:
	var on := emitting and follow != null and is_instance_valid(follow)
	var each: int = (_mm[0] as MultiMesh).instance_count
	var shown := clampi(int(each * clampf(amount_ratio, 0.0, 1.0)), 0, each) if on else 0
	for k in _mm.size():
		(_mm[k] as MultiMesh).visible_instance_count = shown
	if shown == 0:
		return
	var c := follow.global_position
	var cam := get_viewport().get_camera_3d()
	var facing := cam.global_transform.basis.orthonormalized() if cam else Basis()
	for k in _mm.size():
		var mm: MultiMesh = _mm[k]
		for j in shown:
			var i := k * each + j
			_age[i] += delta
			if _age[i] >= _life[i]:
				var a := _rng.randf() * TAU
				var d := sqrt(_rng.randf()) * REACH
				var x := c.x + cos(a) * d
				var z := c.z + sin(a) * d
				var gy := _ground(x, z, c.y)
				if shelter:
					gy = shelter.top_at(x, z, gy)
				_pos[i] = Vector3(x, gy + 0.02, z)
				var up := _rng.randf_range(0.6, 1.5)
				var side := _rng.randf() * TAU
				var out := up * _rng.randf_range(0.0, 0.6)
				_vel[i] = Vector3(cos(side) * out, up, sin(side) * out)
				_age[i] = 0.0
				_life[i] = _rng.randf_range(0.24, 0.42)
				_size[i] = _rng.randf_range(0.55, 1.15)
			var t := _age[i]
			var p := _pos[i] + _vel[i] * t + Vector3(0.0, -0.5 * GRAVITY * t * t, 0.0)
			if p.y < _pos[i].y:
				p.y = _pos[i].y
			var u := clampf(t / maxf(_life[i], 0.01), 0.0, 1.0)
			var s := _size[i] * (0.55 + 0.45 * u)
			mm.set_instance_transform(j, Transform3D(facing.scaled(Vector3(s, s, s)), p))
			mm.set_instance_color(j, Color(0.9, 0.93, 0.97, 0.8 * (1.0 - u * u)))
