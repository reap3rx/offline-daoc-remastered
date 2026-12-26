class_name Player
extends CharacterBody3D
## Player character with two movement modes, chosen in the (temporary) Esc menu and saved; player only, bots are
## decided separately (owner 2026-10-09):
##   modern (default, WoW-style): full-speed strafing, A/D strafe while the right mouse is held, 65% backpedal, body
##     leans into diagonals, strafing plays the run cycle turned toward the side
##   classic (DAoC): A/D always turn, Q/E side-step at the slow side-step speed with the client's side-step clips,
##     slow backward walk, no lean
## Controls (modern):
##   W forward, S backpedal (65% speed), A/D turn, Q/E strafe (A/D strafe while the right mouse button is held)
##   right mouse: steer (character turns with the mouse), left mouse: orbit the camera only, both: run forward
##   keys from Keybinds (the client's keyboard.dat presets): Space jump, NumLock run lock, ScrollLock walk, T torch;
##   wheel zoom. Swimming stays on the surface (1.65: no diving before Trials of Atlantis)
## Strafing is full run speed. Animations are the client's own clips at the client's rates (nif_character.py).
## Fly mode (set_flying, F6 in the viewer): free flight where the camera points, Space up, Ctrl down, Shift fast.

const Mounts := preload("res://game/world/mounts.gd")
const QUIVER_MODELS := {1: 4250, 2: 4251, 3: 4252}   # objects.csv Alb / Mid / Hib Quiver (behind a stowed bow)
const RUN_SPEED := 191.0 * 0.025       # DAoC base run speed (191 units/s) in metres per second
const BACK_SPEED := RUN_SPEED * 0.65   # backpedal, as in WoW
const WALK_SPEED := RUN_SPEED * 0.35
const SWIM_SPEED := RUN_SPEED * 0.65
const TURN_RATE := PI                  # keyboard turning, radians per second (180 degrees)
const MOUSE_TURN := 0.005
const JUMP_VELOCITY := 4.6
const GRAVITY := 18.0
const AIR_CONTROL := 0.1               # how much steering survives in the air
const SWIM_DEPTH := 1.25               # water deeper than this over the ground: you swim (shallower: you wade)
const SWIM_FLOAT := 0.3                # swimming, the feet hang this far under the surface: the swim pose is flat
									   # (head 0.47 m over the feet), so the head and upper back stay out of the water
									   # (owner 2026-10-10: at 1.25 m the swimmer was under the surface)
# classic DAoC side-step and backward speed: the figure's stride per side-step / back-walk cycle in gamedata
# monnifs.csv (75 units per 1 s clip), i.e. the speed at which the client's own clips play naturally (gap-fill reading)
const CLASSIC_SIDE_SPEED := 75.0 * 0.025
const CLASSIC_BACK_SPEED := 75.0 * 0.025
# Ground movement copies the client's player update (game.dll 0x4365b2, see WORLD IMPORT LESSONS.md):
#   1. move; 2. ground pick straight down from max(64 units, this frame's drop) above the feet: any floor found above
#   the feet lifts the player onto it (this is the client's step-up: anything up to 64 units = 1.6 m that the pick
#   sees); 3. walls: the collider is tested against collision geometry only, contact normals flattened (pure walls);
#   4. second pick: floor within 1 unit below -> stand on it, else airborne and gravity takes over (no step-down snap).
const PICK_LIFT := 64.0 * 0.025
const FLOOR_SNAP := 1.0 * 0.025
const FALL_HEIGHT := 16.0 * 0.025       # client: only more than 16 units above the floor counts as falling (fall flags at
                                       # game.dll 0x4369e0); smaller drops while walking (downhill, off a step) follow the
                                       # ground, so running down a slope never switches to the falling animation
# The client's wall collider bottom sits above the feet: entity+0x44 is 0 for players (it is the random hover height
# of floating monsters), so the lift comes from the figure's bounding volume, which isn't readable statically. Pinned by
# client data: at the Mag Mell platform the model's own COLLIDEE mesh (houtwall 'collider ext08') covers the 0.26 m
# edge and the client still walks up it, so the bottom is above 0.26 m. Raised 2026-10-09 by the next client case: the
# Lethantis Association tower's stairs (Campacorentin Forest) have 0.37 m and 0.40 m risers (16 units, measured with
# tests/steps_probe.gd) that a walking player climbs in the client, so the bottom is above 0.40 m. Raised 2026-10-11 by
# the owner's old-client video: Caer Gothwaite's doorway (Isle of Glass, 1098 / 1370) has a 0.59 m threshold the client
# walks through without jumping (tests/step_probe.gd stopped at it at 0.45), so the bottom is above 0.59 m. The bots use
# this same value (BotSim reads it from here - bots and players share rules, owner).
const COLLIDER_LIFT := 0.62
const STEP_LEAD := 0.25                 # the wall collider's radius: where the leading-edge floor pick looks
# Too steep to stand on (owner 2026-11-01: "I was able to run up the side of the walls" - a keep's battered walls are
# floors to the pick): ground steeper than this can't be walked up, and standing on it you slide down off it. Stairs
# are unaffected (their treads are flat; the step-up lifts you over the risers), and so is a short steep face - the
# owner's 2026-11-02 video: a hut's stone footing, 0.7 m of sloped stones, stopped you at the door. Only ground that
# stays steep for STEEP_RUN_M counts (a wall's face does; a footing, a sill or a bevel doesn't).
const MAX_SLOPE_DEG := 55.0
const SLIDE_MPS := 7.0                   # sliding down ground too steep to stand on
const STEEP_RUN_M := 1.2                 # how far up the slope it must keep rising that steeply
# Ladders (game.dll RE 2026-10-10): touching a 'climb' wall (ZoneLoader ClimbBodies) puts the client in move state 7
# ("You start climbing."): forward climbs at 85 units/s x min(1, speed / 100), back climbs down at the same rate
# (0x439d19); landing while climbing down, or a jump, ends it ("You are no longer climbing.", 0x436b20 / 0x438731).
const CLIMB_SPEED := 85.0 * 0.025
# camera distance, from the client (game.dll 0x4ac407 clamps "cameradistance" to 50..500 units; 1500 only while linked
# to a siege engine / mount, 0x43f60c): 1.25 m to 12.5 m. Test runs keep a free camera (free_camera).
const CAM_MIN := 50.0 * 0.025
const CAM_MAX := 500.0 * 0.025
const CAM_MAX_FREE := 40.0
const CAM_PITCH := deg_to_rad(50.0)     # client: camera pitch clamped to -50..50 degrees (game.dll 0x4ac471)
# The torch, from the client (game.dll 0x43e5a4 "torch on" -> 0x47d4f4): two white point lights on a node 128 units
# (3.2 m) above the figure. Light 1: dimmer 200 x 0.01 = 2.0; light 2 (lights only scene group 0x2459dbc, not drawn
# yet): 200 x 0.0025 = 0.5. Both fall off as 1 / (0.006 d + d^2 / 147456) (d in units): full at ~6.8 m, about 0.6 at
# 10 m, 0.2 at 20 m. On by default, saved ("torchmode" in the client's user.dat); T (or Shift+T) toggles it.
const TORCH_HEIGHT := 128.0 * 0.025
const TORCH_RANGE := 30.0
const TORCH_ENERGY := 3.0              # mine: client dimmer 2.0 against the zone lights' 1.5 -> 2.2 base in this engine
const FLY_SPEED := 18.0
const FLY_FAST := 70.0

var zone: ZoneLoader
var region: RegionWorld                  # seamless zones: the ground / water of whichever loaded zone you stand over
var edges: Node                          # the world's edge (world/edge_veil.gd): you stop short of it (allows)
var in_combat := false                 # attack mode: weapon drawn, combat idle (Combat)
var combat_stance := ""                 # "" one-hand, "2h", "staff", "pole" (WeaponModels.stance)
var dead := false
var sitting := false                   # /sit (Combat.sit): sit_down once, then sit_idle until standing up
var speed_mult := 1.0                  # sprint (x1.3, Abilities)
var warding := false                   # the Mana Shield is up (ActionCombat / ManaShield.cs): you walk
var cc := ""                           # "stun" / "mez" / "root" from monster spells (Casting): no moving
var snare_mult := 1.0                  # snares: the run speed's share left
var shade := false                       # a Necromancer with a servant up (Pets)
var riding := false                     # on a stable horse (HorseRoutes moves you; jump gets you off)
var mount: Node3D = null                # your own horse under you (the server's ControlledHorse: Mounts) - you still steer
var ride_clip := "ride_horse"          # the rider's pose: ride_horse, or a flight's ride_griffon / _amphitere / _dragonfly
var stealth_mult := 1.0                 # hidden: Abilities.toggle_stealth's speed share
var encumbrance := 1.0                  # PlayerData.encumbrance_mult (refreshed when the inventory changes)
var buff_speed := 1.0                  # speed buffs (Combat from Casting's buff sums): Value % of normal
var _death_played := false
var _action := ""                       # a one-shot clip playing over idle: a swing, a flinch
var _action_left := 0.0
var _gear: Array = []                   # weapon holders on the attach bones
var char_yaw := 0.0                    # where the character faces; forward = -Z rotated by this
var cam_yaw := 0.0                     # camera heading (differs from char_yaw while orbiting with the left mouse)
var cam_pitch := -0.22
var cam_distance := 5.5
var swimming := false
var climbing := false                    # on a ladder (state 7)
var _climb_vy := 0.0
signal landed(fall_speed_units: float)   # touched ground from a fall: the downward speed (units / s)
var flying := false
var autorun := false
# /follow, /stick, /face (patch notes 2001: /follow "until you break off by moving in another direction"; /stick to
# fight closely, "breaks if the target gets outside of a certain range"; /face auto-faces a target)
var track_target: Node3D = null
var track_mode := ""                    # "", "follow", "stick", "face"
var track_name := ""
const FOLLOW_GAP_M := 3.0
const STICK_GAP_M := 1.4
const TRACK_START_M := 1000 * 0.025     # "unless you are relatively close to them"
const STICK_BREAK_M := 1500 * 0.025
var walking := false
var _pad_walk := false                 # a gamepad stick pushed only part way: the legs walk (Pad)
var force_clip := ""                   # tests: hold one animation regardless of movement
var movement_mode := "modern"          # "modern" or "classic" (Esc menu)
var input_enabled := true              # false while a menu is open
var mouse_sensitivity := 1.0           # Options: CONTROLS
var invert_mouse := false
var _lmb_world := false                # mouse buttons pressed on the world (not on an interface window)
var _rmb_world := false
var _cursor_at := Vector2.ZERO          # where the cursor was when a mouse-look drag began
# Action Combat (ActionCombatMode, owner 2026-10-26): the mouse always looks and steers (no button held), A/D strafe,
# the mouse buttons fight. action_cursor: the cursor is out for the interface (Alt held) - the mouse doesn't look.
var action_mode := false
const FREE_TURN_RATE := 12.0             # action combat free look: how fast the body turns to where you run
var action_cursor := false
var aiming := false                     # drawing a bow in action combat: you stand to shoot (turning still aims)
var aim_move := false                   # ... a moving shot: you walk at half speed while drawing (owner 2026-11-20)
var _defend_clip := ""                  # the parry / block / evade you just tried (a blow landing cuts it off)
var _defend_slow_left := 0.0            # ... and while it plays you move at half speed
var cam_kick := 0.0                      # a landed blow's small camera jolt (decays)
var cam_shake := 0.0                     # a hard hit taken - a monster's heavy blow, cone, slam: the view shakes (decays; ActionCombat._struck)
var shoulder := Vector2.ZERO             # action combat's over-the-shoulder view: metres right / up (Camera3D offsets)
var _dash := Vector3.ZERO               # a dodge's burst (world velocity, decays)
const AC_BUTTONS := ["ac_attack", "ac_parry", "ac_position", "ac_reactive", "ac_chain", "ac_dodge", "ac_cursor",
		"ac_interact", "ac_shot", "ac_crit_shot", "ac_parry_only", "ac_lock"]
var _charge_fx: Node3D = null            # the heavy attack's charge: a glow on the weapon (the game's weapon effects)
var _dash_left := 0.0
var grounded := false
var _air_time := 0.0                   # seconds off the ground (the falling pose waits a moment)
var hold_frames := 12                   # after a spawn / teleport: stand still until the floors are in the physics world
var _floor_n := Vector3.UP               # the last floor pick's surface normal (_floor_below)
var _last_footing := Vector3.ZERO       # the last spot stood on (a fall into the void comes back here)
var free_camera := false               # test runs only: zoom out past the client's limit
var torch: OmniLight3D
var torch_on := true
var _strides := {}                     # monnifs.csv strides (units per cycle) from the character's .json sidecar
var _clip_len := {}

var _model: Node3D
var sounds: CharacterSounds             # footsteps / swim strokes from the client's creature sound sheet
var _figure := ""
var _anim: AnimationPlayer
var _pivot: Node3D
var _arm: SpringArm3D
var _body_offset := 0.0                # model lean toward diagonal movement, like WoW's 45-degree run
var camera: Camera3D


func _ready() -> void:
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = STEP_LEAD                           # (0.35 caught the next riser of steep stairs before the lift)
	capsule.height = 1.8 - COLLIDER_LIFT
	shape.shape = capsule
	shape.position.y = COLLIDER_LIFT + capsule.height * 0.5
	add_child(shape)
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING   # every contact is a wall (the client flattens normals)
	collision_layer = 0
	collision_mask = ZoneLoader.LAYER_WALL
	# encumbrance follows the inventory and strength (buffs / debuffs change it too)
	# (the launcher's server game: the server decides your speed - its MaxSpeed packet, encumbrance included -
	# ServerWorld sets `encumbrance` from it; the game's own weight sums don't apply)
	if not Server.active:
		PlayerData.hook(self, PlayerData.inventory_changed, func(): encumbrance = PlayerData.encumbrance_mult())
		PlayerData.hook(self, PlayerData.effects_changed, func(): encumbrance = PlayerData.encumbrance_mult())
		encumbrance = PlayerData.encumbrance_mult()

	torch = OmniLight3D.new()
	torch.name = "Torch"
	torch.position.y = TORCH_HEIGHT
	torch.light_color = Color.WHITE
	torch.omni_range = TORCH_RANGE
	torch.omni_attenuation = 1.0
	torch.shadow_enabled = false                         # the client's fixed-function point lights cast no shadows
	torch.light_volumetric_fog_energy = 0.25             # (remastered fog: no bright ball of haze round you)
	add_child(torch)
	var cfg := UiArt.load_settings()
	set_torch(bool(cfg.get_value("player", "torch", true)))
	mouse_sensitivity = float(cfg.get_value("player", "mouse_sensitivity", 1.0))
	invert_mouse = bool(cfg.get_value("player", "invert_mouse", false))
	_register_torch.call_deferred()

	_pivot = Node3D.new()
	_pivot.position.y = 1.55
	add_child(_pivot)
	_arm = SpringArm3D.new()
	_arm.spring_length = cam_distance
	_arm.collision_mask = ZoneLoader.LAYER_WALL | ZoneLoader.LAYER_FLOOR | ZoneLoader.LAYER_SCENERY
	# a small sphere swept along the arm, not a thin ray (owner 2026-10-28: the camera clipped through walls and
	# terrain - a ray let the near plane cut into a wall it grazed); _process also keeps it above ground and water
	var cam_ball := SphereShape3D.new()
	cam_ball.radius = CAM_BALL
	_arm.shape = cam_ball
	_arm.margin = 0.05
	_arm.add_excluded_object(get_rid())
	_pivot.add_child(_arm)
	camera = Camera3D.new()
	camera.far = 1500.0
	camera.fov = 70.0
	_arm.add_child(camera)
	camera.make_current()


func set_model(path: String) -> void:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK:
		push_warning("player model missing: " + path)
		return
	_model = doc.generate_scene(state) as Node3D
	add_child(_model)
	var meta_path := path.get_basename() + ".json"
	if FileAccess.file_exists(meta_path):
		var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(meta_path))
		_strides = meta.get("strides_units", {})
		_clip_len = meta.get("clip_seconds", {})
		_figure = String(meta.get("sound_figure", meta.get("figure", "")))   # Catacombs cel_m uses the Celt sound set
	var players := _model.find_children("*", "AnimationPlayer", true, false)
	if players.size() > 0:
		_anim = players[0] as AnimationPlayer
		_set_loops()
		Fig3Figure.add_rest_reset(_anim)                     # bones a clip doesn't key go back to rest
		_play("idle")
		var idx = JSON.parse_string(FileAccess.get_file_as_string("res://content/sounds/sounds.json"))
		var sound_set := int(idx.get("model_sound_sets", {}).get(_figure, 0)) if idx is Dictionary else 0
		if sound_set > 0:
			sounds = CharacterSounds.new()
			sounds.name = "Sounds"
			add_child(sounds)
			sounds.setup(_model, _anim, sound_set)
	for node in _model.find_children("*", "MeshInstance3D", true, false):
		var mesh := (node as MeshInstance3D).mesh
		for i in mesh.get_surface_count():
			var mat := mesh.surface_get_material(i) as StandardMaterial3D
			if mat and mat.albedo_texture:
				var img := mat.albedo_texture.get_image()
				img.generate_mipmaps()
				mat.albedo_texture = ImageTexture.create_from_image(img)
				mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_apply_model_yaw()


## A Catacombs race figure made on the character screens (CharacterStore entry: prefix + look).
func set_figure(c: Dictionary) -> void:
	var fig := Fig3Figure.new()
	fig.name = "Figure"
	add_child(fig)
	if not fig.load_figure(String(c.get("prefix", "cel_m"))):
		fig.queue_free()
		return
	fig.set_hd(true)                                     # (your own figure: the HD head, where the race has one)
	fig.cloth_sim = true                                 # (claude 2026-12-14, cloak cloth) your cloak a real cloth
	fig.set_meta("cloth_ticked", true)                   # (round 3) moved in physics ticks: the cloth steps with them
	fig.apply(c.get("look", {}))
	_model = fig
	_anim = fig.anim
	_set_loops()
	_strides = fig.meta.get("strides_units", {})
	_clip_len = fig.meta.get("clip_seconds", {})
	var sound_set := int(fig.meta.get("sound_set", 0))
	if sound_set > 0 and _anim:
		sounds = CharacterSounds.new()
		sounds.name = "Sounds"
		add_child(sounds)
		sounds.setup(fig.model, _anim, sound_set)
	_play("idle")
	_apply_model_yaw()
	refresh_gear.call_deferred()                           # the worn weapons, sheathed


## The server changed your model (ModelChange): a necromancer's shade, a berserker's Vendo form, an illusion - drawn
## as that monster model (monsters.json entry with "gltf") with its own clips; your race model again (an entry
## without "gltf") puts your figure and gear back (owner 2026-10-11: necromancers didn't become shades).
var _morph: Node3D
var _morph_casts := {}                         # a morph model's casting clips (monsters.json cast_clips)
var _unmorphed := {}                     # your figure while morphed: model, anim, strides, clip lengths


func morph(info: Dictionary) -> void:
	if hidden_look:
		_apply_hidden_look.call_deferred()                 # (the new figure goes see-through too)
	if _morph and is_instance_valid(_morph):
		_morph.queue_free()
	_morph = null
	if not _unmorphed.is_empty():
		_model = _unmorphed.model
		_anim = _unmorphed.anim
		_strides = _unmorphed.strides
		_clip_len = _unmorphed.clip_len
		_unmorphed = {}
		_morph_casts = {}
		if _model:
			_model.visible = true
	var path := String(info.get("gltf", ""))
	if path == "" or _model == null:
		_apply_model_yaw()
		return
	# the glTF with its skin, as the NPC views load it (the packed .scn has its textures taken out - drawn untextured,
	# your shade was a plain solid figure)
	var m: Node3D = null
	var ps := NpcManager._pack_model(path)
	if ps:
		m = ps.instantiate() as Node3D
	if m == null:
		push_warning("morph model missing: " + path)
		return
	_unmorphed = {"model": _model, "anim": _anim, "strides": _strides, "clip_len": _clip_len}
	_model.visible = false                                 # your figure and the gear on its bones
	m.scale *= float(info.get("scale", 1.0))
	m.position.y += Npc.figure_look(m, info, get_instance_id())   # skin alpha + hover (the shade floats, see-through)
	add_child(m)
	_morph = m
	_model = m
	var players := m.find_children("*", "AnimationPlayer", true, false)
	_anim = players[0] as AnimationPlayer if players.size() > 0 else null
	_set_loops()
	if _anim:
		Fig3Figure.add_rest_reset(_anim)
	_strides = info.get("strides_units", {})
	_clip_len = info.get("clip_seconds", {})
	_morph_casts = info.get("cast_clips", {})            # (its anim set's own clip per casting style: Npc.clip_for)
	_apply_model_yaw()
	_play("idle")


## The client's clamp clips play once (jump, land, death, swings, flinch, parry, evade); the rest loop.
func _set_loops() -> void:
	if _anim == null:
		return
	for clip in _anim.get_animation_list():
		_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR if Fig3Figure.loops(clip) else Animation.LOOP_NONE


func _play(clip: String, speed := 1.0) -> void:
	if _anim == null or not _anim.has_animation(clip):
		return
	var fig := _model as Fig3Figure
	var cur := String(_anim.current_animation)
	if fig and Fig3Figure.is_stop_clip(cur) and Fig3Figure.idle_like(clip):
		_anim.speed_scale = 1.0                            # (a stop playing out: the idle is queued after it)
		return
	if cur != clip:
		_anim.clear_queue()
		# stopping: the stride's own stop for the foot that plants next (Fig3Figure.stop_clip_for; step 6)
		var stop := fig.stop_clip_for(cur, _anim.current_animation_position, clip) if fig and Fig3Figure.idle_like(clip) \
				and (cur == "run" or cur == "walk") else ""
		if stop != "":
			_anim.play(stop, Fig3Figure.xfade(_model, 0.1))
			_anim.queue(clip)
			_anim.speed_scale = 1.0
			return
		# (between the stances - the idle and a guard - a slower blend: the weapon comes up, not snaps)
		_anim.play(clip, Fig3Figure.xfade(_model, 0.3 if Fig3Figure.idle_like(clip) and Fig3Figure.idle_like(cur) else 0.15))
		var at := fig.lower_phase(clip) if fig else -1.0
		if at < 0.0 and fig and (clip == "run" or clip == "walk") and (Fig3Figure.idle_like(cur) or Fig3Figure.is_stop_clip(cur)):
			at = fig.start_phase(clip)                     # starting: from the stride's passing pose
		if at >= 0.0:
			_anim.seek(at, false)                          # (the legs ran on under a swing: on in step)
	_anim.speed_scale = speed


## Wounded: the 1.65 client's own rule (game.dll 0x438b5c, after the run speed from the server's MaxSpeed percent): below
## 35% health the speed is scaled by health / 35, never under a tenth - the server slows only NPCs (MaxSpeedCalculator),
## so the new client ran at full speed at any health (owner 2026-10-16). Not while flying (the GM speed case).
var ghost := false                      # the Hardcore world's ghost (hc_ui.gd): it walks at its own pace, wounds or none


func _wounded_mult() -> float:
	var pct := int(PlayerData.health * 100.0)
	if flying or ghost or pct >= 35:
		return 1.0
	return maxf(pct / 35.0, 0.1)


func set_flying(on: bool) -> void:
	flying = on
	collision_mask = 0 if on else ZoneLoader.LAYER_WALL   # fly through buildings and terrain
	_arm.collision_mask = 0 if on else ZoneLoader.LAYER_WALL | ZoneLoader.LAYER_FLOOR | ZoneLoader.LAYER_SCENERY
	velocity = Vector3.ZERO


# --- combat (game/combat/combat.gd drives these) ------------------------------------------------------------------

func facing() -> float:
	return char_yaw


## The stance's version of a combat clip: combat_idle -> combat_idle_2h / _staff / _pole; attack_med ->
## attack_2h_med ... (canims.csv columns, build_races.py), falling back to the one-hand clip.
func _combat_clip(base: String) -> String:
	return WeaponModels.stance_clip(_anim, combat_stance, base)


## The active weapon's stance (WeaponModels.STANCES; the ranged set: bow / xbow / throw): the clips its swings and
## combat idle use.
func weapon_stance() -> String:
	if hammer_out:
		return "h2h"                                       # (the hammer lies elsewhere: fists)
	if PlayerData.active_weapon == "ranged":
		return WeaponModels.ranged_kind(int(PlayerData.item_at(13).get("model", 0)))
	return WeaponModels.stance(int(MeleeMath.weapon(PlayerData).get("model", 0)))


## Where your head looks (Fig3Figure.look_point; claude 2026-11-09, animation step 2): your target in a fight (or
## locked on), someone you've selected close by (a merchant you're talking to), else where the camera looks - the head
## turning toward it within what a neck can turn (Sway). The zone viewer keeps look_target to your selected target.
var look_target: Node3D = null
const TURN_STEP_RATE := 1.4                  # rad/s: turning faster than this on the spot, the legs step round
var _last_facing := NAN
var _turn_rate := 0.0
var _turn_step_left := 0.0


func _look_point() -> Vector3:
	if dead or camera == null or sitting or (mount and is_instance_valid(mount)):
		return Vector3.INF
	var t: Node3D = lock_target if lock_target != null and is_instance_valid(lock_target) else look_target
	if t != null and is_instance_valid(t) and t.is_inside_tree():
		var d := t.global_position.distance_to(global_position)
		if (d < 30.0 and (in_combat or t == lock_target)) or d < 8.0:
			var h = t.get("height")
			return t.global_position + Vector3(0, (float(h) * 0.85) if h != null else 1.4, 0)
	var dir := -camera.global_basis.z
	dir.y *= 0.4                                       # (the camera looks down on you: the eyes stay nearer level)
	return camera.global_position + dir.normalized() * 40.0


func set_combat(on: bool, stance: String) -> void:
	in_combat = on
	combat_stance = stance
	# put away mid-swing (the killing blow): the weapon goes once the swing has played out (owner 2026-11-09: "I like
	# to see the killing animation finish")
	if not on and _action_left > 0.0 and is_inside_tree():
		get_tree().create_timer(_action_left).timeout.connect(func():
			if not in_combat:
				refresh_gear())
		return
	refresh_gear()


## One swing: a random high / medium / low attack clip for the weapon's stance; hand "left" / "dual" a dual
## wielder's off-hand / both-weapons blow (the server's OneDualWeaponHit / BothDualWeaponHit). Returns the clip played.
func swing(stance: String, hand := "") -> String:
	leave_mount()
	combat_stance = stance
	var clip := WeaponModels.attack_clip(_anim, combat_stance, hand)
	_one_shot(clip)
	WeaponModels.flex_swing(self, clip)                    # a flex weapon's chain swings with the blow
	return clip


## A defence (canims.csv Parry / Evade / Block columns): the clip for the weapon's stance - one-hand, two-hand or
## polearm / staff; parries and blocks pick the low or the high one.
func defend(kind: String) -> void:
	if dead or _action_left > 0.0:
		return
	var clip := WeaponModels.defend_clip(_anim, combat_stance, kind)
	if clip != "":
		_one_shot(clip)


## A style's own animation (styles.csv Animation -> canims.csv column, content/characters/style_clips.json); returns
## the clip played, or "" when this figure has none (the generic swing plays instead).
## An emote (the client's emotes.csv id; build_races.py clip 'emote_<id>'). False when the figure lacks it.
func play_emote(id: int) -> bool:
	var clip := "emote_%d" % id
	if _anim == null or not _anim.has_animation(clip):
		return false
	_one_shot(clip)
	return true


func play_style(animation: int) -> String:
	var clip := String(Player.style_clips().get(str(animation), ""))
	if clip == "" or _anim == null or not _anim.has_animation(clip):
		return ""
	_one_shot(clip)
	WeaponModels.flex_swing(self, clip, true)              # the chain's own style swing
	return clip


static var _style_clips := {}


static func style_clips() -> Dictionary:
	if _style_clips.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://content/characters/style_clips.json"))
		_style_clips = parsed if parsed is Dictionary else {"": ""}
	return _style_clips


## The bow (canims Bow Ready / Bow Aim / Bow Fire; a crossbow's Xbow, a thrown weapon's Throw clips): draw, hold the
## aim, loose.
func bow_draw() -> void:
	leave_mount()
	_one_shot(_ranged() + "_ready")
	_bow_hold = true


## The draw timed to the server's (ActionCombat: the quick point, from the bow, Quickness and Dexterity): the string
## comes back as a shot becomes ready - the draw clip sped up or slowed to end then (owner 2026-11-20: "It must be
## dynamic").
func bow_retime(total_s: float, elapsed_s: float) -> void:
	var clip := _ranged() + "_ready"
	if _anim == null or _action != clip or String(_anim.current_animation) != clip:
		return
	var left_clip := maxf(0.05, clip_seconds(clip) - _anim.current_animation_position)
	var left_time := maxf(0.1, total_s - elapsed_s)
	_anim.speed_scale = clampf(left_clip / left_time, 0.25, 4.0)
	_action_left = left_time


func bow_release(fired: bool) -> void:
	_bow_hold = false
	if fired:
		_one_shot(_ranged() + "_fire")
	else:
		_action_left = 0.0


var _bow_hold := false


func _ranged() -> String:
	if combat_stance in WeaponModels.RANGED:
		return combat_stance
	return WeaponModels.ranged_kind(int(PlayerData.item_at(13).get("model", 0)))


## Action Combat: the parry / block / evade you try plays at once, hit or miss (owner 2026-10-26) - whatever was
## playing gives way to it - and you move at half speed while it does. A blow that gets through cuts it off (flinch).
func action_defend(kind: String) -> void:
	leave_mount()
	if dead or _anim == null:
		return
	var clip := WeaponModels.defend_clip(_anim, combat_stance, kind)
	if clip == "" and kind == "block":
		clip = WeaponModels.defend_clip(_anim, combat_stance, "parry")
	if clip == "":
		return
	_action_left = 0.0
	_one_shot(clip)
	_defend_clip = clip
	_defend_slow_left = clip_seconds(clip)


## A chain's auto-defense (ActionCombat: another monster's blow turned aside after a timed one - owner 2026-11-09):
## the parry / block / evade plays again, unless a swing (or anything but a defense) is playing - the attack wins.
func action_defend_auto(kind: String) -> void:
	if _action_left > 0.0 and _action != _defend_clip:
		return
	action_defend(kind)


## A fully charged heavy attack: the drawn weapon glows gold (the client's own weapon effects - spweapons.csv's
## gold glows, by the weapon's stance) until the blow goes.
const CHARGE_GLOW_SCALE := 0.6
const CHARGE_GLOW_FADE := 0.5
const CHARGE_GLOW := {"": 11, "2h": 32, "scy": 32, "pole": 78, "staff": 92, "h2h": 11}


func charge_glow(on: bool) -> void:
	if not on:
		if is_instance_valid(_charge_fx):
			_charge_fx.queue_free()
		_charge_fx = null
		return
	if is_instance_valid(_charge_fx) or _model == null or not in_combat:
		return
	var holder: Node3D = null
	# (a staff or scythe is held in the left hand: its glow goes there - claude 2026-12-11, bug doc: staff hands)
	var main_bones: Array = ["Bip01 L Held", "Bip01 R Held"] if combat_stance == "staff" else ["Bip01 R Held", "Bip01 R Hand"]   # (a drawn scythe is in the right)
	for h in _model.find_children("Weapon_*", "", true, false):
		var at := (h as Node).get_parent()
		if at is BoneAttachment3D and String((at as BoneAttachment3D).bone_name) in main_bones:
			holder = h
			break
	if holder == null:
		return
	_charge_fx = WeaponModels.add_effect(holder, int(CHARGE_GLOW.get(combat_stance, 11)))
	if _charge_fx == null:
		return
	# subtler (owner 2026-10-28: "a smaller one, or dimmer one?"): smaller, see-through, and a faint light
	_charge_fx.scale *= CHARGE_GLOW_SCALE
	NifParticles.fit_to_scale(_charge_fx)
	if _charge_fx.has_meta("remastered"):
		_charge_fx.set_meta("dim", CHARGE_GLOW_FADE)          # (remastered: built a frame later - dimmed then)
		return
	for g in _charge_fx.find_children("*", "GeometryInstance3D", true, false):
		(g as GeometryInstance3D).transparency = maxf((g as GeometryInstance3D).transparency, CHARGE_GLOW_FADE)
	for l in _charge_fx.find_children("FxLight*", "OmniLight3D", true, false):
		(l as OmniLight3D).light_energy *= 0.35


## Hidden (Stealth, the server's PlayerModelTypeChange 3): you are drawn see-through, as the old client showed you
## to yourself (and to your realm) while stealthed - your gear with you; refresh_gear keeps it on new gear.
var hidden_look := false


func set_hidden_look(on: bool) -> void:
	hidden_look = on
	_apply_hidden_look()


func _apply_hidden_look() -> void:
	# meshes only (particles hide themselves by their own transparency - NifScene), each one's own value kept to restore
	for g in find_children("*", "MeshInstance3D", true, false):
		var mi := g as MeshInstance3D
		# the figure's own parts dither (Fig3Figure SHADER "fade"): blended, the head and hair sorted against the body
		# and stayed solid or vanished with the camera (owner 2026-10-31)
		var fm := mi.material_override as ShaderMaterial
		if fm and fm.shader and fm.shader.code.contains("uniform float fade"):
			fm.set_shader_parameter("fade", 0.35 if hidden_look else 1.0)
			if mi.has_meta("_hid_t"):
				mi.transparency = float(mi.get_meta("_hid_t"))
				mi.remove_meta("_hid_t")
			continue
		if hidden_look:
			if not mi.has_meta("_hid_t"):
				mi.set_meta("_hid_t", mi.transparency)
			mi.transparency = maxf(float(mi.get_meta("_hid_t")), 0.72)
		elif mi.has_meta("_hid_t"):
			mi.transparency = float(mi.get_meta("_hid_t"))
			mi.remove_meta("_hid_t")


## The Mana Shield (owner 2026-11-19: "the staff parry animation. Have the animation hold (upper half only) the staff
## out while the shield remains out"): the polearm / staff parry plays to where the staff is held out and stops there
## while the shield is up - the upper body only: the legs stand or walk under it (Fig3Figure.set_lower). Let go, the
## parry plays on to its end (the staff comes back).
const WARD_HOLD := 0.4                  # (of the parry clip: the staff out)
var _ward_pose := ""


func ward_pose(on: bool) -> void:
	if _anim == null:
		return
	if not on:
		if _ward_pose != "" and _action == _ward_pose:
			_anim.speed_scale = 1.0
			_action_left = maxf(0.05, clip_seconds(_ward_pose) - _anim.current_animation_position)
		_ward_pose = ""
		return
	if _ward_pose != "" and _action == _ward_pose:
		return                                         # (already held: the server's ward|on after our own press)
	leave_mount()
	if dead:
		return
	var clip := ""
	for c in ["parry_pole_high", "parry_pole_low"]:
		if _anim.has_animation(c):
			clip = c
			break
	if clip == "":
		clip = WeaponModels.defend_clip(_anim, "staff", "parry")
	if clip == "":
		return
	_one_shot(clip)
	_ward_pose = clip
	_defend_clip = ""
	_defend_slow_left = 0.0


## (every frame) the held pose: kept playing, stopped at the staff out; anything else taking over ends it.
func _ward_hold() -> void:
	if _ward_pose == "":
		return
	if dead or _action != _ward_pose or _anim == null:
		_ward_pose = ""
		if _anim:
			_anim.speed_scale = 1.0
		return
	_action_left = 999.0
	var hold := clip_seconds(_ward_pose) * WARD_HOLD
	if String(_anim.current_animation) == _ward_pose and _anim.current_animation_position >= hold:
		_anim.speed_scale = 0.0


func flinch() -> void:
	if _ward_pose != "":
		return                                         # (the shield took the blow: the staff stays out)
	var over_defense := _defend_clip != "" and _action == _defend_clip and _action_left > 0.0
	if (_action_left <= 0.0 or over_defense) and not dead:
		_defend_clip = ""
		_defend_slow_left = 0.0
		_one_shot("flinch")


func _one_shot(clip: String) -> void:
	clip = String(_morph_casts.get(clip, clip))             # (morphed: the form's own clip for a casting style)
	if _anim == null or not _anim.has_animation(clip):
		return
	if _model is Fig3Figure and (_model as Fig3Figure).raise_t > 0.0:
		(_model as Fig3Figure).raise_drop()                 # (a blow, a parry: the arm is wanted)
	_action = clip
	_action_left = clip_seconds(clip)
	_anim.clear_queue()
	_anim.play(clip, Fig3Figure.xfade(_model, 0.1))
	_anim.seek(0.0, true)
	_anim.speed_scale = 1.0


## Casting (anims.csv Cast Start / Cast Mid / Cast End): the start once, the mid pose looping while the cast bar
## fills, the end once when the spell lands (an interrupted cast just drops back to idle).
## The spell's own casting style (spells.csv Anim1-3 via SpellFx: Crossed, 1H Circ, Upraised...): start / mid / end
## clip names; the plain cast_start / cast_mid / cast_end when the figure lacks them.
var _cast_clips := ["cast_start", "cast_mid", "cast_end"]


## seconds: the cast's time (the server's SpellCastAnimation); the pose then ends on its own CAST_GRACE after it
## if neither the spell nor an interruption ever comes (owner 2026-10-14: a heal on a companion that died mid-cast, or
## running off while casting, left the casting pose stuck - the server dropped the cast without a word).
const CAST_GRACE := 2.0
var _cast_left := INF


func cast_start(clips: Array = [], seconds := -1.0) -> void:
	casting_spell = true
	_cast_left = seconds if seconds >= 0.0 else INF
	_cast_clips = [String(_morph_casts.get("cast_start", "cast_start")), String(_morph_casts.get("cast_mid", "cast_mid")),
			String(_morph_casts.get("cast_end", "cast_end"))]
	for i in mini(clips.size(), 3):
		var c := String(_morph_casts.get(String(clips[i]), clips[i]))   # a shade / Vendo form: its own cast clips
		if c != "" and _anim and _anim.has_animation(c):
			_cast_clips[i] = c
	_one_shot(_cast_clips[0])


func cast_end(landed := false) -> void:
	casting_spell = false
	if landed:
		_one_shot(_cast_clips[2])
	else:
		_action_left = 0.0
	if song_instrument > 0:
		hold_instrument(0, clip_seconds(_cast_clips[2]) if landed else 0.0)


## A song being played (owner 2026-11-16): the instrument it is played on is in hand while it is cast - the
## character's own if it is that kind, else a plain one (WeaponModels.song_model) - whatever weapon is drawn, and the
## weapons go back as they were after (after: seconds, the cast's end motion). 0: put it away.
var song_instrument := 0
var _song_serial := 0


func hold_instrument(model: int, after := 0.0) -> void:
	_song_serial += 1
	var serial := _song_serial
	if model == 0 and after > 0.0:
		await get_tree().create_timer(after).timeout
		if serial != _song_serial:
			return
	if song_instrument == model:
		return
	song_instrument = model
	refresh_gear()


## The models of the instruments equipped (two-handed and ranged slots), for WeaponModels.song_model.
func equipped_models() -> Array:
	var out := []
	for slot in [12, 13]:
		var it: Dictionary = PlayerData.item_at.call(slot)
		if not it.is_empty():
			out.append(int(it.get("model", 0)))
	return out


var casting_spell := false


func clip_seconds(clip: String) -> float:
	return float(_clip_len.get(clip, 1.0))


## The figures' "Stand Up" clip (anims.csv) is the 8 s standing idle, not a rise (pelvis never leaves standing height),
## and playing it out slid a moving player along for 4-8 s (owner 2026-10-10): standing up is the sit-down played
## backwards (0.8-1.5 s), and moving cuts it short (_animate).
## Action combat: the character faces where the camera looks only with the weapon out, a spell being cast or a bow
## drawn (owner 2026-10-28) - otherwise the camera looks around freely.
func _faces_camera() -> bool:
	return action_mode and (in_combat or casting_spell or aiming)


## Action combat's lock-on target (ActionCombatMode sets it; null when nothing is locked). While locked, the character
## faces the target - standing still, weapon out, casting - and is snapped to it before any spell / ability goes to
## the server, so a caster never has to turn by hand (owner 2026-11-01).
var lock_target: Node3D = null
## The target of the spell / ability just used (ActionCombatMode.before_use): faced while the cast lasts, locked on or
## not - the server checks the heading at the start and the end of a cast (owner 2026-11-01).
var cast_target: Node3D = null
var cast_target_until := 0


func _lock_yaw() -> float:
	var t: Node3D = lock_target
	if t != null and (not is_instance_valid(t) or not t.is_inside_tree()):
		lock_target = null
		t = null
	if t == null and cast_target != null:
		if not is_instance_valid(cast_target) or not cast_target.is_inside_tree():
			cast_target = null
		elif casting_spell or Time.get_ticks_msec() < cast_target_until:
			t = cast_target
	if t == null:
		return NAN
	var d := t.global_position - global_position
	if Vector2(d.x, d.z).length() < 0.3:
		return NAN
	return atan2(-d.x, -d.z)


## Turn at once to the lock target - or `t`, the target of a spell / ability being used - before the request goes
## to the server (it checks the heading it is sent).
func face_lock(t: Node3D = null) -> void:
	if not action_mode or dead or sitting:
		return
	if t != null and t != self:
		cast_target = t
		cast_target_until = Time.get_ticks_msec() + 900
	var y := _lock_yaw()
	if not is_nan(y):
		char_yaw = y


func sit(on: bool) -> void:
	sitting = on
	if on:
		_one_shot("sit_down")
	elif _anim and _anim.has_animation("sit_down"):
		_action = "stand_up"
		_action_left = clip_seconds("sit_down")
		_anim.play_backwards("sit_down", 0.1)
		_anim.speed_scale = 1.0


func die() -> void:
	dead = true
	sitting = false
	in_combat = false
	refresh_gear()


func revive() -> void:
	dead = false
	_death_played = false
	_action_left = 0.0
	_play("idle")


## Draw the weapons where the client hangs them (objects.csv flags, owner rules): in attack mode the active set's
## main weapon in the right hand (a left-hand weapon in the left hand); sheathed, one-handers at the belt and
## two-handers / polearms / staffs on the back. Every set shows (owner 2026-11-02): the ones not in use are stowed -
## the shield on the back while the two-hander is out, a bow slung over the shoulder with its quiver - and only a
## weapon in hand carries its effect.
func refresh_gear() -> void:
	if in_combat:
		combat_stance = weapon_stance()                     # another weapon set drawn in attack mode: its stance
	for g in _gear:
		if is_instance_valid(g):
			g.queue_free()
	_gear.clear()
	var gear_opts: Dictionary = (PlayerData.character.get("gear", {}) if PlayerData.character.get("gear") is Dictionary else {}).duplicate()
	gear_opts["realm"] = {"alb": 1, "mid": 2, "hib": 3}.get(String(PlayerData.character.get("realm", "")), 0)
	var item_at: Callable = PlayerData.item_at
	var active: String = PlayerData.active_weapon
	if song_instrument > 0:
		# a song being played: its instrument in hand (hold_instrument), the equipped instrument not shown twice
		var song := song_instrument
		item_at = func(slot: int) -> Dictionary:
			if slot == 13:
				return {"model": song}
			var it: Dictionary = PlayerData.item_at.call(slot)
			return {} if slot == 12 and WeaponModels.is_instrument(int(it.get("model", 0))) else it
		active = "ranged"
	_gear = dress(_model, item_at, active, in_combat or song_instrument > 0 or Time.get_ticks_msec() < _brandish_until, true, gear_opts)
	if hidden_look:
		_apply_hidden_look.call_deferred()
	if brand_lit > 0:
		BladeLight.light(_gear, brand_lit)
	if hammer_out:
		_hide_hammer(true)


const BladeLight := preload("res://game/combat/blade_light.gd")
var brand_lit := 0
var _brandish_until := 0
var hammer_out := false

## A Hammer-Heir's hammer thrown (hammer_fx.gd): out of the hand, and the fists up; or back in it.
func set_hammer_out(is_out: bool) -> void:
	if hammer_out == is_out:
		return
	hammer_out = is_out
	combat_stance = weapon_stance()
	_hide_hammer(is_out)


func _hide_hammer(hidden: bool) -> void:
	for a in _gear:
		if is_instance_valid(a) and a is BoneAttachment3D:
			for h in (a as Node).get_children():
				if h is Node3D and String(h.name).begins_with("Weapon_") and (not hidden or String((a as BoneAttachment3D).bone_name).ends_with("Held")):
					(h as Node3D).visible = not hidden


## A leap over the heads of everyone to a spot (a Hammer-Heir to his hammer): up and over, whatever the ground does.
var _leap := {}

func leap_to(to: Vector3, secs: float) -> void:
	if dead:
		return
	leave_mount()
	_leap = {"from": global_position, "to": to + Vector3(0, 0.05, 0), "secs": maxf(secs, 0.1), "t": 0.0}
	char_yaw = atan2(to.x - global_position.x, to.z - global_position.z) if to.distance_to(global_position) > 0.6 else char_yaw
	if _anim and _anim.has_animation("jump"):
		_one_shot("jump")


func _leap_step(delta: float) -> void:
	_leap.t = minf(float(_leap.t) + delta / float(_leap.secs), 1.0)
	var x := float(_leap.t)
	var a: Vector3 = _leap.from
	var b: Vector3 = _leap.to
	global_position = a.lerp(b, x) + Vector3(0, (1.6 + 0.12 * a.distance_to(b)) * 4.0 * x * (1.0 - x), 0)
	velocity = Vector3.ZERO
	_pivot.rotation = Vector3(cam_pitch, cam_yaw, 0.0)
	_set_arm_length(delta)
	if x >= 1.0:
		_leap = {}
		swing("" if not hammer_out else "2h")              # (down with it)

## The weapon in hand for a moment, out of a fight too (a Banneret's order: court_fx.gd).
func brandish(secs: float) -> void:
	var out := in_combat or Time.get_ticks_msec() < _brandish_until
	_brandish_until = Time.get_ticks_msec() + int(secs * 1000.0)
	if out:
		return
	refresh_gear()
	while Time.get_ticks_msec() < _brandish_until:
		await get_tree().create_timer(0.1).timeout
	if not in_combat:
		refresh_gear()

## The magic on the weapon in hand (blade_light.gd): a Caliburn's brand, a Veilblade's mist, a Geisbound's oath.
func set_brand(lit: int) -> void:
	brand_lit = lit
	BladeLight.light(_gear, lit)


const STAFF_TILT := {"lur_m": 20.0}           # degrees out from the body (dress)

## A drawn one-hander tipped out from the body while running (owner 2026-11-20 bugs doc: "lurikeen males hold their
## weapons when they're running in a way that makes them clip into their heads. I think the weapon hold is actually
## slightly off for every race and sex"). Measured with tools/clip_measure.gd / clip_measure3.gd - each weapon's nearest
## corner to the head bone over the run cycle, 60 one-handers: short blunt weapons (maces, hammers, axes) come within
## 1-8 cm of the head on every male (a Celt male's hammer 3 cm), and the 20-30 degrees of 2026-11-20 still left a
## Lurikeen's mace at 12-14 cm - it still clipped (owner's video, 2026-11-20). 60 degrees out clears every weapon on
## the Lurikeen and Kobold males (hammers 0.25-0.39), 45 the other males (0.39+) and the Half Ogre female (0.40+), 30 the
## other females (0.19+ Lurikeen, 0.26+ Celt); past 60 nothing gains. Only while the run plays (run_tilt, every frame):
## a swing or a guard keeps the client's grip.
const RUN_TILT_SPEED := 240.0                 # degrees a second, in and out


## (owner 2026-11-23: the turn out to the side "looks awkward when they're running ... go back to their original
## rotation (back to the left) and instead rotate forward some when they run". Measured again (clip_measure4.gd, 30
## one-handers, nine races): turned about the grip's Y the blade tips forward and down and stays on the left, and it
## clears the head better than the old turn - 45 degrees: 0.26-0.49 m on every race but the Lurikeen male, who needs
## 75 (0.20 m; 60 out to the side gave 0.17).)
static func run_tilt_for(race: String) -> float:
	return 75.0 if race == "lur_m" else 45.0


## Every frame (the player's figure, NPCs' and other players'): each drawn one-hander that Player.dress marked eases to
## its race's tilt while a run clip plays, and back to the grip otherwise.
static func run_tilt(gear: Array, anim: AnimationPlayer, delta: float) -> void:
	if gear.is_empty() or anim == null:
		return
	var clip := String(anim.current_animation)
	var running := clip == "run" or clip.begins_with("run_stop")
	for at in gear:
		if not is_instance_valid(at) or not (at as Node).has_meta("run_tilt") or (at as Node).get_child_count() == 0:
			continue
		var w := (at as Node).get_child(0) as Node3D
		var want: float = float(at.get_meta("run_tilt")) if running else 0.0
		var now: float = float(at.get_meta("tilt_now", 0.0))
		if is_equal_approx(now, want):
			continue
		now = move_toward(now, want, RUN_TILT_SPEED * delta)
		at.set_meta("tilt_now", now)
		w.transform = (at.get_meta("grip") as Transform3D).rotated_local(Vector3(0, 1, 0), deg_to_rad(now))   # (forward)


## A figure's worn gear, shared with the character select screen (owner 2026-10-10: the staff / armour didn't show
## there): armour parts on a Fig3Figure (pipeline/build_armor.py), and the active weapon set on its bones. item_at:
## slot -> item Dictionary ({} when empty). Returns the bone attachments made.
## gear: the server's look flags for this character - {"hood": bool, "cloak_hidden": bool, "helm_hidden": bool}.
static func dress(model: Node3D, item_at: Callable, active_weapon: String, combat: bool, armor := true, gear := {}) -> Array:
	var made: Array = []
	if armor and model is Fig3Figure:                               # worn armour on the figure (pipeline/build_armor.py)
		var fig := model as Fig3Figure
		var female := String(fig.meta.get("prefix", "")).ends_with("_f")
		var parts := {}
		var tints := {}
		for slot in [22, 23, 25, 27, 28]:
			var it: Dictionary = item_at.call(slot)
			if not it.is_empty():
				var p := Fig3Figure.armor_parts(int(it.get("model", 0)), female, int(it.get("extension", 0)))
				parts.merge(p, true)
				for k in p:                                         # its dye on the parts it draws
					tints[k] = Fig3Figure.dye(int(it.get("color", 0)))
		var cl: Dictionary = item_at.call(26)                  # the cloak (its hood: /hood)
		if not cl.is_empty():
			var cp := Fig3Figure.armor_parts(int(cl.get("model", 0)), female)
			if cp.has("cloak"):
				parts["cloak"] = cp.cloak
				tints["cloak"] = Fig3Figure.dye(int(cl.get("color", 0)))
		fig.cloak_emblem = int(cl.get("emblem", 0)) if not cl.is_empty() else 0   # its guild emblem
		fig.hood_up = bool(gear.get("hood", false))
		fig.cloak_hidden = bool(gear.get("cloak_hidden", false))
		fig.helm_hidden = bool(gear.get("helm_hidden", false))
		fig.set_armor(parts, tints)
		var hm: Dictionary = item_at.call(21)                  # the helm / hat
		fig.set_helm(int(hm.get("model", 0)) if not hm.is_empty() else 0, fig.helm_hidden, int(hm.get("color", 0)))
	var skel: Skeleton3D = null
	if model:
		var found := model.find_children("*", "Skeleton3D", true, false)
		skel = found[0] if found.size() > 0 else null
	if skel == null:
		return made
	var sets := {"standard": [10, 11], "twohand": [12], "ranged": [13]}
	var active_slots: Array = sets.get(active_weapon, [10, 11])
	# every weapon set shows (owner 2026-11-02: "sheathed weapons that you're not actually using ... should still
	# show up on your back"): the active one in hand in combat, the others stowed - one-handers at the belt, a
	# two-hander on the back, a bow or crossbow slung over the shoulder with a quiver behind it, a shield on the
	# back when the two-hander is out. Only a weapon in hand carries its effect (its glow, its flame).
	var back_taken := {}                                       # "Bip01 R Back" / "Bip01 L Back" -> true
	var frame := BodyFrame.of(skel, model)                     # the figure's own right / up / back (a monster: {})
	for slot in [12, 13, 10, 11]:                              # the two-hander claims the back first
		var it: Dictionary = item_at.call(slot)
		if it.is_empty():
			continue
		var model_id := int(it.get("model", 0))
		var is_active: bool = slot in active_slots
		# an NPC with a shield model in its right hand too (shield merchants' NPCEquipment lists it in both hands): the
		# client draws the right hand's one only (owner 2026-10-11: a shield in both hands; the old client: right arm)
		var shield_model := int(WeaponModels.info(model_id).get("shield", 0)) > 0
		var right: Dictionary = item_at.call(10)
		# (not the hand-to-hand greaves: objects.csv marks them Shield too, and a Savage wears one on each arm)
		if slot == 11 and shield_model and int(WeaponModels.info(model_id).get("stance", 0)) != 13 \
				and int(WeaponModels.info(int(right.get("model", 0))).get("shield", 0)) > 0:
			continue
		var shield: bool = int(it.get("object_type", 0)) == ItemDb.SHIELD_TYPE or (shield_model and slot == 11)
		var stance := WeaponModels.stance(model_id)
		var ranged: bool = slot == 13 or stance in ["bow", "xbow", "throw"]
		var on_back: bool = int(it.get("hand", 0)) == 1 or slot == 12 or ranged or stance in ["2h", "pole", "staff", "scy"]
		# objects.csv "On Belt": only weapons marked sheathable go to the belt / back outside attack mode; the rest -
		# every staff (stance 4, all 118 marked 0), most polearms - stay in the hand (owner 2026-10-10); a set that
		# isn't the active one is stowed whatever it says (a staff on the back behind a drawn sword)
		var sheathes := int(WeaponModels.info(model_id).get("belt", 1)) == 1
		var in_hand: bool = is_active and (combat or not sheathes)
		# hidden while sheathed (owner 2026-11-30, the Style page: "in case the player doesn't like showing the sheathed
		# weapons we created")
		# (a shield carried on the arm isn't sheathed - only one slung on the back hides)
		var shield_carried: bool = slot == 11 and is_active and (int(it.get("object_type", 0)) == ItemDb.SHIELD_TYPE or shield_model)
		if not in_hand and not shield_carried and (int(gear.get("sheath_hidden", 0)) & (1 << (slot - 10))) != 0:
			continue
		var bone := ""
		var slung := false
		if shield:
			if is_active:
				bone = "Bip01 L Shield"
			else:
				bone = "Bip01 L Back" if not back_taken.has("Bip01 L Back") else "Bip01 R Back"
		elif in_hand:
			# the skeleton's "Held" nodes under each hand match the weapon NIF's HELD frame (the client's grip point);
			# an item objects.csv marks Shield (the hand-to-hand greaves) on the forearm's Shield bone of its hand -
			# game.dll 0x422806 (owner 2026-10-17: the Savage's right claw floated off its Held bone)
			if shield_model and skel.find_bone("Bip01 R Shield") >= 0:
				bone = "Bip01 L Shield" if slot == 11 or slot == 13 else "Bip01 R Shield"
			else:
				bone = "Bip01 L Held" if slot == 11 or slot == 13 else "Bip01 R Held"
				# staves and scythes in the left hand (owner 2026-12-11, bug doc: "All staves are held in the wrong hands,
				# they should be held in the left hand, as well as scythes. Pole arms and spears are held in the right
				# hand") - objects.csv's Left Hand flag is 1 on every staff, as the old client held them; polearms and
				# spears stay on R Held (claude 2026-12-11, bug doc: staff hands)
				# a scythe only while carried: drawn, it goes to the right hand the attack animations are made for
				# (owner 2026-12-14: "held in the left hand when sheathed ... the right hand like default, when in combat")
				if (stance == "staff" or (stance == "scy" and not combat)) and skel.find_bone("Bip01 L Held") >= 0:
					bone = "Bip01 L Held"                      # (a monster without one: as before)
		elif ranged:
			bone = "Bip01 L Back" if not back_taken.has("Bip01 L Back") else "Bip01 R Back"
			slung = true
		elif on_back:
			bone = "Bip01 R Back" if not back_taken.has("Bip01 R Back") else "Bip01 L Back"
		else:
			bone = "Bip01 R Belt" if slot == 11 else "Bip01 L Belt"
		if bone.ends_with("Back"):
			if back_taken.has(bone):
				continue                                       # no third thing on the back
			back_taken[bone] = true
		var idx := skel.find_bone(bone)
		var w := WeaponModels.make(model_id, in_hand, bone == "Bip01 L Held" or bone == "Bip01 L Shield")
		if idx < 0 or w == null:
			push_warning("gear: no %s (bone %d) or no model %d" % [bone, idx, model_id])
			continue
		WeaponModels.dye(w, int(it.get("color", 0)))           # its luster / enamel
		WeaponModels.set_emblem(w, model_id, int(it.get("emblem", 0)))   # a shield's guild emblem
		if bone.ends_with("Back") and not shield:
			if slung and not frame.is_empty():
				BodyFrame.place_bow(skel, skel.find_bone(bone), w, frame)
			elif slung:
				_sling_on_back(w, bone == "Bip01 L Back")
			elif slot == 12 or stance in ["2h", "pole", "staff", "scy"]:
				_raise_on_back(w)
		# a staff carried in one hand out of combat, tipped out from the body for the races whose run swings it through
		# their head (owner 2026-11-09: Lurikeen males' staff clipped into the face running - same grip on every race,
		# but their arm swing is wider for their size); the two-handed guard keeps the client's grip
		if in_hand and stance == "staff" and not combat and model is Fig3Figure \
				and STAFF_TILT.has((model as Fig3Figure).race):
			# (in the left hand the held frame is the right's mirror image: the same tilt out from the body is the
			# opposite turn - claude 2026-12-11, bug doc: staff hands)
			var tilt := float(STAFF_TILT[(model as Fig3Figure).race]) * (-1.0 if bone == "Bip01 L Held" else 1.0)
			w.rotate_object_local(Vector3(1, 0, 0), deg_to_rad(tilt))
		var at := BoneAttachment3D.new()
		at.bone_name = bone
		if in_hand and bone == "Bip01 R Held" and stance == "" and model is Fig3Figure \
				and run_tilt_for((model as Fig3Figure).race) > 0.0:
			at.set_meta("run_tilt", run_tilt_for((model as Fig3Figure).race))   # (run_tilt)
			at.set_meta("grip", w.transform)
		at.set_meta("shield", shield)
		at.set_meta("back_kind", "shield" if shield else ("bow" if slung else "2h"))
		skel.add_child(at)
		at.add_child(w)
		if in_hand:
			WeaponModels.add_effect(w, int(it.get("effect", 0)))   # its glow / flame (an item's weapon effect) - in hand only
		made.append(at)
	# the quiver (owner 2026-11-03: "the quiver can always be there whether you're holding the bow or not and only goes
	# away when no bow is equipped"; crossbows none - "bolts ... stored on the hip"): the realm's quiver flat on the
	# back, its mouth up past the right shoulder (BodyFrame.place_quiver)
	var bow: Dictionary = item_at.call(13)
	# (an instrument in the ranged slot is no bow: no quiver - owner 2026-11-16, a Minstrel with a quiver)
	var has_bow := not bow.is_empty() and WeaponModels.stance(int(bow.get("model", 0))) not in ["xbow", "throw"] \
			and not WeaponModels.is_instrument(int(bow.get("model", 0)))
	# (owner 2026-11-30, Bugs & Fixes: "Hiding a bow in the looks UI should also hide the quiver" - the quiver goes with
	# the slung bow; once the bow is drawn in hand it shows again)
	if has_bow and (int(gear.get("sheath_hidden", 0)) & (1 << 3)) != 0 \
			and not (13 in active_slots and (combat or int(WeaponModels.info(int(bow.get("model", 0))).get("belt", 1)) != 1)):
		has_bow = false
	var quiver_shown := false
	if has_bow and QUIVER_MODELS.has(int(gear.get("realm", 0))) and not frame.is_empty():
		var qbone := "Bip01 Spine2" if skel.find_bone("Bip01 Spine2") >= 0 else "Bip01 Spine1"
		var qi := skel.find_bone(qbone)
		var q := WeaponModels.make(int(QUIVER_MODELS[int(gear.get("realm", 0))]), false, false)
		if qi >= 0 and q != null:
			BodyFrame.place_quiver(skel, qi, q, frame)
			var qa := BoneAttachment3D.new()
			qa.bone_name = qbone
			qa.set_meta("back_gear", true)                     # (it rides on the cloak: figure_cloth.gd)
			qa.set_meta("back_kind", "quiver")
			skel.add_child(qa)
			qa.add_child(q)
			made.append(qa)
			quiver_shown = true
	# a shield on the back stands off the slung bow and the quiver (owner 2026-11-03: "a bit further back from the bow
	# so they don't clip")
	var figm: Fig3Figure = null
	var up_n: Node = model
	for _i in 4:
		if up_n == null or up_n is Fig3Figure:
			figm = up_n as Fig3Figure
			break
		up_n = up_n.get_parent()
	# (a remastered figure stacks the pieces itself, below)
	if has_bow and not frame.is_empty() and (figm == null or figm._cloth == null):
		for at in made:
			var a := at as BoneAttachment3D
			if a and String(a.bone_name).ends_with("Back") and a.get_child_count() > 0 and a.get_meta("shield", false):
				BodyFrame.push_back(skel, skel.find_bone(a.bone_name), a.get_child(0) as Node3D, frame, 0.07)
	# with a cloak on, the gear on the back sits just outside where the cloak hangs (owner 2026-11-14: "the position of
	# the shield on the back can be moved further away from the body (as well as the weapons/quivers) when a cloak is
	# being worn"); the cloak's springs then keep under it, and it swings a little about its strap (figure_cloth.gd)
	# (an NPC dresses its figure's inner model: the figure is above it)
	# and each as close in as it goes without touching the one under it: quiver, bow, two-hander, shield (owner
	# 2026-11-14)
	if figm:
		figm.back_gear = not back_taken.is_empty() or quiver_shown
		var cloth = figm._cloth
		if cloth:
			var pieces := []
			for at in made:
				var a := at as BoneAttachment3D
				if a and a.get_child_count() > 0 and (String(a.bone_name).ends_with(" Back") or a.has_meta("back_gear")):
					pieces.append([skel.find_bone(a.bone_name), a.get_child(0), String(a.get_meta("back_kind", "2h"))])
			cloth.place_gear(pieces)
	return made


## The figure's own directions in its skeleton's space, from the rest pose: right (the right upper arm from the left),
## up (pelvis to head), back (behind it - the figure faces +Z in its model's space), the torso's length (L) and the
## bones' rest positions; {} when the skeleton lacks them (a monster).
class BodyFrame:
	static func of(skel: Skeleton3D, model: Node3D) -> Dictionary:
		var at := func(n: String) -> Vector3:
			var i := skel.find_bone(n)
			return skel.get_bone_global_rest(i).origin if i >= 0 else Vector3.INF
		var ru: Vector3 = at.call("Bip01 R UpperArm")
		var lu: Vector3 = at.call("Bip01 L UpperArm")
		var head: Vector3 = at.call("Bip01 Head")
		var pelvis: Vector3 = at.call("Bip01 Pelvis")
		var spine: Vector3 = at.call("Bip01 Spine2")
		if spine == Vector3.INF:
			spine = at.call("Bip01 Spine1")
		if Vector3.INF in [ru, lu, head, pelvis, spine]:
			return {}
		var right := (ru - lu).normalized()
		var up0 := head - pelvis
		var up := (up0 - right * up0.dot(right)).normalized()
		# the model's +Z (its front) in the skeleton's space
		var b := Basis.IDENTITY
		var n: Node = skel
		while n != null and n != model:
			if n is Node3D:
				b = (n as Node3D).transform.basis * b
			n = n.get_parent()
		var fwd := (b.inverse() * Vector3(0, 0, 1)).normalized()
		var back := right.cross(up).normalized()
		if back.dot(fwd) > 0.0:
			back = -back
		return {"right": right, "up": up, "back": back, "L": up0.length(), "ru": ru, "spine": spine,
				"rback": at.call("Bip01 R Back")}

	## The quiver flat on the upper back, its mouth up and out past the right shoulder (owner 2026-11-03 picture: the
	## bow slung from the left shoulder to the right hip, the quiver the other way, arrows standing over the right
	## shoulder), its arrows a third of their length above the shoulders.
	static func place_quiver(skel: Skeleton3D, bone: int, q: Node3D, f: Dictionary) -> void:
		var box := Player._holder_box(q)
		if box.size == Vector3.ZERO:
			return
		var k := 0
		var thin := 0
		for i in 3:
			if box.size[i] > box.size[k]:
				k = i
			if box.size[i] < box.size[thin]:
				thin = i
		var a_k := Vector3.ZERO
		a_k[k] = 1.0 if absf(box.end[k]) >= absf(box.position[k]) else -1.0     # toward the mouth (the arrows)
		var a_t := Vector3.ZERO
		a_t[thin] = 1.0
		var a_m := a_k.cross(a_t)
		var right: Vector3 = f.right
		var up: Vector3 = f.up
		var back: Vector3 = f.back
		var L: float = f.L
		var tilt := deg_to_rad(float(_arg("quiver-tilt", "25")))
		var mouth := (up * cos(tilt) + right * sin(tilt)).normalized()
		var t_t := (back - mouth * back.dot(mouth)).normalized()
		var src := Basis(a_k, a_t, a_m)
		var dst := Basis(mouth, t_t, mouth.cross(t_t))
		var sc := q.transform.basis.get_scale()
		var r := dst * src.inverse()
		var bs := r * Basis.from_scale(sc)
		var lq := box.size[k] * sc[k]
		var spine: Vector3 = f.spine
		var rb: Vector3 = f.rback
		var depth := maxf(0.0, (rb - spine).dot(back)) if rb != Vector3.INF else 0.12 * L
		var shoulder_h := ((f.ru as Vector3) - spine).dot(up)
		var anchor := spine + up * shoulder_h + right * L * float(_arg("quiver-right", "0.16")) \
				+ back * (depth + box.size[thin] * sc[thin] * 0.5 + L * float(_arg("quiver-off", "0.02")))
		var centre := anchor - mouth * lq * float(_arg("quiver-down", "0.2"))
		var g := Transform3D(bs, centre - bs * box.get_center())
		q.transform = skel.get_bone_global_rest(bone).affine_inverse() * g

	## A bow or crossbow slung across the back (owner 2026-11-03 picture): its limbs from the left shoulder down to the
	## right hip, flat on the back, outside the quiver so the two cross.
	static func place_bow(skel: Skeleton3D, bone: int, w: Node3D, f: Dictionary) -> void:
		var box := Player._holder_box(w)
		if box.size == Vector3.ZERO or bone < 0:
			return
		var k := 0
		var thin := 0
		for i in 3:
			if box.size[i] > box.size[k]:
				k = i
			if box.size[i] < box.size[thin]:
				thin = i
		var a_k := Vector3.ZERO
		a_k[k] = 1.0
		var a_t := Vector3.ZERO
		a_t[thin] = 1.0
		var a_m := a_k.cross(a_t)
		var right: Vector3 = f.right
		var up: Vector3 = f.up
		var back: Vector3 = f.back
		var L: float = f.L
		var tilt := deg_to_rad(float(_arg("bow-tilt", "32")))
		var limbs := (up * cos(tilt) - right * sin(tilt)).normalized()     # the upper limb over the left shoulder
		var t_t := (back - limbs * back.dot(limbs)).normalized()
		var r := Basis(limbs, t_t, limbs.cross(t_t)) * Basis(a_k, a_t, a_m).inverse()
		var sc := w.transform.basis.get_scale()
		var bs := r * Basis.from_scale(sc)
		var spine: Vector3 = f.spine
		var rb: Vector3 = f.rback
		var depth := maxf(0.0, (rb - spine).dot(back)) if rb != Vector3.INF else 0.12 * L
		var shoulder_h := ((f.ru as Vector3) - spine).dot(up)
		var centre := spine + up * shoulder_h * float(_arg("bow-up", "0.15")) \
				+ back * (depth + box.size[thin] * sc[thin] * 0.5 + L * float(_arg("bow-off", "0.10")))
		var g := Transform3D(bs, centre - bs * box.get_center())
		w.transform = skel.get_bone_global_rest(bone).affine_inverse() * g

	## A gear piece on a back bone moved further out behind the figure by share x the torso's length.
	static func push_back(skel: Skeleton3D, bone: int, w: Node3D, f: Dictionary, share: float) -> void:
		if bone < 0 or w == null:
			return
		var local := skel.get_bone_global_rest(bone).basis.inverse() * ((f.back as Vector3) * float(f.L) * share)
		w.position += local

	static func _arg(k: String, d: String) -> String:
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--%s=" % k):
				return a.get_slice("=", 1)
		return d


## A bow or crossbow slung over the shoulder (owner 2026-11-02: "so it looks like they're slung over your shoulder"):
## on its back bone it would hang like a sword, so it is tipped across the back - about 35 degrees over the shoulder
## it hangs from (the left bone: tipped one way, the right: the other) and pushed up so the upper limb stands over
## the shoulder.
static func _sling_on_back(holder: Node3D, left: bool) -> void:
	var box := _holder_box(holder)
	if box.size == Vector3.ZERO:
		return
	var k := 0
	for i in 3:
		if box.size[i] > box.size[k]:
			k = i
	var axis := Vector3.ZERO                                  # the limbs' axis in the holder's frame
	axis[k] = 1.0
	# the back bone's outward normal is whichever axis the weapon's thickness lies on
	var thin := 0
	for i in 3:
		if box.size[i] < box.size[thin]:
			thin = i
	var normal := Vector3.ZERO
	normal[thin] = 1.0
	# (owner 2026-11-03 picture: from the left shoulder down to the right hip, crossing the quiver - the first tilt ran
	# with the quiver, the two stacked)
	var tilt := float(BodyFrame._arg("bow-tilt", "35"))
	holder.rotate(normal, deg_to_rad(-tilt if left else tilt))
	holder.position += axis * clampf(box.size[k] * 0.18, 4.0, 12.0)


## The holder's meshes' box in its own frame (NIF units), the grip at the origin.
static func _holder_box(holder: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mi in holder.find_children("*", "MeshInstance3D", true, false):
		var xf := Transform3D.IDENTITY
		var n: Node = mi
		while n != null and n != holder:
			if n is Node3D:
				xf = (n as Node3D).transform * xf
			n = n.get_parent()
		var b: AABB = xf * (mi as MeshInstance3D).get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


## A two-hander slung on the back sits higher (owner 2026-10-31: "too low ... the hilt of the greatsword should sit
## around the shoulders"): the weapon slides along its own length toward its grip end - about a quarter of its length,
## 6 to 16 units (15-40 cm) - so the hilt comes up over the shoulder and the blade or head off the legs. Its length and
## which end is the blade come from its meshes' box in the holder's frame (NIF units), the grip at the origin.
static func _raise_on_back(holder: Node3D) -> void:
	if "--back-low" in OS.get_cmdline_user_args():       # (tests: the old hang, to compare)
		return
	var box := AABB()
	var first := true
	for mi in holder.find_children("*", "MeshInstance3D", true, false):
		var xf := Transform3D.IDENTITY
		var n: Node = mi
		while n != null and n != holder:
			if n is Node3D:
				xf = (n as Node3D).transform * xf
			n = n.get_parent()
		var b: AABB = xf * (mi as MeshInstance3D).get_aabb()
		box = b if first else box.merge(b)
		first = false
	if first:
		return
	var k := 0
	for i in 3:
		if box.size[i] > box.size[k]:
			k = i
	var lo := box.position[k]
	var hi := box.end[k]
	var toward_blade := Vector3.ZERO
	toward_blade[k] = 1.0 if absf(hi) >= absf(lo) else -1.0
	holder.position = -toward_blade * clampf(box.size[k] * 0.24, 6.0, 16.0)


## /follow /stick /face: false (and the reason in chat) when the target can't be tracked.
func start_track(mode: String, target: Node3D, target_name: String) -> bool:
	if target == null or not is_instance_valid(target):
		PlayerData.message.emit("You must select a target to %s!" % mode, "system")
		return false
	if target == self:
		PlayerData.message.emit("You can't %s yourself!" % mode, "system")
		return false
	if mode != "face" and global_position.distance_to(target.global_position) > TRACK_START_M:
		PlayerData.message.emit("%s is too far away to %s." % [target_name, mode], "system")
		return false
	stop_track(true)
	track_target = target
	track_mode = mode
	track_name = target_name
	autorun = false                                   # patch notes: stick / follow / face turns run lock off
	PlayerData.message.emit({"follow": "You are now following %s.", "stick": "You are now sticking to %s.",
			"face": "You are now facing %s."}[mode] % target_name, "system")
	return true


func stop_track(quiet := false) -> void:
	if track_mode != "" and not quiet:
		PlayerData.message.emit({"follow": "You are no longer following %s.", "stick": "You are no longer sticking to %s.",
				"face": "You are no longer facing %s."}[track_mode] % track_name, "system")
	track_mode = ""
	track_target = null


func face(yaw_radians: float) -> void:
	char_yaw = yaw_radians
	cam_yaw = yaw_radians
	_body_offset = 0.0
	_vis_yaw = NAN                                       # (a set facing: at once)
	_apply_model_yaw()


## (owner 2026-12-16: the moves "feel instantaneous ... snappy") The model turns to where you face quickly, not in one
## frame: char_yaw - where you face, aim and move - changes at once as before; the body you see follows it over about
## a tenth of a second (TURN_EASE), so a snap to the camera's heading in action combat turns rather than pops.
const TURN_EASE := 0.035                         # s: the time constant (about 0.1 s to all but there)
var _vis_yaw := NAN
var _vis_at := 0


func _apply_model_yaw() -> void:
	var now := Time.get_ticks_usec()
	var dt := clampf((now - _vis_at) / 1e6, 0.0, 0.1)
	_vis_at = now
	if is_nan(_vis_yaw) or dead or not is_inside_tree():
		_vis_yaw = char_yaw
	elif dt > 0.0:
		_vis_yaw = lerp_angle(_vis_yaw, char_yaw, 1.0 - exp(-dt / TURN_EASE))
	if _model:
		_model.rotation.y = _vis_yaw + PI + _body_offset   # the converted model faces +Z
	if mount and is_instance_valid(mount):
		mount.rotation.y = _vis_yaw + PI + _body_offset    # (the horse model faces +Z too)


## A fight from the saddle gets you off it (as the server does on an attack - AttackComponent.StartAttack - and on a
## hostile cast): off at once here, so Action Combat's swing / dodge / parry / draw plays on foot, and the server told.
func leave_mount() -> void:
	if mount and is_instance_valid(mount):
		set_mount(null)
		PlayerData.dismount_requested.emit()


## Your own horse (mounts' first pass, owner 2026-11-02): the server says you are on it (ControlledHorse) and how fast
## you go (MaxSpeed); the movement - modern or classic, the keys, the mouse, jumping - stays yours. The horse walks
## under you and you sit in its saddle (the figure's ride_horse pose). null: off it.
func set_mount(n: Node3D) -> void:
	if mount and is_instance_valid(mount):
		mount.queue_free()
	mount = n
	if n:
		add_child(n)
		_body_offset = 0.0
		_apply_model_yaw()
	else:
		if _model:
			_model.position = Vector3.ZERO
		if _anim:
			_anim.speed_scale = 1.0
		_play("idle")


## The pointer is over an interface window (owner 2026-10-11: scrolling a long server menu also zoomed the camera -
## a list that reached its end let the wheel through).
func _over_window() -> bool:
	var c := get_viewport().gui_get_hovered_control()
	while c:
		if c is ClassicWindow:
			return c.is_visible_in_tree()
		c = c.get_parent() as Control
	return false


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return
	# only presses that reach the world steer / look; a click on an interface window is taken by the window
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_lmb_world = event.pressed
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		_rmb_world = event.pressed
	var rmb := _rmb_world and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	var lmb := _lmb_world and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	if action_mode and not action_cursor and not dead and event is InputEventMouseMotion:
		var ady: float = event.relative.y * (-1.0 if invert_mouse else 1.0) * mouse_sensitivity
		cam_yaw -= event.relative.x * MOUSE_TURN * mouse_sensitivity
		cam_pitch = clampf(cam_pitch - ady * 0.004, -CAM_PITCH, CAM_PITCH)
		if _faces_camera() and not sitting and is_nan(_lock_yaw()):
			char_yaw = cam_yaw                          # action combat, weapon out: you face where you look
		return
	if action_mode and not action_cursor and event is InputEventMouseButton \
			and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		return                                           # (the fight takes the buttons: ActionCombatMode)
	if event is InputEventMouseMotion and (rmb or lmb):
		var dy: float = event.relative.y * (-1.0 if invert_mouse else 1.0) * mouse_sensitivity
		cam_yaw -= event.relative.x * MOUSE_TURN * mouse_sensitivity
		if free_camera:
			cam_pitch = clampf(cam_pitch - dy * 0.004, -1.35, 0.6)
		else:
			cam_pitch = clampf(cam_pitch - dy * 0.004, -CAM_PITCH, CAM_PITCH)
		if rmb and not sitting:
			char_yaw = cam_yaw                          # steering: the character follows the camera (sitting: looking)
	elif event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			# hide the cursor while dragging, as WoW does, and put it back where the drag began (capturing the mouse
			# parks it in the middle of the window; the owner saw every click jump the cursor to the centre)
			if (rmb or lmb) and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				_cursor_at = get_viewport().get_mouse_position()
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			elif not (rmb or lmb) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
				get_viewport().warp_mouse(_cursor_at)
			if event.pressed and event.button_index == MOUSE_BUTTON_RIGHT and not sitting:
				char_yaw = cam_yaw                      # right-click snaps the character to the camera heading
		elif event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and _over_window():
			pass                                        # the wheel over a window scrolls it, never the camera
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam_distance = maxf(CAM_MIN, cam_distance * 0.88)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam_distance = minf(CAM_MAX_FREE if free_camera else CAM_MAX, cam_distance / 0.88)
	if (event is InputEventKey or event is InputEventMouseButton) and event.is_pressed() and not event.is_echo():
		# the client's bindable actions (Keybinds: keyboard.dat presets, rebindable incl. mouse buttons)
		if Keybinds.pressed(event, "run_lock"):
			autorun = not autorun
		elif Keybinds.pressed(event, "pull") and input_enabled and not dead:
			Server.command("/pull")                       # the party takes on your target (owner 2026-11-12)
		elif Keybinds.pressed(event, "orders_wheel") and input_enabled and not _ui_typing() \
				and Pad.bar and is_instance_valid(Pad.bar):
			Pad.bar.radial_open_mouse(Pad.bar.ORDERS, "ORDERS")   # the group's orders, from the keyboard (owner 2026-11-30)
		elif Keybinds.pressed(event, "torch") or (event is InputEventKey and event.shift_pressed
				and Keybinds.pressed(_unshifted(event), "torch")):   # its key or Shift + its key, as the client
			set_torch(not torch_on)
			var cfg := UiArt.load_settings()
			cfg.set_value("player", "torch", torch_on)
			UiArt.save_settings(cfg)
		elif Keybinds.pressed(event, "walk"):
			walking = not walking
		elif Keybinds.pressed(event, "move_forward") or Keybinds.pressed(event, "move_back"):
			autorun = false


## A gamepad's right stick (Pad): the action camera looks as the mouse moves it (yaw / pitch in radians this frame).
func pad_look(dyaw: float, dpitch: float) -> void:
	if not (action_mode and not action_cursor and not dead and input_enabled):
		return
	cam_yaw -= dyaw
	cam_pitch = clampf(cam_pitch - dpitch * (-1.0 if invert_mouse else 1.0), -CAM_PITCH, CAM_PITCH)
	if _faces_camera() and not sitting and is_nan(_lock_yaw()):
		char_yaw = cam_yaw                              # weapon out: you face where you look


## LB + RB + the right stick (Pad._look): the camera in and out as the wheel does (owner 2026-11-12).
func pad_zoom(d: float) -> void:
	if not input_enabled or dead:
		return
	cam_distance = clampf(cam_distance * exp(d * 0.35), CAM_MIN, CAM_MAX_FREE if free_camera else CAM_MAX)


func _unshifted(event: InputEventKey) -> InputEventKey:
	var e := event.duplicate() as InputEventKey
	e.shift_pressed = false
	return e


func _key(k: Key) -> bool:
	return input_enabled and not dead and Input.is_physical_key_pressed(k)


func _act(id: String) -> bool:
	return input_enabled and not dead and not _ui_typing() and Keybinds.held(id)


func _ui_typing() -> bool:
	var f := get_viewport().gui_get_focus_owner()       # typing in chat / a text box doesn't move the character
	return f is LineEdit or f is TextEdit or JournalWindow.reading   # (the journal open: its keys are its own)


## A new place (spawn, teleport, zone entry): hold still a few physics frames - the floors' collision is only there
## after the physics world has stepped once, and a city or dungeon has no terrain grid to catch a fall.
func hold() -> void:
	hold_frames = 12
	velocity = Vector3.ZERO


## The camera stays out of the ground and the water (owner 2026-10-28: looking up from a riverbank put it under the
## river): the spring arm's sphere keeps it off walls and roofs; out in the open it also stays CAM_CLEAR above the
## terrain and any water surface where it is. After physics (the arm places it there), before the frame is drawn.
const CAM_BALL := 0.25
const CAM_CLEAR := 0.35


## How far (up to dist) the camera can slide along dir before a wall, a roof or the ground - its sphere swept there.
var _offset_query: PhysicsShapeQueryParameters3D


func _offset_room(dir: Vector3, dist: float) -> float:
	if camera == null or dist <= 0.001 or not is_inside_tree():
		return dist
	if _offset_query == null:
		_offset_query = PhysicsShapeQueryParameters3D.new()
		var ball := SphereShape3D.new()
		ball.radius = CAM_BALL
		_offset_query.shape = ball
		var ex: Array[RID] = [get_rid()]
		for r in _terrain_rids:
			ex.append(r)
		_offset_query.exclude = ex                      # (the open ground: _process holds the eye above it)
	_offset_query.collision_mask = _arm.collision_mask
	_offset_query.transform = Transform3D(Basis.IDENTITY, camera.global_position)
	_offset_query.motion = dir * dist
	var r := get_world_3d().direct_space_state.cast_motion(_offset_query)
	if r.size() < 2:
		return dist
	return maxf(0.0, dist * float(r[0]) - 0.05)


## The camera's height follows the body smoothly on the ground (owner 2026-10-31: the camera jittered up and down
## stairs - each step lifts the body a few centimetres at once, and the camera hung on it rigidly); in the air it
## keeps up closely (jumps and falls stay tight). Snaps after a teleport or a big drop.
var _cam_y := INF


func _smooth_camera_height(delta: float) -> void:
	var y := global_position.y
	if _cam_y == INF or absf(y - _cam_y) > 2.5:
		_cam_y = y
	else:
		var rate := 14.0 if grounded else 40.0
		_cam_y += (y - _cam_y) * minf(1.0, delta * rate)
	_pivot.position.y = 1.55 + (_cam_y - y) + (_model.position.y if mount and _model else 0.0)


## Novelty potions' looks on you (the server's "#FX|kind|value|seconds|name", NoveltyPotions.cs, owner 2026-11-18): a
## size (Draught of the Wee Folk, Giant's Brew - held under a ceiling's height underground), a higher jump (Feather
## Draught) and a soft glow (Glowcap Juice). A beast's shape is the server's model change (morph).
var fx_size := 1.0
var fx_jump := 1.0
var _fx_glow: OmniLight3D


func fx(kind: String, value: String) -> void:
	match kind:
		"size":
			fx_size = clampf(float(value), 0.25, 1.5) if value != "" else 1.0
		"jump":
			fx_jump = clampf(float(value), 1.0, 2.0) if value != "" else 1.0
		"glow":
			if value == "":
				if _fx_glow and is_instance_valid(_fx_glow):
					_fx_glow.queue_free()
				_fx_glow = null
			else:
				if _fx_glow == null or not is_instance_valid(_fx_glow):
					_fx_glow = OmniLight3D.new()
					_fx_glow.name = "FxGlow"
					_fx_glow.position.y = 1.2
					_fx_glow.omni_range = 6.0
					_fx_glow.light_energy = 1.1
					_fx_glow.shadow_enabled = false
					add_child(_fx_glow)
				_fx_glow.light_color = Color.from_string(value, Color(1, 0.85, 0.5))


func _fx_step() -> void:
	if _model == null or not is_instance_valid(_model):
		return
	var size := fx_size
	var sky = get_parent().get("sky") if get_parent() else null
	if size > 1.15 and sky and bool(sky.get("dungeon")):
		size = 1.15                                          # (no giants under a dungeon's ceiling)
	# the factor each model carries now (a morph's model and your figure each their own): only a change rescales it,
	# so its own size (the look's, a race's) is never touched
	var applied := float(_model.get_meta("fx_applied", 1.0))
	if is_equal_approx(size, applied):
		return
	_model.scale = _model.scale / applied * size
	_model.set_meta("fx_applied", size)


func _process(_delta: float) -> void:
	_fx_step()
	run_tilt(_gear, _anim, _delta)
	var t_live := Time.get_ticks_usec()
	_process_timed(_delta)
	Perf.proc_add("player frame", Time.get_ticks_usec() - t_live)   # (the live log: process by part, and its hitch lines)


func _process_timed(_delta: float) -> void:
	if camera == null or (zone == null and region == null):
		return
	if flying or riding:
		_cam_y = INF
		_pivot.position.y = 1.55
		if flying:
			return
	else:
		_smooth_camera_height(_delta)
	# the eye itself (the shoulder offset moves it off the arm's end) stays above the ground and the water
	var b := camera.global_basis
	var eye := camera.global_position + b.x * camera.h_offset + b.y * camera.v_offset
	var lim := _water_h(eye.x, eye.z)
	if zone and not zone.city:
		lim = maxf(lim, _ground_h(eye.x, eye.z))
	if lim > -INF and eye.y < lim + CAM_CLEAR:
		camera.global_position.y += lim + CAM_CLEAR - eye.y


## The camera over open ground (owner 2026-11-12: "camera jittering near the ground", with a video): the arm's sphere
## grazed the terrain at a low angle, and a hair's change in the ground's height swung the arm's length in and out from
## one frame to the next. The arm leaves the terrain out now - _process keeps the eye above it, smoothly - and a ray
## checks that no hill stands between you and the camera: past one it comes in at once and eases back out.
const HILL_EASE := 3.0                          # how quickly the camera eases back out once a hill is out of the way
var _arm_len := -1.0
var _hill := INF
var _terrain_rids := {}
var _terrain_scan := 0.0
var _hill_query: PhysicsRayQueryParameters3D


func _set_arm_length(delta: float) -> void:
	if _arm_len < 0.0:
		_arm_len = _arm.spring_length
	_arm_len = lerpf(_arm_len, cam_distance, minf(1.0, delta * 10.0))
	_arm.spring_length = minf(_arm_len, _hill_room(delta))


func _hill_room(delta: float) -> float:
	_keep_terrain_out(delta)
	if flying or zone == null or zone.city or not is_inside_tree() or _arm.collision_mask == 0:
		_hill = INF
		return INF
	var from := _pivot.global_position
	var end := from + _arm.global_basis.z.normalized() * _arm_len
	var lim := maxf(_water_h(end.x, end.z), _ground_h(end.x, end.z))
	if lim > -INF and end.y < lim + CAM_CLEAR:
		end.y = lim + CAM_CLEAR                       # where _process will hold the camera
	if _hill_query == null:
		_hill_query = PhysicsRayQueryParameters3D.new()
		_hill_query.collision_mask = ZoneLoader.LAYER_FLOOR
		_hill_query.exclude = [get_rid()]
	_hill_query.from = from
	_hill_query.to = end
	var hit := get_world_3d().direct_space_state.intersect_ray(_hill_query)
	var room := INF
	if not hit.is_empty() and hit.collider is Node and (hit.collider as Node).is_in_group("open_terrain"):
		var f := from.distance_to(hit.position) / maxf(0.001, from.distance_to(end))
		room = maxf(CAM_MIN * 0.5, _arm_len * f - 0.3)
	if room < _hill:
		_hill = room                                  # a hill in the way: in at once
	elif _hill < INF:
		var to := minf(room, _arm_len + 0.5)
		_hill += maxf(0.5, (to - _hill) * HILL_EASE) * delta
		if _hill >= to:
			_hill = room
	return _hill


## The open ground's bodies left out of the arm and the shoulder sweep (the zones round you come and go).
func _keep_terrain_out(delta: float) -> void:
	_terrain_scan -= delta
	if _terrain_scan > 0.0:
		return
	_terrain_scan = 1.0
	var now := {}
	for body in get_tree().get_nodes_in_group("open_terrain"):
		if body is CollisionObject3D:
			now[(body as CollisionObject3D).get_rid()] = true
	if now.size() == _terrain_rids.size() and now.keys().all(func(r): return _terrain_rids.has(r)):
		return
	_terrain_rids = now
	_arm.clear_excluded_objects()
	_arm.add_excluded_object(get_rid())
	var ex: Array[RID] = [get_rid()]
	for r in now:
		_arm.add_excluded_object(r)
		ex.append(r)
	if _offset_query:
		_offset_query.exclude = ex


func _physics_process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_physics_step(delta)
	if lantern and torch:                                 # the belt lantern rides on your hip as you turn
		torch.position = LANTERN_AT.rotated(Vector3.UP, char_yaw + PI)
	_belt_tick()
	_lamp_tick()
	Perf.phys_add("player", Time.get_ticks_usec() - t0)        # (Perf's live log: the physics tick by part)


func _physics_step(delta: float) -> void:
	if hold_frames > 0:
		hold_frames -= 1
		velocity = Vector3.ZERO
		return
	if not _leap.is_empty():
		_leap_step(delta)
		return
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_lmb_world = false
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_rmb_world = false
	if not (_lmb_world or _rmb_world) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and input_enabled \
			and not action_mode:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE              # a release the world never saw (over a window)
		get_viewport().warp_mouse(_cursor_at)
	var rmb := input_enabled and _rmb_world and not dead       # a dead character doesn't move (both buttons either)
	var lmb := input_enabled and _lmb_world and not dead
	if riding:                                        # the horse carries you; the camera still orbits
		velocity = Vector3.ZERO
		if input_enabled and _act("jump"):
			PlayerData.dismount_requested.emit()          # PlayerDismountRequestHandler
		var clip := ride_clip if _anim and _anim.has_animation(ride_clip) else "ride_horse"
		if _anim and _anim.has_animation(clip) and _anim.current_animation != clip:
			_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
			_anim.play(clip, Fig3Figure.xfade(_model, 0.2))
		_pivot.rotation = Vector3(cam_pitch, cam_yaw, 0.0)
		_set_arm_length(delta)
		return
	if dead:
		autorun = false
	var classic := movement_mode == "classic"
	if rmb and lmb:
		autorun = false
	var fwd := _act("move_forward") or (rmb and lmb) or autorun
	var back := _act("move_back")
	var left := _act("turn_left")
	var right := _act("turn_right")
	if track_mode != "":
		var manual := fwd or back or _act("strafe_left") or _act("strafe_right") or (track_mode != "face" and (left or right))
		var gone: bool = track_target == null or not is_instance_valid(track_target) or not track_target.is_inside_tree() 				or (track_target.has_method("is_alive") and not track_target.is_alive())
		var far: bool = track_target != null and is_instance_valid(track_target) and track_mode == "stick" 				and global_position.distance_to(track_target.global_position) > STICK_BREAK_M
		if manual or gone or far or dead:
			stop_track()
		else:
			var d := track_target.global_position - global_position
			char_yaw = atan2(-d.x, -d.z)
			var gap := Vector2(d.x, d.z).length()
			if track_mode == "follow" and gap > FOLLOW_GAP_M or track_mode == "stick" and gap > STICK_GAP_M:
				fwd = true
	var strafe := 0.0
	var turn := 0.0
	if (rmb and not classic) or action_mode:          # modern: with the right mouse held, A/D strafe (action: always)
		strafe += (1.0 if right else 0.0) - (1.0 if left else 0.0)
	else:
		turn += (1.0 if left else 0.0) - (1.0 if right else 0.0)
	if not action_mode:
		strafe += (1.0 if _act("strafe_right") else 0.0) - (1.0 if _act("strafe_left") else 0.0)
	elif input_enabled and not dead and not _ui_typing():
		# action combat: the strafe keys still strafe, except those that are also its buttons (Q / E by default)
		strafe += (1.0 if Keybinds.held_unshared("strafe_right", AC_BUTTONS) else 0.0) \
				- (1.0 if Keybinds.held_unshared("strafe_left", AC_BUTTONS) else 0.0)
	strafe = clampf(strafe, -1.0, 1.0)
	var ahead := (1.0 if fwd else 0.0) - (1.0 if back else 0.0)
	# a gamepad's left stick (Pad, owner 2026-11-10: "variable speed based on how much you push the stick forward"):
	# it steers as the keys do, and how far it is pushed is the pace - a short push walks, a full one runs
	var analog := 1.0
	_pad_walk = false
	if action_mode and input_enabled and not dead and not _ui_typing() and strafe == 0.0 and (ahead == 0.0 or autorun) \
			and not (rmb and lmb):
		var mv: Vector2 = Pad.move_vector()
		if mv != Vector2.ZERO:
			autorun = false
			if track_mode != "":
				stop_track()
			var n := mv.normalized()
			if absf(n.x) < 0.2:
				n.x = 0.0                                    # (nearly straight is straight: no lean for a wobble)
			if absf(n.y) < 0.2:
				n.y = 0.0
			n = n.normalized()
			strafe = n.x
			ahead = n.y
			analog = maxf(0.12, mv.length())
			_pad_walk = analog * RUN_SPEED <= WALK_SPEED * 1.15

	if flying:
		_fly(delta, ahead, strafe, turn)
		return

	# Action combat with the weapon away and no spell being cast (owner 2026-10-28): the camera looks freely - you can
	# turn it to see your character's face - and the character turns to run where you steer, relative to the camera.
	# Weapon out, casting or aiming: you face where you look, as before. Sitting: you stay put either way.
	var free_dir := Vector3.ZERO
	var lock_yaw := _lock_yaw() if action_mode and not dead and cc == "" and not sitting else NAN
	if not is_nan(lock_yaw) and (_faces_camera() or (ahead == 0.0 and strafe == 0.0)):
		char_yaw = lerp_angle(char_yaw, lock_yaw, minf(1.0, delta * 18.0))   # locked on: face the target
	elif action_mode and not dead and cc == "":
		if not _faces_camera():
			if ahead != 0.0 or strafe != 0.0:
				free_dir = Vector3(strafe, 0.0, -ahead).normalized().rotated(Vector3.UP, cam_yaw)
				char_yaw = lerp_angle(char_yaw, atan2(-free_dir.x, -free_dir.z), minf(1.0, delta * FREE_TURN_RATE))
				ahead = 1.0                                # (the body runs forward, toward where it is going)
				strafe = 0.0
		elif not sitting:
			char_yaw = lerp_angle(char_yaw, cam_yaw, minf(1.0, delta * 18.0))   # (drawn: turn to the camera's heading)

	char_yaw += turn * TURN_RATE * delta
	var moving := absf(ahead) > 0.0 or absf(strafe) > 0.0
	if not lmb and not action_mode and (moving or absf(turn) > 0.0):
		cam_yaw = lerp_angle(cam_yaw, char_yaw, minf(1.0, delta * 8.0))   # camera swings back behind
	if not rmb and not lmb and absf(turn) > 0.0:
		cam_yaw = char_yaw

	var local := Vector3(strafe, 0.0, -ahead)
	if local.length() > 1.0:
		local = local.normalized()                    # diagonals are not faster
	var water := _water_h(global_position.x, global_position.z) if zone else -INF
	var bed := _ground_h(global_position.x, global_position.z, global_position.y) if zone else -INF
	swimming = water - bed > SWIM_DEPTH and global_position.y < water + 0.05     # deep enough, and in it (not above)
	if sounds:
		sounds.surface = "swim" if swimming else ("water" if water - global_position.y > 0.1 else "dirt")
	var speed := RUN_SPEED
	if swimming:
		speed = SWIM_SPEED
	elif ahead < 0.0:
		speed = CLASSIC_BACK_SPEED if classic else BACK_SPEED   # backpedalling, straight or diagonal
	elif classic and ahead == 0.0 and strafe != 0.0:
		speed = CLASSIC_SIDE_SPEED                    # DAoC's slow side-step
	elif walking or (_key(KEY_SHIFT) and not action_mode):   # (action combat: Shift sprints - ActionCombatMode)
		speed = WALK_SPEED
	var wish := local.rotated(Vector3.UP, char_yaw) * speed * speed_mult * buff_speed * snare_mult * encumbrance * stealth_mult \
			* _wounded_mult() * (0.5 if action_mode and _defend_slow_left > 0.0 else 1.0) * (WALK_SPEED / RUN_SPEED if warding else 1.0) * analog
	if free_dir != Vector3.ZERO:
		wish = free_dir * wish.length()                 # free look: straight where you steer while the body turns to it
	_defend_slow_left = maxf(0.0, _defend_slow_left - delta)
	if aiming and action_mode:
		wish = wish * 0.5 if aim_move else Vector3.ZERO
	if _dash_left > 0.0:                              # a dodge: a short burst on top of the run (Action Combat)
		_dash_left -= delta
		wish += _dash * clampf(_dash_left / 0.22, 0.0, 1.0)
	if cc != "":
		wish = Vector3.ZERO                             # stunned / mesmerized / rooted: no moving

	if not climbing and not swimming and ahead > 0.0 and cc == "" and _climb_ahead():
		climbing = true
		PlayerData.message.emit("You start climbing.", "system")
	if climbing and (_act("jump") or swimming or cc != "" or dead):
		_stop_climbing()
	if climbing:
		# up while pressing forward (into the ladder: the climb wall holds you), down with back, still otherwise
		var rate := minf(1.0, speed_mult * buff_speed * snare_mult * encumbrance)
		_climb_vy = CLIMB_SPEED * rate * (1.0 if ahead > 0.0 else (-1.0 if ahead < 0.0 else 0.0))
		var push := wish if ahead > 0.0 else Vector3.ZERO
		velocity = Vector3(push.x, _climb_vy, push.z)
		grounded = false
		_client_move(delta)
		if ahead < 0.0 and grounded:
			_stop_climbing()                              # down at the bottom
		elif ahead > 0.0 and not _climb_ahead():
			_stop_climbing()                              # over the top: stepped off onto the floor
		_air_time = 0.0
		_animate(ahead, strafe, speed, delta)
		_pivot.rotation = Vector3(cam_pitch, cam_yaw, 0.0)
		_set_arm_length(delta)
		return
	if swimming:
		velocity.x = wish.x
		velocity.z = wish.z
		# 1.65: surface swimming only (diving came with Trials of Atlantis, 1.70) - held at the surface
		velocity.y = clampf((water - SWIM_FLOAT - global_position.y) * 4.0, -3.0, 3.0)
	elif grounded:
		velocity.x = wish.x
		velocity.z = wish.z
		velocity.y = JUMP_VELOCITY * fx_jump if _act("jump") else 0.0
	else:
		# airborne: keep the take-off momentum, a little steering
		velocity.x = lerpf(velocity.x, wish.x, AIR_CONTROL * delta * 10.0)
		velocity.z = lerpf(velocity.z, wish.z, AIR_CONTROL * delta * 10.0)
		velocity.y -= GRAVITY * delta
	_client_move(delta)
	_air_time = 0.0 if grounded or swimming else _air_time + delta

	if zone and zone.city and grounded:
		_last_footing = global_position
	if zone and zone.city and _last_footing != Vector3.ZERO and global_position.y < _last_footing.y - 300.0:
		global_position = _last_footing + Vector3(0, 0.3, 0)   # fell out of a city / dungeon: back where you stood
		velocity = Vector3.ZERO
	if zone and not zone.city and global_position.y < _ground_h(global_position.x, global_position.z, global_position.y) - 2.0:
		global_position.y = _ground_h(global_position.x, global_position.z) + 0.5   # fell through: recover

	# the legs keep pace with how fast you really go - sprint, speed buffs, snares, wounds (owner 2026-10-31)
	_animate(ahead, strafe, Vector2(wish.x, wish.z).length() if not swimming else speed, delta)
	cam_kick = move_toward(cam_kick, 0.0, delta * 0.5)
	cam_shake = move_toward(cam_shake, 0.0, delta * 0.06)
	if camera:
		var want := shoulder if action_mode else Vector2.ZERO
		# the over-the-shoulder offset slides the view sideways past where the arm checked (owner 2026-10-28: in
		# Camelot's alleys the camera looked through the wall beside you): only as far as there is room
		if want != Vector2.ZERO and not flying:
			want.x = signf(want.x) * _offset_room(camera.global_basis.x * signf(want.x), absf(want.x))
			want.y = signf(want.y) * _offset_room(camera.global_basis.y * signf(want.y), absf(want.y))
		var rate := minf(1.0, delta * 6.0)
		camera.h_offset = want.x if absf(want.x) < absf(camera.h_offset) else lerpf(camera.h_offset, want.x, rate)
		camera.v_offset = want.y if absf(want.y) < absf(camera.v_offset) else lerpf(camera.v_offset, want.y, rate)
	var shake := Vector2.ZERO
	if cam_shake > 0.0:
		var ts := Time.get_ticks_msec() * 0.001
		shake = Vector2(sin(ts * 53.0), sin(ts * 41.0 + 1.7)) * cam_shake
	_pivot.rotation = Vector3(cam_pitch + cam_kick + shake.x, cam_yaw + shake.y, 0.0)
	_set_arm_length(delta)


## Action Combat's dodge: a quick hop toward `local_dir` (x right, z back, in the character's frame) - the server's
## evade window is what actually avoids the blow; this is the body getting out of the way.
func dodge(local_dir: Vector3) -> void:
	if dead or cc != "" or not grounded:
		return
	leave_mount()
	var d := local_dir
	d.y = 0.0
	if d.length() < 0.1:
		d = Vector3(0, 0, 1)                         # no direction held: a step back
	_dash = d.normalized().rotated(Vector3.UP, char_yaw) * RUN_SPEED * 2.6
	_dash_left = 0.22


func _animate(ahead: float, strafe: float, speed: float, delta: float) -> void:
	if mount and is_instance_valid(mount) and not dead:
		# on your horse: you sit (ride_horse) - no lean, no run cycle - and the horse's legs follow the ground speed
		_body_offset = 0.0
		_apply_model_yaw()
		var ground := Vector2(velocity.x, velocity.z).length()
		Mounts.animate(mount, ground)
		Mounts.rider_pose(_anim, mount, ground)
		if _model:
			_model.position = Mounts.seat_point(mount)
		return
	# diagonal movement leans the body toward the travel direction (WoW turns the legs 45 degrees)
	# pure strafing turns the body most of the way toward the side and keeps the run cycle going: the client's own
	# side-step clips are DAoC's slow shuffle, which looked frozen at full strafe speed (owner, 2026-10-09)
	var target_offset := 0.0
	var classic := movement_mode == "classic"
	if classic:
		pass                                          # classic: the body always faces forward
	elif ahead > 0.0 and strafe != 0.0:
		target_offset = -strafe * PI * 0.25
	elif ahead < 0.0 and strafe != 0.0:
		target_offset = strafe * PI * 0.25
	elif ahead == 0.0 and strafe != 0.0:
		target_offset = -strafe * PI * 0.4
	_body_offset = lerp_angle(_body_offset, target_offset, minf(1.0, delta * 10.0))
	_apply_model_yaw()
	_action_left -= delta
	_ward_hold()
	var moving := ahead != 0.0 or strafe != 0.0
	# upper / lower body (claude 2026-11-09; owner: a swing on the move took its own baked step and slid along, facing
	# where the body ran, not where you looked): while a swing, a style, a parry or an emote plays on the move, the
	# legs keep their run / walk in step and the upper body plays the action, turned back to where you face
	# (Fig3Figure.set_lower)
	var legs := ""
	var legs_speed := 1.0
	# a song played on the move (owner 2026-11-23: "Don't let their music playing animation be interrupted by running
	# ... their legs can still move ... let the top half animation still play"): the same split, the arms playing on
	var song_moving := casting_spell and song_instrument > 0
	if moving and grounded and not swimming and not climbing and not dead and force_clip == "" \
			and (_action_left > 0.0 or song_moving):
		if ahead < 0.0:
			legs = "walk_back"
			legs_speed = _sync("walk_back", "back", speed)
		elif classic and ahead == 0.0 and strafe != 0.0:
			legs = "strafe_right" if strafe > 0.0 else "strafe_left"
			legs_speed = _sync(legs, "strafe", speed)
		elif speed == WALK_SPEED or _pad_walk:
			legs = "walk"
			legs_speed = _sync("walk", "walk", speed)
		else:
			legs = "run"
			legs_speed = _sync("run", "run", speed)
		if _model is Fig3Figure and (_model as Fig3Figure).action_twists(_action):
			legs = ""                                      # a spin or a roll plays whole (Fig3Figure.action_twists)
	elif _ward_pose != "" and grounded and not swimming and not dead and _anim and _anim.has_animation("idle"):
		legs = "idle"                                      # (the Mana Shield held standing: the legs stand, only the arms parry)
	# (how fast you turn - kept for the figure)
	var facing := char_yaw + _body_offset
	var yaw_rate := wrapf(facing - _last_facing, -PI, PI) / maxf(delta, 0.001) if not is_nan(_last_facing) else 0.0
	_last_facing = facing
	_turn_rate = lerpf(_turn_rate, clampf(yaw_rate, -20.0, 20.0), clampf(delta * 10.0, 0.0, 1.0))
	_turn_step_left -= delta
	# (2026-11-09: taken out - the walk stepping in place looked floaty; Fig3Figure's Sway keeps the feet planted and
	# steps them round instead)
	if _model is Fig3Figure:
		(_model as Fig3Figure).set_lower(legs, legs_speed, -_body_offset)
		(_model as Fig3Figure).look_point = _look_point()
	if casting_spell:
		_cast_left -= delta
		# moving ends the casting pose at once (as the old client: moving interrupts a cast - the server says so a
		# moment later), and a cast nothing came back for ends after its time
		if (moving and Server.active and song_instrument == 0) or _cast_left < -CAST_GRACE:
			cast_end(false)
	if moving and _action == "stand_up":
		_action_left = 0.0                            # walking off from a sit goes straight into the run
	if dead:
		if not _death_played:                         # once, then the last frame holds (the clip doesn't loop)
			_death_played = true
			_one_shot("death")
	elif force_clip != "":
		_play(force_clip)
	elif _action_left > 0.0 and (grounded or swimming):
		# a swing / flinch / cast end plays out even while moving (owner 2026-10-10: moving cut swings off, and
		# stopping mid-swing left the run clip playing): the 1.65 client has no upper / lower body blending, so a
		# started full-body action finishes, sliding along, and movement takes over after it. In the water too
		# (owner 2026-10-14: combat while swimming as the original) - the figures have no swimming swings or casts
		# (anims.csv / canims.csv), so the same full-body clips play at the surface
		pass
	elif song_moving and moving and grounded and not swimming and not climbing:
		_play(_cast_clips[1])                         # the song's playing pose over the running legs (set_lower above)
	elif climbing:
		# the figure's anims.csv Ladder clip (Cat_CL_H_up.kfa, "climb up"): run backwards going down, held still
		_play("ladder" if _anim and _anim.has_animation("ladder") else "idle", signf(_climb_vy))
	elif sitting and not moving:
		_play("sit_idle")
	elif swimming and not moving and casting_spell:
		_play(_cast_clips[1])                         # a cast held in the water (moving stops a cast)
	elif swimming and not moving and _bow_hold:
		_play(_ranged() + "_aim")
	elif swimming:
		_play("swim")
	elif not grounded and (velocity.y > 0.0 or _air_time > 0.15):
		_play("jump")                                 # a jump, or a real fall - not a short drop off a ledge
	elif ahead < 0.0:
		_play("walk_back", _sync("walk_back", "back", speed))
	elif classic and ahead == 0.0 and strafe != 0.0:
		var clip := "strafe_right" if strafe > 0.0 else "strafe_left"
		_play(clip, _sync(clip, "strafe", speed))
	elif ahead >= 0.0 and (ahead > 0.0 or strafe != 0.0):
		if speed == WALK_SPEED or _pad_walk:
			_play("walk", _sync("walk", "walk", speed))
		else:
			_play("run", _sync("run", "run", speed))
	elif casting_spell:
		_play(_cast_clips[1])
	elif _bow_hold:
		_play(_ranged() + "_aim")
	else:
		_play(_combat_clip("combat_idle") if in_combat else "idle")


func _register_torch() -> void:
	if zone:
		zone.add_dynamic_light(torch, float(torch.get_meta("base_energy", TORCH_ENERGY * torch_brightness())))


## How bright your torch (or the remastered belt lantern) burns, 0.2 - 1.0 of what it was (owner 2026-12-04: "Make a
## torch brightness setting. Current brightness would be max brightness, allow for it go lower"): Options > Video,
## settings.cfg [display] torch_brightness.
static var _torch_k := -1.0


static func torch_brightness() -> float:
	if _torch_k < 0.0:
		_torch_k = clampf(float(UiArt.load_settings().get_value("display", "torch_brightness", 1.0)), 0.2, 1.0)
	return _torch_k


func set_torch_brightness(k: float) -> void:
	_torch_k = clampf(k, 0.2, 1.0)
	set_lantern(lantern)                                  # (its energy again, and the zone's night scaling of it)


## REMASTERED LIGHTING (SkySystem._set_extras, owner 2026-10-28: "a softer, yellow light, maybe originating at the
## hip, could simulate a belt lantern"): the torch becomes a warm lantern on your belt - a soft pool of yellow light
## round your feet, flickering a little, casting your shadow and the trees' - instead of the client's white light
## 3.2 m overhead. Off: the client's torch again.
const LANTERN_AT := Vector3(0.3, 1.0, 0.15)          # hip height, at your side (turned with you)
# (owner 2026-10-28, after the first: "needs to spread a bit more or be a bit more powerful ... too weak to have much
# utility in truly dark areas" - 1.6 over 13 m was a pool round your feet; brighter alone barely helped - the
# reach is the falloff: 0.5, a near-linear fade, lights the clearing round you and the trunks at its edge)
const LANTERN_ENERGY := 3.4
const LANTERN_RANGE := 30.0
const LANTERN_FALLOFF := 0.5
var lantern := false


func set_lantern(on: bool) -> void:
	lantern = on
	if torch == null:
		return
	if on:
		torch.light_color = Color(1.0, 0.74, 0.42)
		torch.omni_range = SkySystem._t("lantern_range", LANTERN_RANGE)
		torch.omni_attenuation = SkySystem._t("lantern_falloff", LANTERN_FALLOFF)   # brightest near you, a long fade
		# softer (owner 2026-11-16: "the shadows can be a bit too distracting with the way they bounce around and catch
		# body parts like the arms and legs as they move ... still give good shadow but maybe not as sharp"): a wider
		# flame and more blur for gentle edges, a little lighter, and your own body casts none from it (SELF_LAYER) - your
		# arms and legs swinging threw the big moving shadows; the world's shadows stay
		torch.shadow_blur = 3.0
		torch.shadow_opacity = 0.85
		torch.shadow_caster_mask = 0xFFFFF & ~SELF_LAYER & ~BELT_LAYER
		# (owner 2026-12-16: on you, the lantern made "unappealing lighting" - a point light a hand's width from your hip
		# blew out what was next to it, lit the face from below, streaked the clothes with shine. It lights the world
		# now, not you: you have your own lantern light - _lamp_tick)
		torch.light_cull_mask = 0xFFFFF & ~BELT_LAYER & ~SELF_LAYER
		torch.light_volumetric_fog_energy = 0.04         # (no ball of glowing haze round you)
		torch.light_size = 0.3                           # a lamp's flame, not a point: soft shadow edges
		torch.set_meta("base_energy", SkySystem._t("lantern", LANTERN_ENERGY) * torch_brightness())
		torch.set_meta("flicker", 0.06)
		torch.set_meta("flicker_seed", 3.0)
		torch.position = LANTERN_AT.rotated(Vector3.UP, char_yaw + PI)
	else:
		torch.light_color = Color.WHITE
		torch.omni_range = TORCH_RANGE
		torch.omni_attenuation = 1.0
		torch.shadow_enabled = false
		torch.light_volumetric_fog_energy = 0.25
		torch.light_size = 0.0
		torch.set_meta("base_energy", TORCH_ENERGY * torch_brightness())
		if torch.has_meta("flicker"):
			torch.remove_meta("flicker")
		torch.position = Vector3(0.0, TORCH_HEIGHT, 0.0)
	if zone:
		zone.set_light_level(zone.light_level())


func set_torch(on: bool) -> void:
	torch_on = on
	if torch:
		torch.visible = on


## Your figure's own render layer (SELF_LAYER only): the lantern on your belt casts no shadow of you (set_lantern).
const SELF_LAYER := 1 << 10
## The lantern itself on your belt while it is lit (owner 2026-11-16: "a small model of a belt lantern that appears on
## the character where the light originates from ... when the lantern is toggled on"): the hanging lantern of the
## housing wall torch (its frame, glass and cap - not the wall bracket or the flame cards), scaled down, its glass where
## the light is.
const BELT_MODEL := "res://content/housing/models/obj_int_wall_torch_04.gltf"
const BELT_PARTS := ["torch_04_3", "torch_04_5", "torch_04_6", "torch_04_7", "torch_04_8", "torch_04_9"]   # (":" -> "_")
const BELT_GLOW := "torch_04_8"                          # the glass: lit from inside
const BELT_SCALE := 0.55
## On the hip (owner 2026-11-16: "lantern position floats in front of the player rather than sitting on their hip"): beside
## the pelvis bone, a little below it, riding with the body; the light sits in its glass (eased, so it doesn't bob the
## shadows). The lantern's own parts are on BELT_LAYER, which the light doesn't reach (the light inside its glass burned
## it white).
const BELT_SIDE := 0.19
const BELT_DROP := 0.1
const BELT_LAYER := 1 << 11
var _light_at := Vector3.INF
const BELT_GLASS := Vector3(0.0, 0.2, 0.28)            # the glass's middle in the model
var _belt: Node3D
var _belt_failed := false
var _layer_tick := 0


## The lantern's light on you (owner 2026-12-16): a soft warm key in front of and above the face - where a film's key
## light sits - and a faint glow from the lantern's side, on your own figure only (SELF_LAYER), the lantern's colour and
## flicker, as bright however near (no fall-off: nothing next to it blows out) and with no shine (no streaks).
const LAMP_KEY_AT := Vector3(0.28, 1.95, 0.75)          # (in the turned model: x to the lantern's side, +z ahead of you)
const LAMP_KEY := 0.28                                  # of the lantern's own brightness
const LAMP_SIDE := 0.12
var _lamp_key: OmniLight3D
var _lamp_side: OmniLight3D


func _lamp_light(nm: String, rng: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.name = nm
	l.light_cull_mask = SELF_LAYER
	l.light_specular = 0.0
	l.omni_range = rng
	l.omni_attenuation = 0.0
	l.shadow_enabled = false
	l.light_volumetric_fog_energy = 0.0
	l.visible = false
	add_child(l)
	return l


func _lamp_tick() -> void:
	var on := lantern and torch_on and torch != null and torch.visible and not flying
	if not on:
		if _lamp_key and _lamp_key.visible:
			_lamp_key.visible = false
			_lamp_side.visible = false
		return
	if _lamp_key == null or not is_instance_valid(_lamp_key):
		_lamp_key = _lamp_light("LanternOnYou", 3.0)
		_lamp_side = _lamp_light("LanternGlowOnYou", 1.1)
	var yaw := (_vis_yaw if not is_nan(_vis_yaw) else char_yaw) + PI
	var side := 1.0 if LANTERN_AT.x >= 0.0 else -1.0
	_lamp_key.position = Vector3(LAMP_KEY_AT.x * side, LAMP_KEY_AT.y, LAMP_KEY_AT.z).rotated(Vector3.UP, yaw)
	var hip := _light_at if _light_at != Vector3.INF else torch.global_position
	_lamp_side.global_position = hip + (hip - global_position * Vector3(1, 0, 1) - Vector3(0, hip.y, 0)).normalized() * 0.45
	for l in [_lamp_key, _lamp_side]:
		(l as OmniLight3D).light_color = torch.light_color
		(l as OmniLight3D).visible = true
	_lamp_key.light_energy = torch.light_energy * LAMP_KEY
	_lamp_side.light_energy = torch.light_energy * LAMP_SIDE


func _belt_tick() -> void:
	_layer_tick += 1
	if _layer_tick % 20 == 0 and _model:
		for g in _model.find_children("*", "GeometryInstance3D", true, false):
			if (g as GeometryInstance3D).layers != SELF_LAYER:
				(g as GeometryInstance3D).layers = SELF_LAYER
	var want := lantern and torch_on and torch != null and not flying
	if _belt != null and not is_instance_valid(_belt):
		_belt = null                                       # (the figure was rebuilt - a new outfit - and took it along)
	if want and _belt == null and not _belt_failed:
		_belt = _build_belt()
		_belt_failed = _belt == null
	if _belt == null:
		return
	if want and not _belt_on_hip():
		want = false                                       # (no skeleton to hang it on: the light alone)
	if _belt.visible != want:
		_belt.visible = want
	if want:
		var at := _belt.global_position
		_light_at = at if _light_at == Vector3.INF or _light_at.distance_to(at) > 2.0 else _light_at.lerp(at, 0.2)
		torch.global_position = _light_at
	else:
		_light_at = Vector3.INF


## The lantern hangs from the figure's pelvis bone itself (owner 2026-11-16: placed beside where the body was, it
## "seems to be stuck to a point in space rather than to the character's model itself ... moving in circles, it either
## went far away from the body or into it"): a BoneAttachment3D on "Bip01 Pelvis", the lantern set once at the belt -
## beside the hip, a little below - in the bone's own space, so it turns, walks and sways with the body. False when the
## figure has no such bone.
var _hip_attach: BoneAttachment3D


func _belt_on_hip() -> bool:
	if _model == null:
		return false
	if _hip_attach != null and is_instance_valid(_hip_attach) and _model.is_ancestor_of(_hip_attach) \
			and _belt.get_parent() == _hip_attach:
		return true
	var sk := _model.find_children("*", "Skeleton3D", true, false)
	var skel: Skeleton3D = sk[0] if not sk.is_empty() else null
	var bone := skel.find_bone("Bip01 Pelvis") if skel else -1
	if bone < 0:
		return false
	if _hip_attach == null or not is_instance_valid(_hip_attach) or not _model.is_ancestor_of(_hip_attach):
		_hip_attach = BoneAttachment3D.new()
		_hip_attach.name = "LanternHip"
		_hip_attach.bone_name = "Bip01 Pelvis"
		skel.add_child(_hip_attach)
	var pelvis := skel.global_transform * skel.get_bone_global_pose(bone)
	var facing := Basis(Vector3.UP, char_yaw + PI)       # (the way you face now: the bone carries it from here)
	var want := Transform3D(facing, pelvis.origin + facing.x * BELT_SIDE + Vector3(0, -BELT_DROP, 0))
	_belt.reparent(_hip_attach, false)
	_belt.transform = pelvis.affine_inverse() * want
	return true


func _build_belt() -> Node3D:
	if not ResourceLoader.exists(BELT_MODEL) and not FileAccess.file_exists(BELT_MODEL):
		return null
	var scene := NifScene.new()
	if not scene.load_scene(BELT_MODEL):
		scene.free()
		return null
	for mi in scene.find_children("*", "MeshInstance3D", true, false):
		var part := String(mi.name).replace(":", "_")
		(mi as MeshInstance3D).visible = part in BELT_PARTS
		(mi as MeshInstance3D).layers = BELT_LAYER
		if part == BELT_GLOW:
			var glow := StandardMaterial3D.new()
			glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			glow.albedo_color = Color(1.0, 0.62, 0.25, 0.55)
			(mi as MeshInstance3D).material_overlay = glow
		elif part in BELT_PARTS:
			var brass := StandardMaterial3D.new()               # (the wall torch's pale metal, darkened to brass)
			brass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			brass.blend_mode = BaseMaterial3D.BLEND_MODE_MUL
			brass.albedo_color = Color(0.55, 0.43, 0.28)
			(mi as MeshInstance3D).material_overlay = brass
	scene.scale = Vector3.ONE * BELT_SCALE
	scene.position = -BELT_GLASS * BELT_SCALE
	var pivot := Node3D.new()
	pivot.name = "BeltLantern"
	pivot.add_child(scene)
	add_child(pivot)
	return pivot


## The client's order (see PICK_LIFT): vertical integrate, floor pick at the new spot (lift onto anything within the
## pick range), slide along walls at that height, then stand on a floor within 1 unit or fall.
func _client_move(delta: float) -> void:
	var start_pos := global_position
	var feet_before := global_position.y
	var vy := velocity.y
	var y := feet_before + vy * delta
	var step := Vector3(velocity.x, 0.0, velocity.z) * delta
	var floor_y := _floor_below(Vector3(global_position.x + step.x, y, global_position.z + step.z), feet_before)
	var on_ladder := climbing and _climb_ahead()
	if floor_y > y and not on_ladder:
		y = floor_y                                     # 2. lifted onto the floor (the client's step-up)
	if step.length() > 0.0001 and grounded and not on_ladder:
		# ...and at the collider's leading edge: a step no taller than the collider's lift (one the walls would let
		# through anyway) lifts you as you reach it, so steep narrow stairs (0.40 m risers on 0.25 m treads at the
		# Lethantis tower) don't catch the next riser before the centre is over the step
		var lead := global_position + step.normalized() * (STEP_LEAD + 0.02)
		var lead_y := _floor_below(Vector3(lead.x, y, lead.z), feet_before)
		if lead_y > y and lead_y - y <= COLLIDER_LIFT:
			y = lead_y
	global_position.y = y
	velocity = Vector3(velocity.x, 0.0, velocity.z)
	var was_at := global_position
	move_and_slide()                                    # 3. walls only, horizontal
	global_position.y = y                               # flattened normals: walls never push up or down
	if edges and not edges.allows(global_position):
		# the world's edge (EdgeVeil): no nearer - slide along it on whichever axis still may, else stay put
		var now := global_position
		if edges.allows(Vector3(now.x, y, was_at.z)):
			global_position = Vector3(now.x, y, was_at.z)
		elif edges.allows(Vector3(was_at.x, y, now.z)):
			global_position = Vector3(was_at.x, y, now.z)
		elif edges.allows(was_at) or not edges.allows(now):
			global_position = Vector3(was_at.x, y, was_at.z) if edges.allows(was_at) else now
	velocity.y = vy
	floor_y = _floor_below(global_position, feet_before)
	if not climbing and not swimming and not flying and global_position.y - floor_y <= FALL_HEIGHT + 0.025 \
			and _floor_n.y < cos(deg_to_rad(MAX_SLOPE_DEG)) and _steep_run(_floor_n, floor_y):
		# too steep: no further up it, and it lets you down - slide off along its fall line
		var down := Vector2(_floor_n.x, _floor_n.z).normalized()
		var moved := Vector2(global_position.x - start_pos.x, global_position.z - start_pos.z)
		if floor_y > feet_before + 0.005 and moved.dot(down) < 0.0:
			global_position = Vector3(start_pos.x, feet_before, start_pos.z)
		global_position.x += down.x * SLIDE_MPS * delta
		global_position.z += down.y * SLIDE_MPS * delta
		var under := _floor_below(global_position, global_position.y)
		if global_position.y - under <= 1.5:
			global_position.y = under               # held to it while sliding (not a fall: no fall damage on the way)
			grounded = true
			velocity.y = 0.0
			return
		floor_y = under
	var was_grounded := grounded
	# (+1 unit: the client's "more than 16 units" - a 16-unit stair riser measures 16.0x in floats and must not fall)
	if climbing and vy >= 0.0:
		grounded = false                                # on the ladder: held by it, not standing
	elif was_grounded and vy <= 0.0 and not swimming and global_position.y - floor_y <= FALL_HEIGHT + 0.025:
		global_position.y = floor_y                     # walking down: stay on the ground (not a fall in the client)
		grounded = true
		velocity.y = 0.0
		_last_footing = global_position
	elif global_position.y - floor_y <= FLOOR_SNAP and vy <= 0.0:
		global_position.y = maxf(global_position.y, floor_y) if swimming else floor_y
		if not was_grounded and not swimming and not flying and vy < 0.0:
			landed.emit(-vy / 0.025)                    # PlayerPositionUpdateHandler: fall damage on touching ground
		grounded = not swimming
		velocity.y = 0.0 if not swimming else velocity.y
	else:
		grounded = false
		if swimming and global_position.y < floor_y:
			global_position.y = floor_y                 # swimming along the lake bed


## Is the ground here (surface normal n, floor height y) the face of something tall - does it go on rising that steeply
## for STEEP_RUN_M uphill? (_floor_n is the last pick's: kept round the probe.)
func _steep_run(n: Vector3, y: float) -> bool:
	var keep := _floor_n
	var up := -Vector2(n.x, n.z).normalized()
	var p := global_position + Vector3(up.x, 0.0, up.y) * STEEP_RUN_M
	var ahead := _floor_below(Vector3(p.x, y, p.z), y + 1.9)   # (picked from 1.9 m up: under a doorway's lintel)
	_floor_n = keep
	return ahead - y > 1.4                                          # (1.2 m on: rising more than ~50 degrees)


## A ladder's climb wall right in front of the character (ZoneLoader's ClimbBodies), at the collider's bottom (0.5 m)
## or chest height: climbing lasts until the collider's bottom is over the top of the climb wall.
func _climb_ahead() -> bool:
	var fwd := Vector3(-sin(char_yaw), 0.0, -cos(char_yaw))
	var space := get_world_3d().direct_space_state
	for h in [0.5, 1.2]:
		var from := global_position + Vector3(0, h, 0)
		var q := PhysicsRayQueryParameters3D.create(from, from + fwd * (STEP_LEAD + 0.3), ZoneLoader.LAYER_WALL)
		q.hit_back_faces = true
		var hit := space.intersect_ray(q)
		if not hit.is_empty() and hit.collider is Node and (hit.collider as Node).name == "ClimbBodies":
			return true
	return false


func _stop_climbing() -> void:
	if climbing:
		climbing = false
		_climb_vy = 0.0
		PlayerData.message.emit("You are no longer climbing.", "system")


func _ground_h(x: float, z: float, near_y := INF) -> float:
	return region.height_at(x, z, near_y) if region else zone.height_at(x, z, near_y)


func _water_h(x: float, z: float) -> float:
	return region.water_level_at(x, z) if region else zone.water_level_at(x, z)


## Seamless zones: you crossed a border and the scene moved by -d.
func rebase(d: Vector3) -> void:
	if _last_footing != Vector3.ZERO:
		_last_footing -= d


## Height of the floor under p: a ray straight down from max(64 units, this frame's drop) above the feet against the
## floor layer (terrain + every visible face), like the client's pick (game.dll 0x467692). -INF when nothing is hit.
func _floor_below(p: Vector3, feet_before: float) -> float:
	var start := p.y + maxf(PICK_LIFT, feet_before - p.y)
	var best := -INF
	_floor_n = Vector3.UP
	if zone and not zone.city:
		# (a city's grid is the HIGHEST floor at each point - roofs, wall tops: as a floor its slopes between a street
		# and a wall lifted you up onto the wall, owner 2026-10-10 "an invisible bowl" in Camelot; cities use the pick)
		var t := _ground_h(p.x, p.z)
		if t <= start:
			best = t
			var e := 0.8
			_floor_n = Vector3(_ground_h(p.x - e, p.z) - _ground_h(p.x + e, p.z), 2.0 * e,
					_ground_h(p.x, p.z - e) - _ground_h(p.x, p.z + e)).normalized()
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, start, p.z), Vector3(p.x, start - 500.0, p.z),
			ZoneLoader.LAYER_FLOOR)
	q.hit_back_faces = false
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit and hit.position.y > best:
		best = hit.position.y
		_floor_n = hit.normal if hit.normal.y > 0.0 else -hit.normal
	return best


## Playback rate that makes a clip's feet match the ground: movement speed / (stride per cycle / cycle length).
func _sync(clip: String, stride_key: String, speed_mps: float) -> float:
	if _model is Fig3Figure and clip in ["run", "walk"]:      # a race figure: its own clip's measured pace
		var nat := (_model as Fig3Figure).natural_speed(clip)
		if nat > 0.0:
			return clampf(speed_mps / nat, 0.4, 3.0)
	var stride := float(_strides.get(stride_key, 0.0))
	var length := float(_clip_len.get(clip, 0.0))
	if stride <= 0.0 or length <= 0.0:
		return 1.0
	return clampf((speed_mps / 0.025) / (stride / length), 0.3, 3.0)


func _fly(delta: float, ahead: float, strafe: float, turn: float) -> void:
	# fly where the camera looks: forward/back along the view (pitch included), strafe sideways, Space up, Ctrl down
	cam_yaw += turn * TURN_RATE * delta
	char_yaw = cam_yaw
	var basis := Basis(Vector3.UP, cam_yaw) * Basis(Vector3.RIGHT, cam_pitch)
	var move := basis * Vector3(strafe, 0.0, -ahead)
	if _key(KEY_SPACE):
		move.y += 1.0
	if _key(KEY_CTRL):
		move.y -= 1.0
	var spd := FLY_FAST if _key(KEY_SHIFT) else FLY_SPEED
	if move.length() > 0.01:
		global_position += move.normalized() * spd * delta
	velocity = Vector3.ZERO
	_apply_model_yaw()
	_pivot.rotation = Vector3(cam_pitch, cam_yaw, 0.0)
	_set_arm_length(delta)
	_play(force_clip if force_clip != "" else "idle")
