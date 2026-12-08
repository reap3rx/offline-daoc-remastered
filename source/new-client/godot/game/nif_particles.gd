class_name NifParticles
extends RefCounted
## NetImmerse 4.x particle systems (fires, smoke, glows, clouds, snow) as Godot GPU particles. Specs come from
## pipeline/nif_static.particle_systems (glTF extras.nif_particles); see WORLD IMPORT LESSONS.md "Effects".


## One NetImmerse particle system (nif_static.particle_systems spec) as GPU particles at `at`.
## Always made on the main thread (owner 2026-11-01: the game crashed loading Mongfar - his spells' effects, prefetched
## at login on several workers while the zones' fires were built on others, made particle materials at once and
## corrupted the engine's lists: "~List size_cache" in here, then gone). A worker hands it over and waits its turn.
static func build(spec: Dictionary, at: Transform3D, far: float, materials: NifMaterials) -> GPUParticles3D:
	if OS.get_thread_caller_id() == OS.get_main_thread_id():
		return _build(spec, at, far, materials)
	var out := []
	var done := Semaphore.new()
	(func():
		var tp := Time.get_ticks_usec()
		out.append(NifParticles._build(spec, at, far, materials))
		Perf.note("particles for a worker: %s" % String(spec.get("texture", spec.get("name", "?"))).get_file(), tp)
		done.post()).call_deferred()
	var waited := 0
	while not done.try_wait():
		OS.delay_msec(2)
		waited += 2
		if waited > 10000:                                  # (the main loop has stopped - quitting): no particles
			return GPUParticles3D.new()
	return out[0]


static func _build(spec: Dictionary, at: Transform3D, far: float, materials: NifMaterials) -> GPUParticles3D:
	var e: Dictionary = spec.emitter
	var b: Array = e.basis
	var emitter := Transform3D(Basis(Vector3(b[0][0], b[1][0], b[2][0]), Vector3(b[0][1], b[1][1], b[2][1]),
			Vector3(b[0][2], b[1][2], b[2][2])), Vector3(e.origin[0], e.origin[1], e.origin[2]))
	var p := GPUParticles3D.new()
	p.name = "particles_%s" % spec.get("texture", "")
	p.set_meta("nif_spec", spec)                         # NifScene's effect timeline (emit windows, moving emitters)
	p.transform = at * emitter
	p.local_coords = false
	var life := maxf(float(spec.lifetime), 0.05)
	p.lifetime = life
	# moved every frame (Godot's default is 30 a second, interpolated: at 160 fps the sparks stepped - owner
	# 2026-11-09, spell effects "a little rough")
	p.fixed_fps = 0
	p.interpolate = false
	# how many are alive at once: the client's Emit Flags (pipeline 'rate_mode') - 'rate': the emit rate x the lifetime,
	# never past the system's size; 'auto': the system's size (owner 2026-11-01: a Thane's hand glow kept 85 additive
	# glows alive where the client's 30 a second keeps about 5 - a white bubble instead of a flickering spark). Models
	# converted before the flag was kept: the larger of the two, as before.
	var by_rate := int(ceil(float(spec.emit_rate) * (life + float(spec.lifetime_random))))
	match String(spec.get("rate_mode", "")):
		"rate": p.amount = clampi(mini(int(spec.max_particles), by_rate) if int(spec.max_particles) > 0 else by_rate, 1, 512)
		"auto": p.amount = clampi(int(spec.max_particles), 1, 512)
		_: p.amount = clampi(maxi(int(spec.max_particles), by_rate), 1, 512)
	p.preprocess = life + float(spec.lifetime_random)    # already burning when it comes into view
	p.visibility_range_end = far
	var reach := (float(spec.speed) + float(spec.speed_random)) * (life + float(spec.lifetime_random))
	for v in spec.box:
		reach += float(v) * 0.5
	if spec.get("quad") != null:
		reach += float(spec.quad[0])
	reach = maxf(reach, 4.0)                              # campfires stay small; Midgard's drifting clouds travel ~300 m
	p.visibility_aabb = AABB(Vector3(-reach, -maxf(reach, 1.0), -reach), Vector3(reach, reach, reach) * 2.0)
	var pm := ParticleProcessMaterial.new()
	# emission direction: the emitter's up axis tilted by the declination, turned by the planar angle; the
	# declination variation is the cone
	pm.direction = Vector3.UP.rotated(Vector3.RIGHT, float(spec.declination)).rotated(Vector3.UP, float(spec.planar_angle))
	pm.spread = rad_to_deg(float(spec.declination_variation))
	pm.initial_velocity_min = maxf(float(spec.speed) - float(spec.speed_random), 0.0)
	pm.initial_velocity_max = float(spec.speed) + float(spec.speed_random)
	pm.lifetime_randomness = clampf(float(spec.lifetime_random) / life, 0.0, 1.0)
	var box: Array = spec.box
	if box[0] + box[1] + box[2] > 0.0:
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		pm.emission_box_extents = Vector3(box[0], box[1], box[2]) * 0.5
	var gravity := Vector3.ZERO
	for m in spec.modifiers:
		match String(m.type):
			"gravity":
				var dir := Vector3(m.direction[0], m.direction[1], m.direction[2])
				if String(m.kind) == "spherical":         # pull towards the gravity point, as seen from the emitter
					dir = (Vector3(m.position[0], m.position[1], m.position[2]) - emitter.origin).normalized()
				gravity += at.basis * dir * float(m.force)
			"color":
				var grad := Gradient.new()
				grad.offsets = PackedFloat32Array()
				grad.colors = PackedColorArray()
				for k in m.keys:
					grad.add_point(clampf(float(k[0]), 0.0, 1.0), Color(k[1][0], k[1][1], k[1][2], k[1][3]))
				if grad.get_point_count() > 0:
					var gt := GradientTexture1D.new()
					gt.gradient = grad
					pm.color_ramp = gt
			"growfade":
				var c := Curve.new()
				var g := clampf(float(m.grow) / life, 0.0, 1.0)
				var f := clampf(float(m.fade) / life, 0.0, 1.0)
				c.add_point(Vector2(0.0, 0.0 if g > 0.0 else 1.0))
				if g > 0.0 and g < 1.0:
					c.add_point(Vector2(g, 1.0))
				if f > 0.0 and 1.0 - f > g:
					c.add_point(Vector2(1.0 - f, 1.0))
				c.add_point(Vector2(1.0, 0.0 if f > 0.0 else 1.0))
				var ct := CurveTexture.new()
				ct.curve = c
				pm.scale_curve = ct
			"rotation":                                   # NiParticleRotation: spin in degrees per second
				pm.angular_velocity_min = rad_to_deg(float(m.speed))
				pm.angular_velocity_max = rad_to_deg(float(m.speed))
	pm.gravity = gravity
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * float(spec.size) * 2.0     # the controller size is the particle radius (NiParticlesData particle_radius)
	if spec.get("quad") != null:                         # mesh particles: the plane mesh scaled by the radius
		quad.size = Vector2(float(spec.quad[0]), float(spec.quad[1]))
	p.draw_pass_1 = quad
	p.set_meta("nif_quad", quad.size)
	# soft edges: a particle fades as it nears what's behind it (the ground, a wall, a body) instead of cutting off
	# in a hard line - within about a quarter of its size
	var soft := clampf(quad.size.x * 0.25, 0.05, 0.8) if soft_on else 0.0
	var blend := str(spec.get("blend", ""))
	if blend in ["screen", "multiply", "invdest_add", "add", "", "mix"]:   # ("mix": the shader, for its edge fade)
		var sm := ShaderMaterial.new()
		match blend:
			"screen": sm.shader = _screen_shader()
			"multiply": sm.shader = _multiply_shader()
			"invdest_add": sm.shader = _invdest_add_shader()
			"add": sm.shader = _add_shader()
			_: sm.shader = _mix_shader()
		sm.set_shader_parameter("soft_dist", soft)
		if spec.get("texture") is String and String(spec.texture) != "":
			var tx := materials.texture(String(spec.texture))
			sm.set_shader_parameter("tex", tx)
			var sh: Array = SHAPES.get(String(spec.texture), [])
			if not sh.is_empty():                        # (remastered: drawn by its kind - SCREEN_SHADER's shaped())
				sm.set_shader_parameter("shape", float(sh[0]))
				sm.set_shader_parameter("shape_col", (sh[1] as Color).srgb_to_linear())
				sm.set_shader_parameter("ring_r", float(sh[2]))
				sm.set_shader_parameter("shape_noise", shape_noise())
			if tx == null and blend in ["add", "", "mix"]:
				p.visible = false                        # its texture isn't in the client: not a white square
		quad.material = sm
		return p
	var mat := StandardMaterial3D.new()
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_is_srgb = true                     # (the client's colour ramps are gamma colours)
	mat.proximity_fade_enabled = soft > 0.0
	mat.proximity_fade_distance = soft
	if str(spec.get("blend", "")) == "invdest":
		# the client's INVDESTCOLOR / INVSRCALPHA (corpse lights' wisps): the colour in full, the alpha dimming what's
		# behind - a premultiplied blend (as 'mix' they were grey smoke)
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_PREMULT_ALPHA

	if spec.get("texture") is String and String(spec.texture) != "":
		mat.albedo_texture = materials.texture(String(spec.texture))
		if mat.albedo_texture == null:
			p.visible = false                            # its texture isn't in the client: not a white square
	quad.material = mat
	return p


## Godot carries a particle node's scale into the particles' speed and emitter box but not their size
## (tests/particle_scale_main.gd). Effects scaled to the character they sit on (speffects / moneffects Auto Scale)
## or riding a scaled model call this once they are in the tree: each quad gets its system's world scale.
static func fit_to_scale(root: Node) -> void:
	if root == null:
		return
	for n in root.find_children("*", "GPUParticles3D", true, false):
		var p := n as GPUParticles3D
		if not p.has_meta("nif_quad") or not p.is_inside_tree():
			continue
		var k := p.global_basis.get_scale().x
		if is_equal_approx(float(p.get_meta("fit_k", -1.0)), k):
			continue                                       # a pooled copy at the same size
		var quad: QuadMesh = p.get_meta("own_quad") if p.has_meta("own_quad") else (p.draw_pass_1 as QuadMesh).duplicate()
		quad.size = (p.get_meta("nif_quad") as Vector2) * k
		p.draw_pass_1 = quad
		p.set_meta("own_quad", quad)
		p.set_meta("fit_k", k)


## Each particle picture's kind (classified by look, 2026-12-07): [shape, its colour, a ring's radius] - shape 1 glow,
## 2 four-point glint, 3 ring, 4 rainbow ring, 5 smoke / cloud, 6 flame / fireball, 7 ring of fire or heat (noisy).
## Pictures not listed (notes, leaves, skulls, bubbles, the z's ...) are drawn as they are.
const SHAPES := {
	"acdpuff": [5, Color(1.000, 0.824, 0.007), 0.00],
	"bigflame3": [6, Color(1.000, 0.589, 0.197), 0.00],
	"blublast2": [5, Color(0.033, 0.033, 1.000), 0.00],
	"blublast3": [5, Color(0.068, 0.409, 1.000), 0.00],
	"blucore": [1, Color(0.385, 0.702, 1.000), 0.00],
	"blueheat": [7, Color(0.630, 0.949, 1.000), 0.44],
	"blufl04": [5, Color(1.000, 0.844, 0.896), 0.00],
	"blufl06": [5, Color(0.988, 0.825, 1.000), 0.00],
	"blufl08": [5, Color(0.920, 0.744, 1.000), 0.00],
	"blufl10": [5, Color(0.791, 0.640, 1.000), 0.00],
	"bluglow": [1, Color(0.000, 0.241, 1.000), 0.00],
	"bluiris": [7, Color(0.216, 0.341, 1.000), 0.34],
	"blurng": [3, Color(0.360, 0.667, 1.000), 0.30],
	"bluspike": [2, Color(0.449, 0.449, 1.000), 0.00],
	"bluspkrn": [2, Color(0.443, 0.483, 1.000), 0.00],
	"blustar": [2, Color(0.477, 0.508, 1.000), 0.00],
	"boom0008": [6, Color(1.000, 0.806, 0.296), 0.00],
	"boom01": [6, Color(1.000, 0.706, 0.371), 0.00],
	"boom01a": [6, Color(1.000, 0.698, 0.364), 0.00],
	"boom03": [6, Color(1.000, 0.723, 0.390), 0.00],
	"boom08": [6, Color(1.000, 0.633, 0.305), 0.00],
	"boom08a": [6, Color(1.000, 0.732, 0.426), 0.00],
	"boom11a": [6, Color(1.000, 0.583, 0.265), 0.00],
	"burning4": [6, Color(1.000, 0.476, 0.103), 0.00],
	"cldpuff": [5, Color(0.615, 0.855, 1.000), 0.00],
	"cloud": [5, Color(1.000, 0.984, 1.000), 0.00],
	"dim_greyflame": [6, Color(0.996, 1.000, 0.996), 0.00],
	"dimflame": [6, Color(1.000, 0.459, 0.000), 0.00],
	"dispuff": [5, Color(1.000, 0.736, 0.156), 0.00],
	"drtpuff": [5, Color(1.000, 0.733, 0.327), 0.00],
	"e_flame000": [6, Color(1.000, 0.639, 0.362), 0.00],
	"elecglow": [1, Color(0.268, 0.546, 1.000), 0.00],
	"elecglow2": [1, Color(0.304, 0.727, 1.000), 0.00],
	"fire_labyrinth_01": [6, Color(1.000, 0.512, 0.137), 0.00],
	"firegrey": [6, Color(1.000, 1.000, 0.000), 0.00],
	"firegrey2": [6, Color(1.000, 1.000, 0.332), 0.00],
	"flame000": [6, Color(1.000, 0.640, 0.362), 0.00],
	"flameblob": [6, Color(1.000, 0.612, 0.301), 0.00],
	"flameblob7": [6, Color(1.000, 0.708, 0.452), 0.00],
	"flmglint": [6, Color(1.000, 0.609, 0.111), 0.00],
	"flmiris": [7, Color(1.000, 0.599, 0.147), 0.38],
	"gldglow": [1, Color(1.000, 0.801, 0.182), 0.00],
	"gldspike": [2, Color(1.000, 0.804, 0.201), 0.00],
	"goldiris": [7, Color(1.000, 0.830, 0.468), 0.38],
	"grnglow": [1, Color(0.319, 1.000, 0.259), 0.00],
	"grnspike": [2, Color(0.686, 1.000, 0.178), 0.00],
	"gryboom01a": [6, Color(1.000, 0.984, 1.000), 0.00],
	"gryboom08a": [6, Color(1.000, 0.984, 1.000), 0.00],
	"gryboom11a": [6, Color(1.000, 0.984, 1.000), 0.00],
	"gryboom13a": [6, Color(1.000, 0.984, 1.000), 0.00],
	"gryfire": [6, Color(1.000, 0.984, 1.000), 0.00],
	"gryglow": [1, Color(1.000, 1.000, 1.000), 0.00],
	"grysmoke": [5, Color(0.993, 1.000, 0.969), 0.00],
	"grysmoke1a": [5, Color(0.996, 1.000, 0.996), 0.00],
	"grysmoke1b": [5, Color(0.997, 1.000, 0.997), 0.00],
	"hotglow": [1, Color(1.000, 0.628, 0.319), 0.00],
	"lavablob2": [1, Color(1.000, 0.230, 0.009), 0.00],
	"lavablob3": [1, Color(1.000, 0.813, 0.444), 0.00],
	"manairis": [7, Color(0.829, 0.674, 1.000), 0.34],
	"new_sand_particle": [5, Color(1.000, 0.897, 0.820), 0.00],
	"nightmist2": [5, Color(0.415, 0.340, 1.000), 0.00],
	"oddglow": [1, Color(1.000, 0.472, 0.253), 0.00],
	"ornblast": [5, Color(1.000, 0.485, 0.087), 0.00],
	"ornblast2": [6, Color(1.000, 0.485, 0.087), 0.00],
	"orncore": [1, Color(1.000, 0.805, 0.459), 0.00],
	"ornflare": [2, Color(1.000, 0.816, 0.450), 0.00],
	"orniris": [7, Color(1.000, 0.399, 0.000), 0.34],
	"orniris2": [7, Color(1.000, 0.400, 0.000), 0.34],
	"plasrng2": [3, Color(0.000, 0.117, 1.000), 0.69],
	"pow06": [5, Color(1.000, 0.656, 0.446), 0.00],
	"prpcore": [1, Color(0.571, 0.389, 1.000), 0.00],
	"prpspike": [2, Color(0.676, 0.363, 1.000), 0.00],
	"psnpuff": [5, Color(1.000, 0.971, 0.175), 0.00],
	"qhtheat2": [7, Color(0.651, 0.329, 1.000), 0.38],
	"qlecglow": [1, Color(0.665, 0.363, 1.000), 0.00],
	"qlufl04": [5, Color(0.749, 0.542, 1.000), 0.00],
	"qlufl06": [5, Color(0.718, 0.474, 1.000), 0.00],
	"qlufl08": [5, Color(0.677, 0.381, 1.000), 0.00],
	"qlufl10": [5, Color(0.651, 0.324, 1.000), 0.00],
	"qrncore": [1, Color(0.698, 0.440, 1.000), 0.00],
	"qrniris": [7, Color(0.574, 0.151, 1.000), 0.34],
	"redglow": [1, Color(1.000, 0.267, 0.313), 0.00],
	"redglow2": [1, Color(1.000, 0.000, 0.202), 0.00],
	"rediris": [7, Color(1.000, 0.249, 0.265), 0.34],
	"redspike": [2, Color(1.000, 0.418, 0.420), 0.00],
	"redspkrn": [2, Color(1.000, 0.526, 0.731), 0.00],
	"rnbwring": [4, Color(0.397, 0.665, 1.000), 0.78],
	"rnbwtwnk": [2, Color(0.903, 0.839, 1.000), 0.00],
	"rockcloud": [5, Color(1.000, 0.925, 0.836), 0.00],
	"roundpuff": [5, Color(0.998, 1.000, 0.998), 0.00],
	"slgrglow": [1, Color(0.268, 1.000, 0.546), 0.00],
	"slgrrng2": [3, Color(0.000, 1.000, 0.117), 0.69],
	"slvglow": [1, Color(0.769, 0.843, 1.000), 0.00],
	"slvspike": [2, Color(0.781, 0.853, 1.000), 0.00],
	"smoke16": [5, Color(1.000, 0.985, 0.959), 0.00],
	"smokepuff2": [5, Color(1.000, 1.000, 1.000), 0.00],
	"stnpuff": [5, Color(0.819, 0.122, 1.000), 0.00],
	"voidglow": [1, Color(0.374, 0.337, 1.000), 0.00],
	"whtblob": [1, Color(1.000, 0.985, 1.000), 0.00],
	"whtcore": [1, Color(1.000, 0.985, 1.000), 0.00],
	"whtfire": [6, Color(1.000, 0.984, 1.000), 0.00],
	"whtheat": [7, Color(1.000, 0.984, 1.000), 0.34],
	"whtheat2": [7, Color(1.000, 1.000, 1.000), 0.34],
	"whtiris": [7, Color(1.000, 0.985, 1.000), 0.59],
	"whtpuff": [5, Color(0.991, 0.987, 1.000), 0.00],
	"whtring": [3, Color(1.000, 0.998, 1.000), 0.59],
}
static var _shape_noise: Texture2D


static func shape_noise() -> Texture2D:
	if _shape_noise == null:
		var n := NoiseTexture2D.new()
		n.width = 128
		n.height = 128
		n.seamless = true
		n.generate_mipmaps = true
		var fn := FastNoiseLite.new()
		fn.seed = 7
		fn.frequency = 0.03
		fn.fractal_octaves = 4
		n.noise = fn
		_shape_noise = n
	return _shape_noise


static var soft_on := true                  # (tests: the effects without their soft edges)
static var _screen: Shader
static var _multiply: Shader
static var _invdest_add: Shader
static var _add: Shader
static var _mix: Shader


## Additive glows (most spell sparks, cores, flares) - and, with remastered lighting, their brightest parts pushed
## past white so the glow (bloom) picks them up: a fireball's core, a heal's sparkle get a soft halo, the dim edges
## stay as they were (owner 2026-11-09).
static func _add_shader() -> Shader:
	if _add == null:
		_add = Shader.new()
		_add.code = SCREEN_SHADER.replace("render_mode blend_mix,", "render_mode blend_add, fog_disabled,").replace(
				"""	vec3 c = t.rgb * COLOR.rgb;
	float m = max(max(c.r, c.g), max(c.b, 0.001));
	ALBEDO = c / m;
	ALPHA = m * t.a * COLOR.a;""", """	ALBEDO = t.rgb * COLOR.rgb;
	ALPHA = t.a * COLOR.a;
	float m = max(max(ALBEDO.r, ALBEDO.g), ALBEDO.b) * ALPHA;
	ALBEDO *= 1.0 + GLOW_BOOST * remaster_fx * smoothstep(0.45, 1.0, m);""").replace("//TAIL", "ALPHA *= soft;")
	return _add


## Plain alpha-blended particles (smoke, dust, leaves).
static func _mix_shader() -> Shader:
	if _mix == null:
		_mix = Shader.new()
		_mix.code = SCREEN_SHADER.replace(
				"""	vec3 c = t.rgb * COLOR.rgb;
	float m = max(max(c.r, c.g), max(c.b, 0.001));
	ALBEDO = c / m;
	ALPHA = m * t.a * COLOR.a;""", """	ALBEDO = t.rgb * COLOR.rgb;
	ALPHA = t.a * COLOR.a;""").replace("//TAIL", "ALPHA *= soft;")
	return _mix


## (Additive and multiply cards are never fogged - owner 2026-12-07: fog ADDS its colour over the whole card, a
## pale square round every spark in rain and mist.)
## The client's INVDESTCOLOR / ONE (a few glows): the particle's colour added in full - its alpha takes no part.
static func _invdest_add_shader() -> Shader:
	if _invdest_add == null:
		_invdest_add = Shader.new()
		_invdest_add.code = SCREEN_SHADER.replace("render_mode blend_mix,", "render_mode blend_add, fog_disabled,").replace(
				"""	vec3 c = t.rgb * COLOR.rgb;
	float m = max(max(c.r, c.g), max(c.b, 0.001));
	ALBEDO = c / m;
	ALPHA = m * t.a * COLOR.a;""", """	ALBEDO = t.rgb * COLOR.rgb;""").replace("//TAIL", "ALBEDO *= soft;")
	return _invdest_add


## The client's multiply blend (src DESTCOLOR, dst INVSRCALPHA or ZERO): what is behind x (the particle's colour + the
## part its alpha lets through) - a tint that darkens or colours, never glows (the Shaman's poison mist).
static func _multiply_shader() -> Shader:
	if _multiply == null:
		_multiply = Shader.new()
		_multiply.code = SCREEN_SHADER.replace("render_mode blend_mix,", "render_mode blend_mul, fog_disabled,").replace(
				"""	vec3 c = t.rgb * COLOR.rgb;
	float m = max(max(c.r, c.g), max(c.b, 0.001));
	ALBEDO = c / m;
	ALPHA = m * t.a * COLOR.a;""", """	float a = t.a * COLOR.a;
	ALBEDO = clamp(t.rgb * COLOR.rgb + vec3(1.0 - a), 0.0, 1.0);   // the blend exactly, as the card clamped it""").replace(
				"//TAIL", "ALBEDO = mix(vec3(1.0), ALBEDO, soft);")
	return _multiply


## Camera-facing particle quads with the client's screen blend (src SRCALPHA, dst INVSRCCOLOR): black adds nothing,
## the colour-ramp alpha fades each particle in and out.
static func _screen_shader() -> Shader:
	if _screen == null:
		_screen = Shader.new()
		_screen.code = SCREEN_SHADER.replace("//TAIL", "ALPHA *= soft;")
	return _screen


## (all particle shaders, owner 2026-11-09 - spell effects "a little rough": the colour ramps read as the gamma colours
## they are; soft edges against the depth behind; //TAIL is each blend's own way to apply the fade)
const GLOW_BOOST := 1.6
const SCREEN_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform float soft_dist = 0.3;
global uniform float remaster_fx;
const float GLOW_BOOST = 1.6;
uniform float shape = 0.0;                     // remastered: the sprite drawn by shape (SHAPES), not the picture
uniform vec3 shape_col = vec3(1.0);
uniform float ring_r = 0.6;
uniform sampler2D shape_noise : filter_linear_mipmap, repeat_enable;
varying vec2 pinfo;                            // x its age (0 .. 1), y a number of its own

vec3 hue_of(float h) {
	return clamp(abs(fract(h + vec3(0.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0) - 1.0, 0.0, 1.0);
}

// REMASTERED SPRITES (owner 2026-12-07: "drawn light rather than emitted light ... you can see its pixelation"): the
// client's 32-pixel pictures stretched over metres, redrawn from their own kind - a glow, a four-point glint, a ring,
// a rainbow, a puff of smoke, a flame - in the picture's own colour, by maths: sharp at any size, light that's really
// bright at its heart. Its motion, colour over time, size and timing stay the client's own.
vec4 shaped(vec2 uv0) {
	vec2 uv = uv0 * 2.0 - 1.0;
	float r = length(uv);
	float s = pinfo.y;
	vec3 c = shape_col;
	if (shape < 1.5) {
		float core = exp(-r * r * 30.0);
		float halo = exp(-r * r * 5.0) * 0.55 + pow(clamp(1.0 - r, 0.0, 1.0), 2.0) * 0.2;
		return vec4(mix(c, vec3(1.0), core * 0.7), clamp(core + halo, 0.0, 1.0));
	} else if (shape < 2.5) {
		float w = max(0.018, fwidth(uv.x) * 1.3);
		float sx = exp(-abs(uv.y) / w) * pow(clamp(1.0 - abs(uv.x), 0.0, 1.0), 2.0);
		float sy = exp(-abs(uv.x) / w) * pow(clamp(1.0 - abs(uv.y), 0.0, 1.0), 2.0);
		float core = exp(-r * r * 70.0) + exp(-r * r * 9.0) * 0.3;
		float v = clamp(sx + sy + core, 0.0, 1.0);
		return vec4(mix(c, vec3(1.0), clamp(core * 0.8 + (sx + sy) * 0.3, 0.0, 1.0)), v);
	} else if (shape < 3.5 || shape > 6.5) {
		float n = texture(shape_noise, vec2(atan(uv.y, uv.x) / 6.2832 * 3.0 + s, r * 0.5 + TIME * 0.2)).r;
		float noisy = step(6.5, shape);
		float w = 0.06 + fwidth(r) + noisy * (0.05 + 0.12 * n);
		float band = exp(-pow((r - ring_r) / w, 2.0));
		return vec4(mix(c, vec3(1.0), band * 0.3), band * mix(1.0, 0.6 + 0.6 * n, noisy));
	} else if (shape < 4.5) {
		float w = 0.05 + fwidth(r);
		float d = (r - ring_r) / w;
		float band = smoothstep(1.0, 0.2, abs(d));
		vec3 spec = hue_of(clamp((0.7 - d) / 1.4, 0.0, 1.0) * 0.8);   // (red outside to violet in, the whole band)
		vec3 inner = vec3(0.2, 0.35, 1.0) * smoothstep(ring_r, 0.0, r) * 0.25;
		return vec4(spec * band + inner, clamp(band + length(inner), 0.0, 1.0));
	} else if (shape < 5.5) {
		vec2 o = vec2(s * 3.1, s * 1.7);
		float n1 = texture(shape_noise, uv0 * 0.6 + o + vec2(TIME * 0.03, 0.0)).r;
		float n2 = texture(shape_noise, uv0 * 1.3 - o + vec2(0.0, TIME * 0.05)).r;
		float d = clamp(1.0 - r, 0.0, 1.0);
		float dens = smoothstep(0.12, 0.7, d * (0.45 + 0.9 * (n1 * 0.6 + n2 * 0.4)));
		return vec4(c * (0.75 + 0.35 * n2), dens);
	}
	float age = clamp(pinfo.x, 0.0, 1.0);
	float n1 = texture(shape_noise, uv0 * 0.8 + vec2(s, TIME * 0.35 + s)).r;
	float n2 = texture(shape_noise, uv0 * 1.7 + vec2(-s, TIME * 0.8)).r;
	float dens = clamp(1.0 - r * 1.1, 0.0, 1.0) * (0.35 + 1.3 * (n1 * 0.65 + n2 * 0.35)) - age * 0.6;
	float a = smoothstep(0.0, 0.22, dens);
	float heat = clamp(dens * 1.7, 0.0, 1.0);
	vec3 col = mix(c * vec3(0.55, 0.12, 0.04), c, smoothstep(0.05, 0.45, heat));
	col = mix(col, mix(c, vec3(1.0), 0.75), smoothstep(0.65, 1.0, heat));
	return vec4(col, a);
}

void vertex() {
	vec3 lo = COLOR.rgb / 12.92;
	vec3 hi = pow((COLOR.rgb + 0.055) / 1.055, vec3(2.4));
	COLOR.rgb = mix(hi, lo, vec3(lessThan(COLOR.rgb, vec3(0.04045))));
	mat4 w = mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]), normalize(INV_VIEW_MATRIX[2]), MODEL_MATRIX[3]);
	float a = INSTANCE_CUSTOM.x;
	w = w * mat4(vec4(cos(a), -sin(a), 0.0, 0.0), vec4(sin(a), cos(a), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_MATRIX = VIEW_MATRIX * w;
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
			vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
			vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	pinfo = vec2(INSTANCE_CUSTOM.y, fract(float(INSTANCE_ID) * 0.6180339) * 10.0);
}

void fragment() {
	vec4 t = texture(tex, UV);
	if (shape > 0.5 && remaster_fx > 0.5) {
		t = shaped(UV);
	}
	// remastered: a sprite whose picture doesn't fade out by its own edge (the lifetap's cloud.png, firegrey2: up to a
	// third opaque at the border) drew as a square card - the hard edges of overlapping quads read as a box (owner
	// 2026-12-06: "poison effects ... that looked square"). Faded to nothing over the outer 14% of the quad.
	vec2 edge = abs(UV * 2.0 - 1.0);
	t *= mix(1.0, (1.0 - smoothstep(0.72, 1.0, edge.x)) * (1.0 - smoothstep(0.72, 1.0, edge.y)), remaster_fx);
	vec3 c = t.rgb * COLOR.rgb;
	float m = max(max(c.r, c.g), max(c.b, 0.001));
	ALBEDO = c / m;
	ALPHA = m * t.a * COLOR.a;
	float soft = 1.0;
	if (soft_dist > 0.0) {
		float d = texture(depth_tex, SCREEN_UV).r;
		vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
		soft = clamp((VERTEX.z - v.z / v.w) / soft_dist, 0.0, 1.0);
	}
	//TAIL
}
"""


