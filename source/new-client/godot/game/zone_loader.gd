class_name ZoneLoader
extends Node3D
## Builds one zone from MMOEngine runtime content (content/zones/zoneNNN, written by pipeline/build_zone.py):
## terrain chunks with collision, water, and every placed object drawn as MultiMesh batches with collision.

const CHUNKS := 8
const FIXTURE_CELL_M := 102.4          # fixtures are batched per 4096-unit map cell (16 x 16 per zone)
const VIEW_RANGE_PER_M := 30.0         # objects stay drawn out to 30x their own size...
const VIEW_RANGE_MIN_M := 160.0        # ...but at least this far (small props)...
const VIEW_RANGE_MAX_M := 900.0        # ...and at most this far (trees, buildings, towers)
## Options > VIDEO view distance (Graphics): every draw range above times this (zones build on worker threads - a
## plain static they can read)
static var view_mult := 1.0
const TERRAIN_SHADER := preload("res://game/terrain.gdshader")
const WATER_SHADER := preload("res://game/water.gdshader")
const TreeSwap := preload("res://game/tree_swap.gd")

var info: Dictionary
var dir: String
var heights := PackedFloat32Array()
var hsize := 0
var apron := PackedFloat32Array()      # heights_2x with one more sample all round from the neighbour zones (edge normals)
var cell := 0.0
var terrain_set := ""
var texture_set := ""
var water_mask: Image
var city := false                       # zone.json "city": the chunks are the ground (height_at casts onto them)

var materials: NifMaterials
var _terrain_mats: Array[ShaderMaterial] = []
var _water_mats: Array[ShaderMaterial] = []
## The broadleaf trees' crowns (x, y, z in the zone's frame, w = reach): where AmbientLife's falling leaves start.
var tree_crowns: Array[Vector4] = []
var model_radius := {}                  # fixture model index -> its radius, metres at scale 1 (Foliage)
var bindstones: Array[Vector3] = []     # the zone's bind stones (fixtures named "Bindstone"; zone-local): you can use them
## Trees that keep their needles (no falling leaves): by model name.
const EVERGREEN := ["pine", "evergreen", "fir", "yew", "spruce", "cedar", "holly", "dead", "conifer"]


static func evergreen(model_name: String) -> bool:
	var n := model_name.to_lower()
	for w in EVERGREEN:
		if w in n:
			return true
	return false

var _lights: Array[OmniLight3D] = []
var prof := {}                          # load_zone: microseconds by part (printed with "built in")
var _terrain_textures := {}     # terrain set -> Texture2D
var _detail_mean := 0.4


## Ground looks F1 cycles through: "blend" (the Catacombs-era ground the current client draws) plus each painted set.
func terrain_sets() -> Array:
	var sets: Array = []
	if info.get("ground_splat"):
		sets.append("blend")
	sets.append_array(info.terrain_sets.keys())
	return sets


func load_zone(content_dir: String, terrain_set_name := "blend", texture_set_name := "x4plus") -> void:
	dir = content_dir
	info = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("zone.json")))
	city = bool(info.get("city", false))
	terrain_set = "" if terrain_sets().is_empty() else (terrain_set_name if terrain_sets().has(terrain_set_name) else terrain_sets()[0])
	texture_set = texture_set_name if info.texture_sets.has(texture_set_name) else "original"
	var folders := {}
	for k in info.texture_sets:
		folders[k] = dir.path_join(info.texture_sets[k])
	materials = NifMaterials.new(folders, texture_set)
	materials.world = true                                 # (the remastered world shading: relief, wind, fill)
	if int(info.get("id", 0)) == 160:
		# Tuscaran Glacier's ice: its reflections turned down further (owner 2026-10-17: "its really missing the gritty
		# ice texture of the old client") - this zone only
		materials.env_strength = 0.35
	var t0 := Time.get_ticks_msec()
	var t := Time.get_ticks_usec()
	_load_heights()
	_fit_additions()                                       # (pads under the added buildings: before anything reads the ground)
	prof["heights"] = Time.get_ticks_usec() - t
	if not city:                                           # a city (Tir na Nog...) is all city chunks: no terrain, no water
		t = Time.get_ticks_usec()
		_build_terrain()
		prof["terrain"] = Time.get_ticks_usec() - t
		t = Time.get_ticks_usec()
		_build_water()
		prof["water"] = Time.get_ticks_usec() - t
	t = Time.get_ticks_usec()
	_build_fixtures()
	prof["fixtures"] = Time.get_ticks_usec() - t
	_build_lights()
	_build_placed_lights()
	_build_gates()
	_build_gm()
	# where the time went (owner 2026-10-28: loading times - which part?): the textures are part of the models' time
	prof["textures"] = materials.load_usec
	var parts := []
	for k in ["heights", "terrain", "terrain textures", "water", "fixtures", "models", "textures", "collision"]:
		if prof.has(k):
			parts.append("%s %d" % [k, int(prof[k]) / 1000])
	print("zone %s built in %d ms (%s; %d textures, %d lamps)" % [info.name, Time.get_ticks_msec() - t0, ", ".join(parts),
			materials.load_count, _lamps])


# ---------------------------------------------------------------- shut gates

## Ways out of a zone that lead nowhere, shut with a gate (owner 2026-11-15: an opening in Camelot's west wall, by
## Guard Eraedus and the bindstone clerk - "you will fall out of the map if you go through"). The 1.65 city has the
## passage but no zone jump behind it (zonejump.csv: only Camelot Hills and the Black Mountains), its floor ends eleven
## metres in, and the only thing across it is on the floor layer, which does not stop a walker. Each: the gate's
## middle at the floor [x, y, z] (the zone's metres), its width, height, and the way its width runs ("x" or "z").
## The gate itself is mine (a gap-fill: planks and iron bands drawn here, no art of the game's).
const SHUT_GATES := {26: [{"at": [612.9, 211.2, 403.3], "wide": 7.4, "high": 9.0, "along": "z"}]}   # (the passage is over 6.8 m high)


func _build_gates() -> void:
	for g in SHUT_GATES.get(int(info.get("id", -1)), []):
		var wide := float(g.wide)
		var high := float(g.high)
		var size := Vector3(0.3, high, wide) if String(g.along) == "z" else Vector3(wide, high, 0.3)
		var body := StaticBody3D.new()
		body.name = "ShutGate"
		body.collision_layer = LAYER_WALL
		body.collision_mask = 0
		body.position = Vector3(float(g.at[0]), float(g.at[1]) + high * 0.5, float(g.at[2]))
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		body.add_child(shape)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = _gate_texture()
		mat.uv1_scale = Vector3(maxf(1.0, round(wide / 2.4)) * 3.0, 2.0, 1.0)   # (a box mesh's faces share a 3 x 2 sheet)
		mat.roughness = 0.9
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		mi.material_override = mat
		body.add_child(mi)
		add_child(body)


## Dark oak planks under three iron bands with studs.
static func _gate_texture() -> Texture2D:
	var w := 128
	var h := 256
	var img := Image.create(w, h, true, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2611
	for x in w:
		var plank := x / 16
		var tone := 0.85 + 0.15 * sin(float(plank) * 12.9898) * 0.5 + 0.075
		var seam := x % 16 == 0
		for y in h:
			var grain := 0.92 + 0.08 * sin(float(y) * 0.11 + float(plank) * 3.1) + rng.randf_range(-0.03, 0.03)
			var c := Color(0.20, 0.13, 0.08) * tone * grain
			if seam:
				c = Color(0.05, 0.035, 0.025)
			var band := y % 86
			if band >= 30 and band < 42:                       # an iron band
				c = Color(0.11, 0.11, 0.12) * (0.9 + rng.randf_range(-0.05, 0.05))
				if band == 30 or band == 41:
					c = Color(0.04, 0.04, 0.045)
				if (x % 16) >= 6 and (x % 16) < 10 and band >= 34 and band < 38:
					c = Color(0.20, 0.20, 0.21)                # a stud
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------- heights

func _load_heights() -> void:
	var file: String = info.get("heights_2x", info.heights)
	hsize = int(info.get("heights_2x_size", info.heights_size))
	heights = FileAccess.get_file_as_bytes(dir.path_join(file)).to_float32_array()
	if info.get("heights_2x_apron") != null and int(info.get("heights_2x_apron_size", 0)) == hsize + 2:
		apron = FileAccess.get_file_as_bytes(dir.path_join(String(info.heights_2x_apron))).to_float32_array()
	cell = float(info.size_m) / float(hsize - 1)
	if info.has("water_mask"):
		water_mask = Image.load_from_file(dir.path_join(info.water_mask))


func _h(ix: int, iz: int) -> float:
	return heights[clampi(iz, 0, hsize - 1) * hsize + clampi(ix, 0, hsize - 1)]


## Height for normals: one sample past the zone's edge comes from the neighbouring zone (pipeline/stitch_zone_edges.py),
## so the ground is lit the same on both sides of a border.
func _hn(ix: int, iz: int) -> float:
	if apron.is_empty():
		return _h(ix, iz)
	var n := hsize + 2
	return apron[clampi(iz + 1, 0, n - 1) * n + clampi(ix + 1, 0, n - 1)]


## Ground height in metres at a world position (bilinear on the rendered grid). In a city, with a reference height
## (near_y: where an NPC or the player stands now) the floor under that point is cast for - bridges over streets,
## halls over tunnels; nothing below gives the reference height back; without one, the highest floor there (the grid).
func height_at(x: float, z: float, near_y := INF) -> float:
	if city and near_y != INF and is_inside_tree():
		var q := PhysicsRayQueryParameters3D.create(Vector3(x, near_y + 1.2, z), Vector3(x, near_y - 40.0, z), LAYER_FLOOR)
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			return float(hit.position.y)
		return near_y                                      # nothing below yet (the physics comes up a frame late): stay put
	return _grid_height(x, z)


func _grid_height(x: float, z: float) -> float:
	var gx := clampf(x / cell, 0.0, hsize - 1.001)
	var gz := clampf(z / cell, 0.0, hsize - 1.001)
	var ix := int(gx)
	var iz := int(gz)
	var fx := gx - ix
	var fz := gz - iz
	var top := lerpf(_h(ix, iz), _h(ix + 1, iz), fx)
	var bottom := lerpf(_h(ix, iz + 1), _h(ix + 1, iz + 1), fx)
	return lerpf(top, bottom, fz)


## Surface height of the water body covering a world position, or -INF when dry.
func water_level_at(x: float, z: float) -> float:
	if water_mask == null:
		return -INF
	var n := water_mask.get_width()
	var px := clampi(int(x / float(info.size_m) * n), 0, n - 1)
	var pz := clampi(int(z / float(info.size_m) * n), 0, n - 1)
	var id := roundi(water_mask.get_pixel(px, pz).r * 255.0)
	for body in info.water:
		if int(body.id) == id:
			return float(body.height)
	return -INF


# ---------------------------------------------------------------- terrain

## Physics layers, following the client's movement (game.dll 0x4365b2): walls are only collision geometry, tested
## against the player's collider; floors are found by a ground pick against the terrain, the Collide fixtures and the
## world objects - the outdoor pick (0x467692) walks only the Collide fixtures' scene table (0x57fd8b, 0x2457418; the
## others go to 0x2457738, 0x478387 / 0x57fbe9), so trees and bushes are never stood on (owner 2026-10-11: bots
## walked up the Avalon Marsh willows' hanging leaves). Their faces are scenery: only the camera arm meets them.
const LAYER_WALL := 1
const LAYER_FLOOR := 2
const LAYER_SCENERY := 4


## Whether the client's ground pick sees a placed fixture (see the layers above).
static func picked(f: Dictionary) -> bool:
	return (bool(f.get("collide", false)) and not f.get("no_collision", false)) or String(f.get("source", "")) == "world_object"


## The client's stand-in wall for a fixture it doesn't collide with but gives a Radius (fixtures.csv; trees): within
## 1024 units of the player game.dll 0x49084e spawns an invisible entity of size 2 x Radius x Scale / 100 units, raised
## onto the ground (0x43f4db), and the player's step tests (0x435d7a / 0x43609b) stop where |dx| or |dy| to it would
## be under size + 24 units, between 96 units under its base and 1024 over it: an upright square on the world axes
## (not turned with the tree). The capsule's own radius comes off, so its centre stops where the client's point does.
## Faces wound like the converted models' (front outside); sides only - the client's test has no top to stand on, and
## a top would bake a walkable island 25 m up on every tree. (owner 2026-10-11: bots walked up the Myrkwood pines.)
static func proxy_faces(radius: int, scale: float, base_y: float, at: Vector3, capsule_r: float) -> PackedVector3Array:
	var size := int(2 * radius * int(round(scale * 100.0)) / 100)
	var h := maxf((size + 24) * 0.025 - capsule_r, 0.05)
	var y0 := base_y - 96.0 * 0.025 - at.y
	var y1 := base_y + 1024.0 * 0.025 - at.y
	var c := [Vector3(-h, y0, -h), Vector3(h, y0, -h), Vector3(h, y0, h), Vector3(-h, y0, h),
			Vector3(-h, y1, -h), Vector3(h, y1, -h), Vector3(h, y1, h), Vector3(-h, y1, h)]
	var out := PackedVector3Array()
	for q in [[0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]]:
		for t in [[q[0], q[1], q[2]], [q[0], q[2], q[3]]]:
			for k in t:
				out.append(c[k])
	return out


func _build_terrain() -> void:
	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	body.collision_layer = LAYER_FLOOR                    # the client's terrain is a floor (picked), never a wall
	body.collision_mask = 0
	if not city:
		body.add_to_group("open_terrain")                 # Player: the camera arm rides over it, not into it
	add_child(body)
	var per := (hsize - 1) / CHUNKS
	var detail_name: String = String(info.get("terrain_detail", "")) if info.get("terrain_detail") != null else ""   # null in some zones
	var detail := materials.texture(detail_name) if detail_name != "" else null
	if detail:
		var img := materials.image(detail_name)                 # (from the file: load_zone runs on a worker)
		if img:
			_detail_mean = _mean_luminance(img)
	for cz in CHUNKS:
		for cx in CHUNKS:
			var verts := PackedVector3Array()
			var normals := PackedVector3Array()
			var uvs := PackedVector2Array()
			var idx := PackedInt32Array()
			for j in per + 1:
				for i in per + 1:
					var gx := cx * per + i
					var gz := cz * per + j
					verts.append(Vector3(gx * cell, _h(gx, gz), gz * cell))
					var n := Vector3(_hn(gx - 1, gz) - _hn(gx + 1, gz), 2.0 * cell, _hn(gx, gz - 1) - _hn(gx, gz + 1))
					normals.append(n.normalized())
					uvs.append(Vector2(float(gx) / (hsize - 1), float(gz) / (hsize - 1)))   # whole-zone ground image
			for j in per:
				for i in per:
					var a := j * (per + 1) + i
					idx.append_array([a, a + 1, a + per + 1, a + 1, a + per + 2, a + per + 1])
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = verts
			arrays[Mesh.ARRAY_NORMAL] = normals
			arrays[Mesh.ARRAY_TEX_UV] = uvs
			arrays[Mesh.ARRAY_INDEX] = idx
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			var mat := ShaderMaterial.new()
			mat.shader = TERRAIN_SHADER
			mat.set_meta("patch", "%d_%d" % [cx, cz])
			mat.set_shader_parameter("patch_index", Vector2(cx, cz))
			mat.set_shader_parameter("patches", float(CHUNKS))
			_terrain_mats.append(mat)
			mesh.surface_set_material(0, mat)
			var mi := MeshInstance3D.new()
			mi.name = "Terrain_%d_%d" % [cx, cz]
			mi.mesh = mesh
			add_child(mi)
			var shape := CollisionShape3D.new()
			shape.shape = mesh.create_trimesh_shape()
			body.add_child(shape)
	set_terrain_set(terrain_set)


func set_terrain_set(set_name: String) -> void:
	terrain_set = set_name
	var blend := set_name == "blend"
	# the painted image: the chosen set, or for the blend the baked ground it fades to in the distance
	var painted := set_name
	if blend:
		painted = "lod_x4plus" if texture_set == "x4plus" and info.terrain_sets.has("lod_x4plus") else "lod"
	if not info.terrain_sets.has(painted):
		# no such painted ground (most housing zones ship none - phousing's tex/lod archives cover only the entrance
		# zones): any set it has, else none (the splat layers alone)
		painted = String(info.terrain_sets.keys()[0]) if not info.terrain_sets.is_empty() else ""
	if painted != "" and not _terrain_textures.has(painted):
		_terrain_textures[painted] = _load_texture(dir.path_join(info.terrain_sets[painted]))
	_painted = painted
	var detail_name: String = String(info.get("terrain_detail", "")) if info.get("terrain_detail") != null else ""   # null in some zones
	var detail := materials.texture(detail_name) if detail_name != "" else null
	for mat in _terrain_mats:
		mat.set_shader_parameter("use_splat", blend)
		mat.set_shader_parameter("tile_tex", _terrain_textures.get(painted))
		mat.set_shader_parameter("detail_tex", detail)
		mat.set_shader_parameter("detail_mean", _detail_mean)
		_bind_seasonal_painted(mat)
		if blend:
			_bind_splat(mat)


var _painted := ""


## The ground beyond the region's edge (EdgeVeil): the zone's painted ground and its detail grain, no splat layers.
func skirt_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = TERRAIN_SHADER
	mat.set_shader_parameter("use_splat", false)
	if _painted != "" and _terrain_textures.has(_painted):
		mat.set_shader_parameter("tile_tex", _terrain_textures[_painted])
	var detail_name: String = String(info.get("terrain_detail", "")) if info.get("terrain_detail") != null else ""
	if detail_name != "":
		mat.set_shader_parameter("detail_tex", materials.texture(detail_name))
	mat.set_shader_parameter("detail_mean", _detail_mean)
	_bind_seasonal_painted(mat)
	_season_mats.append(mat)
	return mat


## The drawn water body covering a point (its material), or null when dry.
func water_material_at(x: float, z: float) -> Material:
	if water_mask == null:
		return null
	var n := water_mask.get_width()
	var px := clampi(int(x / float(info.size_m) * n), 0, n - 1)
	var pz := clampi(int(z / float(info.size_m) * n), 0, n - 1)
	var id := roundi(water_mask.get_pixel(px, pz).r * 255.0)
	return _water_by_body.get(id)


var _water_by_body := {}                     # water body id -> its material (EdgeVeil carries it past the edge)


func _bind_splat(mat: ShaderMaterial) -> void:
	var patch: Dictionary = info.ground_splat.patches.get(mat.get_meta("patch"), {})
	var layers: Array = patch.get("layers", [])
	if layers.is_empty():
		mat.set_shader_parameter("use_splat", false)
		return
	mat.set_shader_parameter("base_tex", materials.texture(String(layers[0].tex)))
	mat.set_shader_parameter("base_tiles", float(layers[0].tiles))
	var texs: Array = []
	var tiles := PackedFloat32Array()
	var tileable := PackedFloat32Array()
	for i in 8:
		var l: Dictionary = layers[i + 1] if i + 1 < layers.size() else layers[0]
		texs.append(materials.texture(String(l.tex)))
		tiles.append(float(l.tiles))
		tileable.append(1.0 if l.tileable else 0.0)
	mat.set_shader_parameter("layer_tex", texs)
	mat.set_shader_parameter("layer_tiles", tiles)
	mat.set_shader_parameter("layer_tileable", tileable)
	mat.set_shader_parameter("layer_count", mini(layers.size() - 1, 8))
	_bind_seasonal_layers(mat, layers)
	var weights: Array = patch.weights
	for k in 2:
		var key := String(weights[k])
		if not _terrain_textures.has(key):
			var img := Image.load_from_file(dir.path_join(key))
			_terrain_textures[key] = ImageTexture.create_from_image(img)
		mat.set_shader_parameter("weights%d" % k, _terrain_textures[key])


# ---------------------------------------------------------------- seasonal baked snow

## SEASONAL BAKED SNOW (owner 2026-12-18: "I want [Midgard] following Scandinavian weather. So it'll be more snowy than
## the other realms and have longer and harsher winters, but the snow should be gone and melt when the climate says it
## should"): the zones listed in content/weather/seasonal_snow.json had their snow painted into the ground - splat
## layers named *snow*, white on the zone colour map and the far ground - so they stayed white all year under the
## weather's own snow. Here those layers are marked and given their summer ground; terrain.gdshader blends the painted
## snow away as the snow lying (snow_at) goes. Only with the remastered look and SEASONS on (else: as painted).
const SEASONAL_SNOW_FILE := "res://content/weather/seasonal_snow.json"
static var _seasonal_cfg = null
var _season_mats: Array[ShaderMaterial] = []          # the skirts (EdgeVeil): told when the seasons go on / off
var _season_on := false
var _season_check := 0.0


static func seasonal_config() -> Dictionary:
	if _seasonal_cfg == null:
		_seasonal_cfg = {}
		if FileAccess.file_exists(SEASONAL_SNOW_FILE):
			var d = JSON.parse_string(FileAccess.get_file_as_string(SEASONAL_SNOW_FILE))
			if d is Dictionary:
				_seasonal_cfg = d
	return _seasonal_cfg


## This zone's entry in seasonal_snow.json ({} when its snow stays all year).
func _seasonal_zone() -> Dictionary:
	var z = seasonal_config().get("zones", {}).get(str(int(info.get("id", -1))))
	if not (z is Dictionary) or not bool(z.get("on", true)):
		return {}
	return z


## Whether the painted snow follows the seasons now: the remastered look (flicker_enabled, set with it) and SEASONS on.
static func seasons_live() -> bool:
	return flicker_enabled and float(SkySystem.opts.get("seasons", 1.0)) > 0.5


## A summer ground texture: "name" from this zone's textures, "zoneNNN:name" from another zone's.
func _summer_texture(tex_name: String) -> Texture2D:
	if not tex_name.contains(":"):
		return materials.texture(tex_name)
	var parts := tex_name.split(":")
	var base := dir.get_base_dir().path_join(parts[0]).path_join("textures")
	var path := base.path_join(texture_set).path_join(parts[1] + ".png")
	if not FileAccess.file_exists(path):
		path = base.path_join("original").path_join(parts[1] + ".png")
	if not _terrain_textures.has(path):
		_terrain_textures[path] = _load_texture(path) if FileAccess.file_exists(path) else null
	return _terrain_textures[path]


## The far (painted) ground's summer version: terrain/<set>/lod_summer.png beside the lod (the x4plus set falls back to
## the original's), only for the baked lod the blend fades to.
func _bind_seasonal_painted(mat: ShaderMaterial) -> void:
	var z := _seasonal_zone()
	var path := ""
	if not z.is_empty() and _painted.begins_with("lod"):
		for k in [_painted, "lod"]:
			if info.terrain_sets.has(k):
				var p := dir.path_join(String(info.terrain_sets[k]).get_basename() + "_summer.png")
				if FileAccess.file_exists(p):
					path = p
					break
	if path != "" and not _terrain_textures.has(path):
		_terrain_textures[path] = _load_texture(path)
	var tex: Texture2D = _terrain_textures.get(path) if path != "" else null
	mat.set_shader_parameter("tile_summer", tex)
	mat.set_shader_parameter("has_tile_summer", tex != null)
	mat.set_shader_parameter("seasonal", not z.is_empty() and seasons_live())
	var mr: Array = seasonal_config().get("melt", [0.12, 0.7])
	mat.set_shader_parameter("melt_range", Vector2(float(mr[0]), float(mr[1])))


## The splat layers' part: which are snow (1) and which colour map has a summer version (2), and the summer ground.
func _bind_seasonal_layers(mat: ShaderMaterial, layers: Array) -> void:
	var z := _seasonal_zone()
	var marks := PackedFloat32Array()
	marks.resize(8)
	var any := false
	if not z.is_empty():
		for i in mini(layers.size() - 1, 8):
			var l: Dictionary = layers[i + 1]
			var tn := String(l.tex)
			if l.tileable and tn.to_lower().contains("snow"):
				marks[i] = 1.0
				any = true
			elif not l.tileable and FileAccess.file_exists(materials._path(tn + "_summer")):
				marks[i] = 2.0
				mat.set_shader_parameter("macro_summer", materials.texture(tn + "_summer"))
				any = true
	mat.set_shader_parameter("layer_snow", marks)
	if any:
		var summer: Array = z.get("summer", ["grassdry", "rock2"])
		mat.set_shader_parameter("snow_alt_ground", _summer_texture(String(summer[0])))
		mat.set_shader_parameter("snow_alt_rock", _summer_texture(String(summer[1] if summer.size() > 1 else summer[0])))
		var tiles: Array = z.get("tiles", [256.0, 64.0])
		mat.set_shader_parameter("snow_alt_tiles", Vector2(float(tiles[0]), float(tiles[1])))
		var tint: Array = z.get("tint", [1.0, 1.0, 1.0])
		mat.set_shader_parameter("snow_alt_tint", Vector3(float(tint[0]), float(tint[1]), float(tint[2])))
		var rt: Array = z.get("rock_tint", [0.82, 0.78, 0.72])
		mat.set_shader_parameter("snow_alt_rock_tint", Vector3(float(rt[0]), float(rt[1]), float(rt[2])))
	if not z.is_empty():
		mat.set_shader_parameter("seasonal", seasons_live())


## The seasons going on / off (the remastered look, SEASONS): every terrain and skirt material told.
func _update_seasonal() -> void:
	var on := seasons_live() and not _seasonal_zone().is_empty()
	_season_on = on
	for mat in _terrain_mats:
		mat.set_shader_parameter("seasonal", on)
	for mat in _season_mats:
		if is_instance_valid(mat):
			mat.set_shader_parameter("seasonal", on)


func set_detail_strength(v: float) -> void:
	for mat in _terrain_mats:
		mat.set_shader_parameter("detail_strength", v)


# ---------------------------------------------------------------- water

func _build_water() -> void:
	var n := water_mask.get_width()
	var step := float(info.size_m) / n
	_water_mats.clear()
	var ids := PackedByteArray()
	ids.resize(n * n)
	for z in n:
		for x in n:
			ids[z * n + x] = roundi(water_mask.get_pixel(x, z).r * 255.0)
	for body in info.water:
		var id := int(body.id)
		var level := float(body.height)
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_normal(Vector3.UP)
		var quads := 0
		var border: Array[Vector2i] = []
		for z in n:
			for x in n:
				if ids[z * n + x] == id:
					_water_quad(st, x * step, z * step, step, level)
					quads += 1
					continue
				# a one-cell border round the body's cells, so the surface meets the shore under the terrain
				var near := false
				for dz in range(-1, 2):
					for dx in range(-1, 2):
						var xx := clampi(x + dx, 0, n - 1)
						var zz := clampi(z + dz, 0, n - 1)
						if ids[zz * n + xx] == id:
							near = true
				if near:
					border.append(Vector2i(x, z))
		quads += _water_border(st, border, ids, id, n, step, level)
		if quads == 0:
			continue
		var mat := ShaderMaterial.new()
		mat.shader = WATER_SHADER
		var wtex := String(body.get("texture", ""))
		if wtex == "" and body.get("base_color") == null:    # neither (Cornwall's ocean): the zone's other water
			for b2 in info.get("water", []):
				if String(b2.get("texture", "")) != "":
					wtex = String(b2.texture)
					break
		mat.set_meta("texture", wtex)
		if wtex == "":
			# the Shrouded Isles' water has no texture - sector.dat base_color (AARRGGBB 5a555040) instead, under the
			# same ripple and sky reflection (it drew plain white: owner 2026-10-10, Inishail Island / World's End)
			var bc: Array = body.get("base_color") if body.get("base_color") is Array else [0.3333, 0.3137, 0.251, 0.3529]
			mat.set_shader_parameter("use_color", true)
			mat.set_shader_parameter("base_color", Color(bc[0], bc[1], bc[2]))
			mat.set_shader_parameter("opacity", clampf(float(bc[3]), 0.3, 0.9))   # its own alpha (0x5a = 0.35): the ground
			mat.set_shader_parameter("env_amount", 0.2)                          # shows through (Inishail's shallow swamp)
			# deep water darkens to near opaque (the shallows keep the alpha); the open sea takes more of the rippled
			# sky (owner 2026-10-15: Modernagrav's sea was see-through to the bottom - the client's is dark grey)
			mat.set_shader_parameter("depth_fade", true)
			if String(body.get("type", "")) == "OCEAN":
				mat.set_shader_parameter("env_amount", 0.4)
		# DAoC flow values run 0..~30; still ponds keep a slow shimmer
		var speed := 0.004 + float(body.get("flow", 0.0)) * 0.0009
		mat.set_shader_parameter("drift", Vector2(speed, speed * 0.4))
		_water_mats.append(mat)
		_water_by_body[id] = mat
		var mi := MeshInstance3D.new()
		mi.name = "Water_%s" % body.name
		mi.mesh = st.commit()
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	_bind_water_textures()


func _water_quad(st: SurfaceTool, x0: float, z0: float, w: float, level: float) -> void:
	st.add_vertex(Vector3(x0, level, z0))
	st.add_vertex(Vector3(x0 + w, level, z0))
	st.add_vertex(Vector3(x0, level, z0 + w))
	st.add_vertex(Vector3(x0 + w, level, z0))
	st.add_vertex(Vector3(x0 + w, level, z0 + w))
	st.add_vertex(Vector3(x0, level, z0 + w))


## The border cells, at the drawn ground's own spacing: under the ground (hidden) they stay, so the surface meets the
## shore; where the ground dips below the water they stay only when that dip runs on from the body's own water - a
## hollow beside the pond, behind a rise, is dry land in the client (owner 2026-10-14: West Svealand loc 12915 51372,
## "water sticking out of the ground" - Pond 2's border over a hollow below its level).
func _water_border(st: SurfaceTool, border: Array[Vector2i], ids: PackedByteArray, id: int, n: int, step: float,
		level: float) -> int:
	var k := maxi(1, roundi(step / cell))                  # sub-cells per mask cell (2 on the 2x ground)
	var sub := step / k
	var wet := func(sx: int, sz: int) -> bool:             # the ground dips below the water somewhere in this sub-cell
		var x0 := sx * sub
		var z0 := sz * sub
		return minf(minf(_grid_height(x0, z0), _grid_height(x0 + sub, z0)),
				minf(_grid_height(x0, z0 + sub), _grid_height(x0 + sub, z0 + sub))) < level
	var in_body := func(sx: int, sz: int) -> bool:
		if sx < 0 or sz < 0:
			return false
		var cx := sx / k
		var cz := sz / k
		return cx >= 0 and cz >= 0 and cx < n and cz < n and ids[cz * n + cx] == id
	var cells := {}                                        # border sub-cell -> wet
	for c in border:
		for j in k:
			for i in k:
				var s := Vector2i(c.x * k + i, c.y * k + j)
				cells[s] = wet.call(s.x, s.y)
	var reached := {}
	var todo: Array[Vector2i] = []
	var sides: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for s in cells:
		if not cells[s]:
			continue
		for d in sides:                                    # beside the body's own water
			var o: Vector2i = s + d
			if in_body.call(o.x, o.y) and wet.call(o.x, o.y):
				reached[s] = true
				todo.append(s)
				break
	while not todo.is_empty():                             # and on through the wet border
		var s: Vector2i = todo.pop_back()
		for d in sides:
			var o: Vector2i = s + d
			if cells.get(o, false) and not reached.has(o):
				reached[o] = true
				todo.append(o)
	var quads := 0
	for s in cells:
		if not cells[s] or reached.has(s):
			_water_quad(st, s.x * sub, s.y * sub, sub, level)
			quads += 1
	return quads


## Sun direction (towards the sun) and sky colour for the water's glints and reflection fallback.
func set_water_light(sun_dir: Vector3, sun_color: Color, sky: Color) -> void:
	for mat in _water_mats:
		mat.set_shader_parameter("sun_dir", sun_dir)
		mat.set_shader_parameter("sun_color", sun_color)
		mat.set_shader_parameter("sky_color", sky)


## The remastered water's weather (SkySystem, every frame): the sky's top colour it mirrors, the rain's rings, how lit
## it is (day 1 .. night), the storm's chop, and the murk seen from below.
func set_water_weather(sky_top: Color, rain: float, lit: float, storm: float, murk: Color) -> void:
	for mat in _water_mats:
		mat.set_shader_parameter("sky_top", sky_top)
		mat.set_shader_parameter("rain", rain)
		mat.set_shader_parameter("lit", lit)
		mat.set_shader_parameter("storm", storm)
		mat.set_shader_parameter("murk_color", murk)


func _bind_water_textures() -> void:
	var maps: Dictionary = info.get("water_maps", {})
	for key in maps:                                  # client water data maps, loaded as-is (never upscaled)
		if not _terrain_textures.has(maps[key]):
			var img := Image.load_from_file(dir.path_join(maps[key]))
			img.generate_mipmaps()
			_terrain_textures[maps[key]] = ImageTexture.create_from_image(img)
	for mat in _water_mats:
		var tex_name: String = mat.get_meta("texture")
		if tex_name != "":
			mat.set_shader_parameter("water_tex", materials.texture(tex_name))
		if maps.has("bump"):
			mat.set_shader_parameter("bump_tex", _terrain_textures[maps.bump])
		if maps.has("env"):
			mat.set_shader_parameter("env_tex", _terrain_textures[maps.env])


# ---------------------------------------------------------------- lights

## The zone's point lights (lights.csv typed by zones/textures/LIGHTDEF.CSV): torches, fires, the purple glows of
## Hibernian towns. Colour and radius come from the client; how bright they are by time of day is set_light_level.
func _build_lights() -> void:
	for l in info.get("lights", []):
		var o := OmniLight3D.new()
		o.position = Vector3(l.pos[0], l.pos[1], l.pos[2])
		o.light_color = Color(l.color[0], l.color[1], l.color[2])
		o.omni_range = float(l.range_m) * 1.5               # gap-fill: client radius is where the glow fades out
		o.omni_attenuation = 1.2
		if String(l.get("name", "")).to_lower().contains("fire"):
			# fires (fire / BIG / GIANT fire-light): the old client lit per vertex - a fire coloured every vertex in
			# its radius and the colour spread over whole big triangles, a broad orange wash over the rock round a
			# brazier (owner 2026-10-15, Trollheim's entrance: "why does our trollheim fires not light up like this" -
			# here a small hot spot). Wider and flatter, every zone ("fires should match the old client everywhere").
			o.omni_range = float(l.range_m) * 2.5
			o.omni_attenuation = 0.5
		o.shadow_enabled = false
		o.distance_fade_enabled = true                      # keep dozens of town lights cheap
		o.distance_fade_begin = 120.0
		o.distance_fade_length = 40.0
		o.set_meta("base_energy", float(l.get("energy", 2.2)))   # (the Catacombs glows: their own, softer)
		var nm := String(l.get("name", "")).to_lower()
		# remastered: fires flicker hard, torches / braziers (orange, red) a little, the magic colours only breathe
		o.set_meta("flicker", 0.2 if nm.contains("fire") else (0.1 if nm.contains("orange") or nm.contains("red") else 0.04))
		o.set_meta("flicker_seed", randf() * 100.0)
		o.set_meta("fire", nm.contains("fire"))
		add_child(o)
		_lights.append(o)
	set_light_level(0.0)


## REMASTERED LIGHTING (SkySystem._set_extras): the zone's lights flicker (flicker_enabled, every frame below) and
## its fires cast shadows within 25 m.
static var flicker_enabled := false


func set_remastered_lights(on: bool) -> void:
	_update_seasonal.call_deferred()                       # (flicker_enabled is set with the remastered look)
	for o in _lights:
		if is_instance_valid(o) and o.has_meta("fixture"):
			o.visible = on                                 # (the world's own light sources: remastered only)
		if not is_instance_valid(o) or not bool(o.get_meta("fire", false)):
			continue
		o.shadow_blur = 1.5
		o.distance_fade_shadow = 25.0
	set_light_level(_light_level)                          # (shadows by the hour; steady again when off)


func _process(delta: float) -> void:
	_season_check -= delta
	if _season_check <= 0.0:                               # (Options: SEASONS - a cheap look once a second)
		_season_check = 1.0
		if not _seasonal_zone().is_empty() and seasons_live() != _season_on:
			_update_seasonal()
	if not flicker_enabled or _lights.is_empty():
		return
	var t := Time.get_ticks_msec() / 1000.0
	for o in _lights:
		if not is_instance_valid(o) or not o.visible or not o.has_meta("flicker"):
			continue
		var s := float(o.get_meta("flicker_seed"))
		var n := sin(t * 7.3 + s) * 0.5 + sin(t * 13.7 + s * 1.7) * 0.3 + sin(t * 23.1 + s * 2.9) * 0.2
		o.light_energy = float(o.get_meta("base_energy")) * (0.15 + 0.85 * _light_level) * (1.0 + float(o.get_meta("flicker")) * n)


## How strongly the zone's lights glow in the remastered volumetric fog (SkySystem): faint by day - a Hibernian
## town's purple lamps washed the whole daylit haze purple - full at night and underground.
func set_fog_glow(level: float) -> void:
	for o in _lights:
		if is_instance_valid(o) and o.name != "Torch":
			o.light_volumetric_fog_energy = level


func light_level() -> float:
	return _light_level


## Lights that move with something (the player's torch) join the zone's night scaling.
func add_dynamic_light(o: OmniLight3D, base_energy: float) -> void:
	o.set_meta("base_energy", base_energy)
	_lights.append(o)
	o.light_energy = base_energy * (0.15 + 0.85 * _light_level)


var _light_level := 0.0


## 0 = full daylight (lights barely show), 1 = night (full glow).
func set_light_level(level: float) -> void:
	_light_level = level
	# remastered fires (and your lantern) cast shadows only once they matter - dusk to dawn, and underground: by day
	# they burn at 15%, and each shadow is six views of the scene (the frame rate dropped ~15% at noon)
	var shadows := flicker_enabled and level > 0.35
	for o in _lights:
		if is_instance_valid(o):
			o.light_energy = float(o.get_meta("base_energy")) * (0.15 + 0.85 * level)
			if bool(o.get_meta("fire", false)) or o.name == "Torch":
				# a fire casts only while it holds one of the few shadow places (share_fire_shadows); your lantern always
				var want := shadows and (o.has_meta("flicker") if o.name == "Torch" else bool(o.get_meta("shadow_slot", false)))
				if o.shadow_enabled != want:
					o.shadow_enabled = want


## Owner 2026-12-04 (the belt lantern flickering at night near a town: "I was near a town, so I think it was shadow
## competition"): every fire of every loaded zone cast its shadow after dark, and Godot has room for only a few omni
## shadows at full size - the lights swapped places in its shadow atlas frame by frame and a broad patch of ground
## round you blinked between two shades. Now only the fires nearest you (FIRE_SHADOWS, within FIRE_SHADOW_M - their
## shadows fade out by 25 m anyway) cast; one that holds a place keeps it until another is FIRE_SHADOW_STICKY m nearer.
## SkySystem calls this a few times a second.
const FIRE_SHADOWS := 3
const FIRE_SHADOW_M := 30.0
const FIRE_SHADOW_STICKY := 3.0


static func share_fire_shadows(zones: Array, at: Vector3) -> void:
	var cands := []
	for zl in zones:
		var z := zl as ZoneLoader
		if z == null:
			continue
		for o in z._lights:
			if not is_instance_valid(o) or not bool(o.get_meta("fire", false)):
				continue
			var d := o.global_position.distance_to(at)
			if not o.visible or not o.is_visible_in_tree() or d > FIRE_SHADOW_M:
				o.set_meta("shadow_slot", false)
			else:
				cands.append([d - (FIRE_SHADOW_STICKY if bool(o.get_meta("shadow_slot", false)) else 0.0), o, z])
	cands.sort_custom(func(a, b): return a[0] < b[0])
	for i in cands.size():
		cands[i][1].set_meta("shadow_slot", i < FIRE_SHADOWS)
	for zl in zones:
		var z := zl as ZoneLoader
		if z == null:
			continue
		var shadows := flicker_enabled and z._light_level > 0.35
		for o in z._lights:
			if is_instance_valid(o) and bool(o.get_meta("fire", false)):
				var want := shadows and bool(o.get_meta("shadow_slot", false))
				if o.shadow_enabled != want:
					o.shadow_enabled = want


# ---------------------------------------------------------------- the world's light sources (remastered)

## Owner 2026-10-28: "add light sources into the world that will work with our new lighting system ... tied to objects
## in the world? Lanterns, candles, fire places". The client lit only what its lights.csv names (a few dozen points a
## zone), so Camelot's wall lanterns, the torches on dungeon walls and the fire pits stayed dark. The pieces of a model
## drawn with one of these textures are a lamp, torch, candle or fire: each clump of them (LIGHT_CLUSTER_M) gets a
## light, unless the zone already has one there. Only with remastered lighting (set_remastered_lights).
const LIGHT_TEXTURES := {
	"blantrn1": "lantern", "lanterntex1": "lantern", "thlantern": "lantern", "frblglanterntex": "lantern",
	"e_lampglow": "lantern", "hlampbas": "lantern",
	"b_irontorch": "torch", "hceltictorch": "torch", "torchparts": "torch", "torchstone01": "torch",
	"torchstonehands": "torch",
	"dstonecandle01": "candle", "fomor_candleglow": "candle",
	"firepit": "fire", "firepittex": "fire", "n_firepit": "fire", "a_coals_01_glow": "fire",
	"smoldering_wood01_glow": "fire",
}
## Lamps drawn from one corner of a texture shared with other things (owner 2026-10-28: "for the candles that share
## textures ... is there a way"): Camelot's candles are a little green-white block cut from bmagic1, the atlas its
## chests and crates use, and have no flame of their own. A piece is a lamp when its corners use that part of the
## texture (uv: a Rect2 of it) and it is about that size (m, smallest and largest corner-to-corner box).
const LIGHT_REGIONS := [
	{"tex": "bmagic1", "uv": Rect2(0.50, 0.64, 0.25, 0.12), "min": Vector3(0.12, 0.15, 0.12), "max": Vector3(0.3, 0.32, 0.3),
			"kind": "candle"},
]
## kind: [colour, range m, energy, flicker]
const LIGHT_KINDS := {
	"lantern": [Color(1.0, 0.72, 0.42), 7.5, 2.0, 0.06],
	"torch": [Color(1.0, 0.62, 0.3), 8.0, 1.9, 0.15],
	"candle": [Color(1.0, 0.76, 0.48), 3.5, 0.9, 0.1],
	"fire": [Color(1.0, 0.55, 0.25), 13.0, 3.6, 0.45],    # (owner 2026-10-28: brighter, to fill a room; livelier)
	# /light add magic red | blue | yellow | green (owner 2026-10-28): a steady glow that only breathes
	"magic_red": [Color(1.0, 0.22, 0.15), 8.0, 2.2, 0.05],
	"magic_blue": [Color(0.3, 0.5, 1.0), 8.0, 2.2, 0.05],
	"magic_yellow": [Color(1.0, 0.85, 0.3), 8.0, 2.2, 0.05],
	"magic_green": [Color(0.35, 1.0, 0.4), 8.0, 2.2, 0.05],
}
const LIGHT_CLUSTER_M := 2.0          # vertices this close together are one lamp (a lantern and its bracket)
const LIGHT_NEAR_M := 3.0             # a zone light (lights.csv) or another lamp light this close: no second one
var _fixture_light_at: Array[Vector3] = []
var _lamps := 0


## The clumps of one surface's vertices (model space): a lamp each. A lantern's light is in its glass - the lowest
## part (it hangs from its bracket), a torch's or candle's at its top (the flame), a fire's just above its middle.
func _light_spots(spots: Array, verts: PackedVector3Array, local: Transform3D, kind: String) -> void:
	var clumps: Array = []                                   # [sum, points]
	for v in verts:
		var p := local * v
		var found := false
		for c in clumps:
			if ((c[0] as Vector3) / float((c[1] as Array).size())).distance_to(p) < LIGHT_CLUSTER_M:
				c[0] = (c[0] as Vector3) + p
				(c[1] as Array).append(p)
				found = true
				break
		if not found:
			clumps.append([p, [p]])
	# a lantern's glass, cage and bracket can fall into separate clumps: those within LIGHT_NEAR_M are one lamp
	var merged := true
	while merged:
		merged = false
		for i in clumps.size():
			for j in range(i + 1, clumps.size()):
				var a: Array = clumps[i]
				var b: Array = clumps[j]
				if ((a[0] as Vector3) / float((a[1] as Array).size())).distance_to((b[0] as Vector3) / float((b[1] as Array).size())) < LIGHT_NEAR_M:
					clumps[i] = [(a[0] as Vector3) + (b[0] as Vector3), (a[1] as Array) + (b[1] as Array)]
					clumps.remove_at(j)
					merged = true
					break
			if merged:
				break
	for c in clumps:
		var pts: Array = c[1]
		var lo := INF
		var hi := -INF
		for q in pts:
			lo = minf(lo, (q as Vector3).y)
			hi = maxf(hi, (q as Vector3).y)
		var at := (c[0] as Vector3) / float(pts.size())
		if kind == "lantern":
			var band := Vector3.ZERO                         # the glass: the vertices near the bottom
			var n := 0
			for q in pts:
				if (q as Vector3).y < lo + 0.6:
					band += q
					n += 1
			at = band / float(maxi(n, 1))
			at.y = lo + 0.35
		elif kind in ["torch", "candle"]:
			at.y = hi + 0.1
		elif kind == "fire":
			at.y += 0.4
		spots.append({"at": at, "kind": kind})


## LIGHT_REGIONS: the pieces of one surface drawn from a lamp's corner of a shared texture, each a light at its top.
func _region_spots(spots: Array, arrays: Array, local: Transform3D, tex: String) -> void:
	for rule in LIGHT_REGIONS:
		if String(rule.tex) != tex or not (arrays[Mesh.ARRAY_TEX_UV] is PackedVector2Array):
			continue
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var area: Rect2 = rule.uv
		var boxes: Array = []                                # one AABB a piece
		for i in mini(uvs.size(), verts.size()):
			if not area.has_point(uvs[i]):
				continue
			var p := local * verts[i]
			var found := false
			for b in boxes.size():
				var box: AABB = boxes[b]
				if box.get_center().distance_to(p) < 0.6:
					boxes[b] = box.expand(p)
					found = true
					break
			if not found:
				boxes.append(AABB(p, Vector3.ZERO))
		var lo: Vector3 = rule.min
		var hi: Vector3 = rule.max
		for box in boxes:
			var s := (box as AABB).size
			var flat := Vector2(minf(s.x, s.z), maxf(s.x, s.z))
			if flat.x >= lo.x and flat.y <= hi.x and s.y >= lo.y and s.y <= hi.y:
				var c := (box as AABB).get_center()
				spots.append({"at": Vector3(c.x, (box as AABB).end.y + 0.08, c.z), "kind": String(rule.kind)})


func _add_fixture_light(at: Vector3, kind: String) -> void:
	if _fixture_light_at.is_empty():
		for l in info.get("lights", []):                   # (the zone's own lights - _build_lights adds them later)
			_fixture_light_at.append(Vector3(l.pos[0], l.pos[1], l.pos[2]))
		_fixture_light_at.append(Vector3(INF, INF, INF))
	var near := 1.0 if kind == "candle" else LIGHT_NEAR_M   # (candles stand close together: each its own small glow)
	for q in _fixture_light_at:
		if q.distance_to(at) < near:
			return
	_fixture_light_at.append(at)
	_lamps += 1
	_make_lamp(at, kind)


## A lamp light (remastered only): the world's own (_add_fixture_light) or one you placed (PlacedLights).
func _make_lamp(at: Vector3, kind: String) -> OmniLight3D:
	var k: Array = LIGHT_KINDS.get(kind, LIGHT_KINDS.lantern)
	var o := OmniLight3D.new()
	o.name = "Lamp"
	o.position = at
	o.light_color = k[0]
	o.omni_range = float(k[1])
	o.omni_attenuation = 1.0
	o.shadow_enabled = false
	o.distance_fade_enabled = true
	o.distance_fade_begin = 90.0
	o.distance_fade_length = 30.0
	o.set_meta("base_energy", float(k[2]))
	o.set_meta("flicker", float(k[3]))
	o.set_meta("flicker_seed", randf() * 100.0)
	o.set_meta("fire", false)                            # (no shadows: there can be hundreds of these)
	o.set_meta("fixture", kind)
	o.visible = flicker_enabled
	add_child(o)
	_lights.append(o)
	o.light_energy = float(k[2]) * (0.15 + 0.85 * _light_level)
	return o


const PlacedLights := preload("res://game/world/placed_lights.gd")


## The lights you placed in this zone (/light add).
func _build_placed_lights() -> void:
	for e in PlacedLights.for_zone(int(info.get("id", -1))):
		var o := _make_lamp(PlacedLights.pos(e), String(e.get("k", "candle")))
		o.set_meta("placed", true)


## /light add: one more, now (zone-local metres).
func add_placed_light(at: Vector3, kind: String) -> void:
	var o := _make_lamp(at, kind)
	o.set_meta("placed", true)


## /light remove / undo: the placed light at `at` gone from the world.
func remove_placed_light(at: Vector3) -> void:
	for o in _lights:
		if is_instance_valid(o) and o.has_meta("placed") and o.position.distance_to(at) < 0.05:
			_lights.erase(o)
			o.queue_free()
			return


# ---------------------------------------------------------------- fixtures

## Buildings the zone's own file hasn't got (claude 2026-12-04, the quality pass: the strongholds the stories name -
## Ulfhamr, Hrafnsholm, the Blood-Hall... - stood as tents and banners; owner: "If you need Godot open for buildings
## you'd like to place, you have my permission"). res://game/world/zone_additions.json, by zone id: the game's own
## building models, read from the zone folder that has one ("zone": 106, "file": "models/nwerefort.gltf", its textures
## from there too), stood on the ground at "pos" [x, z] (zone metres; [x, y, z] gives the height), "sink" metres into
## it, turned "yaw" degrees, at "scale"; walled like the zone's own Collide fixtures unless "collide" is false; "remove"
## [[x, z], ...] takes away the zone's own fixtures standing there (a tree in the hall's floor). Content
## is per computer (each one converts its own), so they live here, in the game, not in the zone's file.
const ADDITIONS := "res://game/world/zone_additions.json"
static var _additions = null
var _src_mats := {}


func _add_buildings() -> void:
	var mine := _my_additions()
	var zid := int(info.get("id", -1))
	for i in mine.size():
		var a = mine[i]
		if not (a is Dictionary) or not a.has("file") or not a.has("pos"):
			continue
		var src := int(a.get("zone", zid))
		var file := _addition_file(a)
		if not FileAccess.file_exists(dir.path_join(file)):
			push_warning("zone_additions: no %s" % dir.path_join(file))
			continue
		var m := -1
		for k in info.models.size():
			if String(info.models[k].file) == file:
				m = k
				break
		if m < 0:
			var entry := {"name": String(a.get("name", file.get_file().get_basename())), "file": file, "ambient_only": false}
			if src != zid:
				entry["src_zone"] = src
			info.models.append(entry)
			m = info.models.size() - 1
		for r in a.get("remove", []):                      # (the zone's own trees it would stand on, by where they stand)
			info.fixtures = info.fixtures.filter(func(f): return absf(float(f.pos[0]) - float(r[0])) > 1.0 \
					or absf(float(f.pos[2]) - float(r[1])) > 1.0)
		var p: Array = a.pos
		var at := Vector3(float(p[0]), 0.0, float(p[1])) if p.size() == 2 else Vector3(float(p[0]), float(p[1]), float(p[2]))
		var fixture := {"m": m, "name": String(a.get("name", "")), "yaw": float(a.get("yaw", 0.0)),
				"scale": float(a.get("scale", 1.0)), "collide": bool(a.get("collide", true)), "source": "added", "id": -1}
		var how := "authored height"
		if p.size() == 2:
			at.y = _grid_height(at.x, at.z) - float(a.get("sink", 0.0))
			how = "as before"
			if _add_place.has(i):                          # a building on its pad (_fit_additions)
				at = _add_place[i].pos
				how = String(_add_place[i].how)
			elif not city:
				var xf = _fit_small(a, dir.path_join(file), at)
				if xf is Transform3D:
					at = (xf as Transform3D).origin
					var b: Basis = (xf as Transform3D).basis
					if not b.orthonormalized().is_equal_approx(Basis(Vector3.UP, deg_to_rad(float(fixture.yaw)))):
						fixture["basis"] = [b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z]
					how = "fitted"
		fixture["pos"] = [at.x, at.y, at.z]
		fit_log.append("%d|%s|%s|%s" % [i, file.get_file().get_basename(), String(a.get("name", "")), how])
		info.fixtures.append(fixture)


## A collision shape's transform for a placed fixture: turned by its yaw, or by its full basis (dungeon pieces as given;
## an added piece tilted to the ground: its basis without the scale, which the shapes' faces already carry).
func _shape_xf(f: Dictionary, xf: Transform3D) -> Transform3D:
	if not f.has("basis"):
		return Transform3D(Basis(Vector3.UP, deg_to_rad(float(f.yaw))), xf.origin)
	if String(f.get("source", "")) == "added":
		return Transform3D(xf.basis.orthonormalized(), xf.origin)
	return xf


## This zone's entries in zone_additions.json.
func _my_additions() -> Array:
	if _additions == null:
		var loaded := {}
		if FileAccess.file_exists(ADDITIONS):
			var all = JSON.parse_string(FileAccess.get_file_as_string(ADDITIONS))
			if all is Dictionary:
				loaded = all
		_additions = loaded
	var mine = (_additions as Dictionary).get(str(int(info.get("id", -1))), [])
	return mine if mine is Array else []


## An addition's model file, relative to this zone's folder.
func _addition_file(a: Dictionary) -> String:
	var src := int(a.get("zone", info.get("id", -1)))
	return String(a.file) if src == int(info.get("id", -1)) else "../zone%03d/%s" % [src, String(a.file)]


# ---------------------------------------------------------------- the additions fitted to the ground

## GROUND FIT for the added pieces (owner 2026-12-18: "the objects we placed via the scripts quit floating"; the
## survey: stood by the ground under their middle, logs hung up to 1.6 m over a slope at one end and halls were buried
## on one side and floated on the other). After Margo Mundi's terrain fitting (claude-work/qa/fitpads):
##   a building (upright, 6 m or more across both ways, not a dock, gate, boat, tree or rock) gets a PAD: the ground
##     under its footprint (its box turned by its yaw, 90 %, plus one grid cell all round) levelled at the footprint's
##     average height, banked back to the land with a smoothstep no steeper than ~40 degrees; the building stands at
##     that level less its "sink" (never so high its base shows). Refused - left as before, with a warning - when the
##     cut or fill would pass PAD_MAX_EARTHWORK, the footprint is in water, or the bank would reach the zone's edge.
##     The zone's own fixtures standing on ground a pad reshaped go up or down with it.
##   anything else that hangs over the ground somewhere as it was placed (more than FIT_FLOAT_M) is fitted by GroundFit:
##     tilted along the ground for its kind (a log along its length), lowered until no part of its base hangs over the
##     ground, min(sink, FIT_SINK_MAX) further in. Pieces that already reach the ground everywhere stay as authored
##     (their sink is how far the author buried them: a slab, a root going under the moss), and so do pieces with a
##     negative sink (raised on purpose: logs stacked on logs, the carved king on his throne), long walls, and pieces
##     on a drop over three times their height (lowered, they would be buried).
## The pads change only this loader's heights (the files are untouched): same data in, same land out.
const GroundFit := preload("res://game/world/ground_fit.gd")
const PAD_MAX_EARTHWORK := 6.0          # metres of cut or fill under a footprint, at most
const PAD_MAX_BANK_SLOPE := 0.85        # ~40 degrees
const PAD_MAX_BANK := 30.0
const PAD_SHRINK := 0.9                 # the box less its roof's overhang
const PAD_MIN_SIDE := 6.0
const PAD_NOT := ["dock", "gate", "ship", "boat", "tree", "stmp", "stump", "rock", "pile", "mud", "well", "stone", "rnstn"]
const FIT_FLOAT_M := 0.05
const FIT_MAX_SIDE := 40.0              # longer (a 125 m graveyard wall and gate) stays as authored
const FIT_SINK_MAX := 0.15              # GroundFit already sets the lowest corner on the ground: more sinks the high side
var _add_place := {}                    # this zone's additions' index -> {"pos": Vector3, "how": String} (pads)
var pads: Array = []                    # each pad: {"c": Vector2, "h": Vector2 (half size), "yaw", "level", "bank", "name"}
var fit_log := PackedStringArray()   # (tests) how each addition was placed
var _box_memo := {}


func _fit_additions() -> void:
	_add_place.clear()
	pads.clear()
	fit_log.clear()
	if city or heights.size() < hsize * hsize:
		return
	var mine := _my_additions()
	var before := heights.duplicate()
	for i in mine.size():
		var a = mine[i]
		if not (a is Dictionary) or not a.has("file") or not a.has("pos") or (a.pos as Array).size() != 2:
			continue
		var path := dir.path_join(_addition_file(a))
		if not FileAccess.file_exists(path):
			continue
		var box := _model_box(path)
		var sc := float(a.get("scale", 1.0))
		if not _wants_pad(path, box, sc):
			continue
		_pad(i, a, box, sc)
	if not pads.is_empty():
		_follow_ground(before)


## Whether an addition gets a pad: a building - at least PAD_MIN_SIDE across both ways, 4 m high, and not one of
## the pieces that stand over water or gaps or belong on rough ground (PAD_NOT, by its model's name).
func _wants_pad(path: String, box: AABB, sc: float) -> bool:
	var nm := path.get_file().get_basename().to_lower()
	for k in PAD_NOT:
		if nm.contains(k):
			return false
	var s := box.size * sc
	return minf(s.x, s.z) >= PAD_MIN_SIDE and s.y >= 4.0


## The box of a model's visible parts in its own frame (collision and ladder pieces left out), from the model cache.
func _model_box(path: String) -> AABB:
	if _box_memo.has(path):
		return _box_memo[path]
	var data := model_data(path)
	var out := AABB()
	var first := true
	for nd in data.get("nodes", []):
		var nm := String(nd.name)
		if nm.begins_with("collision") or nm.begins_with("climb_") or nm.begins_with("doorcol"):
			continue
		var xf: Transform3D = nd.xform if nm.begins_with("door") else Transform3D.IDENTITY   # (door leaves: own frame)
		for v in (nd.faces as PackedVector3Array):
			var w: Vector3 = xf * v
			if first:
				out = AABB(w, Vector3.ZERO)
				first = false
			else:
				out = out.expand(w)
	_box_memo[path] = out
	return out


func _pad_local(pad: Dictionary, w: Vector2) -> Vector2:
	var d: Vector2 = w - pad.c
	var l: Vector3 = Basis(Vector3.UP, float(pad.yaw)).transposed() * Vector3(d.x, 0.0, d.y)
	return Vector2(l.x, l.z)


## Distance from a point (x, z) to a pad's footprint; 0 inside.
func _pad_dist(pad: Dictionary, w: Vector2) -> float:
	var l := _pad_local(pad, w)
	var q := Vector2(absf(l.x) - pad.h.x, absf(l.y) - pad.h.y)
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length()


## Points over a pad's footprint, edges and corners included, about `step` apart (at most 64 a side).
func _pad_samples(pad: Dictionary, step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var b := Basis(Vector3.UP, float(pad.yaw))
	var nx := clampi(ceili(pad.h.x * 2.0 / step), 1, 64)
	var nz := clampi(ceili(pad.h.y * 2.0 / step), 1, 64)
	for iz in nz + 1:
		for ix in nx + 1:
			var l := Vector3(lerpf(-pad.h.x, pad.h.x, float(ix) / nx), 0.0, lerpf(-pad.h.y, pad.h.y, float(iz) / nz))
			var w: Vector3 = b * l
			out.append(pad.c + Vector2(w.x, w.z))
	return out


## One building's pad: measured, refused or stamped into `heights` (and the apron), the building's place stored.
func _pad(i: int, a: Dictionary, box: AABB, sc: float) -> void:
	var yaw := deg_to_rad(float(a.get("yaw", 0.0)))
	var p: Array = a.pos
	var at := Vector3(float(p[0]), 0.0, float(p[1]))
	var mid := at + Basis(Vector3.UP, yaw) * Vector3((box.position.x + box.size.x * 0.5) * sc, 0.0,
			(box.position.z + box.size.z * 0.5) * sc)
	var nm := String(a.get("name", ""))
	var pad := {"c": Vector2(mid.x, mid.z), "h": Vector2(box.size.x, box.size.z) * 0.5 * sc * PAD_SHRINK, "yaw": yaw,
			"name": nm}
	var refuse := func(why: String) -> void:
		push_warning("zone_additions: no pad for %s (%s) - placed as before" % [nm, why])
		_add_place[i] = {"pos": Vector3(at.x, _grid_height(at.x, at.z) - float(a.get("sink", 0.0)), at.z),
				"how": "as before (no pad: %s)" % why}
	# the level: the average ground under the footprint; not where water stands
	var total := 0.0
	var n := 0
	for s in _pad_samples(pad, 1.0):
		var g := _grid_height(s.x, s.y)
		if water_level_at(s.x, s.y) > g:
			refuse.call("in water")
			return
		total += g
		n += 1
	var level := total / n
	# the earthwork, over the footprint and one grid cell round it
	var core := cell
	var reach: float = pad.h.length() + core
	var cut := 0.0
	var fill := 0.0
	for pz in range(floori((pad.c.y - reach) / cell), ceili((pad.c.y + reach) / cell) + 1):
		for px in range(floori((pad.c.x - reach) / cell), ceili((pad.c.x + reach) / cell) + 1):
			if _pad_dist(pad, Vector2(px * cell, pz * cell)) <= core:
				var d := _h(px, pz) - level
				cut = maxf(cut, d)
				fill = maxf(fill, -d)
	if maxf(cut, fill) > PAD_MAX_EARTHWORK:
		refuse.call("%.1f m cut, %.1f m fill" % [cut, fill])
		return
	var r: float = pad.h.length()
	var slope := Vector2(_grid_height(pad.c.x + r, pad.c.y) - _grid_height(pad.c.x - r, pad.c.y),
			_grid_height(pad.c.x, pad.c.y + r) - _grid_height(pad.c.x, pad.c.y - r)).length() / (2.0 * r)
	var headroom := maxf(PAD_MAX_BANK_SLOPE - 1.25 * slope, 0.1)
	var bank := clampf(1.5 * maxf(cut, fill) / headroom, maxf(4.0, 2.0 * cell), PAD_MAX_BANK)
	reach = pad.h.length() + core + bank
	var x0 := floori((pad.c.x - reach) / cell)
	var x1 := ceili((pad.c.x + reach) / cell)
	var z0 := floori((pad.c.y - reach) / cell)
	var z1 := ceili((pad.c.y + reach) / cell)
	if x0 < 1 or z0 < 1 or x1 > hsize - 2 or z1 > hsize - 2:
		refuse.call("too near the zone's edge")
		return
	var an := hsize + 2
	var changed := 0
	for pz in range(z0, z1 + 1):
		for px in range(x0, x1 + 1):
			var w2 := Vector2(px * cell, pz * cell)
			var d := _pad_dist(pad, w2)
			if d >= core + bank:
				continue
			var kept := false
			for q in pads:                                 # an earlier pad's level ground stays as it is
				if _pad_dist(q, w2) <= core:
					kept = true
					break
			if kept:
				continue
			var k := pz * hsize + px
			var old := heights[k]
			var h := lerpf(old, level, 1.0 - smoothstep(core, core + bank, d))
			if h == old:
				continue
			heights[k] = h
			if apron.size() == an * an:
				apron[(pz + 1) * an + px + 1] += h - old
			changed += 1
	pad["level"] = level
	pad["bank"] = bank
	pads.append(pad)
	var sink := float(a.get("sink", 0.0))
	var y := minf(level - sink, level - 0.05 - box.position.y * sc)     # (its base never shows on its own pad)
	_add_place[i] = {"pos": Vector3(at.x, y, at.z),
			"how": "pad at %.2f (cut %.2f, fill %.2f, bank %.1f m, %d cells)" % [level, cut, fill, bank, changed]}


## The zone's own fixtures standing on ground a pad reshaped (within 3 m of it) go up or down with it.
func _follow_ground(before: PackedFloat32Array) -> void:
	var moved := 0
	for f in info.fixtures:
		var pp: Array = f.pos
		var x := float(pp[0])
		var z := float(pp[2])
		var gx := clampf(x / cell, 0.0, hsize - 1.001)
		var gz := clampf(z / cell, 0.0, hsize - 1.001)
		var ix := int(gx)
		var iz := int(gz)
		var old := lerpf(lerpf(before[iz * hsize + ix], before[iz * hsize + ix + 1], gx - ix),
				lerpf(before[(iz + 1) * hsize + ix], before[(iz + 1) * hsize + ix + 1], gx - ix), gz - iz)
		var d := _grid_height(x, z) - old
		if absf(d) < 0.01 or absf(float(pp[1]) - old) > 3.0:
			continue
		pp[1] = float(pp[1]) + d
		moved += 1
	if moved > 0:
		fit_log.append("followed|%d of the zone's own fixtures moved with the pads' ground" % moved)


## How far a piece's base hangs over the ground at most (m; <= 0: it reaches the ground everywhere), sampled every
## half metre over its box's base.
func base_gap(box: AABB, xf: Transform3D) -> float:
	var nx := clampi(ceili(box.size.x / 0.5), 1, 24)
	var nz := clampi(ceili(box.size.z / 0.5), 1, 24)
	var worst := -INF
	for ix in nx + 1:
		for iz in nz + 1:
			var w := xf * Vector3(box.position.x + box.size.x * ix / nx, box.position.y, box.position.z + box.size.z * iz / nz)
			worst = maxf(worst, w.y - _grid_height(w.x, w.z))
	return worst


## A small addition's place fitted to the ground (GroundFit), or null when it stays as authored (see above).
func _fit_small(a: Dictionary, path: String, at: Vector3):
	var box := _model_box(path)
	var sink := float(a.get("sink", 0.0))
	var sc := float(a.get("scale", 1.0))
	if box.size == Vector3.ZERO or sink < 0.0 or maxf(box.size.x, box.size.z) * sc > FIT_MAX_SIDE:
		return null
	var yaw := deg_to_rad(float(a.get("yaw", 0.0)))
	var today := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), at)
	if base_gap(box, today) <= FIT_FLOAT_M:
		return null
	# on a drop over three times its own height (a cairn on a cliff's edge) lowering it would bury it: left as it was
	var lo := INF
	var hi := -INF
	for ix in 5:
		for iz in 5:
			var w := today * Vector3(box.position.x + box.size.x * ix / 4.0, 0.0, box.position.z + box.size.z * iz / 4.0)
			var g := _grid_height(w.x, w.z)
			lo = minf(lo, g)
			hi = maxf(hi, g)
	if hi - lo > 3.0 * box.size.y * sc:
		push_warning("zone_additions: %s stands on a %.1f m drop - placed as before" % [String(a.get("name", "")), hi - lo])
		return null
	return GroundFit.fit(box, at, yaw, GroundFit.kind_of(-1, box), _grid_height, minf(sink, FIT_SINK_MAX), sc)


## An added building's materials: its own zone's textures, in this zone's texture set.
func _src_materials(src: int) -> NifMaterials:
	if not _src_mats.has(src):
		var base := dir.path_join("../zone%03d" % src)
		var folders := {}
		for k in info.texture_sets:
			folders[k] = base.path_join(info.texture_sets[k])
		var nm := NifMaterials.new(folders, texture_set)
		nm.world = true
		_src_mats[src] = nm
	return _src_mats[src]


func _build_fixtures() -> void:
	_add_buildings()
	var per_model := {}
	for f in info.fixtures:
		var m := int(f.m)
		if not per_model.has(m):
			per_model[m] = []
		per_model[m].append(f)
	var body := StaticBody3D.new()
	body.name = "FixtureBodies"
	body.collision_layer = LAYER_WALL
	body.collision_mask = 0
	add_child(body)
	# floors: the client's ground pick sees the Collide fixtures' scene nodes plus the dynamic objects (see picked), so
	# their visible faces are floors on the floor layer; every other fixture's faces are scenery (the camera arm)
	var floor_body := StaticBody3D.new()
	floor_body.name = "FloorBodies"
	floor_body.collision_layer = LAYER_FLOOR
	floor_body.collision_mask = 0
	add_child(floor_body)
	var scenery_body := StaticBody3D.new()
	scenery_body.name = "SceneryBodies"
	scenery_body.collision_layer = LAYER_SCENERY
	scenery_body.collision_mask = 0
	add_child(scenery_body)
	var proxy_cache := {}
	var floor_cache := {}
	var shape_cache := {}
	# ladders: the client's 'climb' nodes are walls, and touching one starts climbing (Player reads the body's name)
	var climb_body := StaticBody3D.new()
	climb_body.name = "ClimbBodies"
	climb_body.collision_layer = LAYER_WALL
	climb_body.collision_mask = 0
	add_child(climb_body)
	var climb_cache := {}
	for m in per_model:
		var model: Dictionary = info.models[m]
		var tm := Time.get_ticks_usec()
		var own := materials
		if model.has("src_zone"):                          # (an added building: its textures are its own zone's)
			materials = _src_materials(int(model.src_zone))
		var parts := _load_model(dir.path_join(model.file), bool(model.get("ambient_only", false)))
		materials = own
		prof["models"] = int(prof.get("models", 0)) + Time.get_ticks_usec() - tm
		if parts.is_empty() or (parts.meshes.is_empty() and parts.particles.is_empty() and parts.doors.is_empty()):
			continue
		var xforms: Array[Transform3D] = []
		var crowns := bool(model.get("ambient_only", false)) and not evergreen(String(model.get("name", "")))
		if String(model.get("name", "")).to_lower().contains("bindstone"):
			for f in per_model[m]:
				bindstones.append(Vector3(f.pos[0], f.pos[1], f.pos[2]))
		for f in per_model[m]:
			var basis := Basis(Vector3.UP, deg_to_rad(float(f.yaw))).scaled(Vector3.ONE * float(f.scale))
			if f.has("basis"):                                 # dungeon pieces: a full rotation (columns x, y, z)
				var bb: Array = f.basis
				basis = Basis(Vector3(bb[0], bb[1], bb[2]), Vector3(bb[3], bb[4], bb[5]), Vector3(bb[6], bb[7], bb[8]))
			xforms.append(Transform3D(basis, Vector3(f.pos[0], f.pos[1], f.pos[2])))
		if crowns and not parts.meshes.is_empty():
			var box := AABB()
			for k in parts.meshes.size():
				var pb: AABB = parts.meshes[k][1] * (parts.meshes[k][0] as Mesh).get_aabb()
				box = pb if k == 0 else box.merge(pb)
			if box.size.y > 3.0:                              # (trees, not bushes)
				var crown := box.position + box.size * Vector3(0.5, 0.72, 0.5)
				for x in xforms:
					tree_crowns.append(Vector4((x * crown).x, (x * crown).y, (x * crown).z,
							maxf(box.size.x, box.size.z) * 0.3 * x.basis.get_scale().x))
		# one batch per model part per map cell, so the renderer can skip cells that are off screen or far away
		var cells := {}
		for i in xforms.size():
			var c := Vector2i(clampi(int(xforms[i].origin.x / FIXTURE_CELL_M), 0, 255),
					clampi(int(xforms[i].origin.z / FIXTURE_CELL_M), 0, 255))
			if not cells.has(c):
				cells[c] = []
			cells[c].append(i)
		var size := _parts_radius(parts) * 2.0 if not parts.meshes.is_empty() else 2.0
		model_radius[m] = size * 0.5                     # (Foliage keeps its bushes off every placed object)
		var far := clampf(VIEW_RANGE_PER_M * size, VIEW_RANGE_MIN_M, VIEW_RANGE_MAX_M)
		if model.has("effect_range_m"):
			far = float(model.effect_range_m)            # moneffects.csv max visible range
		for spot in parts.get("light_spots", []):       # remastered: lanterns, torches, candles, fire pits give light
			for x in xforms:
				_add_fixture_light(x * (spot.at as Vector3), String(spot.kind))
		for spec in parts.particles:                    # fires, smoke, glows: the NIF's own particle systems
			for x in xforms:
				var ps := _make_particles(spec, x, far * view_mult)
				ps.set_meta("base_far", far)
				add_child(ps)
		if not parts.doors.is_empty():
			for i in xforms.size():
				var fid := int((per_model[m][i] as Dictionary).get("id", -1))
				_make_doors(parts, xforms[i], int(info.get("id", 0)) * 1000000 + fid * 100 if fid > 0 else -1)
		# the new trees (TreeSwap): drawn instead of the original's meshes, and walled by their own trunks (below)
		var swapped: bool = TreeSwap.build(self, String(model.file), xforms, FIXTURE_CELL_M, far, view_mult,
				int(info.get("id", -1)), _grid_height)
		for part in ([] if swapped else parts.meshes):
			for c in cells:
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = part[0]
				mm.instance_count = cells[c].size()
				for k in cells[c].size():
					mm.set_instance_transform(k, xforms[cells[c][k]] * part[1])
				var mmi := MultiMeshInstance3D.new()
				mmi.name = "%s_%s_%d_%d" % [model.name, part[0].resource_name, c.x, c.y]
				mmi.multimesh = mm
				mmi.set_meta("base_far", far)
				mmi.visibility_range_end = far * view_mult
				mmi.visibility_range_end_margin = far * view_mult * 0.1
				mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
				add_child(mmi)
		for i in xforms.size():
			var vf: PackedVector3Array = parts.visible_faces
			if vf.is_empty() or swapped:                # (a new tree: the old one's shape is no floor to climb)
				continue
			var fk := "%d/%.2f" % [m, float(per_model[m][i].scale)]
			if not floor_cache.has(fk):
				var sc := PackedVector3Array()
				sc.resize(vf.size())
				for k in vf.size():
					sc[k] = vf[k] * float(per_model[m][i].scale)
				var fs := ConcavePolygonShape3D.new()
				fs.backface_collision = true
				fs.set_faces(sc)
				floor_cache[fk] = fs
			var fcs := CollisionShape3D.new()
			fcs.shape = floor_cache[fk]
			fcs.transform = _shape_xf(per_model[m][i], xforms[i])
			(floor_body if picked(per_model[m][i]) else scenery_body).add_child(fcs)
		# trees: the client's stand-in box around the trunk (proxy_faces), for fixtures it doesn't collide with - or,
		# for a new tree, a post the width of its own trunk (owner 2026-11-17: the old box was an invisible wall)
		for i in xforms.size():
			var pf: Dictionary = per_model[m][i]
			var walled: bool = int(pf.get("radius", 0)) > 0 or (swapped and bool(pf.get("collide", false)))
			if (picked(pf) and not swapped) or pf.get("no_collision", false) or not walled or pf.has("basis"):
				continue
			var at := xforms[i].origin
			var base_y := at.y if city else maxf(at.y - 512.0 * 0.025, _grid_height(at.x, at.z))
			base_y = at.y + snappedf(base_y - at.y, 0.1)        # (shapes shared between trees of a size)
			var posts := TreeSwap.trunk_posts(String(model.file), xforms[i], int(info.get("id", -1))) if swapped \
					else PackedVector3Array()
			var pk := "%d/%.2f/%.1f" % [int(pf.radius), float(pf.scale), base_y - at.y] if posts.is_empty() \
					else "t%s/%.1f" % [str(posts), base_y - at.y]
			if not proxy_cache.has(pk):
				var ps := ConcavePolygonShape3D.new()
				if not posts.is_empty():
					ps.set_faces(TreeSwap.trunk_faces(posts, base_y, at, Player.STEP_LEAD))
				else:
					ps.set_faces(proxy_faces(int(pf.radius), float(pf.scale), base_y, at, Player.STEP_LEAD))
				proxy_cache[pk] = ps
			var pcs := CollisionShape3D.new()
			pcs.shape = proxy_cache[pk]
			pcs.transform = Transform3D(Basis.IDENTITY, at)
			body.add_child(pcs)
		# walls, as the client does it: only the model's "collidee" geometry, and only for fixtures the zone marks
		# Collide (fixtures.csv). Everything else (rocks, tents, logs, docks...) is a floor you can walk up onto
		# (64-unit pick) but not a wall, like the original
		var faces: PackedVector3Array = parts.collision if parts.collision.size() > 0 else PackedVector3Array()
		for i in xforms.size():
			var f: Dictionary = per_model[m][i]
			var use: PackedVector3Array = faces
			if f.get("no_collision", false) or not f.collide or swapped:     # (a new tree: its trunk post, above)
				use = PackedVector3Array()
			if use.is_empty():
				continue
			var key := "%d/%.2f" % [m, float(f.scale)]
			if not shape_cache.has(key):
				var scaled := PackedVector3Array()
				scaled.resize(use.size())
				for k in use.size():
					scaled[k] = use[k] * float(f.scale)
				var s := ConcavePolygonShape3D.new()
				s.set_faces(scaled)
				shape_cache[key] = s
			var cs := CollisionShape3D.new()
			cs.shape = shape_cache[key]
			cs.transform = _shape_xf(f, xforms[i])
			body.add_child(cs)
		var cfaces: PackedVector3Array = parts.climb
		for i in xforms.size():
			var f: Dictionary = per_model[m][i]
			if cfaces.is_empty() or f.get("no_collision", false) or not f.collide:
				continue
			var ckey := "%d/%.2f" % [m, float(f.scale)]
			if not climb_cache.has(ckey):
				var cs2 := PackedVector3Array()
				cs2.resize(cfaces.size())
				for k in cfaces.size():
					cs2[k] = cfaces[k] * float(f.scale)
				var csh := ConcavePolygonShape3D.new()
				csh.backface_collision = true
				csh.set_faces(cs2)
				climb_cache[ckey] = csh
			var ccs := CollisionShape3D.new()
			ccs.shape = climb_cache[ckey]
			ccs.transform = _shape_xf(f, xforms[i])
			climb_body.add_child(ccs)


## The door leaves of one placed object: each leaf posed closed / open from the NIF's keyframes (ZoneDoor); leaves
## of the same doorway (group) open together.
var doors: Array = []
var door_by_id := {}                         # the client's door id -> [ZoneDoor] (both leaves of a double door)


## base: the client's door id of this placed object without the piece - zone x 1,000,000 + fixtures.csv ID x 100
## (DoorRequestHandler: fixture = id / 100 % 10000, piece = id % 100); the piece is the door group's number
## ("door001" = 1, both leaves of a double door share it). -1: not a zone fixture (no server door).
func _make_doors(parts: Dictionary, at: Transform3D, base := -1) -> void:
	var by_group := {}
	for spec in parts.door_specs:
		var k := int(spec.id)
		if not parts.doors.has(k):
			continue
		var c: Array = spec.closed
		var o: Array = spec.open
		var closed := at * Transform3D(Basis(Vector3(c[0], c[1], c[2]), Vector3(c[3], c[4], c[5]), Vector3(c[6], c[7], c[8])),
				Vector3(c[9], c[10], c[11]))
		var opened := at * Transform3D(Basis(Vector3(o[0], o[1], o[2]), Vector3(o[3], o[4], o[5]), Vector3(o[6], o[7], o[8])),
				Vector3(o[9], o[10], o[11]))
		var d := ZoneDoor.new()
		add_child(d)
		d.setup(closed, opened, float(spec.get("seconds", 1.0)))
		for mesh in parts.doors[k].meshes:
			d.add_panel(mesh)
		var col: PackedVector3Array = parts.doors[k].collision
		if col.is_empty():                               # some NIFs have no collision piece for the leaf (Camelot
			col = PackedVector3Array()                   # Hills' brit_shop): its own panel stops you and takes the click
			for mesh in parts.doors[k].meshes:
				col.append_array((mesh as Mesh).get_faces())
		d.add_collision(col, LAYER_WALL)
		d.sound_flag = _door_flag()
		var g := String(spec.get("group", spec.name))
		var digits := RegEx.create_from_string("(\\d+)\\s*$").search(g)
		if base >= 0 and digits:
			d.door_id = base + int(digits.get_string(1))
			if not door_by_id.has(d.door_id):
				door_by_id[d.door_id] = []
			(door_by_id[d.door_id] as Array).append(d)
		if by_group.has(g):
			var other: ZoneDoor = by_group[g]
			d.partner = other
			if other.partner == null:
				other.partner = d
		else:
			by_group[g] = d
		doors.append(d)


## The cc_doors sound row for this zone's doors (sounds.json zone_door_flag: 1 outside dungeons, else silent).
var _door_flag_cache := -1


func _door_flag() -> int:
	if _door_flag_cache < 0:
		var idx = JSON.parse_string(FileAccess.get_file_as_string("res://content/sounds/sounds.json"))
		_door_flag_cache = int((idx.get("zone_door_flag", {}) as Dictionary).get(str(int(info.get("id", -1))), 1)) if idx is Dictionary else 0
	return _door_flag_cache


## Options > VIDEO view distance changed: every object's draw range times m (their own ranges kept as base_far).
func apply_view(m: float) -> void:
	for c in get_children():
		if c is GeometryInstance3D and c.has_meta("base_far"):
			var g := c as GeometryInstance3D
			var far := float(g.get_meta("base_far")) * m
			g.visibility_range_end = far
			if g is MultiMeshInstance3D:
				g.visibility_range_end_margin = far * 0.1


## One NetImmerse particle system as GPU particles at a fixture instance (see NifParticles).
func _make_particles(spec: Dictionary, at: Transform3D, far: float) -> GPUParticles3D:
	return NifParticles.build(spec, at, far, materials)


func _parts_radius(parts: Dictionary) -> float:
	var box := AABB()
	var first := true
	for part in parts.meshes:
		var b: AABB = part[1] * (part[0] as Mesh).get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box.size.length() * 0.5


## {meshes: [[Mesh, local Transform3D]], collision: faces, visible_faces: faces} for one converted model.
## ambient_only: the zone's nifs.csv "Ambient Only" column - lit by the ambient light alone (NifMaterials).
func _load_model(path: String, ambient_only := false) -> Dictionary:
	var data := model_data(path)
	if data.is_empty():
		push_warning("could not load " + path)
		return {}
	var specs: Array = data.specs
	if ambient_only:
		specs = specs.map(func(sp): return (sp as Dictionary).merged({"ambient_only": true}, true))
	var out := {"meshes": [], "collision": PackedVector3Array(), "visible_faces": PackedVector3Array(),
			"climb": PackedVector3Array(), "particles": data.particles,
			"doors": {}, "door_specs": data.door_specs, "light_spots": []}
	for nd in data.nodes:
		var nm := String(nd.name)
		var local: Transform3D = nd.xform
		var surfs: Array = nd.surfaces
		# door leaves (nif_doors): panels "door<k>_..." and collision "doorcol<k>_..." in the leaf's own frame,
		# kept apart from the static batches so they can swing open
		if nm.begins_with("door"):
			var is_col := nm.begins_with("doorcol")
			var k := int(nm.trim_prefix("doorcol" if is_col else "door").get_slice("_", 0))
			if not out.doors.has(k):
				out.doors[k] = {"meshes": [], "collision": PackedVector3Array()}
			if is_col:
				out.doors[k].collision.append_array(nd.faces)
			else:
				out.doors[k].meshes.append(_model_mesh(nm, surfs, specs, path))
			continue
		if nm.begins_with("collision_"):
			out.collision.append_array(nd.faces)
			continue
		if nm.begins_with("climb_"):                  # a ladder's climb wall (nif_static.climb_shapes)
			out.climb.append_array(nd.faces)
			continue
		out.visible_faces.append_array(nd.faces)
		for sf in surfs:
			var si := int(sf[2])
			if si >= 0 and si < specs.size():
				var kind := String(LIGHT_TEXTURES.get(String((specs[si] as Dictionary).get("slots", {}).get("base", {}).get("tex", "")).to_lower(), ""))
				if kind != "":
					_light_spots(out.light_spots, (sf[0] as Array)[Mesh.ARRAY_VERTEX], local, kind)
				_region_spots(out.light_spots, sf[0], local, String((specs[si] as Dictionary).get("slots", {}).get("base", {}).get("tex", "")).to_lower())
		out.meshes.append([_model_mesh(nm, surfs, specs, path), local])
	return out


## One node's mesh from its cached surfaces, each with its NifMaterials material.
func _model_mesh(nm: String, surfs: Array, specs: Array, path: String) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.resource_name = nm
	for sf in surfs:
		mesh.add_surface_from_arrays(int(sf[3]), sf[0], [], {}, int(sf[1]))
		var si := int(sf[2])
		if si >= 0 and si < specs.size():
			mesh.surface_set_material(mesh.get_surface_count() - 1, materials.material(specs[si]))
		else:
			push_warning("%s: surface %d has no converted material" % [path, mesh.get_surface_count() - 1])
	return mesh


# ---------------------------------------------------------------- the model cache

## Owner 2026-10-28 ("let's build both ... the model cache will be really good"): reading a zone was mostly
## parsing its models' glTF (JSON with base64 buffers) - Camelot 2.5 of its 2.9 s. The first time a model is read,
## what the zone needs of it (each node's arrays, material numbers and faces) is written next to it as
## <model>.mcache (zstd); after that the cache is read instead, unless the glTF is newer or MODEL_CACHE_VERSION
## changed. Content is per computer (not in git): each computer builds its own cache on its first visit.
const MODEL_CACHE_VERSION := 1


static var model_cache := true             # (tests: --model-cache=0 parses every glTF as before)


static func model_data(path: String) -> Dictionary:
	if not model_cache:
		return _parse_model(path)
	var cache := path.get_basename() + ".mcache"
	if FileAccess.file_exists(cache) and FileAccess.get_modified_time(cache) >= FileAccess.get_modified_time(path):
		var f := FileAccess.open_compressed(cache, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
		if f:
			var d = f.get_var()
			f.close()
			if d is Dictionary and int((d as Dictionary).get("v", 0)) == MODEL_CACHE_VERSION:
				return d
	var data := _parse_model(path)
	if data.is_empty():
		return data
	var tmp := cache + ".tmp"
	var w := FileAccess.open_compressed(tmp, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if w:
		w.store_var(data)
		w.close()
		DirAccess.remove_absolute(ProjectSettings.globalize_path(cache))
		DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(cache))
	return data


## The glTF read the slow way: each mesh node's surfaces straight from the parsed meshes (no scene, no read-back
## from the graphics card), placed in the model's frame.
static func _parse_model(path: String) -> Dictionary:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK:
		return {}
	var extras: Dictionary = state.json.get("extras", {})
	var data := {"v": MODEL_CACHE_VERSION, "specs": extras.get("nif_materials", []),
			"particles": extras.get("nif_particles", []), "door_specs": extras.get("nif_doors", []), "nodes": []}
	var nodes := state.get_nodes()
	var meshes := state.get_meshes()
	for i in nodes.size():
		var n: GLTFNode = nodes[i]
		if n.mesh < 0 or n.mesh >= meshes.size():
			continue
		var xf: Transform3D = n.xform
		var up := n.parent
		while up >= 0:
			xf = (nodes[up] as GLTFNode).xform * xf
			up = (nodes[up] as GLTFNode).parent
		var im: ImporterMesh = (meshes[n.mesh] as GLTFMesh).mesh
		if im == null:
			continue
		var nm := String(n.get("original_name")) if n.get("original_name") != null else ""
		if nm == "":
			nm = String(n.resource_name)
		var surfs := []
		for s in im.get_surface_count():
			var mat := im.get_surface_material(s)
			var mname := mat.resource_name if mat else ""
			var si := int(mname.substr(7)) if mname.begins_with("nifmat:") else -1
			surfs.append([im.get_surface_arrays(s), im.get_surface_format(s), si, im.get_surface_primitive_type(s)])
		# door leaves keep their own frame (they swing about it); everything else in the model's frame
		data.nodes.append({"name": nm, "xform": xf, "surfaces": surfs,
				"faces": _faces(surfs, Transform3D.IDENTITY if nm.begins_with("door") else xf)})
	return data


## A node's triangles (three corners each), as Mesh.get_faces gave them - from the arrays, not the GPU.
static func _faces(surfs: Array, xf: Transform3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	for sf in surfs:
		if int(sf[3]) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var arrays: Array = sf[0]
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var idx = arrays[Mesh.ARRAY_INDEX]
		if idx is PackedInt32Array and (idx as PackedInt32Array).size() > 0:
			var base := out.size()
			out.resize(base + (idx as PackedInt32Array).size())
			var k := base
			for j in idx:
				out[k] = xf * verts[j]
				k += 1
		else:
			for v in verts:
				out.append(xf * v)
	return out


func set_texture_set(set_name: String) -> void:
	texture_set = set_name
	materials.set_texture_set(set_name)
	_bind_water_textures()
	set_terrain_set(terrain_set)


# ---------------------------------------------------------------- textures

func _load_texture(path: String) -> Texture2D:
	var t0 := Time.get_ticks_usec()
	var tex := _load_texture_now(path)
	prof["terrain textures"] = int(prof.get("terrain textures", 0)) + Time.get_ticks_usec() - t0
	return tex


func _load_texture_now(path: String) -> Texture2D:
	var img := NifMaterials.load_image(path)                # (compressed textures: Options > Video)
	if img == null:
		push_warning("missing texture " + path)
		return null
	return ImageTexture.create_from_image(img)


func _mean_luminance(img: Image) -> float:
	var small := img.duplicate() as Image
	small.resize(16, 16, Image.INTERPOLATE_BILINEAR)
	var total := 0.0
	for y in 16:
		for x in 16:
			var c := small.get_pixel(x, y)
			total += c.r * 0.299 + c.g * 0.587 + c.b * 0.114
	return total / 256.0


## Fixtures taken away (claude 2026-12-01, the Hardcore graveyards: the memorial plaza's ground, the lots' signposts on
## holy ground): every placed instance within `radius` of `at` (x, z), or anywhere whose model's name has `named` in
## it, shrunk to nothing; within the radius their collision, lights and particles go too. Returns how many went.
func hide_fixtures(at: Vector2, radius: float, named := "") -> int:
	var n := 0
	var gone := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO)
	for c in get_children():
		if c is MultiMeshInstance3D:
			var mmi := c as MultiMeshInstance3D
			var mm := mmi.multimesh
			if mm == null:
				continue
			var by_name := named != "" and String(mmi.name).to_lower().contains(named)
			if not by_name and radius <= 0.0:
				continue
			for k in mm.instance_count:
				var t := mm.get_instance_transform(k)
				if t.basis.get_scale().length() < 0.0001:
					continue
				if by_name or (radius > 0.0 and Vector2(t.origin.x, t.origin.z).distance_to(at) < radius):
					mm.set_instance_transform(k, Transform3D(gone.basis, t.origin))
					n += 1
		elif radius > 0.0 and (c is GPUParticles3D or c is OmniLight3D) and Vector2(c.position.x, c.position.z).distance_to(at) < radius:
			c.visible = false
		elif radius > 0.0 and c is StaticBody3D and String(c.name) in ["FixtureBodies", "FloorBodies", "SceneryBodies", "ClimbBodies"]:
			for s in c.get_children():
				if s is CollisionShape3D and Vector2(s.position.x, s.position.z).distance_to(at) < radius:
					(s as CollisionShape3D).disabled = true
	return n


# ---------------------------------------------------------------- the GM build tool's pieces

## Owner 2026-12-05 ("Build the GM placement tool ... This will help me flesh out the world, and create a marker in the
## placement of it that's easy for you to read and learn from"): the buildings and props placed with the build tool
## (Options > TOOLS > BUILD TOOL, GM mode - world/gm_build_tool.gd), kept in user://world/gm_builds.json
## (world/gm_builds.gd). Each is its own node under GmBuilds - not batched like the zone's fixtures - so the tool can
## pick it up, turn it, move it and take it away while you watch. Walled and walkable like an added building.
const GmBuildStore := preload("res://game/world/gm_builds.gd")
const LAYER_GM := 64                         # the build tool's pick: only its own pieces are on it
var gm_root: Node3D
var _gm_parts := {}                          # model path -> _load_model's parts (each loaded once)


func _build_gm() -> void:
	gm_root = Node3D.new()
	gm_root.name = "GmBuilds"
	add_child(gm_root)
	for e in GmBuildStore.for_zone(int(info.get("id", -1))):
		if not bool(e.get("baked", false)):
			gm_root.add_child(make_gm_piece(e))


## One placed piece, or the tool's ghost (ghost: no walls, no floor, no pick, no lights) - zone-local [x, y, z], yaw
## degrees, scale. Null when the model can't be read.
func make_gm_piece(e: Dictionary, ghost := false) -> Node3D:
	var node := Node3D.new()
	node.name = "Gm_" + String(e.get("id", "ghost")).validate_node_name()
	node.set_meta("gm_id", String(e.get("id", "")))
	var p: Array = e.get("pos", [0, 0, 0])
	node.position = Vector3(float(p[0]), float(p[1]), float(p[2]))
	node.rotation.y = deg_to_rad(float(e.get("yaw", 0.0)))
	var parts := _gm_model(e)
	if parts.is_empty():
		var miss := MeshInstance3D.new()                  # (a model this computer hasn't got: a red post marks it)
		var bm := BoxMesh.new()
		bm.size = Vector3(0.6, 2.0, 0.6)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.9, 0.15, 0.1)
		bm.material = mat
		miss.mesh = bm
		miss.position.y = 1.0
		node.add_child(miss)
		node.set_meta("radius", 1.0)
		node.set_meta("height", 2.0)
		return node
	var sc := float(e.get("scale", 1.0))
	var model := Node3D.new()
	model.name = "Model"
	model.scale = Vector3.ONE * sc
	node.add_child(model)
	var box := AABB()
	var first := true
	for part in parts.meshes:
		var mi := MeshInstance3D.new()
		mi.mesh = part[0]
		mi.transform = part[1]
		if ghost:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		model.add_child(mi)
		var b: AABB = part[1] * (part[0] as Mesh).get_aabb()
		box = b if first else box.merge(b)
		first = false
	node.set_meta("radius", maxf(0.5, Vector2(maxf(absf(box.position.x), absf(box.end.x)),
			maxf(absf(box.position.z), absf(box.end.z))).length() * sc))
	node.set_meta("height", maxf(0.5, box.end.y * sc))
	for spec in parts.particles:                        # (a campfire's flames)
		var ps := _make_particles(spec, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), Vector3.ZERO), 200.0)
		node.add_child(ps)
	if ghost:
		for k in parts.doors:                            # (the ghost: its doors shut, just their look)
			for mesh in parts.doors[k].meshes:
				var dm := MeshInstance3D.new()
				dm.mesh = mesh
				dm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				for spec in parts.door_specs:
					if int(spec.id) == int(k):
						var c: Array = spec.closed
						dm.transform = Transform3D(Basis(Vector3(c[0], c[1], c[2]), Vector3(c[3], c[4], c[5]),
								Vector3(c[6], c[7], c[8])), Vector3(c[9], c[10], c[11]))
				model.add_child(dm)
		return node
	if not parts.doors.is_empty():                       # its doors, that open like the world's own (no server door)
		var before := doors.size()
		_make_doors(parts, Transform3D.IDENTITY, -1)
		var mine := doors.slice(before)
		for d in mine:
			remove_child(d)
			model.add_child(d)
		node.set_meta("doors", mine)
	var scaled := func(faces: PackedVector3Array) -> PackedVector3Array:
		var out := PackedVector3Array()
		out.resize(faces.size())
		for k in faces.size():
			out[k] = faces[k] * sc
		return out
	if not parts.visible_faces.is_empty():
		var vis: PackedVector3Array = scaled.call(parts.visible_faces)
		for layer in [LAYER_FLOOR, LAYER_GM]:            # (stand on it; and the tool's pick)
			var body := StaticBody3D.new()
			body.collision_layer = layer
			body.collision_mask = 0
			var shape := ConcavePolygonShape3D.new()
			shape.backface_collision = true
			shape.set_faces(vis)
			var cs := CollisionShape3D.new()
			cs.shape = shape
			body.add_child(cs)
			node.add_child(body)
	if not parts.collision.is_empty() and bool(e.get("collide", true)):
		var wall := StaticBody3D.new()
		wall.name = "Walls"
		wall.collision_layer = LAYER_WALL
		wall.collision_mask = 0
		var ws := ConcavePolygonShape3D.new()
		ws.set_faces(scaled.call(parts.collision))
		var wcs := CollisionShape3D.new()
		wcs.shape = ws
		wall.add_child(wcs)
		node.add_child(wall)
	var lamps := []
	for spot in parts.get("light_spots", []):            # (a lantern, a brazier: its light, with remastered lighting)
		var at: Vector3 = node.transform * (Basis.IDENTITY.scaled(Vector3.ONE * sc) * (spot.at as Vector3))
		lamps.append(_make_lamp(at, String(spot.kind)))
	node.set_meta("lamps", lamps)
	if float(e.get("clear", 0.0)) > 0.0:                 # the zone's own trees and rocks under it, hidden
		hide_fixtures(Vector2(node.position.x, node.position.z), float(e.clear))
	return node


## A placed piece taken out of the world (its lamps too).
func remove_gm_piece(node: Node3D) -> void:
	if not is_instance_valid(node):
		return
	for o in node.get_meta("lamps", []):
		if is_instance_valid(o):
			_lights.erase(o)
			o.queue_free()
	for d in node.get_meta("doors", []):
		doors.erase(d)
	if node.get_parent():
		node.get_parent().remove_child(node)          # (gone at once: the tool looks it up again this frame)
	node.queue_free()


func gm_piece(id: String) -> Node3D:
	if gm_root == null:
		return null
	for c in gm_root.get_children():
		if String(c.get_meta("gm_id", "")) == id:
			return c
	return null


func _gm_model(e: Dictionary) -> Dictionary:
	var src := int(e.get("zone", info.get("id", -1)))
	var file := String(e.get("file", ""))
	var path := dir.path_join(file if src == int(info.get("id", -1)) else "../zone%03d/%s" % [src, file])
	if _gm_parts.has(path):
		return _gm_parts[path]
	var parts := {}
	if file != "" and FileAccess.file_exists(path):
		var own := materials
		if src != int(info.get("id", -1)):
			materials = _src_materials(src)
		parts = _load_model(path, bool(e.get("ambient", false)))
		materials = own
		if not parts.is_empty() and parts.meshes.is_empty() and parts.particles.is_empty():
			parts = {}
	_gm_parts[path] = parts
	return parts
