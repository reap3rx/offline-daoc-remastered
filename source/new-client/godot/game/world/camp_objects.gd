extends RefCounted
## The server's new world objects (owner 2026-11-11) - models the item catalogue has none of, drawn here by their
## object model numbers (the server's CampingSupplies / SoulbindStones / TreasureChests use the same numbers):
##   32001-32003  a soulbind stone (Albion, Midgard, Hibernia): the realm's bind stone at three quarters its size
##   32011-32017  a campfire, tiers grey .. purple: the zones' stone ring with its burning logs (Midgard's ringed fire
##                pit for the better tiers), a warm flickering light, the fire a little livelier tier by tier
##   32021-32027  a cooking pot over a fire, tiers grey .. purple
##   32033-32034  a farm cart overturned in the road / set back on its wheels (a dynamic event's repairs)
##   32032        a pot of gold at a rainbow's end (RealmPhenomena's "gold" find): a squat black pot heaped with coins
##   32091-32092  a dynamic event's cage, shut / broken open (rescue) - claude 2026-12-18, the events quality pass
##   32093-32094  a beacon pyre, dark / burning (beacons)
##   32095        a bundle to carry off (carry): a lashed sack and a small chest under a marker pennant
##   32096-32097  an enemy camp's tent, standing / burned (burn)
##   32098        a faerie ring: a circle of pale toadstools with a faint glow (a ward to stand in)
##   32099        a bundle of sheaves to carry off (carry, when it's grain): two tied sheaves and the glint
##   32100-32101  a roadblock of felled trunks and sharpened stakes across a road / sawn up and rolled to the verge
##                (claude 2026-12-19, the events round 2: the gang's toll, the sawyer clears them)
##   32102-32103  an ant hole: a heap of dug earth round a dark burrow / stopped up and trodden flat
##   32104-32105  a fence section broken down / mended (a farm's fence the raiders tore through)
##   32031        a story quest's search spot (StoryQuestManager's clue): a small golden glint over the ground with a
##                faint column of light, so it is found from a distance and never mistaken for the zone's own crates
## Models: pipeline/build_camping.py -> content/camping (the zones' fire models with their textures); the bind stones
## are housing's (content/housing/models).

const Housing := preload("res://game/world/housing.gd")
const FxLight := preload("res://game/fx_light.gd")

const SOULBIND := {32001: "models/obj_aphbindstone.gltf", 32002: "models/obj_mphbindstone.gltf",
		32003: "models/obj_hphbindstone.gltf"}
const SOULBIND_SCALE := 0.75
const DIR := "res://content/camping"


const SEARCH_SPOT := 32031
const POT_OF_GOLD := 32032
const CART_OVERTURNED := 32033
const CART_RIGHTED := 32034
const CAGE_SHUT := 32091
const CAGE_OPEN := 32092
const PYRE_DARK := 32093
const PYRE_LIT := 32094
const BUNDLE := 32095
const TENT_UP := 32096
const TENT_BURNED := 32097
const FAERIE_RING := 32098
const SHEAVES := 32099
const ROADBLOCK := 32100
const ROADBLOCK_CLEARED := 32101
const ANT_HOLE := 32102
const ANT_HOLE_FILLED := 32103
const FENCE_BROKEN := 32104
const FENCE_MENDED := 32105


static func is_custom(model: int) -> bool:
	return SOULBIND.has(model) or (model >= 32011 and model <= 32017) or (model >= 32021 and model <= 32027) \
			or model == SEARCH_SPOT or model == POT_OF_GOLD or model == CART_OVERTURNED or model == CART_RIGHTED \
			or (model >= CAGE_SHUT and model <= FENCE_MENDED)


## The object's model, or null when its files are missing (the caller then shows the loot bag).
static func make(model: int) -> Node3D:
	if SOULBIND.has(model):
		var s := Housing._make(String(SOULBIND[model]), false, "")
		if s:
			s.scale = Vector3.ONE * SOULBIND_SCALE
		return s
	if model >= 32011 and model <= 32017:
		return _fire(model - 32010)
	if model >= 32021 and model <= 32027:
		return _pot(model - 32020)
	if model == SEARCH_SPOT:
		return _search_spot()
	if model == POT_OF_GOLD:
		return _pot_of_gold()
	if model == CART_OVERTURNED or model == CART_RIGHTED:
		return _cart(model == CART_OVERTURNED)
	if model == CAGE_SHUT or model == CAGE_OPEN:
		return _cage(model == CAGE_OPEN)
	if model == PYRE_DARK or model == PYRE_LIT:
		return _pyre(model == PYRE_LIT)
	if model == BUNDLE:
		return _bundle()
	if model == TENT_UP or model == TENT_BURNED:
		return _tent(model == TENT_BURNED)
	if model == FAERIE_RING:
		return _faerie_ring()
	if model == SHEAVES:
		return _sheaves()
	if model == ROADBLOCK or model == ROADBLOCK_CLEARED:
		return _roadblock(model == ROADBLOCK_CLEARED)
	if model == ANT_HOLE or model == ANT_HOLE_FILLED:
		return _ant_hole(model == ANT_HOLE_FILLED)
	if model == FENCE_BROKEN or model == FENCE_MENDED:
		return _fence(model == FENCE_MENDED)
	return null


## A roadblock (the gang's toll): two felled trunks laid across the road, one on the other, with sharpened stakes
## driven in slantwise in front and a rope strung between two posts. Cleared: the trunks sawn into rounds and rolled
## to the verge, a heap of sawdust and chips where they lay.
static func _roadblock(cleared: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Roadblock"
	var bark := _mat(Color(0.3, 0.22, 0.15), 0.97)
	var wood := _mat(Color(0.62, 0.48, 0.3), 0.9)
	var rope := _mat(Color(0.55, 0.47, 0.32))
	var dust := _mat(Color(0.74, 0.62, 0.42), 1.0)
	if cleared:
		for i in 5:                                       # the rounds, on their ends and their sides at the verge
			var mi := MeshInstance3D.new()
			var c := CylinderMesh.new()
			c.top_radius = 0.34 - 0.03 * (i % 2)
			c.bottom_radius = c.top_radius
			c.height = 0.55
			c.radial_segments = 10
			c.material = bark
			mi.mesh = c
			root.add_child(mi)
			var side := i % 2 == 0
			mi.position = Vector3(3.4 + 0.75 * floorf(i / 2.0), 0.27 if not side else 0.34, -0.6 + 0.7 * (i % 3))
			if side:
				mi.rotation = Vector3(PI / 2, 0.4 * i, 0)
			var face := MeshInstance3D.new()             # the sawn face, pale
			var fc := CylinderMesh.new()
			fc.top_radius = c.top_radius * 0.96
			fc.bottom_radius = fc.top_radius
			fc.height = 0.02
			fc.material = wood
			face.mesh = fc
			face.position = Vector3(0, 0.28, 0)
			mi.add_child(face)
		var heap := MeshInstance3D.new()
		var hm := SphereMesh.new()
		hm.radius = 0.9
		hm.height = 0.22
		hm.is_hemisphere = true
		hm.material = dust
		heap.mesh = hm
		root.add_child(heap)
		return root
	for k in 2:                                           # the trunks across the road
		var y := 0.38 + 0.62 * k
		_pole(root, Vector3(-3.6, y, 0.1 * k), Vector3(3.6, y + 0.08 * k, -0.1 * k), 0.36 - 0.06 * k, bark)
		for e in [-1.0, 1.0]:                             # their sawn ends
			var face := MeshInstance3D.new()
			var fc := CylinderMesh.new()
			fc.top_radius = 0.34 - 0.06 * k
			fc.bottom_radius = fc.top_radius
			fc.height = 0.03
			fc.material = wood
			face.mesh = fc
			face.position = Vector3(e * 3.61, y + 0.04 * k * (1 + e), 0.1 * k * (1 - e) * 0.5)
			face.rotation = Vector3(0, 0, PI / 2)
			root.add_child(face)
	for i in 7:                                           # the stakes, points out toward the road's travellers
		var x := -3.0 + i * 1.0
		var foot := Vector3(x, 0, -0.45)
		var tip := Vector3(x + 0.1 * (i % 2), 1.35, -1.25)
		_pole(root, foot, tip, 0.06, wood)
		var point := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.065
		cone.height = 0.22
		cone.radial_segments = 6
		cone.material = wood
		point.mesh = cone
		root.add_child(point)
		point.position = tip + (tip - foot).normalized() * 0.1
		var up := (tip - foot).normalized()
		point.basis = Basis(Vector3.UP.cross(up).normalized(), Vector3.UP.angle_to(up))
	for e in [-1.0, 1.0]:                                 # the toll rope between two posts
		_pole(root, Vector3(e * 4.2, 0, 0.6), Vector3(e * 4.2, 1.5, 0.6), 0.07, bark)
	_box(root, Vector3(8.4, 0.04, 0.04), Vector3(0, 1.35, 0.6), rope)
	return root


## An ant hole (the ants in a barley field): a ring of dug-out earth round a dark burrow. Stopped up: a low trodden
## patch of fresh earth.
static func _ant_hole(filled: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "AntHole"
	var earth := _mat(Color(0.5, 0.36, 0.22), 1.0)
	var fresh := _mat(Color(0.34, 0.24, 0.15), 1.0)
	var dark := _mat(Color(0.04, 0.03, 0.02), 1.0)
	if filled:
		var patch := MeshInstance3D.new()
		var pm := CylinderMesh.new()
		pm.top_radius = 1.3
		pm.bottom_radius = 1.45
		pm.height = 0.08
		pm.radial_segments = 14
		pm.material = fresh
		patch.mesh = pm
		patch.position.y = 0.03
		root.add_child(patch)
		return root
	var ring := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = 0.7
	t.outer_radius = 2.0
	t.rings = 18
	t.ring_segments = 8
	t.material = earth
	ring.mesh = t
	ring.scale = Vector3(1, 0.85, 1)
	ring.position.y = 0.3
	root.add_child(ring)
	var hole := MeshInstance3D.new()
	var hm := CylinderMesh.new()
	hm.top_radius = 0.75
	hm.bottom_radius = 0.45
	hm.height = 0.05
	hm.material = dark
	hole.mesh = hm
	hole.position.y = 0.3
	root.add_child(hole)
	for i in 6:                                           # clods thrown out round it
		var a := TAU * i / 6.0 + 0.4
		var clod := MeshInstance3D.new()
		var cm := SphereMesh.new()
		cm.radius = 0.18 + 0.05 * (i % 3)
		cm.height = cm.radius * 1.3
		cm.material = earth
		clod.mesh = cm
		clod.position = Vector3(cos(a) * 2.4, 0.1, sin(a) * 2.4)
		root.add_child(clod)
	return root


## A fence section (a farm's): two posts and three rails. Broken: one post leaning, the rails down in the grass.
## Mended: upright, the rails up and pale where they're new.
static func _fence(mended: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Fence"
	var old := _mat(Color(0.4, 0.31, 0.2), 0.95)
	var fresh_wood := _mat(Color(0.66, 0.53, 0.34), 0.9)
	var w := 3.2
	_pole(root, Vector3(-w * 0.5, 0, 0), Vector3(-w * 0.5, 1.3, 0), 0.08, old)
	if mended:
		_pole(root, Vector3(w * 0.5, 0, 0), Vector3(w * 0.5, 1.3, 0), 0.08, fresh_wood)
		for y: float in [0.35, 0.7, 1.05]:
			_box(root, Vector3(w, 0.09, 0.05), Vector3(0, y, 0.06), fresh_wood)
		return root
	_pole(root, Vector3(w * 0.5, 0, 0), Vector3(w * 0.5 + 0.55, 1.15, 0.2), 0.08, old)   # knocked askew
	_box(root, Vector3(w, 0.09, 0.05), Vector3(0.1, 0.06, 0.5), old, Vector3(0, 0.2, 0))  # the rails, down
	_box(root, Vector3(w * 0.8, 0.09, 0.05), Vector3(-0.2, 0.06, -0.4), old, Vector3(0, -0.35, 0))
	_box(root, Vector3(w * 0.6, 0.09, 0.05), Vector3(-0.9, 0.55, 0.05), old, Vector3(0, 0, -0.45))   # one still hung
	return root


## A faerie ring (a ward to stand in): a circle of pale toadstools three metres across, a faint green-gold glow in it.
static func _faerie_ring() -> Node3D:
	var root := Node3D.new()
	root.name = "FaerieRing"
	var stem := _mat(Color(0.86, 0.83, 0.74), 0.9)
	var cap := _mat(Color(0.93, 0.9, 0.82), 0.7)
	cap.emission_enabled = true
	cap.emission = Color(0.55, 0.75, 0.45)
	cap.emission_energy_multiplier = 0.35
	var n := 16
	for i in n:
		var a := TAU * i / float(n) + randf() * 0.15
		var r := 1.8 + randf() * 0.2
		var h := 0.22 + randf() * 0.18
		var at := Vector3(cos(a) * r, 0, sin(a) * r)
		_pole(root, at, at + Vector3(0, h, 0), 0.035, stem)
		var mi := MeshInstance3D.new()
		var sp := SphereMesh.new()
		sp.radius = 0.13 + randf() * 0.07
		sp.height = sp.radius
		sp.is_hemisphere = true
		sp.material = cap
		mi.mesh = sp
		mi.position = at + Vector3(0, h, 0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	var glow := _mat(Color(0.55, 0.85, 0.45), 1.0)       # a faint ring of light on the grass, so it reads by day too
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	glow.albedo_color = Color(0.45, 0.8, 0.35, 0.35)
	var band := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 1.65
	tor.outer_radius = 2.05
	tor.rings = 48
	tor.ring_segments = 6
	tor.material = glow
	band.mesh = tor
	band.scale = Vector3(1, 0.08, 1)
	band.position = Vector3(0, 0.03, 0)
	band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(band)
	var light := OmniLight3D.new()
	light.light_color = Color(0.6, 0.9, 0.5)
	light.light_energy = 0.9
	light.omni_range = 4.5
	light.position = Vector3(0, 0.4, 0)
	light.distance_fade_enabled = true
	light.distance_fade_begin = 50.0
	light.distance_fade_length = 15.0
	root.add_child(light)
	return root


## Two tied sheaves leaning together (carry, when it's grain), with the search spots' glint so they're seen.
static func _sheaves() -> Node3D:
	var root := Node3D.new()
	root.name = "Sheaves"
	var straw := _mat(Color(0.82, 0.68, 0.36), 1.0)
	var tie := _mat(Color(0.45, 0.33, 0.18))
	for k in 2:
		var s := Node3D.new()
		root.add_child(s)
		s.position = Vector3(-0.18 + 0.36 * k, 0, 0)
		s.rotation = Vector3(0, 0, 0.18 * (1 if k == 0 else -1))
		var mi := MeshInstance3D.new()
		var c := CylinderMesh.new()
		c.top_radius = 0.2
		c.bottom_radius = 0.14
		c.height = 0.9
		c.material = straw
		mi.mesh = c
		mi.position = Vector3(0, 0.45, 0)
		s.add_child(mi)
		_box(s, Vector3(0.32, 0.06, 0.32), Vector3(0, 0.5, 0), tie)
	var spot := _search_spot()
	if spot:
		spot.position = Vector3(0, 0.3, 0)
		root.add_child(spot)
	return root


static func _mat(c: Color, rough := 0.92, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


static func _box(parent: Node3D, size: Vector3, at: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	b.material = mat
	mi.mesh = b
	mi.position = at
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _pole(parent: Node3D, from: Vector3, to: Vector3, r: float, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	var d := to - from
	c.top_radius = r
	c.bottom_radius = r * 1.1
	c.height = d.length()
	c.radial_segments = 6
	c.material = mat
	mi.mesh = c
	parent.add_child(mi)
	mi.position = (from + to) * 0.5
	var up := d.normalized()
	if absf(up.dot(Vector3.UP)) < 0.999:
		var axis := Vector3.UP.cross(up).normalized()
		mi.basis = Basis(axis, Vector3.UP.angle_to(up))
	return mi


## A pen of lashed poles on a plank floor, a captive's (rescue). Broken open, its door hangs off and two bars are gone.
static func _cage(open: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Cage"
	var wood := _mat(Color(0.36, 0.25, 0.15))
	var dark := _mat(Color(0.22, 0.15, 0.09), 0.95)
	var rope := _mat(Color(0.55, 0.47, 0.32))
	var w := 1.8
	var h := 1.9
	_box(root, Vector3(w + 0.2, 0.12, w + 0.2), Vector3(0, 0.06, 0), dark)
	_box(root, Vector3(w + 0.2, 0.12, w + 0.2), Vector3(0, h, 0), dark)
	var n := 6
	for side in 4:
		for i in n + 1:
			var t := -w * 0.5 + w * float(i) / n
			if open and side == 0 and (i == 2 or i == 3):
				continue                                  # the broken bars
			var a := Vector3(t, 0.1, -w * 0.5)
			match side:
				1: a = Vector3(w * 0.5, 0.1, t)
				2: a = Vector3(-t, 0.1, w * 0.5)
				3: a = Vector3(-w * 0.5, 0.1, -t)
			_pole(root, a, a + Vector3(0, h - 0.1, 0), 0.04, wood)
	for y: float in [0.55, 1.35]:
		_box(root, Vector3(w + 0.1, 0.05, 0.05), Vector3(0, y, -w * 0.5 - 0.03), rope)
		_box(root, Vector3(w + 0.1, 0.05, 0.05), Vector3(0, y, w * 0.5 + 0.03), rope)
	if open:
		var door := Node3D.new()                          # the door, torn and hanging askew in front
		root.add_child(door)
		door.position = Vector3(-0.2, 0.05, -w * 0.5 - 0.6)
		door.rotation = Vector3(0.35, 0.6, 0.2)
		for i in 4:
			_pole(door, Vector3(i * 0.18, 0, 0), Vector3(i * 0.18, 1.3, 0), 0.035, wood)
		_box(door, Vector3(0.65, 0.05, 0.05), Vector3(0.27, 0.9, 0), rope)
	return root


## A signal beacon: a stone footing and a stack of split logs and brush on it. Lit, it roars - a big fire, a strong
## flickering light seen far off (beacons).
static func _pyre(lit: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Beacon"
	var stone := _mat(Color(0.45, 0.44, 0.41), 0.97)
	var wood := _mat(Color(0.3, 0.21, 0.13) if not lit else Color(0.12, 0.08, 0.06))
	for i in 8:
		var a := TAU * i / 8.0
		_box(root, Vector3(0.55, 0.45, 0.4), Vector3(cos(a) * 1.0, 0.22, sin(a) * 1.0), stone, Vector3(0, -a, 0))
	for i in 10:
		var a := TAU * i / 10.0 + 0.2
		var foot := Vector3(cos(a) * 0.75, 0.3, sin(a) * 0.75)
		_pole(root, foot, Vector3(cos(a) * 0.12, 2.3, sin(a) * 0.12), 0.07, wood)
	if lit:
		var logs_file := DIR + "/effect_campfire_sfx.gltf"
		var fire: Node3D = NifScene.copy_of(logs_file) if FileAccess.file_exists(logs_file) else null
		if fire:
			fire.scale = Vector3.ONE * 2.4
			fire.position = Vector3(0, 0.5, 0)
			root.add_child(fire)
			NifParticles.fit_to_scale(fire)
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.58, 0.25)
		light.light_energy = 3.2
		light.omni_range = 16.0
		light.omni_attenuation = 1.2
		light.shadow_enabled = true
		light.distance_fade_enabled = true
		light.distance_fade_begin = 140.0
		light.distance_fade_length = 40.0
		light.position = Vector3(0, 2.4, 0)
		root.add_child(light)
		var tw := light.create_tween().set_loops()
		tw.tween_property(light, "light_energy", 2.6, 0.21)
		tw.tween_property(light, "light_energy", 3.5, 0.16)
		tw.tween_property(light, "light_energy", 2.9, 0.27)
	return root


## Something to carry off (carry): a lashed sack against a small iron-bound chest, a pennant on a stake over them so
## it is seen across a camp, and the faint column of light the search spots have.
static func _bundle() -> Node3D:
	var root := Node3D.new()
	root.name = "Bundle"
	var sack := MeshInstance3D.new()
	var sm := CapsuleMesh.new()
	sm.radius = 0.3
	sm.height = 0.9
	sm.material = _mat(Color(0.6, 0.52, 0.36), 1.0)
	sack.mesh = sm
	sack.position = Vector3(-0.25, 0.3, 0)
	sack.rotation = Vector3(0, 0, 1.35)
	root.add_child(sack)
	var chest := Node3D.new()
	root.add_child(chest)
	chest.position = Vector3(0.35, 0, 0.1)
	_box(chest, Vector3(0.6, 0.38, 0.4), Vector3(0, 0.19, 0), _mat(Color(0.38, 0.24, 0.12)))
	var iron := _mat(Color(0.15, 0.14, 0.13), 0.5, 0.6)
	_box(chest, Vector3(0.62, 0.05, 0.42), Vector3(0, 0.36, 0), iron)
	_box(chest, Vector3(0.05, 0.4, 0.42), Vector3(-0.2, 0.19, 0), iron)
	_box(chest, Vector3(0.05, 0.4, 0.42), Vector3(0.2, 0.19, 0), iron)
	_pole(root, Vector3(0.05, 0, -0.35), Vector3(0.05, 2.2, -0.35), 0.03, _mat(Color(0.3, 0.2, 0.12)))
	var flag := _mat(Color(0.75, 0.62, 0.2), 0.8)
	flag.cull_mode = BaseMaterial3D.CULL_DISABLED
	_box(root, Vector3(0.55, 0.32, 0.02), Vector3(0.33, 1.95, -0.35), flag)
	var spot := _search_spot()
	if spot:
		spot.position = Vector3(0, 0.4, 0)
		root.add_child(spot)
	return root


## An enemy camp's tent (burn): an A-frame of hide over a ridge pole. Burned, a charred frame on a black patch with the
## fire still at it and smoke going up.
static func _tent(burned: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Tent"
	var wood := _mat(Color(0.3, 0.21, 0.13) if not burned else Color(0.07, 0.06, 0.05))
	var hide := _mat(Color(0.55, 0.45, 0.3), 1.0)
	hide.cull_mode = BaseMaterial3D.CULL_DISABLED
	var L := 3.0
	var h := 2.0
	var half := 1.5
	_pole(root, Vector3(0, 0, -L * 0.5), Vector3(0, h, -L * 0.5), 0.06, wood)
	_pole(root, Vector3(0, 0, L * 0.5), Vector3(0, h, L * 0.5), 0.06, wood)
	_pole(root, Vector3(0, h, -L * 0.6), Vector3(0, h, L * 0.6), 0.05, wood)
	if not burned:
		var slope := sqrt(h * h + half * half)
		var ang := atan2(h, half)
		for sgn: float in [-1.0, 1.0]:
			_box(root, Vector3(slope, 0.03, L), Vector3(sgn * half * 0.5, h * 0.5, 0), hide, Vector3(0, 0, -sgn * ang))
		return root
	var ash := _mat(Color(0.05, 0.05, 0.05), 1.0)
	_box(root, Vector3(3.6, 0.03, 4.0), Vector3(0, 0.015, 0), ash)
	for i in 3:
		_pole(root, Vector3(-half + i * 0.3, 0, -0.8 + i * 0.7), Vector3(-0.2 + i * 0.15, h * 0.7, -0.6 + i * 0.6), 0.05, wood)
	var logs_file := DIR + "/effect_campfire_sfx.gltf"
	var fire: Node3D = NifScene.copy_of(logs_file) if FileAccess.file_exists(logs_file) else null
	if fire:
		fire.scale = Vector3.ONE * 1.6
		root.add_child(fire)
		NifParticles.fit_to_scale(fire)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.5, 0.2)
	light.light_energy = 1.8
	light.omni_range = 9.0
	light.distance_fade_enabled = true
	light.distance_fade_begin = 80.0
	light.distance_fade_length = 20.0
	light.position = Vector3(0, 1.0, 0)
	root.add_child(light)
	return root


## A two-wheeled farm cart (owner 2026-11-30, the Curmudgeon Harvest's Set It Right): its plank bed, sides, two spoked
## wheels on an axle and the shafts. Overturned it lies on its side with a sack burst in the road.
static func _cart(overturned: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Cart"
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.42, 0.29, 0.17)
	wood.roughness = 0.92
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.26, 0.18, 0.11)
	dark.roughness = 0.95
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.14, 0.13, 0.12)
	iron.metallic = 0.6
	iron.roughness = 0.5
	var cart := Node3D.new()
	root.add_child(cart)
	var r := 0.55                                           # the wheels' radius: the bed sits on the axle
	var box := func(size: Vector3, at: Vector3, mat: Material) -> void:
		var m := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = size
		b.material = mat
		m.mesh = b
		m.position = at
		cart.add_child(m)
	box.call(Vector3(1.3, 0.08, 2.0), Vector3(0, r + 0.1, 0), wood)                 # the bed
	box.call(Vector3(0.06, 0.4, 2.0), Vector3(0.62, r + 0.34, 0), wood)             # the sides
	box.call(Vector3(0.06, 0.4, 2.0), Vector3(-0.62, r + 0.34, 0), wood)
	box.call(Vector3(1.3, 0.4, 0.06), Vector3(0, r + 0.34, -0.97), wood)            # the tail board
	box.call(Vector3(0.07, 0.07, 1.9), Vector3(0.45, r + 0.04, 1.75), dark)         # the shafts
	box.call(Vector3(0.07, 0.07, 1.9), Vector3(-0.45, r + 0.04, 1.75), dark)
	var axle := MeshInstance3D.new()
	var ax := CylinderMesh.new()
	ax.top_radius = 0.04
	ax.bottom_radius = 0.04
	ax.height = 1.62
	ax.material = iron
	axle.mesh = ax
	axle.rotation = Vector3(0, 0, PI / 2)
	axle.position = Vector3(0, r, 0)
	cart.add_child(axle)
	for side in [-1.0, 1.0]:
		var wheel := Node3D.new()
		wheel.position = Vector3(side * 0.76, r, 0)
		cart.add_child(wheel)
		var rim := MeshInstance3D.new()
		var t := TorusMesh.new()
		t.inner_radius = r - 0.06
		t.outer_radius = r
		t.material = iron
		rim.mesh = t
		rim.rotation = Vector3(0, 0, PI / 2)
		wheel.add_child(rim)
		for k in 6:                                        # the spokes
			var sp := MeshInstance3D.new()
			var sb := BoxMesh.new()
			sb.size = Vector3(0.04, r * 2.0 - 0.08, 0.04)
			sb.material = wood
			sp.mesh = sb
			sp.rotation = Vector3(TAU * k / 6.0, 0, 0)
			wheel.add_child(sp)
	if overturned:
		cart.rotation = Vector3(0, 0, deg_to_rad(82))       # over on its side
		cart.position = Vector3(0.55, 0.62, 0)
		var grain := StandardMaterial3D.new()
		grain.albedo_color = Color(0.78, 0.66, 0.38)
		grain.roughness = 1.0
		var heap := MeshInstance3D.new()
		var hm := SphereMesh.new()
		hm.radius = 0.6
		hm.height = 0.35
		hm.is_hemisphere = true
		hm.material = grain
		heap.mesh = hm
		heap.scale = Vector3(1.6, 1.0, 1.2)
		heap.position = Vector3(-0.9, 0.0, 0.2)
		root.add_child(heap)
		var sack := MeshInstance3D.new()
		var sm := CapsuleMesh.new()
		sm.radius = 0.22
		sm.height = 0.8
		var cloth := StandardMaterial3D.new()
		cloth.albedo_color = Color(0.6, 0.52, 0.38)
		cloth.roughness = 1.0
		sm.material = cloth
		sack.mesh = sm
		sack.rotation = Vector3(0, 0.6, PI / 2)
		sack.position = Vector3(-0.5, 0.2, -0.6)
		root.add_child(sack)
	return root


## A pot of gold (owner 2026-11-30, Bugs & Fixes: it showed as a loot bag): a squat black iron pot on three stubby
## feet, heaped over the brim with gold coins that catch the light.
static func _pot_of_gold() -> Node3D:
	var root := Node3D.new()
	root.name = "PotOfGold"
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.08, 0.075, 0.07)
	iron.metallic = 0.8
	iron.roughness = 0.4
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color(1.0, 0.78, 0.25)
	gold.metallic = 1.0
	gold.roughness = 0.25
	gold.emission_enabled = true
	gold.emission = Color(0.55, 0.38, 0.08)
	gold.emission_energy_multiplier = 0.5
	var mid := 0.3
	var body := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.32
	sphere.height = 0.5
	sphere.material = iron
	body.mesh = sphere
	body.position = Vector3(0, mid, 0)
	root.add_child(body)
	var rim := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.24
	torus.outer_radius = 0.3
	torus.material = iron
	rim.mesh = torus
	rim.position = Vector3(0, mid + 0.21, 0)
	root.add_child(rim)
	var heap := MeshInstance3D.new()
	var dome := SphereMesh.new()
	dome.radius = 0.25
	dome.height = 0.2
	dome.is_hemisphere = true
	dome.material = gold
	heap.mesh = dome
	heap.position = Vector3(0, mid + 0.17, 0)
	root.add_child(heap)
	for k in 3:                                             # stubby feet
		var a := TAU * k / 3.0
		var foot := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.04
		cyl.bottom_radius = 0.03
		cyl.height = 0.12
		cyl.material = iron
		foot.mesh = cyl
		foot.position = Vector3(cos(a) * 0.2, 0.06, sin(a) * 0.2)
		root.add_child(foot)
	var rng := RandomNumberGenerator.new()
	rng.seed = 32032
	for i in 14:                                            # coins on the heap and spilled at its foot
		var coin := MeshInstance3D.new()
		var c := CylinderMesh.new()
		c.top_radius = 0.045
		c.bottom_radius = 0.045
		c.height = 0.012
		c.radial_segments = 12
		c.material = gold
		coin.mesh = c
		var a := rng.randf() * TAU
		if i < 9:
			var r := rng.randf() * 0.2
			coin.position = Vector3(cos(a) * r, mid + 0.2 + 0.1 * (1.0 - r / 0.22) + rng.randf() * 0.02, sin(a) * r)
		else:
			var r := 0.38 + rng.randf() * 0.25
			coin.position = Vector3(cos(a) * r, 0.01, sin(a) * r)
		coin.rotation = Vector3(rng.randf_range(-0.6, 0.6), rng.randf() * TAU, rng.randf_range(-0.6, 0.6))
		root.add_child(coin)
	return root


## A search spot (owner 2026-11-23: a quest's clue drew as a crate - one hidden by the market's own crates, one on a
## river bank that said it was a salmon): a glinting golden mote at knee height that breathes, a soft light under it
## and a faint column of light above, seen from across a field.
static func _search_spot() -> Node3D:
	var root := Node3D.new()
	root.name = "SearchSpot"
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(1.0, 0.86, 0.45)
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.8, 0.35)
	glow.emission_energy_multiplier = 2.5
	var mote := MeshInstance3D.new()
	var ball := SphereMesh.new()
	ball.radius = 0.09
	ball.height = 0.18
	ball.material = glow
	mote.mesh = ball
	mote.position = Vector3(0, 0.45, 0)
	mote.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mote)
	var beam_mat := StandardMaterial3D.new()
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	beam_mat.albedo_color = Color(1.0, 0.82, 0.4, 0.18)
	beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var beam := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.02
	cyl.bottom_radius = 0.09
	cyl.height = 3.5
	cyl.cap_top = false
	cyl.cap_bottom = false
	cyl.material = beam_mat
	beam.mesh = cyl
	beam.position = Vector3(0, 0.45 + 1.75, 0)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(beam)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.82, 0.45)
	light.light_energy = 0.9
	light.omni_range = 2.5
	light.position = Vector3(0, 0.5, 0)
	light.distance_fade_enabled = true
	light.distance_fade_begin = 50.0
	light.distance_fade_length = 15.0
	root.add_child(light)
	var tw := mote.create_tween().set_loops()               # it breathes: up and down, brighter and dimmer
	tw.tween_property(mote, "position:y", 0.6, 1.1).set_trans(Tween.TRANS_SINE)
	tw.tween_property(mote, "position:y", 0.45, 1.1).set_trans(Tween.TRANS_SINE)
	var tl := light.create_tween().set_loops()
	tl.tween_property(light, "light_energy", 1.4, 1.1)
	tl.tween_property(light, "light_energy", 0.7, 1.1)
	return root


static func _fire(tier: int) -> Node3D:
	var root := Node3D.new()
	root.name = "Campfire_%d" % tier
	var ring_file := DIR + ("/valcampfire.gltf" if tier >= 5 else "/campfire.gltf")
	var ring: Node3D = NifScene.copy_of(ring_file) if FileAccess.file_exists(ring_file) else null
	if ring:
		root.add_child(ring)                              # (the zones' models are in metres, upright already)
		for c in ring.find_children("collision*", "", true, false):
			(c as Node).queue_free()
	var logs_file := DIR + "/effect_campfire_sfx.gltf"
	var logs: Node3D = NifScene.copy_of(logs_file) if FileAccess.file_exists(logs_file) else null
	if logs:
		logs.scale = Vector3.ONE * (1.0 + 0.06 * (tier - 1))            # (a better kit: a bigger fire)
		root.add_child(logs)
		NifParticles.fit_to_scale(logs)
	if ring == null and logs == null:
		root.free()
		return null
	var light := OmniLight3D.new()
	light.name = "CampfireLight"
	light.light_color = Color(1.0, 0.62, 0.3)
	light.light_energy = 1.6 + 0.15 * tier
	light.omni_range = 7.0 + 0.5 * tier
	light.omni_attenuation = 1.3
	light.shadow_enabled = true
	light.distance_fade_enabled = true
	light.distance_fade_begin = 60.0
	light.distance_fade_length = 20.0
	light.position = Vector3(0, 0.6, 0)
	root.add_child(light)
	var tw := light.create_tween().set_loops()            # a living flame: the light breathes and flickers
	tw.tween_property(light, "light_energy", light.light_energy * 0.82, 0.23)
	tw.tween_property(light, "light_energy", light.light_energy * 1.08, 0.17)
	tw.tween_property(light, "light_energy", light.light_energy * 0.9, 0.31)
	tw.tween_property(light, "light_energy", light.light_energy, 0.2)
	return root


static func _pot(tier: int) -> Node3D:
	# a black iron cauldron hung from a tripod of green sticks over the fire, stew steaming in it - built here (the
	# item catalogue's only pot is the frontier's boiling-oil vat, many times too big)
	var root := Node3D.new()
	root.name = "CookingPot_%d" % tier
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.09, 0.085, 0.08)
	iron.metallic = 0.75
	iron.roughness = 0.45
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.32, 0.22, 0.13)
	wood.roughness = 0.9
	var stew := StandardMaterial3D.new()
	stew.albedo_color = Color(0.45, 0.24, 0.1)
	stew.roughness = 0.35
	stew.emission_enabled = true
	stew.emission = Color(0.35, 0.14, 0.04)
	stew.emission_energy_multiplier = 0.6
	var hang := 0.72                                        # the pot's middle above the ground (over the logs)
	var body := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.3
	sphere.height = 0.5
	sphere.material = iron
	body.mesh = sphere
	body.position = Vector3(0, hang, 0)
	root.add_child(body)
	var rim := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.24
	torus.outer_radius = 0.29
	torus.material = iron
	rim.mesh = torus
	rim.position = Vector3(0, hang + 0.2, 0)
	root.add_child(rim)
	var top := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 0.25
	disc.bottom_radius = 0.25
	disc.height = 0.02
	disc.material = stew
	top.mesh = disc
	top.position = Vector3(0, hang + 0.17, 0)
	root.add_child(top)
	var apex := Vector3(0, hang + 0.95, 0)
	for k in 3:                                             # the tripod: three sticks meeting over the pot
		var a := TAU * k / 3.0 + 0.4
		var foot := Vector3(cos(a) * 0.85, 0.0, sin(a) * 0.85)
		var stick := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.025
		cyl.bottom_radius = 0.035
		cyl.height = foot.distance_to(apex) + 0.12
		cyl.material = wood
		stick.mesh = cyl
		root.add_child(stick)
		stick.look_at_from_position((foot + apex) * 0.5, apex, Vector3.UP if absf((apex - foot).normalized().dot(Vector3.UP)) < 0.99 else Vector3.RIGHT)
		stick.rotate_object_local(Vector3.RIGHT, PI / 2)
	var chain := MeshInstance3D.new()
	var link := CylinderMesh.new()
	link.top_radius = 0.008
	link.bottom_radius = 0.008
	link.height = apex.y - (hang + 0.2)
	link.material = iron
	chain.mesh = link
	chain.position = Vector3(0, (apex.y + hang + 0.2) * 0.5, 0)
	root.add_child(chain)
	root.add_child(_steam(Vector3(0, hang + 0.2, 0), tier))
	return root


## Steam off the stew: soft grey puffs rising and fading (more of them for the better pots).
static func _steam(at: Vector3, tier: int) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "Steam"
	p.position = at
	p.amount = 10 + tier * 2
	p.lifetime = 2.6
	p.preprocess = 2.0
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3.UP
	m.spread = 12.0
	m.initial_velocity_min = 0.25
	m.initial_velocity_max = 0.45
	m.gravity = Vector3(0, 0.05, 0)
	m.scale_min = 0.6
	m.scale_max = 1.3
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = 0.15
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.0))
	fade.add_point(0.2, Color(1, 1, 1, 0.35))
	fade.set_color(fade.get_point_count() - 1, Color(1, 1, 1, 0.0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	m.color_ramp = ramp
	p.process_material = m
	var quad := QuadMesh.new()
	quad.size = Vector2(0.35, 0.35)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(0.85, 0.85, 0.85)
	var g := GradientTexture2D.new()                        # a soft round puff
	var gg := Gradient.new()
	gg.set_color(0, Color(1, 1, 1, 1))
	gg.set_color(1, Color(1, 1, 1, 0))
	g.gradient = gg
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(1.0, 0.5)
	mat.albedo_texture = g
	quad.material = mat
	p.draw_pass_1 = quad
	return p
