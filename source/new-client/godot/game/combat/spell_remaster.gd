# (no class_name: preloaded where used - new scripts are not in the class cache)
extends RefCounted
## REMASTERED SPELL EFFECTS - rebuilt, not layered (owner 2026-12-07: "What if we really remastered them instead of
## trying to cover them up ... making them look fresh and modern while keeping the 'vibe' of the original spells").
## With remastered lighting on, an effect listed in RECIPES isn't the client's model any more: SpellFx asks here
## first and plays what's made here in its place - same moment, same place, same colours and shape, drawn by the
## engine: shapes from shader math instead of stretched 32-pixel pictures (sharp at any size), light that is really
## emitted (bright cores the glow picks up, real lights on the world), motion at the frame rate, and everything fading
## out instead of stopping. Off (or remastered lighting off): the client's own effect, exactly as before.
##   gathers    hib_druid_sum (druid spells' hands), hib_void_sum (void spells' hands)
##   bolts      hib_void1_trv (the void bolt: a core with a tail that ripples back from head to tail)
##   hits       hib_vexplo1_hit (void: an implosion - rays of void light pulled in round the target, then gone),
##              slvscint2_hit (the druid heal: real light, crisp star glints, rainbow rings drawn sharp)
##   upgrades   alb_eshield2_hit (the ruby shield: the client's own gem, polished - a cut stone that catches the
##              sky and the world's light)
## Pilot (2026-12-07): the druid heal, the void bolt and the ruby shield.

const FxLight := preload("res://game/fx_light.gd")
const Extras := preload("res://game/combat/spell_extras.gd")
const RANGE_M := 60.0

static var on := true
## The spell being gathered: its own hit folder (SpellFx.begin sets it) - its hand glows take that spell's nature.
static var hint := ""
## How big an effect played now is drawn (1: its own size) - a blow of a branded blade gives a smaller one (class_fx.gd).
static var shrink := 1.0
const DARK_HITS := ["mid_dkexplo1_hit", "mid_dkexplo2_hit", "mid_dkexplo3_hit", "mid_dkexplo4_hit", "mid_dkexplo5_hit",
		"mid_darkshield1_hit", "deathblast1_hit"]
static var _tex := {}
static var _shaders := {}

const RECIPES := {"hib_druid_sum": "druid_hands", "hib_void1_trv": "void_bolt",
		
		
		"mid_spirit_sum": "hands", "hib_mana_sum": "hands", "alb_redsorcery_sum": "hands", "alb_grnsorcery_sum": "hands",
		"alb_fire_sum": "hands", "mid_thane1_sum": "hands", "alb_cold_sum": "hands", "alb_paladin_sum": "hands",
		"alb_min_sum": "hands", "alb_cleric_sum": "hands", "cast1": "hands", "handglow_haze_red": "hands",
		"handglow_haze_green": "hands"}
## The other realms' and classes' gathering glows (the client's: a coloured puff on the hands): colour, the motes'
## kind and how hard they're drawn in, and what else gathers there.
const HAND_STYLES := {
	"mid_spirit_sum": [Color(0.55, 0.8, 1.0), "star", 6.0, "rune"],          # runemaster / spiritmaster: pale runic light
	"hib_mana_sum": [Color(0.35, 0.65, 1.0), "spark", 5.0, "swirl"],         # mana: a blue swirl
	"alb_redsorcery_sum": [Color(1.0, 0.22, 0.28), "spark", 7.0, "none"],    # sorcerer body magic
	"alb_grnsorcery_sum": [Color(0.45, 1.0, 0.3), "spark", 4.0, "bubble"],   # sorcerer mind/matter: acid green
	"alb_fire_sum": [Color(1.0, 0.55, 0.18), "ember", 3.0, "flame"],         # wizard / theurgist fire and earth
	"mid_thane1_sum": [Color(0.6, 0.75, 1.0), "spark", 9.0, "arc"],          # thane: crackling storm
	"alb_cold_sum": [Color(0.7, 0.9, 1.0), "star", 3.0, "frost"],            # ice
	"alb_paladin_sum": [Color(1.0, 0.82, 0.4), "star", 4.0, "none"],         # paladin chants: holy gold
	"alb_min_sum": [Color(0.95, 0.85, 0.55), "star", 3.0, "none"],           # minstrel songs
	"alb_cleric_sum": [Color(1.0, 0.9, 0.6), "star", 4.0, "none"],
	"cast1": [Color(0.85, 0.9, 1.0), "star", 4.0, "none", 0.6],                  # the common sparkle: white glints, as it was
	"handglow_haze_red": [Color(1.0, 0.18, 0.12), "spark", 3.0, "none"],     # necromantic red haze
	"handglow_haze_green": [Color(0.4, 1.0, 0.3), "spark", 3.0, "none"]}
const UPGRADES := {"alb_eshield2_hit": "gem"}


static func enabled() -> bool:
	return on and FxLight.enabled


static func _folder(nif: String) -> String:
	return nif.get_base_dir().get_file()


# ---------------------------------------------------------------- SpellFx's questions
## An effect on a character (SpellFx._play), made here in place of the client's: the node to hold / release, or
## null (not one of ours: the client's plays).
## target: what a cast effect points at (a ray's target); skip: how far into the client's effect it starts.
static func play(fx_id: int, nif: String, on_node: Node3D, height: float, keep: bool, bone: String,
		target: Node3D = null, skip := 0.0) -> Node3D:
	if not enabled() or on_node == null or not on_node.is_inside_tree():
		return null
	var f := _folder(nif)
	var rec := String(RECIPES.get(f, MORE_RECIPES.get(f, MORE_RECIPES_2.get(f, MORE_RECIPES_3.get(f, MORE_RECIPES_4.get(f, MORE_RECIPES_5.get(f, MORE_RECIPES_6.get(f, MORE_RECIPES_7.get(f, MORE_RECIPES_8.get(f, MORE_RECIPES_9.get(f, "")))))))))))
	if rec == "":
		return null
	var k := clampf(SpellFx.fx_size(on_node), 0.4, 2.5) * shrink
	var root := on_node.get_tree().current_scene
	if not RECIPES.has(f):
		return _run(rec, {"fx_id": fx_id, "nif": nif, "folder": f, "tier": _tier(nif), "on": on_node, "height": height,
				"keep": keep, "bone": bone, "target": target, "skip": skip, "k": k, "root": root})
	match String(RECIPES[f]):
		"druid_hands":
			return null                                # (audit 2026-12-07: the client's own orbs, decorated - see decorate)
		"void_hands":
			return _hands(on_node, bone, Color(0.62, 0.32, 1.0), "void", k)
		"hands":
			if hint in DARK_HITS:                      # a dark spell: its hands gather darkness (the Nightshade's strikes)
				return _hands(on_node, bone, Color(0.42, 0.16, 0.7), "darkness", k)
			return null                                # (audit 2026-12-07: the client's own orbs, decorated - see decorate)
		"druid_heal":
			return _carried("druid_heal", root, on_node, func(): return _druid_heal2(root, on_node, k, maxi(_tier(nif), 1)) if f.begins_with("hib_heal") else _druid_heal(root, on_node, height, k, maxi(_tier(nif), 2)))
		"void_implode":
			return _void_implode(root, on_node, k, _tier(nif))
	return null


## A bolt made here in place of the client's (SpellFx.fire flies it and releases it): null if not ours.
## hit_nif: the spell's hit - a bolt carries more the bigger the spell it brings (vexplo3: tier 3).
static func make_bolt(nif: String, hit_nif := "") -> Node3D:
	if not enabled():
		return null
	var tier := _tier(hit_nif) if hit_nif != "" else 1
	if String(RECIPES.get(_folder(nif), "")) == "void_bolt":
		return _void_bolt(tier)
	var rec := String(MORE_BOLTS.get(_folder(nif), ""))
	return _bolt(rec, _tier(nif), tier, _folder(nif)) if rec != "" else null


## Who cast at whom (SpellFx.fire, every spell): a drain's life streams back to them, a ray leaves their hands.
static var _caster_of := {}


static func note_caster(caster: Node3D, target: Node3D) -> void:
	if caster == null or target == null:
		return
	if _caster_of.size() > 256:
		_caster_of.clear()
	_caster_of[target.get_instance_id()] = [caster, Time.get_ticks_msec()]


static func caster_of(target: Node3D) -> Node3D:
	var c = _caster_of.get(target.get_instance_id()) if target else null
	if c is Array and Time.get_ticks_msec() - int(c[1]) < 8000 and is_instance_valid(c[0]) and (c[0] as Node).is_inside_tree():
		return c[0]
	return null


## The client's effect plays, made better here (its parts' materials).
static func decorate(nif: String, fx: Node3D) -> void:
	if not enabled() or fx == null:
		return
	var f := _folder(nif)
	if HAND_STYLES.has(f) or f == "hib_druid_sum":
		charge_reset(fx)                                 # (a pooled orb: what a last charge did to it, undone)
		_hand_motes(fx, HAND_STYLES[f][0] if HAND_STYLES.has(f) else Color(0.75, 0.9, 1.0))
		return
	if f in RIPPLE_BUBBLES:
		_ripple_bubble(fx)
		return
	if RING_ECHOES.has(f):
		_ring_echo(fx, RING_ECHOES[f])
		return
	if not UPGRADES.has(f):
		return
	match String(UPGRADES[f]):
		"gem":
			_polish_gem(fx)


## The casting hands (audit 2026-12-07: the remade glows lost the client's solid coloured orbs - "keep them very
## similar"): the client's own orb kept, and only added to it - a few motes of its colour drawn in to it from round the
## hand, quickening, so the gathering reads as power being drawn in.
static func _hand_motes(fx: Node3D, col: Color) -> void:
	var s := maxf(fx.global_basis.get_scale().x, 0.001)
	var had := fx.get_node_or_null("RemasterHandMotes") as Node3D
	if had:                                              # (a pooled orb used again: its motes are already on it)
		had.scale = Vector3.ONE / s
		for p in had.get_children():
			if p is GPUParticles3D:
				(p as GPUParticles3D).amount_ratio = MOTES_AT_REST
				(p as GPUParticles3D).restart()
		return
	var holder := Node3D.new()
	holder.name = "RemasterHandMotes"
	fx.add_child(holder)
	holder.scale = Vector3.ONE / s                       # (metres, whatever the orb's own scale)
	var mo := _particles(holder, 28, 0.6, _glow_mat("spark", col.lightened(0.2), 2.4), 0.035, false)
	mo.amount_ratio = MOTES_AT_REST                      # (14 of them: the rest are for an overcharge - charge_hands)
	var pm := mo.process_material as ParticleProcessMaterial
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
	pm.emission_sphere_radius = 0.3
	pm.radial_accel_min = -6.0
	pm.radial_accel_max = -4.0
	pm.tangential_accel_min = 2.0
	pm.tangential_accel_max = 3.0
	pm.scale_curve = _curve([0.0, 1.0, 0.3])
	mo.local_coords = true


# ---------------------------------------------------------------- the hands, charging
## Owner 2026-12-07: "Can we have it so the gather effects on the hands build as the spell charges? And it gets even
## bigger if you overcharge ... the lowest, quicker charge would be the dimmest (but not too dim), then middle charge
## (the spell you've trained up to) at the charge level that you currently see, then when you overcharge to the next
## highest tier ... even bigger and brighter." `c`: 0.6 (just started on the rank below) .. 1 (your own spell: the
## glow as it always was) .. 1.5 (fully overcharged); `full`: charged as far as it goes (it pulses). Below your own
## rank the client's orb is fainter, with fewer sparks and less light; past it the orb grows, a glow swells round it,
## sparks wheel round it and more motes are drawn in.
const MOTES_AT_REST := 0.5


static func charge_hands(handles: Array, c: float, full: bool) -> void:
	if not enabled():
		return
	var pulse := (0.5 + 0.5 * sin(Time.get_ticks_msec() / 90.0)) if full else 0.0
	var under := clampf((c - 0.6) / 0.4, 0.0, 1.0)         # 0 just started .. 1 your own spell
	var over := clampf((c - 1.0) / 0.5, 0.0, 1.0)          # 0 your own spell .. 1 fully overcharged
	var dim := lerpf(0.4, 1.0, under)                      # how much of the client's own glow shows
	for h in handles:
		if not (h is Node) or not is_instance_valid(h):
			continue
		var fx := _charge_target(h as Node)
		if fx == null or not fx.is_inside_tree():
			continue
		if not fx.has_meta("charge_base"):
			fx.set_meta("charge_base", fx.scale)
		fx.scale = (fx.get_meta("charge_base") as Vector3) * lerpf(0.8, 1.0, under) * (1.0 + 0.3 * over + 0.05 * pulse)
		# the client's orb: fewer of its sparks and fainter below your own rank
		for n in fx.find_children("*", "", true, false):
			if n.get_parent() and String(n.get_parent().name).begins_with("Remaster"):
				continue
			if n is GPUParticles3D:
				var gp := n as GPUParticles3D
				if not gp.has_meta("charge_ratio"):
					gp.set_meta("charge_ratio", gp.amount_ratio)
				gp.amount_ratio = float(gp.get_meta("charge_ratio")) * dim
			elif n is GeometryInstance3D:
				(n as GeometryInstance3D).transparency = 1.0 - dim
			elif n is OmniLight3D:
				var ol := n as OmniLight3D
				if not ol.has_meta("charge_e"):
					ol.set_meta("charge_e", ol.light_energy)
				ol.light_energy = float(ol.get_meta("charge_e")) * (dim + 1.2 * over + 0.4 * pulse)
		var mh := fx.get_node_or_null("RemasterHandMotes")
		if mh:
			for p in mh.get_children():
				if p is GPUParticles3D:
					(p as GPUParticles3D).amount_ratio = lerpf(0.3, MOTES_AT_REST, under) if over <= 0.0 else lerpf(MOTES_AT_REST, 1.0, over)
		# overcharged: a swelling glow round the orb and sparks wheeling round it, pulsing when it's as far as it goes
		var lay := fx.get_node_or_null("RemasterChargeLayer") as Node3D
		if over > 0.0 and lay == null:
			lay = _charge_layer(fx, _hand_col_of(fx))
		if lay:
			lay.visible = over > 0.0
			var g := lay.get_node_or_null("Glow") as MeshInstance3D
			if g:
				(g.material_override as ShaderMaterial).set_shader_parameter("fade", over * (0.7 + 0.3 * pulse))
				(g.mesh as QuadMesh).size = Vector2.ONE * lerpf(0.3, 0.6, over)
			var sp := lay.get_node_or_null("Sparks") as GPUParticles3D
			if sp:
				sp.amount_ratio = over


static func _hand_col_of(fx: Node3D) -> Color:
	if fx.has_meta("hand_col"):
		return fx.get_meta("hand_col")
	return FxLight.color_of(fx)


static func _charge_layer(fx: Node3D, col: Color) -> Node3D:
	var lay := Node3D.new()
	lay.name = "RemasterChargeLayer"
	fx.add_child(lay)
	lay.scale = Vector3.ONE / maxf(fx.global_basis.get_scale().x, 0.001)   # (metres)
	var g := _billboard(lay, _orb_mat(col.lightened(0.1), 2.6, false), 0.3)
	g.name = "Glow"
	var sp := _particles(lay, 24, 0.5, _glow_mat("spark", col.lightened(0.35), 3.0), 0.035, false)
	sp.name = "Sparks"
	sp.local_coords = true
	var pm := sp.process_material as ParticleProcessMaterial
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
	pm.emission_sphere_radius = 0.22
	pm.tangential_accel_min = 6.0
	pm.tangential_accel_max = 9.0
	pm.radial_accel_min = -2.0
	pm.radial_accel_max = -1.0
	pm.scale_curve = _curve([0.0, 1.0, 0.0])
	sp.amount_ratio = 0.0
	return lay


## The spell gone off (SpellFx.drop): an overcharge's glow and sparks die away with the orb, not held at full.
static func charge_fade(h: Node) -> void:
	if h == null:
		return
	var fx: Node3D = _charge_target(h)
	if fx == null:
		return
	var lay := fx.get_node_or_null("RemasterChargeLayer") as Node3D
	if lay == null or not lay.visible:
		return
	var g := lay.get_node_or_null("Glow") as MeshInstance3D
	if g:
		var m := g.material_override as ShaderMaterial
		var f0 := float(m.get_shader_parameter("fade"))
		g.create_tween().tween_method(func(x: float): m.set_shader_parameter("fade", x), f0, 0.0, 0.3)
	var sp := lay.get_node_or_null("Sparks") as GPUParticles3D
	if sp:
		sp.emitting = false


## A held glow used again (SpellFx.begin, the pool): what a last charge did to it undone.
static func charge_reset(fx: Node3D) -> void:
	if fx == null:
		return
	if fx.has_meta("charge_base"):
		fx.remove_meta("charge_base")
	var lay := fx.get_node_or_null("RemasterChargeLayer")
	if lay:
		fx.remove_child(lay)
		lay.queue_free()
	for n in fx.find_children("*", "", true, false):
		if n is GeometryInstance3D and not (n is GPUParticles3D):
			(n as GeometryInstance3D).transparency = 0.0
		if n.has_meta("charge_ratio"):
			n.remove_meta("charge_ratio")
		if n.has_meta("charge_e"):
			n.remove_meta("charge_e")


## The node a held glow's size is set on: ours, or the client's effect (in its bone holder).
static func _charge_target(h: Node) -> Node3D:
	if h.has_meta("filled"):                             # (a stand-in while its files loaded: the effect it became)
		var f = h.get_meta("filled")
		if f is Node and is_instance_valid(f):
			return _charge_target(f)
		return null
	if h.name.begins_with("FxPending") or (h.get_child_count() == 0 and not (h is NifScene) and not h.has_method("remaster_finish")):
		return null                                       # (still loading: nothing to grow yet)
	if h is BoneAttachment3D:                            # (SpellFx._play: the effect, or its holder, on the hand bone)
		for ch in h.get_children():
			if ch is Node3D:
				return ch
		return null
	return h as Node3D


# ---------------------------------------------------------------- the hands (gathering)
## A held glow in each casting hand: motes drawn into it, the hand lit - until the spell goes off (finish).
static func _hands(on_node: Node3D, bone: String, col: Color, kind: String, k: float, style := []) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterHands"
	var sk := SpellFx._skeleton(on_node)
	var bi := sk.find_bone(bone) if sk and bone.begins_with("Bip01") else -1
	if bi >= 0:
		var at := BoneAttachment3D.new()
		at.bone_name = sk.get_bone_name(bi)
		sk.add_child(at)
		at.add_child(fx)
		fx.own_holder = at
		fx.scale = Vector3.ONE / maxf(at.global_basis.get_scale().x, 0.001)   # (the bone's scale cancelled)
	else:
		on_node.add_child(fx)
		fx.position = Vector3(0, 1.2 * k, 0)
	fx.top_level = false
	# the glow itself: a small bright core (the glow picks it up) in a soft halo
	fx.set_meta("hand_col", col.lightened(0.25) if kind == "darkness" else col)   # (what its release lashes out in)
	if kind == "darkness":
		_hand_darkness(fx, col, k)
		return fx
	var core := _billboard(fx, _orb_mat(col, 5.0 if kind == "druid" else 3.5, kind == "void"), 0.22 * k)
	fx.fade_with(core)
	if kind == "style":
		_hand_style(fx, col, k, style)
		var sl := _light(fx, col, float(style[4]) if style.size() > 4 else 1.4, 3.2 * k, 0.0, false)
		fx.fade_light(sl)
		return fx
	# motes: druid - little star glints circling in; void - motes pulled hard into the hand, dark wisps
	if kind == "druid":
		var st := _particles(fx, 36, 0.9, _star_mat(col, 6.0), 0.07 * k, false)
		var pm := st.process_material as ParticleProcessMaterial
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
		pm.emission_sphere_radius = 0.32 * k
		pm.radial_accel_min = -2.5
		pm.radial_accel_max = -1.5
		pm.tangential_accel_min = 2.0
		pm.tangential_accel_max = 3.0
		pm.scale_curve = _curve([0.0, 1.0, 0.7, 0.0])
		pm.angle_min = 0.0                                   # (glints stand upright)
		pm.angle_max = 0.0
	else:
		var mo := _particles(fx, 40, 0.5, _glow_mat("spark", col.lightened(0.3), 3.0), 0.05 * k, false)
		var mm := mo.process_material as ParticleProcessMaterial
		mm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
		mm.emission_sphere_radius = 0.45 * k
		mm.radial_accel_min = -14.0
		mm.radial_accel_max = -10.0
		mm.tangential_accel_min = 4.0
		mm.tangential_accel_max = 6.0
		var wi := _particles(fx, 12, 0.7, _smoke_dark_mat(Color(0.12, 0.03, 0.2)), 0.16 * k, false)
		var wm := wi.process_material as ParticleProcessMaterial
		wm.emission_sphere_radius = 0.06 * k
		wm.gravity = Vector3(0, 0.25, 0)
	var l := _light(fx, col, 1.6, 3.5 * k, 0.0, false)
	fx.fade_light(l)
	return fx


## Darkness gathered in the hand (the dark blasts' casters): a knot of black smoke curling in on itself with violet
## light deep inside it and a few dim motes drawn in - like the clouds the spell throws, not a light.
static func _hand_darkness(fx: RFX, col: Color, k: float) -> void:
	var core := _billboard(fx, _orb_mat(col, 1.3, true), 0.2 * k)
	fx.fade_with(core)
	var wi := _particles(fx, 34, 0.9, _smoke_dark_mat(Color(0.06, 0.015, 0.1)), 0.28 * k, false)
	var wm := wi.process_material as ParticleProcessMaterial
	wm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
	wm.emission_sphere_radius = 0.22 * k
	wm.radial_accel_min = -3.0
	wm.radial_accel_max = -2.0
	wm.tangential_accel_min = 2.0
	wm.tangential_accel_max = 3.0
	wm.scale_curve = _curve([0.4, 1.0, 0.3])
	wm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.85), Color(1, 1, 1, 0.0)])
	var mo := _particles(fx, 14, 0.6, _glow_mat("spark", col, 1.4), 0.035 * k, false)
	var mm := mo.process_material as ParticleProcessMaterial
	mm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
	mm.emission_sphere_radius = 0.35 * k
	mm.radial_accel_min = -8.0
	mm.radial_accel_max = -6.0
	var l := _light(fx, col, 0.5, 2.0 * k, 0.0, false)
	fx.fade_light(l)
	var dl := OmniLight3D.new()
	dl.light_negative = true
	dl.light_energy = 0.5
	dl.omni_range = 1.6 * k
	fx.add_child(dl)
	fx.fade_light(dl)


static func _hand_style(fx: RFX, col: Color, k: float, style: Array) -> void:
	var mote: String = style[1]
	var pull: float = style[2]
	var extra: String = style[3]
	var mat: Material = _star_mat(col, 5.0) if mote == "star" else _glow_mat("spark", col.lightened(0.25), 3.0)
	if mote == "ember":
		mat = _glow_mat("spark", col, 3.5)
	var mo := _particles(fx, 30, 0.8, mat, (0.07 if mote == "star" else 0.05) * k, false)
	var pm := mo.process_material as ParticleProcessMaterial
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
	pm.emission_sphere_radius = 0.34 * k
	pm.radial_accel_min = -pull * 1.2
	pm.radial_accel_max = -pull * 0.8
	pm.tangential_accel_min = 2.0
	pm.tangential_accel_max = 3.5
	pm.scale_curve = _curve([0.0, 1.0, 0.6, 0.0])
	if mote == "ember":                                   # (embers rise off the hand rather than fall in)
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.08 * k
		pm.radial_accel_min = 0.0
		pm.radial_accel_max = 0.0
		pm.gravity = Vector3(0, 1.6, 0)
		pm.initial_velocity_min = 0.1
		pm.initial_velocity_max = 0.4
		pm.spread = 60.0
	match extra:
		"flame":
			var fl := _particles(fx, 16, 0.5, _fire_mat(), 0.16 * k, false)
			var fm := fl.process_material as ParticleProcessMaterial
			fm.emission_sphere_radius = 0.05 * k
			fm.gravity = Vector3(0, 1.2, 0)
			fm.scale_curve = _curve([0.4, 1.0, 0.2])
		"frost":
			var fr := _particles(fx, 10, 1.0, _glow_mat("smoke", col, 0.4), 0.2 * k, false)
			var frm := fr.process_material as ParticleProcessMaterial
			frm.emission_sphere_radius = 0.08 * k
			frm.gravity = Vector3(0, -0.4, 0)                # (cold sinks)
			frm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.6), Color(1, 1, 1, 0.0)])
		"swirl", "rune":
			var sw := _particles(fx, 24, 0.7, _glow_mat("spark", col, 2.5), 0.035 * k, false)
			var swm := sw.process_material as ParticleProcessMaterial
			swm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
			swm.emission_ring_axis = Vector3.UP
			swm.emission_ring_radius = 0.2 * k
			swm.emission_ring_inner_radius = 0.18 * k
			swm.emission_ring_height = 0.02
			swm.tangential_accel_min = 6.0
			swm.tangential_accel_max = 8.0
			swm.radial_accel_min = -3.0
			swm.radial_accel_max = -2.0
			swm.gravity = Vector3.ZERO
		"bubble":
			var bb := _particles(fx, 12, 0.9, _ring_mat(), 0.06 * k, false)
			var bm := bb.process_material as ParticleProcessMaterial
			bm.emission_sphere_radius = 0.1 * k
			bm.gravity = Vector3(0, 0.5, 0)
			bm.scale_curve = _curve([0.3, 1.0, 0.0])
		"arc":
			var cr := _particles(fx, 24, 0.15, _glow_mat("spark", Color(0.85, 0.92, 1.0), 4.0), 0.03 * k, false)
			var crm := cr.process_material as ParticleProcessMaterial
			crm.emission_sphere_radius = 0.06 * k
			crm.spread = 180.0
			crm.initial_velocity_min = 2.0
			crm.initial_velocity_max = 4.0
			crm.gravity = Vector3.ZERO


# ---------------------------------------------------------------- the druid heal (silver / rainbow scintillation)
## Real light where the old one painted it: a bright core that swells and lights them, crisp four-point glints (the
## old big "plus" stars, drawn by the shader so they stay sharp), rainbow rings drawn as thin spectra, sparkles of
## every size rising round them out of a pool of light on the ground. Everything fades.
## tier (the client's hib_heal1..5): more glints, more rings, more sparkles, a wider pool - the same heal, greater.
static func _druid_heal(root: Node, target: Node3D, height: float, k: float, tier := 2) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterHeal"
	fx.follow = target
	fx.offset = Vector3.ZERO
	root.add_child(fx)
	fx.global_position = target.global_position
	fx.life = 2.8
	var chest := Vector3(0, SpellFx.aim_point(target).y - target.global_position.y, 0)
	var white := Color(0.92, 1.0, 0.94)
	# the core: a soft white-green orb that swells and dies away, and the light it gives
	var core := _billboard(fx, _orb_mat(white, 3.2, false), 0.75 * k)
	core.position = chest
	core.scale = Vector3.ONE * 0.2
	var ct := core.create_tween()
	ct.tween_property(core, "scale", Vector3.ONE, 0.35).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	ct.tween_property(core, "scale", Vector3.ONE * 0.75, 0.6)
	ct.parallel().tween_method(func(x: float): (core.material_override as ShaderMaterial).set_shader_parameter("fade", x), 1.0, 0.0, 1.2).set_delay(0.3)
	var l := _light(fx, Color(0.8, 1.0, 0.85), 0.0, 6.0 * k, 0.0, false)
	l.position = chest
	var lt := l.create_tween()
	lt.tween_property(l, "light_energy", 4.5, 0.3)
	lt.tween_property(l, "light_energy", 0.0, 1.8).set_ease(Tween.EASE_IN)
	# three big glints, one after another round the head and chest, each turning a little as it flares and fades
	var spots := [Vector3(0.0, 0.05, 0.0), Vector3(-0.32, 0.42, 0.1), Vector3(0.28, -0.25, -0.1), Vector3(0.35, 0.3, 0.2),
			Vector3(-0.25, -0.35, -0.2)]
	for i in clampi(tier + 1, 2, 5):
		var g := _billboard(fx, _star_quad_mat(white, 9.0), 1.7 * k)
		g.position = chest + spots[i] * k
		var gm := g.material_override as ShaderMaterial
		gm.set_shader_parameter("fade", 0.0)
		gm.set_shader_parameter("spin", randf() * 0.4)
		var gt := g.create_tween()
		gt.tween_interval(0.08 + 0.22 * i)
		gt.tween_method(func(x: float): gm.set_shader_parameter("fade", x), 0.0, 1.0, 0.12)
		gt.tween_method(func(x: float): gm.set_shader_parameter("fade", x), 1.0, 0.0, 0.9).set_ease(Tween.EASE_IN)
		gt.parallel().tween_method(func(x: float): gm.set_shader_parameter("spin", x), 0.0, 0.5, 1.0)
	# rainbow rings: thin spectra (red outside, violet in) widening out from the chest, one after the other
	for i in clampi(1 + tier / 2, 1, 3):
		var r := _billboard(fx, _ring_mat(), (2.6 + 0.3 * tier) * k)
		r.position = chest
		var rm := r.material_override as ShaderMaterial
		rm.set_shader_parameter("t", 0.0)
		var rt := r.create_tween()
		rt.tween_interval(0.05 + 0.3 * i)
		rt.tween_method(func(x: float): rm.set_shader_parameter("t", x), 0.0, 1.0, 1.15).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	# sparkles of all sizes rising round them out of the ground, twinkling as they go
	var sp := _particles(fx, 50 + 20 * tier, 1.5, _star_mat(white, 7.0), 0.13 * k, false)
	var pm := sp.process_material as ParticleProcessMaterial
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = 0.55 * k
	pm.emission_ring_inner_radius = 0.1 * k
	pm.emission_ring_height = 0.1
	pm.direction = Vector3.UP
	pm.spread = 12.0
	pm.initial_velocity_min = 0.6
	pm.initial_velocity_max = 1.4
	pm.damping_min = 0.3
	pm.damping_max = 0.6
	pm.scale_min = 0.35
	pm.scale_max = 1.3
	pm.hue_variation_min = -0.08
	pm.hue_variation_max = 0.08
	pm.scale_curve = _curve([0.0, 1.0, 0.8, 0.0])
	pm.angle_min = 0.0
	pm.angle_max = 0.0
	pm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 1.0), Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.0)])
	fx.stop_after(sp, 1.3)
	# a pool of light on the ground under them
	_ground_pool(fx, Color(0.75, 1.0, 0.8), 1.2 * k, 2.4)
	return fx


# ---------------------------------------------------------------- the void bolt
## A core of void with a bright rim, and a tail that streams and ripples back from head to tail as it flies (owner:
## "as if the wind or forward momentum was causing it to wave back from head to tail"), shedding dark wisps and motes.
## SpellFx flies it with its +z toward the target.
static func _void_bolt(tier := 1) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterVoidBolt"
	fx.life = -1.0
	fx.scale = Vector3.ONE * (1.0 + 0.15 * (tier - 1))       # (the bigger spells' bolts carry more)
	var col := Color(0.6, 0.3, 1.0)
	var head := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.17
	sph.height = 0.34
	head.mesh = sph
	head.material_override = _voidcore_mat(col)
	head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fx.add_child(head)
	fx.fade_with(head)
	var halo := _billboard(fx, _orb_mat(col, 2.2, true), 0.8)
	fx.fade_with(halo)
	# the tail: two streaming cones, the inner bright and tight, the outer wide and slow
	for layer in [[1.5, 0.15, 2.6, 1.0], [2.3, 0.26, 1.1, 0.7]]:
		var t := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.height = float(layer[0])
		cyl.top_radius = 0.0
		cyl.bottom_radius = float(layer[1])
		cyl.radial_segments = 20
		cyl.rings = 24
		cyl.cap_top = false
		cyl.cap_bottom = false
		t.mesh = cyl
		t.rotation.x = -PI * 0.5                       # (its +y - the tip - points back along -z)
		t.position = Vector3(0, 0, -float(layer[0]) * 0.5 + 0.05)
		var tm := _flow_mat(col, float(layer[2]), float(layer[3]))
		t.material_override = tm
		t.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fx.add_child(t)
		fx.fade_with(t)
	# shed as it goes: violet motes and dark wisps left hanging in the air behind it
	var mo := _particles(fx, 70, 0.7, _glow_mat("spark", col.lightened(0.35), 3.5), 0.05, false)
	var mm := mo.process_material as ParticleProcessMaterial
	mm.emission_sphere_radius = 0.16
	mm.spread = 180.0
	mm.initial_velocity_min = 0.1
	mm.initial_velocity_max = 0.6
	mm.damping_min = 1.0
	mm.damping_max = 2.0
	mm.scale_curve = _curve([1.0, 0.6, 0.0])
	var wi := _particles(fx, 40, 1.0, _smoke_dark_mat(Color(0.1, 0.02, 0.18)), 0.32, false)
	var wm := wi.process_material as ParticleProcessMaterial
	wm.emission_sphere_radius = 0.1
	wm.scale_curve = _curve([0.4, 1.0, 1.5])
	wm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.7), Color(1, 1, 1, 0.0)])
	var l := _light(fx, col, 2.0 + 0.6 * tier, 5.0 + tier, 0.0, false)
	fx.fade_light(l)
	return fx


# ---------------------------------------------------------------- the void hit: an implosion, five sizes
## Owner: "void light collapsing in on the target, rather than being pushed out like an explosion ... rays of void
## light collapse in and encircle the target"; and the bigger the spell the more of it, "where the highest level one
## almost looks like a black hole". One recipe for the client's five (hib_vexplo1..5_hit), a row of VOID_TIERS each:
## the client's own build-up kept in spirit - a few motes and a small ring at 1; a cloud and a wider ring at 2; the
## blue swirling globe at 3; at 4 the great flat disc across the ground; at 5 all of it with the beam and the ring
## left on the ground - each turned inward, drawn by the engine:
##   rays      streaks of void light pulled in from all round (count, reach)
##   vortex    discs of void light wound in toward the middle, closing (how many, how wide)
##   globe     a sphere of swirling blue bands collapsing on them (3+)
##   disk      a flat disc of void light turning on the ground, its arms spiralling in (4+): the old great white disc
##   hole      the black hole (4+): a black sphere with a bright ring of light round it, the world behind it bent
##             round its edge (gravitational lensing, from the screen)
##   dark      the light round them swallowed (a light of negative brightness: the ground and them darken) (4+)
##   debris    dust and grit torn up from the ground and pulled in (4+)
##   beam      a shaft of void light up from them as it closes (5)
##   wave      the rebound once it's gone: a ring of bent air and light rolling out over the ground (3+) (owner
##             2026-12-07: no ring left on the ground after the master tier)
## Everything comes from the same handful of shaders and particle builders - nothing per tier but the numbers.
const VOID_TIERS := {
	#      pull_s  reach  rays  vortex  globe  disk  hole  dark   debris  beam   wave   life
	1: [0.55, 2.3, 60, 1, false, false, false, 0.0, 0, false, 0.0, 2.0],
	2: [0.65, 2.8, 90, 2, false, false, false, 0.0, 0, false, 0.0, 2.2],
	3: [0.8, 3.4, 130, 2, true, false, false, 0.0, 0, false, 3.0, 2.8],
	4: [1.0, 4.4, 180, 3, true, true, true, 2.5, 60, false, 5.5, 3.4],
	5: [1.25, 5.5, 240, 3, true, true, true, 4.0, 110, true, 7.5, 4.2]}


## The tier in an effect's folder name (hib_vexplo3_hit: 3), 1 if none.
static func _tier(nif: String) -> int:
	var f := _folder(nif)
	var rx := RegEx.create_from_string("(\\d)_(hit|trv|cst)$")
	var m := rx.search(f)
	return clampi(int(m.get_string(1)), 1, 5) if m else 1


static func _void_implode(root: Node, target: Node3D, k: float, tier := 1) -> Node3D:
	var row: Array = VOID_TIERS.get(tier, VOID_TIERS[1])
	var t_in := float(row[0])
	var reach := float(row[1]) * k
	var fx := RFX.new()
	fx.name = "RemasterVoidHit%d" % tier
	root.add_child(fx)
	var chest := SpellFx.aim_point(target)
	fx.global_position = chest
	fx.follow = target
	fx.offset = chest - target.global_position
	fx.life = float(row[11])
	var feet_y := -(chest.y - target.global_position.y)       # (the ground, from the middle)
	var col := Color(0.6, 0.3, 1.0)
	var blue := Color(0.3, 0.45, 1.0)
	var budget := Perf.particle_ratio if Perf else 1.0
	# --- the big bang: the bolt bursts into a cloud of glowing void dust and smoke that flies out, slows, and is
	# drawn back in - straight into the collapse (owner 2026-12-07: "void fog or smoke that exploded out on the bolt's
	# impact ... like the big bang exploding the stardust, and then it forms and collapses in")
	var bang := 0.3 + 0.08 * tier                             # (how long it flies out before the pull begins)
	var back := bang + t_in                                   # (out and back in: home as the core closes)
	var peak := back * 0.5
	var out_r := reach * 0.55
	var v0 := 2.0 * out_r / peak                              # (out to out_r at its peak, home at 'back')
	var flash := _billboard(fx, _orb_mat(Color(0.85, 0.6, 1.0), 6.0 + tier, false), (0.8 + 0.25 * tier) * k)
	var fm := flash.material_override as ShaderMaterial
	flash.create_tween().tween_method(func(x: float): fm.set_shader_parameter("fade", x), 1.0, 0.0, 0.3 + 0.04 * tier)
	var bl := _light(fx, Color(0.8, 0.5, 1.0), 5.0 + tier, 5.0 + reach, 0.0, false)
	bl.create_tween().tween_property(bl, "light_energy", 0.0, bang + 0.2).set_ease(Tween.EASE_OUT)
	var dust := _particles(fx, maxi(16, int((70 + 40 * tier) * budget)), back, _glow_mat("spark", Color(0.85, 0.7, 1.0), 3.2), 0.07 * k, true)
	dust.explosiveness = 0.97
	var dpm := dust.process_material as ParticleProcessMaterial
	dpm.emission_sphere_radius = 0.15 * k
	dpm.spread = 180.0
	dpm.initial_velocity_min = 0.0
	dpm.initial_velocity_max = 0.0
	dpm.radial_velocity_min = v0 * 0.55
	dpm.radial_velocity_max = v0
	dpm.radial_accel_min = -v0 / peak
	dpm.radial_accel_max = -v0 / peak
	dpm.gravity = Vector3.ZERO
	dpm.scale_curve = _curve([0.6, 1.0, 1.0, 0.4])
	dpm.color_ramp = _ramp([Color(1, 1, 1, 1.0), Color(1, 1, 1, 1.0), Color(0.8, 0.7, 1.0, 0.9), Color(0.6, 0.3, 1.0, 0.0)])
	for layer in [[Color(0.75, 0.35, 0.95), false, 1.0], [Color(0.12, 0.03, 0.2), true, 0.75]]:
		# the cloud: glowing violet-pink puffs (as the old one) with darker void smoke through them, out and back
		var mat: Material = _smoke_dark_mat(layer[0]) if layer[1] else _glow_mat("smoke", layer[0], 1.3)
		var cl := _particles(fx, maxi(6, int((10 + 6 * tier) * budget)), back, mat, (0.9 + 0.2 * tier) * k * float(layer[2]), true)
		cl.explosiveness = 0.95
		var cpm := cl.process_material as ParticleProcessMaterial
		cpm.emission_sphere_radius = 0.2 * k
		cpm.spread = 180.0
		cpm.initial_velocity_min = 0.0
		cpm.initial_velocity_max = 0.0
		cpm.radial_velocity_min = v0 * 0.35
		cpm.radial_velocity_max = v0 * 0.65
		cpm.radial_accel_min = -v0 * 0.5 / peak
		cpm.radial_accel_max = -v0 * 0.5 / peak
		cpm.gravity = Vector3.ZERO
		cpm.angular_velocity_min = -40.0
		cpm.angular_velocity_max = 40.0
		cpm.scale_curve = _curve([0.4, 1.0, 1.1, 0.5])
		cpm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.85), Color(1, 1, 1, 0.7), Color(1, 1, 1, 0.0)])
	fx.life += bang
	# --- then it forms and collapses in
	var after := fx.create_tween()
	after.tween_interval(bang)
	after.tween_callback(func():
		if is_instance_valid(fx) and fx.is_inside_tree():
			_void_collapse(fx, root, k, tier, row, t_in, reach, feet_y, col, blue, budget))
	return fx


## The collapse (after the burst): rays, vortex, globe, disc, black hole, flash, rebound - by the tier's row.
static func _void_collapse(fx: RFX, root: Node, k: float, tier: int, row: Array, t_in: float, reach: float, feet_y: float,
		col: Color, blue: Color, budget: float) -> void:
	# --- rays pulled in from all round, streaking as they come
	var rays := _sparks(fx, col, maxi(8, int(int(row[2]) * budget)), t_in * 0.9, true)
	((rays.draw_pass_1 as RibbonTrailMesh).material as ShaderMaterial).set_shader_parameter("energy", 1.5)
	rays.trail_lifetime = 0.22
	rays.explosiveness = 0.35
	var rpm := rays.process_material as ParticleProcessMaterial
	rpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
	rpm.emission_sphere_radius = reach
	rpm.direction = Vector3.ZERO
	rpm.spread = 0.0
	rpm.initial_velocity_min = 0.0
	rpm.initial_velocity_max = 0.0
	rpm.radial_velocity_min = -reach / t_in * 1.1
	rpm.radial_velocity_max = -reach / t_in * 0.8
	rpm.radial_accel_min = -6.0
	rpm.radial_accel_max = -4.0
	rpm.gravity = Vector3.ZERO
	rpm.damping_min = 0.0
	rpm.damping_max = 0.0
	rpm.color_ramp = _ramp([Color(col.lightened(0.2), 0.0), Color(col.lightened(0.1), 1.0), Color(col, 1.0), Color(col.darkened(0.3), 0.0)])
	# --- vortex discs closing round them, each at its own tilt
	var tilts := [[0.0, 0.0, 0.0], [0.4, 1.1, 0.2], [-0.5, 2.2, -0.3]]
	for i in int(row[3]):
		var vx := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(1.9, 1.9) * reach
		q.orientation = PlaneMesh.FACE_Y
		vx.mesh = q
		vx.rotation = Vector3(tilts[i][0], tilts[i][1], tilts[i][2])
		var vm := _vortex_mat(col if i != 2 else blue)
		vx.material_override = vm
		vx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fx.add_child(vx)
		var vt := vx.create_tween()
		vt.tween_method(func(x: float): vm.set_shader_parameter("t", x), 0.0, 1.0, t_in).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		vt.tween_callback(vx.queue_free)
	# --- the light: swells as it's drawn in, then swallowed
	var l := _light(fx, col, 0.3, 4.0 + reach, 0.0, false)
	var lt := l.create_tween()
	lt.tween_property(l, "light_energy", 4.0 + tier * 1.2, t_in).set_ease(Tween.EASE_IN)
	lt.tween_property(l, "light_energy", 0.1, 0.12)
	lt.tween_property(l, "light_energy", 0.0, 1.0)
	if float(row[7]) > 0.0:                                   # ... and at 4+ the world round them darkens as it eats
		var dl := OmniLight3D.new()
		dl.light_color = Color(1, 1, 1)
		dl.light_energy = 0.0
		dl.light_negative = true
		dl.omni_range = reach * 1.6
		dl.shadow_enabled = false
		fx.add_child(dl)
		var dt := dl.create_tween()
		dt.tween_property(dl, "light_energy", float(row[7]), t_in).set_ease(Tween.EASE_IN)
		dt.tween_interval(0.35)
		dt.tween_property(dl, "light_energy", 0.0, 0.9)
		dt.tween_callback(dl.queue_free)
	# --- the swirling blue globe collapsing on them (3+: the old blue swirl)
	if bool(row[4]):
		var gl := MeshInstance3D.new()
		var gs := SphereMesh.new()
		gs.radius = 1.0
		gs.height = 2.0
		gl.mesh = gs
		var gm := _globe_mat(blue)
		gl.material_override = gm
		gl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gl.scale = Vector3.ONE * reach * 0.3
		fx.add_child(gl)
		var gt := gl.create_tween()
		gt.tween_property(gl, "scale", Vector3.ONE * 0.05, t_in).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
		gt.parallel().tween_method(func(x: float): gm.set_shader_parameter("fade", x), 0.0, 0.6, t_in * 0.3)
		gt.tween_callback(gl.queue_free)
	# --- the disc on the ground, turning, its arms drawn in (4+: the old great flat disc)
	if bool(row[5]):
		var dk := MeshInstance3D.new()
		var dq := QuadMesh.new()
		dq.size = Vector2(2.6, 2.6) * reach
		dq.orientation = PlaneMesh.FACE_Y
		dk.mesh = dq
		dk.position = Vector3(0, feet_y + 0.06, 0)
		var dm := _disk_mat(col)
		dk.material_override = dm
		dk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fx.add_child(dk)
		_conform(dk)
		var dkt := dk.create_tween()
		dkt.tween_method(func(x: float): dm.set_shader_parameter("t", x), 0.0, 1.0, t_in + 0.25)
		dkt.tween_method(func(x: float): dm.set_shader_parameter("fade", x), 1.0, 0.0, 0.5)
		dkt.tween_callback(dk.queue_free)
	# --- dust and grit torn up off the ground and pulled in (4+)
	if int(row[8]) > 0:
		var db := _particles(fx, maxi(6, int(int(row[8]) * budget)), t_in, _smoke_dark_mat(Color(0.16, 0.12, 0.14)), 0.12 * k, true)
		db.explosiveness = 0.5
		var dbm := db.process_material as ParticleProcessMaterial
		dbm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		dbm.emission_ring_axis = Vector3.UP
		dbm.emission_ring_radius = reach * 0.8
		dbm.emission_ring_inner_radius = reach * 0.2
		dbm.emission_ring_height = 0.05
		dbm.emission_shape_offset = Vector3(0, feet_y, 0)
		dbm.radial_velocity_min = -reach / t_in * 0.9
		dbm.radial_velocity_max = -reach / t_in * 0.6
		dbm.direction = Vector3.UP
		dbm.spread = 15.0
		dbm.initial_velocity_min = 1.0
		dbm.initial_velocity_max = 2.5
		dbm.gravity = Vector3.ZERO
		dbm.scale_min = 0.4
		dbm.scale_max = 1.2
		dbm.scale_curve = _curve([1.0, 0.8, 0.0])
	# --- the core: dark with a bright rim, gathering, then shrinking to nothing - at 4+ the black hole itself
	var core_r := 0.3 * k * (1.0 + 0.25 * (tier - 1))
	var core := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = core_r
	sph.height = core_r * 2.0
	core.mesh = sph
	core.material_override = _voidcore_mat(col)
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	core.scale = Vector3.ONE * 0.05
	fx.add_child(core)
	var cot := core.create_tween()
	cot.tween_property(core, "scale", Vector3.ONE, t_in * 0.8).set_ease(Tween.EASE_OUT)
	cot.tween_property(core, "scale", Vector3.ONE * 0.6, t_in * 0.2)
	cot.tween_property(core, "scale", Vector3.ONE * 0.01, 0.22).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_BACK)
	cot.tween_callback(func(): core.visible = false)
	if bool(row[6]):
		var hole := _billboard(fx, _hole_mat(col), core_r * 9.0)
		var hm := hole.material_override as ShaderMaterial
		hm.set_shader_parameter("rs", 0.0)
		var ht := hole.create_tween()
		ht.tween_method(func(x: float): hm.set_shader_parameter("rs", x), 0.0, 0.17, t_in * 0.8).set_ease(Tween.EASE_OUT)
		ht.tween_interval(t_in * 0.2)
		ht.tween_method(func(x: float): hm.set_shader_parameter("rs", x), 0.17, 0.0, 0.25).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_BACK)
		ht.tween_callback(hole.queue_free)
	# --- it closes: a flash at the very middle
	var pop := _billboard(fx, _orb_mat(col.lightened(0.5), 8.0 + tier * 2.0, false), (0.4 + 0.15 * tier) * k)
	pop.visible = false
	var popm := pop.material_override as ShaderMaterial
	var popt := pop.create_tween()
	popt.tween_interval(t_in + 0.18)
	popt.tween_callback(func(): pop.visible = true)
	popt.tween_method(func(x: float): popm.set_shader_parameter("fade", x), 1.0, 0.0, 0.35 + 0.05 * tier)
	# --- the beam (5): a shaft of void light up out of them as it closes
	if bool(row[9]):
		var bt := fx.create_tween()
		bt.tween_interval(t_in + 0.12)
		bt.tween_callback(func():
			if is_instance_valid(fx) and fx.is_inside_tree():
				var top := fx.global_position + Vector3(0, 14.0, 0)
				var bot := fx.global_position + Vector3(0, feet_y, 0)
				_beam(root, bot, top, col.lightened(0.2), 0.7))
	# --- the rebound (3+): bent air and light rolling out over the ground; (5) a ring left burned on it
	if float(row[10]) > 0.0:
		var wv := MeshInstance3D.new()
		var wq := QuadMesh.new()
		wq.size = Vector2(2.0, 2.0) * float(row[10]) * k
		wq.orientation = PlaneMesh.FACE_Y
		wv.mesh = wq
		wv.position = Vector3(0, feet_y + 0.08, 0)
		var wm := _wave_mat(col)
		wv.material_override = wm
		wv.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wv.visible = false
		fx.add_child(wv)
		_conform(wv)
		_wave_wall(fx, col, 0.3 * k, float(row[10]) * 0.9 * k, 0.7 * k, 0.8 + 0.1 * tier, t_in + 0.15)
		var wt := wv.create_tween()
		wt.tween_interval(t_in + 0.15)
		wt.tween_callback(func(): wv.visible = true)
		wt.tween_method(func(x: float): wm.set_shader_parameter("t", x), 0.0, 1.0, 0.7 + 0.1 * tier).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		wt.tween_callback(wv.queue_free)
		var sh := _billboard(fx, _shock_mat(col), float(row[10]) * 0.8 * k)
		sh.visible = false
		var shm := sh.material_override as ShaderMaterial
		var sht := sh.create_tween()
		sht.tween_interval(t_in + 0.15)
		sht.tween_callback(func(): sh.visible = true)
		sht.tween_method(func(x: float): shm.set_shader_parameter("t", x), 0.0, 1.0, 0.55).set_ease(Tween.EASE_OUT)
		sht.tween_callback(sh.queue_free)
	# --- what's left: motes and wisps drifting off, fading
	var drift := _particles(fx, maxi(6, int((20 + 12 * tier) * budget)), 1.3, _glow_mat("spark", col.lightened(0.3), 2.2), 0.05 * k, true)
	var dfm := drift.process_material as ParticleProcessMaterial
	dfm.emission_sphere_radius = 0.1
	dfm.spread = 180.0
	dfm.initial_velocity_min = 0.2
	dfm.initial_velocity_max = 0.5 + 0.2 * tier
	dfm.damping_min = 0.6
	dfm.damping_max = 1.0
	dfm.scale_curve = _curve([1.0, 0.7, 0.0])
	_delay_emit(drift, t_in + 0.2)
	var wisp := _particles(fx, 10 + 4 * tier, 1.4, _smoke_dark_mat(Color(0.1, 0.02, 0.18)), (0.4 + 0.1 * tier) * k, true)
	var wpm := wisp.process_material as ParticleProcessMaterial
	wpm.emission_sphere_radius = 0.12
	wpm.spread = 180.0
	wpm.initial_velocity_min = 0.2
	wpm.initial_velocity_max = 0.4 + 0.1 * tier
	wpm.scale_curve = _curve([0.3, 1.0, 1.4])
	wpm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.6), Color(1, 1, 1, 0.0)])
	_delay_emit(wisp, t_in + 0.2)


static func _globe_mat(col: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("globe")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("noise", _texture("noise"))
	m.set_shader_parameter("fade", 0.0)
	return m


static func _disk_mat(col: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("disk")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("noise", _texture("noise"))
	return m


static func _hole_mat(col: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("hole")
	m.set_shader_parameter("tint", col)
	return m


static func _wave_mat(col: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("wave")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("noise", _texture("noise"))
	return m


static func _shock_mat(col: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("shock")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("t", 0.0)
	return m


## A thin bright ring (the mark left on the ground), white on transparent.
static func _ring_tex() -> Texture2D:
	if _tex.has("ring_mark"):
		return _tex["ring_mark"]
	var n := 256
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var u := (x + 0.5) / n * 2.0 - 1.0
			var v := (y + 0.5) / n * 2.0 - 1.0
			var r := sqrt(u * u + v * v)
			var a := exp(-pow((r - 0.8) / 0.035, 2.0)) + 0.35 * exp(-pow((r - 0.8) / 0.12, 2.0))
			a = clampf(a, 0.0, 1.0)
			img.set_pixel(x, y, Color(a, a, a, a))
	img.generate_mipmaps()
	_tex["ring_mark"] = ImageTexture.create_from_image(img)
	return _tex["ring_mark"]


# ---------------------------------------------------------------- the ruby shield (and the other gems)
## The client's own gem, polished: its cut faces kept sharp (each facet flat), deep colour in it, the sky and the
## world's light caught on its faces and a bright rim where it turns away - instead of a flat dark texture.
## Its colour is the effect's own (the average of its environment map: ruby red, cobalt blue ...).
static func _polish_gem(fx: Node3D) -> void:
	for n in fx.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var m := mi.get_surface_override_material(i) as ShaderMaterial
			var shared := m == null
			if shared:
				m = mi.mesh.surface_get_material(i) as ShaderMaterial
			if m == null or not m.has_meta("spec"):
				continue
			var spec: Dictionary = m.get_meta("spec")
			var slots: Dictionary = spec.get("slots", {})
			if not slots.has("env") or String(spec.get("alpha", "")) != "blend":
				continue
			if m.get_meta("gem", false):
				continue
			if shared:
				m = m.duplicate() as ShaderMaterial
				mi.set_surface_override_material(i, m)
			# (the same material: the effect's own fade - NifScene sets its opacity - keeps working)
			m.shader = _shader("gem_polish")
			m.set_shader_parameter("gem_col", _avg_color(m.get_shader_parameter("env_tex") as Texture2D))
			m.set_meta("gem", true)


static func _avg_color(t: Texture2D) -> Color:
	if t == null:
		return Color(1.0, 0.1, 0.1)
	var key := "avg_%d" % t.get_instance_id()
	if _tex.has(key):
		return _tex[key]
	var img := t.get_image()
	var c := Color(1.0, 0.1, 0.1)
	if img and not img.is_empty():
		if img.is_compressed():
			img.decompress()
		img.resize(4, 4, Image.INTERPOLATE_BILINEAR)
		var s := Color(0, 0, 0)
		for y in 4:
			for x in 4:
				s += img.get_pixel(x, y)
		s = s / 16.0
		var m := maxf(s.r, maxf(s.g, s.b))
		c = Color(s.r / m, s.g / m, s.b / m) if m > 0.01 else c
	_tex[key] = c
	return c


# ---------------------------------------------------------------- the made effect: follows, fades, frees itself
class RFX extends Node3D:
	var follow: Node3D = null
	var offset := Vector3.ZERO
	var life := -1.0                       # seconds until it fades by itself (-1: held until finished)
	var own_holder: Node = null            # a bone holder made for it (freed with it)
	var _fades: Array = []                 # meshes faded out when it finishes
	var _lights: Array = []
	var _stops: Array = []                 # [particles, after seconds]
	var _t := 0.0
	var _done := false

	func fade_with(n: Node3D) -> void:
		_fades.append(n)

	func fade_light(l: OmniLight3D) -> void:
		_lights.append(l)

	func stop_after(p: GPUParticles3D, secs: float) -> void:
		_stops.append([p, secs])

	func _process(dt: float) -> void:
		_t += dt
		for s in _stops:
			if s[1] >= 0.0 and _t >= float(s[1]) and is_instance_valid(s[0]):
				(s[0] as GPUParticles3D).emitting = false
				s[1] = -1.0
		if follow and is_instance_valid(follow) and follow.is_inside_tree():
			global_position = follow.global_position + offset
		if life > 0.0 and _t >= life and not _done:
			remaster_finish()

	## Let go (SpellFx.release / drop): stop making anything, fade what's shown, and go once it's all faded.
	func remaster_finish() -> void:
		if _done:
			return
		_done = true
		if not is_inside_tree():
			_free()
			return
		var longest := 0.25
		for c in find_children("*", "GPUParticles3D", true, false):
			(c as GPUParticles3D).emitting = false
			longest = maxf(longest, minf((c as GPUParticles3D).lifetime, 1.6))
		for n in _fades:
			if is_instance_valid(n):
				var mat := (n as GeometryInstance3D).material_override as ShaderMaterial
				if mat:
					n.create_tween().tween_method(func(x: float): mat.set_shader_parameter("fade", x), 1.0, 0.0, 0.18)
				else:
					n.create_tween().tween_property(n, "scale", Vector3.ONE * 0.01, 0.3)
		for l in _lights:
			if is_instance_valid(l):
				l.create_tween().tween_property(l, "light_energy", 0.0, 0.35)
		get_tree().create_timer(longest).timeout.connect(_free)

	func _free() -> void:
		if is_instance_valid(own_holder):
			own_holder.queue_free()
		queue_free()


# ---------------------------------------------------------------- building blocks (new)
## A pool of light on the ground under a follower (local: it moves with them), fading.
static func _ground_pool(parent: Node3D, col: Color, r: float, secs: float) -> Decal:
	var d := Decal.new()
	d.size = Vector3(r * 2.0, 0.4, r * 2.0)              # (shallow: it lights the ground, not their boots)
	d.upper_fade = 0.6
	d.lower_fade = 0.35
	d.texture_albedo = _texture("soft_rgb")
	d.texture_emission = _texture("soft_rgb")
	d.emission_energy = 0.0
	d.albedo_mix = 0.0
	d.modulate = col
	parent.add_child(d)
	d.position = Vector3(0, -0.16, 0)
	var tw := d.create_tween()
	tw.tween_property(d, "emission_energy", 2.2, 0.3)
	tw.tween_interval(maxf(0.1, secs - 1.3))
	tw.tween_property(d, "emission_energy", 0.0, 1.0)
	return d

## A camera-facing quad with a material of ours (the shader faces it).
static func _billboard(parent: Node3D, mat: Material, size: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	mi.mesh = q
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = size
	parent.add_child(mi)
	return mi


static func _orb_mat(col: Color, energy: float, dark: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("orb")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("dark", 1.0 if dark else 0.0)
	return m


static func _star_mat(col: Color, energy: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("star")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("energy", energy)
	return m


static func _star_quad_mat(col: Color, energy: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("star_quad")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("energy", energy)
	return m


static func _ring_mat() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("ring")
	return m


static func _vortex_mat(col: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("vortex")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("noise", _texture("noise"))
	return m


static func _pull_mat(col: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("pull")
	m.set_shader_parameter("tint", col)
	return m


static func _voidcore_mat(col: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("voidcore")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("noise", _texture("noise"))
	return m


static func _flow_mat(col: Color, energy: float, speed: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("flow")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("speed", speed)
	m.set_shader_parameter("noise", _texture("noise"))
	return m


# ================================================================ the families (2026-12-07, overnight)
## Every family: one recipe and a row of numbers per tier (the client's own 1..5 in the folder name), its colours the
## client's. Owner 2026-12-07: "Be faithful to DAoC's 'vibe' and original spell effects ... If there are ways you can
## enhance the fantasy of that spell whilst keeping its DAoC feeling of being kind of bombastic, then do so."
const MORE_RECIPES := {
	# drains: the life torn out of them as a mist that streams back to the caster and is drunk in
	"alb_hrtbane_hit": "lifetap", "alb_bldbane_hit": "lifetap", "alb_flshbane_hit": "lifetap",
	# fire: the wizard / theurgist bolts' hits and the direct fire damage
	"alb_fexplo1_hit": "fire_burst", "alb_fexplo2_hit": "fire_burst", "alb_fexplo3_hit": "fire_burst",
	"alb_fexplo4_hit": "fire_burst", "alb_fexplo5_hit": "fire_burst",
	"alb_ddfire1_hit": "fire_burst", "alb_ddfire2_hit": "fire_burst", "alb_ddfire3_hit": "fire_burst",
	"alb_ddfire4_hit": "fire_burst", "alb_ddfire5_hit": "fire_burst",
	# light: the eldritch / mentalist sun and mana blasts, and the rays that carry them
	
	
	"hib_mbeam1_cst": "sun_ray", "hib_mbeam2_cst": "sun_ray", "hib_mbeam3_cst": "sun_ray", "hib_mbeam4_cst": "sun_ray",
	"hib_mbeam5_cst": "sun_ray"}
const MORE_BOLTS := {"alb_fire1_trv": "fire", "alb_fire2_trv": "fire", "alb_fire3_trv": "fire", "alb_fire4_trv": "fire",
		"alb_fire5_trv": "fire", "alb_fire6_trv": "fire", "fire1_dmgpulse": "fire",
		"mid_dark1_trv": "orb", "mid_dark2_trv": "orb", "mid_dark3_trv": "orb", "mid_dark4_trv": "orb", "mid_dark5_trv": "orb",
		"ball_redwaves1_trv": "orb", "ball_redwaves2_trv": "orb", "ball_redwaves3_trv": "orb",
		"ball_greenwaves1_trv": "orb", "ball_greenwaves2_trv": "orb", "ball_greenwaves3_trv": "orb",
		"shock_bullet1_trv": "orb", "shock_bullet2_trv": "orb", "shock_bullet3_trv": "orb", "coldball_travel": "orb"}
## The families' colours (the client's own, from its pictures and colour keys).
const FAMILY_COLORS := {"alb_hrtbane_hit": Color(0.95, 0.08, 0.14), "alb_bldbane_hit": Color(0.85, 0.05, 0.08),
		"alb_flshbane_hit": Color(0.45, 0.9, 0.12), "hitsplash_leech_green": Color(0.35, 0.95, 0.25),
		"hitsplash_leech_yellow": Color(1.0, 0.8, 0.25), "lifetap_skull1_hit": Color(0.85, 0.1, 0.12),
		"lifetap_fireface1": Color(1.0, 0.45, 0.12)}


static func _run(rec: String, c: Dictionary) -> Node3D:
	match rec:
		"lifetap":
			return _lifetap(c.root, c.on, c.k, FAMILY_COLORS.get(c.folder, Color(0.9, 0.1, 0.15)))
		"fire_burst":
			return _fire_burst(c.root, c.on, c.k, c.tier, String(c.folder).begins_with("alb_dd"))
		"sun_burst":
			return _sun_burst(c.root, c.on, c.k, c.tier)
		"sun_ray":
			return _sun_ray(c.root, c.on, c.target, c.tier, float(c.skip), String(c.folder))
	return _run2(rec, c)


static func _bolt(rec: String, bolt_tier: int, hit_tier: int, folder: String) -> Node3D:
	match rec:
		"fire":
			return _fire_bolt(bolt_tier, hit_tier)
		"orb":
			return _orb_bolt(folder, maxi(bolt_tier, hit_tier))
	return null


## A made effect at a character's chest, following them, fading itself out after `life`.
static func _at_chest(root: Node, who: Node3D, life: float, name: String) -> RFX:
	var fx := RFX.new()
	fx.name = name
	root.add_child(fx)
	var chest := SpellFx.aim_point(who)
	fx.global_position = chest
	fx.follow = who
	fx.offset = chest - who.global_position
	fx.life = life
	return fx


# ---------------------------------------------------------------- the drains (lifetap)
## Owner 2026-12-07: "a red mist coming with the stolen life motes and fading out like smoke as the energy travels to
## the caster. Once the light motes got to the caster, imagine them kind of circling and getting absorbed into the
## caster for the heal." The client drew a red cloud over the target's head; here the cloud is torn out of the target
## and streams back to the caster with the motes, thinning to smoke as it goes; the motes speed up as they near and
## wind into the caster, who glows as they're drunk in. With no caster known: the mist and motes rise and fade.
static func _lifetap(root: Node, target: Node3D, k: float, col: Color) -> Node3D:
	var fx := _at_chest(root, target, 3.2, "RemasterLifetap")
	var caster := caster_of(target)
	if caster == target:
		caster = null
	var from := fx.global_position
	var to: Vector3 = SpellFx.aim_point(caster) if caster else from + Vector3(0, 2.5, 0)
	var dist := maxf(from.distance_to(to), 0.5)
	var travel := clampf(dist / 9.0, 0.35, 1.2)                # (seconds for the life to reach them)
	var dir := (to - from).normalized()
	# torn out: a burst of the mist out of their chest, and a red flash on them
	var flash := _billboard(fx, _orb_mat(col, 5.0, false), 0.9 * k)
	var fm := flash.material_override as ShaderMaterial
	flash.create_tween().tween_method(func(x: float): fm.set_shader_parameter("fade", x), 1.0, 0.0, 0.4)
	var tl := _light(fx, col, 3.0, 2.4 * k, 1.0, false)        # (short: it lights them, not a pool on the ground)
	var burst := _particles(fx, 14, 0.9, _glow_mat("smoke", col, 0.9), 0.6 * k, true)
	var bm := burst.process_material as ParticleProcessMaterial
	bm.emission_sphere_radius = 0.25 * k
	bm.spread = 180.0
	bm.initial_velocity_min = 0.6
	bm.initial_velocity_max = 1.4
	bm.damping_min = 2.0
	bm.damping_max = 3.0
	bm.scale_curve = _curve([0.4, 1.0, 1.2])
	bm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.8), Color(1, 1, 1, 0.0)])
	# the stream: the life carried off in streaks - each a mote with its mist, flying a curve to the caster, slow out of
	# them and ever faster as it nears; the mist they drag thins to smoke behind them
	var stream := Node3D.new()
	root.add_child(stream)
	stream.global_position = from
	var carriers := 4 + int(round(power * 12.0))            # (owner 2026-12-07: more life drawn by the greater drains)
	for i in carriers:
		var cr := Node3D.new()
		stream.add_child(cr)
		cr.global_position = from
		var side := dir.cross(Vector3.UP).normalized()
		if side.length() < 0.1:
			side = Vector3.RIGHT
		var bow := side * randf_range(-1.0, 1.0) * dist * 0.18 + Vector3.UP * randf_range(-0.2, 0.6) * dist * 0.12
		var ctrl := from.lerp(to, 0.35) + bow
		var dot := _billboard(cr, _orb_mat(col.lightened(0.25), 4.0, false), 0.22 * k)
		var trail := _particles(cr, 70, 0.6, _glow_mat("spark", col.lightened(0.2), 3.0), 0.07 * k, false)
		var tm := trail.process_material as ParticleProcessMaterial
		tm.emission_sphere_radius = 0.04
		tm.scale_curve = _curve([1.0, 0.4, 0.0])
		var mst := _particles(cr, 16, 0.9, _glow_mat("smoke", col.darkened(0.25), 0.6), 0.45 * k, false)
		var msm := mst.process_material as ParticleProcessMaterial
		msm.emission_sphere_radius = 0.1 * k
		msm.scale_curve = _curve([0.6, 1.0, 1.4])
		msm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.6), Color(0.5, 0.5, 0.5, 0.0)])
		cr.visible = false
		trail.emitting = false
		mst.emitting = false
		var ct := cr.create_tween()
		ct.tween_interval(0.12 + i * 0.07)
		ct.tween_callback(func():
			cr.visible = true
			trail.emitting = true
			mst.emitting = true)
		ct.tween_method(func(x: float):
			var aim := to
			if caster and is_instance_valid(caster):
				aim = SpellFx.aim_point(caster)
			var q0 := from.lerp(ctrl, x)
			var q1 := ctrl.lerp(aim, x)
			cr.global_position = q0.lerp(q1, x), 0.0, 1.0, travel).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		ct.tween_callback(func():
			dot.visible = false
			trail.emitting = false
			mst.emitting = false)
	var st := stream.create_tween()
	st.tween_interval(travel + 0.12 + carriers * 0.07 + 1.0)
	st.tween_callback(stream.queue_free)
	# the caster drinks it in: motes winding round them and into them, a glow and light swelling as it lands
	if caster:
		var drink := RFX.new()
		drink.name = "RemasterLifetapDrink"
		root.add_child(drink)
		var cc := SpellFx.aim_point(caster)
		drink.global_position = cc
		drink.follow = caster
		drink.offset = cc - caster.global_position
		drink.life = travel + 1.8
		var kc := clampf(SpellFx.fx_size(caster), 0.4, 2.5)
		var swirl := _particles(drink, 60, 0.7, _glow_mat("spark", col.lightened(0.3), 3.5), 0.07 * kc, false)
		swirl.emitting = false
		var sm := swirl.process_material as ParticleProcessMaterial
		sm.angle_min = 0.0
		sm.angle_max = 0.0
		sm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		sm.emission_ring_axis = Vector3.UP
		sm.emission_ring_radius = 0.75 * kc
		sm.emission_ring_inner_radius = 0.55 * kc
		sm.emission_ring_height = 1.0 * kc
		sm.tangential_accel_min = 8.0
		sm.tangential_accel_max = 10.0
		sm.radial_accel_min = -6.0
		sm.radial_accel_max = -4.0
		sm.gravity = Vector3.ZERO
		sm.scale_curve = _curve([0.5, 1.0, 0.0])
		var glow := _billboard(drink, _orb_mat(col.lightened(0.2), 3.0, false), 1.4 * kc)
		var gm := glow.material_override as ShaderMaterial
		gm.set_shader_parameter("fade", 0.0)
		var cl := _light(drink, col, 0.0, 5.0 * kc, 0.0, false)
		var t := drink.create_tween()
		t.tween_interval(travel * 0.85 + 0.12)
		t.tween_callback(func(): swirl.emitting = true)
		t.tween_method(func(x: float): gm.set_shader_parameter("fade", x), 0.0, 1.0, 0.35)
		t.parallel().tween_property(cl, "light_energy", 4.0, 0.35)
		t.tween_interval(carriers * 0.07 + 0.2)
		t.tween_callback(func(): swirl.emitting = false)
		t.tween_method(func(x: float): gm.set_shader_parameter("fade", x), 1.0, 0.0, 0.7)
		t.parallel().tween_property(cl, "light_energy", 0.0, 0.7)
	return fx


# ---------------------------------------------------------------- fire: bolts
## The wizard / theurgist fire bolt: a white-hot core in a ball of flame that streams back off it in the wind of its
## flight (a tail that ripples head to tail, flames shed behind it), embers falling from it, a little smoke, a light
## that flickers on the ground. The big ones (the client's 4 and 5: lava) carry a rock of glowing crust.
static func _fire_bolt(bolt_tier: int, hit_tier: int) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterFireBolt"
	fx.life = -1.0
	var big := maxi(bolt_tier, hit_tier)
	fx.scale = Vector3.ONE * (1.0 + 0.12 * (big - 1))
	var col := Color(1.0, 0.45, 0.1)
	var core := _billboard(fx, _orb_mat(Color(1.0, 0.7, 0.35), 4.0, false), 0.7)
	fx.fade_with(core)
	if bolt_tier >= 4:                                           # (lava: a rock in the flames)
		var rock := MeshInstance3D.new()
		var rs := SphereMesh.new()
		rs.radius = 0.2
		rs.height = 0.4
		rs.radial_segments = 7
		rs.rings = 4
		rock.mesh = rs
		rock.material_override = _lava_mat()
		fx.add_child(rock)
		fx.fade_with(rock)
		rock.create_tween().set_loops().tween_property(rock, "rotation", Vector3(TAU, TAU * 0.6, 0), 1.2).as_relative()
	for layer in [[1.1, 0.16, 2.4, 1.3], [1.8, 0.28, 1.0, 0.9]]:
		var t := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.height = float(layer[0])
		cyl.top_radius = 0.0
		cyl.bottom_radius = float(layer[1])
		cyl.radial_segments = 18
		cyl.rings = 20
		cyl.cap_top = false
		cyl.cap_bottom = false
		t.mesh = cyl
		t.rotation.x = -PI * 0.5
		t.position = Vector3(0, 0, -float(layer[0]) * 0.5 + 0.05)
		var tm := _flow_mat(col, float(layer[2]), float(layer[3]))
		tm.set_shader_parameter("len", float(layer[0]))
		t.material_override = tm
		t.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fx.add_child(t)
		fx.fade_with(t)
	var flames := _particles(fx, 150, 0.35, _fire_mat(), 0.42, false)
	var fpm := flames.process_material as ParticleProcessMaterial
	fpm.emission_sphere_radius = 0.08
	fpm.gravity = Vector3(0, 1.2, 0)
	fpm.scale_curve = _curve([1.0, 0.7, 0.2])
	var emb := _sparks(fx, Color(1.0, 0.55, 0.15), 50, 0.9, false)
	var em := emb.process_material as ParticleProcessMaterial
	em.initial_velocity_min = 0.2
	em.initial_velocity_max = 1.2
	em.gravity = Vector3(0, -4.0, 0)
	var sm := _smoke(fx, 16, 1.2, Color(0.22, 0.2, 0.19), 0.3, false)
	(sm.process_material as ParticleProcessMaterial).gravity = Vector3(0, 0.6, 0)
	var l := _light(fx, Color(1.0, 0.5, 0.15), 2.5 + 0.5 * big, 6.0 + big, 0.0, true)
	fx.fade_light(l)
	return fx


# ---------------------------------------------------------------- fire: the hit
## The client's fire hits grow from a puff and embers (1) to a fireball (3) to a cascade of blasts (5). Here: a
## white-hot flash, a fireball of rolling flame that burns out to smoke, embers flung out that fall, bounce and
## glow out on the ground, smoke climbing after it, the ground scorched; from 3 a ring of bent air and a wave of
## fire across the ground; from 4 more blasts going off round them and flames left burning; at 5 a pillar of fire.
## The lights flicker like fire. Direct fire damage (the client's dd hits, no bolt) bursts out of them the same way.
const FIRE_TIERS := {
	#     ball   puffs embers smoke  wave  scorch blasts pillar  linger  light  life
	1: [0.55, 14, 30, 10, 0.0, 1.0, 0, false, 0.0, 6.0, 2.6],
	2: [0.8, 20, 45, 14, 0.0, 1.4, 0, false, 0.0, 8.0, 3.0],
	3: [1.15, 28, 70, 20, 3.0, 1.9, 0, false, 1.6, 10.0, 3.6],
	4: [1.5, 34, 90, 26, 4.5, 2.4, 2, false, 2.4, 12.0, 4.2],
	5: [1.9, 42, 120, 34, 6.0, 3.0, 3, true, 3.2, 14.0, 5.0]}


static func _fire_burst(root: Node, target: Node3D, k: float, tier: int, direct: bool) -> Node3D:
	var row: Array = FIRE_TIERS.get(tier, FIRE_TIERS[1])
	var fx := _at_chest(root, target, float(row[10]), "RemasterFire%d" % tier)
	var feet := target.global_position
	var feet_y := feet.y - fx.global_position.y
	var budget := Perf.particle_ratio if Perf else 1.0
	_fireball(fx, k * float(row[0]), int(int(row[1]) * budget), int(int(row[2]) * budget), int(int(row[3]) * budget), feet_y, float(row[9]))
	Extras._scorch(feet, Color(1.0, 0.45, 0.12), float(row[5]) * k, true, root)
	if float(row[4]) > 0.0:
		var wv := MeshInstance3D.new()
		var wq := QuadMesh.new()
		wq.size = Vector2(2.0, 2.0) * float(row[4]) * k
		wq.orientation = PlaneMesh.FACE_Y
		wv.mesh = wq
		wv.position = Vector3(0, feet_y + 0.08, 0)
		var wm := _wave_mat(Color(1.0, 0.45, 0.1))
		wv.material_override = wm
		wv.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fx.add_child(wv)
		_conform(wv)
		_wave_wall(fx, Color(1.0, 0.45, 0.12), 0.3 * k, float(row[4]) * 0.9 * k, 0.6 * k, 0.8)
		var wt := wv.create_tween()
		wt.tween_method(func(x: float): wm.set_shader_parameter("t", x), 0.0, 1.0, 0.8).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		wt.tween_callback(wv.queue_free)
		var sh := _billboard(fx, _shock_mat(Color(1.0, 0.6, 0.25)), float(row[4]) * 0.7 * k)
		var shm := sh.material_override as ShaderMaterial
		var sht := sh.create_tween()
		sht.tween_method(func(x: float): shm.set_shader_parameter("t", x), 0.0, 1.0, 0.5).set_ease(Tween.EASE_OUT)
		sht.tween_callback(sh.queue_free)
	# more blasts going off round them (4+), one after another
	for i in int(row[6]):
		var bt := fx.create_tween()
		bt.tween_interval(0.18 + 0.2 * i)
		bt.tween_callback(func():
			if is_instance_valid(fx) and fx.is_inside_tree():
				var a := randf() * TAU
				var sub := Node3D.new()
				fx.add_child(sub)
				sub.position = Vector3(cos(a), randf_range(-0.6, 0.2), sin(a)) * 1.3 * k
				_fireball(sub, k * float(row[0]) * 0.55, int(12 * budget), int(20 * budget), int(6 * budget), feet_y - sub.position.y, float(row[9]) * 0.5))
	# flames left licking the ground round them (3+)
	if float(row[8]) > 0.0:
		var lf := _particles(fx, int(22 * budget) + 4, 0.8, _fire_mat(), 0.7 * k, false)
		var lpm := lf.process_material as ParticleProcessMaterial
		lpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		lpm.emission_ring_axis = Vector3.UP
		lpm.emission_ring_radius = 1.0 * k * float(row[0])
		lpm.emission_ring_inner_radius = 0.2 * k
		lpm.emission_ring_height = 0.05
		lpm.emission_shape_offset = Vector3(0, feet_y + 0.1, 0)
		lpm.gravity = Vector3(0, 1.6, 0)
		lpm.scale_curve = _curve([0.4, 1.0, 0.3])
		_delay_emit(lf, 0.25)
		fx.stop_after(lf, float(row[8]))
		var fl := _light(fx, Color(1.0, 0.5, 0.15), 3.0, 4.0 + 2.0 * k, 0.0, true)
		fl.position = Vector3(0, feet_y + 0.4, 0)
		var ft := fl.create_tween()
		ft.tween_interval(float(row[8]) * 0.7)
		ft.tween_property(fl.get_child(0), "base", 0.0, float(row[8]) * 0.5)
	# the pillar of fire (5): flames roaring up out of the ground through them
	if bool(row[7]):
		var pl := _particles(fx, int(70 * budget) + 10, 0.9, _fire_mat(), 0.9 * k, false)
		var ppm := pl.process_material as ParticleProcessMaterial
		ppm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		ppm.emission_ring_axis = Vector3.UP
		ppm.emission_ring_radius = 0.6 * k
		ppm.emission_ring_inner_radius = 0.0
		ppm.emission_ring_height = 0.1
		ppm.emission_shape_offset = Vector3(0, feet_y, 0)
		ppm.direction = Vector3.UP
		ppm.spread = 6.0
		ppm.initial_velocity_min = 7.0
		ppm.initial_velocity_max = 10.0
		ppm.damping_min = 2.0
		ppm.damping_max = 3.0
		ppm.scale_curve = _curve([0.6, 1.0, 1.3])
		fx.stop_after(pl, 0.6)
	return fx


## One fireball: flash, rolling flame burning out, embers, smoke after.
static func _fireball(parent: Node3D, r: float, puffs: int, embers: int, smokes: int, feet_y: float, light_e: float) -> void:
	var flash := _billboard(parent, _orb_mat(Color(1.0, 0.75, 0.4), 7.0, false), r * 2.2)
	var fm := flash.material_override as ShaderMaterial
	flash.create_tween().tween_method(func(x: float): fm.set_shader_parameter("fade", x), 1.0, 0.0, 0.3)
	var ball := _particles(parent, maxi(4, puffs), 0.8, _fire_mat(), r * 1.5, true)
	var bpm := ball.process_material as ParticleProcessMaterial
	bpm.emission_sphere_radius = r * 0.3
	bpm.initial_velocity_min = r * 2.0
	bpm.initial_velocity_max = r * 4.5
	bpm.spread = 180.0
	bpm.damping_min = 4.0
	bpm.damping_max = 6.0
	bpm.gravity = Vector3(0, 1.4, 0)
	bpm.scale_curve = _curve([0.4, 1.0, 1.25])
	var smoke := _smoke(parent, maxi(3, smokes), 2.8, Color(0.18, 0.16, 0.15), r * 1.8, true)
	var spm := smoke.process_material as ParticleProcessMaterial
	spm.emission_sphere_radius = r * 0.5
	spm.initial_velocity_min = 0.3
	spm.initial_velocity_max = 1.0
	spm.gravity = Vector3(0, 0.9, 0)
	_delay_emit(smoke, 0.15)
	var emb := _sparks(parent, Color(1.0, 0.55, 0.15), maxi(6, embers), 2.2, true)
	var epm := emb.process_material as ParticleProcessMaterial
	epm.initial_velocity_min = 2.5 * r + 1.0
	epm.initial_velocity_max = 5.0 * r + 2.5
	epm.spread = 80.0
	epm.direction = Vector3(0, 1, 0)
	epm.gravity = Vector3(0, -9.8, 0)
	_collide(emb, parent, parent.global_position + Vector3(0, feet_y, 0))
	var l := _light(parent, Color(1.0, 0.45, 0.12), light_e, 6.0 + 4.0 * r, 1.4, true)
	l.position = Vector3.ZERO


static func _lava_mat() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("lava")
	m.set_shader_parameter("noise", _texture("noise"))
	return m


# ---------------------------------------------------------------- light: the sun / mana blasts and their rays
## The client's mana blasts: pink-violet puffs, white-gold heat and a ring, bigger at each step. Here: a white-gold
## flash that lights everything round, rays of light thrown out, the puffs glowing and rolling out and fading, a thin
## bright ring flung out flat, motes of light drifting down; from 3 the ring of bent air, from 4 a second ring and a
## column of light, 5 all of it larger.
const SUN_TIERS := {
	#   flash  rays  puffs  ring   wave  column  motes  life
	1: [0.7, 6, 8, 1.6, 0.0, false, 24, 2.2],
	2: [0.9, 8, 12, 2.0, 0.0, false, 34, 2.4],
	3: [1.1, 10, 16, 2.6, 2.4, false, 46, 2.8],
	4: [1.35, 12, 20, 3.2, 3.2, true, 60, 3.2],
	5: [1.6, 14, 26, 4.0, 4.0, true, 80, 3.6]}


## Audit 2026-12-07: the client's burst is a big soft lavender-pink bloom that a moment later collapses into a smaller
## peach-white glow - the remaster had turned it into a white star with a flat ring. Faithful again: the lavender bloom
## (a beat later, when the client's own lands), half the glints and tinted, the peach after-glow, no flat ring.
static func _sun_burst(root: Node, target: Node3D, k: float, tier: int) -> Node3D:
	var row: Array = SUN_TIERS.get(tier, SUN_TIERS[1])
	var fx := _at_chest(root, target, float(row[7]) + 0.3, "RemasterSun%d" % tier)
	var t := fx.create_tween()
	t.tween_interval(0.3)
	t.tween_callback(func():
		if is_instance_valid(target) and target.is_inside_tree():
			_sun_burst_body(root, fx, target, k, tier, row))
	return fx


static func _sun_burst_body(root: Node, fx: Node3D, target: Node3D, k: float, tier: int, row: Array) -> void:
	var feet_y := target.global_position.y - fx.global_position.y
	var gold := Color(1.0, 0.88, 0.6)
	var lav := Color(0.92, 0.72, 1.0)
	var rose := Color(0.95, 0.55, 0.95)
	var peach := Color(1.0, 0.78, 0.62)
	var budget := Perf.particle_ratio if Perf else 1.0
	var flash := _billboard(fx, _orb_mat(lav, 2.4, false), float(row[0]) * 2.8 * k)
	var fm := flash.material_override as ShaderMaterial
	var ft := flash.create_tween()
	ft.tween_method(func(x: float): fm.set_shader_parameter("fade", x), 0.3, 1.0, 0.08)
	ft.tween_method(func(x: float): fm.set_shader_parameter("fade", x), 1.0, 0.0, 0.5)
	# the peach-white after-glow the bloom collapses into
	var glow := _billboard(fx, _orb_mat(peach, 3.0, false), float(row[0]) * 1.5 * k)
	var gm0 := glow.material_override as ShaderMaterial
	gm0.set_shader_parameter("fade", 0.0)
	var gt0 := glow.create_tween()
	gt0.tween_interval(0.25)
	gt0.tween_method(func(x: float): gm0.set_shader_parameter("fade", x), 0.0, 1.0, 0.1)
	gt0.tween_method(func(x: float): gm0.set_shader_parameter("fade", x), 1.0, 0.0, 0.9).set_ease(Tween.EASE_IN)
	var l := _light(fx, Color(1.0, 0.8, 0.9), 4.0 + 1.0 * tier, 6.0 + 2.0 * tier, 1.2, false)
	# rays of light: a few long glints thrown out from the middle, turning as they fade
	for i in 1 + tier / 2:
		var g := _billboard(fx, _star_quad_mat(lav.lerp(gold, 0.4), 1.6), float(row[0]) * 2.0 * k)
		var gm := g.material_override as ShaderMaterial
		gm.set_shader_parameter("spin", randf() * TAU)
		gm.set_shader_parameter("fade", 0.0)
		g.position = Vector3(randf_range(-0.3, 0.3), randf_range(-0.3, 0.3), randf_range(-0.3, 0.3)) * k
		var gt := g.create_tween()
		gt.tween_interval(0.04 * i)
		gt.tween_method(func(x: float): gm.set_shader_parameter("fade", x), 0.0, 1.0, 0.08)
		gt.tween_method(func(x: float): gm.set_shader_parameter("fade", x), 1.0, 0.0, 0.6).set_ease(Tween.EASE_IN)
	# the client's glowing puffs, rolling out and thinning
	var puffs := _particles(fx, maxi(4, int(int(row[2]) * budget)), 1.4, _glow_mat("smoke", rose, 1.6), 0.9 * k * float(row[0]), true)
	var pm := puffs.process_material as ParticleProcessMaterial
	pm.emission_sphere_radius = 0.3 * k
	pm.spread = 180.0
	pm.initial_velocity_min = 0.8 * float(row[0])
	pm.initial_velocity_max = 2.0 * float(row[0])
	pm.damping_min = 2.0
	pm.damping_max = 3.0
	pm.scale_curve = _curve([0.4, 1.0, 1.3])
	pm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.8), Color(1, 1, 1, 0.0)])
	if float(row[4]) > 0.0:
		var sh := _billboard(fx, _shock_mat(lav), float(row[4]) * k)
		var shm := sh.material_override as ShaderMaterial
		var sht := sh.create_tween()
		sht.tween_method(func(x: float): shm.set_shader_parameter("t", x), 0.0, 1.0, 0.5).set_ease(Tween.EASE_OUT)
		sht.tween_callback(sh.queue_free)
	if bool(row[5]):
		var top := fx.global_position + Vector3(0, 12.0, 0)
		var bot := fx.global_position + Vector3(0, feet_y, 0)
		_beam(root, bot, top, gold, 0.6)
	# motes of light drifting down after it
	var mo := _particles(fx, maxi(6, int(int(row[6]) * budget * 0.6)), 1.8, _star_mat(peach, 3.0), 0.06 * k, true)
	var mm := mo.process_material as ParticleProcessMaterial
	mm.angle_min = 0.0
	mm.angle_max = 0.0
	mm.emission_sphere_radius = 0.4 * k
	mm.spread = 180.0
	mm.initial_velocity_min = 0.5
	mm.initial_velocity_max = 1.5 * float(row[0])
	mm.damping_min = 1.5
	mm.damping_max = 2.5
	mm.gravity = Vector3(0, -0.6, 0)
	mm.scale_curve = _curve([0.3, 1.0, 0.0])


## The ray (the client's mbeam cast effects): when the hands come forward, a beam of light from them to the target -
## the hit lands as it reaches (SpellFx.land waits the same lead). skip > 0: the client's own effect would have
## started partway in (a ray spell): the beam goes after RAY_LEAD, else at the effect's release.
## Where a ray leaves the caster: between the hands, a little out in front of them toward the target (audit 2026-12-07:
## at the hands' own bones the ball sat inside or behind the body from the side).
static func _ray_origin(caster: Node3D, target: Node3D) -> Vector3:
	var p := SpellFx.launch_point(caster)
	if target and is_instance_valid(target):
		var d := target.global_position - caster.global_position
		d.y = 0.0
		if d.length() > 0.1:
			p += d.normalized() * 0.4 * clampf(SpellFx.fx_size(caster), 0.6, 2.0)
	return p


## The ray's colour (the client's per spell: the lesser rays cold cyan-white light, Sun Ray itself golden fire).
const RAY_COLORS := {"hib_mbeam1_cst": Color(0.75, 0.92, 1.0), "hib_mbeam2_cst": Color(0.78, 0.92, 1.0),
		"hib_mbeam3_cst": Color(1.0, 0.62, 0.22), "hib_mbeam4_cst": Color(1.0, 0.7, 0.3), "hib_mbeam5_cst": Color(1.0, 0.75, 0.35)}


static func _sun_ray(root: Node, caster: Node3D, target: Node3D, tier: int, skip: float, folder := "") -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterRay%d" % tier
	root.add_child(fx)
	fx.global_position = _ray_origin(caster, target)
	fx.life = 2.0
	if target == null or not is_instance_valid(target):
		return fx
	var delay := SpellFx.RAY_LEAD if skip > 0.0 else 0.9
	var gold: Color = RAY_COLORS.get(folder, Color(1.0, 0.9, 0.65))
	# the hands gather light for the moment before: a ball of it swelling between them
	var hand := _billboard(fx, _orb_mat(Color(0.75, 0.88, 1.0), 4.0, false), 0.65)
	var hm := hand.material_override as ShaderMaterial
	hm.set_shader_parameter("fade", 0.0)
	var ht := hand.create_tween()
	ht.tween_method(func(x: float): hm.set_shader_parameter("fade", x), 0.0, 1.0, maxf(delay, 0.05))
	ht.tween_method(func(x: float): hm.set_shader_parameter("fade", x), 1.0, 0.0, 0.5)
	var t := fx.create_tween()
	t.tween_interval(delay)
	t.tween_callback(func():
		if is_instance_valid(caster) and is_instance_valid(target) and caster.is_inside_tree() and target.is_inside_tree():
			_beam(root, _ray_origin(caster, target), SpellFx.aim_point(target), gold, 0.45 + 0.05 * tier)
			_beam_bulb(root, _ray_origin(caster, target), SpellFx.aim_point(target), gold, 0.45 + 0.05 * tier, tier))
	return fx


## Owner 2026-12-07: the ray "looks good as it travels, but the point where it originates from at the hands is just a
## flat, cut off line. There should be like a bulb or something that narrows down into the ray". A ball of light
## blazing between the hands, a cone of light narrowing out of it into the beam, flaring and pulsing while it pours.
static func _beam_bulb(root: Node, from: Vector3, to: Vector3, col: Color, secs: float, tier: int) -> void:
	var dir := to - from
	if dir.length() < 0.1:
		return
	var n := Node3D.new()
	root.add_child(n)
	n.global_position = from
	n.look_at(to, Vector3.UP if absf(dir.normalized().y) < 0.95 else Vector3.RIGHT)
	var big := 1.0 + 0.12 * (tier - 1)
	var core := _billboard(n, _orb_mat(Color(1.0, 0.97, 0.88), 5.0, false), 0.42 * big)
	var halo := _billboard(n, _glow_mat("soft", col, 2.2), 0.95 * big)
	for b in [core, halo]:
		b.create_tween().set_loops(0).tween_method(func(x: float):
			if is_instance_valid(b):
				b.scale = Vector3.ONE * (1.0 + 0.12 * sin(x * 23.0) + 0.06 * sin(x * 37.0)), 0.0, 30.0, 30.0)
	# the cone: wide at the ball, narrowing into the beam's own width a little way out
	var cone_len := 0.9 * big
	for layer in [[0.24, 0.05, 2.2], [0.4, 0.2, 0.6]]:
		var mi := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = float(layer[1]) * big                 # (+y: toward the target once turned)
		cyl.bottom_radius = float(layer[0]) * big
		cyl.height = cone_len
		cyl.radial_segments = 20
		cyl.cap_top = false
		cyl.cap_bottom = false
		mi.mesh = cyl
		mi.rotation.x = -PI * 0.5
		mi.position = Vector3(0, 0, -cone_len * 0.5)
		var m := ShaderMaterial.new()
		m.shader = _shader("beam")
		m.set_shader_parameter("tint", col)
		m.set_shader_parameter("energy", float(layer[2]))
		m.set_shader_parameter("noise", _texture("noise"))
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.add_child(mi)
		var tw := mi.create_tween()
		tw.tween_method(func(x: float): m.set_shader_parameter("fade", x), 0.0, 1.0, 0.06)
		tw.tween_interval(secs * 0.5)
		tw.tween_method(func(x: float): m.set_shader_parameter("fade", x), 1.0, 0.0, secs * 0.5)
	var sp := _particles(n, 40, 0.35, _glow_mat("spark", col, 3.5), 0.05, false)
	var spm := sp.process_material as ParticleProcessMaterial
	spm.emission_sphere_radius = 0.2 * big
	spm.spread = 180.0
	spm.initial_velocity_min = 0.6
	spm.initial_velocity_max = 1.6
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = 2.5                                  # (4 / 4.5 m washed the ground under the caster)
	l.omni_range = 3.5
	n.add_child(l)
	for b in [core, halo]:
		b.create_tween().tween_property(b, "transparency", 1.0, secs * 0.5).set_delay(secs * 0.6)
	l.create_tween().tween_property(l, "light_energy", 0.0, secs).set_delay(secs * 0.3)
	n.get_tree().create_timer(secs * 1.2).timeout.connect(func():
		if is_instance_valid(sp):
			sp.emitting = false)
	n.get_tree().create_timer(secs + 1.2).timeout.connect(n.queue_free)


# ================================================================ heals carried to their target (the lifetap, reversed)
## Owner 2026-12-07: "when you cast a heal, the sparkles from your hands could travel to your target, like the opposite
## of a life tap ... I like the idea of seeing spells travel to the target with interesting arcs". A heal cast on
## someone else: a burst of its sparkles leaves the healer's hands and flies to them in bowed arcs - each a bright mote
## with a twinkling trail, quick out of the hands and settling into them - and the heal blooms on them as it arrives.
## On themselves (or with no healer known) it blooms at once, as it always did.
const MORE_RECIPES_9 := {"hib_oakleaves_hit": "energy_tree", "heal": "druid_heal"}   # ("heal": the druid's first heals)
const HEAL_STREAMS := {"heal_helix": Color(0.6, 0.75, 1.0), "druid_heal": Color(0.85, 1.0, 0.88)}


## The heal recipe `rec` on `target`, carried there from the healer first when there is one: what SpellFx holds.
static func _carried(rec: String, root: Node, target: Node3D, build: Callable) -> Node3D:
	var caster := caster_of(target)
	if carrying or caster == null or caster == target or not caster.is_inside_tree():
		return build.call()                              # (carrying: SpellFx.land has already brought it from the hands)
	var travel := _heal_stream(root, caster, target, HEAL_STREAMS[rec], power)
	var hold := RFX.new()
	hold.name = "RemasterHealCarried"
	root.add_child(hold)
	hold.global_position = target.global_position
	hold.life = travel + 0.2
	hold.create_tween().tween_interval(travel).finished.connect(func():
		if is_instance_valid(target) and target.is_inside_tree():
			build.call())
	return hold


## The motes flown from the healer's hands to the target: the seconds until the first of them lands.
static func _heal_stream(root: Node, caster: Node3D, target: Node3D, col: Color, pw := 0.5) -> float:
	var from := SpellFx.launch_point(caster)
	var to := SpellFx.aim_point(target)
	var dist := maxf(from.distance_to(to), 0.5)
	var travel := clampf(dist / 12.0, 0.3, 0.8)
	var dir := (to - from).normalized()
	var side := dir.cross(Vector3.UP).normalized()
	if side.length() < 0.1:
		side = Vector3.RIGHT
	var stream := Node3D.new()
	root.add_child(stream)
	stream.global_position = from
	# the release: a flash of it at the hands
	var flash := _billboard(stream, _orb_mat(col, 4.0, false), 0.55)
	var fm := flash.material_override as ShaderMaterial
	flash.create_tween().tween_method(func(x: float): fm.set_shader_parameter("fade", x), 1.0, 0.0, 0.35)
	var n := 3 + int(round(pw * 9.0))                      # (3 for the least heal, 12 for the greatest)
	for i in n:
		var cr := Node3D.new()
		stream.add_child(cr)
		cr.global_position = from
		# each arc its own: bowed out to one side or the other, some looping high
		var bow := side * (randf_range(0.3, 1.0) * (1.0 if i % 2 == 0 else -1.0)) * dist * 0.3 \
				+ Vector3.UP * randf_range(0.2, 1.0) * dist * 0.35
		var ctrl := from.lerp(to, randf_range(0.3, 0.55)) + bow
		var dot := _billboard(cr, _star_mat(col.lightened(0.3), 6.0), 0.13 + 0.06 * pw)
		var trail := _particles(cr, int(25 + 30 * pw), 0.45, _star_mat(col, 4.0), 0.05 + 0.02 * pw, false)
		var tm := trail.process_material as ParticleProcessMaterial
		tm.emission_sphere_radius = 0.03
		tm.scale_curve = _curve([1.0, 0.5, 0.0])
		var haze := _particles(cr, 14, 0.5, _glow_mat("soft", col, 1.2), 0.22, false)
		(haze.process_material as ParticleProcessMaterial).scale_curve = _curve([1.0, 0.6, 0.0])
		cr.visible = false
		trail.emitting = false
		haze.emitting = false
		var ct := cr.create_tween()
		ct.tween_interval(0.04 * i)
		ct.tween_callback(func():
			cr.visible = true
			trail.emitting = true
			haze.emitting = true)
		ct.tween_method(func(x: float):
			var aim := to
			if is_instance_valid(target) and target.is_inside_tree():
				aim = SpellFx.aim_point(target)
			var q0 := from.lerp(ctrl, x)
			var q1 := ctrl.lerp(aim, x)
			cr.global_position = q0.lerp(q1, x), 0.0, 1.0, travel).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_SINE)
		ct.tween_callback(func():
			dot.visible = false
			trail.emitting = false
			haze.emitting = false)
	var l := _light(stream, col, 2.0, 3.5, travel + 0.3, false)
	l.create_tween().tween_property(l, "global_position", to, travel)
	stream.create_tween().tween_interval(travel + 0.04 * n + 0.8).finished.connect(stream.queue_free)
	return travel


# ---------------------------------------------------------------- the druid's heal, as the client drew it
## Owner 2026-12-07 ("the low level small druid heal is like a single mote of light that just pulses above the target
## with a bit of sparkles at their feet, instead of any interesting, if subtle movement around the target"; earlier:
## "I like the rainbow rings!"). The client's: chains of coloured sparkles whirling round the body in loops at all
## angles - gold, orange, rose, blue - with white glints flashing among them. Here the same, as light: comets of
## sparkle looping round the chest at their own tilts, each leaving a trail of round motes that cools from white-gold
## through orange and rose to blue as it trails off, a glint flashing at each, the light on them warm and soft.
static func _druid_heal2(root: Node, target: Node3D, k: float, tier := 2, pw := -1.0) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterDruidHeal%d" % tier
	fx.follow = target
	root.add_child(fx)
	fx.global_position = target.global_position
	var life := 2.0 + 0.2 * tier
	fx.life = life + 0.8
	var chest := Vector3(0, SpellFx.aim_point(target).y - target.global_position.y, 0)
	var comets := clampi(2 + tier, 3, 6) if pw < 0.0 else clampi(2 + int(round(pw * 4.0)), 2, 6)
	var hues := [Color(1.0, 0.42, 0.15), Color(1.0, 0.3, 0.6), Color(0.35, 0.45, 1.0), Color(1.0, 0.8, 0.15),
			Color(0.35, 0.9, 0.45), Color(0.7, 0.35, 1.0)]
	for i in comets:
		var hc: Color = hues[(i + randi() % 2) % hues.size()]
		var ramp := _ramp([Color(hc.r, hc.g, hc.b, 0.0), hc, hc, Color(hc.r * 0.8, hc.g * 0.7, hc.b, 0.0)])
		# (tilted on its own axis first, then spun round that axis: loops at all angles round the body)
		var tilt := Node3D.new()
		tilt.position = chest + Vector3(0, randf_range(-0.25, 0.25) * k, 0)
		tilt.rotation = Vector3(randf_range(-1.2, 1.2), TAU * i / comets + randf_range(-0.4, 0.4), randf_range(-1.0, 1.0))
		fx.add_child(tilt)
		var pivot := Node3D.new()
		tilt.add_child(pivot)
		var arm := Node3D.new()
		arm.position = Vector3(randf_range(0.42, 0.6) * k, 0, 0)
		pivot.add_child(arm)
		var dots := _particles(arm, 50, 0.6, _glow_mat("soft", Color.WHITE, 1.05), 0.13 * k, false)
		var dm := dots.process_material as ParticleProcessMaterial
		dm.emission_sphere_radius = 0.015
		dm.color_ramp = ramp
		dm.scale_curve = _curve([1.0, 0.85, 0.4])
		dm.hue_variation_min = -0.04
		dm.hue_variation_max = 0.04
		var gl := _particles(arm, 8, 0.4, _star_mat(Color(1.0, 0.95, 0.8), 6.0), 0.09 * k, false)
		(gl.process_material as ParticleProcessMaterial).scale_curve = _curve([0.0, 1.0, 0.0])
		var head := _billboard(arm, _star_mat(hc.lightened(0.5), 6.0), 0.2 * k)
		var hm := head.material_override as ShaderMaterial
		# each loops round once or twice, quick at first and easing, then the trail runs out
		var turns := randf_range(1.3, 2.0) * (1.0 if i % 2 == 0 else -1.0)
		var tw := pivot.create_tween()
		tw.tween_interval(0.07 * i)
		tw.tween_property(pivot, "rotation:y", pivot.rotation.y + TAU * turns, life * 0.8).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_SINE)
		var dt := dots.create_tween()
		dots.emitting = false
		gl.emitting = false
		head.visible = false
		dt.tween_interval(0.07 * i)
		dt.tween_callback(func():
			dots.emitting = true
			gl.emitting = true
			head.visible = true)
		dt.tween_interval(life * 0.75)
		dt.tween_callback(func():
			dots.emitting = false
			gl.emitting = false)
		dt.tween_method(func(x: float): hm.set_shader_parameter("fade", x), 1.0, 0.0, 0.3)
	# white glints flashing among them, a few at a time, and a soft warm light
	for i in clampi(tier, 2, 4):
		var g := _billboard(fx, _star_quad_mat(Color(1.0, 0.98, 0.9), 7.0), 0.8 * k)
		g.position = chest + Vector3(randf_range(-0.35, 0.35), randf_range(-0.35, 0.45), randf_range(-0.2, 0.2)) * k
		var gm := g.material_override as ShaderMaterial
		gm.set_shader_parameter("fade", 0.0)
		var gt := g.create_tween()
		gt.tween_interval(0.2 + 0.35 * i)
		gt.tween_method(func(x: float): gm.set_shader_parameter("fade", x), 0.0, 1.0, 0.1)
		gt.tween_method(func(x: float): gm.set_shader_parameter("fade", x), 1.0, 0.0, 0.6).set_ease(Tween.EASE_IN)
	var l := _light(fx, Color(1.0, 0.8, 0.6), 0.0, 4.5 * k, 0.0, false)
	l.position = chest
	var lt := l.create_tween()
	lt.tween_property(l, "light_energy", 2.2, 0.3)
	lt.tween_interval(life * 0.5)
	lt.tween_property(l, "light_energy", 0.0, life * 0.5)
	return fx


# ---------------------------------------------------------------- Strength of the Oak: a tree of light
## Owner 2026-12-07: "Strength of the Oak was originally a tree of energy that grew from the ground, the new one is a big
## downgrade ... things that will be hard to beat on a redesign would be things like the strength tree, but you can make
## a version of it that beats it." The client's: golden sparkle trails racing out over the ground as roots, climbing
## round them as a trunk and arching out overhead as branches, then raining down. Here: the same tree drawn by comets
## of gold light - roots creeping out over the ground and following it, the trunk twisting up round them in strands
## with pale sap-light streaming up among them, the boughs arching out and dipping, a crown of light hanging a moment
## and then its leaves of light drifting down round them; warm light rising with it.
static func _energy_tree(root: Node, target: Node3D, k: float) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterEnergyTree"
	fx.follow = target
	root.add_child(fx)
	fx.global_position = target.global_position
	fx.life = 4.8
	var h := clampf((SpellFx.aim_point(target).y - target.global_position.y) / 0.62, 0.8, 4.0)
	var gold := Color(1.0, 0.82, 0.42)
	var pale := Color(1.0, 0.97, 0.85)
	var base := target.global_position
	# roots: creeping out over the ground, following it
	for i in 7:
		var a := TAU * i / 7.0 + randf_range(-0.25, 0.25)
		var pts := PackedVector3Array()
		var r := randf_range(1.0, 1.6) * k
		for j in 6:
			var t := j / 5.0
			var ang := a + sin(t * 3.0 + i) * 0.25
			var p := Vector3(cos(ang), 0, sin(ang)) * (0.12 + r * t)
			p.y = _ground_at(base.x + p.x, base.z + p.z, base.y) - base.y + 0.04
			pts.append(p)
		_tendril(fx, pts, 0.0 + 0.03 * i, 0.4, gold, 80, 2.0, 0.08 * k, true)
	# the trunk: strands twisting up round them
	var tops := []
	for i in 6:
		var a0 := TAU * i / 6.0
		var pts := PackedVector3Array()
		var rr := randf_range(0.22, 0.32) * k
		for j in 9:
			var t := j / 8.0
			var a := a0 + t * PI * 0.9
			var rad := rr * (1.25 - 0.45 * sin(t * PI))            # (waisted, flaring at root and crown)
			pts.append(Vector3(cos(a) * rad, t * h * 1.12, sin(a) * rad))
		tops.append(pts[pts.size() - 1])
		_tendril(fx, pts, 0.25 + 0.04 * i, 0.65, gold, 150, 2.2, 0.085 * k, true)
	# sap-light streaming up the middle
	var sap := _particles(fx, 50, 0.9, _glow_mat("soft", pale, 1.6), 0.28 * k, false)
	var spm := sap.process_material as ParticleProcessMaterial
	spm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	spm.emission_ring_axis = Vector3.UP
	spm.emission_ring_radius = 0.22 * k
	spm.emission_ring_inner_radius = 0.05 * k
	spm.emission_ring_height = 0.1
	spm.gravity = Vector3(0, 2.4 * h / 1.8, 0)
	spm.scale_curve = _curve([0.4, 1.0, 0.2])
	sap.local_coords = true
	sap.emitting = false
	fx.create_tween().tween_interval(0.3).finished.connect(func(): sap.emitting = true)
	fx.stop_after(sap, 1.6)
	# the boughs: out from the crown, arching up and dipping at the ends, two from each strand
	for i in tops.size():
		var top: Vector3 = tops[i]
		for b in 2:
			var a := atan2(top.z, top.x) + (b - 0.5) * 0.9 + randf_range(-0.2, 0.2)
			var reach := randf_range(0.85, 1.25) * k
			var pts := PackedVector3Array()
			for j in 9:                                       # (up first, then out: a goblet crown, the tips drooping)
				var t := j / 8.0
				var out := Vector3(cos(a), 0, sin(a)) * reach * pow(t, 1.3)
				pts.append(top + out + Vector3(0, h * 0.8 * (2.0 * t - 1.25 * t * t), 0))
			_tendril(fx, pts, 0.85 + 0.05 * i + 0.08 * b, 0.6, gold, 110, 2.0, 0.08 * k, true)
	# the crown hanging a moment, then its leaves of light drifting down round them
	var leaves := _particles(fx, 90, 2.2, _star_mat(gold.lightened(0.2), 5.0), 0.09 * k, false)
	var lpm := leaves.process_material as ParticleProcessMaterial
	lpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	lpm.emission_box_extents = Vector3(1.3 * k, 0.25 * h, 1.3 * k)
	lpm.emission_shape_offset = Vector3(0, h * 1.5, 0)
	lpm.gravity = Vector3(0, -0.55, 0)
	lpm.initial_velocity_min = 0.0
	lpm.initial_velocity_max = 0.15
	lpm.spread = 180.0
	lpm.angular_velocity_min = -90.0
	lpm.angular_velocity_max = 90.0
	lpm.scale_curve = _curve([0.0, 1.0, 0.7, 0.0])
	leaves.local_coords = true
	leaves.emitting = false
	fx.create_tween().tween_interval(1.4).finished.connect(func(): leaves.emitting = true)
	fx.stop_after(leaves, 2.6)
	# the warm light rising with the tree
	var l := _light(fx, gold, 0.0, 5.0 * k, 0.0, false)
	l.position = Vector3(0, 0.3, 0)
	var lt := l.create_tween()
	lt.tween_property(l, "light_energy", 2.6, 0.4)
	lt.parallel().tween_property(l, "position:y", h * 1.2, 1.2)
	lt.tween_interval(1.0)
	lt.tween_property(l, "light_energy", 0.0, 1.4)
	return fx


## A comet of light flown along a path (points in the effect's frame), leaving a trail of sparkles that hangs and fades:
## starting after delay, taking dur.
static func _tendril(fx: RFX, pts: PackedVector3Array, delay: float, dur: float, col: Color, amount: int, life: float,
		size: float, dots := false) -> void:
	var c := Node3D.new()
	c.position = pts[0]
	fx.add_child(c)
	var tr := _particles(c, amount, life, _glow_mat("soft", col, 3.0) if dots else _star_mat(col, 6.0), size * (1.6 if dots else 1.0), false)
	if dots:                                                   # (round coloured motes, with glints among them)
		var gl := _particles(c, amount / 4, life * 0.7, _star_mat(col.lightened(0.3), 6.0), size, false)
		var gpm := gl.process_material as ParticleProcessMaterial
		gpm.emission_sphere_radius = 0.03
		gpm.scale_curve = _curve([1.0, 0.7, 0.0])
		gl.emitting = false
		c.create_tween().tween_interval(delay).finished.connect(func(): gl.emitting = true)
		c.create_tween().tween_interval(delay + dur).finished.connect(func(): gl.emitting = false)
	var pm := tr.process_material as ParticleProcessMaterial
	pm.emission_sphere_radius = 0.02
	pm.initial_velocity_min = 0.0
	pm.initial_velocity_max = 0.05
	pm.gravity = Vector3(0, -0.12, 0)
	pm.scale_curve = _curve([1.0, 0.9, 0.6, 0.0])
	pm.color_ramp = _ramp([Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.0)])
	tr.emitting = false
	var head := _billboard(c, _orb_mat(col.lightened(0.4), 4.0, false), size * 3.0)
	head.visible = false
	var tw := c.create_tween()
	tw.tween_interval(delay)
	tw.tween_callback(func():
		tr.emitting = true
		head.visible = true)
	tw.tween_method(func(x: float):
		var f := x * (pts.size() - 1)
		var i := mini(int(f), pts.size() - 2)
		c.position = pts[i].lerp(pts[i + 1], f - i), 0.0, 1.0, dur).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func():
		tr.emitting = false
		head.visible = false)



# ---------------------------------------------------------------- the Albion heal: a sparkle ribbon spiralling down
## The client's (Shift Health and its kin): a chain of white-blue sparkles winding down round them from over the head to
## the feet. Here the same: strands of sparkle - round blue-white motes with white glints - spiralling down round the
## body from above the head, a soft blue light going down with them and a glow left at the feet; the higher heals
## wind more strands, wider, with a halo of light at the chest as they pass.
static func _heal_spiral(root: Node, target: Node3D, k: float, tier: int, pw := -1.0) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterHealSpiral%d" % tier
	fx.follow = target
	root.add_child(fx)
	fx.global_position = target.global_position
	fx.life = 3.4
	var h := clampf((SpellFx.aim_point(target).y - target.global_position.y) / 0.62, 0.8, 4.0)
	var col := Color(0.72, 0.85, 1.0)
	var strands := (2 if tier < 3 else 3) if pw < 0.0 else (1 if pw < 0.3 else (2 if pw < 0.7 else 3))
	var dur := 1.7
	for i in strands:
		var a0 := TAU * i / strands
		var pts := PackedVector3Array()
		var turns := 2.2
		for j in 25:
			var t := j / 24.0
			var a := a0 + t * TAU * turns
			var rad := (0.42 + 0.04 * tier) * k * (0.85 + 0.25 * sin(t * PI))
			pts.append(Vector3(cos(a) * rad, h * (1.15 - 1.1 * t), sin(a) * rad))
		_tendril(fx, pts, 0.08 * i, dur, col, 170, 1.0, 0.09 * k, true)
	var l := _light(fx, col, 0.0, 4.0 * k, 0.0, false)
	l.position = Vector3(0, h * 1.1, 0)
	var lt := l.create_tween()
	lt.tween_property(l, "light_energy", 2.2, 0.2)
	lt.parallel().tween_property(l, "position:y", 0.3, dur)
	lt.tween_property(l, "light_energy", 0.0, 0.8)
	if tier >= 2:                                               # (the higher heals: a soft halo at the chest as they pass)
		var halo := _billboard(fx, _glow_mat("soft", col, 1.6), 1.6 * k)
		halo.position = Vector3(0, h * 0.62, 0)
		halo.transparency = 1.0
		var ht := halo.create_tween()
		ht.tween_interval(dur * 0.45)
		ht.tween_property(halo, "transparency", 0.3, 0.25)
		ht.tween_property(halo, "transparency", 1.0, 0.7)
	return fx


# ================================================================ the hands' release, the void wave, the smoke pentagram
## Owner 2026-12-07 (after the audit): "the on cast effects from the hands kind of disappear as the spell is cast, so when
## the caster waves their hands towards their target, there's no magic effect on them ... while not lashing all the way
## to their target, to lash from their hands slightly, so it looks like that effect that is leaving their hands is what's
## affecting the target"; the Midgard caster wave again "copy the motion and wave pattern, but make it look more like void
## energy ... some distortion or gloom fog"; the sorcerer's pentagram "your own hand at the smoky effect that the original
## has. Like a geometric looking smoky effect that ripples out a bit."


# ---------------------------------------------------------------- the release: the hands' glow lashes out
## SpellFx.fire, a spell with no bolt and no ray: the gathered glow stays on the hands through the release motion and,
## as they reach out, flicks off them toward the target - a short whip of light from each hand, curling out and in, that
## breaks into motes still drifting on toward them. On yourself it's drawn into your chest instead.
static func lash_out(handles: Array, caster: Node3D, target: Node3D, pw := 0.5) -> void:
	var col := Color(0.8, 0.88, 1.0)
	for h in handles:
		if h is Node and is_instance_valid(h):
			col = (h as Node).get_meta("hand_col") if (h as Node).has_meta("hand_col") else FxLight.color_of(h)
			break
	if is_instance_valid(caster) and caster.is_inside_tree():
		await SpellFx.hands_out(caster)
	if is_instance_valid(caster) and caster.is_inside_tree():
		var root := caster.get_tree().current_scene
		Extras.release(SpellFx.launch_point(caster), col, root)
		var carried := Time.get_ticks_msec() - int(_carry_for.get(caster.get_instance_id(), -100000)) < 2500
		if enabled() and col.v >= 0.1 and not carried:     # (carried all the way to them: that's its lash)
			_lash(root, caster, target, col, pw)
	SpellFx.drop(handles)


# ---------------------------------------------------------------- friendly spells carried to their target
## Owner 2026-12-07: the low-level druid heals didn't send their energy to the target. Every friendly spell cast on
## someone else (a heal, a buff, a cure - whatever its effect): as the hands reach out the light leaves them in arcs and
## flies to the target, and the spell's own effect plays on them as it arrives (SpellFx.land waits for it).
static var _carry_for := {}             # caster -> when a carry started (its hands' lash is the carry)
static var carrying := false            # (SpellFx.land, round the target effect's play: already carried there)


## Who cast at `target` just now (SpellFx.fire noted it): null if no one did within `ms`.
static func caster_recent(target: Node3D, ms := 1500) -> Node3D:
	var c = _caster_of.get(target.get_instance_id()) if target else null
	if c is Array and Time.get_ticks_msec() - int(c[1]) < ms and is_instance_valid(c[0]) and (c[0] as Node).is_inside_tree():
		return c[0]
	return null


## SpellFx.land, as soon as it knows the spell will be carried (before its own wait): the hands don't lash as well.
static func will_carry(caster: Node3D) -> void:
	if _carry_for.size() > 128:
		_carry_for.clear()
	_carry_for[caster.get_instance_id()] = Time.get_ticks_msec()


## The carry itself: waits for the hands to reach out, flies the light to them, returns as it arrives.
static func carry(caster: Node3D, target: Node3D, e: Dictionary, pw := 0.5) -> void:
	will_carry(caster)
	await SpellFx.hands_out(caster)
	if not is_instance_valid(caster) or not caster.is_inside_tree() or not is_instance_valid(target) \
			or not target.is_inside_tree():
		return
	var cam := caster.get_viewport().get_camera_3d()
	if cam == null or cam.global_position.distance_to(caster.global_position) > RANGE_M:
		return
	var root := caster.get_tree().current_scene
	var travel := _heal_stream(root, caster, target, _gather_color(e), pw)
	await root.get_tree().create_timer(travel).timeout


## The spell's hand glow's colour (its gather effect's), for what it carries.
static func _gather_color(e: Dictionary) -> Color:
	var fxs: Dictionary = SpellFx.data().get("fx", {})
	for id in e.get("gather", []):
		var f: Dictionary = fxs.get(str(int(id)), {})
		var folder := String(f.get("nif", "")).get_base_dir().get_file()
		if folder == "hib_druid_sum":
			return HEAL_STREAMS["druid_heal"]
		if HAND_STYLES.has(folder):
			var c: Color = HAND_STYLES[folder][0]
			return c.lerp(Color(1, 1, 1), 0.15)
	return Color(0.88, 0.92, 1.0)


static func _hand_points(caster: Node3D) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var sk := SpellFx._skeleton(caster)
	if sk:
		for b in ["Bip01 R Hand", "Bip01 L Hand"]:
			var i := sk.find_bone(b)
			if i >= 0:
				out.append(sk.global_transform * sk.get_bone_global_pose(i).origin)
	if out.is_empty():
		out.append(SpellFx.launch_point(caster))
	return out


static func _lash(root: Node, caster: Node3D, target: Node3D, col: Color, pw := 0.5) -> void:
	var cam := caster.get_viewport().get_camera_3d()
	if cam == null or cam.global_position.distance_to(caster.global_position) > RANGE_M:
		return
	var k := clampf(SpellFx.fx_size(caster), 0.6, 1.8)
	var hands := _hand_points(caster)
	var mid := Vector3.ZERO
	for p in hands:
		mid += p
	mid /= hands.size()
	# (a colour with some body to it: the common white sparkle stays a cool white, a pale tint is deepened a little)
	var c := col
	if c.s > 0.15:
		c = Color.from_hsv(c.h, clampf(c.s * 1.15, 0.0, 1.0), 1.0)
	var fx := RFX.new()
	fx.name = "RemasterLash"
	root.add_child(fx)
	fx.global_position = mid
	fx.life = 1.4
	var to_self := target == null or not is_instance_valid(target) or not target.is_inside_tree() or target == caster
	if to_self:
		# drawn in: from each hand a short arc into the chest, and a soft glow there
		var chest := SpellFx.aim_point(caster)
		for p in hands:
			var out := (p - chest)
			out.y = 0.0
			out = out.normalized() if out.length() > 0.01 else Vector3.RIGHT
			var ctrl := p + out * 0.3 * k + Vector3.UP * 0.2 * k
			_tendril(fx, _bez(p - mid, ctrl - mid, chest - mid, 9), 0.0, 0.3, c, int(25 + 50 * pw), 0.4, (0.035 + 0.02 * pw) * k, true)
		var g := _billboard(fx, _orb_mat(c, 3.0, false), 0.9 * k)
		g.position = chest - mid
		var gm := g.material_override as ShaderMaterial
		gm.set_shader_parameter("fade", 0.0)
		var gt := g.create_tween()
		gt.tween_interval(0.22)
		gt.tween_method(func(x: float): gm.set_shader_parameter("fade", x), 0.0, 1.0, 0.1)
		gt.tween_method(func(x: float): gm.set_shader_parameter("fade", x), 1.0, 0.0, 0.5)
		return
	var aim := SpellFx.aim_point(target)
	var dir := aim - mid
	var dist := dir.length()
	if dist < 0.3:
		return
	dir /= dist
	var side := dir.cross(Vector3.UP)
	side = side.normalized() if side.length() > 0.01 else Vector3.RIGHT
	var reach := clampf(dist * 0.4, 0.9, 2.2) * k * (0.75 + 0.45 * pw)   # (part of the way: it's what leaves the hands)
	for i in hands.size():
		var p: Vector3 = hands[i]
		var s := signf((p - mid).dot(side))
		if s == 0.0:
			s = 1.0 if i == 0 else -1.0
		if hands.size() == 1:
			s = 1.0 if randf() < 0.5 else -1.0
		# out wide, then whipping back in toward the line to the target
		var end := p + dir * reach + Vector3.UP * 0.12 * k - side * s * 0.08 * k
		var ctrl := p + dir * reach * 0.4 + side * s * randf_range(0.3, 0.45) * k + Vector3.UP * randf_range(0.1, 0.3) * k
		_tendril(fx, _bez(p - mid, ctrl - mid, end - mid, 12), 0.02 * i, 0.24, c, int(40 + 90 * pw), 0.45, (0.038 + 0.024 * pw) * k, true)
		# at its end it breaks up: motes that drift on toward them and fade
		var bits := Node3D.new()
		fx.add_child(bits)
		bits.position = end - mid
		var mo := _particles(bits, int(4 + 14 * pw), 0.7, _glow_mat("soft", c, 2.4), 0.07 * k, true)
		mo.emitting = false
		var mpm := mo.process_material as ParticleProcessMaterial
		mpm.emission_sphere_radius = 0.06 * k
		mpm.direction = dir
		mpm.spread = 22.0
		mpm.initial_velocity_min = 1.2
		mpm.initial_velocity_max = 2.6
		mpm.damping_min = 2.0
		mpm.damping_max = 3.5
		mpm.scale_curve = _curve([1.0, 0.7, 0.0])
		bits.create_tween().tween_interval(0.22 + 0.02 * i).finished.connect(func(): mo.emitting = true)
	# the hands' light goes with it
	var l := _light(fx, c, 1.6, 2.2 * k, 0.0, false)
	var lt := l.create_tween()
	lt.tween_property(l, "position", dir * reach * 0.8, 0.25).set_ease(Tween.EASE_OUT)
	lt.parallel().tween_property(l, "light_energy", 0.0, 0.45)


## Points of a quadratic curve a -> b (through ctrl's pull) -> c.
static func _bez(a: Vector3, ctrl: Vector3, c: Vector3, n: int) -> PackedVector3Array:
	var pts := PackedVector3Array()
	for j in n:
		var t := j / float(n - 1)
		pts.append(a.lerp(ctrl, t).lerp(ctrl.lerp(c, t), t))
	return pts


# ---------------------------------------------------------------- the Midgard caster wave, as void energy
## The client's whirl spreading out over the ground from the caster's feet (its arms, its turn, its size and timing),
## made of the void: the ground under it bent and darkened as if seen through deep water, the arms' leading edges
## glowing violet, a gloom of dark fog rolling out low with it and a few motes of violet light lifting off.
static func _void_wave(root: Node, caster: Node3D, k: float, tier: int) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterVoidWave%d" % tier
	root.add_child(fx)
	fx.global_position = caster.global_position
	fx.life = 3.0
	var size := (3.6 + 0.9 * tier) * k
	var q := _ground_quad(fx, size, _ground_mat("void_whirl", Color(0.5, 0.2, 1.0)))
	var m := q.material_override as ShaderMaterial
	m.set_shader_parameter("arms", 3.0)
	var tw := q.create_tween()
	tw.tween_method(func(x: float): m.set_shader_parameter("t", x), 0.0, 1.0, 1.1).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_method(func(x: float): m.set_shader_parameter("fade", x), 0.0, 1.0, 0.2)
	tw.tween_interval(0.3)
	tw.tween_method(func(x: float): m.set_shader_parameter("fade", x), 1.0, 0.0, 1.2).set_ease(Tween.EASE_IN)
	# the gloom: dark fog rolling out low over the ground with the wave
	var fog := _particles(fx, 22 + 5 * tier, 1.8, _smoke_dark_mat(Color(0.05, 0.01, 0.11)), 1.2 * k, true)
	var fpm := fog.process_material as ParticleProcessMaterial
	fpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	fpm.emission_ring_axis = Vector3.UP
	fpm.emission_ring_radius = 0.5 * k
	fpm.emission_ring_inner_radius = 0.2 * k
	fpm.emission_ring_height = 0.05
	fpm.direction = Vector3(1, 0, 0)
	fpm.spread = 180.0
	fpm.flatness = 1.0
	fpm.initial_velocity_min = 1.2 * k
	fpm.initial_velocity_max = (2.0 + 0.3 * tier) * k
	fpm.damping_min = 1.0
	fpm.damping_max = 1.6
	fpm.gravity = Vector3(0, 0.05, 0)
	fpm.scale_curve = _curve([0.5, 1.0, 1.5])
	fpm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.6), Color(1, 1, 1, 0.35), Color(1, 1, 1, 0.0)])
	fog.position = Vector3(0, 0.25 * k, 0)
	# violet motes lifting off the arms
	var mo := _particles(fx, 14 + 5 * tier, 1.4, _glow_mat("spark", Color(0.6, 0.4, 1.0), 2.4), 0.05 * k, false)
	var mpm := mo.process_material as ParticleProcessMaterial
	mpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	mpm.emission_ring_axis = Vector3.UP
	mpm.emission_ring_radius = size * 0.38
	mpm.emission_ring_inner_radius = 0.3 * k
	mpm.emission_ring_height = 0.02
	mpm.gravity = Vector3(0, 0.7, 0)
	mpm.scale_curve = _curve([0.4, 1.0, 0.0])
	fx.stop_after(mo, 1.1)
	var l := _light(fx, Color(0.45, 0.25, 1.0), 1.2, size * 0.7, 2.0, false)
	l.position = Vector3(0, 0.4, 0)
	return fx


# ---------------------------------------------------------------- the sorcerer's pentagram, in smoke
## The client's pentagram: a sigil of glowing smoke round the caster's feet, blown about as it burns. Here: the star and
## its circle drawn in burning smoke on the ground (lying on the terrain), the lines torn into wisps by a slow turbulence,
## echoes of the figure rippling out from it and fading, smoke curling up off its lines and a few embers.
const SMOKE_TINTS := {"alb_redpenta_gat": Color(1.0, 0.36, 0.12), "alb_grnpenta_gat": Color(0.35, 1.0, 0.22)}


static func _smoke_penta(root: Node, caster: Node3D, k: float, col: Color) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterSmokePenta"
	root.add_child(fx)
	fx.global_position = caster.global_position
	fx.life = 2.4
	var size := 4.0 * k
	var q := _ground_quad(fx, size, _ground_mat("smoke_penta", col))
	var m := q.material_override as ShaderMaterial
	var rot0 := randf() * TAU
	m.set_shader_parameter("rot", rot0)
	var tw := q.create_tween()
	tw.tween_method(func(x: float): m.set_shader_parameter("t", x), 0.0, 1.0, 1.7)
	tw.parallel().tween_method(func(x: float): m.set_shader_parameter("rot", x), rot0, rot0 + 0.35, 1.7)
	tw.parallel().tween_method(func(x: float): m.set_shader_parameter("fade", x), 0.0, 1.0, 0.18)
	var ft := q.create_tween()
	ft.tween_interval(0.9)
	ft.tween_method(func(x: float): m.set_shader_parameter("fade", x), 1.0, 0.0, 0.8).set_ease(Tween.EASE_IN)
	# smoke curling up off the star's lines (emitted from points along them, turned as the figure lies)
	var R := 0.55 * size * 0.5
	var img := Image.create(48, 1, false, Image.FORMAT_RGBF)
	for i in 48:
		var e := i % 5
		var a := rot0 + TAU * e / 5.0
		var b := rot0 + TAU * (e + 2) / 5.0
		var u := randf()
		var p := Vector2(cos(a), sin(a)).lerp(Vector2(cos(b), sin(b)), u) * R
		img.set_pixel(i, 0, Color(p.x, 0.05, p.y))   # (the card's UV x / y run along world x / z)
	var sm := _particles(fx, 40, 1.1, _glow_mat("smoke", col, 0.8), 0.5 * k, false)
	var spm := sm.process_material as ParticleProcessMaterial
	spm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINTS
	spm.emission_point_texture = ImageTexture.create_from_image(img)
	spm.emission_point_count = 48
	spm.direction = Vector3.UP
	spm.spread = 20.0
	spm.initial_velocity_min = 0.2
	spm.initial_velocity_max = 0.6
	spm.damping_min = 0.4
	spm.damping_max = 0.8
	spm.scale_curve = _curve([0.4, 1.0, 1.5])
	spm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.5), Color(1, 1, 1, 0.0)])
	fx.stop_after(sm, 1.1)
	var em := _sparks(fx, col.lightened(0.3), 10, 0.8, false)
	var epm := em.process_material as ParticleProcessMaterial
	epm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINTS
	epm.emission_point_texture = spm.emission_point_texture
	epm.emission_point_count = 48
	epm.direction = Vector3.UP
	epm.spread = 25.0
	epm.initial_velocity_min = 0.4
	epm.initial_velocity_max = 1.1
	fx.stop_after(em, 1.0)
	var l := _light(fx, col, 0.7, 2.2 * k, 1.8, true)   # (soft: a bright one lit the ground into an orange disc)
	l.position = Vector3(0, 0.6, 0)
	return fx


# ---------------------------------------------------------------- the shield bubbles, rippling
## Owner 2026-12-07: "The bubble aura could look more like its rippling than being kind of flat and stationary." The
## client's own bubble kept - its texture, colour, timing and fade - and its skin set moving: rings of ripples spreading
## over it from two points that wander round it, a slow swell running through its shape, the light in it catching on
## the ripples' crests. (Its own material, with a ripple put into its shader.)
const RIPPLE_BUBBLES := ["colorshld_hit", "colorshld1s_hit", "prpshld_hit", "prpshld1s_hit", "hib_mshield1_hit",
		"hib_mshield2_hit", "hib_mshield3_hit", "hib_mshield4_hit", "hib_mshield5_hit", "mid_sphereshield1_hit",
		"fungshld_hit", "alb_heatsphere_hit", "sphereshield", "shield_lavabubble", "shield_waves_ghost",
		"skullshield1_hit", "slu_bldshld_hit", "ambershld_hit", "prpcylshld_hit", "prpcylshld1s_hit", "pwrcylshld_hit",
		"pwrcylshld1s_hit", "pwrcylshld10s_hit", "redcylshld_hit", "redcylshld1s_hit"]
const RIPPLE_DECL := """
varying vec3 rip_p;
uniform float ripple_amp = 0.034;
"""
const RIPPLE_VERTEX := """
	if (billboard == 0) {
		// (remastered: the bubble's skin ripples - owner 2026-12-07)
		vec3 rv = VERTEX;
		float rl = max(length(rv), 0.0001);
		rip_p = rv / rl;
		float sw = sin(rip_p.y * 3.0 + TIME * 2.1) * 0.5 + sin(dot(rip_p, vec3(0.7, 0.2, 0.7)) * 4.0 - TIME * 2.7) * 0.5;
		VERTEX += normalize(NORMAL) * sw * rl * ripple_amp;
		UV += vec2(sin(TIME * 1.3 + rip_p.y * 5.0), cos(TIME * 1.1 + rip_p.x * 5.0)) * 0.008;
	} else {
		rip_p = vec3(0.0, 1.0, 0.0);
	}
"""
const RIPPLE_FRAGMENT := """
	{
		// rings of ripples spreading over the bubble from two points wandering round it; their crests catch the light
		vec3 s1 = normalize(vec3(sin(TIME * 0.45), 0.35 * sin(TIME * 0.31), cos(TIME * 0.45)));
		vec3 s2 = normalize(vec3(-cos(TIME * 0.37), 0.5 + 0.3 * cos(TIME * 0.23), sin(TIME * 0.37)));
		float d1 = acos(clamp(dot(rip_p, s1), -1.0, 1.0));
		float d2 = acos(clamp(dot(rip_p, s2), -1.0, 1.0));
		float r1 = sin(d1 * 16.0 - TIME * 5.5) * (1.0 - smoothstep(0.2, 2.2, d1));
		float r2 = sin(d2 * 13.0 - TIME * 4.6) * (1.0 - smoothstep(0.2, 2.0, d2));
		float crest = smoothstep(0.35, 1.0, max(r1, r2));
		float trough = smoothstep(0.35, 1.0, max(-r1, -r2));
		float gain = 1.0 + 0.85 * crest - 0.25 * trough;
		ALBEDO *= gain;
		EMISSION *= gain;
	}
"""


static func _ripple_bubble(fx: Node3D) -> void:
	var meshes := fx.find_children("*", "MeshInstance3D", true, false)
	var biggest := 0.0
	for n in meshes:
		var mi := n as MeshInstance3D
		if mi.mesh:
			biggest = maxf(biggest, mi.get_aabb().size.length() * mi.global_basis.get_scale().x)
	for n in meshes:
		var mi := n as MeshInstance3D
		if mi.mesh == null or mi.get_aabb().size.length() * mi.global_basis.get_scale().x < biggest * 0.6:
			continue                                         # (only the shell: not the bits inside or round it)
		for i in mi.mesh.get_surface_count():
			var m := mi.get_surface_override_material(i) as ShaderMaterial
			var shared := m == null
			if shared:
				m = mi.mesh.surface_get_material(i) as ShaderMaterial
			if m == null or not m.has_meta("spec") or m.get_meta("ripple", false) or m.shader == null:
				continue
			var sh := _ripple_shader(m.shader)
			if sh == null:
				continue
			if shared:
				m = m.duplicate() as ShaderMaterial
				mi.set_surface_override_material(i, m)
			m.shader = sh                                     # (the same material: the effect's own fade keeps working)
			m.set_meta("ripple", true)


## The NIF material's own shader with the ripple put in (one per shader, kept).
static func _ripple_shader(src: Shader) -> Shader:
	var key := "ripple_%d" % src.get_instance_id()
	if _shaders.has(key):
		return _shaders[key]
	var code := src.code
	var vi := code.find("void vertex() {")
	var fs := code.find("void fragment() {")
	var fe := -1                                         # (the end of fragment(): its braces matched - light() may follow)
	if fs >= 0:
		var depth := 0
		for j in range(fs + "void fragment() ".length(), code.length()):
			var ch := code[j]
			if ch == "{":
				depth += 1
			elif ch == "}":
				depth -= 1
				if depth == 0:
					fe = j
					break
	if vi < 0 or fe < 0 or fe < vi or code.find("uniform int billboard") < 0:
		_shaders[key] = null
		return null
	var vb := vi + "void vertex() {".length()
	code = code.substr(0, fe) + RIPPLE_FRAGMENT + code.substr(fe)
	code = code.substr(0, vb) + RIPPLE_VERTEX + code.substr(vb)
	code = code.substr(0, vi) + RIPPLE_DECL + code.substr(vi)
	var sh := Shader.new()
	sh.code = code
	_shaders[key] = sh
	return sh


# ---------------------------------------------------------------- the crushing rings (pain, plasma rings), given force
## The client's: a ring of energy flung out round the struck body and snapping back in on it. Kept as it is, with what
## it does made felt: the air bent by the ring as it swells and, as it snaps back, pulled in after it - sparks sucked in
## with it and a hard pinch of light where it closes.
const RING_ECHOES := {"smpain1_hit": Color(1.0, 0.5, 0.3), "smpain2_hit": Color(0.5, 1.0, 0.35),
		"smpain3_hit": Color(0.7, 0.55, 1.0), "grnringcol_hit": Color(0.5, 1.0, 0.35), "redringcol_hit": Color(1.0, 0.35, 0.25),
		"prpringcol_hit": Color(0.75, 0.4, 1.0)}


static func _ring_echo(fx: Node3D, col: Color) -> void:
	var root := fx.get_tree().current_scene if fx.is_inside_tree() else null
	if root == null:
		return
	var who: Node3D = null                               # (the body it's on: up from the effect to the character)
	var n: Node = fx.get_parent()
	for i in 6:
		if n == null or n == root:
			break
		if n is Node3D and (n is Player or n is Npc or n.get("model") != null or n.get("_model") != null):
			who = n as Node3D
			break
		n = n.get_parent()
	var k := clampf(SpellFx.fx_size(who), 0.6, 2.0) if who else 1.0
	var e := RFX.new()
	e.name = "RemasterRingEcho"
	root.add_child(e)
	var at := SpellFx.aim_point(who) if who and who.is_inside_tree() else fx.global_position
	e.global_position = at
	if who:
		e.follow = who
		e.offset = at - who.global_position
	e.life = 1.3
	var q := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(3.6, 3.6) * k
	q.mesh = qm
	var m := ShaderMaterial.new()
	m.shader = _shader("pinch_ring")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("noise", _texture("noise"))
	m.set_shader_parameter("r", 0.12)
	m.set_shader_parameter("pull", 1.0)
	m.set_shader_parameter("fade", 0.0)
	q.material_override = m
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	e.add_child(q)
	var tw := q.create_tween()
	tw.tween_method(func(x: float): m.set_shader_parameter("fade", x), 0.0, 1.0, 0.08)
	tw.parallel().tween_method(func(x: float): m.set_shader_parameter("r", x), 0.12, 0.88, 0.22).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_interval(0.05)
	tw.tween_callback(func(): m.set_shader_parameter("pull", -1.0))
	tw.tween_method(func(x: float): m.set_shader_parameter("r", x), 0.88, 0.04, 0.3).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.parallel().tween_method(func(x: float): m.set_shader_parameter("glow", x), 0.4, 1.4, 0.3)
	tw.tween_method(func(x: float): m.set_shader_parameter("fade", x), 1.0, 0.0, 0.12)
	# sparks drawn in with it
	var sp := _particles(e, 26, 0.32, _glow_mat("spark", col.lightened(0.25), 3.0), 0.05 * k, true)
	sp.emitting = false
	var spm := sp.process_material as ParticleProcessMaterial
	spm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
	spm.emission_sphere_radius = 1.4 * k
	spm.radial_accel_min = -40.0 * k
	spm.radial_accel_max = -30.0 * k
	spm.initial_velocity_min = 0.0
	spm.initial_velocity_max = 0.0
	spm.scale_curve = _curve([0.4, 1.0, 0.6])
	# the pinch: a hard small flash where it closes
	var fl := _billboard(e, _orb_mat(col.lightened(0.4), 4.0, false), 0.8 * k)
	var fm := fl.material_override as ShaderMaterial
	fm.set_shader_parameter("fade", 0.0)
	var pt := e.create_tween()
	pt.tween_interval(0.27)
	pt.tween_callback(func(): sp.emitting = true)
	pt.tween_interval(0.28)
	pt.tween_method(func(x: float): fm.set_shader_parameter("fade", x), 0.0, 1.0, 0.04)
	pt.tween_method(func(x: float): fm.set_shader_parameter("fade", x), 1.0, 0.0, 0.3).set_ease(Tween.EASE_OUT)



# ---------------------------------------------------------------- how strong a spell is (more light for the greater ones)
## Owner 2026-12-07: "less energy motes coming from smaller heals and lower level heals. More energy from the greater
## heals and higher level heals. Same with lifetaps and any other similar effect." 0..1 for the spell behind a client
## effect: a heal by how much it heals (a full heal: 1), a drain or a blast by its damage, a regeneration by what it
## gives back, anything else by its level; the strongest spell using that effect.
static var power := 0.5                 # (SpellFx sets it round a spell's own effects: what the recipes read)
static var _power := {}


static func power_of(client_effect: int) -> float:
	if _power.is_empty():
		ClassDb._load()
		_power[-1] = 0.5
		for k in ClassDb._spells:
			var s: Dictionary = ClassDb._spells[k]
			var ce := int(s.get("clienteffect", 0))
			if ce <= 0:
				continue
			var ty := String(s.get("type", ""))
			var value := float(s.get("value", 0.0))
			var dmg := float(s.get("damage", 0.0))
			var p := -1.0
			if ty.contains("Regen") or ty == "HealOverTime" or ty == "CombatHeal":
				p = _scale(value, 2.0, 120.0)
			elif ty.contains("Heal"):
				p = 1.0 if value < 0.0 else _scale(value, 10.0, 450.0)
			elif dmg > 0.0:
				p = _scale(dmg, 5.0, 250.0)
			else:
				var lvl := ClassDb.spell_level(int(k))
				if lvl > 0:
					p = clampf(lvl / 50.0, 0.0, 1.0)
			if p >= 0.0:
				_power[ce] = maxf(float(_power.get(ce, 0.0)), p)
	return float(_power.get(client_effect, 0.5))


static func _scale(v: float, lo: float, hi: float) -> float:
	return clampf(log(maxf(v, lo) / lo) / log(hi / lo), 0.0, 1.0)


# ================================================================ more families (2026-12-07, overnight)
const MORE_RECIPES_2 := {
	"mid_dkexplo1_hit": "dark_burst", "mid_dkexplo2_hit": "dark_burst", "mid_dkexplo3_hit": "dark_burst",
	"mid_dkexplo4_hit": "dark_burst", "mid_dkexplo5_hit": "dark_burst",
	"alb_heal1_hit": "heal_helix", "alb_heal2_hit": "heal_helix", "alb_heal3_hit": "heal_helix", "alb_heal4_hit": "heal_helix",
	"alb_heal5_hit": "heal_helix",
	"hib_heal1_hit": "druid_heal", "hib_heal2_hit": "druid_heal", "hib_heal3_hit": "druid_heal", "hib_heal4_hit": "druid_heal",
	"hib_heal5_hit": "druid_heal",
	
	"mid_lightning1_hit": "lightning", "mid_lightning2_hit": "lightning", "mid_lightning3_hit": "lightning",
	"mid_lightning4_hit": "lightning", "mid_lightning5_hit": "lightning",
	
	}
## The poisons' and diseases' colours (the client's): plague black-green, blight brown, corruption green, sickness ochre.
const TOXIC_COLORS := {"goodrip": [Color(0.2, 0.55, 0.05), Color(0.06, 0.1, 0.02)],
		"brndrip": [Color(0.55, 0.36, 0.08), Color(0.12, 0.07, 0.02)],
		"grndrip": [Color(0.4, 0.75, 0.1), Color(0.08, 0.14, 0.02)],
		"brnsickly_hit": [Color(0.62, 0.5, 0.12), Color(0.14, 0.1, 0.03)]}


static func _run2(rec: String, c: Dictionary) -> Node3D:
	match rec:
		"dark_burst":
			return _dark_burst(c.root, c.on, c.k, c.tier)
		"heal_helix":
			var hp: float = power
			return _carried("heal_helix", c.root, c.on, func(): return _heal_spiral(c.root, c.on, c.k, maxi(int(c.tier), 1), hp))
		"druid_heal":
			var dp: float = power
			return _carried("druid_heal", c.root, c.on, func(): return _druid_heal2(c.root, c.on, c.k, maxi(int(c.tier), 1), dp))
		"toxic":
			var tc: Array = TOXIC_COLORS.get(c.folder, TOXIC_COLORS["goodrip"])
			return _toxic(c.root, c.on, c.k, tc[0], tc[1])
		"lightning":
			return _lightning(c.root, c.on, c.k, c.tier)
		"holy_shield":
			return _holy_shield(c.root, c.on, c.k, c.tier)
	return _run3(rec, c)


# ---------------------------------------------------------------- dark: the spiritmaster / runemaster dark blasts
## The client's: pink-violet puffs bursting and a column of night rising at the bigger ones. Here: dark flame
## (violet at its edges, black at its heart) bursting from them, violet puffs and black smoke rolling out, motes of
## dark light; from 3 a ring of night rolling over the ground; from 4 a column of darkness rising and the light round
## them swallowed; 5 all of it larger.
const DARK_TIERS := {
	#   size  flames  puffs  wave   column  dark  life
	1: [0.6, 12, 10, 0.0, false, 0.0, 2.4],
	2: [0.8, 18, 14, 0.0, false, 0.0, 2.6],
	3: [1.05, 24, 18, 3.0, false, 1.5, 3.0],
	4: [1.3, 30, 24, 4.0, true, 2.5, 3.6],
	5: [1.6, 38, 30, 5.5, true, 3.5, 4.2]}


static func _dark_burst(root: Node, target: Node3D, k: float, tier: int) -> Node3D:
	var row: Array = DARK_TIERS.get(tier, DARK_TIERS[1])
	var fx := _at_chest(root, target, float(row[6]), "RemasterDark%d" % tier)
	var feet_y := target.global_position.y - fx.global_position.y
	var r := float(row[0]) * k
	var vio := Color(0.62, 0.3, 1.0)
	var budget := Perf.particle_ratio if Perf else 1.0
	var flash := _billboard(fx, _orb_mat(Color(0.55, 0.25, 0.95), 2.5, false), r * 1.4)
	var fm := flash.material_override as ShaderMaterial
	flash.create_tween().tween_method(func(x: float): fm.set_shader_parameter("fade", x), 1.0, 0.0, 0.35)
	var df := _particles(fx, maxi(4, int(int(row[1]) * budget)), 0.9, _darkfire_mat(vio), r * 1.4, true)
	var dpm := df.process_material as ParticleProcessMaterial
	dpm.emission_sphere_radius = r * 0.3
	dpm.spread = 180.0
	dpm.initial_velocity_min = r * 1.6
	dpm.initial_velocity_max = r * 3.6
	dpm.damping_min = 4.0
	dpm.damping_max = 6.0
	dpm.gravity = Vector3(0, 1.0, 0)
	dpm.scale_curve = _curve([0.4, 1.0, 1.2])
	var puffs := _particles(fx, maxi(4, int(int(row[2]) * budget)), 1.5, _glow_mat("smoke", Color(0.5, 0.18, 0.75), 0.55), r * 1.1, true)
	var pm := puffs.process_material as ParticleProcessMaterial
	pm.emission_sphere_radius = r * 0.4
	pm.spread = 180.0
	pm.initial_velocity_min = 0.6
	pm.initial_velocity_max = 1.8 * float(row[0])
	pm.damping_min = 2.0
	pm.damping_max = 3.0
	pm.scale_curve = _curve([0.4, 1.0, 1.4])
	pm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.6), Color(1, 1, 1, 0.0)])
	var sm := _particles(fx, maxi(4, int(int(row[2]) * 1.0 * budget)), 2.2, _smoke_dark_mat(Color(0.07, 0.02, 0.12)), r * 1.3, true)
	var smm := sm.process_material as ParticleProcessMaterial
	smm.emission_sphere_radius = r * 0.4
	smm.spread = 180.0
	smm.initial_velocity_min = 0.4
	smm.initial_velocity_max = 1.2
	smm.gravity = Vector3(0, 0.5, 0)
	smm.scale_curve = _curve([0.4, 1.0, 1.5])
	smm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.7), Color(1, 1, 1, 0.0)])
	_delay_emit(sm, 0.05)
	var mo := _particles(fx, maxi(6, int((20 + 10 * tier) * budget)), 1.4, _glow_mat("spark", vio.lightened(0.3), 3.0), 0.06 * k, true)
	var mm := mo.process_material as ParticleProcessMaterial
	mm.emission_sphere_radius = 0.2
	mm.spread = 180.0
	mm.initial_velocity_min = 1.0
	mm.initial_velocity_max = 2.5 * float(row[0])
	mm.damping_min = 1.5
	mm.damping_max = 2.5
	mm.scale_curve = _curve([1.0, 0.6, 0.0])
	var l := _light(fx, vio, 1.5 + 0.4 * tier, 4.0 + 1.5 * tier, 1.4, false)
	if float(row[3]) > 0.0:
		var rl := _particles(fx, int(36 * budget) + 8, 1.4, _smoke_dark_mat(Color(0.08, 0.02, 0.14)), r * 0.9, true)
		var rpm := rl.process_material as ParticleProcessMaterial
		rpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		rpm.emission_ring_axis = Vector3.UP
		rpm.emission_ring_radius = 0.4 * k
		rpm.emission_ring_inner_radius = 0.3 * k
		rpm.emission_ring_height = 0.05
		rpm.emission_shape_offset = Vector3(0, feet_y + 0.25, 0)
		rpm.direction = Vector3.UP
		rpm.spread = 0.0
		rpm.initial_velocity_min = 0.0
		rpm.initial_velocity_max = 0.2
		rpm.radial_velocity_min = float(row[3]) * 1.4
		rpm.radial_velocity_max = float(row[3]) * 1.8
		rpm.damping_min = float(row[3]) * 1.0
		rpm.damping_max = float(row[3]) * 1.3
		rpm.gravity = Vector3.ZERO
		rpm.scale_curve = _curve([0.5, 1.0, 1.4])
		rpm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.75), Color(1, 1, 1, 0.0)])
		var rv := _particles(fx, int(24 * budget) + 6, 1.0, _glow_mat("smoke", vio, 0.5), r * 0.6, true)
		var rvm := rv.process_material as ParticleProcessMaterial
		rvm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		rvm.emission_ring_axis = Vector3.UP
		rvm.emission_ring_radius = 0.4 * k
		rvm.emission_ring_inner_radius = 0.3 * k
		rvm.emission_ring_height = 0.05
		rvm.emission_shape_offset = Vector3(0, feet_y + 0.2, 0)
		rvm.spread = 0.0
		rvm.initial_velocity_min = 0.0
		rvm.initial_velocity_max = 0.1
		rvm.radial_velocity_min = float(row[3]) * 1.6
		rvm.radial_velocity_max = float(row[3]) * 2.0
		rvm.damping_min = float(row[3]) * 1.2
		rvm.damping_max = float(row[3]) * 1.5
		rvm.gravity = Vector3.ZERO
		rvm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.7), Color(1, 1, 1, 0.0)])
	if bool(row[4]):
		var col_p := _particles(fx, int(40 * budget) + 6, 1.2, _smoke_dark_mat(Color(0.06, 0.01, 0.1)), r * 0.9, false)
		var cpm := col_p.process_material as ParticleProcessMaterial
		cpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		cpm.emission_ring_axis = Vector3.UP
		cpm.emission_ring_radius = 0.5 * k
		cpm.emission_ring_inner_radius = 0.0
		cpm.emission_ring_height = 0.1
		cpm.emission_shape_offset = Vector3(0, feet_y, 0)
		cpm.direction = Vector3.UP
		cpm.spread = 8.0
		cpm.initial_velocity_min = 3.0
		cpm.initial_velocity_max = 5.0
		cpm.damping_min = 1.0
		cpm.damping_max = 1.5
		cpm.tangential_accel_min = 2.0
		cpm.tangential_accel_max = 3.0
		cpm.scale_curve = _curve([0.5, 1.0, 1.6])
		cpm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.8), Color(1, 1, 1, 0.0)])
		fx.stop_after(col_p, 0.8)
	if float(row[5]) > 0.0:
		var dl := OmniLight3D.new()
		dl.light_negative = true
		dl.light_energy = 0.0
		dl.omni_range = 3.0 + 2.0 * float(row[0]) * k
		fx.add_child(dl)
		var dt := dl.create_tween()
		dt.tween_property(dl, "light_energy", float(row[5]), 0.3)
		dt.tween_interval(0.5)
		dt.tween_property(dl, "light_energy", 0.0, 1.0)
	return fx


static func _darkfire_mat(col: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("darkfire")
	m.set_shader_parameter("noise", _texture("noise"))
	m.set_shader_parameter("tint", col)
	return m


# ---------------------------------------------------------------- albion heals: the blue helix
## The client's: blue sparks spiralling up round them (two strands, then more at the greater heals), a little glow.
## Here: the strands as streaks of light spiralling up and drawing trails, sparkles rising inside them, a pool of light
## at their feet and a soft light on them; 3+ a third strand and a ring of light closing at their feet; 5 a shaft of
## light down onto them as it peaks.
static func _heal_helix_t(root: Node, target: Node3D, k: float, tier: int) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterHeal%d" % tier
	fx.follow = target
	root.add_child(fx)
	fx.global_position = target.global_position
	fx.life = 2.6 + 0.2 * tier
	var col := Color(0.45, 0.62, 1.0)
	var strands := 2 if tier < 3 else 3
	for i in strands:
		var arm := Spiral.new()
		arm.radius = (0.5 + 0.04 * tier) * k
		arm.rise = 1.15 * k
		arm.phase = TAU * i / strands
		arm.turns_per_s = 1.2 + 0.1 * tier
		arm.until = 1.8
		fx.add_child(arm)
		var head := _billboard(arm, _star_quad_mat(col.lightened(0.2), 3.5), 0.35 * k)
		head.create_tween().tween_method(func(x: float): (head.material_override as ShaderMaterial).set_shader_parameter("fade", x), 1.0, 0.0, 2.0).set_ease(Tween.EASE_IN)
		var p := _sparks(arm, col, 80 + 20 * tier, 0.7, false)
		var pm := p.process_material as ParticleProcessMaterial
		pm.initial_velocity_min = 0.0
		pm.initial_velocity_max = 0.2
		pm.gravity = Vector3(0, 0.3, 0)
		pm.collision_mode = ParticleProcessMaterial.COLLISION_DISABLED
		fx.stop_after(p, 1.8)
	var sp := _particles(fx, 40 + 15 * tier, 1.6, _star_mat(col.lightened(0.15), 3.5), 0.1 * k, false)
	var spm := sp.process_material as ParticleProcessMaterial
	spm.angle_min = 0.0
	spm.angle_max = 0.0
	spm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	spm.emission_ring_axis = Vector3.UP
	spm.emission_ring_radius = 0.45 * k
	spm.emission_ring_inner_radius = 0.05
	spm.emission_ring_height = 0.1
	spm.gravity = Vector3(0, 1.1, 0)
	spm.scale_curve = _curve([0.0, 1.0, 0.7, 0.0])
	fx.stop_after(sp, 1.6)
	_ground_pool(fx, col, (1.0 + 0.1 * tier) * k, 2.4)
	var l := _light(fx, col, 3.0 + 0.5 * tier, 5.0 * k, 2.4, false)
	l.position = Vector3(0, 1.1 * k, 0)
	if tier >= 3:
		var rg := MeshInstance3D.new()
		var rq := QuadMesh.new()
		rq.size = Vector2(3.0, 3.0) * k
		rq.orientation = PlaneMesh.FACE_Y
		rg.mesh = rq
		var rm := _vortex_mat(col)
		rg.material_override = rm
		rg.position = Vector3(0, 0.05, 0)
		rg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fx.add_child(rg)
		_conform(rg)
		var rt := rg.create_tween()
		rt.tween_method(func(x: float): rm.set_shader_parameter("t", x), 0.0, 1.0, 1.4).set_ease(Tween.EASE_IN_OUT)
		rt.tween_callback(rg.queue_free)
	if tier >= 5:
		var bt := fx.create_tween()
		bt.tween_interval(0.7)
		bt.tween_callback(func():
			if is_instance_valid(fx) and fx.is_inside_tree():
				_beam(root, fx.global_position + Vector3(0, 10.0, 0), fx.global_position, col.lightened(0.4), 0.8))
	return fx


# ---------------------------------------------------------------- poisons and diseases: a dripping cloud
## Owner 2026-12-07: "Poison one ... would be perfect for one of the overhead cloud spells, dripping green and brown,
## low light poison energy motes onto the target. Poison spells feel like a good candidate for lower light." A low,
## dark, churning cloud gathers over their head (lit puffs and the engine's fog), and drips: drops that fall, hit
## them and the ground and splash; a sickly haze clinging round them, a dim light of its colour - it darkens them.
static func _toxic(root: Node, target: Node3D, k: float, col: Color, dark: Color) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterToxic"
	fx.follow = target
	root.add_child(fx)
	fx.global_position = target.global_position
	fx.life = 4.2
	var top := Vector3(0, (SpellFx.aim_point(target).y - target.global_position.y) * 1.55 + 0.5 * k, 0)   # (just over their head)
	var cloud := Node3D.new()
	cloud.position = top
	fx.add_child(cloud)
	var cl := _particles(cloud, 26, 2.6, _smoke_dark_mat(dark), 0.95 * k, false)
	var cpm := cl.process_material as ParticleProcessMaterial
	cpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	cpm.emission_box_extents = Vector3(0.6, 0.1, 0.6) * k
	cpm.gravity = Vector3.ZERO
	cpm.turbulence_enabled = true
	cpm.turbulence_noise_strength = 0.6
	cpm.scale_curve = _curve([0.4, 1.0, 1.1])
	cpm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.85), Color(1, 1, 1, 0.85), Color(1, 1, 1, 0.0)])
	fx.stop_after(cl, 2.6)
	var glow := _particles(cloud, 18, 2.4, _glow_mat("smoke", col, 1.1), 0.75 * k, false)
	var gpm := glow.process_material as ParticleProcessMaterial
	gpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	gpm.emission_box_extents = Vector3(0.5, 0.05, 0.5) * k
	gpm.emission_shape_offset = Vector3(0, -0.15 * k, 0)          # (its underside lit: the poison glowing through)
	gpm.gravity = Vector3.ZERO
	gpm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.6), Color(1, 1, 1, 0.0)])
	fx.stop_after(glow, 2.4)
	_fog(cloud, Vector3(1.8, 0.7, 1.8) * k, col.darkened(0.5), 1.4, dark)
	# the drops: falling from the cloud onto them, splashing where they land
	var drip := _particles(cloud, 48, 1.0, _glow_mat("soft", col.lightened(0.2), 2.6), 0.1 * k, false)
	var dpm := drip.process_material as ParticleProcessMaterial
	dpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	dpm.emission_box_extents = Vector3(0.45, 0.05, 0.45) * k
	dpm.gravity = Vector3(0, -9.8, 0)
	dpm.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	dpm.sub_emitter_mode = ParticleProcessMaterial.SUB_EMITTER_AT_COLLISION
	dpm.scale_min = 0.8
	dpm.scale_max = 1.3
	var splash := _particles(cloud, 120, 0.4, _glow_mat("soft", col, 2.0), 0.05 * k, false)
	splash.emitting = false
	var spm := splash.process_material as ParticleProcessMaterial
	spm.direction = Vector3.UP
	spm.spread = 60.0
	spm.initial_velocity_min = 0.8
	spm.initial_velocity_max = 1.6
	spm.gravity = Vector3(0, -9.8, 0)
	drip.sub_emitter = drip.get_path_to(splash)
	_collide(drip, fx, target.global_position)
	_delay_emit(drip, 0.4)
	fx.stop_after(drip, 2.8)
	# the haze clinging round them, and the light: dim, of its colour - and the world round them darker
	var hz := _particles(fx, 14, 1.8, _glow_mat("smoke", col.darkened(0.2), 0.5), 0.7 * k, false)
	var hpm := hz.process_material as ParticleProcessMaterial
	hpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	hpm.emission_sphere_radius = 0.5 * k
	hpm.emission_shape_offset = Vector3(0, 1.0 * k, 0)
	hpm.gravity = Vector3(0, -0.1, 0)
	hpm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.5), Color(1, 1, 1, 0.0)])
	_delay_emit(hz, 0.6)
	fx.stop_after(hz, 3.0)
	var l := _light(fx, col, 1.2, 4.0 * k, 0.0, false)
	l.position = top - Vector3(0, 0.3, 0)
	var lt := l.create_tween()
	lt.tween_interval(3.0)
	lt.tween_property(l, "light_energy", 0.0, 1.0)
	var dl := OmniLight3D.new()
	dl.light_negative = true
	dl.light_energy = 0.0
	dl.omni_range = 3.5 * k
	dl.position = top
	fx.add_child(dl)
	var dt := dl.create_tween()
	dt.tween_property(dl, "light_energy", 0.8, 0.8)
	dt.tween_interval(2.2)
	dt.tween_property(dl, "light_energy", 0.0, 1.0)
	return fx


# ---------------------------------------------------------------- lightning: the thane / spiritmaster storms
## The client's: blue arcs and a burst of crackling light round them. Here: bolts of lightning out of the sky into
## them - jagged, forked, flickering for a few frames - a flash that lights the whole field, sparks flung off them and
## arcs crawling over them after; the bigger spells strike more times and fork more, 4+ the air rings round them.
static func _lightning(root: Node, target: Node3D, k: float, tier: int) -> Node3D:
	var fx := _at_chest(root, target, 2.2 + 0.2 * tier, "RemasterLightning%d" % tier)
	var feet_y := target.global_position.y - fx.global_position.y
	var col := Color(0.4, 0.6, 1.0)                           # (audit 2026-12-07: electric blue, as the client's)
	var strikes := clampi(tier + 1, 2, 4)
	for s in strikes:
		var st := fx.create_tween()
		st.tween_interval(0.12 * s)
		st.tween_callback(func():
			if not is_instance_valid(fx) or not fx.is_inside_tree():
				return
			var top := fx.global_position + Vector3(randf_range(-2.0, 2.0), 16.0, randf_range(-2.0, 2.0))
			_bolt_strike(root, top, fx.global_position, col, 2 + tier / 2, 0.085, 0.3)
			var fl := _light(fx, Color(0.75, 0.85, 1.0), 14.0, 18.0, 0.0, false)
			var ft := fl.create_tween()
			ft.tween_property(fl, "light_energy", 2.0, 0.05)
			ft.tween_property(fl, "light_energy", 10.0, 0.04)
			ft.tween_property(fl, "light_energy", 0.0, 0.25)
			ft.tween_callback(fl.queue_free))
	var flash := _billboard(fx, _orb_mat(Color(0.8, 0.9, 1.0), 9.0, false), (1.2 + 0.2 * tier) * k)
	var fm := flash.material_override as ShaderMaterial
	flash.create_tween().tween_method(func(x: float): fm.set_shader_parameter("fade", x), 1.0, 0.0, 0.3)
	var sp := _sparks(fx, col, 18 + 8 * tier, 0.6, true)
	var spm := sp.process_material as ParticleProcessMaterial
	spm.initial_velocity_min = 3.0
	spm.initial_velocity_max = 7.0
	spm.spread = 180.0
	_collide(sp, fx, target.global_position)
	# arcs crawling over them after, flickering out
	var arcs := fx.create_tween()
	for i in 4 + tier:
		arcs.tween_interval(0.08 + randf() * 0.06)
		arcs.tween_callback(func():
			if is_instance_valid(fx) and fx.is_inside_tree():
				var a := fx.global_position + Vector3(randf_range(-0.4, 0.4), randf_range(-0.7, 0.6), randf_range(-0.4, 0.4)) * k
				var b := a + Vector3(randf_range(-0.6, 0.6), randf_range(-0.5, 0.5), randf_range(-0.6, 0.6)) * k
				_bolt_strike(root, a, b, col, 0, 0.02, 0.14))
	if true:                                                  # (the ring snapping round them, every tier)
		var sh := _billboard(fx, _shock_mat(col), (2.4 + 0.4 * tier) * k)
		var shm := sh.material_override as ShaderMaterial
		var sht := sh.create_tween()
		sht.tween_method(func(x: float): shm.set_shader_parameter("t", x), 0.0, 1.0, 0.45).set_ease(Tween.EASE_OUT)
		sht.tween_callback(sh.queue_free)
	_ground_pool(fx, col, 1.2 * k, 1.0).position = Vector3(0, feet_y - 0.2, 0)
	# blue after-glow hanging on them a moment, at the head and the waist
	for y in [0.45, -0.25]:
		var ag := _billboard(fx, _glow_mat("soft", col, 1.8), 0.9 * k)
		ag.position = Vector3(0, y * k, 0)
		ag.transparency = 0.2
		ag.create_tween().tween_property(ag, "transparency", 1.0, 0.9).set_delay(0.25)
	return fx


## One bolt of lightning from a to b: a jagged line (each kink thrown off the straight), forks off it, drawn as a ribbon
## facing the camera, flickering and gone in a fraction of a second.
static func _bolt_strike(root: Node, a: Vector3, b: Vector3, col: Color, forks: int, width := 0.05, life := 0.3) -> void:
	var cam := root.get_viewport().get_camera_3d()
	if cam == null:
		return
	var paths := [_jag(a, b, 6, 0.22)]
	for f in forks:
		var main: Array = paths[0]
		var at: Vector3 = main[randi_range(3, main.size() - 4)]
		var end := at + (b - a).normalized().rotated(Vector3.UP, randf() * TAU) * a.distance_to(b) * 0.25 + Vector3(0, -a.distance_to(b) * 0.15, 0)
		paths.append(_jag(at, end, 4, 0.3))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for pi in paths.size():
		var pts: Array = paths[pi]
		var w := width * (1.0 if pi == 0 else 0.55)
		for i in pts.size() - 1:
			var p0: Vector3 = pts[i]
			var p1: Vector3 = pts[i + 1]
			var to_cam := (cam.global_position - p0).normalized()
			var side := (p1 - p0).cross(to_cam).normalized() * w * 3.2   # (the ribbon wide for its glow, its white core thin)
			st.set_uv(Vector2(0, 0))
			st.add_vertex(p0 - side)
			st.set_uv(Vector2(1, 0))
			st.add_vertex(p0 + side)
			st.set_uv(Vector2(1, 1))
			st.add_vertex(p1 + side)
			st.set_uv(Vector2(0, 0))
			st.add_vertex(p0 - side)
			st.set_uv(Vector2(1, 1))
			st.add_vertex(p1 + side)
			st.set_uv(Vector2(0, 1))
			st.add_vertex(p1 - side)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := ShaderMaterial.new()
	m.shader = _shader("lightning")
	m.set_shader_parameter("tint", col)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	var t := mi.create_tween()
	t.tween_method(func(x: float): m.set_shader_parameter("fade", x), 1.0, 0.25, life * 0.3)
	t.tween_method(func(x: float): m.set_shader_parameter("fade", x), 1.0, 0.0, life * 0.7)
	t.tween_callback(mi.queue_free)


static func _jag(a: Vector3, b: Vector3, levels: int, rough: float) -> Array:
	## midpoint displacement: each level halves the segments and throws each new point off the line by a share of
	## its segment - big kinks and fine crackle, as real lightning
	var pts := [a, b]
	var amp := a.distance_to(b) * rough
	for lv in levels:
		var nxt := [pts[0]]
		for i in pts.size() - 1:
			var p0: Vector3 = pts[i]
			var p1: Vector3 = pts[i + 1]
			var d := (p1 - p0).normalized()
			var perp := d.cross(Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5)).normalized()
			nxt.append((p0 + p1) * 0.5 + perp * amp * randf_range(-1.0, 1.0))
			nxt.append(p1)
		pts = nxt
		amp *= 0.5
	return pts


# ---------------------------------------------------------------- the cleric's shields
## The client's: a grey shell and a hot ring round them (the ring's picture cut off square at its edge). Here: a dome
## of holy light closing round them, soft-edged, light gathered at its rim and its face clear, a ring of light closing
## at their feet, motes rising; bigger and brighter at each step; it settles and fades.
static func _holy_shield(root: Node, target: Node3D, k: float, tier: int) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterHolyShield%d" % tier
	fx.follow = target
	root.add_child(fx)
	fx.global_position = target.global_position
	fx.life = 2.8 + 0.2 * tier
	var col := Color(1.0, 0.8, 0.38).lerp(Color(1.0, 0.92, 0.7), 0.08 * tier)   # (Albion's holy gold)
	var dome := _shell(fx, Vector3(0, 0.95 * k, 0), (1.05 + 0.05 * tier) * k, col, 0.22 + 0.07 * tier, 1.9 + 0.15 * tier, "ripple")
	(dome.material_override as ShaderMaterial).set_shader_parameter("power", 3.2)   # (light at its rim, its face clear)
	dome.scale = Vector3.ONE * 0.35                   # (it grows out of them)
	dome.create_tween().tween_property(dome, "scale", Vector3.ONE, 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var rg := MeshInstance3D.new()
	var rq := QuadMesh.new()
	rq.size = Vector2(3.4, 3.4) * k
	rq.orientation = PlaneMesh.FACE_Y
	rg.mesh = rq
	var rm := _vortex_mat(col)
	rg.material_override = rm
	rg.position = Vector3(0, 0.05, 0)
	rg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fx.add_child(rg)
	_conform(rg)
	var rt := rg.create_tween()
	rt.tween_method(func(x: float): rm.set_shader_parameter("t", x), 0.0, 1.0, 1.0).set_ease(Tween.EASE_IN_OUT)
	rt.tween_callback(rg.queue_free)
	var mo := _particles(fx, 30 + 10 * tier, 2.0, _star_mat(col, 4.0), 0.07 * k, false)
	var mpm := mo.process_material as ParticleProcessMaterial
	mpm.angle_min = 0.0
	mpm.angle_max = 0.0
	mpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	mpm.emission_sphere_radius = 1.0 * k
	mpm.emission_shape_offset = Vector3(0, 0.9 * k, 0)
	mpm.gravity = Vector3(0, 0.5, 0)
	mpm.scale_curve = _curve([0.0, 1.0, 0.0])
	fx.stop_after(mo, 2.0)
	_ground_pool(fx, col, 1.3 * k, 2.6)
	var l := _light(fx, col, 2.0 + 0.5 * tier, 5.5 * k, 2.6, false)
	l.position = Vector3(0, 1.5 * k, 0)
	return fx


# ================================================================ more families: cold, pain, mesmerize, dark wreath
const MORE_RECIPES_3 := {
	
	
	
	}
const FROST_TIERS := {"alb_hypotherm_hit": 2, "alb_frostspray_hit": 2, "alb_coldsnap_hit": 3, "alb_iceblast_hit": 4}


static func _run3(rec: String, c: Dictionary) -> Node3D:
	match rec:
		"frost":
			return _frost(c.root, c.on, c.k, int(FROST_TIERS.get(c.folder, 2)))
		"pain":
			return _pain(c.root, c.on, c.k, maxi(int(c.tier), 1))
		"mez":
			return _mez(c.root, c.on, c.k, maxi(int(c.tier), 1))
		"dark_wreath":
			return _dark_wreath(c.root, c.on, c.k)
	return _run4(rec, c)


# ---------------------------------------------------------------- cold: the ice wizard / theurgist hits
## The client's: a pale-blue puff of cold on them. Here: the cold bursts on them - shards of ice flung off, glittering
## and bouncing on the ground, a frost mist rolling out low, the ground round them whitening with rime, a cold blue
## light; the greater ones a ring of frost rolling out and more shards.
static func _frost(root: Node, target: Node3D, k: float, tier: int) -> Node3D:
	var fx := _at_chest(root, target, 2.8, "RemasterFrost%d" % tier)
	var feet_y := target.global_position.y - fx.global_position.y
	var ice := Color(0.62, 0.85, 1.0)
	var budget := Perf.particle_ratio if Perf else 1.0
	var flash := _billboard(fx, _orb_mat(ice, 3.5, false), (0.9 + 0.2 * tier) * k)
	var fm := flash.material_override as ShaderMaterial
	flash.create_tween().tween_method(func(x: float): fm.set_shader_parameter("fade", x), 1.0, 0.0, 0.3)
	var sh := _particles(fx, maxi(8, int((18 + 8 * tier) * budget)), 1.3, _star_mat(Color(0.85, 0.95, 1.0), 4.0), 0.09 * k, true)
	var spm := sh.process_material as ParticleProcessMaterial
	spm.emission_sphere_radius = 0.25 * k
	spm.spread = 180.0
	spm.initial_velocity_min = 2.0
	spm.initial_velocity_max = 4.0 + 0.5 * tier
	spm.gravity = Vector3(0, -9.8, 0)
	spm.scale_curve = _curve([1.0, 0.9, 0.0])
	spm.angle_min = 0.0
	spm.angle_max = 0.0
	spm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	spm.collision_bounce = 0.3
	spm.collision_friction = 0.6
	_collide(sh, fx, target.global_position)
	var sp := _sparks(fx, ice, maxi(10, int((20 + 10 * tier) * budget)), 0.7, true)
	(sp.process_material as ParticleProcessMaterial).initial_velocity_max = 5.0
	var mist := _particles(fx, maxi(6, int((12 + 4 * tier) * budget)), 2.2, _glow_mat("smoke", Color(0.75, 0.88, 1.0), 0.45), 0.9 * k, true)
	var mm := mist.process_material as ParticleProcessMaterial
	mm.emission_sphere_radius = 0.4 * k
	mm.spread = 180.0
	mm.initial_velocity_min = 0.5
	mm.initial_velocity_max = 1.4
	mm.damping_min = 0.8
	mm.damping_max = 1.2
	mm.gravity = Vector3(0, -0.6, 0)
	mm.scale_curve = _curve([0.5, 1.0, 1.5])
	mm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.7), Color(1, 1, 1, 0.0)])
	var low := _particles(fx, maxi(6, int(16 * budget)), 2.4, _glow_mat("smoke", Color(0.8, 0.9, 1.0), 0.35), 0.8 * k, true)
	var lm := low.process_material as ParticleProcessMaterial
	lm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	lm.emission_ring_axis = Vector3.UP
	lm.emission_ring_radius = 0.35 * k
	lm.emission_ring_inner_radius = 0.2 * k
	lm.emission_ring_height = 0.05
	lm.emission_shape_offset = Vector3(0, feet_y + 0.25, 0)
	lm.spread = 0.0
	lm.initial_velocity_min = 0.0
	lm.initial_velocity_max = 0.1
	lm.radial_velocity_min = 1.2 + 0.5 * tier
	lm.radial_velocity_max = 1.6 + 0.6 * tier
	lm.damping_min = 1.2
	lm.damping_max = 1.6
	lm.gravity = Vector3.ZERO
	lm.scale_curve = _curve([0.5, 1.0, 1.4])
	lm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.65), Color(1, 1, 1, 0.0)])
	_ground_pool(fx, Color(0.8, 0.92, 1.0), (1.0 + 0.25 * tier) * k, 2.6).position = Vector3(0, feet_y - 0.16, 0)
	var l := _light(fx, ice, 2.0 + 0.6 * tier, 5.0 + tier, 1.6, false)
	if tier >= 3:
		var cr := _particles(fx, maxi(6, int((6 + 3 * tier) * budget)), 1.6, _star_quad_mat(Color(0.8, 0.95, 1.0), 2.5), 0.3 * k, true)
		var crm := cr.process_material as ParticleProcessMaterial
		crm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		crm.emission_ring_axis = Vector3.UP
		crm.emission_ring_radius = 0.6 * k
		crm.emission_ring_inner_radius = 0.3 * k
		crm.emission_ring_height = 0.05
		crm.emission_shape_offset = Vector3(0, feet_y + 0.12, 0)
		crm.spread = 0.0
		crm.initial_velocity_min = 0.0
		crm.initial_velocity_max = 0.0
		crm.gravity = Vector3.ZERO
		crm.angle_min = 0.0
		crm.angle_max = 0.0
		crm.scale_curve = _curve([0.0, 1.0, 1.0, 0.0])                       # (rime glittering up out of the ground)
	return fx


# ---------------------------------------------------------------- pain: the reaver / bonedancer / heretic hurts
## The client's: a red iris closing on them and a red glow. Here: a ring of red closing in on them, then a throb of
## crimson light out of their body (twice, a heartbeat), droplets of red light flung off and falling; deeper at 3.
static func _pain(root: Node, target: Node3D, k: float, tier: int) -> Node3D:
	var fx := _at_chest(root, target, 2.0, "RemasterPain%d" % tier)
	var red := Color(0.95, 0.12, 0.2)
	var ring := _billboard(fx, _shock_mat(red), (2.6 + 0.4 * tier) * k)
	var rm := ring.material_override as ShaderMaterial
	var rt := ring.create_tween()
	rt.tween_method(func(x: float): rm.set_shader_parameter("t", x), 1.0, 0.15, 0.35).set_ease(Tween.EASE_IN)   # (closing)
	rt.tween_callback(ring.queue_free)
	var core := _billboard(fx, _orb_mat(red, 3.0 + tier, false), (0.9 + 0.15 * tier) * k)
	var cm := core.material_override as ShaderMaterial
	cm.set_shader_parameter("fade", 0.0)
	var ct := core.create_tween()
	ct.tween_interval(0.3)
	ct.tween_method(func(x: float): cm.set_shader_parameter("fade", x), 0.0, 1.0, 0.06)
	ct.tween_method(func(x: float): cm.set_shader_parameter("fade", x), 1.0, 0.25, 0.25)
	ct.tween_method(func(x: float): cm.set_shader_parameter("fade", x), 0.25, 0.8, 0.08)
	ct.tween_method(func(x: float): cm.set_shader_parameter("fade", x), 0.8, 0.0, 0.6)
	var l := _light(fx, red, 0.0, 4.0 + tier, 0.0, false)
	var lt := l.create_tween()
	lt.tween_interval(0.3)
	lt.tween_property(l, "light_energy", 3.0 + tier, 0.06)
	lt.tween_property(l, "light_energy", 0.8, 0.25)
	lt.tween_property(l, "light_energy", 2.0 + tier, 0.08)
	lt.tween_property(l, "light_energy", 0.0, 0.6)
	var dr := _particles(fx, 24 + 10 * tier, 1.0, _glow_mat("soft", red, 2.5), 0.06 * k, true)
	var dm := dr.process_material as ParticleProcessMaterial
	dm.emission_sphere_radius = 0.25 * k
	dm.spread = 180.0
	dm.initial_velocity_min = 1.5
	dm.initial_velocity_max = 3.0
	dm.gravity = Vector3(0, -7.0, 0)
	dm.scale_curve = _curve([1.0, 0.8, 0.0])
	_collide(dr, fx, target.global_position)
	_delay_emit(dr, 0.3)
	return fx


# ---------------------------------------------------------------- mesmerize: the minstrel / sorcerer mez
## The client's: silver spikes and drifting "z"s. Here: a slow halo of silver light turning over their head, dreamy
## motes drifting down round them like dust in a sunbeam, a soft lilac haze, the light gentle; it lingers, then fades.
static func _mez(root: Node, target: Node3D, k: float, tier: int) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterMez%d" % tier
	fx.follow = target
	root.add_child(fx)
	fx.global_position = target.global_position
	fx.life = 3.6
	var col := Color(0.78, 0.78, 1.0)
	var head_y := (SpellFx.aim_point(target).y - target.global_position.y) * 1.5 + 0.25 * k
	var halo := Node3D.new()
	halo.position = Vector3(0, head_y, 0)
	fx.add_child(halo)
	halo.create_tween().set_loops(4).tween_property(halo, "rotation:y", TAU, 1.6).from(0.0)
	for i in 5 + tier:
		var a := TAU * i / (5 + tier)
		var st := _billboard(halo, _star_quad_mat(col, 4.5), 0.36 * k)
		st.position = Vector3(cos(a), 0.0, sin(a)) * 0.5 * k
		var sm := st.material_override as ShaderMaterial
		sm.set_shader_parameter("fade", 0.0)
		var tw := st.create_tween()
		tw.tween_interval(0.06 * i)
		tw.tween_method(func(x: float): sm.set_shader_parameter("fade", x), 0.0, 1.0, 0.4)
		tw.tween_interval(2.0)
		tw.tween_method(func(x: float): sm.set_shader_parameter("fade", x), 1.0, 0.0, 0.9)
	var mo := _particles(fx, 30 + 10 * tier, 2.4, _glow_mat("spark", col, 2.0), 0.05 * k, false)
	var mpm := mo.process_material as ParticleProcessMaterial
	mpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	mpm.emission_box_extents = Vector3(0.6, 0.1, 0.6) * k
	mpm.emission_shape_offset = Vector3(0, head_y + 0.3, 0)
	mpm.gravity = Vector3(0, -0.35, 0)
	mpm.initial_velocity_min = 0.0
	mpm.initial_velocity_max = 0.1
	mpm.turbulence_enabled = true
	mpm.turbulence_noise_strength = 0.3
	mpm.scale_curve = _curve([0.0, 1.0, 1.0, 0.0])
	fx.stop_after(mo, 2.4)
	var hz := _particles(fx, 10, 2.6, _glow_mat("smoke", Color(0.6, 0.55, 0.95), 0.35), 0.8 * k, false)
	var hpm := hz.process_material as ParticleProcessMaterial
	hpm.emission_sphere_radius = 0.4 * k
	hpm.emission_shape_offset = Vector3(0, head_y * 0.7, 0)
	hpm.gravity = Vector3(0, 0.05, 0)
	hpm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.5), Color(1, 1, 1, 0.0)])
	fx.stop_after(hz, 2.2)
	var l := _light(fx, col, 1.5, 4.0 * k, 0.0, false)
	l.position = Vector3(0, head_y, 0)
	var lt := l.create_tween()
	lt.tween_interval(2.4)
	lt.tween_property(l, "light_energy", 0.0, 1.0)
	return fx


# ---------------------------------------------------------------- the runemaster / spiritmaster debuffs: a dark wreath
## The client's: black fire round them. Here: black flame licking up from the ground round them, violet at its
## edges, motes of dark light rising, the light round them taken away; it burns down and goes out.
static func _dark_wreath(root: Node, target: Node3D, k: float) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterDarkWreath"
	fx.follow = target
	root.add_child(fx)
	fx.global_position = target.global_position
	fx.life = 2.8
	var vio := Color(0.55, 0.25, 0.95)
	var budget := Perf.particle_ratio if Perf else 1.0
	var fl := _particles(fx, maxi(8, int(28 * budget)), 0.9, _darkfire_mat(vio), 0.55 * k, false)
	var fpm := fl.process_material as ParticleProcessMaterial
	fpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	fpm.emission_ring_axis = Vector3.UP
	fpm.emission_ring_radius = 0.5 * k
	fpm.emission_ring_inner_radius = 0.35 * k
	fpm.emission_ring_height = 0.05
	fpm.emission_shape_offset = Vector3(0, 0.15, 0)
	fpm.direction = Vector3.UP
	fpm.spread = 10.0
	fpm.initial_velocity_min = 0.8
	fpm.initial_velocity_max = 1.6
	fpm.gravity = Vector3(0, 1.0, 0)
	fpm.scale_curve = _curve([0.6, 1.0, 0.4])
	fx.stop_after(fl, 1.6)
	var mo := _particles(fx, 30, 1.4, _glow_mat("spark", vio.lightened(0.3), 2.5), 0.05 * k, false)
	var mpm := mo.process_material as ParticleProcessMaterial
	mpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	mpm.emission_ring_axis = Vector3.UP
	mpm.emission_ring_radius = 0.45 * k
	mpm.emission_ring_inner_radius = 0.2 * k
	mpm.emission_ring_height = 0.05
	mpm.gravity = Vector3(0, 1.2, 0)
	mpm.tangential_accel_min = 1.0
	mpm.tangential_accel_max = 2.0
	fx.stop_after(mo, 1.6)
	var dl := OmniLight3D.new()
	dl.light_negative = true
	dl.light_energy = 0.0
	dl.omni_range = 3.0 * k
	dl.position = Vector3(0, 1.0 * k, 0)
	fx.add_child(dl)
	var dt := dl.create_tween()
	dt.tween_property(dl, "light_energy", 1.2, 0.3)
	dt.tween_interval(1.2)
	dt.tween_property(dl, "light_energy", 0.0, 0.9)
	var l := _light(fx, vio, 1.2, 3.5 * k, 2.0, false)
	l.position = Vector3(0, 0.5, 0)
	return fx


# ================================================================ more families: runic ward, spirit buffs, dark waves, mind blasts
const MORE_RECIPES_4 := {
	"mid_shldprotect_hit": "runic_ward",
	
	"mid_darkwave1_hit": "dark_wave", "mid_darkwave2_hit": "dark_wave", "mid_darkwave3_hit": "dark_wave",
	}


static func _run4(rec: String, c: Dictionary) -> Node3D:
	match rec:
		"runic_ward":
			return _runic_ward(c.root, c.on, c.k)
		"spirit_buff":
			return _spirit_buff(c.root, c.on, c.k, maxi(int(c.tier), 1))
		"dark_wave":                                    # (owner 2026-12-07: the client's whirl, as void energy)
			return _void_wave(c.root, c.on, c.k, maxi(int(c.tier), 1))
		"mind_blast":
			return _mind_blast(c.root, c.on, c.k, maxi(int(c.tier), 1))
	return _run5(rec, c)


# ---------------------------------------------------------------- the runemaster's wards (Runic Ward, the magic shields)
## Owner 2026-12-07: "the new runic ward looks amazing ... the end just disappears rather abruptly". The client's own
## rune pictures circling them in two rings turning opposite ways, glowing and pulsing, the ward's circle burned into
## the ground, motes rising off it, a soft blue light - and now every part of it fades in and out.
static func _runic_ward(root: Node, target: Node3D, k: float) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterRunicWard"
	fx.follow = target
	root.add_child(fx)
	fx.global_position = target.global_position
	fx.life = 3.6
	var col := Color(0.35, 0.7, 1.0)
	var tex2 := _client_tex("mid_shldprotect_hit", "runes-2")
	var tex3 := _client_tex("mid_shldprotect_hit", "runes-3")
	var mats := []
	if tex2 and tex3:
		for ring in 2:
			var orbit := Orbit.new()
			orbit.speed = 0.9 if ring == 0 else -0.65
			orbit.position = Vector3(0, (0.7 + 0.65 * ring) * k, 0)
			fx.add_child(orbit)
			var n := 6 if ring == 0 else 5
			for i in n:
				var q := MeshInstance3D.new()
				var qm := QuadMesh.new()
				qm.size = Vector2(0.36, 0.36) * k
				q.mesh = qm
				var m := _rune_mat(tex2 if (i + ring) % 2 == 0 else tex3, col, i) as ShaderMaterial
				m.set_shader_parameter("fade", 0.0)
				q.material_override = m
				q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var a := TAU * i / n
				q.position = Vector3(cos(a), 0, sin(a)) * (0.85 + 0.1 * ring) * k
				q.rotation.y = -a + PI * 0.5
				orbit.add_child(q)
				mats.append([m, 0.05 * i + 0.15 * ring])
	# each rune lights in turn, holds, and dims away together at the end
	for mm in mats:
		var m: ShaderMaterial = mm[0]
		var tw := fx.create_tween()
		tw.tween_interval(float(mm[1]))
		tw.tween_method(func(x: float): m.set_shader_parameter("fade", x), 0.0, 1.0, 0.35)
		tw.tween_interval(2.2 - float(mm[1]))
		tw.tween_method(func(x: float): m.set_shader_parameter("fade", x), 1.0, 0.0, 0.9).set_ease(Tween.EASE_IN)
	var dome := _shell(fx, Vector3(0, 0.95 * k, 0), 1.1 * k, col, 0.8, 3.0, "ripple")
	dome.scale = Vector3.ONE * 0.4
	dome.create_tween().tween_property(dome, "scale", Vector3.ONE, 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if tex2:
		var dec := Decal.new()
		dec.size = Vector3(2.6 * k, 0.4, 2.6 * k)
		dec.position = Vector3(0, -0.16, 0)
		dec.upper_fade = 0.6
		dec.texture_albedo = tex2
		dec.texture_emission = tex2
		dec.emission_energy = 0.0
		dec.modulate = col
		dec.albedo_mix = 0.0
		fx.add_child(dec)
		var dt := dec.create_tween()
		dt.tween_property(dec, "emission_energy", 3.0, 0.5)
		dt.parallel().tween_property(dec, "rotation:y", PI * 0.6, 3.4)
		dt.tween_property(dec, "emission_energy", 0.0, 0.9).set_delay(-0.9)
	var motes := _particles(fx, 40, 1.8, _glow_mat("spark", col.lightened(0.3), 2.5), 0.05 * k, false)
	var mpm := motes.process_material as ParticleProcessMaterial
	mpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	mpm.emission_ring_axis = Vector3.UP
	mpm.emission_ring_radius = 1.0 * k
	mpm.emission_ring_inner_radius = 0.8 * k
	mpm.emission_ring_height = 0.05
	mpm.gravity = Vector3(0, 0.9, 0)
	fx.stop_after(motes, 2.4)
	var l := _light(fx, col, 2.4, 5.5 * k, 0.0, false)
	l.position = Vector3(0, 1.2 * k, 0)
	var lt := l.create_tween()
	lt.tween_interval(2.4)
	lt.tween_property(l, "light_energy", 0.0, 1.0)
	return fx


# ---------------------------------------------------------------- the cabalist / theurgist "spirit" buffs and holy powers
## The client's: a cluster of light stars round them. Here: a band of warm light rising up them from the ground (a
## ring drawn round them, climbing and thinning), motes swept up with it, a pulse of light in their chest as it
## passes, a glow at their feet; at 2 and 3 more bands, one after another.
static func _spirit_buff(root: Node, target: Node3D, k: float, tier: int) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterSpiritBuff%d" % tier
	fx.follow = target
	root.add_child(fx)
	fx.global_position = target.global_position
	fx.life = 2.6 + 0.3 * tier
	var col := Color(1.0, 0.86, 0.55).lerp(Color(0.75, 0.85, 1.0), 0.3 * (tier - 1))
	var top := (SpellFx.aim_point(target).y - target.global_position.y) * 1.6
	for b in tier:
		var band := MeshInstance3D.new()
		var tq := TorusMesh.new()
		tq.inner_radius = 0.5 * k
		tq.outer_radius = 0.56 * k
		tq.rings = 32
		tq.ring_segments = 6
		band.mesh = tq
		var bm := _glow_band_mat(col)
		band.material_override = bm
		band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		band.position = Vector3(0, 0.05, 0)
		fx.add_child(band)
		var bt := band.create_tween()
		bt.tween_interval(0.35 * b)
		bt.tween_method(func(x: float): bm.set_shader_parameter("fade", x), 0.0, 1.0, 0.25)
		bt.parallel().tween_property(band, "position:y", top, 1.3).set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_SINE)
		bt.parallel().tween_property(band, "scale", Vector3(0.6, 1.0, 0.6), 1.3)
		bt.tween_method(func(x: float): bm.set_shader_parameter("fade", x), 1.0, 0.0, 0.4)
		bt.tween_callback(band.queue_free)
	var mo := _particles(fx, 30 + 15 * tier, 1.3, _star_mat(col, 4.0), 0.07 * k, false)
	var mpm := mo.process_material as ParticleProcessMaterial
	mpm.angle_min = 0.0
	mpm.angle_max = 0.0
	mpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	mpm.emission_ring_axis = Vector3.UP
	mpm.emission_ring_radius = 0.5 * k
	mpm.emission_ring_inner_radius = 0.35 * k
	mpm.emission_ring_height = 0.1
	mpm.gravity = Vector3(0, 2.0, 0)
	mpm.tangential_accel_min = 1.0
	mpm.tangential_accel_max = 2.0
	mpm.scale_curve = _curve([0.0, 1.0, 0.6, 0.0])
	fx.stop_after(mo, 0.8 + 0.35 * tier)
	var core := _billboard(fx, _orb_mat(col, 2.5, false), 0.9 * k)
	core.position = Vector3(0, top * 0.62, 0)
	var cm := core.material_override as ShaderMaterial
	cm.set_shader_parameter("fade", 0.0)
	var ct := core.create_tween()
	ct.tween_interval(0.6)
	ct.tween_method(func(x: float): cm.set_shader_parameter("fade", x), 0.0, 1.0, 0.2)
	ct.tween_method(func(x: float): cm.set_shader_parameter("fade", x), 1.0, 0.0, 0.8 + 0.3 * tier)
	_ground_pool(fx, col, 0.9 * k, 1.6 + 0.3 * tier)
	var l := _light(fx, col, 1.6 + 0.5 * tier, 4.5 * k, 1.8 + 0.3 * tier, false)
	l.position = Vector3(0, top * 0.6, 0)
	return fx


static func _glow_band_mat(col: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("band")
	m.set_shader_parameter("tint", col)
	return m


# ---------------------------------------------------------------- the spiritmaster's gloom / murk blasts: the caster's wave
## The client's (owner 2026-12-07: "do what we can to make them very similar. I've always liked those effects!"): a deep
## blue swirling ripple spreading out over the ground round the caster's feet and fading. The same here - the ripple
## drawn sharp at any size, its swirl turning, soft at its rim and its middle - with a few motes of blue light lifting off it.
static func _dark_wave(root: Node, caster: Node3D, k: float, tier: int) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterDarkWave%d" % tier
	root.add_child(fx)
	fx.global_position = caster.global_position
	fx.life = 2.8
	var blue := Color(0.12, 0.22, 1.0)
	var q := _ground_quad(fx, (3.2 + 0.8 * tier) * k, _ground_mat("ripple", blue))
	var m := q.material_override as ShaderMaterial
	var tw := q.create_tween()
	tw.tween_method(func(x: float): m.set_shader_parameter("t", x), 0.0, 1.0, 1.3).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_method(func(x: float): m.set_shader_parameter("fade", x), 0.0, 1.0, 0.25)
	tw.tween_method(func(x: float): m.set_shader_parameter("fade", x), 1.0, 0.0, 1.2).set_ease(Tween.EASE_IN)
	_wave_wall(fx, Color(0.2, 0.35, 1.0), 0.4 * k, (1.5 + 0.4 * tier) * k, 0.55 * k, 1.2)
	var mo := _particles(fx, 16 + 6 * tier, 1.4, _glow_mat("spark", Color(0.45, 0.6, 1.0), 2.5), 0.05 * k, false)
	var mpm := mo.process_material as ParticleProcessMaterial
	mpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	mpm.emission_ring_axis = Vector3.UP
	mpm.emission_ring_radius = (1.2 + 0.3 * tier) * k
	mpm.emission_ring_inner_radius = 0.3 * k
	mpm.emission_ring_height = 0.02
	mpm.gravity = Vector3(0, 0.8, 0)
	fx.stop_after(mo, 1.2)
	var l := _light(fx, blue.lightened(0.3), 1.5, (3.0 + tier) * k, 1.8, false)
	l.position = Vector3(0, 0.4, 0)
	return fx


# ---------------------------------------------------------------- the sorcerer / mentalist mind blasts (insanity)
## The client's: a pink-violet burst at the head. Here: the mind struck - rings of bent air bursting out from their
## head one after another (more at the greater ones), a sharp magenta flash in it, splinters of pink light flung out
## and the light round their head flickering; it rings out and fades.
static func _mind_blast(root: Node, target: Node3D, k: float, tier: int) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterMind%d" % tier
	fx.follow = target
	root.add_child(fx)
	fx.global_position = target.global_position
	fx.life = 2.0
	var col := Color(1.0, 0.35, 0.85)
	var head := Vector3(0, (SpellFx.aim_point(target).y - target.global_position.y) * 1.45, 0)
	var flash := _billboard(fx, _orb_mat(col, 4.0, false), (0.8 + 0.15 * tier) * k)
	flash.position = head
	var fm := flash.material_override as ShaderMaterial
	var ft := flash.create_tween()
	ft.tween_method(func(x: float): fm.set_shader_parameter("fade", x), 0.0, 1.0, 0.05)
	ft.tween_method(func(x: float): fm.set_shader_parameter("fade", x), 1.0, 0.0, 0.5)
	for i in 1 + tier:
		var ring := _billboard(fx, _shock_mat(col), (1.6 + 0.4 * tier) * k)
		ring.position = head
		var rm := ring.material_override as ShaderMaterial
		rm.set_shader_parameter("t", 0.0)
		var rt := ring.create_tween()
		rt.tween_interval(0.16 * i)
		rt.tween_method(func(x: float): rm.set_shader_parameter("t", x), 0.0, 1.0, 0.45).set_ease(Tween.EASE_OUT)
		rt.tween_callback(ring.queue_free)
	var sp := _particles(fx, 24 + 10 * tier, 0.6, _glow_mat("spark", col.lightened(0.3), 3.0), 0.05 * k, true)
	var spm := sp.process_material as ParticleProcessMaterial
	spm.emission_sphere_radius = 0.12 * k
	spm.emission_shape_offset = head
	spm.spread = 180.0
	spm.initial_velocity_min = 2.0
	spm.initial_velocity_max = 4.0
	spm.damping_min = 3.0
	spm.damping_max = 4.0
	spm.scale_curve = _curve([1.0, 0.7, 0.0])
	var l := _light(fx, col, 0.0, 4.0 * k, 0.0, false)
	l.position = head
	var lt := l.create_tween()
	lt.tween_property(l, "light_energy", 3.0 + tier, 0.05)
	lt.tween_property(l, "light_energy", 0.6, 0.12)
	lt.tween_property(l, "light_energy", 2.0, 0.06)
	lt.tween_property(l, "light_energy", 0.0, 0.7)
	return fx


# ================================================================ the buildup / cast effects people love, made again faithfully
## Owner 2026-12-07: "Let's remaster those build up effects as well, but do what we can to make them very similar. I've
## always liked those effects!" - each keeps the client's shape, colour and timing; drawn sharp, soft-edged and lit.
const MORE_RECIPES_5 := {
	"alb_dustdevil1_hit": "dust_devil",
	
	
	"alb_ecrack1_hit": "earth_crack"}
const RING_COLORS := {"prpringcol_hit": Color(0.6, 0.1, 1.0), "redringcol_hit": Color(1.0, 0.18, 0.1),
		"grnringcol_hit": Color(0.3, 1.0, 0.25)}


static func _run5(rec: String, c: Dictionary) -> Node3D:
	match rec:
		"dust_devil":
			return _dust_devil(c.root, c.on, c.k)
		"plasma_rings":
			return _plasma_rings(c.root, c.on, c.k, RING_COLORS.get(c.folder, RING_COLORS["prpringcol_hit"]))
		"zap_splash":
			return _zap_splash(c.root, c.on, c.k)
		"earth_crack":
			return _earth_crack(c.root, c.on, c.k)
	return _run6(rec, c)


## A flat card on the ground at the effect's feet (drawn on both sides, no shadow).
static func _ground_quad(fx: Node3D, size: float, m: Material) -> MeshInstance3D:
	var q := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(size, size)
	qm.orientation = PlaneMesh.FACE_Y
	q.mesh = qm
	q.material_override = m
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	q.position = Vector3(0, 0.0, 0)
	fx.add_child(q)
	_conform(q)
	return q


## The ground's height at (x, z) in the world (the zone or region that answers the figures' feet), or NAN.
static func _ground_at(x: float, z: float, near_y: float) -> float:
	var g: Object = Fig3Figure.ground_src
	if g == null or not is_instance_valid(g) or not g.has_method("height_at"):
		return NAN
	return float(g.call("height_at", x, z, near_y))


## Owner 2026-12-07: ground effects "look like flat plane circles that clip into hilly terrain". A flat card on the ground
## (a FACE_Y QuadMesh) swapped for a grid draped over the terrain under it, lift above it; left flat where nothing
## answers the ground. Call it once the card is in place.
static func _conform(mi: MeshInstance3D, lift := 0.06, res := 24) -> void:
	var q := mi.mesh as QuadMesh
	if q == null or not mi.is_inside_tree():
		return
	var gx := mi.global_transform
	var inv := gx.affine_inverse()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var found := false
	for j in res + 1:
		for i in res + 1:
			var u := float(i) / res
			var v := float(j) / res
			var lp := Vector3((u - 0.5) * q.size.x, 0.0, (v - 0.5) * q.size.y)
			var wp := gx * lp
			var h := _ground_at(wp.x, wp.z, wp.y)
			if not is_nan(h):
				found = true
				lp = inv * Vector3(wp.x, h + lift, wp.z)
			else:
				lp.y += lift
			st.set_uv(Vector2(u, v))
			st.set_normal(Vector3.UP)
			st.add_vertex(lp)
	if not found:
		return
	for j in res:
		for i in res:
			var a := j * (res + 1) + i
			st.add_index(a)
			st.add_index(a + 1)
			st.add_index(a + res + 1)
			st.add_index(a + 1)
			st.add_index(a + res + 2)
			st.add_index(a + res + 1)
	mi.mesh = st.commit()


## A wave of power rolling out over the ground: a low wall of light standing on the terrain, spreading from r0 to r1
## over secs, streaming upward, sinking and fading as it goes (owner: "the interesting waves of power that the
## original game had" instead of flat circles).
static func _wave_wall(fx: Node3D, col: Color, r0: float, r1: float, height: float, secs: float, delay := 0.0) -> void:
	var w := WaveWall.new()
	w.r0 = r0
	w.r1 = r1
	w.height = height
	w.secs = secs
	w.delay = delay
	var m := ShaderMaterial.new()
	m.shader = _shader("wall")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("noise", _texture("noise"))
	m.set_shader_parameter("fade", 0.0)
	w.mat = m
	fx.add_child(w)


class WaveWall extends MeshInstance3D:
	var r0 := 0.3
	var r1 := 3.0
	var height := 0.5
	var secs := 1.0
	var delay := 0.0
	var seg := 56
	var mat: ShaderMaterial
	var _t := 0.0
	var _im := ImmediateMesh.new()

	func _ready() -> void:
		mesh = _im
		material_override = mat
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		extra_cull_margin = 8.0

	func _process(dt: float) -> void:
		_t += dt
		var f := clampf((_t - delay) / secs, 0.0, 1.0)
		if _t < delay:
			return
		var e := 1.0 - pow(1.0 - f, 3.0)
		var r := lerpf(r0, r1, e)
		mat.set_shader_parameter("fade", (1.0 - f) * minf(1.0, f * 8.0))
		var base := global_position
		_im.clear_surfaces()
		_im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		var hh := height * (1.0 - 0.6 * e)
		for i in seg + 1:
			var a := TAU * i / seg
			var off := Vector3(cos(a), 0.0, sin(a)) * r
			var y := 0.0
			var gs: Object = Fig3Figure.ground_src
			if gs != null and is_instance_valid(gs) and gs.has_method("height_at"):
				y = float(gs.call("height_at", base.x + off.x, base.z + off.z, base.y)) - base.y + 0.02
			var uvx := float(i) / seg * 6.0
			_im.surface_set_uv(Vector2(uvx, 0.0))
			_im.surface_add_vertex(off + Vector3(0, y, 0))
			_im.surface_set_uv(Vector2(uvx, 1.0))
			_im.surface_add_vertex(off * 1.04 + Vector3(0, y + hh, 0))
		_im.surface_end()
		if f >= 1.0:
			queue_free()


static func _ground_mat(kind: String, col: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader(kind)
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("noise", _texture("noise"))
	m.set_shader_parameter("fade", 0.0)
	return m


# ---------------------------------------------------------------- the dust devil (Confusing Wind and its kin)
## The client's: puffs of ochre dust kicked up round their feet that wind up into a column over them. The same: real
## dust (lit by the sun, soft against the ground) swirling up round them in a twisting column, a skirt of it rolling
## out low at their feet, grit whirling in it; it winds down and settles.
static func _dust_devil(root: Node, target: Node3D, k: float) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterDustDevil"
	fx.follow = target
	root.add_child(fx)
	fx.global_position = target.global_position
	fx.life = 4.2
	var dust := Color(1.0, 0.6, 0.26)
	var sw := _smoke(fx, 110, 1.9, dust, 0.75 * k, false)
	var spm := sw.process_material as ParticleProcessMaterial
	spm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	spm.emission_ring_axis = Vector3.UP
	spm.emission_ring_radius = 0.55 * k
	spm.emission_ring_inner_radius = 0.3 * k
	spm.emission_ring_height = 0.1
	spm.emission_shape_offset = Vector3(0, 0.2, 0)
	spm.gravity = Vector3(0, 2.2, 0)
	spm.tangential_accel_min = 5.0
	spm.tangential_accel_max = 7.0
	spm.radial_accel_min = -1.0
	spm.radial_accel_max = -0.6
	spm.scale_curve = _curve([0.5, 1.0, 1.5])
	spm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.95), Color(1, 1, 1, 0.7), Color(1, 1, 1, 0.0)])
	_delay_emit(sw, 0.2)
	fx.stop_after(sw, 2.8)
	var skirt := _smoke(fx, 44, 1.6, dust.darkened(0.05), 0.8 * k, false)
	var skm := skirt.process_material as ParticleProcessMaterial
	skm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	skm.emission_ring_axis = Vector3.UP
	skm.emission_ring_radius = 0.4 * k
	skm.emission_ring_inner_radius = 0.2 * k
	skm.emission_ring_height = 0.05
	skm.emission_shape_offset = Vector3(0, 0.15, 0)
	skm.radial_velocity_min = 0.8
	skm.radial_velocity_max = 1.4
	skm.tangential_accel_min = 2.0
	skm.tangential_accel_max = 3.0
	skm.gravity = Vector3(0, 0.15, 0)
	skm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.0)])
	_delay_emit(skirt, 0.2)
	fx.stop_after(skirt, 2.4)
	var grit := _particles(fx, 50, 1.2, _smoke_dark_mat(Color(0.25, 0.16, 0.08)), 0.05 * k, false)
	var gm := grit.process_material as ParticleProcessMaterial
	gm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	gm.emission_ring_axis = Vector3.UP
	gm.emission_ring_radius = 0.5 * k
	gm.emission_ring_inner_radius = 0.3 * k
	gm.emission_ring_height = 0.1
	gm.gravity = Vector3(0, 2.4, 0)
	gm.tangential_accel_min = 8.0
	gm.tangential_accel_max = 10.0
	gm.radial_accel_min = -1.5
	gm.radial_accel_max = -1.0
	_delay_emit(grit, 0.3)
	fx.stop_after(grit, 2.6)
	return fx


# ---------------------------------------------------------------- the plasma rings (Pulverizing Force and the red / green ones)
## The client's: two rings of plasma lying round them at the knees, pulsing in and out. The same: the rings drawn as
## living plasma (streaming, flaring), breathing in and out and turning, lighting them; they glow up and die away.
static func _plasma_rings(root: Node, target: Node3D, k: float, col: Color) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterPlasmaRings"
	fx.follow = target
	root.add_child(fx)
	fx.global_position = target.global_position
	fx.life = 2.4
	for i in 2:
		var q := _ground_quad(fx, (2.4 if i == 0 else 1.8) * k, _ground_mat("plasma_ring", col))
		q.position = Vector3(0, (0.31 if i == 0 else 0.23) * k, 0)
		var m := q.material_override as ShaderMaterial
		var tw := q.create_tween()
		tw.tween_method(func(x: float): m.set_shader_parameter("fade", x), 0.0, 1.0, 0.2)
		tw.tween_interval(1.2)
		tw.tween_method(func(x: float): m.set_shader_parameter("fade", x), 1.0, 0.0, 0.7)
		var pulse := q.create_tween().set_loops(3)
		pulse.tween_property(q, "scale", Vector3(0.75, 1, 0.75) if i == 0 else Vector3(1.2, 1, 1.2), 0.35).set_trans(Tween.TRANS_SINE)
		pulse.tween_property(q, "scale", Vector3.ONE, 0.35).set_trans(Tween.TRANS_SINE)
		q.create_tween().tween_property(q, "rotation:y", (TAU if i == 0 else -TAU) * 0.5, 2.1)
	var l := _light(fx, col, 2.2, 4.0 * k, 1.6, false)
	l.position = Vector3(0, 0.5, 0)
	return fx


# ---------------------------------------------------------------- the thane's zap splash (Earth Eddies and the like)
## The client's: arcs of white-blue lightning whirling out over the ground round the caster in a ring of blue plasma.
## The same: the arcs crackling and broken, spinning outward, the plasma ring spreading under them, sparks spitting off.
static func _zap_splash(root: Node, on: Node3D, k: float) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterZapSplash"
	root.add_child(fx)
	fx.global_position = on.global_position
	fx.life = 1.8
	var blue := Color(0.4, 0.68, 1.0)
	var arcs := _ground_quad(fx, 2.6 * k, _ground_mat("arcs", blue))
	arcs.position.y = 0.3 * k
	var am := arcs.material_override as ShaderMaterial
	var at := arcs.create_tween()
	at.tween_method(func(x: float): am.set_shader_parameter("t", x), 0.0, 1.0, 0.8).set_ease(Tween.EASE_OUT)
	at.parallel().tween_method(func(x: float): am.set_shader_parameter("fade", x), 0.0, 1.0, 0.12)
	at.tween_method(func(x: float): am.set_shader_parameter("fade", x), 1.0, 0.0, 0.5)
	var ring := _ground_quad(fx, 2.0 * k, _ground_mat("plasma_ring", Color(0.05, 0.35, 1.0)))
	ring.position.y = 0.31 * k
	var rm := ring.material_override as ShaderMaterial
	var rt := ring.create_tween()
	rt.tween_method(func(x: float): rm.set_shader_parameter("fade", x), 0.0, 1.0, 0.12)
	rt.parallel().tween_property(ring, "scale", Vector3(2.0, 1, 2.0), 0.97).set_ease(Tween.EASE_OUT)
	rt.tween_method(func(x: float): rm.set_shader_parameter("fade", x), 1.0, 0.0, 0.4)
	_wave_wall(fx, blue, 0.3 * k, 1.9 * k, 0.45 * k, 0.9)
	var sp := _sparks(fx, blue.lightened(0.3), 30, 0.4, true)
	var spm := sp.process_material as ParticleProcessMaterial
	spm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	spm.emission_ring_axis = Vector3.UP
	spm.emission_ring_radius = 0.9 * k
	spm.emission_ring_inner_radius = 0.3 * k
	spm.emission_ring_height = 0.05
	spm.initial_velocity_min = 1.5
	spm.initial_velocity_max = 3.0
	var l := _light(fx, blue, 3.0, 4.0 * k, 1.0, true)
	l.position = Vector3(0, 0.5, 0)
	return fx


# ---------------------------------------------------------------- the earth crack (Earthen Power, the Earthen Bursts)
## The client's: the ground breaks open in slabs round them, glowing from below, and a column of flame roars up out of
## it. Owner 2026-12-07: "it should be kind of like a relatively quick, sharp crack in the ground that's kind of
## widespread, and more like fissures" (not vines growing out). Here: a blow - the ground splits in a fraction of a
## second, straight jagged fissures running out from under them with branches and a ring of small fractures round
## the impact, each following the terrain; a thump of dust and grit thrown up as it breaks; the fissures stay open -
## dark-walled, a raised broken lip, molten light deep in them - smoke venting out of them, heaviest near the middle;
## the column of flame roars up and dies; the glow cools first, then the scars fade.
static func _earth_crack(root: Node, target: Node3D, k: float) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterEarthCrack"
	root.add_child(fx)
	fx.global_position = target.global_position
	fx.life = 4.6
	var hot := Color(1.0, 0.42, 0.08)
	var lines := _crack_lines(fx, k)
	var groove := MeshInstance3D.new()
	groove.mesh = _crack_mesh(lines, 0.25 * k)
	var gm := ShaderMaterial.new()
	gm.shader = _shader("groove")
	gm.set_shader_parameter("noise", _texture("noise"))
	gm.set_shader_parameter("hot", hot)
	gm.set_shader_parameter("t", 0.0)
	gm.set_shader_parameter("heat", 1.0)
	gm.set_shader_parameter("fade", 1.0)
	groove.material_override = gm
	groove.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fx.add_child(groove)
	var tw := fx.create_tween()
	tw.tween_method(func(x: float): gm.set_shader_parameter("t", x), 0.0, 1.0, 0.16).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.tween_interval(2.0)
	tw.tween_method(func(x: float): gm.set_shader_parameter("heat", x), 1.0, 0.0, 1.0)      # (the glow cools first)
	tw.tween_method(func(x: float): gm.set_shader_parameter("fade", x), 1.0, 0.0, 1.2)     # (then the scars fade)
	# the blow: a dull flash, dust thrown out low in a ring, grit flung up
	var flash := _light(fx, Color(1.0, 0.55, 0.25), 0.0, 6.0 * k, 0.0, false)
	flash.position = Vector3(0, 0.5, 0)
	var ft := flash.create_tween()
	ft.tween_property(flash, "light_energy", 5.0, 0.04)
	ft.tween_property(flash, "light_energy", 2.0, 0.25)
	ft.tween_interval(1.8)
	ft.tween_property(flash, "light_energy", 0.0, 1.2)
	var ring := _smoke(fx, 34, 1.4, Color(0.5, 0.42, 0.33), 0.9 * k, true)
	var rpm := ring.process_material as ParticleProcessMaterial
	rpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	rpm.emission_ring_axis = Vector3.UP
	rpm.emission_ring_radius = 0.5 * k
	rpm.emission_ring_inner_radius = 0.3 * k
	rpm.emission_ring_height = 0.05
	rpm.emission_shape_offset = Vector3(0, 0.2, 0)
	rpm.spread = 0.0
	rpm.initial_velocity_min = 0.0
	rpm.initial_velocity_max = 0.2
	rpm.radial_velocity_min = 4.0
	rpm.radial_velocity_max = 6.0
	rpm.damping_min = 5.0
	rpm.damping_max = 7.0
	rpm.gravity = Vector3(0, 0.3, 0)
	rpm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.8), Color(1, 1, 1, 0.0)])
	var grit := _particles(fx, 60, 1.2, _smoke_dark_mat(Color(0.16, 0.11, 0.07)), 0.09 * k, true)
	var gpm := grit.process_material as ParticleProcessMaterial
	gpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	gpm.emission_ring_axis = Vector3.UP
	gpm.emission_ring_radius = 1.6 * k
	gpm.emission_ring_inner_radius = 0.1 * k
	gpm.emission_ring_height = 0.05
	gpm.direction = Vector3.UP
	gpm.spread = 30.0
	gpm.initial_velocity_min = 2.5
	gpm.initial_velocity_max = 5.5
	gpm.gravity = Vector3(0, -9.8, 0)
	_collide(grit, fx, target.global_position)
	var sh := _billboard(fx, _shock_mat(Color(0.9, 0.6, 0.35)), 5.0 * k)
	sh.position = Vector3(0, 0.4, 0)
	var shm := sh.material_override as ShaderMaterial
	var sht := sh.create_tween()
	sht.tween_method(func(x: float): shm.set_shader_parameter("t", x), 0.0, 1.0, 0.4).set_ease(Tween.EASE_OUT)
	sht.tween_callback(sh.queue_free)
	# smoke venting out of the fissures (heaviest near the middle), embers with it
	var pts := PackedVector3Array()
	for ln in lines:
		var lp: Array = ln
		for j in lp.size():
			if j < lp.size() * 0.6 or randf() < 0.3:
				pts.append(lp[j])
	if pts.size() > 0:
		var img := Image.create(pts.size(), 1, false, Image.FORMAT_RGBF)
		for i in pts.size():
			img.set_pixel(i, 0, Color(pts[i].x, pts[i].y, pts[i].z))
		var ptex := ImageTexture.create_from_image(img)
		var smoke := _smoke(fx, 100, 2.2, Color(0.46, 0.41, 0.36), 0.8 * k, false)   # (audit: lighter - dark puffs read as dirt)
		smoke.local_coords = true
		var spm := smoke.process_material as ParticleProcessMaterial
		spm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINTS
		spm.emission_point_texture = ptex
		spm.emission_point_count = pts.size()
		spm.direction = Vector3.UP
		spm.spread = 10.0
		spm.initial_velocity_min = 0.6
		spm.initial_velocity_max = 1.3
		spm.gravity = Vector3(0, 0.6, 0)
		spm.scale_curve = _curve([0.3, 1.0, 1.8])
		spm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.85), Color(1, 1, 1, 0.5), Color(1, 1, 1, 0.0)])
		_delay_emit(smoke, 0.15)
		fx.stop_after(smoke, 2.6)
		var em := _particles(fx, 50, 1.0, _glow_mat("spark", Color(1.0, 0.55, 0.15), 3.0), 0.05 * k, false)
		em.local_coords = true
		var emm := em.process_material as ParticleProcessMaterial
		emm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINTS
		emm.emission_point_texture = ptex
		emm.emission_point_count = pts.size()
		emm.direction = Vector3.UP
		emm.spread = 25.0
		emm.initial_velocity_min = 1.0
		emm.initial_velocity_max = 2.8
		emm.gravity = Vector3(0, -2.0, 0)
		emm.scale_curve = _curve([1.0, 0.7, 0.0])
		_delay_emit(em, 0.1)
		fx.stop_after(em, 2.0)
	# the column of flame (the client's)
	var fl := _particles(fx, 60, 0.8, _fire_mat(), 0.55 * k, false)
	var fm := fl.process_material as ParticleProcessMaterial
	fm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	fm.emission_sphere_radius = 0.2 * k
	fm.emission_shape_offset = Vector3(0, 0.2, 0)
	fm.direction = Vector3.UP
	fm.spread = 8.0
	fm.initial_velocity_min = 3.5
	fm.initial_velocity_max = 5.0
	fm.gravity = Vector3(0, 1.5, 0)
	fm.scale_curve = _curve([0.6, 1.0, 0.5])
	_delay_emit(fl, 0.1)
	fx.stop_after(fl, 1.8)
	return fx


## The fissures (in the effect's frame, lying on the ground): six to eight straight splits running out from the impact,
## each a run of straight segments kinking at sharp angles, two or three branches off each, and a ring of short
## fractures round the middle; every point dropped onto the terrain under it.
static func _crack_lines(fx: Node3D, k: float) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var base := fx.global_position
	var out := []
	var n := rng.randi_range(6, 8)
	for i in n:
		var a := TAU * i / n + rng.randf_range(-0.3, 0.3)
		var main := _jag_line(rng, Vector3.ZERO, a, rng.randf_range(2.4, 3.6) * k, 0.45 * k, 0.5)
		out.append(main)
		for b in rng.randi_range(1, 2):
			var at: Vector3 = main[rng.randi_range(1, maxi(1, main.size() - 2))]
			var ba := a + (1.0 if rng.randf() < 0.5 else -1.0) * rng.randf_range(0.5, 1.0)
			out.append(_jag_line(rng, at, ba, rng.randf_range(0.4, 0.9) * k, 0.3 * k, 0.6))
	for i in rng.randi_range(7, 10):
		var a := rng.randf() * TAU
		var r0 := rng.randf_range(0.5, 0.9) * k
		var from := Vector3(cos(a), 0, sin(a)) * r0
		out.append(_jag_line(rng, from, a + PI * 0.5 + rng.randf_range(-0.6, 0.6), rng.randf_range(0.3, 0.6) * k, 0.15 * k, 0.7))
	for ln in out:
		for j in (ln as Array).size():
			var p: Vector3 = ln[j]
			var h := _ground_at(base.x + p.x, base.z + p.z, base.y)
			ln[j] = Vector3(p.x, (h - base.y if not is_nan(h) else 0.0) + 0.02, p.z)
	return out


## A straight-segmented line: each segment `step` long, turning sharply by up to `kink` radians at each joint.
static func _jag_line(rng: RandomNumberGenerator, from: Vector3, a: float, reach: float, step: float, kink: float) -> Array:
	var pts := [from]
	var p := from
	var d := 0.0
	while d < reach:
		var seg_len := step * rng.randf_range(0.7, 1.3)
		p += Vector3(cos(a), 0, sin(a)) * seg_len
		pts.append(p)
		d += seg_len
		a += rng.randf_range(-kink, kink)
	return pts


## Each fissure as a strip across it (five points: outer edge, raised lip, the depth, lip, edge) - UV.x 0..1 across,
## UV.y its distance from the impact (0..1 of the farthest) so they split outward together; wide at the impact,
## narrowing to a hairline.
static func _crack_mesh(lines: Array, w: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var far := 0.01
	for ln in lines:
		for p in ln:
			far = maxf(far, Vector2((p as Vector3).x, (p as Vector3).z).length())
	var xs := [0.0, 0.3, 0.5, 0.7, 1.0]
	var ys := [0.0, 0.004, -0.012, 0.004, 0.0]
	for ln in lines:
		var pts: Array = ln
		var nn := pts.size()
		if nn < 2:
			continue
		var start_r := Vector2((pts[0] as Vector3).x, (pts[0] as Vector3).z).length()
		var rows := []
		for i in nn:
			var p: Vector3 = pts[i]
			var dir: Vector3 = (pts[mini(i + 1, nn - 1)] as Vector3) - (pts[maxi(i - 1, 0)] as Vector3)
			dir.y = 0.0
			dir = dir.normalized()
			var side := Vector3(-dir.z, 0, dir.x)
			var taper := clampf(1.0 - Vector2(p.x, p.z).length() / far, 0.08, 1.0) * clampf(1.0 - 0.6 * float(i) / nn, 0.2, 1.0)
			var ww := w * taper * (1.0 if start_r < 0.05 else 0.6)
			var row := []
			for c in 5:
				row.append([p + side * (float(xs[c]) - 0.5) * ww + Vector3(0, float(ys[c]) * taper, 0), Vector2(float(xs[c]), Vector2(p.x, p.z).length() / far)])
			rows.append(row)
		for i in nn - 1:
			for c in 4:
				var a0: Array = rows[i][c]
				var a1: Array = rows[i][c + 1]
				var b0: Array = rows[i + 1][c]
				var b1: Array = rows[i + 1][c + 1]
				for v in [a0, a1, b1, a0, b1, b0]:
					st.set_uv(v[1])
					st.add_vertex(v[0])
	st.generate_normals()
	return st.commit()


# ================================================================ the sorcerer's sigils, as geometry of light
## Owner 2026-12-07: "Sorcerer spell effects have this nice geometry to them ... that look really good, but the only
## issue is that they look like images rather than energy. I'd like to reproduce those effects with the new engine
## where there is that geometry and 3D look." The client's pentagram (red / green) drawn on the ground round the caster
## and its nested star prisms (purple / green) standing round them - made of light: lines with a burning core and
## power running along them, drawn on, lying on the ground as it lies; prisms whose edges blaze and whose faces stream.
const MORE_RECIPES_6 := {
	"alb_redpenta_gat": "sigil_penta", "alb_grnpenta_gat": "sigil_penta",
	"alb_prpstar_gat": "sigil_star", "alb_grnstar_gat": "sigil_star"}
const SIGIL_COLORS := {"alb_redpenta_gat": Color(1.0, 0.18, 0.1), "alb_grnpenta_gat": Color(0.25, 1.0, 0.2),
		"alb_prpstar_gat": Color(0.6, 0.15, 1.0), "alb_grnstar_gat": Color(0.65, 1.0, 0.1)}


static func _run6(rec: String, c: Dictionary) -> Node3D:
	var col: Color = SIGIL_COLORS.get(c.folder, Color(1, 0.3, 0.2))
	match rec:
		"sigil_penta":                                  # (owner 2026-12-07: the smoky original's look, geometric)
			return _smoke_penta(c.root, c.on, c.k, SMOKE_TINTS.get(c.folder, col))
		"sigil_star":
			return _sigil_star(c.root, c.on, c.k, col)
	return _run7(rec, c)


static func _energy_mat(col: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("energy_line")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("noise", _texture("noise"))
	m.set_shader_parameter("fade", 0.0)
	m.set_shader_parameter("t", 0.0)
	return m


## The pentagram: its circle and its star, lines of light drawn on over the ground round the caster (each point dropped
## onto the terrain), turning slowly, sparks rising off its points, the ground lit; it burns, then fades.
static func _sigil_penta(root: Node, caster: Node3D, k: float, col: Color) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterSigilPenta"
	root.add_child(fx)
	fx.global_position = caster.global_position
	fx.life = 2.4
	var r := 0.95 * k
	var spin := Node3D.new()
	fx.add_child(spin)
	var paths := []
	var circle := PackedVector3Array()
	for i in 65:
		var a := TAU * i / 64.0
		circle.append(Vector3(cos(a), 0, sin(a)) * r)
	paths.append(circle)
	var inner := PackedVector3Array()
	for i in 49:
		var a := TAU * i / 48.0
		inner.append(Vector3(cos(a), 0, sin(a)) * r * 0.82)
	paths.append(inner)
	var star := PackedVector3Array()
	for i in 6:
		var a := -PI * 0.5 + TAU * (i * 2 % 5) / 5.0
		star.append(Vector3(cos(a), 0, sin(a)) * r * 0.82)
	paths.append(_subdivide(star, 0.08 * k))
	var base := fx.global_position
	for pi in paths.size():
		var pp: PackedVector3Array = paths[pi]
		for j in pp.size():
			var h := _ground_at(base.x + pp[j].x, base.z + pp[j].z, base.y)
			pp[j] = Vector3(pp[j].x, (h - base.y if not is_nan(h) else 0.0) + 0.05, pp[j].z)
		paths[pi] = pp                                  # (a packed array is a copy: put it back)
	var lines := MeshInstance3D.new()
	lines.mesh = _tube_mesh(paths, 0.07 * k)
	var m := _energy_mat(col)
	lines.material_override = m
	lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spin.add_child(lines)
	var tw := fx.create_tween()
	tw.tween_method(func(x: float): m.set_shader_parameter("fade", x), 0.0, 1.0, 0.1)
	tw.parallel().tween_method(func(x: float): m.set_shader_parameter("t", x), 0.0, 1.0, 0.45).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.9)
	tw.tween_method(func(x: float): m.set_shader_parameter("fade", x), 1.0, 0.0, 0.8).set_ease(Tween.EASE_IN)
	for i in 5:
		var a := -PI * 0.5 + TAU * i / 5.0
		var at := Vector3(cos(a), 0, sin(a)) * r * 0.82
		var h := _ground_at(base.x + at.x, base.z + at.z, base.y)
		at.y = (h - base.y if not is_nan(h) else 0.0) + 0.05
		var sp := _particles(fx, 14, 0.9, _glow_mat("spark", col.lightened(0.3), 3.0), 0.05 * k, false)
		var spm := sp.process_material as ParticleProcessMaterial
		spm.emission_sphere_radius = 0.05
		spm.emission_shape_offset = at
		spm.direction = Vector3.UP
		spm.spread = 15.0
		spm.initial_velocity_min = 0.8
		spm.initial_velocity_max = 1.6
		spm.gravity = Vector3(0, 0.5, 0)
		_delay_emit(sp, 0.35)
		fx.stop_after(sp, 1.2)
	var l := _light(fx, col, 2.5, 4.0 * k, 1.6, false)
	l.position = Vector3(0, 0.4, 0)
	return fx


## Nested star prisms (five points) - the client's crystal of light (owner 2026-12-07: lifetap's "goes up your body,
## i'd like it to emit outwards"; the sorcerer's ward should "still have something like the rainbow crystal"): crystals
## burst out of the caster one after another, spreading outward round them like a ward thrown up, turning against each
## other, their faces iridescent (the purple one shifting through the rainbow), and fade as they spread.
static func _sigil_star(root: Node, caster: Node3D, k: float, col: Color) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterSigilStar"
	fx.follow = caster
	root.add_child(fx)
	fx.global_position = caster.global_position
	fx.life = 2.0
	var rainbow := 1.0 if col.b > col.g else 0.0          # (the purple crystal: rainbow; the green one stays green)
	var sizes := [[0.42, 1.6], [0.56, 1.2], [0.6, 0.8]]
	for i in 3:
		var pr := MeshInstance3D.new()
		pr.mesh = _star_prism_mesh(5, float(sizes[i][0]) * k, float(sizes[i][0]) * 0.5 * k, float(sizes[i][1]) * k)
		var m := ShaderMaterial.new()
		m.shader = _shader("prism")
		m.set_shader_parameter("tint", col)
		m.set_shader_parameter("noise", _texture("noise"))
		m.set_shader_parameter("rainbow", rainbow)
		m.set_shader_parameter("fade", 0.0)
		pr.material_override = m
		pr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pr.scale = Vector3(0.35, 1.0, 0.35)
		fx.add_child(pr)
		var reach := 2.2 + 0.5 * i
		var tw := pr.create_tween()
		tw.tween_interval(0.12 * i)
		tw.tween_method(func(x: float): m.set_shader_parameter("fade", x), 0.0, 1.0, 0.15)
		tw.parallel().tween_property(pr, "scale", Vector3(reach, 1.0 - 0.25 * i, reach), 0.9).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		tw.parallel().tween_method(func(x: float): m.set_shader_parameter("fade", x), 1.0, 0.0, 0.75).set_delay(0.3).set_ease(Tween.EASE_IN)
		pr.create_tween().tween_property(pr, "rotation:y", (1.2 if i % 2 == 0 else -1.2), 1.4)
	var sp := _particles(fx, 40, 0.8, _star_mat(col.lightened(0.4), 4.0), 0.06 * k, true)
	var spm := sp.process_material as ParticleProcessMaterial
	spm.angle_min = 0.0
	spm.angle_max = 0.0
	spm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	spm.emission_ring_axis = Vector3.UP
	spm.emission_ring_radius = 0.4 * k
	spm.emission_ring_inner_radius = 0.3 * k
	spm.emission_ring_height = 1.2 * k
	spm.emission_shape_offset = Vector3(0, 0.6 * k, 0)
	spm.radial_velocity_min = 2.0
	spm.radial_velocity_max = 3.5
	spm.damping_min = 2.0
	spm.damping_max = 3.0
	spm.scale_curve = _curve([1.0, 0.8, 0.0])
	var l := _light(fx, col, 2.2, 3.5 * k, 1.2, false)
	l.position = Vector3(0, 0.8 * k, 0)
	return fx


static func _subdivide(pts: PackedVector3Array, step: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var n := maxi(1, int(ceil(a.distance_to(b) / step)))
		for j in n:
			out.append(a.lerp(b, float(j) / n))
	out.append(pts[pts.size() - 1])
	return out


## Lines of light along each path: two ribbons crossed (one lying flat, one standing) so they read as tubes from any
## side. UV.x across a ribbon, UV.y how far along its path (0..1).
static func _tube_mesh(paths: Array, w: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for pth in paths:
		var pp: PackedVector3Array = pth
		var total := 0.0
		for i in pp.size() - 1:
			total += pp[i].distance_to(pp[i + 1])
		if total <= 0.0:
			continue
		var run := 0.0
		for i in pp.size() - 1:
			var a := pp[i]
			var b := pp[i + 1]
			var d := (b - a)
			var seg := d.length()
			if seg <= 0.0:
				continue
			var dir := d / seg
			var flat := Vector3(-dir.z, 0, dir.x).normalized() * w * 0.5
			var up := Vector3.UP * w * 0.5
			var v0 := run / total
			var v1 := (run + seg) / total
			for side in [flat, up]:
				var sd: Vector3 = side
				st.set_uv(Vector2(0, v0)); st.add_vertex(a - sd)
				st.set_uv(Vector2(1, v0)); st.add_vertex(a + sd)
				st.set_uv(Vector2(1, v1)); st.add_vertex(b + sd)
				st.set_uv(Vector2(0, v0)); st.add_vertex(a - sd)
				st.set_uv(Vector2(1, v1)); st.add_vertex(b + sd)
				st.set_uv(Vector2(0, v1)); st.add_vertex(b - sd)
			run += seg
	return st.commit()


## A star prism: a star of n points (outer / inner radius) stood up h tall; UV.x counts its corners (whole numbers at
## each corner), UV.y up its height.
static func _star_prism_mesh(n: int, r_out: float, r_in: float, h: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ring := []
	for i in n * 2 + 1:
		var a := -PI * 0.5 + PI * i / n
		var r := r_out if i % 2 == 0 else r_in
		ring.append(Vector3(cos(a) * r, 0, sin(a) * r))
	for i in n * 2:
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[i + 1]
		var u0 := float(i)
		var u1 := float(i + 1)
		st.set_uv(Vector2(u0, 0)); st.add_vertex(a)
		st.set_uv(Vector2(u1, 0)); st.add_vertex(b)
		st.set_uv(Vector2(u1, 1)); st.add_vertex(b + Vector3(0, h, 0))
		st.set_uv(Vector2(u0, 0)); st.add_vertex(a)
		st.set_uv(Vector2(u1, 1)); st.add_vertex(b + Vector3(0, h, 0))
		st.set_uv(Vector2(u0, 1)); st.add_vertex(a + Vector3(0, h, 0))
	st.generate_normals()                               # (the faces' rim glow reads their facing)
	return st.commit()


# ================================================================ weapon effects, remastered (item glows, flames, frost ...)
## Owner 2026-12-07: "can we remaster the effects themselves? So a flaming sword looks like a flame?" Every weapon effect
## (content/weapons/weapon_effects.json: the u_* / m_* / b_* item effect NIFs) is sorted by its name into a kind and a
## colour and made again on the weapon itself - born over its blade / head (WeaponModels' points), flying free in the
## world so it trails a swing:
##   flame     fire licking off the blade, embers dropping off it, (firesmk) smoke, (firesprk) more sparks
##   glow      a light hugging the weapon's own shape (its meshes again, swollen a little, glowing at the edges, slowly
##             breathing) and a few motes drifting off
##   frost     a cold blue sheen, mist rolling off and sinking, ice glints
##   electric  a flickering blue-white sheen and sparks spitting off in bursts
##   poison    a sickly green sheen and drops falling off it
##   blood     dark red drops falling off it
##   shadow    black smoke curling off it
## WeaponModels.add_effect uses this in place of the NIF (remastered lighting on); null: not one of ours.
const WEAPON_TOKENS := [["redblubm", Color(0.7, 0.3, 1.0)], ["bluorn", Color(0.35, 0.55, 1.0)], ["ornprp", Color(0.85, 0.35, 1.0)],
		["iceblu", Color(0.55, 0.85, 1.0)], ["evilgrn", Color(0.35, 1.0, 0.2)], ["evlgrn", Color(0.35, 1.0, 0.2)],
		["evilred", Color(1.0, 0.12, 0.08)], ["mana", Color(0.35, 0.6, 1.0)], ["gld", Color(1.0, 0.78, 0.3)],
		["slv", Color(0.85, 0.9, 1.0)], ["prp", Color(0.7, 0.25, 1.0)], ["grn", Color(0.3, 1.0, 0.3)],
		["blu", Color(0.3, 0.55, 1.0)], ["red", Color(1.0, 0.2, 0.1)], ["hot", Color(1.0, 0.6, 0.25)]]


static func weapon_kind(folder: String) -> Array:
	var kind := ""
	for w in [["flam", "flame"], ["fire", "flame"], ["cold", "frost"], ["ice", "frost"], ["electric", "electric"],
			["poison", "poison"], ["evlgrn", "poison"], ["evilgrn", "poison"], ["redbld", "blood"], ["black", "shadow"],
			["evilred", "shadow"], ["glow", "glow"], ["beam", "glow"], ["hot", "glow"], ["mana", "glow"], ["orn", "glow"],
			["iceblu", "frost"]]:
		if folder.contains(String(w[0])):
			kind = String(w[1])
			break
	if kind == "":
		return []
	var col := Color(1.0, 0.5, 0.15)
	if kind == "frost":
		col = Color(0.6, 0.85, 1.0)
	elif kind == "electric":
		col = Color(0.6, 0.75, 1.0)
	elif kind == "poison":
		col = Color(0.35, 1.0, 0.2)
	elif kind == "blood":
		col = Color(0.6, 0.02, 0.02)
	elif kind == "shadow":
		col = Color(0.25, 0.05, 0.35) if folder.contains("black") else Color(0.5, 0.04, 0.03)
	if kind in ["glow", "flame"]:
		for t in WEAPON_TOKENS:
			if folder.contains(String(t[0])) and not (kind == "flame" and String(t[0]) == "hot"):
				col = t[1]
				break
	return [kind, col]


## The weapon effect for the item effect at path on holder (a WeaponModels.make holder), its sparks born at pts (the
## blade's surface, in the holder's frame); null when the effect is not one of ours. Built once the caller has sized it.
static func make_weapon(holder: Node3D, path: String, pts: PackedVector3Array) -> Node3D:
	var folder := path.get_base_dir().get_file()
	var kc := weapon_kind(folder)
	if kc.is_empty() or pts.is_empty():
		return null
	var hn := String(holder.name)
	if hn.begins_with("Weapon_") and int(WeaponModels.info(int(hn.trim_prefix("Weapon_"))).get("shield", 0)) != 0:
		return null                                           # (a shield's beam of light: the client's own)
	var fx := Node3D.new()
	fx.name = "WeaponEffect"
	fx.set_meta("remastered", String(kc[0]))
	holder.add_child(fx)
	_weapon_build.call_deferred(holder, fx, String(kc[0]), kc[1], pts, folder)
	return fx


static func _weapon_build(holder: Node3D, fx: Node3D, kind: String, col: Color, pts: PackedVector3Array, folder: String) -> void:
	if not is_instance_valid(fx) or not fx.is_inside_tree():
		return
	var style := fx.name == "StyleGlow"                        # (a combat style's flash - StyleTrail: a coloured glow, never a void or drips)
	if style and kind in ["shadow", "poison", "blood", "electric"]:
		kind = "glow"
		col = Color(1.0, 0.15, 0.1) if folder.contains("red") else col.lightened(0.2)
	if fx.has_meta("tint"):                                   # (a style's glow in the style's colour - StyleTrail)
		var t: Color = fx.get_meta("tint")
		var top := maxf(t.r, maxf(t.g, t.b))
		if top > 0.0:
			col = Color(t.r / top, t.g / top, t.b / top)
	var m_per := fx.global_basis.get_scale().x                # metres per unit of the effect's own frame
	if m_per <= 0.0:
		return
	var inv := fx.transform.affine_inverse()
	var reach := 0.0
	for p in pts:
		reach = maxf(reach, p.length())
	# the business end: past the grip on a sword or axe; only the head of a polearm or a staff (its long haft stays bare)
	var head := 0.22
	var hn := String(holder.name)
	if hn.begins_with("Weapon_"):
		var winfo := WeaponModels.info(int(hn.trim_prefix("Weapon_")))
		if int(winfo.get("stance", 0)) in [3, 4]:
			head = 0.7
	var local := PackedVector3Array()
	for p in pts:
		if head < 0.5 or p.length() >= reach * (head - 0.05):
			local.append(inv * p)
	if local.is_empty():
		return
	fx.set_meta("head", head)
	var img := Image.create(local.size(), 1, false, Image.FORMAT_RGBF)
	for i in local.size():
		img.set_pixel(i, 0, Color(local[i].x, local[i].y, local[i].z))
	var ptex := ImageTexture.create_from_image(img)
	var u := 1.0 / m_per                                      # (one metre in the effect's frame)
	var mid := Vector3.ZERO
	for q in local:
		mid += q
	mid /= float(local.size())
	var l := OmniLight3D.new()
	l.name = "FxLight"                                        # (StyleTrail fades the lights it finds by this name)
	l.position = mid
	l.light_color = col if kind != "shadow" and kind != "blood" else col.lightened(0.2)
	l.light_energy = 0.0 if kind in ["shadow", "blood"] else (0.5 if kind == "flame" else (0.18 if kind == "poison" else 0.3))
	l.omni_range = 2.5
	l.shadow_enabled = false
	fx.add_child(l)
	if kind == "flame":
		l.create_tween().set_loops(0).tween_method(func(x: float):
			# (left alone on a style's glow: StyleTrail fades that light itself)
			if is_instance_valid(l) and is_instance_valid(fx) and fx.name != "StyleGlow":
				l.light_energy = (0.45 + 0.15 * sin(x * 13.0) * sin(x * 7.3)) * (0.35 if l.has_meta("dim") else 1.0), 0.0, 60.0, 60.0)
	match kind:
		"flame":
			var fl := _weapon_particles(fx, ptex, local.size(), 56, 0.45, _wflame_mat(col), 0.11)
			var fpm := fl.process_material as ParticleProcessMaterial
			fpm.gravity = Vector3(0, 2.6, 0)               # (world up: flames rise off it whatever its angle)
			fpm.initial_velocity_min = 0.0
			fpm.initial_velocity_max = 0.15 * u
			fpm.scale_curve = _curve([0.5, 1.0, 0.35])
			var em := _weapon_particles(fx, ptex, local.size(), 10 if not folder.contains("sprk") else 26, 0.8,
					_glow_mat("spark", col.lightened(0.3), 3.0), 0.018)
			var emm := em.process_material as ParticleProcessMaterial
			emm.gravity = Vector3(0, -3.0, 0)
			emm.initial_velocity_min = 0.2 * u
			emm.initial_velocity_max = 0.8 * u
			emm.spread = 180.0
			if folder.contains("smk"):
				var sm := _weapon_particles(fx, ptex, local.size(), 16, 1.4, _smoke_dark_mat(Color(0.12, 0.1, 0.09)), 0.14)
				(sm.process_material as ParticleProcessMaterial).gravity = Vector3(0, 0.9, 0)
		"glow":
			_weapon_shell(holder, fx, col, 1.9 if style else 1.2, 0.012 * u, reach)
			var mo := _weapon_particles(fx, ptex, local.size(), 30 if style else 22, 0.6 if style else 1.0,
					_glow_mat("spark", col.lightened(0.25), 3.0), 0.035)
			(mo.process_material as ParticleProcessMaterial).gravity = Vector3(0, 0.25, 0)
		"frost":
			_weapon_shell(holder, fx, col, 0.9, 0.01 * u, reach)
			var mist := _weapon_particles(fx, ptex, local.size(), 24, 1.4, _glow_mat("smoke", Color(0.75, 0.9, 1.0), 0.6), 0.15)
			var mm := mist.process_material as ParticleProcessMaterial
			mm.gravity = Vector3(0, -0.45, 0)               # (cold sinks)
			mm.scale_curve = _curve([0.4, 1.0, 1.5])
			mm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.6), Color(1, 1, 1, 0.0)])
			_weapon_particles(fx, ptex, local.size(), 16, 0.7, _star_mat(Color(0.85, 0.95, 1.0), 4.0), 0.05)
		"electric":
			# (owner 2026-12-07: the flicker "looked like it was blinking ... perhaps it could be arcs that travel up the
			# blade / around the business end"): a steady blue glow, and little arcs crawling over the blade's own surface
			_weapon_shell(holder, fx, Color(0.4, 0.6, 1.0), 0.45, 0.01 * u, reach)
			var arcs := WeaponArcs.new()
			arcs.pts = local
			arcs.u = u
			arcs.col = Color(0.5, 0.7, 1.0)
			fx.add_child(arcs)
			var sp := _weapon_particles(fx, ptex, local.size(), 14, 0.22, _glow_mat("spark", Color(0.8, 0.9, 1.0), 4.0), 0.03)
			var spm := sp.process_material as ParticleProcessMaterial
			spm.spread = 180.0
			spm.initial_velocity_min = 0.6 * u
			spm.initial_velocity_max = 1.4 * u
		"poison", "blood":
			if kind == "poison":
				_weapon_shell(holder, fx, col, 0.8, 0.01 * u, reach)
			var dr := _weapon_particles(fx, ptex, local.size(), 12, 0.9, _glow_mat("soft", col, 2.0 if kind == "poison" else 1.0), 0.04)
			var dpm := dr.process_material as ParticleProcessMaterial
			dpm.gravity = Vector3(0, -6.0, 0)
			dpm.scale_min = 0.6
			dpm.scale_max = 1.2
			if kind == "poison":
				var hz := _weapon_particles(fx, ptex, local.size(), 8, 1.2, _glow_mat("smoke", col.darkened(0.3), 0.35), 0.1)
				(hz.process_material as ParticleProcessMaterial).gravity = Vector3(0, -0.1, 0)
		"shadow":
			# (owner: not dark clouds - "a void shading / darkening with a tight dark glow"): the business end swallowed
			# into near-black with a faint violet edge, a thin dark aura hugging it
			_weapon_shell(holder, fx, col if folder.contains("red") else Color(0.45, 0.15, 0.7), 1.0, 0.004 * u, reach, 0.0, "wvoid")
			# (owner: "a bit more of a glow ... as if it has an evil aura"): a violet aura glowing round the dark blade,
			# slowly breathing, and a few dim motes drifting off it
			var aura_col := Color(0.9, 0.12, 0.08) if folder.contains("red") else Color(0.55, 0.15, 1.0)
			var aura := _weapon_shell(holder, fx, aura_col, 1.8, 0.03 * u, reach)
			for i in aura.get_child_count():
				var am := (aura.get_child(i) as MeshInstance3D).material_override as ShaderMaterial
				if i % 2 == 0:
					aura.get_child(i).queue_free()           # (the halos only - the blade itself stays swallowed)
				else:
					am.set_shader_parameter("halo", 2.0)
					am.set_shader_parameter("grow", float(am.get_shader_parameter("grow")) * 1.6)
			var glow2 := _weapon_particles(fx, ptex, local.size(), 80, 0.18, _glow_mat("soft", aura_col, 1.2), 0.09)    # (short-lived: it hugs the blade, a brief smear on a swing)
			var gpm2 := glow2.process_material as ParticleProcessMaterial
			gpm2.gravity = Vector3.ZERO
			gpm2.scale_curve = _curve([0.6, 1.0, 0.8])
			gpm2.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.7), Color(1, 1, 1, 0.0)])
			var mo2 := _weapon_particles(fx, ptex, local.size(), 12, 1.3, _glow_mat("spark", aura_col, 1.6), 0.025)
			var mpm2 := mo2.process_material as ParticleProcessMaterial
			mpm2.gravity = Vector3(0, 0.35, 0)
			mpm2.scale_curve = _curve([0.4, 1.0, 0.0])

	if fx.has_meta("dim"):                                    # (the heavy attack's charge: subtler - Player.charge_glow)
		var dim := float(fx.get_meta("dim"))
		for g in fx.find_children("*", "GeometryInstance3D", true, false):
			(g as GeometryInstance3D).transparency = maxf((g as GeometryInstance3D).transparency, dim)
		for lt in fx.find_children("FxLight*", "OmniLight3D", true, false):
			lt.set_meta("dim", true)
			(lt as OmniLight3D).light_energy *= 0.35

## Particles born at the blade's points (the effect's own frame), loose in the world so they trail a swing. (Their size
## and the gravity are in metres - the world's; their speeds in the effect's own frame.)
static func _weapon_particles(fx: Node3D, ptex: Texture2D, n: int, amount: int, life: float, mat: Material, size: float) -> GPUParticles3D:
	var p := _particles(fx, amount, life, mat, size, false)
	p.visibility_aabb = AABB(Vector3(-200, -200, -200), Vector3(400, 400, 400))
	var pm := p.process_material as ParticleProcessMaterial
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINTS
	pm.emission_point_texture = ptex
	pm.emission_point_count = n
	pm.initial_velocity_min = 0.0
	pm.initial_velocity_max = 0.0
	pm.color = Color.WHITE
	return p


static func _wflame_mat(col: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("wflame")
	m.set_shader_parameter("noise", _texture("noise"))
	m.set_shader_parameter("tint", col)
	return m


## The light hugging the weapon: each of its meshes drawn again with a glowing edge, swollen by `grow` along its
## normals, only past the grip (the business end), slowly breathing.
static func _weapon_shell(holder: Node3D, fx: Node3D, col: Color, energy: float, grow: float, reach: float, flick := 0.0, shader := "wshell") -> Node3D:
	var weapon := holder.get_child(0) as Node3D
	var shell := Node3D.new()
	shell.name = "Shell"
	fx.add_child(shell)
	if weapon == null:
		return shell
	var to_fx := fx.transform.affine_inverse()
	for n in weapon.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		var cp := MeshInstance3D.new()
		cp.mesh = mi.mesh
		var rel := WeaponModels._rel(mi, holder)
		cp.transform = to_fx * rel
		var m := ShaderMaterial.new()
		m.shader = _shader(shader)
		m.set_shader_parameter("tint", col)
		m.set_shader_parameter("energy", energy)
		m.set_shader_parameter("grow", grow / maxf(rel.basis.get_scale().x, 0.0001) * fx.scale.x)
		m.set_shader_parameter("to_holder", rel)
		var head := float(fx.get_meta("head", 0.22))
		m.set_shader_parameter("cut0", reach * head)
		m.set_shader_parameter("cut1", reach * (head + (0.16 if head < 0.5 else 0.12)))
		m.set_shader_parameter("flicker", flick)
		if shader == "wvoid":
			m.render_priority = 2                            # (the swallowed blade drawn over its own aura)
		cp.material_override = m
		cp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shell.add_child(cp)
		var hp := cp.duplicate() as MeshInstance3D                # the halo round it
		var hm := m.duplicate() as ShaderMaterial
		hm.set_shader_parameter("halo", 1.0)
		hm.render_priority = 0
		hm.set_shader_parameter("grow", grow * (3.5 if shader == "wshell" else 5.0) / maxf(rel.basis.get_scale().x, 0.0001) * fx.scale.x)
		hp.material_override = hm
		shell.add_child(hp)
	return shell


## Little lightning arcs crawling over a weapon: every few frames two or three jagged sparks jump between nearby points of
## its surface (pts, the effect's own frame; u = one metre in it), drawn as thin ribbons turned to the camera.
class WeaponArcs extends MeshInstance3D:
	var pts := PackedVector3Array()
	var u := 1.0
	var col := Color(0.75, 0.85, 1.0)
	var _im := ImmediateMesh.new()
	var _next := 0.0
	var _rng := RandomNumberGenerator.new()

	func _ready() -> void:
		mesh = _im
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.vertex_color_use_as_albedo = true
		m.disable_fog = true
		m.no_depth_test = false
		material_override = m
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		extra_cull_margin = 4.0
		_rng.randomize()

	func _process(dt: float) -> void:
		_next -= dt
		if _next > 0.0 or pts.size() < 2:
			return
		_next = _rng.randf_range(0.05, 0.09)
		_im.clear_surfaces()
		var cam := get_viewport().get_camera_3d()
		if cam == null or not visible:
			return
		var eye := global_transform.affine_inverse() * cam.global_position
		var lines := []
		for k in _rng.randi_range(4, 6):
			var a := pts[_rng.randi() % pts.size()]
			var b := a
			for tries in 12:                                 # (another point a hand's breadth away, further along)
				var c := pts[_rng.randi() % pts.size()]
				var d := a.distance_to(c)
				if d > 0.035 * u and d < 0.15 * u:
					b = c
					break
			if b == a:
				continue
			var line := [a]
			var segs := 7
			for i in range(1, segs):
				var q := a.lerp(b, float(i) / segs)
				q += Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * 0.01 * u
				line.append(q)
			line.append(b)
			lines.append(line)
		if lines.is_empty():
			return
		_im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		for line in lines:
			for pass_i in 2:                                  # a soft blue glow, then the thin white-hot core
				var w := (0.008 if pass_i == 0 else 0.0022) * u
				var c0 := (col * 0.35) if pass_i == 0 else Color(0.85, 0.92, 1.0) * _rng.randf_range(2.0, 3.0)
				for i in line.size() - 1:
					var p0: Vector3 = line[i]
					var p1: Vector3 = line[i + 1]
					var side := (p1 - p0).cross(eye - p0).normalized() * w
					for v in [p0 - side, p0 + side, p1 + side, p0 - side, p1 + side, p1 - side]:
						_im.surface_set_color(c0)
						_im.surface_add_vertex(v)
		_im.surface_end()


# ================================================================ the buff auras: swirls, scintillations, shafts, rings
## Owner 2026-12-07 ("go ahead and start on the still to do list"; of the client's buildups: "do what we can to make
## them very similar. I've always liked those effects!"). The many small buff and debuff effects - the coloured swirls,
## rings and spirals round a body, the scintillating star flares, the shafts of light, the bubbles - each made again in
## its own shape and colour, as light: rings of light that orbit and trail, a column of streaming light, flares that
## bloom and twinkle, a glassy shimmering bubble. Held as long as the client holds it (SpellFx releases it).
##   triswirl  a column of light with rings sweeping round it      (Beautified Remedy, Chant of Endurance)
##   rings     big rings of light swirling round the body           (Chant of Resilience)
##   scint     star flares blooming over the head and hands, glitter (Clear Mind, Solidarity of Mind)
##   twinkle   a flare over the head, glitter at the feet           (Quicken Golem, Mind Ward, Song of Renewal)
##   column    a column of streaming light                          (Gift of the Heavens, the cylinder wards)
##   rise      a glow at the feet, sparkles spiralling up           (Comprehension of Power, Improve Dexterity)
##   atom      rings orbiting the chest like an atom's              (Spirit of Melee)
##   spiral    rings winding down round the body                    (Constricting Field / Jolt, Body Lock)
##   feet      a ring of light whirling round the feet              (Celerity)
##   bubble    a glassy shimmering sphere                           (Buffer of Earth, Barrier of Sound)
const MORE_RECIPES_7 := {
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	"alb_windswirl1_hit": "dust_devil"}
const AURA_COLORS := {"sphereshield": Color(0.8, 0.78, 0.55), "alb_min_cst": Color(0.45, 0.65, 1.0),
		"leaping": Color(0.5, 0.7, 1.0), "healsprinkle_hit": Color(0.6, 0.85, 1.0), "blushafts_hit": Color(0.6, 0.45, 1.0),
		"blutriswirl_hit": Color(0.6, 0.5, 1.0), "pwrcylshld_hit": Color(0.55, 0.75, 1.0),
		"pwrcylshld1s_hit": Color(0.55, 0.75, 1.0), "pwrcylshld10s_hit": Color(0.55, 0.75, 1.0),
		"haste": Color(1.0, 0.82, 0.4), "heal": Color(0.75, 0.88, 1.0), "blesshalo": Color(1.0, 0.85, 0.45),
		"bluflask_sfx": Color(0.5, 0.7, 1.0), "grnflask_sfx": Color(0.5, 1.0, 0.45), "dewdrop1_hit": Color(1.0, 0.85, 0.4),
		"hib_mesmer1_hit": Color(0.6, 0.75, 1.0), "hib_mesmer2_hit": Color(1.0, 0.9, 0.7), "manabrn_sfx": Color(0.45, 0.6, 1.0),
		"burstaura_holy1": Color(1.0, 0.85, 0.45), "burstaura_holy2": Color(0.7, 0.85, 1.0),
		"burstaura_holy3": Color(0.85, 0.6, 1.0), "alb_palgrpheal_hit": Color(1.0, 0.9, 0.6),
		"alb_palslfdefense_hit": Color(1.0, 0.82, 0.4), "alb_palgrpdefense_hit": Color(1.0, 0.82, 0.4),
		"alb_palgrpstrength_hit": Color(1.0, 0.7, 0.3), "alb_minmove_pls": Color(0.5, 0.7, 1.0),
		"mid_wpnclash1_hit": Color(0.4, 0.5, 1.0), "mid_wpnclash2_hit": Color(0.85, 0.9, 1.0),
		"skullswirl_hit": Color(0.35, 0.45, 1.0), "mid_nightmist1_hit": Color(0.4, 0.55, 1.0),
		"twnksphere2_hit": Color(0.55, 0.95, 0.4), "lifetap_fireface1": Color(1.0, 0.45, 0.12), "mid_runering_hit": Color(0.45, 0.6, 1.0),
		"alb_mincom_pls": Color(1.0, 0.6, 0.25), "voidbrn_sfx": Color(0.7, 0.2, 1.0), "aura_waves4s_red": Color(1.0, 0.3, 0.15),
		"aura_waves4s_blu": Color(0.4, 0.55, 1.0), "zapsphere_hit": Color(0.5, 0.7, 1.0), "alb_clumsy_hit": Color(1.0, 0.55, 0.25),
		"alb_uncoord_hit": Color(1.0, 0.55, 0.25), "ringfire1_hit": Color(1.0, 0.5, 0.15), "flameswirl": Color(1.0, 0.5, 0.15),
		"alb_firesplash_hit": Color(1.0, 0.5, 0.15), "hib_msurge3_hit": Color(0.9, 0.93, 1.0),
		"hib_msurge_gat": Color(0.5, 0.65, 1.0),
		"mid_strbuff1_hit": Color(0.45, 0.62, 1.0), "bless1": Color(0.55, 0.75, 1.0), "healing": Color(0.9, 0.93, 1.0),
		"evilfire_hit": Color(1.0, 0.2, 0.06), "hib_mbuff1_hit": Color(1.0, 0.5, 0.18), "redsplash_hit": Color(1.0, 0.45, 0.15)}


static func _aura_color(folder: String) -> Color:
	if AURA_COLORS.has(folder):
		return AURA_COLORS[folder]
	for t in [["slv", Color(0.88, 0.92, 1.0)], ["gld", Color(1.0, 0.78, 0.35)], ["red", Color(1.0, 0.25, 0.12)],
			["grn", Color(0.45, 1.0, 0.3)], ["blu", Color(0.45, 0.6, 1.0)], ["prp", Color(0.7, 0.35, 1.0)],
			["col", Color(0.9, 0.85, 1.0)], ["rnbw", Color(0.95, 0.9, 1.0)]]:
		if folder.begins_with(String(t[0])):
			return t[1]
	return _name_color(folder)


static func _run7(rec: String, c: Dictionary) -> Node3D:
	if not rec.begins_with("aura_"):
		return _run8(rec, c)
	return _aura(c.root, c.on, c.k, rec.trim_prefix("aura_"), _aura_color(String(c.folder)), String(c.folder))


static func _aura(root: Node, target: Node3D, k: float, style: String, col: Color, folder: String) -> Node3D:
	var fx := RFX.new()
	fx.name = "RemasterAura_" + style
	fx.follow = target
	root.add_child(fx)
	fx.global_position = target.global_position
	fx.life = -1.0                                            # (held: SpellFx releases it - its own duration, or the cast's)
	var h := clampf((SpellFx.aim_point(target).y - target.global_position.y) / 0.62, 0.8, 4.0)
	var rainbow := folder.begins_with("col") or folder.begins_with("rnbw")
	match style:
		"triswirl":
			_aura_column(fx, col, 0.42 * k, h * 1.15, 0.8)
			for i in 3:
				_aura_ring(fx, _hue(col, i, rainbow), 0.62 * k, 0.05 * k, Vector3(0, h * (0.3 + 0.2 * i), 0),
						Vector3(randf_range(0.35, 0.7), randf() * TAU, 0), 1.4 + 0.3 * i, 0.55, 0.12 * i)
			_aura_glitter(fx, col, k, h, 24)
		"rings":
			for i in 4:
				_aura_ring(fx, _hue(col, i, rainbow), (0.7 + 0.12 * i) * k, 0.07 * k, Vector3(0, h * (0.35 + 0.12 * i), 0),
						Vector3(randf_range(0.3, 0.9), randf() * TAU, 0), 1.1 + 0.25 * i, 0.5, 0.08 * i, true)
			_aura_glitter(fx, col, k, h, 20)
		"scint":
			var fl := _particles(fx, 9, 0.6, _star_mat(col.lightened(0.3), 6.0), 0.5 * k, false)
			var fpm := fl.process_material as ParticleProcessMaterial
			fpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
			fpm.emission_box_extents = Vector3(0.35 * k, h * 0.25, 0.35 * k)
			fpm.emission_shape_offset = Vector3(0, h * 0.72, 0)
			fpm.angle_min = 0.0
			fpm.angle_max = 0.0
			fpm.scale_curve = _curve([0.0, 1.0, 0.0])
			fl.local_coords = true
			_aura_glitter(fx, col, k, h, 40)
			if rainbow:
				fpm.hue_variation_min = -0.5
				fpm.hue_variation_max = 0.5
		"twinkle":
			var star := _billboard(fx, _star_mat(col.lightened(0.25), 6.0), 0.7 * k)
			star.position = Vector3(0, h * 1.02, 0)
			fx.fade_with(star)
			star.create_tween().set_loops(0).tween_method(func(x: float):
				if is_instance_valid(star):
					star.scale = Vector3.ONE * (0.7 + 0.35 * sin(x * 9.0) * sin(x * 3.7)), 0.0, 60.0, 60.0)
			var gl := _particles(fx, 30, 0.9, _star_mat(col, 4.0), 0.06 * k, false)
			var gpm := gl.process_material as ParticleProcessMaterial
			gpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
			gpm.emission_ring_axis = Vector3.UP
			gpm.emission_ring_radius = 0.4 * k
			gpm.emission_ring_inner_radius = 0.1 * k
			gpm.emission_ring_height = 0.05
			gpm.emission_shape_offset = Vector3(0, 0.08, 0)
			gpm.gravity = Vector3(0, 0.5, 0)
			gpm.scale_curve = _curve([0.0, 1.0, 0.0])
			gl.local_coords = true
			_ground_pool(fx, col, 0.6 * k, 2.4)
		"column":
			_aura_column(fx, col, 0.45 * k, h * 1.25, 1.0)
			_aura_glitter(fx, col, k, h, 18)
		"rise":
			_ground_pool(fx, col, 0.75 * k, 2.6)
			var sp := _particles(fx, 60, 1.3, _star_mat(col.lightened(0.2), 5.0), 0.08 * k, false)
			var spm := sp.process_material as ParticleProcessMaterial
			spm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
			spm.emission_ring_axis = Vector3.UP
			spm.emission_ring_radius = 0.45 * k
			spm.emission_ring_inner_radius = 0.35 * k
			spm.emission_ring_height = 0.05
			spm.gravity = Vector3(0, 1.6 * h / 1.8, 0)
			spm.tangential_accel_min = 2.5
			spm.tangential_accel_max = 3.5
			spm.scale_curve = _curve([0.2, 1.0, 0.0])
			sp.local_coords = true
		"atom":
			var c0 := Vector3(0, h * 0.62, 0)
			for i in 3:
				_aura_ring(fx, col.lightened(0.15 * i), 0.5 * k, 0.035 * k, c0, Vector3(1.1, TAU / 3.0 * i, 0), 2.4, 0.45, 0.05 * i)
			var core := _billboard(fx, _orb_mat(col, 2.5, false), 0.35 * k)
			core.position = c0
			fx.fade_with(core)
		"spiral":
			for i in 3:
				var r := _aura_ring(fx, col, 0.5 * k, 0.05 * k, Vector3(0, h * 1.05, 0), Vector3(0.25, randf() * TAU, 0),
						1.6, 0.8, 0.25 * i)
				var tw := r.create_tween().set_loops(0)
				tw.tween_interval(0.25 * i)
				tw.tween_property(r, "position:y", 0.1, 1.1).from(h * 1.05).set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_SINE)
				tw.tween_property(r, "position:y", h * 1.05, 0.0)
			_aura_glitter(fx, col, k, h, 16)
		"feet":
			_aura_ring(fx, col, 0.42 * k, 0.06 * k, Vector3(0, 0.15, 0), Vector3(0.12, 0, 0), 2.2, 0.7, 0.0)
			_aura_ring(fx, col.lightened(0.2), 0.32 * k, 0.04 * k, Vector3(0, 0.35, 0), Vector3(-0.15, 1.0, 0), -2.6, 0.6, 0.1)
			var em := _particles(fx, 24, 0.6, _glow_mat("spark", col.lightened(0.3), 3.0), 0.05 * k, false)
			var epm := em.process_material as ParticleProcessMaterial
			epm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
			epm.emission_ring_axis = Vector3.UP
			epm.emission_ring_radius = 0.42 * k
			epm.emission_ring_inner_radius = 0.3 * k
			epm.emission_ring_height = 0.05
			epm.emission_shape_offset = Vector3(0, 0.15, 0)
			epm.gravity = Vector3(0, 0.8, 0)
		"bubble":
			var b := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.95 * k
			sm.height = 1.9 * k
			sm.radial_segments = 40
			sm.rings = 20
			b.mesh = sm
			var bm := ShaderMaterial.new()
			bm.shader = _shader("aura_bubble")
			bm.set_shader_parameter("tint", col)
			bm.set_shader_parameter("noise", _texture("noise"))
			bm.set_shader_parameter("fade", 1.0)
			b.material_override = bm
			b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			b.position = Vector3(0, h * 0.52, 0)
			b.scale = Vector3.ONE * 0.2
			fx.add_child(b)
			fx.fade_with(b)
			b.create_tween().tween_property(b, "scale", Vector3.ONE, 0.35).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
			_aura_glitter(fx, col, k, h, 16)
		"glitter":
			_aura_glitter(fx, col, k, h, 60)
			_ground_pool(fx, col, 0.6 * k, 2.2)
		"evilfire":                                           # dark smoke boiling off the chest, red embers in it
			var c1 := Vector3(0, h * 0.62, 0)
			var sm := _smoke(fx, 34, 1.2, Color(0.07, 0.03, 0.03), 0.55 * k, false)
			var smp := sm.process_material as ParticleProcessMaterial
			smp.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			smp.emission_sphere_radius = 0.22 * k
			smp.emission_shape_offset = c1
			smp.gravity = Vector3(0, 0.7, 0)
			smp.scale_curve = _curve([0.4, 1.0, 1.3])
			sm.local_coords = true
			var em := _sparks(fx, col, 22, 0.7, false)
			var emp := em.process_material as ParticleProcessMaterial
			emp.emission_shape_offset = c1
			emp.direction = Vector3.UP
			emp.spread = 35.0
			emp.initial_velocity_min = 0.3
			emp.initial_velocity_max = 1.0
			emp.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			emp.emission_sphere_radius = 0.25 * k
			emp.gravity = Vector3(0, 0.6, 0)
			var core := _billboard(fx, _orb_mat(col, 2.2, true), 0.4 * k)
			core.position = c1
			fx.fade_with(core)
		"halo":                                               # rings of power spreading out round the waist, one after another
			for i in 4:
				var rp := _aura_ring(fx, col, 0.4 * k, 0.035 * k, Vector3(0, h * 0.5, 0), Vector3.ZERO, 0.6, 1.0, 0.25 * i)
				var rt := rp.create_tween().set_loops(0)
				rt.tween_interval(0.25 * i)
				rt.tween_property(rp, "scale", Vector3.ONE * 2.6, 1.0).from(Vector3.ONE * 0.6).set_ease(Tween.EASE_OUT)
				var hm := (rp.get_child(0).get_child(0) as MeshInstance3D).material_override as ShaderMaterial
				rt.parallel().tween_method(func(x: float): hm.set_shader_parameter("fade", x), 1.0, 0.0, 1.0)
			_aura_glitter(fx, col, k, h, 14)
		"splash":                                             # a wave of light thrown out over the ground from their feet
			_wave_wall(fx, col, 0.3 * k, 2.6 * k, 0.45 * k, 1.4)
			_wave_wall(fx, col.lightened(0.2), 0.2 * k, 1.8 * k, 0.3 * k, 1.2, 0.25)
			_ground_pool(fx, col, 1.1 * k, 1.8)
			var sp2 := _sparks(fx, col.lightened(0.3), 40, 0.8, true)
			var sp2m := sp2.process_material as ParticleProcessMaterial
			sp2m.direction = Vector3.UP
			sp2m.spread = 70.0
			sp2m.initial_velocity_min = 2.0
			sp2m.initial_velocity_max = 4.5
			sp2m.gravity = Vector3(0, -6.0, 0)
	var l := _light(fx, col, 1.1, 3.5 * k, 0.0, false)
	l.position = Vector3(0, h * 0.6, 0)
	fx.fade_light(l)
	return fx


static func _hue(col: Color, i: int, rainbow: bool) -> Color:
	if not rainbow:
		return col
	return Color.from_hsv(fmod(0.0 + 0.3 * i, 1.0), 0.55, 1.0)


## A ring of light round the body: a thin torus seen as an arc - bright at its head, its tail trailing off - tilted
## (tilt: x the lean, y which way), turning round at spin turns a second, drawn on after delay; it fades with the effect.
static func _aura_ring(fx: RFX, col: Color, r: float, w: float, at: Vector3, tilt: Vector3, spin: float, arc: float,
		delay: float, grow := false, parent: Node3D = null) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = at
	pivot.rotation = Vector3(0, tilt.y, 0)
	(parent if parent else fx).add_child(pivot)
	var lean := Node3D.new()
	lean.rotation = Vector3(tilt.x, 0, 0)
	pivot.add_child(lean)
	var ring := MeshInstance3D.new()
	var tq := TorusMesh.new()
	tq.inner_radius = r - w * 0.5
	tq.outer_radius = r + w * 0.5
	tq.rings = 64
	tq.ring_segments = 6
	ring.mesh = tq
	var m := ShaderMaterial.new()
	m.shader = _shader("aura_arc")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("arc", arc)
	m.set_shader_parameter("fade", 0.0)
	ring.material_override = m
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lean.add_child(ring)
	fx.fade_with(ring)
	var tw := ring.create_tween()
	tw.tween_interval(delay)
	tw.tween_method(func(x: float): m.set_shader_parameter("fade", x), 0.0, 1.0, 0.25)
	if grow:
		lean.scale = Vector3.ONE * 0.4
		lean.create_tween().tween_property(lean, "scale", Vector3.ONE, 0.6).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	var st := ring.create_tween().set_loops(0)
	st.tween_property(ring, "rotation:y", -TAU * signf(spin), 1.0 / maxf(absf(spin), 0.1)).as_relative()
	return pivot


## A column of light round the body: an open cylinder of light streaming upward, brightest at its edges.
static func _aura_column(fx: RFX, col: Color, r: float, h: float, energy: float) -> MeshInstance3D:
	var c := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r * 1.08
	cm.height = h
	cm.cap_top = false
	cm.cap_bottom = false
	cm.radial_segments = 40
	cm.rings = 1
	c.mesh = cm
	var m := ShaderMaterial.new()
	m.shader = _shader("aura_column")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("noise", _texture("noise"))
	m.set_shader_parameter("fade", 0.0)
	c.material_override = m
	c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.position = Vector3(0, h * 0.5, 0)
	fx.add_child(c)
	fx.fade_with(c)
	c.create_tween().tween_method(func(x: float): m.set_shader_parameter("fade", x), 0.0, 1.0, 0.3)
	return c


## Glitter drifting over the body.
static func _aura_glitter(fx: RFX, col: Color, k: float, h: float, n: int) -> void:
	var g := _particles(fx, n, 1.0, _star_mat(col.lightened(0.3), 4.0), 0.06 * k, false)
	var pm := g.process_material as ParticleProcessMaterial
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.4 * k, h * 0.45, 0.4 * k)
	pm.emission_shape_offset = Vector3(0, h * 0.55, 0)
	pm.gravity = Vector3(0, 0.3, 0)
	pm.scale_curve = _curve([0.0, 1.0, 0.0])
	g.local_coords = true


# ================================================================ the rest: puffs, shields, shock rings, sound, streaks
## Owner 2026-12-07 ("go ahead and continue with all of the remaining spell effects"). The remaining particle-and-glow
## effects of the spell list, each family made again in its own shape and colour, close to how the client drew it (seen
## side by side in the lab first): a coloured cloud bursting at the head and dripping down (the debuffs), glassy spheres
## (the shields), rings of force ringing out from a struck body (stuns, shouts, the snares), sound rippling out ahead of
## a singer, light streaking up a body (the cures, the evil streaks), mist rolling off frost, and so on. Effects the
## client draws as solid things - wings, vines, stone hands and spikes, eyes, faces, arrows, blades - are its own and
## stay as they were. Families already made (fire, lightning, lifetap, mez, the auras) take the new members too.
const MORE_RECIPES_8 := {
	# puffs: a cloud at the head / chest / feet; some drip down the body
	"alb_weaken_hit": "fx_puff", "alb_exhaustion_hit": "fx_puff", 
	
	
	"flybuzz_sfx": "fx_puff",
	# spheres: shields round the body
	
	
	
	# rings of force ringing out of a struck body, or circling it
	
	
	
	
	
	# sound rippling out ahead of the singer; air drawn in before a shout
	
	
	
	# ripples rolling out over the ground
	
	
	
	# light streaking up a body
	
	
	
	
	# the families already made
	
	
	"smlightning_hit": "lightning", "hitsplash_leech_green": "lifetap",
	"hitsplash_leech_yellow": "lifetap", "lifetap_skull1_hit": "lifetap", 
	
	
	
	
	
	 
	
	 
	# the long tail (a handful of spells each)
	
	
	
	
	
	
	
	
	
	
	
	
	"mid_mjolnir1_hit": "lightning", "mid_mjolnir2_hit": "lightning", "lifetap_skull2_hit": "lifetap",
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	"alb_soulbane_hit": "lifetap", }

## Colours and places: [colour, where (head / chest / feet / ground), drips, size]
const FX9 := {
	"alb_weaken_hit": [Color(0.22, 0.45, 0.1), "head", true, 1.0],
	"alb_exhaustion_hit": [Color(0.6, 0.3, 0.85), "head", true, 1.0],
	"alb_willdrain_hit": [Color(1.0, 0.65, 0.8), "head", false, 1.0],
	"alb_amnesia1_hit": [Color(0.55, 0.7, 1.0), "head", false, 0.7],
	"hib_oakleaves_hit": [Color(1.0, 0.6, 0.8), "chest", false, 1.1],
	"dirtpuff_sfx": [Color(0.7, 0.5, 0.3), "feet", false, 1.0],
	"steamcloud_hit": [Color(0.95, 0.95, 0.95), "chest", false, 1.3],
	"mdcold_sfx": [Color(0.75, 0.88, 1.0), "chest", false, 1.1],
	"skullcloud1_hit": [Color(0.85, 0.12, 0.08), "chest", false, 1.4],
	"alb_cold_gat": [Color(0.7, 0.85, 1.0), "feet", false, 1.0],
	"creeprot": [Color(0.18, 0.4, 0.1), "chest", true, 1.2],
	"alb_confus1_hit": [Color(0.6, 0.65, 1.0), "head", false, 0.6],
	"alb_confus2_hit": [Color(1.0, 0.6, 0.25), "head", false, 0.6],
	"flybuzz_sfx": [Color(0.45, 0.5, 0.12), "head", true, 0.9],
	"mid_psnspray_cst": [Color(0.4, 0.85, 0.2), "chest", false, 1.2],
	"fungshld_hit": [Color(0.35, 0.6, 0.25), "", false, 1.0],
	"alb_heatsphere_hit": [Color(1.0, 0.45, 0.12), "", false, 1.0],
	"colorshld_hit": [Color(0.85, 0.85, 1.0), "", false, 1.0],
	"prpshld_hit": [Color(0.5, 0.4, 1.0), "", false, 1.0],
	"mid_sphereshield1_hit": [Color(0.35, 0.5, 1.0), "", false, 1.0],
	"hib_mshield1_hit": [Color(0.5, 0.7, 1.0), "", false, 1.0],
	"hib_mshield5_hit": [Color(0.5, 0.7, 1.0), "", false, 1.0],
	"hib_msurge5_hit": [Color(0.45, 0.6, 1.0), "", false, 1.0],
	"twnksphere_hit": [Color(1.0, 0.8, 0.35), "", false, 1.0],
		"shield": [Color(0.95, 0.25, 0.2), "", false, 1.0],
	"ringhit_red": [Color(1.0, 0.25, 0.12), "chest", false, 1.0],
	"sonichit_redblare": [Color(1.0, 0.4, 0.2), "head", false, 1.0],
	"sonichit_blackblare": [Color(0.55, 0.2, 0.6), "head", false, 1.0],
	"whtwaves1_hit": [Color(0.9, 0.93, 1.0), "head", false, 1.0],
	"sonic_pain1_hit": [Color(1.0, 0.5, 0.2), "head", false, 0.7],
	"sonic_pain3_hit": [Color(1.0, 0.45, 0.2), "head", false, 0.8],
	"smpain3_hit": [Color(1.0, 0.4, 0.2), "head", false, 0.8],
	"redshock1_hit": [Color(1.0, 0.45, 0.15), "chest", false, 1.0],
	"alb_sprainsnare_hit": [Color(1.0, 0.3, 0.15), "chest", false, 1.1],
	"pow_sm_purp": [Color(0.7, 0.35, 1.0), "chest", false, 0.9],
	"alb_meteors1_hit": [Color(1.0, 0.3, 0.15), "chest", false, 1.0],
	"cone_soundripples": [Color(0.95, 0.85, 0.75), "", false, 1.0],
	"sonicwaves_red": [Color(1.0, 0.35, 0.2), "", false, 1.0],
	"blastripple_sound": [Color(0.9, 0.9, 1.0), "", false, 1.2],
	"soundring_ping_red": [Color(1.0, 0.3, 0.2), "", false, 0.9],
	"burstaura_sonicshock": [Color(1.0, 0.5, 0.25), "", false, 1.0],
	"groundsplash_ripple_rings_sm": [Color(0.9, 0.93, 1.0), "", false, 0.8],
	"groundsplash_ripple_waves": [Color(0.35, 0.5, 1.0), "", false, 1.0],
	"groundsplash_ripple_wind": [Color(0.85, 0.85, 0.8), "", false, 1.0],
	"alb_coldring_hit": [Color(0.6, 0.8, 1.0), "", false, 1.0],
	"alb_frostspray_hit": [Color(0.65, 0.85, 1.0), "", false, 1.0],
	"mid_ddpntblnk1_hit": [Color(0.85, 0.9, 1.0), "", false, 1.1],
	"alb_nopoison_hit": [Color(0.75, 1.0, 0.6), "", false, 1.0],
	"alb_nodisease_hit": [Color(1.0, 0.95, 0.75), "", false, 1.0],
	"alb_cure1_bld": [Color(0.95, 0.95, 1.0), "", false, 1.0],
	"hib_msurge1_hit": [Color(0.8, 0.88, 1.0), "chest", false, 1.4],
	"mid_electric2_hit": [Color(0.7, 0.85, 1.0), "chest", false, 1.1],
	"mid_electric1_hit": [Color(0.75, 0.85, 1.0), "chest", false, 1.5],
	"burstaura_holy1": [Color(1.0, 0.78, 0.35), "chest", false, 1.0],
	"burstaura_holy2": [Color(0.9, 0.92, 1.0), "chest", false, 1.0],
	"burstaura_holy3": [Color(0.8, 0.55, 1.0), "chest", false, 1.0],
	"sonicshock_redblack": [Color(0.6, 0.1, 0.25), "head", false, 1.4],
	"risetreaks_evil2": [Color(0.9, 0.08, 0.05), "", false, 1.0]}


static func _run8(rec: String, c: Dictionary) -> Node3D:
	if rec == "energy_tree":
		return _energy_tree(c.root, c.on, c.k)
	if not rec.begins_with("fx_"):
		return null
	var p: Array = FX9.get(String(c.folder), [_name_color(String(c.folder)), "head" if String(c.folder).begins_with("headglow")
			else "chest", false, 1.0])
	var col: Color = p[0]
	var k: float = c.k * float(p[3])
	var target: Node3D = c.on
	var fx := RFX.new()
	fx.name = "Remaster_" + rec
	fx.follow = target
	c.root.add_child(fx)
	fx.global_position = target.global_position
	fx.life = -1.0
	var h := clampf((SpellFx.aim_point(target).y - target.global_position.y) / 0.62, 0.8, 4.0)
	var at := Vector3(0, h * (0.95 if p[1] == "head" else (0.1 if p[1] == "feet" else 0.6)), 0)
	match rec:
		"fx_puff":
			_fx_puff(fx, col, k, at, bool(p[2]), p[1] == "feet")
		"fx_sphere":
			_fx_sphere(fx, col, k, h, String(c.folder))
		"fx_shock":
			_fx_shock(fx, col, k, at)
		"fx_orbit":
			for i in 3:
				var orb := _billboard(fx, _orb_mat(col, 3.0, false), 0.16 * k)
				fx.fade_with(orb)
				var ph := TAU / 3.0 * i
				orb.create_tween().set_loops(0).tween_method(func(x: float):
					if is_instance_valid(orb):
						orb.position = at + Vector3(cos(x + ph) * 0.55 * k, 0.15 * sin(x * 2.0 + ph), sin(x + ph) * 0.55 * k),
						0.0, TAU, 1.2)
			_aura_glitter(fx, col, k, h, 12)
		"fx_sound":
			_fx_sound(fx, c, col, k, h)
		"fx_inhale":
			_fx_inhale(fx, col, k, h)
		"fx_ripple":
			_wave_wall(fx, col, 0.3 * k, 2.4 * k, 0.35 * k, 1.1)
			_wave_wall(fx, col.lightened(0.15), 0.2 * k, 1.7 * k, 0.25 * k, 1.0, 0.3)
			for i in 3:
				var rp := _aura_ring(fx, col, 0.5 * k, 0.03 * k, Vector3(0, 0.12, 0), Vector3.ZERO, 0.3, 1.0, 0.3 * i)
				var rt := rp.create_tween().set_loops(0)
				rt.tween_interval(0.3 * i)
				rt.tween_property(rp, "scale", Vector3.ONE * 4.0, 1.1).from(Vector3.ONE * 0.5).set_ease(Tween.EASE_OUT)
				var rm := (rp.get_child(0).get_child(0) as MeshInstance3D).material_override as ShaderMaterial
				rt.parallel().tween_method(func(x: float): rm.set_shader_parameter("fade", x), 1.0, 0.0, 1.1)
			_ground_pool(fx, col, 1.2 * k, 1.6)
		"fx_streaks":
			_fx_streaks(fx, col, k, h)
	var l := _light(fx, col, 0.9, 3.0 * k, 0.0, false)
	l.position = at if at.y > 0.2 else Vector3(0, h * 0.5, 0)
	fx.fade_light(l)
	return fx


## A coloured cloud bursting out round a point, glowing from inside, thinning as it rises; dripping down the body when
## it drips (the debuffs: Corrosive Mist, Degenerate Body), rolling out over the ground at the feet (dust, frost).
static func _fx_puff(fx: RFX, col: Color, k: float, at: Vector3, drips: bool, ground: bool) -> void:
	var sm := _smoke(fx, 30 if ground else 26, 1.9, col.darkened(0.1), (0.95 if ground else 0.85) * k, true)
	var smp := sm.process_material as ParticleProcessMaterial
	smp.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	smp.emission_sphere_radius = 0.25 * k
	smp.emission_shape_offset = at
	smp.direction = Vector3.UP
	smp.spread = 180.0
	smp.initial_velocity_min = 0.5
	smp.initial_velocity_max = 1.3
	smp.damping_min = 1.2
	smp.damping_max = 2.0
	if ground:
		smp.radial_velocity_min = 1.2
		smp.radial_velocity_max = 2.2
		smp.gravity = Vector3(0, 0.15, 0)
	else:
		smp.gravity = Vector3(0, 0.35, 0)
	sm.local_coords = true
	var glow := _particles(fx, 12, 1.2, _glow_mat("soft", col.lightened(0.2), 2.2), 0.85 * k, true)
	var gpm := glow.process_material as ParticleProcessMaterial
	gpm.emission_sphere_radius = 0.15 * k
	gpm.emission_shape_offset = at
	gpm.spread = 180.0
	gpm.initial_velocity_min = 0.2
	gpm.initial_velocity_max = 0.6
	gpm.scale_curve = _curve([0.4, 1.0, 1.2])
	glow.local_coords = true
	var gl := _particles(fx, 16, 0.9, _star_mat(col.lightened(0.35), 4.0), 0.05 * k, true)
	var glm := gl.process_material as ParticleProcessMaterial
	glm.emission_sphere_radius = 0.3 * k
	glm.emission_shape_offset = at
	glm.spread = 180.0
	glm.initial_velocity_min = 0.3
	glm.initial_velocity_max = 1.0
	glm.scale_curve = _curve([0.1, 1.0, 0.0])
	gl.local_coords = true
	if drips:
		var dr := _particles(fx, 36, 1.1, _glow_mat("soft", col, 2.4), 0.1 * k, false)
		var drm := dr.process_material as ParticleProcessMaterial
		drm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		drm.emission_box_extents = Vector3(0.22 * k, 0.05, 0.22 * k)
		drm.emission_shape_offset = at - Vector3(0, 0.1, 0)
		drm.gravity = Vector3(0, -2.2, 0)
		drm.scale_curve = _curve([0.6, 1.0, 0.3])
		dr.local_coords = true
		var sm2 := _smoke(fx, 20, 1.5, col.darkened(0.2), 0.5 * k, false)
		var sm2m := sm2.process_material as ParticleProcessMaterial
		sm2m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		sm2m.emission_box_extents = Vector3(0.2 * k, at.y * 0.4, 0.2 * k)
		sm2m.emission_shape_offset = Vector3(0, at.y * 0.5, 0)
		sm2m.gravity = Vector3(0, -0.4, 0)
		sm2.local_coords = true


## A shield round the body: a glassy sphere (the aura bubble) in its colour, with what makes each its own - the
## magma shell's molten rim and embers, the fungal husk's spores, the gleaming twinkle spheres, the shifting colours.
static func _fx_sphere(fx: RFX, col: Color, k: float, h: float, folder: String) -> void:
	var b := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.95 * k
	sm.height = 1.9 * k
	sm.radial_segments = 40
	sm.rings = 20
	b.mesh = sm
	var bm := ShaderMaterial.new()
	bm.shader = _shader("aura_bubble")
	bm.set_shader_parameter("tint", col)
	bm.set_shader_parameter("noise", _texture("noise"))
	bm.set_shader_parameter("fade", 1.0)
	b.material_override = bm
	b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b.position = Vector3(0, h * 0.52, 0)
	b.scale = Vector3.ONE * 0.2
	fx.add_child(b)
	fx.fade_with(b)
	b.create_tween().tween_property(b, "scale", Vector3.ONE, 0.35).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	if folder == "colorshld_hit":                         # (the elemental shield: its colour turning through the elements)
		b.create_tween().set_loops(0).tween_method(func(x: float):
			bm.set_shader_parameter("tint", Color.from_hsv(fmod(x, 1.0), 0.45, 1.0)), 0.0, 1.0, 3.0)
	if folder == "alb_heatsphere_hit":                    # (magma: embers rising off it)
		var em := _sparks(fx, col, 26, 1.0, false)
		var emp := em.process_material as ParticleProcessMaterial
		emp.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
		emp.emission_sphere_radius = 0.9 * k
		emp.emission_shape_offset = b.position
		emp.gravity = Vector3(0, 1.2, 0)
		emp.initial_velocity_min = 0.1
		emp.initial_velocity_max = 0.4
	elif folder == "fungshld_hit" or folder == "twnksphere2_hit":   # (spores drifting)
		var sp := _particles(fx, 20, 1.6, _glow_mat("soft", col.lightened(0.3), 1.2), 0.06 * k, false)
		var spm := sp.process_material as ParticleProcessMaterial
		spm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
		spm.emission_sphere_radius = 0.9 * k
		spm.emission_shape_offset = b.position
		spm.gravity = Vector3(0, 0.2, 0)
		sp.local_coords = true
	elif folder.begins_with("twnk"):
		_aura_glitter(fx, col, k, h, 30)
	else:
		_aura_glitter(fx, col, k, h, 12)


## Rings of force ringing out from the struck body, in the plane facing the eye, one after another.
static func _fx_shock(fx: RFX, col: Color, k: float, at: Vector3) -> void:
	var face := FaceCam.new()
	face.position = at
	fx.add_child(face)
	for i in 3:
		var rp := _aura_ring(fx, col, 0.3 * k, 0.04 * k, Vector3.ZERO, Vector3(PI * 0.5, 0, 0), 0.4, 1.0, 0.18 * i, false, face)
		var rt := rp.create_tween().set_loops(0)
		rt.tween_interval(0.18 * i)
		rt.tween_property(rp, "scale", Vector3.ONE * 2.4, 0.7).from(Vector3.ONE * 0.3).set_ease(Tween.EASE_OUT)
		var rm := (rp.get_child(0).get_child(0) as MeshInstance3D).material_override as ShaderMaterial
		rt.parallel().tween_method(func(x: float): rm.set_shader_parameter("fade", x), 1.0, 0.0, 0.7)
		rt.tween_interval(0.35)
	var core := _billboard(fx, _orb_mat(col, 2.5, false), 0.5 * k)
	core.position = at
	fx.fade_with(core)
	core.create_tween().tween_property(core, "scale", Vector3.ONE * 0.4, 0.5).from(Vector3.ONE * 1.3)
	var sp := _sparks(fx, col.lightened(0.3), 20, 0.5, true)
	var spm := sp.process_material as ParticleProcessMaterial
	spm.emission_shape_offset = at
	spm.spread = 180.0
	spm.initial_velocity_min = 1.5
	spm.initial_velocity_max = 3.5


## Sound rippling out ahead of the singer toward their target: rings of it growing as they travel.
static func _fx_sound(fx: RFX, c: Dictionary, col: Color, k: float, h: float) -> void:
	var dir := Node3D.new()
	dir.position = Vector3(0, h * 0.85, 0)
	fx.add_child(dir)
	var tgt = c.get("target")
	if tgt is Node3D and is_instance_valid(tgt) and tgt != c.on:
		var d: Vector3 = (tgt as Node3D).global_position - (c.on as Node3D).global_position
		d.y = 0.0
		if d.length() > 0.1:
			dir.rotation.y = atan2(d.x, d.z)
	else:
		dir.rotation.y = (c.on as Node3D).global_rotation.y
	for i in 5:
		var rp := _aura_ring(fx, col, 0.4 * k, 0.045 * k, Vector3.ZERO, Vector3(PI * 0.5, 0, 0), 0.5, 1.0, 0.14 * i, false, dir)
		var rt := rp.create_tween().set_loops(0)
		rt.tween_interval(0.14 * i)
		rt.tween_property(rp, "position:z", 4.0 * k, 0.9).from(0.3)
		rt.parallel().tween_property(rp, "scale", Vector3.ONE * 3.5, 0.9).from(Vector3.ONE * 0.6)
		var rm := (rp.get_child(0).get_child(0) as MeshInstance3D).material_override as ShaderMaterial
		rt.parallel().tween_method(func(x: float): rm.set_shader_parameter("fade", x), 1.0, 0.0, 0.9)
		rt.tween_interval(0.3)


## Air drawn in: pale streaks rushing in to the singer's chest from all round before the shout.
static func _fx_inhale(fx: RFX, col: Color, k: float, h: float) -> void:
	var st := _particles(fx, 64, 0.45, _glow_mat("spark", col, 2.6), 0.05 * k, false)
	var spm := st.process_material as ParticleProcessMaterial
	spm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
	spm.emission_sphere_radius = 1.1 * k
	spm.emission_shape_offset = Vector3(0, h * 0.85, 0)
	spm.radial_velocity_min = -3.0
	spm.radial_velocity_max = -2.2
	spm.scale_curve = _curve([0.2, 1.0, 0.2])
	spm.angle_min = 0.0
	spm.angle_max = 0.0
	(st.draw_pass_1 as QuadMesh).size = Vector2(0.04 * k, 0.4 * k)
	st.local_coords = true
	var core := _billboard(fx, _orb_mat(col, 1.8, false), 0.35 * k)
	core.position = Vector3(0, h * 0.85, 0)
	fx.fade_with(core)


## Light streaking up the body: thin streaks racing up from the feet (the cures in white and gold, the evil streaks red).
static func _fx_streaks(fx: RFX, col: Color, k: float, h: float) -> void:
	var st := _particles(fx, 48, 0.7, _glow_mat("spark", col.lightened(0.15), 4.5), 0.05 * k, false)
	var spm := st.process_material as ParticleProcessMaterial
	spm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	spm.emission_ring_axis = Vector3.UP
	spm.emission_ring_radius = 0.4 * k
	spm.emission_ring_inner_radius = 0.15 * k
	spm.emission_ring_height = 0.1
	spm.direction = Vector3.UP
	spm.spread = 4.0
	spm.initial_velocity_min = 2.4 * h / 1.8
	spm.initial_velocity_max = 3.6 * h / 1.8
	spm.scale_curve = _curve([0.3, 1.0, 0.0])
	spm.angle_min = 0.0
	spm.angle_max = 0.0
	(st.draw_pass_1 as QuadMesh).size = Vector2(0.05 * k, 0.6 * k)
	st.local_coords = true
	_aura_glitter(fx, col, k, h, 24)
	_ground_pool(fx, col, 0.7 * k, 1.8)


## Keeps its children turned to face the camera (rings seen face on, wherever the eye is).
class FaceCam extends Node3D:
	func _process(_dt: float) -> void:
		var cam := get_viewport().get_camera_3d()
		if cam:
			var d := cam.global_position - global_position
			if d.length() > 0.01:
				look_at(global_position - d, Vector3.UP)


## The colour a name says (the client names its effects by colour: red / grn / blu / prp / orn / gld ...), for the
## many small ones with no colour of their own here.
static func _name_color(folder: String) -> Color:
	for t in [["darkness", Color(0.3, 0.1, 0.45)], ["black", Color(0.35, 0.15, 0.45)], ["evil", Color(0.9, 0.1, 0.05)],
			["red", Color(1.0, 0.25, 0.15)], ["grn", Color(0.4, 1.0, 0.3)], ["green", Color(0.4, 1.0, 0.3)],
			["blu", Color(0.45, 0.6, 1.0)], ["prp", Color(0.7, 0.35, 1.0)], ["purp", Color(0.7, 0.35, 1.0)],
			["orn", Color(1.0, 0.55, 0.2)], ["yel", Color(1.0, 0.9, 0.35)], ["gld", Color(1.0, 0.8, 0.35)],
			["holy", Color(1.0, 0.88, 0.55)], ["fire", Color(1.0, 0.45, 0.12)], ["lava", Color(1.0, 0.4, 0.1)],
			["heat", Color(1.0, 0.5, 0.15)], ["cold", Color(0.7, 0.85, 1.0)], ["poison", Color(0.45, 0.85, 0.2)],
			["psn", Color(0.45, 0.85, 0.2)], ["acid", Color(0.6, 0.9, 0.2)], ["pest", Color(0.55, 0.65, 0.2)],
			["miasma", Color(0.5, 0.6, 0.25)], ["amber", Color(1.0, 0.7, 0.25)], ["skull", Color(0.6, 0.8, 0.6)],
			["ghost", Color(0.7, 0.85, 0.9)], ["sonic", Color(0.9, 0.85, 1.0)], ["spirit", Color(0.6, 0.8, 1.0)],
			["steam", Color(0.95, 0.95, 0.95)], ["water", Color(0.5, 0.7, 1.0)], ["dirt", Color(0.65, 0.5, 0.3)],
			["smoke", Color(0.5, 0.5, 0.5)], ["clr", Color(0.9, 0.95, 1.0)], ["str", Color(1.0, 0.4, 0.2)],
			["dex", Color(0.4, 1.0, 0.4)], ["con", Color(1.0, 0.75, 0.3)], ["acuity", Color(0.5, 0.6, 1.0)],
			["visions", Color(0.75, 0.8, 1.0)], ["hearts", Color(1.0, 0.45, 0.6)], ["bubbles", Color(0.6, 0.8, 1.0)],
			["moon", Color(0.75, 0.82, 1.0)], ["sun", Color(1.0, 0.85, 0.5)], ["stun", Color(1.0, 0.9, 0.5)],
			["cramp", Color(1.0, 0.5, 0.3)], ["wind", Color(0.4, 0.35, 0.45)]]:
		if folder.contains(String(t[0])):
			return t[1]
	return Color(0.85, 0.9, 1.0)


## A bolt of coloured energy (the runebolts, the waves-balls, the shock bullets, the cold balls): a bright core in a
## swirl of its colour, a trail of motes and glow streaming behind it, lighting the ground it crosses.
static func _orb_bolt(folder: String, tier: int) -> Node3D:
	var col := Color(0.85, 0.35, 1.0) if folder.begins_with("mid_dark") else _name_color(folder)
	if folder.begins_with("shock"):
		col = Color(0.55, 0.75, 1.0)
	elif folder.begins_with("coldball"):
		col = Color(0.7, 0.88, 1.0)
	var fx := RFX.new()
	fx.name = "RemasterOrbBolt"
	fx.life = -1.0
	fx.scale = Vector3.ONE * (1.0 + 0.1 * (tier - 1))
	var core := _billboard(fx, _orb_mat(col.lightened(0.35), 4.0, false), 0.45)
	fx.fade_with(core)
	var halo := _billboard(fx, _glow_mat("soft", col, 2.2), 1.1)
	fx.fade_with(halo)
	halo.create_tween().set_loops(0).tween_method(func(x: float):
		if is_instance_valid(halo):
			halo.scale = Vector3.ONE * (0.9 + 0.15 * sin(x * 17.0)), 0.0, 60.0, 60.0)
	var tr := _particles(fx, 90, 0.45, _glow_mat("soft", col, 2.0), 0.32, false)
	var tpm := tr.process_material as ParticleProcessMaterial
	tpm.emission_sphere_radius = 0.08
	tpm.scale_curve = _curve([1.0, 0.6, 0.0])
	var mo := _particles(fx, 50, 0.7, _star_mat(col.lightened(0.3), 4.0), 0.06, false)
	var mpm := mo.process_material as ParticleProcessMaterial
	mpm.emission_sphere_radius = 0.15
	mpm.spread = 180.0
	mpm.initial_velocity_min = 0.2
	mpm.initial_velocity_max = 0.8
	mpm.scale_curve = _curve([1.0, 0.7, 0.0])
	if folder.begins_with("shock"):                         # (crackling)
		var sp := _sparks(fx, col.lightened(0.3), 30, 0.25, false)
		(sp.process_material as ParticleProcessMaterial).spread = 180.0
	var l := _light(fx, col, 2.2, 5.0, 0.0, false)
	fx.fade_light(l)
	return fx


# ---------------------------------------------------------------- the building blocks
## A node at a spot that frees itself after `secs`.
static func _holder(root: Node, at: Vector3, secs: float) -> Node3D:
	var n := Node3D.new()
	root.add_child(n)
	n.global_position = at
	n.get_tree().create_timer(secs).timeout.connect(func():
		if is_instance_valid(n):
			n.queue_free())
	return n


static func _particles(parent: Node3D, amount: int, life: float, mat: Material, size: float, burst: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.one_shot = burst
	p.explosiveness = 0.9 if burst else 0.0
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-8, -8, -8), Vector3(16, 16, 16))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.1
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.7
	pm.scale_max = 1.2
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.6), Color(1, 1, 1, 0.0)])
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	q.material = mat
	p.draw_pass_1 = q
	parent.add_child(p)
	p.emitting = true
	return p


## Sparks and embers: hot points drawn as short streaks along their flight (particle trails), glowing out.
static func _sparks(parent: Node3D, col: Color, amount: int, life: float, burst: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.one_shot = burst
	p.explosiveness = 0.95 if burst else 0.0
	p.local_coords = false
	p.trail_enabled = true
	p.trail_lifetime = 0.12
	p.collision_base_size = 0.02
	p.visibility_aabb = AABB(Vector3(-8, -8, -8), Vector3(16, 16, 16))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.12
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 1.0
	pm.initial_velocity_max = 3.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.damping_min = 0.3
	pm.damping_max = 0.8
	pm.color_ramp = _ramp([Color(col.lightened(0.6), 1.0), Color(col, 1.0), Color(col.darkened(0.4), 0.8), Color(col.darkened(0.7), 0.0)])
	p.process_material = pm
	var rib := RibbonTrailMesh.new()
	rib.shape = RibbonTrailMesh.SHAPE_CROSS
	rib.size = 0.025
	rib.sections = 2
	rib.section_length = 0.05
	var m := ShaderMaterial.new()
	m.shader = _shader("trail")
	m.set_shader_parameter("energy", 4.0)
	rib.material = m
	p.draw_pass_1 = rib
	parent.add_child(p)
	p.emitting = true
	return p


## Lit smoke: soft puffs the sun and the effects' own lights shade, that grow and thin as they rise.
static func _smoke(parent: Node3D, amount: int, life: float, col: Color, size: float, burst: bool) -> GPUParticles3D:
	var m := StandardMaterial3D.new()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _texture("smoke")
	m.albedo_color = col
	m.proximity_fade_enabled = true
	m.proximity_fade_distance = 0.6
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.particles_anim_h_frames = 1
	var p := _particles(parent, amount, life, m, size, burst)
	var pm := p.process_material as ParticleProcessMaterial
	pm.scale_curve = _curve([0.5, 1.0, 1.6])
	pm.angular_velocity_min = -30.0
	pm.angular_velocity_max = 30.0
	pm.damping_min = 0.5
	pm.damping_max = 1.0
	pm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.75), Color(1, 1, 1, 0.45), Color(1, 1, 1, 0.0)])
	return p


## Fire: puffs of flame from a noise that burns away as each puff ages - white-gold, orange, red, then gone to smoke.
static func _fire_mat() -> Material:
	var m := ShaderMaterial.new()
	m.shader = _shader("fire")
	m.set_shader_parameter("noise", _texture("noise"))
	return m


## A glow sprite (spark / soft / star / shaft), added in the colour, bright enough to bloom.
static func _glow_mat(kind: String, col: Color, energy: float) -> Material:
	var m := ShaderMaterial.new()
	m.shader = _shader("glow")
	m.set_shader_parameter("tex", _texture(kind))
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("energy", energy)
	return m


## Dark wisps (void, drain): they take light away instead of adding it.
static func _smoke_dark_mat(col: Color) -> Material:
	var m := ShaderMaterial.new()
	m.shader = _shader("dark")
	m.set_shader_parameter("tex", _texture("smoke"))
	m.set_shader_parameter("tint", col)
	return m


static func _rune_mat(tex: Texture2D, col: Color, i: int) -> Material:
	var m := ShaderMaterial.new()
	m.shader = _shader("rune")
	m.set_shader_parameter("tex", tex)
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("seed", float(i) * 1.37)
	return m


## A shell (shields, the void core): its edge bright where you see it side-on, its face clear; pattern "hex" / "ripple".
static func _shell_mat(col: Color, energy: float, power: float, alpha: float, dark_core := false, pattern := "") -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("shell")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("power", power)
	m.set_shader_parameter("opacity", alpha)
	m.set_shader_parameter("dark_core", 1.0 if dark_core else 0.0)
	m.set_shader_parameter("pattern", {"hex": 1.0, "ripple": 2.0}.get(pattern, 0.0))
	m.set_shader_parameter("noise", _texture("noise"))
	return m


static func _shell(parent: Node3D, at: Vector3, r: float, col: Color, energy: float, secs: float, pattern: String) -> MeshInstance3D:
	var s := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = r
	sph.height = r * 2.0
	s.mesh = sph
	var m := _shell_mat(col, energy, 2.2, 1.0, false, pattern)
	s.material_override = m
	s.position = at
	parent.add_child(s)
	s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var tw := s.create_tween()
	tw.tween_method(func(x: float): m.set_shader_parameter("opacity", x), 0.0, 1.0, 0.25)
	tw.tween_interval(maxf(0.1, secs - 1.0))
	tw.tween_method(func(x: float): m.set_shader_parameter("opacity", x), 1.0, 0.0, 0.75)
	return s


## A ring of air bent outward from a blast (the picture behind it refracted), with a faint glow of the blast's colour.
static func _shock(root: Node, at: Vector3, col: Color, r: float, secs: float, delay := 0.0) -> void:
	var q := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(1, 1)
	q.mesh = qm
	var m := ShaderMaterial.new()
	m.shader = _shader("shock")
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("t", 0.0)
	q.material_override = m
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(q)
	q.global_position = at
	q.scale = Vector3.ONE * r * 2.0
	var tw := q.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.tween_method(func(x: float): m.set_shader_parameter("t", x), 0.0, 1.0, secs)
	tw.tween_callback(q.queue_free)


## A beam (Sun Ray): a bright core in a soft sheath, light running along it, gone in `secs`.
static func _beam(root: Node, from: Vector3, to: Vector3, col: Color, secs: float) -> void:
	var blen := from.distance_to(to)
	if blen < 0.1:
		return
	var n := Node3D.new()
	root.add_child(n)
	n.global_position = (from + to) * 0.5
	n.look_at(to, Vector3.UP if absf((to - from).normalized().y) < 0.95 else Vector3.RIGHT)
	for layer in [[0.05, 3.0], [0.2, 0.5]]:
		var mi := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = float(layer[0])
		cyl.bottom_radius = float(layer[0])
		cyl.height = blen
		cyl.radial_segments = 16
		mi.mesh = cyl
		mi.rotation.x = PI * 0.5
		var m := ShaderMaterial.new()
		m.shader = _shader("beam")
		m.set_shader_parameter("tint", col)
		m.set_shader_parameter("energy", float(layer[1]))
		m.set_shader_parameter("noise", _texture("noise"))
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.add_child(mi)
		var tw := mi.create_tween()
		tw.tween_method(func(x: float): m.set_shader_parameter("fade", x), 0.0, 1.0, 0.06)
		tw.tween_interval(secs * 0.5)
		tw.tween_method(func(x: float): m.set_shader_parameter("fade", x), 1.0, 0.0, secs * 0.5)
	for i in 3:                                             # (it lights the ground along its length)
		var l := OmniLight3D.new()
		l.light_color = col
		l.light_energy = 3.0
		l.omni_range = 4.0
		l.position = Vector3(0, 0, (float(i) / 2.0 - 0.5) * blen * 0.8)
		n.add_child(l)
		l.create_tween().tween_property(l, "light_energy", 0.0, secs)
	var motes := _particles(n, 50, 0.6, _glow_mat("spark", col, 3.0), 0.05, true)
	var pm := motes.process_material as ParticleProcessMaterial
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.08, 0.08, blen * 0.5)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.2
	pm.initial_velocity_max = 0.8
	n.get_tree().create_timer(secs + 1.0).timeout.connect(n.queue_free)


## A pool of light on the ground under them, fading.
static func _ground_glow(root: Node, feet: Vector3, col: Color, r: float, secs: float) -> void:
	var d := Decal.new()
	d.size = Vector3(r * 2.0, 0.8, r * 2.0)
	d.upper_fade = 0.35
	d.lower_fade = 0.35
	d.texture_albedo = _texture("soft_rgb")
	d.texture_emission = _texture("soft_rgb")
	d.emission_energy = 2.0
	d.albedo_mix = 0.0
	d.modulate = col
	root.add_child(d)
	d.global_position = feet - Vector3(0, 0.2, 0)
	var tw := d.create_tween()
	tw.tween_property(d, "emission_energy", 2.5, 0.3)
	tw.tween_interval(maxf(0.1, secs - 1.2))
	tw.tween_property(d, "modulate:a", 0.0, 0.9)
	tw.tween_callback(d.queue_free)


## The engine's volumetric fog, in a puff that churns and thins (poison, drain).
static func _fog(parent: Node3D, size: Vector3, col: Color, density: float, emit: Color) -> void:
	var v := FogVolume.new()
	v.size = size
	v.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
	var m := FogMaterial.new()
	m.density = 0.0
	m.albedo = col
	m.emission = emit
	m.edge_fade = 0.6
	var nt := NoiseTexture3D.new()
	nt.width = 32
	nt.height = 32
	nt.depth = 32
	var fn := FastNoiseLite.new()
	fn.frequency = 0.08
	nt.noise = fn
	m.density_texture = nt
	v.material = m
	parent.add_child(v)
	var tw := v.create_tween()
	tw.tween_property(m, "density", density, 0.5)
	tw.tween_interval(2.0)
	tw.tween_property(m, "density", 0.0, 1.5)


## A light that flickers (fire) or swells and fades.
static func _light(parent: Node3D, col: Color, energy: float, range_m: float, fade_s: float, flicker: bool) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = energy
	l.omni_range = range_m
	l.omni_attenuation = 1.4
	l.shadow_enabled = energy >= 6.0                        # (a blast's light casts shadows; the small ones don't)
	parent.add_child(l)
	var fl: Flicker = null
	if flicker:
		fl = Flicker.new()
		fl.light = l
		fl.base = energy
		l.add_child(fl)
	if fade_s > 0.0:
		var tw := l.create_tween()
		tw.tween_interval(fade_s * 0.25)
		if fl:
			tw.tween_property(fl, "base", 0.0, fade_s * 0.75).set_ease(Tween.EASE_IN)
		else:
			tw.tween_property(l, "light_energy", 0.0, fade_s * 0.75).set_ease(Tween.EASE_IN)
	return l


## Particles land on the ground under them: a flat collider at the ground's height.
static func _collide(p: GPUParticles3D, parent: Node3D, feet: Vector3) -> void:
	var pm := p.process_material as ParticleProcessMaterial
	if pm.collision_mode == ParticleProcessMaterial.COLLISION_DISABLED:
		pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
		pm.collision_bounce = 0.4
		pm.collision_friction = 0.35
	var box := GPUParticlesCollisionBox3D.new()
	box.size = Vector3(14.0, 1.0, 14.0)
	parent.add_child(box)
	box.global_position = feet - Vector3(0, 0.5, 0)


static func _delay_emit(p: GPUParticles3D, secs: float) -> void:
	p.emitting = false
	p.get_tree().create_timer(secs).timeout.connect(func():
		if is_instance_valid(p):
			p.restart()
			p.emitting = true)


static func _fade_out(holder: Node, d: Decal, secs: float) -> void:
	var tw := d.create_tween()
	tw.tween_interval(maxf(0.1, secs - 0.8))
	tw.tween_property(d, "modulate:a", 0.0, 0.8)


static func _ramp(cols: Array) -> GradientTexture1D:
	var g := Gradient.new()
	var offs := PackedFloat32Array()
	var cs := PackedColorArray()
	for i in cols.size():
		offs.append(float(i) / maxf(1.0, cols.size() - 1.0))
		cs.append(cols[i])
	g.offsets = offs
	g.colors = cs
	var t := GradientTexture1D.new()
	t.gradient = g
	return t


static func _curve(pts: Array) -> CurveTexture:
	var c := Curve.new()
	for i in pts.size():
		c.add_point(Vector2(float(i) / maxf(1.0, pts.size() - 1.0), float(pts[i])))
	var t := CurveTexture.new()
	t.curve = c
	return t


## One of the client's own effect textures (its png, as the effect files have it).
static func _client_tex(dir: String, name: String) -> Texture2D:
	var key := dir + "/" + name
	if not _tex.has(key):
		var path := "res://content/monsters/effects/%s/textures/original/%s.png" % [dir, name]
		var img := Image.load_from_file(ProjectSettings.globalize_path(path))
		if img:
			img.generate_mipmaps()
		_tex[key] = ImageTexture.create_from_image(img) if img else _texture("soft")
	return _tex[key]


## Sprites made here: soft, spark, star, shaft, smoke, noise.
static func _texture(kind: String) -> Texture2D:
	if _tex.has(kind):
		return _tex[kind]
	var n := 128
	if kind == "noise":                                     # (a seamless noise: it scrolls)
		var fs := FastNoiseLite.new()
		fs.seed = 11
		fs.frequency = 0.03
		fs.fractal_octaves = 4
		var nimg := fs.get_seamless_image(n, n)
		nimg.convert(Image.FORMAT_RGBA8)
		nimg.generate_mipmaps()
		_tex[kind] = ImageTexture.create_from_image(nimg)
		return _tex[kind]
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var fn := FastNoiseLite.new()
	fn.seed = 7
	fn.frequency = 0.045
	fn.fractal_octaves = 4
	for y in n:
		for x in n:
			var u := (x + 0.5) / n * 2.0 - 1.0
			var v := (y + 0.5) / n * 2.0 - 1.0
			var r := sqrt(u * u + v * v)
			var a := 0.0
			match kind:
				"soft", "soft_rgb":
					a = pow(clampf(1.0 - r, 0.0, 1.0), 2.0)
				"spark":
					a = pow(clampf(1.0 - r, 0.0, 1.0), 4.0) + 0.6 * pow(clampf(1.0 - r * 2.2, 0.0, 1.0), 2.0)
				"star":
					var arms := pow(clampf(1.0 - absf(u) * 9.0, 0.0, 1.0), 2.0) * clampf(1.0 - absf(v), 0.0, 1.0) \
							+ pow(clampf(1.0 - absf(v) * 9.0, 0.0, 1.0), 2.0) * clampf(1.0 - absf(u), 0.0, 1.0)
					a = clampf(arms * 0.9 + pow(clampf(1.0 - r * 1.6, 0.0, 1.0), 3.0), 0.0, 1.0)
				"shaft":
					a = pow(clampf(1.0 - absf(u) * 1.0, 0.0, 1.0), 3.0) * pow(clampf(1.0 - absf(v), 0.0, 1.0), 0.6)
				"smoke":
					var nz := fn.get_noise_2d(x, y) * 0.5 + 0.5
					a = clampf(pow(clampf(1.0 - r, 0.0, 1.0), 1.4) * (0.35 + 1.1 * nz) - 0.08, 0.0, 1.0)
			img.set_pixel(x, y, Color(a, a, a, a) if kind == "soft_rgb" else Color(1, 1, 1, a))
	img.generate_mipmaps()
	_tex[kind] = ImageTexture.create_from_image(img)
	return _tex[kind]


# ---------------------------------------------------------------- shaders
const BILLBOARD := """
varying vec4 inst;
void vertex() {
	inst = vec4(INSTANCE_CUSTOM.xyz, float(INSTANCE_ID));
	mat4 w = mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]), normalize(INV_VIEW_MATRIX[2]), MODEL_MATRIX[3]);
	float a = INSTANCE_CUSTOM.x;
	w = w * mat4(vec4(cos(a), -sin(a), 0.0, 0.0), vec4(sin(a), cos(a), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_MATRIX = VIEW_MATRIX * w;
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
			vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
			vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}
"""
const SOFT := """
float soft_edge(vec2 suv, vec3 vtx, mat4 inv_proj, float dist) {
	float d = texture(depth_tex, suv).r;
	vec4 v = inv_proj * vec4(suv * 2.0 - 1.0, d, 1.0);
	return clamp((vtx.z - v.z / v.w) / dist, 0.0, 1.0);
}
"""


static func _shader(kind: String) -> Shader:
	if _shaders.has(kind):
		return _shaders[kind]
	var sh := Shader.new()
	match kind:
		"glow":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec4 tint : source_color = vec4(1.0);
uniform float energy = 2.0;
""" + SOFT + BILLBOARD + """
void fragment() {
	vec4 t = texture(tex, UV);
	float s = soft_edge(SCREEN_UV, VERTEX, INV_PROJECTION_MATRIX, 0.25);
	ALBEDO = tint.rgb * COLOR.rgb * energy * t.a * COLOR.a * s;
}
"""
		"dark":
			sh.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec4 tint : source_color = vec4(0.1, 0.0, 0.2, 1.0);
""" + SOFT + BILLBOARD + """
void fragment() {
	vec4 t = texture(tex, UV);
	float s = soft_edge(SCREEN_UV, VERTEX, INV_PROJECTION_MATRIX, 0.4);
	ALBEDO = tint.rgb;
	ALPHA = t.a * COLOR.a * 0.85 * s;
}
"""
		"fire":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
""" + SOFT + BILLBOARD + """
void fragment() {
	float age = clamp(inst.y, 0.0, 1.0);
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float seed = inst.z * 17.0 + inst.w * 0.37;
	float n1 = texture(noise, UV * 0.8 + vec2(seed, TIME * 0.35 + seed)).r;
	float n2 = texture(noise, UV * 1.7 + vec2(-seed, TIME * 0.8)).r;
	float n = n1 * 0.65 + n2 * 0.35;
	float dens = clamp(1.0 - r * 1.1, 0.0, 1.0) * (0.35 + 1.3 * n) - age * 0.85;   // burning away as it ages
	float a = smoothstep(0.0, 0.22, dens);
	float heat = clamp(dens * 1.7, 0.0, 1.0);
	vec3 col = mix(vec3(0.5, 0.05, 0.0), vec3(1.0, 0.38, 0.04), smoothstep(0.05, 0.45, heat));
	col = mix(col, vec3(1.0, 0.82, 0.45), smoothstep(0.65, 1.0, heat));
	float s = soft_edge(SCREEN_UV, VERTEX, INV_PROJECTION_MATRIX, 0.3);
	ALBEDO = col * a * 2.2 * COLOR.a * s;
}
"""
		"trail":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, particle_trails, fog_disabled;
uniform float energy = 4.0;
void fragment() {
	float edge = clamp(1.0 - abs(UV.x * 2.0 - 1.0), 0.0, 1.0);   // (never below 0: it took light away - dark dashes)
	ALBEDO = COLOR.rgb * energy * COLOR.a * edge * (0.4 + 0.6 * UV.y);
}
"""
		"rune":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 tint : source_color = vec4(0.4, 0.7, 1.0, 1.0);
uniform float seed = 0.0;
uniform float fade = 1.0;
void fragment() {
	vec4 t = texture(tex, UV);
	float pulse = 0.75 + 0.25 * sin(TIME * 3.0 + seed * 2.1);
	float glyph = max(max(t.r, t.g), t.b) * t.a;
	ALBEDO = (tint.rgb * 2.6 + vec3(0.6) * smoothstep(0.6, 1.0, glyph)) * glyph * pulse * fade;
}
"""
		"shell":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_back, unshaded, fog_disabled;
uniform vec4 tint : source_color = vec4(1.0);
uniform float energy = 2.0;
uniform float power = 2.0;
uniform float opacity = 1.0;
uniform float dark_core = 0.0;
uniform float pattern = 0.0;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
void fragment() {
	float f = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), power);
	float p = 0.0;
	if (pattern > 0.5 && pattern < 1.5) {          // hex cells drifting across it
		vec2 g = UV * vec2(36.0, 18.0);
		vec2 c = fract(g) - 0.5;
		p = smoothstep(0.42, 0.5, max(abs(c.x), abs(c.y))) * (0.5 + 0.5 * sin(TIME * 2.0 + floor(g.x) * 1.3 + floor(g.y) * 0.7));
	} else if (pattern > 1.5) {                    // ripples running over it
		p = 0.5 + 0.5 * sin(UV.y * 40.0 - TIME * 6.0 + texture(noise, UV * 2.0).r * 6.0);
		p = pow(p, 6.0);
	}
	float n = texture(noise, UV * vec2(3.0, 2.0) + vec2(TIME * 0.05, TIME * 0.1)).r;
	vec3 c = tint.rgb * energy * (f * (0.7 + 0.6 * n) + 0.03 + 0.35 * p * (0.3 + f));
	if (dark_core > 0.5) {                         // a void's core: its rim the colour, its heart darkening (mix-ish)
		c = tint.rgb * energy * pow(f, 1.5) * 1.4;
	}
	ALBEDO = c * opacity;
}
"""
		"gem":
			sh.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;
uniform vec4 tint : source_color = vec4(1.0, 0.2, 0.2, 1.0);
uniform float grow = 1.0;
uniform float fade = 1.0;
varying vec3 lp;
void vertex() { lp = VERTEX; }
void fragment() {
	vec3 fn = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));      // flat facets
	NORMAL = fn;
	float f = pow(1.0 - clamp(abs(dot(fn, VIEW)), 0.0, 1.0), 2.0);
	float h = (lp.y + 1.1) / 2.2;                                  // grown from the ground up
	float shown = smoothstep(grow * 1.1 - 0.08, grow * 1.1 - 0.02, h);
	ALBEDO = tint.rgb * 0.25;
	EMISSION = tint.rgb * (0.6 + 2.6 * f);
	ROUGHNESS = 0.05;
	METALLIC = 0.2;
	SPECULAR = 1.0;
	ALPHA = (0.22 + 0.6 * f) * (1.0 - shown) * fade;
}
"""
		"shock":
			sh.code = """shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, blend_mix;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(1.0);
uniform float t = 0.0;
void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
			vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
			vec4(0.0, 0.0, 0.0, 1.0));
}
void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float front = t * 0.95;
	float ring = smoothstep(0.16, 0.0, abs(r - front)) * (1.0 - t);
	vec2 off = normalize(uv + 0.0001) * ring * 0.035 * vec2(1.0, -1.0);
	vec3 bent = texture(screen_tex, SCREEN_UV - off).rgb;
	ALBEDO = bent + tint.rgb * ring * 0.6;
	ALPHA = step(0.002, ring) * clamp(ring * 4.0, 0.0, 1.0) * (1.0 - t);   // (dying away as it spreads: no pop at its end)
}
"""
		"beam":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;
uniform vec4 tint : source_color = vec4(1.0);
uniform float energy = 3.0;
uniform float fade = 1.0;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
void fragment() {
	float core = pow(clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 4.0);
	float n = texture(noise, vec2(UV.x * 2.0, UV.y * 3.0 - TIME * 4.0)).r;
	ALBEDO = mix(tint.rgb, vec3(1.0), 0.25 * core) * energy * core * (0.5 + 0.9 * n) * fade;
}
"""
		"orb":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec4 tint : source_color = vec4(1.0);
uniform float energy = 4.0;
uniform float fade = 1.0;
uniform float dark = 0.0;
""" + SOFT + BILLBOARD + """
void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r2 = dot(uv, uv);
	float core = exp(-r2 * 38.0);
	float halo = exp(-r2 * 6.0) * 0.3 + pow(clamp(1.0 - sqrt(r2), 0.0, 1.0), 2.0) * 0.2;
	vec3 c = tint.rgb * halo + mix(vec3(1.0), tint.rgb, 0.4 + 0.5 * dark) * core * (1.0 - 0.6 * dark);
	ALBEDO = c * energy * fade * soft_edge(SCREEN_UV, VERTEX, INV_PROJECTION_MATRIX, 0.2);
}
"""
		"star", "star_quad":
			var quad := kind == "star_quad"
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec4 tint : source_color = vec4(1.0);
uniform float energy = 6.0;
uniform float fade = 1.0;
uniform float spin = 0.0;
""" + SOFT + BILLBOARD + """
void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float sa = sin(spin), ca = cos(spin);
	uv = mat2(vec2(ca, -sa), vec2(sa, ca)) * uv;
	// a four-point glint drawn from its own maths: the spikes stay a pixel or two wide at any size
	float fw = fwidth(uv.x);
	if (isnan(fw) || isinf(fw)) { fw = 1.0; }
	float w = clamp(max(%s, fw * 1.3), 0.0, 1.0);
	float sx = exp(-abs(uv.y) / w) * pow(clamp(1.0 - abs(uv.x), 0.0, 1.0), 2.2);
	float sy = exp(-abs(uv.x) / w) * pow(clamp(1.0 - abs(uv.y), 0.0, 1.0), 2.2);
	vec2 d = vec2(uv.x + uv.y, uv.x - uv.y) * 0.7071;
	float dg = (exp(-abs(d.y) / w) * pow(clamp(1.0 - abs(d.x) * 2.2, 0.0, 1.0), 2.0)
			+ exp(-abs(d.x) / w) * pow(clamp(1.0 - abs(d.y) * 2.2, 0.0, 1.0), 2.0)) * 0.3;
	float r2 = dot(uv, uv);
	float core = exp(-r2 * 90.0) * 1.6 + exp(-r2 * 14.0) * 0.25;
	float tw = %s;
	float v = (sx + sy + dg + core) * tw;
	if (isnan(v) || isinf(v)) { v = 0.0; }
	v = max(v, 0.0);
	vec4 col = %s;
	ALBEDO = mix(vec3(1.0), tint.rgb * col.rgb, 0.45) * v * energy * fade * col.a
			* soft_edge(SCREEN_UV, VERTEX, INV_PROJECTION_MATRIX, 0.15);
}
""" % (["0.008", "1.0", "vec4(1.0)"] if quad else ["0.03", "0.6 + 0.4 * sin(TIME * 9.0 + inst.w * 1.7 + inst.z * 23.0)", "COLOR"])
		"ring":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;
uniform float t = 0.0;
uniform float fade = 1.0;
""" + BILLBOARD + """
vec3 hue(float h) {
	return clamp(abs(fract(h + vec3(0.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0) - 1.0, 0.0, 1.0);
}
void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float R = mix(0.12, 0.92, t);
	float wd = mix(0.03, 0.075, t) + fwidth(r);
	float d = (r - R) / wd;                                  // -1 inside .. +1 outside
	float band = smoothstep(1.0, 0.25, abs(d));
	vec3 spec = hue(clamp((1.0 - (d * 0.5 + 0.5)) * 0.8, 0.0, 0.8));   // red outside .. violet inside
	vec3 inner = vec3(0.25, 0.45, 1.0) * smoothstep(R, 0.0, r) * 0.1;   // (the old one's faint blue disc)
	float life = smoothstep(0.0, 0.08, t) * pow(1.0 - t, 1.4);
	ALBEDO = (spec * band * 1.8 + inner) * life * 1.8 * fade;
}
"""
		"vortex":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;
uniform vec4 tint : source_color = vec4(0.6, 0.3, 1.0, 1.0);
uniform float t = 0.0;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float a = atan(uv.y, uv.x);
	float R = mix(1.0, 0.04, t);                               // its edge closing in on them
	float arms = sin(a * 5.0 + log(max(r, 0.001)) * 7.0 + t * 14.0 + TIME * 3.0);
	arms = pow(max(arms, 0.0), 3.0);
	float n = texture(noise, vec2(a / 6.2832 + t * 0.5, r * 0.6 - t)).r;
	float body = smoothstep(R, R * 0.55, r) * smoothstep(R * 0.1, R * 0.45, r);
	float rim = exp(-pow((r - R) / (0.035 + fwidth(r)), 2.0));
	float life = smoothstep(0.0, 0.12, t) * (1.0 - smoothstep(0.88, 1.0, t));
	ALBEDO = tint.rgb * (arms * body * (0.5 + n) * 2.6 + rim * 1.1) * life;
}
"""
		"pull":
			sh.code = """shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, blend_mix, fog_disabled;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(1.0);
uniform float t = 0.0;
""" + BILLBOARD + """
void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float front = (1.0 - t) * 0.95;                            // a ring of bent air closing in
	float ring = smoothstep(0.18, 0.0, abs(r - front)) * smoothstep(0.0, 0.15, t);
	vec2 off = -normalize(uv + 0.0001) * ring * 0.03 * vec2(1.0, -1.0);
	ALBEDO = texture(screen_tex, SCREEN_UV - off).rgb + tint.rgb * ring * 0.25;
	ALPHA = step(0.002, ring) * clamp(ring * 4.0, 0.0, 1.0);
}
"""
		"voidcore":
			sh.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, unshaded, fog_disabled;
uniform vec4 tint : source_color = vec4(0.6, 0.3, 1.0, 1.0);
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform float fade = 1.0;
void fragment() {
	float f = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.2);
	float n = texture(noise, UV * vec2(3.0, 2.0) + vec2(TIME * 0.35, -TIME * 0.6)).r;
	vec3 dark = vec3(0.015, 0.0, 0.04);
	vec3 rim = tint.rgb * (2.2 + 2.4 * n);
	ALBEDO = mix(dark, rim, clamp(f * 1.5, 0.0, 1.0)) + tint.rgb * 0.12 * n;
	ALPHA = 0.94 * fade;
}
"""
		"flow":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;
uniform vec4 tint : source_color = vec4(0.6, 0.3, 1.0, 1.0);
uniform float energy = 2.0;
uniform float speed = 1.0;
uniform float len = 1.5;
uniform float fade = 1.0;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
varying float s;
void vertex() {
	s = clamp(0.5 + VERTEX.y / len, 0.0, 1.0);              // 0 at the head .. 1 at the tail's tip
	// the tail ripples back from head to tail, more the further back
	VERTEX.x += sin(s * 8.0 - TIME * 13.0 * speed) * 0.08 * s;
	VERTEX.z += cos(s * 6.0 - TIME * 10.0 * speed) * 0.06 * s;
}
void fragment() {
	float strands = texture(noise, vec2(UV.x * 2.0, s * 1.4 - TIME * 1.8 * speed)).r;
	strands = smoothstep(0.42, 0.85, strands);
	float face = pow(clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 0.8);
	float fall = pow(1.0 - s, 1.3) * smoothstep(0.0, 0.06, s);
	ALBEDO = (tint.rgb * (0.25 + 1.3 * strands) + vec3(0.9, 0.8, 1.0) * strands * fall * 0.35) * energy * fall * face * fade;
}
"""
		"gem_polish":
			sh.code = """shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, specular_schlick_ggx;
uniform float opacity = 1.0;
uniform vec3 gem_col = vec3(1.0, 0.1, 0.1);
uniform sampler2D env_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
void fragment() {
	// a cut stone: every facet flat (its own normal from the surface), the sky and the lights on its faces, the
	// world seen through it bent by each face, a fire inside that changes face to face, a bright rim at the edges
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(n, VIEW) < 0.0) n = -n;
	NORMAL = n;
	float f = pow(1.0 - clamp(dot(n, VIEW), 0.0, 1.0), 3.0);
	vec3 rv = reflect(-VIEW, n);
	vec3 fire = texture(env_tex, rv.xy * 0.5 + 0.5).rgb;
	vec3 behind = texture(screen_tex, SCREEN_UV + n.xy * 0.045).rgb;
	ALBEDO = gem_col * 0.32;
	ROUGHNESS = 0.05;
	SPECULAR = 0.7;
	EMISSION = gem_col * (behind * 0.22 + fire * 0.45 + vec3(f * 0.6));
	METALLIC = 0.0;
	ALPHA = clamp(opacity, 0.0, 1.0) * mix(0.88, 1.0, f);
}
"""
		"globe":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;
uniform vec4 tint : source_color = vec4(0.3, 0.45, 1.0, 1.0);
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform float fade = 1.0;
void fragment() {
	// swirling bands of blue light over a sphere, wound tighter toward its poles, brightest at its rim
	float f = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 1.6);
	float band = sin(UV.x * 6.2832 * 3.0 + UV.y * 14.0 - TIME * 7.0);
	band = pow(max(band, 0.0), 4.0);
	float n = texture(noise, UV * vec2(4.0, 2.0) + vec2(TIME * 0.6, 0.0)).r;
	ALBEDO = tint.rgb * (band * (0.5 + n) * 1.2 + f * 0.5) * fade;
}
"""
		"disk":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;
uniform vec4 tint : source_color = vec4(0.6, 0.3, 1.0, 1.0);
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform float t = 0.0;
uniform float fade = 1.0;
void fragment() {
	// the accretion disc: arms of void light turning faster as they spiral in, its inner edge bright and tightening
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float a = atan(uv.y, uv.x);
	float spin = TIME * 2.0 + t * 9.0 / max(r, 0.12);
	float arms = sin(a * 3.0 + log(max(r, 0.001)) * 6.0 + spin);
	arms = smoothstep(0.1, 1.0, arms);
	float n = texture(noise, vec2(a / 6.2832 * 2.0 + spin * 0.05, r * 1.5 - t)).r;
	float inner = mix(0.45, 0.06, t);
	float body = smoothstep(1.0, 0.55, r) * smoothstep(inner * 0.8, inner * 1.4, r);
	float edge = exp(-pow((r - inner) / (0.02 + fwidth(r)), 2.0));
	float side = 0.75 + 0.25 * sin(a + TIME * 0.5);            // (one side brighter, turning)
	float grow = smoothstep(0.0, 0.25, t);
	ALBEDO = (tint.rgb * (arms * body * (0.4 + n) * 1.6 * side) + mix(tint.rgb, vec3(1.0), 0.5) * edge * 2.5) * grow * fade;
}
"""
		"hole":
			sh.code = """shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, blend_mix, fog_disabled;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(0.6, 0.3, 1.0, 1.0);
uniform float rs = 0.1;                                          // its size (the event horizon) on this card
""" + BILLBOARD + """
void fragment() {
	// a black hole: black inside its horizon, a thin bright ring of light round it, and the world behind bent round
	// its edge - each point seen from further out, more so the nearer the edge (an Einstein ring from the screen)
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float horizon = rs * 1.0;
	float bend = rs * rs * 2.6 / max(r, 0.001);
	vec2 dir = uv / max(r, 0.001);
	vec2 off = dir * bend * 0.5 * vec2(1.0, -1.0);
	float edge_fade = smoothstep(1.0, 0.55, r);
	vec3 behind = texture(screen_tex, SCREEN_UV + off * edge_fade).rgb;
	float ring = exp(-pow((r - horizon * 1.5) / (0.012 + fwidth(r)), 2.0));
	float inside = smoothstep(horizon * 1.04, horizon * 0.96, r);
	vec3 c = mix(behind, vec3(0.0), inside) + mix(tint.rgb, vec3(1.0), 0.3) * ring * 2.4;
	ALBEDO = c;
	ALPHA = max(edge_fade, inside) * step(0.001, rs);
}
"""
		"wave":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;
uniform vec4 tint : source_color = vec4(0.6, 0.3, 1.0, 1.0);
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform float t = 0.0;
void fragment() {
	// the rebound: a soft ring of light rolling out over the ground, feathered at its back edge like the old disc
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float a = atan(uv.y, uv.x);
	float R = mix(0.05, 0.95, t);
	float n = texture(noise, vec2(a / 6.2832 * 6.0, r * 2.0 - t * 2.0)).r;
	float front = exp(-pow((r - R) / 0.03, 2.0));
	float feather = smoothstep(R - 0.25 - 0.1 * n, R, r) * step(r, R);
	float life = (1.0 - t) * smoothstep(0.0, 0.05, t);
	ALBEDO = mix(tint.rgb, vec3(1.0), 0.45) * (front * 2.2 + feather * (0.4 + 0.6 * n) * 0.8) * life;
}
"""
		"lava":
			sh.code = """shader_type spatial;
render_mode cull_back;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform float fade = 1.0;
void fragment() {
	// molten rock: a dark crust split by glowing cracks that crawl, hottest at its edges
	float n = texture(noise, UV * vec2(2.0, 1.0) + vec2(TIME * 0.05, 0.0)).r;
	float cracks = smoothstep(0.48, 0.55, n) * (1.0 - smoothstep(0.58, 0.68, n));
	float rim = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 2.0);
	ALBEDO = vec3(0.07, 0.045, 0.035);
	ROUGHNESS = 0.9;
	EMISSION = vec3(1.0, 0.38, 0.06) * (cracks * 7.0 + rim * 1.6) * fade;
}
"""
		"darkfire":
			sh.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec4 tint : source_color = vec4(0.6, 0.3, 1.0, 1.0);
""" + SOFT + BILLBOARD + """
void fragment() {
	float age = clamp(inst.y, 0.0, 1.0);
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float seed = inst.z * 17.0 + inst.w * 0.37;
	float n1 = texture(noise, UV * 0.8 + vec2(seed, TIME * 0.35 + seed)).r;
	float n2 = texture(noise, UV * 1.7 + vec2(-seed, TIME * 0.8)).r;
	float n = n1 * 0.65 + n2 * 0.35;
	float dens = clamp(1.0 - r * 1.1, 0.0, 1.0) * (0.35 + 1.3 * n) - age * 0.85;
	float a = smoothstep(0.0, 0.22, dens);
	float core = smoothstep(0.12, 0.5, dens);              // black at its heart, violet fire at its edges
	vec3 col = mix(tint.rgb * 1.3, vec3(0.02, 0.0, 0.04), core);
	float s = soft_edge(SCREEN_UV, VERTEX, INV_PROJECTION_MATRIX, 0.3);
	ALBEDO = col;
	ALPHA = a * 0.9 * COLOR.a * s;
}
"""
		"lightning":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;
uniform vec4 tint : source_color = vec4(0.6, 0.75, 1.0, 1.0);
uniform float fade = 1.0;
void fragment() {
	float x = abs(UV.x * 2.0 - 1.0);
	float glow = pow(clamp(1.0 - x, 0.0, 1.0), 2.5);
	float core = smoothstep(0.82, 0.96, 1.0 - x);
	ALBEDO = (tint.rgb * glow * 2.5 + vec3(0.9, 0.95, 1.0) * core * 6.0) * fade;
}
"""
		"band":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.86, 0.55, 1.0);
uniform float fade = 1.0;
void fragment() {
	float rim = pow(1.0 - abs(dot(NORMAL, VIEW)), 1.5);
	ALBEDO = tint.rgb * (0.6 + 2.4 * rim) * fade;
}
"""
		"ripple":
			sh.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;
uniform vec4 tint : source_color = vec4(0.12, 0.22, 1.0, 1.0);
uniform float t = 0.0;
uniform float fade = 1.0;
uniform float swirl = 2.0;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float a = atan(uv.y, uv.x);
	float n = texture(noise, UV * 1.5 + vec2(TIME * 0.05)).r;
	float band = smoothstep(0.25, 0.9, 0.5 + 0.5 * sin(r * 22.0 - a * swirl - TIME * 4.0 + n * 3.0));
	float outer = 0.25 + 0.75 * t;
	float m = smoothstep(outer, outer - 0.3, r) * smoothstep(0.02, 0.2, r);
	ALBEDO = tint.rgb * (0.3 + 0.75 * band);
	ALPHA = clamp(band * 0.85 + 0.2, 0.0, 1.0) * m * fade * tint.a;
}
"""
		"arcs":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;
uniform vec4 tint : source_color = vec4(0.4, 0.7, 1.0, 1.0);
uniform float t = 0.0;
uniform float fade = 1.0;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float a = atan(uv.y, uv.x);
	float ph = r * 16.0 - a * 3.0 - TIME * 6.0;
	float band = smoothstep(0.9, 1.0, sin(ph));
	float broken = smoothstep(0.35, 0.55, texture(noise, vec2(a * 0.3 + TIME * 0.7, r * 0.8 - TIME * 0.3)).r);
	float flick = 0.7 + 0.3 * sin(TIME * 47.0 + a * 5.0);
	float outer = 0.2 + 0.8 * t;
	float m = smoothstep(outer, outer - 0.2, r) * smoothstep(0.05, 0.2, r);
	ALBEDO = (tint.rgb * band * broken * flick * 3.0 + tint.rgb * 0.12 * (1.0 - r)) * m * fade;
}
"""
		"plasma_ring":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;
uniform vec4 tint : source_color = vec4(0.6, 0.1, 1.0, 1.0);
uniform float radius = 0.75;
uniform float width = 0.16;
uniform float fade = 1.0;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float a = atan(uv.y, uv.x);
	float ring = smoothstep(width, 0.0, abs(r - radius));
	float n = texture(noise, vec2(a * 0.5 + TIME * 0.6, r * 1.5 - TIME * 0.9)).r;
	ALBEDO = tint.rgb * ring * (0.3 + 1.6 * n) * 2.2 * fade;
}
"""
		"cracks":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.4, 0.08, 1.0);
uniform float t = 0.0;
uniform float fade = 1.0;
uniform float seed = 0.0;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
vec2 h2(vec2 p) { return fract(sin(vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3))) + seed) * 43758.5453); }
void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	vec2 p = uv * 3.5 + (texture(noise, UV * 0.7).rg - 0.5) * 0.6;
	vec2 c = floor(p);
	float f1 = 9.0;
	float f2 = 9.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = c + vec2(float(x), float(y));
			float d = length(g + h2(g) - p);
			if (d < f1) { f2 = f1; f1 = d; } else if (d < f2) { f2 = d; }
		}
	}
	float line = smoothstep(0.09, 0.0, f2 - f1);
	float reach = t * 1.1;
	float m = smoothstep(reach, reach - 0.25, r) * smoothstep(1.0, 0.75, r);
	float heat = 0.6 + 0.4 * sin(TIME * 5.0 + r * 9.0);
	vec3 col = mix(tint.rgb, vec3(1.0, 0.85, 0.45), smoothstep(0.03, 0.0, f2 - f1));
	ALBEDO = col * line * m * heat * fade * 2.6;
}
"""
		"wall":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;
uniform vec4 tint : source_color = vec4(0.3, 0.5, 1.0, 1.0);
uniform float fade = 1.0;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
void fragment() {
	float y = clamp(UV.y, 0.0, 1.0);                 // (past 1 between the strip's rows: pow() of a negative is NaN - black dots)
	float n = texture(noise, vec2(UV.x * 0.35, y * 0.5 - TIME * 1.3)).r;
	float body = pow(1.0 - y, 1.8) * smoothstep(0.0, 0.08, y + 0.02);
	float streak = smoothstep(0.35, 0.85, n);
	ALBEDO = tint.rgb * body * (0.3 + 1.3 * streak) * fade * 1.4;
}
"""
		"fissure_edge":
			sh.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;
uniform float fade = 1.0;
uniform float t = 0.0;
void fragment() {
	float x = abs(UV.x * 2.0 - 1.0);
	float reach = step(UV.y, t);
	ALBEDO = vec3(0.045, 0.03, 0.022);
	ALPHA = smoothstep(1.0, 0.35, x) * 0.85 * reach * fade;
}
"""
		"fissure":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.4, 0.08, 1.0);
uniform float fade = 1.0;
uniform float t = 0.0;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
void fragment() {
	float x = clamp(abs(UV.x * 2.0 - 1.0), 0.0, 1.0);
	float core = pow(1.0 - x, 1.5);
	float n = texture(noise, vec2(UV.y * 3.0, TIME * 0.4)).r;
	float reach = smoothstep(t, t - 0.06, UV.y);
	vec3 col = mix(tint.rgb, vec3(1.0, 0.85, 0.45), smoothstep(0.6, 1.0, core));
	ALBEDO = col * core * (0.5 + 1.0 * n) * reach * fade * 3.0;
}
"""
		"energy_line":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.2, 0.1, 1.0);
uniform float fade = 1.0;
uniform float t = 1.0;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
void fragment() {
	float x = abs(UV.x * 2.0 - 1.0);
	float glow = pow(clamp(1.0 - x, 0.0, 1.0), 1.6);
	float core = smoothstep(0.55, 0.95, 1.0 - x);
	float flow = texture(noise, vec2(UV.y * 6.0 - TIME * 1.5, 0.3)).r;
	float drawn = smoothstep(t + 0.02, t - 0.02, UV.y);
	ALBEDO = (tint.rgb * glow * (0.6 + 1.6 * flow) * 2.2 + vec3(1.0, 0.95, 0.85) * core * 1.6) * drawn * fade;
}
"""
		"prism":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;
uniform vec4 tint : source_color = vec4(0.6, 0.15, 1.0, 1.0);
uniform float fade = 1.0;
uniform float rainbow = 0.0;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
vec3 hue3(float h) { return clamp(abs(fract(h + vec3(0.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0) - 1.0, 0.0, 1.0); }
void fragment() {
	float u = fract(UV.x);
	float y = clamp(UV.y, 0.0, 1.0);
	float edge = smoothstep(0.07, 0.0, min(u, 1.0 - u)) * (0.4 + 0.6 * (1.0 - y));
	float top = smoothstep(0.93, 1.0, y) * 0.6;
	float body = pow(1.0 - y, 1.3);
	float n = texture(noise, vec2(UV.x * 0.4, y * 0.8 - TIME * 1.1)).r;
	float streak = smoothstep(0.45, 0.9, n);
	float rim = pow(clamp(1.0 - abs(dot(NORMAL, VIEW)), 0.0, 1.0), 2.5);
	vec3 col = tint.rgb;
	if (rainbow > 0.5) {                             // the crystal's iridescence: each face, its height and its tilt to you
		float h = UV.x * 0.1 + y * 0.6 + TIME * 0.35 + rim * 0.5;
		col = mix(tint.rgb, hue3(h) * 0.85 + 0.15, 0.75);
	}
	ALBEDO = col * (edge * 1.6 + top + body * (0.12 + 0.7 * streak) * (0.25 + 1.2 * rim)) * fade;
}
"""
		"groove":
			sh.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform vec4 hot : source_color = vec4(1.0, 0.42, 0.08, 1.0);
uniform float t = 0.0;
uniform float heat = 1.0;
uniform float fade = 1.0;
void fragment() {
	float x = clamp(UV.x, 0.0, 1.0);
	float c = abs(x * 2.0 - 1.0);                    // 0 in the split, 1 at the outer edge
	float open = smoothstep(t * 1.05 + 0.02, t * 1.05 - 0.02, UV.y);
	float n = texture(noise, vec2(UV.y * 5.0, x * 0.5)).r;
	// a cut in the ground, not a thing on it: scorched, broken soil either side going down into a black split
	float gap = smoothstep(0.45, 0.2, c + (n - 0.5) * 0.25);
	vec3 soil = mix(vec3(0.07, 0.05, 0.035), vec3(0.0), gap);
	// the split's floor: molten light, thin, flickering - orange, never white
	float core = smoothstep(0.22, 0.0, c + (n - 0.5) * 0.12);
	vec3 glow = hot.rgb * core * (0.55 + 0.7 * n) * 1.7 + vec3(1.0, 0.75, 0.35) * smoothstep(0.06, 0.0, c) * 0.5;
	ALBEDO = soil + glow * heat;
	ALPHA = mix(smoothstep(1.0, 0.45, c) * 0.55, 1.0, gap) * open * fade;
}
"""
		"wflame":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0, 0.5, 0.15, 1.0);
""" + BILLBOARD + """
void fragment() {
	float age = clamp(inst.y, 0.0, 1.0);
	vec2 uv = UV * 2.0 - 1.0;
	uv.y *= 0.8;
	float r = length(uv + vec2(0.0, 0.15));
	float seed = inst.z * 17.0 + inst.w * 0.37;
	float n1 = texture(noise, UV * vec2(0.8, 0.5) + vec2(seed, TIME * 0.9 + seed)).r;
	float n2 = texture(noise, UV * 1.6 + vec2(-seed, TIME * 1.7)).r;
	float n = n1 * 0.65 + n2 * 0.35;
	float dens = clamp(1.0 - r * 1.15, 0.0, 1.0) * (0.35 + 1.4 * n) - age * 0.9;
	float a = smoothstep(0.0, 0.2, dens);
	float heat = clamp(dens * 1.8, 0.0, 1.0);
	vec3 deep = tint.rgb * vec3(0.55, 0.25, 0.2);
	vec3 col = mix(deep, tint.rgb, smoothstep(0.05, 0.45, heat));
	col = mix(col, mix(tint.rgb, vec3(1.0, 0.92, 0.7), 0.7), smoothstep(0.65, 1.0, heat));
	ALBEDO = col * a * 2.4 * COLOR.rgb * COLOR.a;
}
"""
		"wvoid":
			sh.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, unshaded, fog_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(0.4, 0.1, 0.6, 1.0);
uniform float energy = 1.0;
uniform float grow = 0.004;
uniform mat4 to_holder;
uniform float cut0 = 0.0;
uniform float cut1 = 0.0;
uniform float flicker = 0.0;
uniform float halo = 0.0;
varying float reach;
void vertex() {
	reach = length((to_holder * vec4(VERTEX, 1.0)).xyz);
	VERTEX += NORMAL * grow;
}
void fragment() {
	float face = abs(dot(NORMAL, VIEW));
	float rim = pow(clamp(1.0 - face, 0.0, 1.0), 3.0);
	float mask = smoothstep(cut0, cut1, reach);
	float breathe = 0.92 + 0.08 * sin(TIME * 1.7 + reach * 0.05);
	// the blade swallowed into the dark, a faint violet edge; the halo a thin dark smudge round it
	ALBEDO = mix(vec3(0.012, 0.0, 0.02) + tint.rgb * rim * 0.35, vec3(0.01, 0.0, 0.015), halo);
	ALPHA = clamp(mask * energy * breathe * mix(0.97, 0.55 * pow(face, 2.0), halo), 0.0, 1.0);
}
"""
		"wshell":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_back, unshaded, fog_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.6, 0.25, 1.0);
uniform float energy = 1.0;
uniform float grow = 0.01;
uniform mat4 to_holder;
uniform float cut0 = 0.0;
uniform float cut1 = 0.0;
uniform float flicker = 0.0;
uniform float halo = 0.0;
varying float reach;
void vertex() {
	reach = length((to_holder * vec4(VERTEX, 1.0)).xyz);
	VERTEX += NORMAL * grow;
}
void fragment() {
	float rim = pow(clamp(1.0 - abs(dot(NORMAL, VIEW)), 0.0, 1.0), 2.0);
	float breathe = 0.75 + 0.25 * sin(TIME * 2.2 + reach * 0.08);
	float fl = mix(1.0, step(0.35, fract(sin(floor(TIME * 24.0) * 12.9898) * 43758.5453)), flicker);
	float mask = smoothstep(cut0, cut1, reach);
	float face = abs(dot(NORMAL, VIEW));
	float body = mix(0.4 + 2.4 * rim, 0.45 * pow(face, 2.5), clamp(halo, 0.0, 1.0));   // (the halo: a soft swollen glow round the blade)
	if (halo > 1.5) {                                // (an aura: brightest just outside the blade's outline, soft both ways)
		body = 1.1 * pow(1.0 - face, 1.3) * smoothstep(0.0, 0.4, face);
	}
	ALBEDO = tint.rgb * body * breathe * fl * energy * mask;
}
"""
		"aura_arc":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;
uniform vec4 tint : source_color = vec4(1.0);
uniform float arc = 0.6;
uniform float fade = 1.0;
varying float ang;
void vertex() {
	ang = atan(VERTEX.z, VERTEX.x);
}
void fragment() {
	float a = fract(ang / 6.2831853 + 0.5);
	float m = a < arc ? pow(a / arc, 1.8) * smoothstep(arc, arc - 0.015, a) : 0.0;
	float rim = pow(clamp(1.0 - abs(dot(NORMAL, VIEW)), 0.0, 1.0), 1.2);
	vec3 c = mix(tint.rgb, vec3(1.0), smoothstep(0.75, 1.0, a / arc) * 0.6);
	ALBEDO = c * (0.9 + 2.0 * rim) * m * fade * 1.5;
}
"""
		"aura_column":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;
uniform vec4 tint : source_color = vec4(1.0);
uniform float energy = 1.0;
uniform float fade = 1.0;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
void fragment() {
	float v = UV.y;
	float n = texture(noise, vec2(UV.x * 3.0, v * 0.35 + TIME * 0.45)).r;
	float n2 = texture(noise, vec2(UV.x * 7.0 + 0.3, v * 0.6 + TIME * 0.8)).r;
	float streak = pow(smoothstep(0.4, 0.85, n * 0.7 + n2 * 0.4), 1.4);
	float ends = smoothstep(0.0, 0.3, v) * smoothstep(1.0, 0.75, v);
	float rim = pow(clamp(1.0 - abs(dot(NORMAL, VIEW)), 0.0, 1.0), 1.5);
	ALBEDO = tint.rgb * (0.15 + 0.9 * rim) * (0.35 + 1.8 * streak) * ends * fade * energy;
}
"""
		"aura_bubble":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_back, unshaded, fog_disabled;
uniform vec4 tint : source_color = vec4(1.0);
uniform float fade = 1.0;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
void fragment() {
	float face = abs(dot(NORMAL, VIEW));
	float rim = pow(1.0 - face, 2.5);
	float n = texture(noise, UV * vec2(3.0, 2.0) + vec2(TIME * 0.05, TIME * 0.08)).r;
	float shimmer = smoothstep(0.55, 0.8, n) * 0.35;
	float sheen = pow(max(dot(NORMAL, normalize(vec3(-0.45, 0.6, 0.66))), 0.0), 60.0) * 0.9;   // (a glassy highlight, high on one side)
	ALBEDO = tint.rgb * (0.02 + 1.3 * rim + shimmer * rim) * fade + vec3(sheen) * fade;
}
"""

		"void_whirl":
			sh.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;
uniform vec4 tint : source_color = vec4(0.42, 0.22, 1.0, 1.0);
uniform float t = 0.0;
uniform float fade = 1.0;
uniform float arms = 3.0;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float a = atan(uv.y, uv.x);
	float n = texture(noise, UV * 1.3 + vec2(TIME * 0.04, -TIME * 0.03)).r;
	float n2 = texture(noise, UV * 3.1 - vec2(TIME * 0.07, TIME * 0.05)).r;
	// the client's whirl: broad arms winding out from the middle, turning
	float ph = a * arms + r * 7.5 - TIME * 2.4 + n * 2.2;
	float arm = 0.5 + 0.5 * sin(ph);
	float body = smoothstep(0.25, 0.9, arm);
	float lead = smoothstep(0.07, 0.0, abs(arm - 0.62)) * (0.4 + 0.9 * n2);   // a glowing seam along each arm's edge
	float outer = 0.18 + 0.82 * t;
	float m = smoothstep(outer, outer - 0.32, r) * smoothstep(0.0, 0.12, r);
	float k = m * fade;
	// the ground under it bent, as through deep dark water, and darkened
	vec2 off = (vec2(n, n2) - 0.5) * 0.05 * (0.4 + body) * k;
	vec3 bg = textureLod(screen_tex, SCREEN_UV + off, 0.0).rgb;
	vec3 deep = vec3(0.02, 0.0, 0.05);
	vec3 col = mix(bg, deep, (0.4 + 0.5 * body) * k);
	col += tint.rgb * (lead * 1.25 + body * 0.05) * k;
	ALBEDO = col;
	ALPHA = clamp(k * 1.4, 0.0, 1.0);
}
"""
		"smoke_penta":
			sh.code = """shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.36, 0.12, 1.0);
uniform float t = 0.0;
uniform float fade = 1.0;
uniform float rot = 0.0;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
float seg(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h);
}
float sigil(vec2 p, float R, float a0) {
	float d = abs(length(p) - R * 1.1);
	for (int i = 0; i < 5; i++) {
		float a = a0 + 6.2831853 * float(i) / 5.0;
		float b = a0 + 6.2831853 * float(i + 2) / 5.0;
		d = min(d, seg(p, R * vec2(cos(a), sin(a)), R * vec2(cos(b), sin(b))));
	}
	return d;
}
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	// the smoke blown about: the figure seen through a slow turbulence, more torn as it spreads
	vec2 w = vec2(texture(noise, p * 1.2 + vec2(TIME * 0.11, -TIME * 0.07)).r,
			texture(noise, p * 1.2 + vec2(-TIME * 0.09, TIME * 0.13) + 0.37).r) - 0.5;
	vec2 pw = p + w * (0.1 + 0.12 * t);
	float R = 0.55 * (0.55 + 0.45 * smoothstep(0.0, 0.3, t));
	float wid = 0.014 + 0.018 * t;
	float d = sigil(pw, R, rot);
	float line = exp(-d * d / (wid * wid));
	float haze = exp(-d * d / (wid * wid * 12.0)) * 0.12;
	// echoes of the figure rippling out from it, wider, softer and fainter
	float rip = 0.0;
	for (int j = 0; j < 3; j++) {
		float e = clamp(t * 1.5 - float(j) * 0.3, 0.0, 1.0);
		float sc = 1.0 + 0.55 * e;
		float dj = sigil(pw / sc, R, rot + 0.2 * e) * sc;
		float wj = wid * (1.3 + 2.0 * e);
		rip += exp(-dj * dj / (wj * wj)) * (1.0 - e) * step(0.001, e) * 0.4;
	}
	// torn into wisps
	float s1 = texture(noise, pw * 2.3 * (1.0 - 0.25 * t) + vec2(0.0, -TIME * 0.35)).r;
	float s2 = texture(noise, pw * 5.1 + vec2(TIME * 0.21, TIME * 0.17)).r;
	float wisp = smoothstep(0.38, 0.9, s1 * 0.65 + s2 * 0.5);
	float body = line * (0.2 + 1.2 * wisp) + (haze + rip) * wisp;
	float edge = smoothstep(1.0, 0.8, r);
	vec3 hot = mix(tint.rgb, vec3(1.0, 0.93, 0.8), clamp(line * wisp * 0.55, 0.0, 1.0));
	ALBEDO = hot * body * edge * fade * 1.35;
}
"""
		"pinch_ring":
			sh.code = """shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, blend_mix, fog_disabled;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float r = 0.5;
uniform float pull = 1.0;
uniform float glow = 0.4;
uniform float fade = 1.0;
void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
			vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
			vec4(0.0, 0.0, 0.0, 1.0));
}
void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float d = length(uv);
	float a = atan(uv.y, uv.x);
	float n = texture(noise, vec2(a * 0.32 + TIME * 0.3, d * 0.7 - TIME * 0.5)).r;
	float w = 0.07 + 0.08 * r;
	float ring = smoothstep(w, 0.0, abs(d - r - (n - 0.5) * 0.06));
	// the air bent with it: pushed out as it swells, pulled in after it as it snaps back
	vec2 off = normalize(uv + 0.0001) * ring * 0.03 * pull * vec2(1.0, -1.0);
	vec3 bent = texture(screen_tex, SCREEN_UV - off).rgb;
	float g = ring * glow * (0.6 + 0.8 * n);
	ALBEDO = bent + tint.rgb * g;
	ALPHA = clamp(ring * 3.0, 0.0, 1.0) * fade * step(d, 0.99);
}
"""
	_shaders[kind] = sh
	return sh


# ---------------------------------------------------------------- small helpers that live in the scene
## Follows a node (a bolt, a hand's glow, a character) while it's there; then lets its particles finish and goes.
class Follow extends Node3D:
	var target: Node3D
	var offset := Vector3.ZERO
	var hold_for := -1.0                       # stop following / emitting after this long (-1: while the target lives)
	var lifetime_after := 1.0
	var _t := 0.0
	var _done := false

	func _process(dt: float) -> void:
		_t += dt
		if _done:
			return
		var gone: bool = target == null or not is_instance_valid(target) or not target.is_inside_tree() \
				or target.get("winding_down") == true or (hold_for > 0.0 and _t > hold_for)
		if not gone:
			global_position = target.global_position + offset
			return
		_done = true
		for c in find_children("*", "GPUParticles3D", true, false):
			(c as GPUParticles3D).emitting = false
		for c in get_children():
			if c is OmniLight3D:
				var fl: Node = c.get_child(0) if c.get_child_count() > 0 else null
				if fl is Flicker:
					fl.create_tween().tween_property(fl, "base", 0.0, 0.4)
				else:
					c.create_tween().tween_property(c, "light_energy", 0.0, 0.4)
			elif c is MeshInstance3D:
				c.create_tween().tween_property(c, "scale", Vector3.ONE * 0.01, 0.3)
		get_tree().create_timer(lifetime_after).timeout.connect(queue_free)


## Turns round its parent (orbiting runes).
class Orbit extends Node3D:
	var speed := 1.0

	func _process(dt: float) -> void:
		rotation.y += speed * dt


## A point spiralling up round its parent (the heal's two streams).
class Spiral extends Node3D:
	var radius := 0.5
	var rise := 1.0
	var phase := 0.0
	var turns_per_s := 1.0
	var until := 2.0
	var _t := 0.0

	func _process(dt: float) -> void:
		_t += dt
		var a := phase + _t * TAU * turns_per_s
		var h := clampf(_t / until, 0.0, 1.0)
		position = Vector3(cos(a) * radius * (1.0 - 0.3 * h), 0.1 + h * rise * 1.6, sin(a) * radius * (1.0 - 0.3 * h))


## A fire's light flickering.
class Flicker extends Node:
	var light: OmniLight3D
	var base := 1.0
	var _t := randf() * 10.0

	func _process(dt: float) -> void:
		_t += dt
		if light == null or not is_instance_valid(light):
			queue_free()
			return
		var k := 0.85 + 0.1 * sin(_t * 23.0) + 0.07 * sin(_t * 37.0 + 1.3) + 0.05 * sin(_t * 9.0)
		light.light_energy = maxf(base, 0.0) * k
