extends RefCounted
## The server's new world objects (owner 2026-11-11) - models the item catalogue has none of, drawn here by their
## object model numbers (the server's CampingSupplies / SoulbindStones / TreasureChests use the same numbers):
##   32001-32003  a soulbind stone (Albion, Midgard, Hibernia): the realm's bind stone at three quarters its size
##   32011-32017  a campfire, tiers grey .. purple: the zones' stone ring with its burning logs (Midgard's ringed fire
##                pit for the better tiers), a warm flickering light, the fire a little livelier tier by tier
##   32021-32027  a cooking pot over a fire, tiers grey .. purple
##   32033-32034  a farm cart overturned in the road / set back on its wheels (a dynamic event's repairs)
##   32032        a pot of gold at a rainbow's end (RealmPhenomena's "gold" find): a squat black pot heaped with coins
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


static func is_custom(model: int) -> bool:
	return SOULBIND.has(model) or (model >= 32011 and model <= 32017) or (model >= 32021 and model <= 32027) \
			or model == SEARCH_SPOT or model == POT_OF_GOLD or model == CART_OVERTURNED or model == CART_RIGHTED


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
	return null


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
