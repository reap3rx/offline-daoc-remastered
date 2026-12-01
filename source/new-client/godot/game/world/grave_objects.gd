extends RefCounted
## The Hardcore world's graveyards (owner 2026-11-30; the server's Graveyard.cs) - the pieces the game has no model for,
## drawn here by their object model numbers (the ordinary level 10+ grave is the realm's own gravestone, 145 / 636 / 637):
##   32041-32043  a monument (Albion, Midgard, Hibernia): a tall carved stone on a plinth - Albion's obelisk, Midgard's
##                runestone, Hibernia's high cross (32044-32046: the same in the Veterans' Ground)
##   32051-32053  a tomb: a raised stone sarcophagus on a step, its lid carved, a realm touch at its head (32054-32056)
##   32061-32063  a mausoleum: a small columned house of the dead with a dark door, lions or urns at its steps (32064-32066)
##   32071-32073  the memorial wall: the housing garden's long stone wall, rows of small bronze plaques along it, candles
##                (32078-32080: the Veterans' Ground's)
##   32074-32076  the ossuary: a small stone chapel with a dark doorway and a lantern
##   32077        the graveyard's gate: two stone posts with lanterns, an iron lintel
##   32081-32083  the memorial plaza (owner 2026-12-01, where the neighbourhood's marketplace stood): a paved round with
##                the realm's fountain, benches, lamp posts, hedges with four gates, trees, flowers and a garden - laid on
##                the ground once placed (placed()), the zone's own fixtures there taken away, and the lots' signposts
##   32084        holy ground: an extension neighbourhood's marker (nothing drawn; its lots' signposts taken away)
## Everything that stands has collision (owner: "the memorial wall does not have collisions"), and a grave is picked
## by its whole shape (pick_box), not a point at its foot.
## Built from boxes and cylinders in shared materials (a graveyard has thousands of graves), dressed in the game's own
## stone (owner 2026-11-30: "if the bigger graves could use textures from in game, it might help them look like they fit"):
## each realm's housing masonry for steps, plinths and walls, its smooth stone for the carved parts; with the housing
## garden's own wall, lions and urns where they fit. Each carries its realm's emblem (the game's realm logos) - carved
## grey in the Field of the Fallen, in the realm's colour in the Veterans' Ground (owner: "greyed out for PVE deaths and
## in the realm's color for PVP graves").

const Housing := preload("res://game/world/housing.gd")

static var _mats := {}
static var _meshes := {}
static var _noise: NoiseTexture2D


static func is_custom(model: int) -> bool:
	return (model >= 32041 and model <= 32046) or (model >= 32051 and model <= 32056) or (model >= 32061 and model <= 32066) \
			or (model >= 32071 and model <= 32084)


static func make(model: int) -> Node3D:
	if model >= 32041 and model <= 32046:
		return _monument((model - 32041) % 3, model >= 32044)
	if model >= 32051 and model <= 32056:
		return _tomb((model - 32051) % 3, model >= 32054)
	if model >= 32061 and model <= 32066:
		return _mausoleum((model - 32061) % 3, model >= 32064)
	if model >= 32071 and model <= 32073:
		return _wall(model - 32071, false)
	if model >= 32078 and model <= 32080:
		return _wall(model - 32078, true)
	if model >= 32074 and model <= 32076:
		return _ossuary(model - 32074)
	if model == 32077:
		return _gate()
	if model >= 32081 and model <= 32083:
		var p := Node3D.new()
		p.name = "MemorialPlaza"
		p.set_meta("plaza_realm", model - 32081)
		p.set_meta("pick_box", [Vector3(3.0, 2.0, 3.0), Vector3(0, 1.0, 0)])
		return p
	if model == 32084:
		var h := Node3D.new()
		h.name = "HolyGround"
		h.set_meta("holy_ground", true)
		return h
	return null


# ---------------------------------------------------------------- materials

## The realms' stone: Albion's pale limestone, Midgard's dark granite, Hibernia's mossy grey.
const STONE := [Color(0.72, 0.70, 0.64), Color(0.38, 0.38, 0.40), Color(0.55, 0.58, 0.52)]
const STONE_DARK := [Color(0.50, 0.48, 0.44), Color(0.24, 0.24, 0.26), Color(0.36, 0.40, 0.34)]


static func _grain() -> NoiseTexture2D:
	if _noise == null:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 0.06
		n.fractal_octaves = 4
		_noise = NoiseTexture2D.new()
		_noise.width = 256
		_noise.height = 256
		_noise.seamless = true
		_noise.noise = n
		_noise.color_ramp = Gradient.new()
		_noise.color_ramp.set_color(0, Color(0.72, 0.72, 0.72))
		_noise.color_ramp.set_color(1, Color(1.0, 1.0, 1.0))
	return _noise


## The realms' own stone (content/housing/textures): their masonry, and a smoother stone for what is carved.
const MASONRY := ["alb_stone_lvl2", "mid_stone_lvl1", "hib_borderstonerough2"]
const CARVED := ["bmarblit", "mid_stone_slab_hd", "m_lichenstone01"]
const TEX_DIR := "res://content/housing/textures/"
const LOGOS := ["res://content/monsters/effects/logo_blurin_alb/textures/%s/alb_logo.png",
		"res://content/monsters/effects/logo_blurin_mid/textures/%s/mid_logo.png",
		"res://content/monsters/effects/logo_blurin_hib/textures/%s/hib_logo.png"]
const REALM_COLOUR := [Color(0.78, 0.12, 0.1), Color(0.16, 0.34, 0.9), Color(0.15, 0.68, 0.25)]


static var _texs := {}


## A texture by its path: imported, or read straight from the file (the effects' logos aren't imported).
static func _file_tex(p: String) -> Texture2D:
	if _texs.has(p):
		return _texs[p]
	var t: Texture2D = null
	if ResourceLoader.exists(p):
		var r = load(p)
		if r is Texture2D:
			t = r
	if t == null and FileAccess.file_exists(p):
		var img := Image.load_from_file(ProjectSettings.globalize_path(p))
		if img and not img.is_empty():
			img.generate_mipmaps()
			t = ImageTexture.create_from_image(img)
	_texs[p] = t
	return t


static func _tex(name: String) -> Texture2D:
	for q in ["x4plus", "original"]:
		var t := _file_tex(TEX_DIR + q + "/" + name + ".png")
		if t:
			return t
	return null


## dark: the masonry (steps, plinths, walls); otherwise the carved stone.
static func _stone(realm: int, dark := false) -> StandardMaterial3D:
	var key := "stone%d%s" % [realm, "d" if dark else ""]
	if not _mats.has(key):
		var r := clampi(realm, 0, 2)
		var m := StandardMaterial3D.new()
		var t := _tex((MASONRY if dark else CARVED)[r])
		m.uv1_triplanar = true
		if t:
			m.albedo_texture = t
			m.albedo_color = Color(0.92, 0.9, 0.86) if dark else Color(0.84, 0.83, 0.8)
			m.uv1_scale = Vector3.ONE * (0.4 if dark else 0.55)
		else:
			m.albedo_color = (STONE_DARK if dark else STONE)[r]
			m.albedo_texture = _grain()
			m.uv1_scale = Vector3(0.6, 0.6, 0.6)
		m.roughness = 0.95
		_mats[key] = m
	return _mats[key]


static var _emblem_shader: Shader


## The realm's emblem on a face: carved grey (the Field of the Fallen) or in the realm's colour (the Veterans' Ground).
static func _emblem(root: Node3D, realm: int, rvr: bool, pos: Vector3, size: float, yaw := 0.0) -> void:
	var r := clampi(realm, 0, 2)
	var key := "emblem%d%s" % [r, "v" if rvr else ""]
	if not _mats.has(key):
		var logo: Texture2D = null
		for q in ["x4plus", "original"]:
			logo = _file_tex(String(LOGOS[r]) % q)
			if logo:
				break
		if logo == null:
			_mats[key] = null
		else:
			if _emblem_shader == null:
				_emblem_shader = Shader.new()
				_emblem_shader.code = """shader_type spatial;
uniform sampler2D logo : source_color, filter_linear_mipmap;
uniform vec3 tint = vec3(0.5);
uniform float carved = 1.0;
void fragment() {
	vec4 c = texture(logo, UV);
	float l = dot(c.rgb, vec3(0.3, 0.59, 0.11));
	ALBEDO = carved > 0.5 ? vec3(0.30, 0.29, 0.28) * (0.65 + 0.5 * l) : tint * (0.55 + 0.6 * l);
	ROUGHNESS = carved > 0.5 ? 0.95 : 0.45;
	METALLIC = carved > 0.5 ? 0.0 : 0.4;
	EMISSION = carved > 0.5 ? vec3(0.0) : tint * 0.22;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.35;
}"""
			var m := ShaderMaterial.new()
			m.shader = _emblem_shader
			m.set_shader_parameter("logo", logo)
			m.set_shader_parameter("tint", REALM_COLOUR[r])
			m.set_shader_parameter("carved", 0.0 if rvr else 1.0)
			_mats[key] = m
	if _mats[key] == null:
		return
	var qkey := "quad%.2f" % size
	if not _meshes.has(qkey):
		var q := QuadMesh.new()
		q.size = Vector2(size, size)
		_meshes[qkey] = q
	var mi := MeshInstance3D.new()
	mi.mesh = _meshes[qkey]
	mi.material_override = _mats[key]
	mi.position = pos
	mi.rotation.y = yaw
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)


static func _mat(key: String, color: Color, metallic := 0.0, roughness := 0.8, emit := Color(0, 0, 0)) -> StandardMaterial3D:
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.metallic = metallic
		m.roughness = roughness
		if emit != Color(0, 0, 0):
			m.emission_enabled = true
			m.emission = emit
			m.emission_energy_multiplier = 1.6
		_mats[key] = m
	return _mats[key]


static func _box(root: Node3D, size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var key := "box%s" % size
	if not _meshes.has(key):
		var b := BoxMesh.new()
		b.size = size
		_meshes[key] = b
	var mi := MeshInstance3D.new()
	mi.mesh = _meshes[key]
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	root.add_child(mi)
	return mi


static func _cyl(root: Node3D, r_top: float, r_bot: float, h: float, pos: Vector3, mat: Material, sides := 12) -> MeshInstance3D:
	var key := "cyl%.2f_%.2f_%.2f_%d" % [r_top, r_bot, h, sides]
	if not _meshes.has(key):
		var c := CylinderMesh.new()
		c.top_radius = r_top
		c.bottom_radius = r_bot
		c.height = h
		c.radial_segments = sides
		c.rings = 1
		_meshes[key] = c
	var mi := MeshInstance3D.new()
	mi.mesh = _meshes[key]
	mi.material_override = mat
	mi.position = pos
	root.add_child(mi)
	return mi


static func _prism(root: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var key := "prism%s" % size
	if not _meshes.has(key):
		var p := PrismMesh.new()
		p.size = size
		_meshes[key] = p
	var mi := MeshInstance3D.new()
	mi.mesh = _meshes[key]
	mi.material_override = mat
	mi.position = pos
	root.add_child(mi)
	return mi


## What stands in the way: a box on the wall layer (the player's collider stops at it).
static func _solid(root: Node3D, size: Vector3, pos: Vector3, yaw := 0.0) -> void:
	var body := StaticBody3D.new()
	body.name = "Solid"
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	shape.shape = bs
	shape.position = pos
	shape.rotation.y = yaw
	body.add_child(shape)
	root.add_child(body)


## A thing's footprint for clicking (ServerWorld's pick shape: size, centre).
static func _pick(root: Node3D, size: Vector3, centre: Vector3) -> void:
	root.set_meta("pick_box", [size, centre])


static func _housing(root: Node3D, file: String, pos: Vector3, yaw := 0.0, scale := 1.0) -> Node3D:
	var n := Housing._make(file, false, "")
	if n == null:
		return null
	n.position = pos
	n.rotation.y = yaw
	n.scale = Vector3.ONE * scale
	root.add_child(n)
	return n


static func _lantern(root: Node3D, pos: Vector3, energy := 0.9, rng := 5.0) -> void:
	var glass := _mat("lantern_glass", Color(1.0, 0.8, 0.45), 0.0, 0.4, Color(1.0, 0.7, 0.35))
	var iron := _mat("iron", Color(0.08, 0.08, 0.08), 0.7, 0.5)
	_box(root, Vector3(0.22, 0.3, 0.22), pos, glass)
	_box(root, Vector3(0.28, 0.04, 0.28), pos + Vector3(0, 0.17, 0), iron)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.72, 0.4)
	l.light_energy = energy
	l.omni_range = rng
	l.position = pos
	l.distance_fade_enabled = true
	l.distance_fade_begin = 45.0
	l.distance_fade_length = 15.0
	root.add_child(l)


# ---------------------------------------------------------------- the graves

## A monument: a stepped plinth and the realm's tall stone.
static func _monument(realm: int, rvr := false) -> Node3D:
	var root := Node3D.new()
	root.name = "Monument"
	var st := _stone(realm)
	var dk := _stone(realm, true)
	_box(root, Vector3(1.5, 0.25, 1.1), Vector3(0, 0.125, 0), dk)
	_box(root, Vector3(1.15, 0.35, 0.8), Vector3(0, 0.425, 0), st)
	match realm:
		0:   # Albion: an obelisk with a capstone
			_cyl(root, 0.22, 0.34, 2.3, Vector3(0, 1.75, 0), st, 4).rotation.y = PI / 4
			_prism(root, Vector3(0.32, 0.35, 0.32), Vector3(0, 3.07, 0), st).rotation.y = PI / 4
		1:   # Midgard: a tall runestone, rough and leaning a touch
			var s := _box(root, Vector3(0.75, 2.2, 0.28), Vector3(0, 1.7, 0), st)
			s.rotation = Vector3(0.03, 0.0, -0.04)
			var rune := _mat("rune", Color(0.55, 0.12, 0.08), 0.0, 0.7)
			for i in 4:
				_box(root, Vector3(0.42 - i * 0.06, 0.05, 0.02), Vector3(0, 1.2 + i * 0.32, 0.15), rune)
		_:   # Hibernia: a high cross with its ring
			_box(root, Vector3(0.32, 2.3, 0.22), Vector3(0, 1.75, 0), st)
			_box(root, Vector3(1.15, 0.28, 0.22), Vector3(0, 2.35, 0), st)
			var ring := MeshInstance3D.new()
			var t := TorusMesh.new()
			t.inner_radius = 0.33
			t.outer_radius = 0.44
			t.rings = 16
			t.ring_segments = 6
			ring.mesh = t
			ring.material_override = st
			ring.rotation.x = PI / 2
			ring.position = Vector3(0, 2.35, 0)
			root.add_child(ring)
	var plate := _mat("bronze", Color(0.45, 0.32, 0.15), 0.8, 0.45)
	_box(root, Vector3(0.6, 0.22, 0.02), Vector3(0, 0.45, 0.41), plate)
	match realm:
		0:
			_emblem(root, realm, rvr, Vector3(0, 1.45, 0.218), 0.4)
		1:
			_emblem(root, realm, rvr, Vector3(0, 2.35, 0.155), 0.5)
		_:
			_emblem(root, realm, rvr, Vector3(0, 2.35, 0.125), 0.5)
	_solid(root, Vector3(1.5, 3.0, 1.1), Vector3(0, 1.5, 0))
	_pick(root, Vector3(1.6, 3.2, 1.2), Vector3(0, 1.6, 0))
	return root


## A tomb: a raised sarcophagus on a step, its lid ridged.
static func _tomb(realm: int, rvr := false) -> Node3D:
	var root := Node3D.new()
	root.name = "Tomb"
	var st := _stone(realm)
	var dk := _stone(realm, true)
	_box(root, Vector3(1.6, 0.22, 2.8), Vector3(0, 0.11, 0), dk)
	_box(root, Vector3(1.15, 0.8, 2.3), Vector3(0, 0.62, 0), st)
	_box(root, Vector3(1.3, 0.12, 2.45), Vector3(0, 1.08, 0), dk)
	_prism(root, Vector3(1.2, 0.28, 2.4), Vector3(0, 1.28, 0), st)
	for z in [-0.75, 0.0, 0.75]:                          # the panels along its sides
		_box(root, Vector3(1.18, 0.5, 0.5), Vector3(0, 0.62, z), dk)
	var plate := _mat("bronze", Color(0.45, 0.32, 0.15), 0.8, 0.45)
	_box(root, Vector3(0.7, 0.3, 0.02), Vector3(0, 0.66, 1.16), plate)
	_emblem(root, realm, rvr, Vector3(0.6, 0.66, 0.0), 0.42, PI / 2)       # on each long side
	_emblem(root, realm, rvr, Vector3(-0.6, 0.66, 0.0), 0.42, -PI / 2)
	# its head: a small marker in the realm's way
	if realm == 2:
		_box(root, Vector3(0.18, 1.0, 0.14), Vector3(0, 1.6, -1.05), st)
		_box(root, Vector3(0.6, 0.16, 0.14), Vector3(0, 1.8, -1.05), st)
	else:
		_box(root, Vector3(0.9, 0.9, 0.16), Vector3(0, 1.55, -1.12), st)
	_solid(root, Vector3(1.6, 1.5, 2.8), Vector3(0, 0.75, 0))
	_pick(root, Vector3(1.7, 1.8, 2.9), Vector3(0, 0.9, 0))
	return root


## A mausoleum: a platform, four columns, walls, a gabled roof and a dark door; lions at the steps.
static func _mausoleum(realm: int, rvr := false) -> Node3D:
	var root := Node3D.new()
	root.name = "Mausoleum"
	var st := _stone(realm)
	var dk := _stone(realm, true)
	var dark := _mat("doorway", Color(0.03, 0.03, 0.035), 0.0, 1.0)
	_box(root, Vector3(6.4, 0.5, 7.4), Vector3(0, 0.25, 0), dk)                 # platform
	_box(root, Vector3(4.6, 0.25, 0.9), Vector3(0, 0.12, 4.0), dk)              # the step
	_box(root, Vector3(5.2, 3.6, 5.0), Vector3(0, 2.3, -0.8), st)               # the house
	_box(root, Vector3(1.6, 2.6, 0.08), Vector3(0, 1.8, 1.72), dark)            # its door
	for x in [-2.3, -0.9, 0.9, 2.3]:                                             # the portico's columns
		_cyl(root, 0.24, 0.27, 3.6, Vector3(x, 2.3, 2.6), st, 10)
	_box(root, Vector3(5.6, 0.4, 7.0), Vector3(0, 4.3, 0.0), dk)                # the entablature
	_prism(root, Vector3(5.8, 1.5, 7.2), Vector3(0, 5.25, 0.0), st)             # the roof
	var plate := _mat("bronze", Color(0.45, 0.32, 0.15), 0.8, 0.45)
	_box(root, Vector3(1.8, 0.35, 0.03), Vector3(0, 3.8, 1.73), plate)          # the name over the door
	_emblem(root, realm, rvr, Vector3(0, 4.95, 3.62), 1.0)                       # in the pediment
	_lantern(root, Vector3(-1.1, 2.9, 1.8), 0.5, 4.0)
	if realm == 0:
		_housing(root, "models/obj_ext_lion_statue.gltf", Vector3(-2.0, 0.0, 4.2), 0.0)
		_housing(root, "models/obj_ext_lion_statue.gltf", Vector3(2.0, 0.0, 4.2), 0.0)
	else:
		_housing(root, "models/obj_ext_urn_02.gltf", Vector3(-2.0, 0.0, 4.2))
		_housing(root, "models/obj_ext_urn_02.gltf", Vector3(2.0, 0.0, 4.2))
	_solid(root, Vector3(5.4, 4.0, 5.2), Vector3(0, 2.0, -0.8))                 # (it stands in the way)
	for x in [-2.3, -0.9, 0.9, 2.3]:
		_solid(root, Vector3(0.5, 3.6, 0.5), Vector3(x, 2.3, 2.6))
	_pick(root, Vector3(6.4, 5.5, 7.4), Vector3(0, 2.75, 0))
	return root


# ---------------------------------------------------------------- the gate

## The memorial wall: the garden wall, rows of bronze plaques, a candle shelf.
static func _wall(realm: int, rvr := false) -> Node3D:
	var root := Node3D.new()
	root.name = "MemorialWall"
	var st := _stone(realm)
	var dk := _stone(realm, true)
	_box(root, Vector3(9.0, 2.4, 0.6), Vector3(0, 1.2, 0.22), st)               # the face the plaques hang on
	_box(root, Vector3(9.6, 0.3, 1.0), Vector3(0, 0.15, 0.3), dk)               # its footing
	for x in [-4.85, 4.85]:                                                     # a pillar at each end
		_box(root, Vector3(0.8, 2.9, 0.9), Vector3(x, 1.45, 0.25), dk)
		_prism(root, Vector3(0.8, 0.4, 0.9), Vector3(x, 3.1, 0.25), dk)
	_box(root, Vector3(9.4, 0.25, 0.5), Vector3(0, 2.45, 0.35), dk)             # its coping
	var plate := _mat("bronze", Color(0.45, 0.32, 0.15), 0.8, 0.45)
	for row in 4:
		for col in 14:
			_box(root, Vector3(0.44, 0.24, 0.02), Vector3(-4.0 + col * 0.615, 0.65 + row * 0.42, 0.535), plate)
	_box(root, Vector3(9.0, 0.08, 0.3), Vector3(0, 0.38, 0.6), dk)              # the candle shelf
	var wax := _mat("candle", Color(0.95, 0.9, 0.8), 0.0, 0.6, Color(1.0, 0.75, 0.4))
	for i in 9:
		_cyl(root, 0.03, 0.035, 0.12 + 0.04 * (i % 3), Vector3(-3.8 + i * 0.95, 0.48, 0.62), wax, 6)
	_emblem(root, realm, rvr, Vector3(0, 2.12, 0.54), 0.36)
	_lantern(root, Vector3(-4.9, 2.2, 0.7), 0.7, 5.0)
	_lantern(root, Vector3(4.9, 2.2, 0.7), 0.7, 5.0)
	_solid(root, Vector3(10.5, 2.9, 1.0), Vector3(0, 1.45, 0.3))
	_pick(root, Vector3(10.5, 3.0, 1.6), Vector3(0, 1.5, 0.4))
	return root


## The ossuary: a small chapel, a dark doorway and a lantern over it.
static func _ossuary(realm: int) -> Node3D:
	var root := Node3D.new()
	root.name = "Ossuary"
	var st := _stone(realm)
	var dk := _stone(realm, true)
	var dark := _mat("doorway", Color(0.03, 0.03, 0.035), 0.0, 1.0)
	_box(root, Vector3(4.0, 0.3, 4.6), Vector3(0, 0.15, 0), dk)
	_box(root, Vector3(3.6, 3.0, 4.0), Vector3(0, 1.8, -0.2), st)
	_prism(root, Vector3(4.0, 1.4, 4.4), Vector3(0, 4.0, -0.2), dk)
	_box(root, Vector3(1.1, 2.0, 0.06), Vector3(0, 1.3, 1.82), dark)
	_lantern(root, Vector3(0, 2.6, 1.95), 0.8, 5.0)
	_emblem(root, realm, false, Vector3(0, 2.95, 1.83), 0.5)
	_solid(root, Vector3(3.6, 3.2, 4.0), Vector3(0, 1.6, -0.2))
	_pick(root, Vector3(4.0, 4.6, 4.6), Vector3(0, 2.3, 0))
	return root


## The gate: two stone posts with caps and a dark iron lintel.
static func _gate() -> Node3D:
	var root := Node3D.new()
	root.name = "GraveyardGate"
	var st := _stone(0, true)
	var iron := _mat("iron", Color(0.08, 0.08, 0.08), 0.7, 0.5)
	for x in [-2.6, 2.6]:
		_box(root, Vector3(0.7, 3.2, 0.7), Vector3(x, 1.6, 0), st)
		_box(root, Vector3(0.9, 0.25, 0.9), Vector3(x, 3.32, 0), st)
		_prism(root, Vector3(0.7, 0.45, 0.7), Vector3(x, 3.67, 0), st)
		_lantern(root, Vector3(x, 2.6, 0.45), 0.6, 4.5)
	_box(root, Vector3(4.6, 0.12, 0.12), Vector3(0, 3.0, 0), iron)
	for x in [-1.6, -0.8, 0.0, 0.8, 1.6]:                  # the lintel's spikes
		_prism(root, Vector3(0.1, 0.35, 0.1), Vector3(x, 3.23, 0), iron)
	for x in [-2.6, 2.6]:
		_solid(root, Vector3(0.8, 3.4, 0.8), Vector3(x, 1.7, 0))
	return root


## A node's drawn extent in its own space (its meshes').
static func _bounds(n: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		var t := Transform3D.IDENTITY
		var p: Node = m
		while p != null and p != n:
			if p is Node3D:
				t = (p as Node3D).transform * t
			p = p.get_parent()
		var b := t * m.mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


# ---------------------------------------------------------------- the memorial plaza

## The stock gravestones (145 / 636 / 637) stand in the way too, and are clicked by their stone.
const STOCK_STONES := [145, 636, 637]


## ServerWorld: an object of ours was placed (holder at its spot, heading applied). The plaza is laid on the ground
## here, where the zone and its heights are known; holy ground takes the lots' signposts away.
static func placed(world: Node, holder: Node3D, model: Node3D, model_id: int) -> void:
	if model_id in STOCK_STONES:
		_solid(model, Vector3(0.9, 1.3, 0.45), Vector3(0, 0.65, 0))
		_pick(model, Vector3(1.0, 1.5, 0.6), Vector3(0, 0.75, 0))
		return
	var zone = world.get("zone")
	if zone == null or not is_instance_valid(zone):
		return
	var at := holder.global_position
	var size_m: float = float(zone.info.get("size_m", 1638.4)) if zone.get("info") is Dictionary else 1638.4
	if at.x < 0.0 or at.z < 0.0 or at.x > size_m or at.z > size_m:
		return                                             # (another zone's: its own load takes care of it)
	if model.has_meta("plaza_realm") or model.has_meta("holy_ground"):
		if zone.has_method("hide_fixtures"):
			zone.hide_fixtures(Vector2.ZERO, 0.0, "housesign")
			if model.has_meta("plaza_realm"):
				zone.hide_fixtures(Vector2(at.x, at.z), PLAZA_R)
	if model.has_meta("plaza_realm") and model.get_child_count() == 0:
		_build_plaza(model, int(model.get_meta("plaza_realm")), zone, at)


const PLAZA_R := 30.0
const PATH_W := 3.2
const ROUND_R := 10.5


## The plaza: paving draped on the ground (a round about the fountain, four walks to the gates), the fountain, benches
## round it and facing the walls, lamp posts, a hedge square with a gate on each side, trees in its corners, flowers by
## the gates and a small garden. x east, z south (the server's walls stand north-west and north-east, the ossuary
## south-west, the Gravekeeper and the arrival by the south gate).
static func _build_plaza(root: Node3D, realm: int, zone, centre: Vector3) -> void:
	var content := Node3D.new()
	content.name = "Plaza"
	root.add_child(content)
	content.global_transform = Transform3D(Basis.IDENTITY, centre)      # (world-aligned, whatever its heading)
	var hl := func(x: float, z: float) -> float:
		return float(zone.height_at(centre.x + x, centre.z + z)) - centre.y
	var at := func(x: float, z: float) -> Vector3:
		return Vector3(x, float(hl.call(x, z)), z)
	# the paving, laid over the ground in the realm's stone: the round about the fountain with a carved rim, the four
	# walks to the gates, short walks to the walls and the ossuary
	var flat := []
	var rim := []
	var segs := 72
	for ri in 10:
		var r0 := float(ri)
		var r1 := minf(float(ri + 1), ROUND_R - 0.6)
		if r0 >= r1:
			break
		for k in segs:
			flat.append(_ring_quad(r0, r1, TAU * k / segs, TAU * (k + 1) / segs))
	for k in segs:
		rim.append(_ring_quad(ROUND_R - 0.6, ROUND_R, TAU * k / segs, TAU * (k + 1) / segs))
	for d in [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)]:
		flat.append_array(_walk(d * (ROUND_R - 0.4), d * (PLAZA_R - 1.4), PATH_W))
	for to in [Vector2(-10.6, -10.6), Vector2(10.6, -10.6), Vector2(-14.2, 12.6)]:
		flat.append_array(_walk(to.normalized() * (ROUND_R - 0.4), to, 1.8))
	content.add_child(_drape(hl, flat, _stone(realm, true), "Paving"))
	content.add_child(_drape(hl, rim, _stone(realm), "PavingRim"))
	# the fountain
	var fountain := _housing(content, "models/obj_ext_fountain_0%d.gltf" % [4 if realm == 0 else (2 if realm == 1 else 5)],
			at.call(0.0, 0.0), 0.0, 1.0)
	if fountain:
		var fb := _bounds(fountain)
		var want := 5.0                                    # (a plaza's centrepiece: some five metres across)
		var k := want / maxf(0.5, maxf(fb.size.x, fb.size.z))
		fountain.scale = Vector3.ONE * clampf(k, 1.0, 3.0)
		fb = _bounds(fountain)
		_solid(content, Vector3(fb.size.x * fountain.scale.x * 0.9, 1.2, fb.size.z * fountain.scale.z * 0.9),
				at.call(0.0, 0.0) + Vector3(0, 0.6, 0))
	# benches about the fountain (clear of the walks), and two before the walls of the fallen
	for deg in [25.0, 65.0, 115.0, 155.0, 205.0, 245.0, 295.0, 335.0]:
		var a := deg_to_rad(deg)
		var p := Vector2(cos(a), sin(a)) * 7.4
		_bench(content, at.call(p.x, p.y), Vector2(-p.x, -p.y))
	for s in [-1.0, 1.0]:
		var p := Vector2(s * 9.0, -9.0)
		_bench(content, at.call(p.x, p.y), Vector2(s, -1.0))
	# lamp posts beside the walks
	for d in [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)]:
		var side := Vector2(-d.y, d.x)
		for r in [16.0]:
			for sgn in [-1.0, 1.0]:
				var p: Vector2 = d * r + side * sgn * (PATH_W * 0.5 + 0.6)
				_lamp_post(content, at.call(p.x, p.y), realm)
	# the hedge square and its four gates
	var e := PLAZA_R - 2.0
	var gap := 3.4
	for side in [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)]:
		var along := Vector2(-side.y, side.x)
		for half in [-1.0, 1.0]:
			var a: Vector2 = side * e + along * half * gap
			var b: Vector2 = side * e + along * half * e
			_hedge_run(content, hl, a, b, realm)
		var g := _gate()
		var gp: Vector2 = side * e
		g.position = at.call(gp.x, gp.y)
		g.rotation.y = 0.0 if side.y != 0.0 else PI / 2
		content.add_child(g)
		for sgn in [-1.0, 1.0]:                           # flowers either side of each gate, inside
			var fp: Vector2 = side * (e - 2.2) + along * sgn * 5.5
			_housing(content, "models/obj_ext_flowers_0%d.gltf" % (1 + (int(absf(fp.x + fp.y)) % 4)), at.call(fp.x, fp.y), 0.0)
	# trees in the corners, a garden and a statue to the south-east, urns by the walls
	for c in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:   # the corners: a planted bed
		var tp: Vector2 = c * (e - 3.5)
		_housing(content, "models/obj_ext_garden_0%d.gltf" % [2, 4, 2, 4][(int(c.x + 1.0) + int(c.y + 1.0)) >> 1], at.call(tp.x, tp.y), PI * 0.25)
	_housing(content, "models/obj_ext_garden_01.gltf", at.call(15.0, 15.0), PI * 0.25)
	_housing(content, "models/obj_ext_statue_01.gltf", at.call(19.5, 19.5), PI * 1.25)
	_housing(content, "models/obj_ext_sundial_01.gltf", at.call(10.5, 19.0), 0.0)
	_housing(content, "models/obj_ext_bench_trellis.gltf", at.call(19.0, 10.5), PI * 0.5)
	for s in [-1.0, 1.0]:
		_housing(content, "models/obj_ext_urn_01.gltf", at.call(s * 6.5, -18.5), 0.0)
		_housing(content, "models/obj_ext_urn_01.gltf", at.call(s * 18.5, -6.5), 0.0)
	_housing(content, "models/obj_ext_garden_03.gltf", at.call(-20.0, 4.5), 0.0)


## A ring's piece (x, z corners) from r0 to r1 between angles a0 and a1.
static func _ring_quad(r0: float, r1: float, a0: float, a1: float) -> Array:
	return [Vector2(cos(a0), sin(a0)) * r0, Vector2(cos(a0), sin(a0)) * r1, Vector2(cos(a1), sin(a1)) * r1, Vector2(cos(a1), sin(a1)) * r0]


## A walk from a to b (x, z), w wide, cut into metre-long pieces so it follows the ground.
static func _walk(a: Vector2, b: Vector2, w: float) -> Array:
	var out := []
	var d := b - a
	var n := maxi(1, int(ceil(d.length())))
	var side := Vector2(-d.y, d.x).normalized() * w * 0.5
	for i in n:
		var p0 := a + d * (float(i) / n)
		var p1 := a + d * (float(i + 1) / n)
		out.append([p0 - side, p1 - side, p1, p0])                 # (in halves: the middle follows the ground too)
		out.append([p0, p1, p1 + side, p0 + side])
	return out


## Quads (x, z corners) as one mesh lying on the ground (4 cm above it), its texture by world position.
static func _drape(hl: Callable, quads: Array, mat: Material, nm: String) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for q in quads:
		var v := []
		for c in q:
			v.append(Vector3(c.x, float(hl.call(c.x, c.y)) + 0.05, c.y))
		for idx in [0, 1, 2, 0, 2, 3]:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(v[idx].x, v[idx].z) * 0.35)
			st.add_vertex(v[idx])
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = st.commit()
	var m := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
	m.uv1_triplanar = false
	m.uv1_scale = Vector3.ONE
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## A garden bench facing `toward` (a direction in x, z).
static func _bench(root: Node3D, pos: Vector3, toward: Vector2) -> void:
	var b := _housing(root, "models/obj_ext_bench_01.gltf", pos, atan2(toward.x, toward.y) + BENCH_YAW)
	if b == null:
		return


const BENCH_YAW := 0.0                                     # (the bench model's front: +z)


## A lamp post: a dark iron post, a lantern atop it.
static func _lamp_post(root: Node3D, pos: Vector3, realm: int) -> void:
	var iron := _mat("iron", Color(0.08, 0.08, 0.08), 0.7, 0.5)
	_cyl(root, 0.06, 0.09, 2.8, pos + Vector3(0, 1.4, 0), iron, 8)
	_box(root, Vector3(0.36, 0.08, 0.36), pos + Vector3(0, 0.04, 0), _stone(realm, true))
	_lantern(root, pos + Vector3(0, 2.95, 0), 0.7, 7.0)
	_solid(root, Vector3(0.25, 2.8, 0.25), pos + Vector3(0, 1.4, 0))


## A hedge from a to b (x, z), its pieces fitted to the length and each set on the ground.
static func _hedge_run(root: Node3D, hl: Callable, a: Vector2, b: Vector2, realm: int) -> void:
	var file := "models/obj_ext_hedge_0%d_4x1.gltf" % [1, 2, 3][clampi(realm, 0, 2)]
	var probe := Housing._make(file, false, "")
	if probe == null:
		return
	var len := maxf(0.5, _bounds(probe).size.x)
	probe.free()
	var d := b - a
	var n := maxi(1, int(ceil(d.length() / len)))
	var yaw := -atan2(d.y, d.x)
	for i in n:
		var c := a + d * ((float(i) + 0.5) / float(n))
		var h := _housing(root, file, Vector3(c.x, float(hl.call(c.x, c.y)), c.y), yaw)
		if h:
			h.scale.x = d.length() / float(n) / len
	_solid(root, Vector3(d.length(), 1.6, 1.0), Vector3((a.x + b.x) * 0.5, float(hl.call((a.x + b.x) * 0.5, (a.y + b.y) * 0.5)) + 0.8,
			(a.y + b.y) * 0.5), yaw)
