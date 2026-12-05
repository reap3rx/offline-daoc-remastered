extends Node3D
## A lightning strike (owner 2026-12-03, the severe weather: "lightning crackling through the clouds in the sky and some
## coming down to strike with loud, oppressive thunder"): a bolt from the cloud base to the ground - a jagged main
## channel and a few forks - drawn bright (past white: the glow takes it), flickering two or three times in a third of a
## second, with a flash of light on the land round it; then it is gone. Made by SkySystem, which times the thunder.

const SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;
uniform vec3 tint = vec3(0.78, 0.86, 1.0);
uniform float power = 0.0;
varying float core;
void vertex() { core = UV.x; }
void fragment() {
	float edge = 1.0 - abs(core * 2.0 - 1.0);           // bright down the middle, soft at the sides
	ALBEDO = tint * power * (0.35 + 2.6 * edge * edge);
}
"""

static var _shader: Shader
var _mat: ShaderMaterial
var _mesh: MeshInstance3D
var _light: OmniLight3D
var _t := 0.0
var _pulses: Array = []                     # [start, end, strength] in seconds from the strike
var _end := 0.5
var strength := 1.0


## A bolt from `top` down to `ground`, seen from `eye` (its ribbons face the eye); `rng` for its shape.
func build(top: Vector3, ground: Vector3, eye: Vector3, rng: RandomNumberGenerator, width: float) -> void:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = _shader
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _mat)
	var main := _channel(top, ground, rng, 26)
	_ribbon(im, main, eye, width)
	# forks: from points down the main channel, off to the side and down, thinner, fading out in the air
	for i in rng.randi_range(2, 5):
		var at: Vector3 = main[rng.randi_range(2, main.size() / 2)]
		var drop := (at.y - ground.y) * rng.randf_range(0.25, 0.6)
		var side := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized() * drop * rng.randf_range(0.35, 0.8)
		_ribbon(im, _channel(at, at + side + Vector3(0, -drop, 0), rng, 10), eye, width * 0.45)
	im.surface_end()
	_mesh = MeshInstance3D.new()
	_mesh.mesh = im
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)
	_light = OmniLight3D.new()
	_light.light_color = Color(0.8, 0.86, 1.0)
	_light.omni_range = clampf((top.y - ground.y) * 1.4, 150.0, 600.0)
	_light.omni_attenuation = 1.2
	_light.position = ground + Vector3(0, 40, 0)
	_light.light_energy = 0.0
	add_child(_light)
	# the flickers: a bright stroke, a gap, return strokes
	var t := 0.0
	for k in rng.randi_range(2, 4):
		var on := rng.randf_range(0.035, 0.07) if k > 0 else rng.randf_range(0.06, 0.1)
		_pulses.append([t, t + on, (1.0 if k == 0 else rng.randf_range(0.5, 0.95))])
		t += on + rng.randf_range(0.03, 0.09)
	_end = t + 0.05


## A jagged line from a to b: steps down with a drift and kinks to the side.
func _channel(a: Vector3, b: Vector3, rng: RandomNumberGenerator, steps: int) -> Array:
	var pts := [a]
	var drift := Vector3.ZERO
	var len := a.distance_to(b)
	for i in range(1, steps):
		var f := float(i) / float(steps)
		drift += Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)) * len * 0.025
		drift *= 0.85
		var p := a.lerp(b, f) + drift * sin(f * PI) * 1.6
		p.y += rng.randf_range(-0.3, 0.3) * len / float(steps)
		pts.append(p)
	pts.append(b)
	return pts


func _ribbon(im: ImmediateMesh, pts: Array, eye: Vector3, width: float) -> void:
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var along := (b - a).normalized()
		var side := along.cross((eye - a).normalized()).normalized() * width * 0.5
		var w2 := lerpf(1.0, 0.6, float(i) / float(pts.size()))   # (a little thinner toward the ground)
		var s2 := side * w2
		# two triangles: UV.x 0 at one edge, 1 at the other (the shader's bright core between)
		im.surface_set_uv(Vector2(0, 0)); im.surface_add_vertex(a - side)
		im.surface_set_uv(Vector2(1, 0)); im.surface_add_vertex(a + side)
		im.surface_set_uv(Vector2(1, 1)); im.surface_add_vertex(b + s2)
		im.surface_set_uv(Vector2(0, 0)); im.surface_add_vertex(a - side)
		im.surface_set_uv(Vector2(1, 1)); im.surface_add_vertex(b + s2)
		im.surface_set_uv(Vector2(0, 1)); im.surface_add_vertex(b - s2)


func _process(delta: float) -> void:
	_t += delta
	var p := 0.0
	for pl in _pulses:
		if _t >= float(pl[0]) and _t <= float(pl[1]):
			p = float(pl[2])
	if _mat:
		_mat.set_shader_parameter("power", p * 3.2 * strength)
	if _light:
		_light.light_energy = p * 9.0 * strength
	if _t >= _end:
		queue_free()
