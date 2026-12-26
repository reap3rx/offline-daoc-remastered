extends Node
## Action Combat (owner 2026-10-26): an opt-in way to fight in melee on the server (game/../server ActionCombat.cs),
## for you only - monsters, gamebots and companions keep the classic rules, and F9 puts you back on them.
##   The mouse always looks and you face where you look (Alt held: the cursor, for the interface); A/D strafe.
##   Attack (left mouse): tap = a plain swing - nothing queues (owner 2026-11-01): it goes if it can right now (0.75 s
##     after the last for the quickest weapons, 1.75 s for the slowest), for the share of its damage the weapon has
##     recovered (full at its whole swing time). Hold past HOLD_S while the weapon glows (an anytime style ready) and
##     let go = your best anytime style, at once. With the weapon sheathed, the first tap only draws it.
##   Parry (right mouse): press = a timed parry (a block with a shield) - the window opens at the press: 0.2 s for a
##     parry, 0.15 s for a block, wider with skill (the server's numbers: "windows"). The parry / block plays at once
##     (half speed while it does); only a parry that catches a blow rings out.
##   Lock On (Mouse4): tap = lock onto your target (or what you aim at) - you and the camera keep facing it until it
##     dies or you tap again; hold and move the mouse left / right = the next target that way. The crosshair becomes
##     four triangles closing in on it: green when all your spells (and the bow, with it out) reach it, yellow when
##     some do, red when none do (melee doesn't count).
## Floating combat text: the damage you deal and take, over who took it (and what a parry / block saved).
##   Q / E / R: your best usable Position / Reactive / Chain style. A reactive answers one parry / block / dodge.
##   Dodge: double-tap a strafe / back direction (or the Dodge key) - the dodge animation and an evade window (0.1 s,
##     wider with Evade). No hop: the animation is the tell (owner 2026-10-28).
##   Every one of these is rebindable: Options > Controls > Combat ("Action: ...").
## The HUD: a crosshair; a ring closing in on it when a monster winds up a blow at you (gold = parry now); the
## charge of a held attack; the swing timer; the Position / Reactive / Chain lights; what your defense did.
## EDIT UI places its parts and switches any of them off; the camera over your shoulder is in Options > Controls (owner
## 2026-11-16: Ctrl+F9's own arranging panel retired). Kept in settings.cfg.
## The server talks to it in "#AC|..." system lines (ServerWorld takes them out of the chat).

const HOLD_S := 1.0                    # an attack held this long is an anytime style (owner 2026-10-28: 0.3 too quick, 0.6 too long; 2026-11-01: about 1 s)
const DOUBLE_TAP_MS := 260
const SOFT_RANGE_M := 12.0             # soft targeting: the monster nearest your aim within this ...
const SOFT_ANGLE := 40.0               # ... and this many degrees of it
const KEEP_ANGLE := 70.0               # your current target is kept while it stays this close to your aim
const WEAPONLESS := 19                 # cc_weapons.csv: bare hands' sounds
const SETTINGS := "user://settings.cfg"
const SECTION := "action_hud"

## The HUD's parts: [id, label, movable]
const PARTS := [["crosshair", "Crosshair", false], ["draw", "Bow draw ring", false], ["windup", "Wind-up ring on the attacker", false],
		["windup_cross", "Wind-up ring at the crosshair", false], ["charge", "Charge ring", false],
		["timer", "Swing timer", false], ["lights", "Style lights", true], ["flash", "Defense text", true],
		["marker", "Monster \"!\" marker", false], ["fct", "Floating combat text", false]]
const HIDDEN_BY_DEFAULT := ["windup_cross"]
const INTERACT_M := 6.0                # Interact's reach for what isn't right under the crosshair
## (owner 2026-12-18: his Valewalker's layout made the default)
const DEFAULT_OFFSET := {"lights": Vector2(-35, 395), "flash": Vector2(180, 64)}

## npc oid -> msec: its blow's swing was already played at the wind-up (ServerWorld skips the second one)
static var _swung_early := {}

var viewer: Node
const FLOAT_TEXT := preload("res://game/ui/float_text.gd")
const SIEGE_CONTROL := preload("res://game/combat/siege_control.gd")   # (claude 2026-12-13, siege controls)
var siege = null                      # the siege weapon you control / a deploy kit being placed (combat/siege_control.gd)
var _fct = null                       # the floating combat text's layer (ui/float_text.gd)
var on := false
var _queried := false
var _announced := false
var _atk_down := false
var _atk_at := 0
var _par_down := false
var _par_at := 0
var _taps := {}
var _dodge_ready_at := 0
var _ready := "0000"
var _ready_icons := [-1, -1, -1, -1]      # each lit kind's style icon (the server's "ready|1010|icon,..."): the hotbar
signal style_used(kind: String)          # a style button pressed and sent (the hotbar's button flares: owner 2026-12-06)
var row_shown := false                   # the hotbar's style buttons are up: the lights here stay off (owner 2026-12-06)
var _counter_cost := 0                   # a caster with a staff: the held attack is the staff counter (its power cost; 0 = none)
var _kstyle_at := -1                       # the keyboard's style button went down (ms; -1 up)
var _has_anytime := false                 # an anytime style has lit this session (a held attack is then a charge)
var _timer_until := 0
var _style_at := 0                       # when the power attack can go (the server's timer: about 1 s after the last blow)
var _timer_len := 1
var _quick_at := 0                       # when a plain swing can go again (the server's timer|full|soonest)
# Lock on (owner 2026-11-01): the target you keep facing; the button held (cycling with the mouse)
const LOCK_MAX_M := 60.0                 # it lets go past this
const LOCK_CYCLE_PX := 90.0              # mouse travel (held) to the next target
const LOCK_TAP_MS := 300
var _lock: Npc = null
var _lock_down := false
var _lock_down_at := 0
var _lock_moved := false                 # the hold cycled (so letting go doesn't unlock)
var _lock_was := false                   # locked when the press began
var _lock_acc := 0.0
var _ranges: Array = []                  # your spells' reaches (DAoC units), refreshed now and then
var _ranges_at := 0
var _windups: Array = []               # [{oid, start, end}]
var _flash_text := ""
var _flash_color := Color.WHITE
var _flash_until := 0
var _marks := {}                       # oid -> Label3D "!" over a monster winding up
var _layer: CanvasLayer
var hud: Control
var _show := {}                        # part -> shown
var _offset := {}                      # movable part -> offset from the screen centre
# archery: a shot being drawn, as the server timed it (owner 2026-11-20: charged shots - one button held through
# Quick -> Standard -> Critical -> Overdraw; the second button shoots on the move at half speed)
const SHOT_DELAY_MS := 1000            # at least this long between shots (ActionCombat.ShotDelayMs)
var _shot_ready_at := 0
var _draw_pending := ""                # a shot button pressed while recovering: drawn as soon as it may
var _drawing := false
var _draw_button := ""                 # "ac_shot" / "ac_crit_shot" (the moving shot): the one whose release looses it
var _draw_crit := false                # the critical stage is in reach (Critical Shot known)
var _draw_move := false                # a moving shot: walking at half speed, up to a standard shot
var _draw_quick := 0                   # ms to the quick point (a shot can go)
var _draw_crit_ms := 0                 # ms to the critical stage (0: none)
var _draw_over_ms := 0                 # ms to the overdraw (0: none)
var _draw_kind := "archer"             # archer / basic (no bow spec: a pulling shot) / move
var _draw_at := 0                      # when the draw began (msec)
var _draw_full := 0                    # ms to full draw (0: the server hasn't answered yet)
var _draw_grace := 1200                # held this long past full, the bow overdraws
var _draw_reach := 0                   # the bow's reach in units, before the height bonus (the server's AttackRange)
var _overdraw := false
var _editing := false
var _panel: PanelContainer
var _drag := ""
var _drag_from := Vector2.ZERO
# the reticle: what's under the crosshair becomes your target (spells, pets, ranged - not only melee)
const RETICLE_RANGE_M := 45.0
const RETICLE_DWELL_MS := 200          # a new monster under the crosshair this long takes over the target
const CRITTER_DWELL_MS := 2500         # a grey critter only after this long (owner 2026-11-20 bugs doc: "the cursor
                                       # should ignore them unless the player looks at them for more than a few seconds")
var _aim = null                        # the monster under the crosshair now (untyped: it may be gone)
var _aim_since := 0
var _aim_check_at := 0
# the over-the-shoulder camera (Arrange Combat HUD's sliders): metres right / up of the usual view
var cam_side := 0.3
var cam_up := 0.1


static func swung_early(oid: int) -> bool:
	return int(_swung_early.get(oid, 0)) > Time.get_ticks_msec()


func setup(v: Node) -> void:
	viewer = v
	_layer = CanvasLayer.new()
	_layer.layer = 5
	add_child(_layer)
	hud = Control.new()
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.draw.connect(_draw_hud)
	hud.gui_input.connect(_hud_input)
	_layer.add_child(hud)
	hud.visible = false
	# the hazard warnings and the hard-hit flash: their own layer, shown whether action combat is on or not (a cone or a
	# slam hits everyone standing in it)
	_alert_layer = CanvasLayer.new()
	_alert_layer.layer = 6
	add_child(_alert_layer)
	_alert = Control.new()
	_alert.set_anchors_preset(Control.PRESET_FULL_RECT)
	_alert.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_alert.draw.connect(_draw_alert)
	_alert_layer.add_child(_alert)
	_prefetch_area_art()
	siege = SIEGE_CONTROL.new()                          # (claude 2026-12-13, siege controls)
	siege.name = "SiegeControl"
	add_child(siege)
	siege.setup(self)
	_load_layout()
	Server.client_cfg_changed.connect(_server_cfg)
	Pad.attach(self, v)                                  # a gamepad plays action combat too (Pad)


func _exit_tree() -> void:
	if on and _player():
		ac_distance = _player().cam_distance
		_save_layout(false)
		if Server.active and _char_name() != "":
			Server.store_cfg(SECTION, _packed())
	if on and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _player() -> Player:
	return viewer.player if viewer else null


func _typing() -> bool:
	var p := _player()
	return p != null and p._ui_typing()


# ---------------------------------------------------------------- the server's lines

func on_line(text: String) -> void:
	var f := text.split("|")
	var now := Time.get_ticks_msec()
	match String(f[0]):
		"mode":
			_set_on(f.size() > 1 and f[1] == "1")
		"ready":
			if f.size() > 1:
				_ready = String(f[1])
				var ic := String(f[2]).split(",") if f.size() > 2 else PackedStringArray()
				for k in 4:
					_ready_icons[k] = int(ic[k]) if k < ic.size() else -1
				if _anytime_ready():
					_has_anytime = true
		"timer":
			if f.size() > 1:
				_timer_len = maxi(1, int(f[1]))
				_timer_until = now + _timer_len
				_quick_at = now + (int(f[2]) if f.size() > 2 else _timer_len)
				_style_at = now + (int(f[3]) if f.size() > 3 else _timer_len)
		"whiff":
			_whiff()                                         # out of reach: the blow cuts air
		"windows":                                       # windows|parry|block|dodge|cooldown (ActionCombat.SendWindows)
			if f.size() > 4:
				_win_parry = int(f[1])
				_win_block = int(f[2])
				_win_dodge = int(f[3])
				_win_cool = int(f[4])
				_counter_cost = int(f[5]) if f.size() > 5 else 0
				_can_ward = f.size() > 6 and f[6] == "1"
				if _can_ward:
					SpellFx.prefetch(WARD_ART)                  # (the shield's art loaded before it is first raised)
		"windup":                                        # windup|oid|ms|kind (MonsterMoves.Code): n plain, s style, p positional, h heavy, c cone
			if f.size() > 2:
				_windup(int(f[1]), int(f[2]), String(f[3]) if f.size() > 3 else "n")
		"ground":                                        # ground|oid|radius|ms: a slam's circle filling up (MonsterMoves)
			if f.size() > 3:
				_ground(int(f[1]), int(f[2]), int(f[3]))
		"cone":                                          # cone|oid|radius|arc|ms|heading: a sweep in front of it (MonsterMoves.Cone)
			if f.size() > 5:
				_cone(int(f[1]), int(f[2]), int(f[3]), int(f[4]), int(f[5]))
		"struck":                                        # struck|kind|amount|oid: a monster's special landed on you (MonsterMoves.Struck)
			if f.size() > 2:
				_struck(String(f[1]), int(f[2]), int(f[3]) if f.size() > 3 else 0)
		"sweep":                                         # sweep|reach|arc: your cleave (StyleRework) - its arc flashes
			if f.size() > 2:
				_sweep(int(f[1]), int(f[2]))
		"cancel":                                        # cancel|oid: its wind-up / slam is off
			if f.size() > 1:
				_cancel_windups(int(f[1]))
		"guard":                                         # guard|oid|parry/block/evade|ms: it raised its guard (MonsterMoves.TryGuard)
			if f.size() > 3:
				_guard(int(f[1]), String(f[2]), int(f[3]))
		"guardend":                                      # guardend|oid: its guard is down (beaten, or it answered)
			if f.size() > 1:
				_guards.erase(int(f[1]))
		"ward":                                          # ward|on|share or ward|off|why (ManaShield.cs)
			if f.size() > 1:
				_ward_state(String(f[1]) == "on", String(f[2]) if f.size() > 2 else "")
		"def":
			if f.size() > 2 and String(f[1]) == "ward":
				_warded(int(f[2]), int(f[3]) if f.size() > 3 else 0, f.size() > 4 and f[4] == "1")
			elif f.size() > 2:
				_defended(String(f[1]), int(f[2]), int(f[3]) if f.size() > 3 else 0, f.size() > 4 and f[4] == "auto")
		"riposte":                                       # riposte|oid|damage: a parry struck back (ActionCombat.Riposte)
			if f.size() > 2:
				_float_text(int(f[1]), "RIPOSTE", Color(1.0, 0.85, 0.35), 34, 0.6)
		"fct":                                           # damage: fct|oid (0 = you)|amount|critical|out / pet / in
			if f.size() > 4:
				_damage_text(int(f[1]), int(f[2]), f[3] == "1", String(f[4]))
		"draw":                                          # draw|full|grace|crit, or draw|0: refused / cancelled
			if f.size() > 1 and f[1] != "0":
				_draw_full = int(f[1])
				_draw_grace = int(f[2]) if f.size() > 2 else 1200
				_draw_crit = f.size() > 3 and f[3] == "1"
				_draw_reach = int(f[4]) if f.size() > 4 else 0
				_draw_quick = int(f[5]) if f.size() > 5 else _draw_full
				_draw_crit_ms = int(f[6]) if f.size() > 6 else 0
				_draw_over_ms = int(f[7]) if f.size() > 7 else _draw_full + _draw_grace
				_draw_kind = String(f[8]) if f.size() > 8 else "archer"
				if _player() and _player().has_method("bow_retime"):
					# the string comes back as the shot becomes ready (Quickness, Dexterity, the bow: the server's times)
					_player().bow_retime(_draw_quick / 1000.0, (Time.get_ticks_msec() - _draw_at) / 1000.0)
			elif _drawing:
				_end_draw(false)
			elif _player():
				_player().bow_release(false)              # (refused as it was loosed: the aim lowered)
		"overdraw":
			_overdraw = true
		"shot":                                          # shot|quick / full / critical / overdrawn|critical
			if f.size() > 2:
				if f[1] == "overdrawn":
					_flash("OVERDRAWN!", Color(1.0, 0.4, 0.3))
				elif f[2] == "1":
					_flash("CRITICAL SHOT!", Color(1.0, 0.85, 0.3))
				elif f[1] == "full":
					_flash("FULL DRAW", Color(0.85, 0.95, 1.0))
		"poisons":                                       # poisons|set|model~count~name x4 (PoisonBag.SendState)
			var slots := []
			for i in range(2, f.size()):
				var p3 := String(f[i]).split("~")
				slots.append({"model": int(p3[0]), "count": int(p3[1]) if p3.size() > 1 else 0,
						"name": String(p3[2]) if p3.size() > 2 else ""})
			Server.poison_bag = {"set": int(f[1]) if f.size() > 1 else 0, "slots": slots}
			var ui = viewer.get("ui") if viewer else null
			if ui and ui.windows.has("poisons"):
				ui.windows["poisons"].refresh()
		"styles":                                        # styles|slot|picked|id~name... / styles|end (the styles window)
			if f.size() > 1 and f[1] != "end":
				var opts := []
				for i in range(3, f.size()):
					var kv := String(f[i]).split("~")
					opts.append({"id": int(kv[0]), "name": String(kv[1]) if kv.size() > 1 else ""})
				Server.ac_styles[String(f[1])] = {"picked": int(f[2]) if f.size() > 2 else 0, "options": opts}
			var ui2 = viewer.get("ui") if viewer else null
			if ui2 and ui2.windows.has("ac_styles"):
				ui2.windows["ac_styles"].refresh()
		"fumble":
			_flash("STUMBLE", Color(1.0, 0.35, 0.3))
			var p := _player()
			if p:
				p.cam_kick = -0.05


func _set_on(v: bool) -> void:
	var was := on
	on = v
	var p := _player()
	if p:
		p.action_mode = on
		if not on:
			p.action_cursor = false
	_atk_down = false
	_par_down = false
	if p and was != on:                                    # the action camera keeps its own distance
		if on:
			_classic_distance = p.cam_distance
			if ac_distance > 0.0:
				p.cam_distance = ac_distance
		else:
			ac_distance = p.cam_distance
			_save_layout()
			if _classic_distance > 0.0:
				p.cam_distance = _classic_distance
	if not on:
		_set_editing(false)
	hud.visible = on
	if not on and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _announced and was != on and viewer and viewer.ui:
		viewer.ui.center_message("Action Combat ON" if on else "Action Combat OFF", true)
	_announced = true


func _windup(oid: int, ms: int, kind := "n") -> void:
	var now := Time.get_ticks_msec()
	_windups.append({"oid": oid, "start": now, "end": now + ms, "kind": kind})
	_swung_early[oid] = now + ms + 400
	if viewer and viewer.has_method("note_combat"):
		viewer.note_combat()
	var n := _view(oid)
	if n == null:
		return
	# the blow is drawn so it lands as the server lands it: the swing starts a little into the wind-up
	get_tree().create_timer(maxf(0.0, (ms - 450) / 1000.0)).timeout.connect(func():
		if is_instance_valid(n) and n.is_alive():
			n.play_attack())
	if not bool(_show.get("marker", true)) or GameUI.interface_hidden:
		return
	var mark = _marks.get(oid)
	if not is_instance_valid(mark):
		mark = Label3D.new()
		mark.text = "!"
		mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		mark.no_depth_test = true
		mark.font_size = 96
		mark.outline_size = 18
		mark.pixel_size = 0.006
		mark.modulate = Color(1.0, 0.25, 0.15)
		n.add_child(mark)
		_marks[oid] = mark
	mark.text = "!"
	mark.modulate = KIND_COLOR.get(kind, Color(1.0, 0.25, 0.15))
	mark.position = Vector3(0, n.height + 0.5, 0)
	mark.set_meta("until", now + ms + 150)
	mark.visible = true


## The server's parry rhythm (ActionCombat.PressParry): a press, its window, then half a second before the next
## (owner 2026-10-27: no spamming it) - unless it caught a blow. Pressed early, nothing happens at all. The windows
## grow with Parry / Shields / Evade and their realm abilities (owner 2026-10-28); the server sends them.
var _win_parry := 200
var _win_block := 150
var _win_dodge := 100
var _win_cool := 500
var _can_ward := false                   # no parry / block / evade at all: right click is the Mana Shield (ManaShield.cs)
var _warding := false
var _bubble: Node3D                      # the Mana Shield's art on you (_show_bubble)
var _parry_ready_at := 0
var _last_parry_only := false                     # the last press was Parry Only (a shield's parry, the weapon's move)


func _parry_ok(now: int, parry_only := false) -> bool:
	if now < _parry_ready_at:
		return false
	if _press_window(parry_only) <= 0:                 # (never learned: casters - the server's window is 0)
		_flash("YOU CAN'T PARRY", Color(0.8, 0.8, 0.8))
		_parry_ready_at = now + 800
		return false
	_parry_ready_at = now + _press_window(parry_only) + _win_cool
	return true


## The window a parry / block press opens now (ms).
func _press_window(parry_only := false) -> int:
	if _can_ward:
		return 250                                     # (the Perfect Ward's window: ManaShield.PerfectMs)
	return _win_block if _blocks() and not parry_only else _win_parry


## A shield carried and the skill to use it (the server's block window is 0 without Shields).
func _blocks() -> bool:
	return _has_shield() and _win_block > 0


## auto: a blow a chain turned aside (another monster's, in the moments after a timed dodge / parry / block - owner
## 2026-11-09): the move plays again unless a blow of yours is in the way, and the text says so.
## Raise / lower the Mana Shield (held): the server answers ward|on / ward|off.
func _ward(down: bool) -> void:
	if down == _warding:
		return
	_warding = down
	var p := _player()
	if p:
		p.warding = down
	_show_bubble(down)
	Server.command("/ac ward on" if down else "/ac ward off")


func _ward_state(on: bool, why: String) -> void:
	_warding = on
	var p := _player()
	if p:
		p.warding = on
	_show_bubble(on)
	if not on and why == "empty":
		_flash("OUT OF POWER", Color(0.55, 0.7, 1.0))


## The shield itself (owner 2026-11-19: "use art from the game (like one of the mana AF buffs) ... have the art hold as
## well, if possible. Phases out when dropped rather than instantly disappearing"): Lesser Powerward's shimmer
## (ClientEffect 4301, hib_mshield1_hit) on you, its timeline held at its fullest while the shield is up; dropped, it
## plays on to its own end - the client's fade - and goes. The staff held out: Player.ward_pose.
const WARD_ART := 4301
const WARD_ART_HOLD := 0.35                 # (of the effect's length: the shimmer at its fullest)
const WARD_FADE_S := 0.7                    # let go: the effect's last this-many seconds play (its fade)


func _show_bubble(on: bool) -> void:
	var p := _player()
	if p == null:
		return
	p.ward_pose(on)
	var fx_id := int(SpellFx.effect(WARD_ART).get("target", 0))
	var secs := float((SpellFx.data().get("fx", {}) as Dictionary).get(str(fx_id), {}).get("duration_s", 3.0))
	if on:
		if is_instance_valid(_bubble):
			return
		_bubble = SpellFx.play(fx_id, p, 1.8, true) if fx_id > 0 else null
		var n := _ward_nif(_bubble)
		if n:
			n.hold_at = maxf(0.3, secs * WARD_ART_HOLD)
		elif is_instance_valid(_bubble) and _bubble.name == "FxPending":
			pass                                           # (still loading: SpellFx fills it, unheld)
		return
	if not is_instance_valid(_bubble):
		_bubble = null
		return
	var was := _bubble
	_bubble = null
	var n := _ward_nif(was)
	var left := 0.4
	if n:
		# (owner 2026-11-19: "could phase out slightly quicker, like a fade"): on from its last WARD_FADE_S - the
		# effect's own fade - shrinking a little as it goes
		var from := maxf(maxf(n.hold_at, 0.0), secs - WARD_FADE_S)
		n.hold_at = -1.0
		n.seek(from)
		left = maxf(0.2, secs - from)
		var k := was.scale
		create_tween().tween_property(was, "scale", k * 0.85, left)
	get_tree().create_timer(left).timeout.connect(func(): SpellFx.release(was))


func _ward_nif(node: Node) -> NifScene:
	if not is_instance_valid(node):
		return null
	if node is NifScene:
		return node
	for c in node.find_children("*", "NifScene", true, false):
		return c as NifScene
	return null


## A blow the shield took: what reached your health, what your power paid - a Perfect Ward flashes.
func _warded(taken: int, power: int, perfect: bool) -> void:
	var blue := Color(0.55, 0.75, 1.0)
	if perfect:
		_float_text(0, "PERFECT WARD  -%d POWER" % power, Color(0.75, 0.9, 1.0), 46, 0.5)
	else:
		_float_text(0, "WARD  -%d POWER" % power, blue, 34, 0.5)
	if is_instance_valid(_bubble):
		var t := create_tween()
		var k := _bubble.scale
		_bubble.scale = k * 1.12
		t.tween_property(_bubble, "scale", k, 0.25)
	var now := Time.get_ticks_msec()
	_windups = _windups.filter(func(w): return int(w.end) > now + 120)


func _defended(kind: String, dmg: int, saved: int, auto := false) -> void:
	var gold := Color(1.0, 0.85, 0.35)
	var blue := Color(0.55, 0.8, 1.0)
	if auto:
		var p := _player()
		if p and kind in ["parry", "block", "dodge"]:
			var clip_kind := "evade" if kind == "dodge" else kind
			if clip_kind == "parry" and _has_shield() and not _last_parry_only:
				clip_kind = "block"                            # (a shield's parry: the shield comes up, as the press)
			p.action_defend_auto(clip_kind)
		match kind:
			"parry":
				_float_text(0, "RIPOSTE  %d saved" % saved if saved > 0 else "RIPOSTE", gold, 40, 0.5)
			"block":
				_float_text(0, "SHIELD  %d saved" % saved if saved > 0 else "SHIELD", blue, 40, 0.5)
			"dodge":
				_float_text(0, "SLIPPED", Color(0.55, 1.0, 0.6), 40, 0.5)
		var t := Time.get_ticks_msec()
		_windups = _windups.filter(func(w): return int(w.end) > t + 120)   # that blow is answered
		return
	if kind in ["parry", "block"]:
		_parry_ready_at = 0                                # (a caught blow: the next press is free to come at once)
	elif kind == "dodge":
		_dodge_ready_at = 0
	match kind:
		"miss":                                            # in combat, a press that caught nothing: its endurance
			_float_text(0, "MISSED  -%d END" % dmg, Color(0.75, 0.75, 0.75), 32, 0.5)
			return
		"parry":
			_float_text(0, "PARRIED  %d saved" % saved if saved > 0 else "PARRIED", gold, 46, 0.5)
		"block":
			_float_text(0, "BLOCKED  %d saved" % saved if saved > 0 else "BLOCKED", blue, 46, 0.5)
		"dodge":
			_float_text(0, "DODGED", Color(0.55, 1.0, 0.6), 46, 0.5)
		"tired":
			_flash("TOO TIRED", Color(1.0, 0.4, 0.3))
	var now := Time.get_ticks_msec()
	_windups = _windups.filter(func(w): return int(w.end) > now + 120)   # that blow is answered


## The wind-ups' colours (owner 2026-11-19, monster combat v2): plain red; a style gold (an ornate ring); a positional
## style magenta; a beast's heavy blow a deep ember (a thick, weighted ring); a cone orange (and its wedge on the ground).
const KIND_COLOR := {"n": Color(1.0, 0.25, 0.15), "s": Color(1.0, 0.7, 0.2), "p": Color(1.0, 0.35, 0.85),
		"h": Color(0.9, 0.4, 0.1), "c": Color(1.0, 0.55, 0.15)}
const GUARD_COLOR := Color(0.55, 0.82, 1.0)
var _grounds: Array = []                 # [{oid, node, start, end}] slams' circles and cones' wedges
var _guards := {}                        # oid -> {kind, until, next}: monsters holding their guard up


# ---------------------------------------------------------------- a monster's cone and slam: on the ground, on screen
## (owner 2026-11-22: "The cone attacks come out a bit too fast to sidestep, and their art gets hidden in the ground. I'd
## prefer that we use some sort of in-game effect to show where the area is going to come out if we can, maybe paired
## with a different looking UI element.") The marking is a decal: it lies on the slope, the rocks and the floor, where
## the old flat plate sank into a hillside. Its striped outline from the start, a brighter fill growing out from the
## monster as it winds up - when the fill reaches the edge it lands - then a flash (and for a slam a shock ring and
## dust) as it comes out. Standing in one puts a hazard sign at the top of the screen with the time left and an arrow
## the quickest way out, and the screen's edge glows (_draw_alert). A rumble under a slam, a beast's cry before a sweep.
const AREA_COLOR := {"c": Color(1.0, 0.5, 0.1), "g": Color(1.0, 0.18, 0.08)}
const AREA_REACH := 40                   # units past the radius the server still catches (MonsterMoves.Area)
const DECAL_DEPTH := 7.0                 # metres the marking reaches up and down the ground from the monster's feet
const CONE_ARC := 100                    # MonsterMoves.ConeArc (its art is made ahead)
static var _area_tex := {}               # "disc" / "disc_fill" / "wedge<arc>" / "wedge<arc>_fill" / "shock" -> Texture2D
static var _glow_tex: Texture2D
var _alert_layer: CanvasLayer
var _alert: Control
var _alert_drawn := false
var _struck_kind := ""
var _struck_at := -100000


## A slam's circle around the monster (MonsterMoves.Slam): get out of it.
func _ground(oid: int, radius: int, ms: int) -> void:
	_area(oid, "g", radius, 360, ms, 0.0)


## A cone in front of the monster, as it faced when it wound up (MonsterMoves.Cone): strafe out of it, or a timed dodge.
## Small on purpose (owner 2026-11-19: "small frontal cones make melee players strafe").
func _cone(oid: int, radius: int, arc: int, ms: int, heading: int) -> void:
	_area(oid, "c", radius, arc, ms, Server.yaw_of(heading))


func _area(oid: int, kind: String, radius: int, arc: int, ms: int, yaw: float) -> void:
	var n := _view(oid)
	if n == null:
		return
	var now := Time.get_ticks_msec()
	var r := (radius + AREA_REACH) * 0.025
	var col: Color = AREA_COLOR.get(kind, AREA_COLOR.c)
	var shape := "disc" if kind == "g" else "wedge%d" % arc
	var root := Node3D.new()
	var outline := _area_decal(_area_texture(shape, arc), r, col, 0.85, 1.6)
	outline.name = "Outline"
	root.add_child(outline)
	var fill := _area_decal(_area_texture(shape + "_fill", arc), r, col, 0.35, 2.4)
	fill.name = "Fill"
	fill.scale = Vector3(0.02, 1, 0.02)
	root.add_child(fill)
	get_tree().current_scene.add_child(root)
	root.global_position = n.global_position
	root.rotation.y = yaw
	_grounds.append({"oid": oid, "node": root, "start": now, "end": now + ms, "kind": kind, "r": r, "yaw": yaw,
			"half": deg_to_rad(arc) * 0.5, "landed": false})
	var snd := _sounds_at(n)
	if snd:
		if kind == "g":
			snd.play_structure("s_earth_rumble0%d" % (1 + randi() % 6))
		else:
			snd.event("attack")
	if viewer and viewer.has_method("note_combat"):
		viewer.note_combat()


func _area_decal(tex: Texture2D, r: float, col: Color, mix: float, energy: float) -> Decal:
	var d := Decal.new()
	d.size = Vector3(r * 2.0 / 0.96, DECAL_DEPTH, r * 2.0 / 0.96)   # (the art's edge at 0.96 of the box)
	d.texture_albedo = tex
	d.texture_emission = tex
	d.albedo_mix = mix
	d.modulate = col
	d.emission_energy = energy
	d.normal_fade = 0.45                               # (the ground and its slopes, not the sides of characters)
	d.upper_fade = 0.15
	d.lower_fade = 0.15
	d.cull_mask = 1
	return d


## The cone's or slam's last moment: it comes out where it was marked.
func _area_lands(g: Dictionary, n: Npc) -> void:
	var node: Node3D = g.node
	var kind := String(g.kind)
	var col: Color = AREA_COLOR.get(kind, AREA_COLOR.c)
	var fill := node.get_node_or_null("Fill") as Decal
	var outline := node.get_node_or_null("Outline") as Decal
	var tw := node.create_tween().set_parallel(true)
	for d in [fill, outline]:
		if d:
			(d as Decal).scale = Vector3.ONE
			(d as Decal).emission_energy = 6.0
			tw.tween_property(d, "emission_energy", 0.0, 0.5).set_ease(Tween.EASE_OUT)
			tw.tween_property(d, "modulate:a", 0.0, 0.5)
	if kind == "g":
		var shock := _area_decal(_area_texture("shock", 360), float(g.r), Color(1.0, 0.75, 0.45), 0.0, 7.0)
		node.add_child(shock)
		shock.scale = Vector3(0.25, 1, 0.25)
		tw.tween_property(shock, "scale", Vector3(1.15, 1, 1.15), 0.35).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		tw.tween_property(shock, "emission_energy", 0.0, 0.55)
		_burst(node.global_position + Vector3(0, 0.2, 0), Color(0.75, 0.6, 0.45), 1.0, float(g.r) * 0.85)
	else:
		_burst(node.global_position + Vector3(sin(float(g.yaw)), 0, cos(float(g.yaw))) * float(g.r) * 0.5 + Vector3(0, 0.4, 0), col, 0.6)
	var snd := _sounds_at(n)
	if snd:
		snd.play_structure("spell_earthhit" if kind == "g" else "s_shield_impactmedium0%d" % (1 + randi() % 4))
	var p := _player()
	if p and kind == "g" and p.global_position.distance_to(node.global_position) < float(g.r) * 2.5:
		p.cam_shake = maxf(p.cam_shake, 0.008)            # (the ground shakes under you, hit or not)


func _sounds_at(n: Npc) -> CharacterSounds:
	if n and is_instance_valid(n) and n.sounds:
		return n.sounds
	var p := _player()
	return p.sounds if p else null


## Standing where it will land (as the server works it out: the slam's circle, the cone's arc from where the monster
## stands - a little slack, better warned than not).
func _inside(p: Node3D, g: Dictionary) -> bool:
	var node: Node3D = g.node
	if not is_instance_valid(node) or bool(g.landed):
		return false
	var d := p.global_position - node.global_position
	var d2 := Vector2(d.x, d.z)
	if d2.length() > float(g.r) + 0.4:
		return false
	if String(g.kind) == "g" or d2.length() < 0.5:
		return true
	var f := Vector2(sin(float(g.yaw)), cos(float(g.yaw)))
	return absf(f.angle_to(d2)) <= float(g.half) + 0.06


## The quickest way out, on screen (up: the way the camera looks): a slam's straight out from the monster, a cone's to
## the side you are already on.
func _way_out(p: Player, g: Dictionary) -> Vector2:
	var node: Node3D = g.node
	var d := p.global_position - node.global_position
	var d2 := Vector2(d.x, d.z)
	var w := Vector2.ZERO
	if String(g.kind) == "g":
		w = d2.normalized() if d2.length() > 0.2 else Vector2.ZERO
	else:
		var yaw := float(g.yaw)
		var side := Vector2(cos(yaw), -sin(yaw))          # (square to the way it faces)
		w = side if d2.dot(side) >= 0.0 else -side
	if w == Vector2.ZERO or p.camera == null:
		return Vector2.ZERO
	var f3 := -p.camera.global_basis.z
	var r3 := p.camera.global_basis.x
	var fwd := Vector2(f3.x, f3.z).normalized()
	var right := Vector2(r3.x, r3.z).normalized()
	return Vector2(w.dot(right), -w.dot(fwd))


## A monster's special landed on you (MonsterMoves.Struck; owner 2026-11-22: "make sure any new attacks like that have a
## powerful seeming in-game effect and/or sound so you know you got hit with something hard"): the view shakes and
## snaps back, the screen's edge flashes red, a burst where it hit, a hard thud and your cry - by how hard it was.
## [strength, word on screen, colour] by MonsterMoves.Code.
const STRUCK := {"s": [0.35, "", Color(1.0, 0.75, 0.3)], "p": [0.55, "FLANKED!", Color(1.0, 0.4, 0.85)],
		"h": [0.8, "HEAVY BLOW!", Color(1.0, 0.45, 0.15)], "c": [0.85, "SWEPT!", Color(1.0, 0.5, 0.1)],
		"g": [1.0, "SLAMMED!", Color(1.0, 0.2, 0.08)]}


func _struck(kind: String, _amount: int, _oid: int) -> void:
	if not STRUCK.has(kind):
		return
	var spec: Array = STRUCK[kind]
	var k := float(spec[0])
	_struck_kind = kind
	_struck_at = Time.get_ticks_msec()
	var p := _player()
	if p == null:
		return
	p.cam_shake = maxf(p.cam_shake, 0.006 + 0.022 * k)
	p.cam_kick = 0.02 + 0.035 * k                        # (the head snaps back)
	if p.sounds:
		p.sounds.event("pain_heavy" if k >= 0.75 else "pain_medium")
		p.sounds.play_structure("spell_earthhit" if kind == "g" else "s_shield_impactmedium0%d" % (1 + randi() % 4))
	var col: Color = spec[2]
	_burst(p.global_position + Vector3(0, 1.2, 0), col, k)
	_impact_flash(p, col, k)


## A burst of sparks (or, with a ring, dust thrown up around it) that falls away.
func _burst(at: Vector3, col: Color, k: float, ring := 0.0) -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var parts := GPUParticles3D.new()
	parts.amount = int(16 + (40 if ring > 0.0 else 26) * k)
	parts.one_shot = true
	parts.explosiveness = 0.92
	parts.lifetime = 0.8
	parts.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	if ring > 0.0:
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		pm.emission_ring_axis = Vector3.UP
		pm.emission_ring_radius = ring
		pm.emission_ring_inner_radius = ring * 0.25
		pm.emission_ring_height = 0.1
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 55.0 if ring > 0.0 else 80.0
	pm.initial_velocity_min = 1.5 + 2.0 * k
	pm.initial_velocity_max = 3.5 + 4.0 * k
	pm.gravity = Vector3(0, -7.0, 0)
	pm.damping_min = 1.0
	pm.damping_max = 2.5
	pm.scale_min = 0.6
	pm.scale_max = 1.5
	var gr := Gradient.new()
	gr.set_color(0, Color(minf(col.r * 1.5, 1.5), minf(col.g * 1.5, 1.5), minf(col.b * 1.5, 1.5), 1.0))
	gr.set_color(1, Color(col.r, col.g, col.b, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = gr
	pm.color_ramp = gt
	parts.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.14, 0.14) * ((2.2 if ring > 0.0 else 0.8) + k)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if ring <= 0.0 else BaseMaterial3D.BLEND_MODE_MIX
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _glow_texture()
	q.material = mat
	parts.draw_pass_1 = q
	parts.visibility_aabb = AABB(Vector3(-14, -4, -14), Vector3(28, 12, 28))
	scene.add_child(parts)
	parts.global_position = at
	parts.emitting = true
	get_tree().create_timer(parts.lifetime + 0.6).timeout.connect(parts.queue_free)


## The blow's flash on you: a burst of light at your chest that swells and fades in a third of a second.
func _impact_flash(p: Node3D, col: Color, k: float) -> void:
	var mi := MeshInstance3D.new()
	var m := QuadMesh.new()
	m.size = Vector2(1.4, 1.4) * (0.6 + k)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_texture = _glow_texture()
	mat.albedo_color = Color(col.r, col.g, col.b, 0.95)
	m.material = mat
	mi.mesh = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.add_child(mi)
	mi.position = Vector3(0, 1.2, 0)
	mi.scale = Vector3.ONE * 0.35
	var tw := mi.create_tween().set_parallel(true)
	tw.tween_property(mi, "scale", Vector3.ONE, 0.16).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.32)
	tw.chain().tween_callback(mi.queue_free)


static func _glow_texture() -> Texture2D:
	if _glow_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 64
		t.height = 64
		_glow_tex = t
	return _glow_tex


## The markings' art, drawn once: made on a worker as the world comes in so the first cone doesn't hitch.
func _prefetch_area_art() -> void:
	if _area_tex.has("shock"):
		return
	WorkerThreadPool.add_task(func():
		var imgs := {}
		for key in ["disc", "disc_fill", "wedge%d" % CONE_ARC, "wedge%d_fill" % CONE_ARC, "shock"]:
			imgs[key] = _area_image(key, CONE_ARC)
		_area_images_in.call_deferred(imgs), false, "area art")


func _area_images_in(imgs: Dictionary) -> void:
	for key in imgs:
		if not _area_tex.has(key):
			_area_tex[key] = ImageTexture.create_from_image(imgs[key])


static func _area_texture(key: String, arc: int) -> Texture2D:
	if not _area_tex.has(key):
		_area_tex[key] = ImageTexture.create_from_image(_area_image(key, arc))
	return _area_tex[key]


## The art (white; the decal's colour tints it): its apex / centre in the middle, a cone pointing down the image (+Z,
## turned by the monster's facing). Outline: a bright rim and faint hazard stripes inside; fill: solid with a bright
## leading edge (it grows out as it winds up); shock: a ring.
static func _area_image(key: String, arc: int) -> Image:
	var size := 160
	var half := deg_to_rad(arc) * 0.5
	var fill := key.ends_with("_fill")
	var disc := key.begins_with("disc")
	var shock := key == "shock"
	var ring := key == "ring"
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var u := (x + 0.5) / size * 2.0 - 1.0
			var v := (y + 0.5) / size * 2.0 - 1.0
			var d := sqrt(u * u + v * v) / 0.96            # 1: the reach
			var edge := 1.0 - d                            # how far in from the edge (in reaches)
			if not disc and not shock and not ring:
				var ang := absf(atan2(u, v))                 # from the way it faces
				edge = minf(edge, d * sin(half - ang)) if ang < half else -1.0
			var a := 0.0
			if ring:                                      # (a Geisbound's ford: a thin edge, faint within)
				a = exp(-pow((d - 0.965) / 0.018, 2.0)) + 0.07 * smoothstep(0.75, 0.97, d) * (1.0 if d < 0.97 else 0.0)
			elif shock:
				a = exp(-pow((d - 0.9) / 0.07, 2.0))
			elif fill:
				a = 0.5 * smoothstep(-0.01, 0.03, edge) + 0.5 * exp(-pow((edge - 0.02) / 0.03, 2.0))
			else:
				var rim := exp(-pow((edge - 0.015) / 0.025, 2.0))
				var stripe := 0.1 if fposmod((u + v) * 7.0, 1.0) < 0.5 else 0.0
				a = maxf(rim, (0.2 + stripe) * smoothstep(-0.01, 0.02, edge))
			a = clampf(a, 0.0, 1.0)
			img.set_pixel(x, y, Color(a, a, a, a))
	img.generate_mipmaps()
	return img


func _step_alert() -> void:
	if _alert == null:
		return
	var busy := not _grounds.is_empty() or Time.get_ticks_msec() - _struck_at < 1000
	if busy or _alert_drawn:
		_alert.queue_redraw()
	_alert_drawn = busy


## The hazard sign (standing in a cone or a slam about to land) and the hard-hit flash: their own layer, apart from the
## action HUD's rings and marks so they read as something else - get out, or you were hit hard.
func _draw_alert() -> void:
	if GameUI.interface_hidden:
		return
	var p := _player()
	if p == null:
		return
	var now := Time.get_ticks_msec()
	var size := _alert.size
	var font := ThemeDB.fallback_font
	# hit hard: the screen's edge flashes red, and the bigger ones say what hit you
	var since := now - _struck_at
	if STRUCK.has(_struck_kind) and since < 900:
		var spec: Array = STRUCK[_struck_kind]
		var k := float(spec[0])
		if since < 650:
			_edge_glow(size, Color(0.9, 0.06, 0.03, (1.0 - since / 650.0) * (0.35 + 0.5 * k)), 30.0 + 40.0 * k)
		_draw_struck_word(String(spec[1]), spec[2], since, size, font)
	# standing where one will land: the soonest
	var danger: Dictionary = {}
	for g in _grounds:
		if _inside(p, g) and (danger.is_empty() or int(g.end) < int(danger.end)):
			danger = g
	if danger.is_empty():
		return
	var kind := String(danger.kind)
	var col: Color = AREA_COLOR.get(kind, AREA_COLOR.c)
	var total := maxf(1.0, float(int(danger.end) - int(danger.start)))
	var t := clampf(float(now - int(danger.start)) / total, 0.0, 1.0)
	var pulse := 0.5 + 0.5 * sin(now * (0.012 + 0.025 * t))
	_edge_glow(size, Color(col.r, col.g * 0.7, col.b * 0.4, 0.22 + 0.3 * pulse), 40.0)
	_draw_hazard(Vector2(size.x * 0.5, size.y * 0.24), kind, t, pulse, _way_out(p, danger), font)


## What hit you, big and brief in the middle of the screen (it swells in, then fades).
func _draw_struck_word(word: String, color: Color, since: int, size: Vector2, font: Font) -> void:
	if word == "":
		return
	var a := clampf(1.0 - (since - 450) / 450.0, 0.0, 1.0)
	var fs := int(lerpf(56.0, 40.0, clampf(since / 160.0, 0.0, 1.0)))
	var col := color
	col.a = a
	var at := Vector2(0, size.y * 0.42)
	_alert.draw_string_outline(font, at, word, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, 8, Color(0, 0, 0, 0.8 * a))
	_alert.draw_string(font, at, word, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, col)


## The hazard sign: a warning triangle, what's coming, the time left running out under it, and an arrow the way out.
func _draw_hazard(at: Vector2, kind: String, t: float, pulse: float, out: Vector2, font: Font) -> void:
	var col: Color = AREA_COLOR.get(kind, AREA_COLOR.c)
	var tri := PackedVector2Array([at + Vector2(0, -36), at + Vector2(40, 32), at + Vector2(-40, 32)])
	_alert.draw_colored_polygon(tri, Color(0.08, 0.03, 0.02, 0.88))
	_alert.draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), col.lerp(Color.WHITE, 0.45 * pulse), 4.0, true)
	_alert.draw_string(font, at + Vector2(-30, 26), "!", HORIZONTAL_ALIGNMENT_CENTER, 60, 44, col.lerp(Color.WHITE, 0.5 * pulse))
	var label := "GROUND SLAM - GET CLEAR!" if kind == "g" else "SWEEP - STEP TO THE SIDE!"
	var lp := Vector2(at.x - 260, at.y + 64)
	_alert.draw_string_outline(font, lp, label, HORIZONTAL_ALIGNMENT_CENTER, 520, 22, 6, Color(0, 0, 0, 0.85))
	_alert.draw_string(font, lp, label, HORIZONTAL_ALIGNMENT_CENTER, 520, 22, col.lerp(Color.WHITE, 0.25))
	var bar := Rect2(at.x - 100, at.y + 74, 200, 7)                # the time left, running out
	_alert.draw_rect(bar, Color(0, 0, 0, 0.65))
	_alert.draw_rect(Rect2(bar.position, Vector2(bar.size.x * (1.0 - t), bar.size.y)), col)
	if out.length() > 0.01:
		var dir := out.normalized()
		var tip := at + dir * 104.0
		var tail := at + dir * 58.0
		var side := Vector2(-dir.y, dir.x)
		var ac := col.lerp(Color.WHITE, 0.35 + 0.3 * pulse)
		_alert.draw_line(tail, tip - dir * 10.0, Color(0, 0, 0, 0.7), 10.0, true)
		_alert.draw_line(tail, tip - dir * 10.0, ac, 6.0, true)
		_alert.draw_colored_polygon(PackedVector2Array([tip + dir * 4.0, tip - dir * 18.0 + side * 15.0, tip - dir * 18.0 - side * 15.0]), ac)


## A glow along the screen's edges, fading inward.
func _edge_glow(size: Vector2, col: Color, width: float) -> void:
	var steps := 8
	var w := width / steps
	for i in steps:
		var f := float(i) / steps
		var c := col
		c.a = col.a * (1.0 - f) * (1.0 - f)
		var inset := f * width + w * 0.5
		_alert.draw_rect(Rect2(Vector2(inset, inset), size - Vector2(inset, inset) * 2.0), c, false, w)


## Your cleave (a sweep style - StyleRework.Cleave): a bright arc of the weapon's reach flashes out in front of you and
## fades (owner 2026-11-19: "consider gameplay, spell effects, sound effects").
func _sweep(reach: int, arc: int) -> void:
	var p := _player()
	if p == null:
		return
	var r := reach * 0.025
	var yaw: float = p.facing()                       # (forward: -Z turned by it)
	var half := deg_to_rad(arc) * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := 18
	for i in steps:
		var a0 := yaw - half + 2.0 * half * i / steps
		var a1 := yaw - half + 2.0 * half * (i + 1) / steps
		for v in [Vector3(-sin(a0), 0, -cos(a0)) * r * 0.45, Vector3(-sin(a0), 0, -cos(a0)) * r, Vector3(-sin(a1), 0, -cos(a1)) * r,
				Vector3(-sin(a0), 0, -cos(a0)) * r * 0.45, Vector3(-sin(a1), 0, -cos(a1)) * r, Vector3(-sin(a1), 0, -cos(a1)) * r * 0.45]:
			st.add_vertex(v + Vector3(0, 0.9, 0))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(1.0, 0.92, 0.7, 0.55)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_tree().current_scene.add_child(mi)
	mi.global_position = p.global_position
	mi.scale = Vector3(0.7, 1, 0.7)
	var t := create_tween().set_parallel(true)
	t.tween_property(mi, "scale", Vector3(1.1, 1, 1.1), 0.28).set_ease(Tween.EASE_OUT)
	t.tween_property(mat, "albedo_color:a", 0.0, 0.32)
	t.chain().tween_callback(mi.queue_free)


## A monster raised its guard (MonsterMoves.TryGuard): it shows it - its parry / block / evade stance, again and again
## while it lasts - and attacking into it is mostly turned aside and answered. Wait it out, or go round it.
func _guard(oid: int, kind: String, ms: int) -> void:
	var now := Time.get_ticks_msec()
	_guards[oid] = {"kind": kind, "until": now + ms, "next": 0}
	if viewer and viewer.has_method("note_combat"):
		viewer.note_combat()


func _step_guards() -> void:
	if _guards.is_empty():
		return
	var now := Time.get_ticks_msec()
	for oid in _guards.keys():
		var g: Dictionary = _guards[oid]
		if now > int(g.until):
			_guards.erase(oid)
			continue
		if now >= int(g.next):
			g.next = now + 650
			var n := _view(int(oid))
			if n and n.is_alive():
				n.play_defend(String(g.kind))


func _draw_guard(oid: int, g: Dictionary, now: int) -> void:
	var p := _player()
	var n := _view(oid)
	if p == null or p.camera == null or n == null:
		return
	var head := n.global_position + Vector3(0, n.height * 0.65, 0)
	if p.camera.is_position_behind(head):
		return
	var at := p.camera.unproject_position(head)
	var dist := maxf(1.0, p.camera.global_position.distance_to(head))
	var scale := clampf(8.0 / dist, 0.45, 1.3)
	var pulse := 0.75 + 0.25 * sin(now * 0.012)
	var col := GUARD_COLOR
	col.a = 0.9 * pulse
	var rad := 30.0 * scale
	# two brackets either side of it - its guard - and a small mark of the kind in between
	hud.draw_arc(at, rad, PI * 0.65, PI * 1.35, 16, col, 3.0)
	hud.draw_arc(at, rad, -PI * 0.35, PI * 0.35, 16, col, 3.0)
	match String(g.kind):
		"block":
			hud.draw_rect(Rect2(at + Vector2(-5, -6) * scale, Vector2(10, 12) * scale), col, false, 2.0)
		"evade":
			hud.draw_line(at + Vector2(-6, 4) * scale, at + Vector2(6, -4) * scale, col, 2.0)
			hud.draw_line(at + Vector2(-6, -4) * scale, at + Vector2(6, 4) * scale, col, 2.0)
		_:
			hud.draw_line(at + Vector2(-7, 7) * scale, at + Vector2(7, -7) * scale, col, 2.5)


func _step_grounds() -> void:
	if _grounds.is_empty():
		return
	var now := Time.get_ticks_msec()
	var keep: Array = []
	for g in _grounds:
		var node: Node3D = g.node
		if not is_instance_valid(node):
			continue
		if bool(g.landed):
			if now > int(g.end) + 700:
				node.queue_free()
			else:
				keep.append(g)
			continue
		var n := _view(int(g.oid))
		if n == null or not n.is_alive():
			node.queue_free()                                 # (it died, or went out of sight: nothing comes)
			continue
		node.global_position = n.global_position            # (it lands where the monster stands)
		if now >= int(g.end):
			g.landed = true
			_area_lands(g, n)
			keep.append(g)
			continue
		var t := clampf(float(now - int(g.start)) / maxf(1.0, float(int(g.end) - int(g.start))), 0.0, 1.0)
		var fill := node.get_node_or_null("Fill") as Node3D
		if fill:
			fill.scale = Vector3(maxf(0.02, t), 1, maxf(0.02, t))
		var outline := node.get_node_or_null("Outline") as Decal
		if outline:                                          # (its rim beats faster as it comes)
			outline.emission_energy = 1.3 + 1.1 * (0.5 + 0.5 * sin(now * (0.008 + 0.022 * t)))
		keep.append(g)
	_grounds = keep


func _cancel_windups(oid: int) -> void:
	_windups = _windups.filter(func(w): return int(w.oid) != oid)
	_guards.erase(oid)
	var keep: Array = []
	for g in _grounds:
		if int(g.oid) == oid and is_instance_valid(g.node):
			(g.node as Node3D).queue_free()
		elif int(g.oid) != oid:
			keep.append(g)
	_grounds = keep
	var mark = _marks.get(oid)
	if is_instance_valid(mark):
		mark.set_meta("until", 0)


## A word about your own fight (a draw, a stumble, out of power ...): once the defense text in the middle of the screen,
## now your own combat text (owner 2026-12-06: "can we just wrap that up into the combat text options ... then also get
## rid of that draggable UI element") - its style, place and size in Options (ui/float_text.gd).
func _flash(text: String, color: Color) -> void:
	_float_text(0, text, color, 46, 0.5)


## A blow of yours landed (ServerWorld's combat animation): the camera takes a small jolt - the weight of it.
func on_my_hit(styled: bool) -> void:
	var p := _player()
	if on and p:
		p.cam_kick = -0.035 if styled else -0.02


## A swing at nothing: the swing and the weapon's whoosh (owner 2026-10-26: air swings were silent).
func _whiff() -> void:
	var p := _player()
	if p == null:
		return
	p.swing(p.weapon_stance())
	if p.sounds:
		var ws := int(WeaponModels.info(int(MeleeMath.weapon(PlayerData).get("model", 0))).get("sound_set", 0))
		p.sounds.weapon(ws if ws > 0 else WEAPONLESS, "use")


func _view(oid: int) -> Npc:
	var by_oid = viewer.npcs.get("by_oid") if viewer and viewer.npcs else null
	var st = (by_oid as Dictionary).get(oid) if by_oid is Dictionary else null
	if st == null:
		return null
	var v = st.view
	return v as Npc if is_instance_valid(v) and v is Npc else null


## A number over whoever took the blow (its motion: Options > DAMAGE NUMBERS > STYLE, ui/float_text.gd): white yours (yellow and bigger when critical), green your pet's, red
## what you take. (The server reports every point of damage you deal or take: ActionCombat.ReportDamage.)
func _damage_text(oid: int, amount: int, crit: bool, way: String) -> void:
	match way:
		"in":
			_float_text(0, "-%d" % amount, Color(1.0, 0.3, 0.25), 52 if crit else 42, 0.0, crit)
		"pet":
			_float_text(oid, "%d" % amount, Color(0.55, 0.95, 0.55), 40, 0.0)
		_:
			_float_text(oid, ("%d!" % amount) if crit else "%d" % amount,
					Color(1.0, 0.9, 0.3) if crit else Color(1, 1, 1), 64 if crit else 48, 0.0, crit)


func _float_text(oid: int, text: String, color: Color, size: int, lift: float, crit := false) -> void:
	if not bool(_show.get("fct", true)) or viewer == null or GameUI.interface_hidden:
		return
	var p := _player()
	var node: Node3D = null
	var off := Vector3.ZERO
	if oid == 0:
		if p:
			node = p
			off = Vector3(0, 2.3 + lift, 0)
	else:
		var n := _view(oid)
		if n:
			node = n
			off = Vector3(0, n.height + 0.3 + lift, 0)
	if node == null:
		return
	if _fct == null or not is_instance_valid(_fct):
		_fct = FLOAT_TEXT.new()                            # (flat on the screen: ui/float_text.gd)
		viewer.add_child(_fct)
	_fct.add(node, off, node.global_position + off, text, color, size, crit, oid == 0)


## A shield in use: worn in the left hand with the one-handed set out - a two-hander or a bow in hand leaves it on
## the back (owner 2026-10-31: right click blocked with a two-hander out; it parries unless a shield is in use).
## The server's own test is the same (ActionCombat.HasShield: the active left weapon).
func _has_shield() -> bool:
	if PlayerData.active_weapon == "twohand":
		var th: Dictionary = PlayerData.item_at(12) if PlayerData.has_method("item_at") else {}
		if not th.is_empty() and int(th.get("hand", 0)) == 1:   # (a one-hander there keeps the shield, as the server)
			return false
	elif PlayerData.active_weapon != "standard":
		return false
	var s: Dictionary = PlayerData.item_at(11) if PlayerData.has_method("item_at") else {}
	return not s.is_empty() and int(s.get("object_type", 0)) == 42


# ---------------------------------------------------------------- input

func _toggle() -> void:
	Server.command("/ac toggle")


func _input(event: InputEvent) -> void:
	var p := _player()
	if p == null or not Server.playing:
		return
	# (claude 2026-12-13, siege controls) a deploy kit being placed (either mode) or a siege weapon you control (action
	# combat): its keys come first - fire / aim on the mouse, no swings or weapon drawing
	if siege != null and not _editing and siege.handle_input(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and not event.echo and Keybinds.pressed(event, "action_toggle") and not _typing():
		_toggle()
		get_viewport().set_input_as_handled()
		return
	# a melee weapon out: Shift + wheel swaps the poison bag's sets (the bag must hold something)
	if not _ranged() and not _typing() and Keybinds.pressed(event, "poisons_swap") and _bag_used():
		var t := Time.get_ticks_msec()
		if t - _swap_at > 300:                             # (a wheel's notch can come as several events)
			_swap_at = t
			Server.command("/ac poison swap")
		get_viewport().set_input_as_handled()
		return
	if _ranged() and not _typing() and (Keybinds.pressed(event, "arrows_next") or Keybinds.pressed(event, "arrows_prev")):
		Server.command("/ac quiver next" if Keybinds.pressed(event, "arrows_next") else "/ac quiver prev")
		get_viewport().set_input_as_handled()            # (not the camera's zoom)
		return
	if not on or _typing() or not p.input_enabled or p.dead:
		return
	if not _editing and not p.action_cursor:
		if Keybinds.matches(event, "ac_lock") and not event.is_echo():
			if event.is_pressed():
				_lock_press()
			else:
				_lock_release()
			get_viewport().set_input_as_handled()
			return
		if _lock_down and event is InputEventMouseMotion:
			_lock_acc += (event as InputEventMouseMotion).relative.x
			if absf(_lock_acc) >= LOCK_CYCLE_PX:
				_lock_cycle(1 if _lock_acc > 0.0 else -1)
				_lock_acc = 0.0
			get_viewport().set_input_as_handled()        # (the camera stays on the lock while you pick)
			return
	if _editing:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			_set_editing(false)
			get_viewport().set_input_as_handled()
		return                                             # arranging the HUD: no fighting
	var now := Time.get_ticks_msec()
	var mouse := event is InputEventMouseButton
	var echo: bool = event is InputEventKey and event.is_echo()
	if not echo and not (mouse and p.action_cursor) and _ranged():
		# a bow / crossbow out: Shot (charged: quick, standard, critical, overdraw) and the moving shot draw while held and
		# loose when let go
		for id in ["ac_shot", "ac_crit_shot"]:
			if Keybinds.matches(event, id) and (mouse or event is InputEventKey):
				if event.is_pressed():
					if Time.get_ticks_msec() < _shot_ready_at:
						_draw_pending = id                 # still recovering from the last shot: draws when it can
					else:
						_start_draw(id)
				elif _drawing and _draw_button == id:
					_loose()
				elif _draw_pending == id:
					_draw_pending = ""
				get_viewport().set_input_as_handled()
				return
	if not echo and not (mouse and p.action_cursor) and not _ranged():
		if Keybinds.matches(event, "ac_attack") and (mouse or event is InputEventKey):
			if event.is_pressed():
				_attack_down(now)
			elif _atk_down:
				_attack_up(now)
			get_viewport().set_input_as_handled()
			return
		# Parry Only (Shift + right mouse): with a shield, a parry instead of a block - to open a parry reaction
		if Keybinds.pressed(event, "ac_parry_only"):
			if not _drawn():
				_draw_weapon()
			elif _parry_ok(now, true):
				Server.command("/ac parry only")
				_last_parry_only = true
				p.action_defend("parry")
			get_viewport().set_input_as_handled()
			return
		if Keybinds.matches(event, "ac_parry") and (mouse or event is InputEventKey) and _can_ward:
			_ward(event.is_pressed())                          # a caster holds right click: the Mana Shield
			get_viewport().set_input_as_handled()
			return
		if Keybinds.matches(event, "ac_parry") and (mouse or event is InputEventKey):
			if event.is_pressed() and not _drawn():
				_draw_weapon()                                 # sheathed: the first press draws, the next parries
			elif event.is_pressed() and _parry_ok(now):
				Server.command("/ac parry")
				_last_parry_only = false
				# the move plays now, hit or miss - with a shield up the block's (owner 2026-11-11: a small shield
				# without the Shields line still parries - the server's rule - but the shield is what comes up)
				p.action_defend("block" if _has_shield() else "parry")
			get_viewport().set_input_as_handled()
			return
	if mouse and not p.action_cursor and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		get_viewport().set_input_as_handled()              # (unbound buttons do nothing while the mouse looks)
		return
	# the one style button, as the controller's X (owner 2026-11-23: "Keyboard needs a style button similar to what X
	# does on a controller"): tapped, the smart style (whichever light is on); held a second, your sweep on letting go
	if (event is InputEventKey or event is InputEventMouseButton) and not event.is_echo() and not _typing() \
			and Keybinds.matches(event, "ac_style"):
		if event.is_pressed():
			_kstyle_at = now
		elif _kstyle_at >= 0:
			if now - _kstyle_at >= Pad.SWEEP_MS:
				pad_style_aoe()
			else:
				pad_style()
			_kstyle_at = -1
		get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey or event is InputEventMouseButton) or not event.is_pressed() or event.is_echo():
		return
	var kinds := ["position", "reactive", "chain"]
	for i in kinds.size():
		if Keybinds.pressed(event, "ac_" + kinds[i]):
			# only when its light is on (its condition met) and the weapon is out: otherwise nothing at all - except a
			# positional with the weapon away (owner 2026-11-09: "use a positional style even if the weapons are not
			# drawn (so it would auto-draw them if you can successfully execute the positional style)"): the server
			# checks it (no lights while sheathed) and draws only if it goes
			if _drawn() and _ready.length() > i and _ready[i] == "1":
				_soft_target()
				Server.command("/ac style " + kinds[i])
				style_used.emit(kinds[i])
			elif not _drawn() and kinds[i] == "position":
				_soft_target()
				Server.command("/ac style position")
				style_used.emit("position")
			get_viewport().set_input_as_handled()
			return
	if Keybinds.pressed(event, "ac_interact"):
		_interact()
		get_viewport().set_input_as_handled()
		return
	if Keybinds.pressed(event, "ac_dodge"):
		if not _drawn():
			_draw_weapon()                                 # sheathed: the first press draws
		else:
			_dodge(_held_dir())
		get_viewport().set_input_as_handled()
		return
	# double-tap a direction: a dodge that way (A / D strafe in action combat, S steps back)
	for pair in [["turn_left", Vector3(-1, 0, 0)], ["turn_right", Vector3(1, 0, 0)], ["strafe_left", Vector3(-1, 0, 0)],
			["strafe_right", Vector3(1, 0, 0)], ["move_back", Vector3(0, 0, 1)]]:
		if Keybinds.pressed(event, String(pair[0])):
			var id := String(pair[0])
			if now - int(_taps.get(id, -100000)) <= DOUBLE_TAP_MS:
				_taps[id] = -100000
				if _drawn():                               # (sheathed: a double-tap is just walking)
					_dodge(pair[1])
			else:
				_taps[id] = now
			return


# ---------------------------------------------------------------- a gamepad (Pad: the same moves as the keys and mouse)

func pad_ready() -> bool:
	var p := _player()
	return on and p != null and Server.playing and p.input_enabled and not p.dead and not _typing() and not _editing \
			and not p.action_cursor


## RT: tap a swing, hold the power attack - a bow out: hold to draw, let go to loose.
func pad_attack(down: bool) -> void:
	if down and not pad_ready():
		return
	var now := Time.get_ticks_msec()
	if _ranged():
		_pad_shot("ac_shot", down, now)
		return
	if down:
		_attack_down(now)
	elif _atk_down:
		_attack_up(now)


## LT: parry / block (sheathed: the first press draws) - a bow out: the moving shot (half speed, double endurance).
func pad_defend(down: bool) -> void:
	if _can_ward and not _ranged():
		_ward(down)                                        # a caster holds LT: the Mana Shield
		return
	if down and not pad_ready():
		return
	var now := Time.get_ticks_msec()
	if _ranged():
		_pad_shot("ac_crit_shot", down, now)
		return
	if not down:
		return
	if not _drawn():
		_draw_weapon()
	elif _parry_ok(now):
		Server.command("/ac parry")
		_last_parry_only = false
		_player().action_defend("block" if _has_shield() else "parry")


## Parry Only on the controller (owner 2026-11-23, Bugs & Fixes: "Need a way to parry when using a shield on
## controller"): LT + RT by default - with a shield up, a parry instead of a block (to open a parry reaction), as Shift +
## right mouse does.
func pad_parry_only() -> void:
	if not pad_ready() or _ranged():
		return
	var now := Time.get_ticks_msec()
	if not _drawn():
		_draw_weapon()
	elif _parry_ok(now, true):
		Server.command("/ac parry only")
		_last_parry_only = true
		_player().action_defend("parry")


func _pad_shot(id: String, down: bool, now: int) -> void:
	if down:
		if now < _shot_ready_at:
			_draw_pending = id
		else:
			_start_draw(id)
	elif _drawing and _draw_button == id:
		_loose()
	elif _draw_pending == id:
		_draw_pending = ""


## The style button: the first lit kind in your order - by default a chain, then a positional, then a reaction, then
## the anytime style (owner 2026-12-08: "the order in what the button favors should be chain styles - positionals -
## reactions - anytime"; the Action Combat Styles window sets it); with the weapon away a positional (the server draws it
## if it goes). A kind ("reactive", "position", "chain"): that one only (owner 2026-11-10: "the ability to assign the
## specific reaction/positional/chain styles").
const STYLE_ORDER := ["chain", "position", "reactive", "anytime"]
static var _order: Array = []
static var _order_at := -100000


## Your style button's order (settings [action_combat] style_order), read again at most once a second.
static func style_order() -> Array:
	var now := Time.get_ticks_msec()
	if now - _order_at > 1000 or _order.is_empty():
		_order_at = now
		var got := String(UiArt.load_settings().get_value("action_combat", "style_order", ",".join(STYLE_ORDER))).split(",", false)
		var out := []
		for k in got:
			if k in STYLE_ORDER and not k in out:
				out.append(k)
		for k in STYLE_ORDER:                              # (anything missing goes at the end, in the default order)
			if not k in out:
				out.append(k)
		_order = out
	return _order


static func set_style_order(order: Array) -> void:
	var cfg := UiArt.load_settings()
	cfg.set_value("action_combat", "style_order", ",".join(order))
	UiArt.save_settings(cfg)
	_order = order.duplicate()
	_order_at = Time.get_ticks_msec()


func pad_style(kind := "") -> void:
	if not pad_ready():
		return
	if not _drawn():
		if kind == "" or kind == "position":
			_soft_target()
			Server.command("/ac style position")
		return
	for k in (style_order() if kind == "" else [kind]):
		if style_lit(String(k)):
			_soft_target()
			Server.command("/ac style " + String(k))
			style_used.emit(String(k))
			return


## The style button held (owner 2026-11-20: "tapping it would play the smart style, and holding it would do the AoE
## strike"): your best sweep - an anytime style that hits more than its target (the server picks; nothing if none).
func pad_style_aoe() -> void:
	if not pad_ready() or not _drawn():
		return
	_soft_target()
	Server.command("/ac style aoe")


func pad_dodge(dir: Vector3) -> void:
	if not pad_ready():
		return
	if not _drawn():
		_draw_weapon()
	else:
		_dodge(dir)


func pad_interact() -> void:
	if pad_ready():
		_interact()


## Hold Interact (owner 2026-11-11): the interact menu for whoever the crosshair is on - a bot or player of your realm,
## your pet - else your target, else you (SocialMenuCommandHandler decides what it offers).
func pad_interact_menu() -> void:
	if not pad_ready():
		return
	var p := _player()
	if p == null or p.camera == null or viewer == null:
		return
	var centre := get_viewport().get_visible_rect().size * 0.5
	var picked: Dictionary = viewer._click_pick(centre, true) if viewer.has_method("_click_pick") else {}
	var n: Npc = picked.get("npc")
	if n == null:
		n = _near_crosshair(p, INTERACT_M * 6.0)
	var oid := 0
	if n and n.global_position.distance_to(p.global_position) <= INTERACT_M * 6.0:
		WorldLink.clear_bot_target()
		viewer.npcs.select(n)
		oid = int(n.spawn.get("oid", 0))
	elif String(picked.get("kind", "")) == "self":
		oid = Server.me_oid
	elif _has_target():
		oid = int(viewer.npcs.target.spawn.get("oid", 0))
	Server.command("/socialmenu %d" % oid if oid != 0 else "/socialmenu")


## R3: lock on / off (a tap of the Lock On key).
func pad_lock_tap() -> void:
	if not pad_ready():
		return
	_lock_press()
	_lock_release()


func pad_lock_cycle(dir: int) -> void:
	if pad_ready() and _locked():
		_lock_cycle(dir)


## A style kind's light ("position", "reactive", "chain", "anytime") - the controller bar shows them.
func style_lit(kind: String) -> bool:
	if kind == "auto":
		return auto_kind() != ""
	var i := ["position", "reactive", "chain", "anytime"].find(kind)
	return i >= 0 and _ready.length() > i and _ready[i] == "1"


## The icon of the style a kind's button would use now (-1: none lit).
func style_icon(kind: String) -> int:
	return int(_style_art(kind)[0])


## Its border (icons.csv), as the quickbar draws a style's.
func style_border(kind: String) -> int:
	return int(_style_art(kind)[1])


## The general STYLE button (owner 2026-12-06: "the positional button and the general style button should have the
## Perforate Artery skill icon there, since that's the style that will use"): whichever kind a press would fire now -
## the first lit in your order (style_order: chain, positional, reaction, anytime unless you changed it).
func auto_kind() -> String:
	for k in style_order():
		if style_lit(String(k)):
			return String(k)
	return ""


## The server sends a style's own icon number; the picture is the client's (Server.skill_icon, as the quickbar and the
## styles window draw it - the raw number drew the wrong one). [icon, border], [-1, -1] when unlit.
func _style_art(kind: String) -> Array:
	if kind == "auto":
		kind = auto_kind()
	var i := ["position", "reactive", "chain", "anytime"].find(kind)
	if i < 0 or not style_lit(kind) or int(_ready_icons[i]) < 0:
		return [-1, -1]
	return Server.skill_icon("style", int(_ready_icons[i]))


## A style button on the hotbar clicked: as its key would (nothing unless it's lit; a positional draws the weapon).
func use_style(kind: String) -> void:
	if not pad_ready():
		return
	if kind == "auto":
		var k := auto_kind()
		if k == "":
			pad_style("")                                  # (sheathed: a positional draws, as the pad's button)
			return
		kind = k
	if kind == "anytime":
		if _drawn() and style_lit("anytime"):
			_soft_target()
			Server.command("/ac style anytime")
			style_used.emit("anytime")
		return
	if _drawn() and style_lit(kind):
		_soft_target()
		Server.command("/ac style " + kind)
		style_used.emit(kind)
	elif not _drawn() and kind == "position":
		_soft_target()
		Server.command("/ac style position")
		style_used.emit("position")


func _drawn() -> bool:
	return viewer != null and bool(viewer.get("_server_attack"))


## Whoever the crosshair is nearly on (owner 2026-11-15: "favor the target in front of you"): the living person or
## creature closest to the crosshair's line, within a few degrees of it (more for one close by), within `reach` of
## you and not behind a wall. Null when there is none.
func _near_crosshair(p: Player, reach: float) -> Npc:
	var npcs: NpcManager = viewer.npcs if viewer else null
	if npcs == null or p.camera == null:
		return null
	var centre := get_viewport().get_visible_rect().size * 0.5
	var from := p.camera.project_ray_origin(centre)
	var fwd := p.camera.project_ray_normal(centre)
	var best: Npc = null
	var best_ang := INF
	for i in npcs.active:
		var n: Npc = npcs.active[i]
		if not is_instance_valid(n) or not n.state.alive or n.global_position.distance_to(p.global_position) > reach:
			continue
		var mid := n.global_position + Vector3(0, n.height * 0.5, 0)
		var to := mid - from
		var dist := to.length()
		if dist < 0.5 or fwd.dot(to) <= 0.0:
			continue
		var ang := rad_to_deg(fwd.angle_to(to))
		var allow := maxf(4.0, rad_to_deg(atan2(maxf(0.8, n.height * 0.6), dist)))
		if ang <= allow and ang < best_ang:
			best_ang = ang
			best = n
	if best:
		var q := PhysicsRayQueryParameters3D.create(from, best.global_position + Vector3(0, best.height * 0.5, 0),
				ZoneLoader.LAYER_WALL | ZoneLoader.LAYER_FLOOR)
		if not p.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			return null
	return best


## A friendly spell on the controller or in action combat (owner 2026-11-23, Bugs & Fixes: "when casting a heal spell
## (not the smart one reserved for groups) it will scan your cursor and heal the nearest friendly target to your cursor,
## and if none, heal the player ... Same with any other friendly target spell"): the friendly closest to the crosshair -
## an event's people, a bot or player of your realm, your pet - within `reach`, made your target. False when there's none
## (or action combat is off): the caller targets you.
func friendly_at_crosshair(reach: float) -> bool:
	var p := _player()
	if p == null or not on or p.camera == null:
		return false
	var npcs: NpcManager = viewer.npcs if viewer else null
	if npcs == null:
		return false
	var centre := get_viewport().get_visible_rect().size * 0.5
	var from := p.camera.project_ray_origin(centre)
	var fwd := p.camera.project_ray_normal(centre)
	var best: Npc = null
	var best_ang := INF
	for i in npcs.active:
		var n: Npc = npcs.active[i]
		if not is_instance_valid(n) or not n.state.alive or not n.is_friendly() or n.global_position.distance_to(p.global_position) > reach:
			continue
		var to := n.global_position + Vector3(0, n.height * 0.5, 0) - from
		var dist := to.length()
		if dist < 0.5 or fwd.dot(to) <= 0.0:
			continue
		var ang := rad_to_deg(fwd.angle_to(to))
		var allow := maxf(10.0, rad_to_deg(atan2(maxf(1.2, n.height * 0.8), dist)))   # (a little looser than for foes)
		if ang <= allow and ang < best_ang:
			best_ang = ang
			best = n
	if best == null:
		return false
	_select_quiet(best)
	return true


## Interact (owner 2026-10-26): what the crosshair is on - talk to an NPC (a monster: target it), open a door, pick
## up what lies on the ground, manage a companion - else the nearest of those in front of you within INTERACT_M.
func _interact() -> void:
	var p := _player()
	if p == null or p.camera == null or viewer == null:
		return
	var centre := get_viewport().get_visible_rect().size * 0.5
	var npcs: NpcManager = viewer.npcs
	var picked: Dictionary = viewer._click_pick(centre, true) if viewer.has_method("_click_pick") else {}
	var n: Npc = picked.get("npc")
	if n and n.global_position.distance_to(p.global_position) <= INTERACT_M * 4.0:
		_use_npc(n)
		return
	# your group's fallen near you: helped up (owner 2026-11-16: your companion, once the fight is over - the server says
	# if it can't be yet: GameBot.Interact)
	var fallen := _fallen_near(p)
	if fallen:
		npcs.interact(fallen)
		return
	if String(picked.get("kind", "")) == "door" and viewer._click_door(centre):
		return
	var sw = npcs if npcs and npcs.has_method("click_object") else null
	if sw and sw.has_method("house_interact") and sw.house_interact(p.camera, centre, p.global_position):
		return                                         # a house's door: in or out
	if sw and sw.click_object(p.camera, centre):
		sw.get_object()
		return
	var bot: Node3D = WorldLink.pick_bot(p.camera, centre)
	if bot and bool(bot.get("companion")) and viewer.companions:
		WorldLink.target_bot(bot)
		viewer.companions.manage(int(bot.get("bot_id")))
		return
	n = _near_crosshair(p, INTERACT_M * 4.0)           # not exactly under it: whoever the crosshair is nearly on
	if n:
		_use_npc(n)
		return
	# nothing under the crosshair: the nearest thing to use in front of you
	var acc := {"best": null, "score": INF}            # (a dictionary: the lambda below can't assign outer locals)
	var fwd := -p.camera.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var consider := func(thing, pos: Vector3, kind: String):
		var to := pos - p.global_position
		to.y = 0.0
		var d := to.length()
		if d > INTERACT_M:
			return
		var ang := rad_to_deg(fwd.angle_to(to.normalized())) if d > 0.5 else 0.0
		if ang > 70.0:
			return
		var s := d + ang * 0.05
		if s < float(acc.score):
			acc.score = s
			acc.best = [kind, thing]
	if npcs:
		for i in npcs.active:
			var v: Npc = npcs.active[i]
			if is_instance_valid(v) and v.state.alive and int(v.spawn.get("realm", 0)) != 0:
				consider.call(v, v.global_position, "npc")
	if sw:
		var objs = sw.get("objects")
		if objs is Dictionary:
			for oid in objs:
				var h = objs[oid]
				if is_instance_valid(h):
					consider.call(int(oid), (h as Node3D).global_position, "object")
	var zones: Array = []
	var rw = viewer.get("region")
	if rw and rw.get("zones") is Dictionary:
		zones = (rw.zones as Dictionary).values()
	elif viewer.get("zone"):
		zones = [viewer.zone]
	for z in zones:
		if is_instance_valid(z) and z.get("doors") is Array:
			for d in z.doors:
				if is_instance_valid(d):
					consider.call(d, (d as Node3D).global_position, "door")
		if is_instance_valid(z) and z.get("bindstones") is Array:
			for b in z.bindstones:
				consider.call(null, (z as Node3D).to_global(b), "bind")     # a bind stone: "bind here?"
	var best = acc.best
	if best == null:
		PlayerData.message.emit("There is nothing here to use.", "system")
		return
	match String(best[0]):
		"npc":
			_use_npc(best[1])
		"object":
			sw._target_ground(int(best[1]))
			sw.get_object()
		"door":
			if viewer.has_method("use_door"):
				viewer.use_door(best[1])                    # (a build-tool door too - it has no server door)
			elif sw and sw.has_method("request_door"):
				sw.request_door(best[1])
		"bind":
			if viewer.has_method("offer_bind"):
				viewer.offer_bind()


## An NPC's window (talk, merchant, vault, trainer) is open: the cursor is out for it until it closes (walking off
## closes it - ZoneViewer._watch_npc_windows).
func _npc_window_open() -> bool:
	var ui = viewer.get("ui") if viewer else null
	if ui == null:
		return false
	for w in [ui.get("merchant"), ui.get("vault"), ui.get("trainer"), ui.get("npc_dialog"), ui.get("social_menu"),
			ui.get("story_dialog")]:
		if w != null and is_instance_valid(w) and (w as CanvasItem).visible:
			return true
	return false


## A group member lying dead within reach (a corpse isn't picked by the crosshair: NpcManager.pick).
func _fallen_near(p: Node3D) -> Npc:
	var npcs: NpcManager = viewer.npcs
	if npcs == null or PlayerData.group.is_empty():
		return null
	var names := {}
	for m in PlayerData.group:
		names[String((m as Dictionary).get("name", "")).to_lower()] = true
	var best: Npc = null
	var bd := INTERACT_M
	for i in npcs.active:
		var v: Npc = npcs.active[i]
		if is_instance_valid(v) and v.state != null and not v.state.alive and names.has(String(v.spawn.get("name", "")).to_lower()):
			var d := v.global_position.distance_to(p.global_position)
			if d < bd:
				bd = d
				best = v
	return best


func _use_npc(n: Npc) -> void:
	var npcs: NpcManager = viewer.npcs
	if npcs == null or not is_instance_valid(n):
		return
	WorldLink.clear_bot_target()
	if SIEGE_CONTROL.is_engine(n) and not _hostile(n):
		npcs.interact(n)                                   # (claude 2026-12-13, siege controls) take control - your
		return                                             # target stays what it was
	npcs.select(n)
	if not _hostile(n):
		npcs.interact(n)                                   # talk, trade, train - as a right-click on it


func _draw_weapon() -> void:
	if viewer and viewer.has_method("_set_server_attack"):
		viewer._set_server_attack(true, true)


## After your target dies, the weapon stays out while other monsters near you are still fighting (owner 2026-10-26:
## you shouldn't have to draw again to parry the next one).
func keep_drawn() -> bool:
	var p := _player()
	if not on or p == null or viewer == null or viewer.npcs == null:
		return false
	if not sheathe_after_kill:
		return true                                        # (Options: the weapon stays out after a kill)
	var by_oid = viewer.npcs.get("by_oid")
	if not (by_oid is Dictionary):
		return false
	if not _windups.is_empty():
		return true
	var now := Time.get_ticks_msec()
	for st in (by_oid as Dictionary).values():
		if st and st.alive and int(st.spawn.get("realm", 0)) == 0 and int(st.combat_until) > now \
				and (st.pos as Vector3).distance_to(p.global_position) < 25.0:
			return true
	return false


func _has_target() -> bool:
	var npcs: NpcManager = viewer.npcs if viewer else null
	if npcs != null and int(npcs.get("target_door") if "target_door" in npcs else 0) != 0:
		return true                                        # a keep door (claude 2026-12-13, frontier bugs: it whiffed)
	return npcs != null and is_instance_valid(npcs.target) and npcs.target.state.alive


func _attack_down(now: int) -> void:
	_soft_target()
	if not _drawn():
		# the weapon sheathed: the first tap only draws it (owner 2026-10-26) - the next one swings
		if viewer.has_method("_set_server_attack"):
			viewer._set_server_attack(true, true)
		_atk_down = false
		return
	_atk_down = true
	_atk_at = now


func _attack_up(now: int) -> void:
	_atk_down = false
	_soft_target()
	var held := now - _atk_at >= int(HOLD_S * 1000.0)
	if held and _counter_cost > 0:
		# a caster's staff counter (owner 2026-11-01, CasterCounter): released just before a blow lands - 0.25 s
		# snares, 0.15 s roots, 0.10 s stuns the attacker; 10% power either way
		Server.command("/ac counter")
		return
	var heavy := held and _anytime_ready()
	# A held attack let go before the power attack can go does nothing (owner 2026-11-01: it used to go as a quick
	# swing, which restarted the clock - so the next hold was too soon again, and again). The ring round the crosshair
	# fills as you hold and turns gold when a release would fire the style.
	if held and not heavy and _has_anytime and now < _style_at + 300:   # (+ the lights' lag)
		return
	if not _has_target():
		_whiff()                                           # nothing there: a swing at the air, with its sound
		return
	Server.command("/ac style anytime" if heavy else "/ac swing")


## An anytime style would fire now (its light from the server: known, usable, the weapon recovered).
## The staff counter could go: a caster with a staff out and the power for it.
func _counter_ready() -> bool:
	return _counter_cost > 0 and float(PlayerData.power) >= 0.099          # (a tenth of the power bar)


func _anytime_ready() -> bool:
	return _ready.length() > 3 and _ready[3] == "1"


func _held_dir() -> Vector3:
	var d := Vector3.ZERO
	if Keybinds.held("turn_left") or Keybinds.held_unshared("strafe_left", Player.AC_BUTTONS):
		d.x -= 1.0
	if Keybinds.held("turn_right") or Keybinds.held_unshared("strafe_right", Player.AC_BUTTONS):
		d.x += 1.0
	if Keybinds.held("move_back"):
		d.z += 1.0
	if Keybinds.held("move_forward"):
		d.z -= 1.0
	return d


func _dodge(_dir: Vector3) -> void:
	var now := Time.get_ticks_msec()
	var p := _player()
	if p == null or now < _dodge_ready_at or not p.grounded:
		return
	if _win_dodge <= 0:                                    # (no Evade: the server's window is 0)
		_flash("YOU CAN'T DODGE", Color(0.8, 0.8, 0.8))
		_dodge_ready_at = now + 800
		return
	_dodge_ready_at = now + _win_dodge + _win_cool
	if _drawing:
		Server.command("/ac cancel")                       # (a dodge lowers the bow)
		_end_draw(false)
	Server.command("/ac dodge")
	p.action_defend("evade")                               # (no hop - owner 2026-10-28: the animation is the tell)


var _swap_at := 0


func _bag_used() -> bool:
	for s in (Server.poison_bag.get("slots", []) as Array):
		if String((s as Dictionary).get("name", "")) != "":
			return true
	return false


func _ranged() -> bool:
	return String(PlayerData.active_weapon) == "ranged"


## Archery: the shot button pressed - the bow drawn (you stand to shoot: rooted while drawing).
func _start_draw(button: String) -> void:
	var p := _player()
	if p == null or _drawing:
		return
	if not _drawn() and viewer.has_method("_set_server_attack"):
		viewer._set_server_attack(true, false)            # the bow in hand (attack mode itself never auto-fires here)
	_drawing = true
	_draw_button = button
	_draw_move = button == "ac_crit_shot"
	_draw_crit = false
	_draw_at = Time.get_ticks_msec()
	_draw_full = 0
	_draw_quick = 0
	_overdraw = false
	p.aiming = true
	p.aim_move = _draw_move
	p.bow_draw()
	Server.command("/ac draw move" if _draw_move else "/ac draw normal")


func _loose() -> void:
	Server.command("/ac loose")
	_end_draw(true)
	_shot_ready_at = Time.get_ticks_msec() + SHOT_DELAY_MS
	_timer_len = SHOT_DELAY_MS                             # (the recovery arc under the crosshair)
	_timer_until = _shot_ready_at
	_quick_at = _shot_ready_at


## The draw over: loosed (the server's BowShoot plays the release) or lowered.
func _end_draw(loosed: bool) -> void:
	if not _drawing:
		return
	_drawing = false
	_overdraw = false
	var p := _player()
	if p:
		p.aiming = false
		p.aim_move = false
		if not loosed:
			p.bow_release(false)


## Soft targeting: keep your target while you look at it; otherwise the monster nearest your aim, close by.
func _soft_target() -> void:
	if _locked():
		return                                             # (locked on: that's your target)
	var p := _player()
	var npcs: NpcManager = viewer.npcs if viewer else null
	if p == null or npcs == null or p.camera == null:
		return
	var cur: Npc = npcs.target if is_instance_valid(npcs.target) else null
	if cur and cur.state.alive and _aim_score(cur, p, KEEP_ANGLE, SOFT_RANGE_M * 1.5) < INF:
		return
	var best: Npc = null
	var best_score := INF
	for i in npcs.active:
		var n: Npc = npcs.active[i]
		if n == null or not is_instance_valid(n) or not n.state.alive or n.state.stealthed:
			continue
		if int(n.spawn.get("realm", 0)) != 0 or (int(n.spawn.get("flags", 0)) & Npc.FLAG_CANTTARGET) or _critter(n):
			continue
		var s := _aim_score(n, p, SOFT_ANGLE, SOFT_RANGE_M)
		if s < best_score:
			best_score = s
			best = n
	if best and best != cur:
		npcs.select(best)


func _aim_score(n: Npc, p: Player, max_angle: float, max_range: float) -> float:
	var to := n.global_position - p.global_position
	to.y = 0.0
	var dist := to.length()
	if dist > max_range:
		return INF
	if dist < 1.0:
		return dist                                        # right on top of you: it's the one
	var fwd := -p.camera.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length() < 0.01:
		return INF
	var ang := rad_to_deg(fwd.normalized().angle_to(to.normalized()))
	if ang > max_angle:
		return INF
	return ang + dist * 3.0


# ---------------------------------------------------------------- every frame

func _process(_delta: float) -> void:
	var t_live := Time.get_ticks_usec()
	_step_grounds()
	_step_ford()
	_step_marks()
	_step_guards()
	_step_alert()
	_process_timed(_delta)
	Perf.proc_add("action combat", Time.get_ticks_usec() - t_live)   # (the live log: process by part, and its hitch lines)


func _process_timed(_delta: float) -> void:
	if not _queried and Server.playing:
		_queried = true
		Server.command("/ac query")
		Server.command("/ac poison query")                 # (the poison bag starts putting poisons on)
	var p := _player()
	_hold_sprint(p)
	if Engine.get_process_frames() % 30 == 0:
		_check_character()
	if p == null or not on:
		return
	var now := Time.get_ticks_msec()
	var lp = viewer.get("look_panel") if viewer else null
	var wanted := _cursor_wanted()                         # (every frame: it watches the key's presses)
	var free: bool = _editing or not p.input_enabled or _typing() or p.dead or _npc_window_open() \
			or (lp != null and is_instance_valid(lp) and lp.visible) or wanted
	p.action_cursor = free
	if free and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_viewport().warp_mouse(get_viewport().get_visible_rect().size * 0.5)
		_atk_down = false
	elif not free and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_windups = _windups.filter(func(w): return int(w.end) + 150 > now)
	for oid in _marks.keys():
		var m = _marks[oid]                              # (untyped: the monster - and its mark - may be gone)
		if not is_instance_valid(m):
			_marks.erase(oid)
		elif int((m as Label3D).get_meta("until", 0)) < now:
			(m as Label3D).visible = false
	_lock_tick(p, _delta)
	_reticle_tick(p, now)
	if _draw_pending != "" and now >= _shot_ready_at:
		var pend := _draw_pending
		_draw_pending = ""
		if _ranged() and Keybinds.held(pend):
			_start_draw(pend)
	if _drawing and not _ranged():
		Server.command("/ac cancel")
		_end_draw(false)
	var sweep: float = Pad.charge_of("style_aoe") if _drawn() else -1.0
	p.charge_glow(_atk_down and now - _atk_at >= int(HOLD_S * 1000.0) and (_anytime_ready() or _counter_ready()) or sweep >= 1.0)   # (no glow: nothing to fire)
	p.shoulder = Vector2(cam_side, cam_up)
	if _layer.visible == GameUI.interface_hidden:
		_layer.visible = not GameUI.interface_hidden       # Alt+Z hides its lights and defense text too
	hud.queue_redraw()


## Sprint while Shift is held (owner 2026-10-28: in action combat Shift sprints instead of walking - held, not a
## toggle). Only while a movement key is held too, so Shift + a quickbar key doesn't start it. The server's own Sprint
## (its x1.3, its endurance) - "/sprint on" / "off"; its "prepare to sprint" chat lines are kept out of the way.
var _sprint_held := false
var _sprint_quiet_until := 0


## The cursor key (Alt): held - the cursor while it's down; toggle (Options > CONTROLS, owner 2026-11-03) - a press
## brings it out, the next press hides it. Either way a window that wants the pointer (bags, the Hero panel, the map,
## the journal, options ...) brings it out as it opens and lets it go again when the last one closes - unless the key
## was pressed meanwhile (then the key's state rules: hide it over an open window, or keep it after closing).
static var cursor_toggle := false
## Owner 2026-11-09: "a togglable option to not automatically sheath your sword (default off in action mode) when
## combat ends. I like to see the killing animation finish and it feels weird that the sword automatically [goes away]
## when the mob dies." Off (the default): in action combat the weapon stays out after a kill - the blow plays out - until
## you put it away (the attack-mode key). On: the old way, sheathed as the target dies (unless others still fight you).
static var sheathe_after_kill := false
var _toggle_free := false
var _win_free := false                 # a window opened and brought the cursor out (not yet answered by the key)
var _win_was := false
var _key_was := false


func _cursor_wanted() -> bool:
	var key := Keybinds.held("ac_cursor")
	var pressed := key and not _key_was
	_key_was = key
	var win := _ui_window_open()
	if win and not _win_was:
		_win_free = true
	elif not win:
		_win_free = false
	_win_was = win
	if pressed and not cursor_toggle:
		_win_free = false                                  # (held: the key rules - a window left open can't keep it out)
	if cursor_toggle:
		if pressed:
			if _toggle_free or _win_free:
				_toggle_free = false
				_win_free = false
			else:
				_toggle_free = true
		return _toggle_free or _win_free
	return key or _win_free


## A window that wants the mouse pointer is open (the classic and modern windows alike).
func _ui_window_open() -> bool:
	var ui = viewer.get("ui") if viewer else null
	if ui == null:
		return false
	if not get_tree().get_nodes_in_group("ui_modal").is_empty():
		return true                                        # (a question to answer: UiArt.confirm)
	for id in ["bags", "hero", "journal", "options", "events_window", "guild_window", "warmap", "potions", "poisons",
			"ac_styles", "exchange", "emblem_window", "companion_sell", "siege"]:
		# ("siege": the classic siege window, if it is up - in action combat it is hidden while you control one:
		# claude 2026-12-13, siege controls)   # (not the quiver: it stays up while you play)
		# (companion_sell, owner 2026-12-04: the companion's selling window came up with the camera still locked)
		var w = ui.get(id)
		if w != null and is_instance_valid(w) and (w as CanvasItem).visible:
			return true
	var mw = ui.get("map_window")
	if mw != null and is_instance_valid(mw) and mw.visible and bool(mw.get("wide")):
		return true                                        # (the big map, not the classic corner map)
	var rp = ui.get("right_panel")
	if ui.get("modern") != null and rp != null and is_instance_valid(rp) and rp.visible:
		return true                                        # a sheet opened from the modern menu
	return false


func _hold_sprint(p: Player) -> void:
	var want: bool = on and p != null and Server.playing and p.input_enabled and not p.dead and not _typing() \
			and not (siege != null and siege.controlling()) \
			and ((Input.is_physical_key_pressed(KEY_SHIFT) and (_moving_keys() or p.autorun)) or Pad.sprinting())
	if want == _sprint_held:
		return
	_sprint_held = want
	_sprint_quiet_until = Time.get_ticks_msec() + 1500
	Server.command("/sprint on" if want else "/sprint off")


func _moving_keys() -> bool:
	for id in ["move_forward", "move_back", "turn_left", "turn_right", "strafe_left", "strafe_right"]:
		if Keybinds.held(id):
			return true
	return false


## A sprint chat line that only echoes a hold-Shift sprint starting or stopping (ServerWorld drops it).
func quiet_sprint_line(text: String) -> bool:
	return Time.get_ticks_msec() < _sprint_quiet_until and text.to_lower().contains("sprint") \
			and not text.to_lower().contains("fatigued")


## The reticle: the monster the crosshair is on (its pick shape, else the one nearest the crosshair's line within a
## small angle - easier on small or far ones), up to RETICLE_RANGE_M. Held there RETICLE_DWELL_MS it becomes your
## target (at once when you have none) - so spells, pet commands and ranged attacks follow your aim; looking away
## at nothing keeps the target you had.
func _reticle_tick(p: Player, now: int) -> void:
	if _locked():
		_aim = _lock
		return
	if now < _aim_check_at:
		return
	_aim_check_at = now + 80
	var npcs: NpcManager = viewer.npcs if viewer else null
	if npcs == null or p.camera == null or p.action_cursor or (siege != null and siege.reticle_off()):
		_aim = null                                        # (claude 2026-12-13, siege controls: a catapult aims at the ground)
		return
	var reach: float = siege.reticle_range(RETICLE_RANGE_M) if siege != null else RETICLE_RANGE_M   # (a ballista: 100 m)
	var cam := p.camera
	var centre := get_viewport().get_visible_rect().size * 0.5
	var hit: Npc = npcs.pick(cam, centre)
	var best: Npc = hit if hit and _aimable(hit) and hit.global_position.distance_to(p.global_position) <= reach \
			and _seen(npcs, p, hit) else null
	var critter: Npc = null                                # a grey under the crosshair: taken only if nothing else is
	if best and _critter(best):
		critter = best
		best = null
	if best == null:
		var from := cam.project_ray_origin(centre)
		var fwd := cam.project_ray_normal(centre)
		var best_ang := INF
		for i in npcs.active:
			var n: Npc = npcs.active[i]
			if not is_instance_valid(n) or not _aimable(n):
				continue
			var mid := n.global_position + Vector3(0, n.height * 0.5, 0)
			var to := mid - from
			var dist := to.length()
			if dist < 0.5 or dist > reach + 5.0:
				continue
			var ang := rad_to_deg(fwd.angle_to(to))
			var allow := maxf(2.5, rad_to_deg(atan2(maxf(0.6, n.height * 0.5), dist)))
			if ang <= allow and ang < best_ang and _seen(npcs, p, n):
				if _critter(n):
					if critter == null:
						critter = n
					continue
				best_ang = ang
				best = n
	if best == null:
		best = critter
	if best != _aim:
		_aim = best
		_aim_since = now
	var cur = npcs.target
	if _aim == null or (is_instance_valid(cur) and cur == _aim):
		return
	# a targeted keep door is held like any target: the reticle moves off it only on a full dwell (claude 2026-12-13,
	# frontier bugs: with the door "no target", a guard on the wall took it in 80 ms)
	var on_door := int(npcs.get("target_door") if "target_door" in npcs else 0) != 0
	if on_door and now - _aim_since < RETICLE_DWELL_MS:
		return
	if _critter(_aim):                                     # a critter: only when you keep looking at it
		if now - _aim_since >= CRITTER_DWELL_MS:
			_select_quiet(_aim)
		return
	if not is_instance_valid(cur) or not cur.state.alive or now - _aim_since >= RETICLE_DWELL_MS:
		_select_quiet(_aim)


## Not behind a wall (claude 2026-12-13, frontier bugs): the reticle took guards inside a keep through its walls, and
## then every blow and spell was "not in view". The same line of sight the server is told (ServerWorld.sees).
func _seen(npcs: NpcManager, p: Player, n: Npc) -> bool:
	if not npcs.has_method("sees"):
		return true
	return bool(npcs.call("sees", p.global_position, n.global_position))


## A grey critter (MonsterTiers' grey: flavour wildlife) - the reticle and soft targeting pass over it.
func _critter(n: Npc) -> bool:
	return n != null and is_instance_valid(n) and n.tier() == -3


## Ally targeting (owner 2026-11-01): while the Target Allies key is held (Left Ctrl) the reticle and the lock look for
## your own realm's people and pets instead of enemies - for heals and buffs. Locking on works the same.
func _ally_scan() -> bool:
	return Keybinds.held("ac_ally") and not _typing()


## Your realm's people (the server's bots and players come as NPCs with their realm) and pets, alive and targetable;
## not peaceful townsfolk (merchants, trainers).
func _ally(n: Npc) -> bool:
	if n == null or not is_instance_valid(n):
		return false
	var flags := int(n.spawn.get("flags", 0))
	return n.state.alive and not n.state.stealthed and int(n.spawn.get("realm", 0)) == PlayerData.realm_id() \
			and PlayerData.realm_id() != 0 and not (flags & Npc.FLAG_CANTTARGET) and not (flags & Npc.FLAG_PEACE)


func _aimable(n: Npc) -> bool:
	return _ally(n) if _ally_scan() else _hostile(n)


## What the reticle picks: monsters, and anyone of an enemy realm - the server's Midgard / Albion "players" (its
## bots, sent as NPCs with their realm) and enemy guards (owner 2026-10-28: Midgard bots in the Old Frontiers could
## only be Alt+clicked). Not your realm's people, not peaceful NPCs, nothing hidden or untargetable.
func _hostile(n: Npc) -> bool:
	var realm := int(n.spawn.get("realm", 0))
	var flags := int(n.spawn.get("flags", 0))
	return n.state.alive and not n.state.stealthed and (realm == 0 or realm != PlayerData.realm_id()) \
			and not (flags & Npc.FLAG_CANTTARGET) and not (flags & Npc.FLAG_PEACE)


# ---------------------------------------------------------------- lock on

func _locked() -> bool:
	if _lock == null:
		return false
	if not is_instance_valid(_lock) or not _lock.state.alive or not _lock.is_inside_tree():
		_lock = null
		return false
	return true


func _lock_press() -> void:
	_lock_down = true
	_lock_down_at = Time.get_ticks_msec()
	_lock_moved = false
	_lock_acc = 0.0
	_lock_was = _locked()
	if not _lock_was:
		var npcs: NpcManager = viewer.npcs if viewer else null
		var cur = npcs.target if npcs else null
		var pick: Npc = _aim if is_instance_valid(_aim) else null
		if pick == null and is_instance_valid(cur) and cur is Npc and (_hostile(cur as Npc) or _ally(cur as Npc)):
			pick = cur as Npc
		if pick == null:
			pick = _lock_candidates(_player()).front() if not _lock_candidates(_player()).is_empty() else null
		if pick:
			_set_lock(pick)


func _lock_release() -> void:
	_lock_down = false
	# a tap on a lock you already had lets go of it; a hold that picked another target keeps the new one
	if _lock_was and not _lock_moved and Time.get_ticks_msec() - _lock_down_at <= LOCK_TAP_MS * 3:
		_lock = null


func _set_lock(n: Npc) -> void:
	_lock = n
	_select_quiet(n)


## The targets worth locking: hostile, alive, within LOCK_MAX_M and in front of the camera - sorted nearest the middle.
func _lock_candidates(p: Player) -> Array:
	var out: Array = []
	var npcs: NpcManager = viewer.npcs if viewer else null
	if p == null or npcs == null or p.camera == null:
		return out
	var cam := p.camera
	var mid := get_viewport().get_visible_rect().size * 0.5
	for i in npcs.active:
		var n: Npc = npcs.active[i]
		if not is_instance_valid(n) or not _aimable(n):
			continue
		var at := n.global_position + Vector3(0, n.height * 0.6, 0)
		if at.distance_to(p.global_position) > LOCK_MAX_M or cam.is_position_behind(at):
			continue
		out.append(n)
	out.sort_custom(func(a, b): return cam.unproject_position(a.global_position).distance_to(mid) \
			< cam.unproject_position(b.global_position).distance_to(mid))
	return out


## Held + the mouse moved: the next target that way across the screen (wrapping round).
func _lock_cycle(dir: int) -> void:
	var p := _player()
	var c := _lock_candidates(p)
	if c.is_empty():
		return
	_lock_moved = true
	var cam := p.camera
	c.sort_custom(func(a, b): return cam.unproject_position(a.global_position).x < cam.unproject_position(b.global_position).x)
	var i := c.find(_lock) if _locked() else -1
	if i < 0:
		_set_lock(c[0])
		return
	_set_lock(c[(i + dir + c.size()) % c.size()])


## Locked on: you and the camera turn to it (smoothly); it lets go when it dies or gets too far.
func _lock_tick(p: Player, delta: float) -> void:
	if not _locked():
		p.lock_target = null
		return
	if _lock.global_position.distance_to(p.global_position) > LOCK_MAX_M:
		_lock = null
		p.lock_target = null
		return
	var npcs: NpcManager = viewer.npcs if viewer else null
	if npcs and npcs.target != _lock:
		if is_instance_valid(npcs.target) and npcs.target != _lock and npcs.target is Npc:
			_lock = npcs.target as Npc                     # (you picked another target by hand: the lock moves to it)
		else:
			_select_quiet(_lock)
	p.lock_target = _lock                                  # (the character faces it too: Player._lock_yaw)
	if p.camera == null:
		return
	var fwd := -p.camera.global_basis.z
	fwd.y = 0.0
	var to := _lock.global_position - p.global_position
	to.y = 0.0
	if fwd.length() < 0.01 or to.length() < 0.3:
		return
	var a := fwd.normalized().signed_angle_to(to.normalized(), Vector3.UP)
	p.cam_yaw += a * minf(1.0, delta * 10.0)


## Your spells' reaches (and nothing for melee): from the server's spell list (or the class data offline).
func _spell_ranges() -> Array:
	var now := Time.get_ticks_msec()
	if now < _ranges_at:
		return _ranges
	_ranges_at = now + 3000
	var seen := {}
	if Server.active:
		for line in Server.spell_lines:
			for sp in (line.spells as Array):
				var r := _spell_range(sp as Dictionary)
				if r > 0:
					seen[r] = true
	else:
		for line in ClassDb.spell_lines(PlayerData.class_id(), PlayerData.level, PlayerData.specs):
			for sid in line.spells:
				var r := int(ClassDb.spell(int(sid)).get("range", 0))
				if r > 0:
					seen[r] = true
	_ranges = seen.keys()
	return _ranges


static var _range_by_name := {}


static func _spell_range(sp: Dictionary) -> int:
	var nm := String(sp.get("name", ""))
	var s := ClassDb.spell(int(sp.get("id", 0)))
	if not s.is_empty() and String(s.get("name", "")) == nm:
		return int(s.get("range", 0))
	if _range_by_name.is_empty():
		for k in ClassDb._spells:
			var o: Dictionary = ClassDb._spells[k]
			var n := String(o.get("name", ""))
			if n != "" and not _range_by_name.has(n):
				_range_by_name[n] = int(o.get("range", 0))
	return int(_range_by_name.get(nm, 0))


## The lock's colour: green when every reach you have (spells; the bow too when it's out) gets there, yellow when some
## do, red when none do; white when you have none to measure.
func _lock_color(p: Player) -> Color:
	var reaches: Array = _spell_ranges().duplicate()
	if _ranged():
		reaches.append(_draw_reach if _draw_reach > 0 else 1500)
	if reaches.is_empty():
		return Color(1, 1, 1)
	var dist := _lock.global_position.distance_to(p.global_position) / 0.025
	var n := 0
	for r in reaches:
		if dist <= float(r):
			n += 1
	if n == reaches.size():
		return Color(0.35, 1.0, 0.4)
	if n == 0:
		return Color(1.0, 0.3, 0.25)
	return Color(1.0, 0.85, 0.25)


## The lock reticle: the crosshair grown four times over, its four lines now small see-through triangles pointing in at
## the target, breathing in and out.
func _draw_lock(p: Player, now: int) -> void:
	if p.camera == null:
		return
	var at := _lock.global_position + Vector3(0, _lock.height * 0.6, 0)
	if p.camera.is_position_behind(at):
		return
	var c := p.camera.unproject_position(at)
	var col := _lock_color(p)
	col.a = 0.6
	var r := 34.0 + 5.0 * sin(now * 0.006)
	for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		var side := Vector2(-d.y, d.x)
		var tip: Vector2 = c + d * (r - 11.0)
		var base: Vector2 = c + d * (r + 5.0)
		hud.draw_colored_polygon(PackedVector2Array([tip, base + side * 7.0, base - side * 7.0]), col)
	hud.draw_circle(c, 1.6, Color(col.r, col.g, col.b, 0.9))


## Target without the "You target [x]" chat line (the reticle changes targets often).
## A spell / ability is about to go to the server (Server.use_entry): what the reticle points at becomes the target
## at once (no dwell), and the character turns to the target - locked on or not (owner 2026-11-01: casters had to
## turn by hand). Not while the cursor is out (a click on a window) - then the target stays as it is.
func before_use(face := true) -> void:
	var p := _player()
	if p == null:
		return
	if not on:
		if face:
			p.face_lock()
		return
	var npcs: NpcManager = viewer.npcs if viewer else null
	if not _locked() and not p.action_cursor and is_instance_valid(_aim) and _aim.state.alive and npcs and npcs.target != _aim:
		_select_quiet(_aim)
	var t: Node3D = npcs.target if npcs and is_instance_valid(npcs.target) else null
	if t != null and t.global_position.distance_to(p.global_position) > LOCK_MAX_M:
		t = null
	if face:                                             # (only a spell cast at an enemy turns you: Server.use_entry)
		p.face_lock(t)


func _select_quiet(n: Npc) -> void:
	var npcs: NpcManager = viewer.npcs if viewer else null
	if npcs == null or not is_instance_valid(n) or not n.state.alive:
		return
	npcs.target = n
	if "target_object" in npcs:
		npcs.set("target_object", 0)
	if "target_door" in npcs:
		npcs.set("target_door", 0)                         # (the door's health no longer fills the new target's bar)
	PlayerData.set_target({"name": String(n.spawn.name), "level": n.state.level, "con_color": n.con_color(PlayerData.level),
			"health": n.state.health, "guild": String(n.spawn.get("guild", ""))})
	if Server.client:
		Server.client.call("Target", int(n.spawn.get("oid", 0)), 0x8000 | 0x6000)


# ---------------------------------------------------------------- the HUD and its layout

## The combat HUD's layout and the over-the-shoulder camera are kept per character (owner 2026-11-03: "Action
## Combat Camera: Positions and setting saved per character"): user://char_settings/<name>.cfg [action_hud] - a
## character without one starts from the shared settings.cfg. The camera's distance in action combat is kept there
## too, apart from the classic camera's.
var _layout_for := ""                  # the character whose layout is loaded
var ac_distance := -1.0                # the action camera's distance (-1: as the classic camera)
var _classic_distance := -1.0


func _char_name() -> String:
	return String(PlayerData.character.get("name", "")).to_lower()


func _layout_path() -> String:
	var n := _char_name()
	return "user://char_settings/%s.cfg" % n if n != "" else SETTINGS


func _load_layout() -> void:
	var g := ConfigFile.new()
	g.load(SETTINGS)
	cursor_toggle = bool(g.get_value("player", "ac_cursor_toggle", false))
	sheathe_after_kill = bool(g.get_value("player", "ac_sheathe_after_kill", false))
	var cfg := ConfigFile.new()
	_layout_for = _char_name()
	if cfg.load(_layout_path()) != OK or not cfg.has_section(SECTION):
		cfg = g                                            # (no layout of its own yet: the shared one)
	for part in PARTS:
		_show[part[0]] = bool(cfg.get_value(SECTION, "show_" + String(part[0]), not HIDDEN_BY_DEFAULT.has(part[0])))
	for id in DEFAULT_OFFSET:
		var v = cfg.get_value(SECTION, "at_" + String(id), DEFAULT_OFFSET[id])
		_offset[id] = v if v is Vector2 else DEFAULT_OFFSET[id]
	cam_side = float(cfg.get_value(SECTION, "cam_side", 0.3))
	cam_up = float(cfg.get_value(SECTION, "cam_up", 0.1))
	ac_distance = float(cfg.get_value(SECTION, "cam_distance", 1.25))
	var srv := String(Server.client_cfg.get(_char_name() + ":" + SECTION, "")) if Server.active else ""
	if srv != "":
		_apply_packed(srv)                                 # the server's copy goes with the character anywhere


## The layout in one short line for the server: v1;side;up;distance;shown parts (bits);lights x;y;flash x;y.
func _packed() -> String:
	var bits := 0
	for i in PARTS.size():
		if bool(_show.get(PARTS[i][0], true)):
			bits |= 1 << i
	var l: Vector2 = _offset.get("lights", DEFAULT_OFFSET.lights)
	var f: Vector2 = _offset.get("flash", DEFAULT_OFFSET.flash)
	return "v1;%.2f;%.2f;%.2f;%d;%d;%d;%d;%d" % [cam_side, cam_up, ac_distance, bits, l.x, l.y, f.x, f.y]


func _apply_packed(s: String) -> void:
	var f := s.split(";")
	if f.size() < 9 or f[0] != "v1":
		return
	cam_side = float(f[1])
	cam_up = float(f[2])
	ac_distance = float(f[3])
	var bits := int(f[4])
	for i in PARTS.size():
		_show[PARTS[i][0]] = (bits >> i) & 1 == 1
	_offset["lights"] = Vector2(float(f[5]), float(f[6]))
	_offset["flash"] = Vector2(float(f[7]), float(f[8]))


## The server's copy arrived (at login): it wins over this PC's.
func _server_cfg(key: String) -> void:
	if key != SECTION:
		return
	var s := String(Server.client_cfg.get(_char_name() + ":" + SECTION, ""))
	if s == "":
		return
	_apply_packed(s)
	_layout_for = _char_name()
	var p := _player()
	if on and p and ac_distance > 0.0:
		p.cam_distance = ac_distance
	_save_layout(false)


var _push_ticket := 0


func _save_layout(to_server := true) -> void:
	if on and _player():
		ac_distance = _player().cam_distance
	if to_server and Server.active and _char_name() != "":
		_push_ticket += 1                                  # (a slider drag: once it stops)
		var mine := _push_ticket
		get_tree().create_timer(1.0).timeout.connect(func():
			if mine == _push_ticket and Server.active:
				var v := _packed()
				if String(Server.client_cfg.get(_char_name() + ":" + SECTION, "")) != v:
					Server.store_cfg(SECTION, v))
	var path := _layout_path()
	if path != SETTINGS:
		DirAccess.make_dir_recursive_absolute("user://char_settings")
	var cfg := UiArt.load_settings() if path == SETTINGS else ConfigFile.new()
	if path != SETTINGS:
		cfg.load(path)
	for id in _show:
		cfg.set_value(SECTION, "show_" + String(id), bool(_show[id]))
	for id in _offset:
		cfg.set_value(SECTION, "at_" + String(id), _offset[id])
	cfg.set_value(SECTION, "cam_side", cam_side)
	cfg.set_value(SECTION, "cam_up", cam_up)
	cfg.set_value(SECTION, "cam_distance", ac_distance)
	if path == SETTINGS:
		UiArt.save_settings(cfg)
	else:
		cfg.save(path)


## Another character came in: its own layout and camera.
func _check_character() -> void:
	if _char_name() == _layout_for or _char_name() == "":
		return
	_load_layout()
	var p := _player()
	if on and p and ac_distance > 0.0:
		p.cam_distance = ac_distance


## The places are kept in pixels of a 1080-line screen, so a layout made on one screen lands the same on another;
## each part is kept on the screen whatever its place (owner 2026-12-18: nothing off the screen on other displays).
func _offset_k() -> float:
	return maxf(hud.size.y, 1.0) / 1080.0


func _part_rect(id: String) -> Rect2:
	var c := hud.size * 0.5 + (_offset.get(id, Vector2.ZERO) as Vector2) * _offset_k()
	var r := Rect2(c, Vector2.ZERO)
	match id:
		"lights":
			r = Rect2(c + Vector2(-129, 0), Vector2(258, 44))
		"flash":
			r = Rect2(c + Vector2(-150, -22), Vector2(300, 30))
	r.position = r.position.clamp(Vector2.ZERO, (hud.size - r.size).max(Vector2.ZERO))
	return r


func _set_editing(v: bool) -> void:
	if v == _editing:
		return
	_editing = v
	_drag = ""
	hud.mouse_filter = Control.MOUSE_FILTER_STOP if v else Control.MOUSE_FILTER_IGNORE
	if v:
		_build_panel()
	elif _panel:
		_panel.queue_free()
		_panel = null
		_save_layout()


func _build_panel() -> void:
	_panel = PanelContainer.new()
	_panel.position = Vector2(40, 140)
	var box := VBoxContainer.new()
	_panel.add_child(box)
	var title := Label.new()
	title.text = "COMBAT HUD - drag the boxes to move them"
	box.add_child(title)
	for part in PARTS:
		var cb := CheckBox.new()
		cb.text = String(part[1])
		cb.button_pressed = bool(_show.get(part[0], true))
		var id := String(part[0])
		cb.toggled.connect(func(on_: bool):
			_show[id] = on_
			_save_layout())
		box.add_child(cb)
	# the camera over your shoulder (action combat only): the crosshair off the back of your head
	for s in [["Camera: to the side", "cam_side", -1.5, 1.5], ["Camera: higher", "cam_up", -0.5, 1.2]]:
		var lab := Label.new()
		lab.text = String(s[0])
		box.add_child(lab)
		var sl := HSlider.new()
		sl.min_value = float(s[2])
		sl.max_value = float(s[3])
		sl.step = 0.05
		sl.value = float(get(String(s[1])))
		sl.custom_minimum_size = Vector2(220, 18)
		var key := String(s[1])
		sl.value_changed.connect(func(val: float):
			set(key, val)
			_save_layout())
		box.add_child(sl)
	var row := HBoxContainer.new()
	box.add_child(row)
	var reset := Button.new()
	reset.text = "Reset positions"
	reset.pressed.connect(func():
		for id in DEFAULT_OFFSET:
			_offset[id] = DEFAULT_OFFSET[id]
		_save_layout())
	row.add_child(reset)
	var done := Button.new()
	done.text = "Done"
	done.pressed.connect(func(): _set_editing(false))
	row.add_child(done)
	_layer.add_child(_panel)


func _hud_input(event: InputEvent) -> void:
	if not _editing:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_drag = ""
			for id in DEFAULT_OFFSET:
				if (String(id) == "lights" and row_shown) or String(id) == "flash":
					continue
				if _part_rect(String(id)).has_point(event.position):
					_drag = String(id)
					_drag_from = event.position - (_offset[id] as Vector2) * _offset_k()
					break
		else:
			if _drag != "":
				_save_layout()
			_drag = ""
		hud.accept_event()
	elif event is InputEventMouseMotion and _drag != "":
		_offset[_drag] = (event.position - _drag_from) / _offset_k()
		hud.accept_event()


func _draw_attacker_ring(w: Dictionary, now: int, font: Font) -> void:
	var p := _player()
	var n := _view(int(w.oid))
	if p == null or p.camera == null or n == null:
		return
	var total := maxf(1.0, float(int(w.end) - int(w.start)))
	var t := clampf((now - int(w.start)) / total, 0.0, 1.0)
	var left := int(w.end) - now
	var hot := left <= _press_window() and left > -60
	var kind := String(w.get("kind", "n"))
	var col := Color(1.0, 0.82, 0.3) if hot else Color(1.0, 0.3, 0.2, 0.9)
	if kind != "n" and KIND_COLOR.has(kind):
		col = Color(1.0, 1.0, 0.8) if hot else KIND_COLOR[kind]
	var wide := 2.0 if kind in ["n", "c"] else (6.0 if kind == "h" else 3.0)
	var head := n.global_position + Vector3(0, n.height * 0.65, 0)
	var size := hud.size
	var at := p.camera.unproject_position(head)
	var behind := p.camera.is_position_behind(head)
	if not behind and Rect2(Vector2(24, 24), size - Vector2(48, 48)).has_point(at):
		var dist := maxf(1.0, p.camera.global_position.distance_to(head))
		var scale := clampf(8.0 / dist, 0.45, 1.3)
		var rad := lerpf(64.0, 14.0, t) * scale
		hud.draw_arc(at, rad, 0.0, TAU, 48, col, (3.0 if hot else 2.0) + wide - 2.0)
		hud.draw_arc(at, 14.0 * scale, 0.0, TAU, 32, Color(1, 1, 1, 0.3), 1.0)
		if kind in ["s", "p"]:
			# a style: an ornate ring - diamonds turning on it as it closes (eight on a positional)
			var count := 8 if kind == "p" else 4
			var spin := t * PI
			for i in count:
				var a := spin + TAU * i / count
				var d := Vector2(cos(a), sin(a))
				var q := Vector2(-d.y, d.x)
				var c0 := at + d * rad
				var k := 6.0 * scale
				hud.draw_colored_polygon(PackedVector2Array([c0 + d * k, c0 + q * k * 0.55, c0 - d * k, c0 - q * k * 0.55]), col)
			hud.draw_arc(at, rad + 5.0 * scale, 0.0, TAU, 48, Color(col.r, col.g, col.b, 0.35), 1.0)
		elif kind == "h":
			# a heavy blow: a thick ember ring with a dark weight inside it and a still outer rim - it lands hard
			hud.draw_arc(at, rad - 4.0 * scale, 0.0, TAU, 48, Color(0.15, 0.05, 0.0, 0.55), 3.0)
			hud.draw_arc(at, 68.0 * scale, 0.0, TAU, 48, Color(col.r, col.g, col.b, 0.3), 2.0)
		return
	# off screen: an arrow on the edge, pointing at it
	var centre := size * 0.5
	var dir := (at - centre) * (-1.0 if behind else 1.0)
	if dir.length() < 1.0:
		dir = Vector2(0, 1)
	dir = dir.normalized()
	var reach := minf(size.x, size.y) * 0.42
	var tip := centre + dir * reach
	var side := Vector2(-dir.y, dir.x)
	var grow := lerpf(10.0, 18.0, t)
	hud.draw_colored_polygon(PackedVector2Array([tip + dir * grow, tip - dir * grow * 0.4 + side * grow * 0.7,
			tip - dir * grow * 0.4 - side * grow * 0.7]), col)


var _modern: Node = null
var _modern_at := 0

## A class's own marks (echoes, ogham, brands, embers, chambers, a decree) stand as a crown over the health orb (Ryan, 25 Dec 2026:
## "I'd like all of the new UI elements for the classes to be put on top (above) of the health orb rather than the reticle"),
## as big as the HUD is and wherever EDIT UI has the orb. All of them are drawn from the orb's centre, in its own units;
## without the modern HUD they are where they were, in a row under the crosshair.
const CROWN_R := 72.0                        # (the orb's setting ends at 60)
var _crown := false
var _marks_ui: Control = null
var _mc: CanvasItem = null                   # the canvas they are being drawn on
var _crown_words := false                    # there is room over the crown for a word (else it goes to its right)


func _find_modern() -> void:
	if (_modern == null or not is_instance_valid(_modern)) and Time.get_ticks_msec() > _modern_at:
		_modern_at = Time.get_ticks_msec() + 2000
		_modern = null
		var v = get_tree().current_scene
		var ui = v.get("ui") if v else null
		if ui is Node:
			for x in (ui as Node).find_children("*", "Control", true, false):
				if x.get("target_win") is Control and x.get("orb") is Control:
					_modern = x
					break


## Each frame: the marks have a canvas of their own among the HUD's pieces (over the orb and your target's window, under the
## windows you open), drawn whichever way you fight.
func _step_marks() -> void:
	_find_modern()
	if _modern == null or not is_instance_valid(_modern):
		return
	if _marks_ui == null or not is_instance_valid(_marks_ui):
		_marks_ui = Control.new()
		_marks_ui.name = "ClassMarks"
		_marks_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_marks_ui.draw.connect(_draw_marks)
		_modern.add_child(_marks_ui)
	_marks_ui.queue_redraw()


func _draw_marks() -> void:
	_mc = _marks_ui
	_crown = true
	_crown_words = true
	var orb = _modern.get("orb") if _modern and is_instance_valid(_modern) else null
	var stand = orb.get("stand") if orb is Control else null
	if _player() == null or not (stand is Control) or not (stand as Control).is_visible_in_tree():
		return
	var inv := _marks_ui.get_global_transform_with_canvas().affine_inverse()
	var xf: Transform2D = inv * (stand as Control).get_global_transform_with_canvas()
	var at: Vector2 = xf * (stand.orb_centre() as Vector2)
	var k := xf.get_scale().x
	var w = _modern.get("target_win")
	if w is Control and (not w.has_method("shown") or w.shown()):       # (whether it shows now or not: a word that jumps about is worse)
		var box: Rect2 = (inv * (w as Control).get_global_transform_with_canvas()) * Rect2(Vector2.ZERO, Vector2(w.size.x, 40.0))
		_crown_words = not box.intersects(Rect2(at + Vector2(-60, -CROWN_R - 32) * k, Vector2(120, 22) * k))
	_mc.draw_set_transform(at, 0.0, Vector2(k, k))
	_draw_each()


## (no modern HUD: a row under the crosshair, on the action HUD's own canvas)
func _draw_marks_row(c: Vector2) -> void:
	if _modern and is_instance_valid(_modern) and (_modern as CanvasItem).visible:
		return
	_mc = hud
	_crown = false
	hud.draw_set_transform(c + Vector2(0, 46.0))
	_draw_each()
	hud.draw_set_transform(Vector2.ZERO)


func _draw_each() -> void:
	_draw_echoes()
	_draw_geis()
	_draw_brand()
	_draw_decree()
	_draw_hammer()
	_draw_chambers()


## A mark's place, `x` along the row from its middle: round the crown, or straight.
func _mark(x: float, out := 0.0) -> Vector2:
	return Vector2.from_angle(-PI * 0.5 + x / CROWN_R) * (CROWN_R + out) if _crown else Vector2(x, -out)


## The row's own line from `x0` to `x1`.
func _mark_line(x0: float, x1: float, col: Color, th: float, out := 0.0, tip := 0.0) -> void:
	var pts := PackedVector2Array()
	for i in 13:
		pts.append(_mark(lerpf(x0, x1, i / 12.0), out + tip * i / 12.0))
	_mc.draw_polyline(pts, col, th, true)


## A word for the row (`half` its half width): over the crown, or to the right of it where your target's window is over it.
func _mark_word(text: String, col: Color, half: float, size := 10, lift := 0.0) -> void:
	var font := UiArt.font()
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var at := Vector2(-tw * 0.5, -CROWN_R - 19.0 - lift) if _crown else Vector2(-tw * 0.5, 34.0)
	if _crown and not _crown_words:
		at = _mark(half) + Vector2(17.0, 3.0)
	_mc.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, Color(0, 0, 0, 0.75))
	_mc.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


## A Geisbound's vow (Geasa.cs): a stem of ogham over the orb, a stroke cut on it for each it has kept.
func _draw_geis() -> void:
	var v = get_tree().current_scene
	var w = v.get("npcs") if v else null
	var g: Dictionary = w.get("geis") if w and w.get("geis") is Dictionary else {}
	var state := int(g.get("state", 0))
	if g.is_empty() or (int(g.vows) == 0 and state != 3):
		return
	var now := Time.get_ticks_msec()
	var beat := 0.5 + 0.5 * sin(now * 0.012)
	var col := Color(0.98, 0.86, 0.5)
	if state == 2:
		col = Color(1.0, 0.35, 0.2).lerp(Color(1.0, 0.8, 0.5), beat)
	elif state == 3:
		col = Color(0.62, 0.3, 0.28)
	elif state == 4:
		col = Color(1.0, 0.42, 0.16).lerp(Color(1.0, 0.85, 0.4), beat)
	elif state == 0:
		col.a = 0.55
	var half := 44.0
	for pass_i in 2:                                     # (a dark edge under it: it reads on snow and on night)
		var k := Color(0, 0, 0, 0.55 * col.a) if pass_i == 0 else col
		var th := 4.0 if pass_i == 0 else 2.0
		if state == 3:                                   # broken in two
			_mark_line(-half, -5.0, k, th, -3.0, 6.0)
			_mark_line(5.0, half, k, th, -3.0, 6.0)
			continue
		_mark_line(-half, half, k, th)
		for i in 5:
			var x := (i - 2) * 16.0
			if i < int(g.strokes):
				_mc.draw_line(_mark(x + 3, 10), _mark(x - 3, -10), k, th + 1.0, true)
			elif pass_i == 1:
				_mc.draw_circle(_mark(x), 1.6, Color(col, 0.6 * col.a))
	var names := []
	for q in [[1, "FORD"], [2, "FOE"], [4, "FACE"], [8, "HAND"]]:
		if int(g.vows) & int(q[0]):
			names.append(q[1])
	var text: String = "RUIN" if state == 3 else "RIASTRAD" if state == 4 else " \u00b7 ".join(names)
	_mark_word(text, col, half)


const BladeLight := preload("res://game/combat/blade_light.gd")

## A Caliburn's blade (Brands.cs): a stone for each slot it has, in the order they come round - its magic's colour, a point under
## it for each blow left - and the one next up bigger, with its name and, under the mantle, how it guards you.
func _draw_brand() -> void:
	var v = get_tree().current_scene
	var w = v.get("npcs") if v else null
	var br = w.get("brand") if w else null
	if not (br is Dictionary) or not br.has("slots"):
		return
	var slots: Array = br.slots
	var next := int(br.next)
	var p := _player()
	if next < 0 and not bool(br.mantle) and (p == null or not p.in_combat):
		return                                               # (a bare blade at peace says nothing)
	var step := 27.0
	var x0 := -step * (slots.size() - 1) * 0.5
	var pop := clampf(1.0 - (Time.get_ticks_msec() - int(br.get("turned", 0))) / 180.0, 0.0, 1.0)
	var out := 7.0 if _crown else 0.0                       # (room under the stones for the points of light)
	_mark_line(x0 - 16, -x0 + 16, Color(0, 0, 0, 0.45), 4.0, out)
	_mark_line(x0 - 15, -x0 + 15, Color(0.9, 0.84, 0.66, 0.7), 1.6, out)
	for i in slots.size():
		var left := int(slots[i][1])
		var up: bool = i == next
		var at := _mark(x0 + step * i, out)
		var r := (10.0 + 5.0 * pop) if up else 7.5
		var col: Color = BladeLight.COLORS[clampi(int(slots[i][0]), 0, 6)] if left > 0 else Color(0.05, 0.05, 0.06)
		var gem := PackedVector2Array([at + Vector2(0, -r * 1.2), at + Vector2(r, 0), at + Vector2(0, r * 1.2), at + Vector2(-r, 0)])
		if up:
			_mc.draw_circle(at, r * 1.7, Color(col, 0.16 + 0.2 * pop))
			_mc.draw_circle(at, r * 1.3, Color(col, 0.2))
		_mc.draw_colored_polygon(gem, Color(col, 0.95 if left > 0 else 0.5))
		if left > 0:                                           # (a cut face catches the light)
			_mc.draw_colored_polygon(PackedVector2Array([gem[0], gem[3], at]), Color(1, 1, 1, 0.28))
		gem.append(gem[0])
		_mc.draw_polyline(gem, Color(1, 0.97, 0.88, 0.95) if up else Color(0.9, 0.84, 0.66, 0.75 if left > 0 else 0.45), 1.8 if up else 1.2, true)
		for k in 2:
			var dot := _mark(x0 + step * i - 3.5 + 7.0 * k, out - r * 1.2 - 4.5)
			_mc.draw_circle(dot, 2.6, Color(0, 0, 0, 0.6))
			if k < left:
				_mc.draw_circle(dot, 1.9, col.lerp(Color.WHITE, 0.35))
	if next < 0:
		return
	var m := clampi(int(slots[next][0]), 1, 6)
	var text: String = BladeLight.NAMES[m] + (" \u00b7 " + String(BladeLight.WARDS[m]) if bool(br.mantle) else "")
	_mark_word(text, (BladeLight.COLORS[m] as Color).lerp(Color.WHITE, 0.45), -x0 + 10.0, 10, out)


## A Hammer-Heir's iron (Hammers.cs): five embers, one for each fist that landed; the hammer itself over them while it is thrown.
func _draw_hammer() -> void:
	var v = get_tree().current_scene
	var w = v.get("npcs") if v else null
	var hm = w.get("hammer") if w else null
	if not (hm is Dictionary) or hm.is_empty() or not (bool(hm.out) or int(hm.heat) > 0 or bool(hm.white)):
		return
	var heat := int(hm.heat)
	var step := 17.0
	var pop := clampf(1.0 - (Time.get_ticks_msec() - int(hm.get("at", 0))) / 200.0, 0.0, 1.0)
	var hot: Array = [Color(1.0, 0.36, 0.08), Color(1.0, 0.42, 0.1), Color(1.0, 0.5, 0.14), Color(1.0, 0.62, 0.24), Color(1.0, 0.88, 0.62)]
	for i in 5:
		var at := _mark((i - 2) * step)
		var on := i < heat
		var r := (6.4 + (3.0 * pop if i == heat - 1 else 0.0)) if on else 4.6
		if on:
			_mc.draw_circle(at, r * 2.0, Color(hot[i], 0.16 + 0.25 * pop))
		var gem := PackedVector2Array([at + Vector2(0, -r * 1.35), at + Vector2(r, 0), at + Vector2(0, r * 1.1), at + Vector2(-r, 0)])
		_mc.draw_colored_polygon(gem, hot[heat - 1] if on else Color(0.05, 0.05, 0.06, 0.55))
		gem.append(gem[0])
		_mc.draw_polyline(gem, Color(1, 0.95, 0.85, 0.9) if on else Color(0.9, 0.84, 0.66, 0.45), 1.2, true)
	var text := "WHITE HEAT" if bool(hm.white) else "THROW: CALL IT HOME" if bool(hm.out) and heat >= 5 else ""
	if text != "":
		_mark_word(text, Color(1.0, 0.85, 0.6), step * 2.0 + 4.0)


## An omen's sign: a blade falling (it strikes), a star (it casts), an arrow away (it flees).
func _omen_sign(at: Vector2, omen: int, r: float, col: Color) -> void:
	match omen:
		1:
			_mc.draw_line(at + Vector2(r, -r), at + Vector2(-r * 0.8, r * 0.8), col, 2.0, true)
			_mc.draw_line(at + Vector2(r * 0.75, -r * 0.05), at + Vector2(r * 0.05, -r * 0.75), col, 1.6, true)
		2:
			for i in 4:
				var d := Vector2.from_angle(PI * 0.25 * i) * r * (1.0 if i % 2 == 0 else 0.6)
				_mc.draw_line(at - d, at + d, col, 1.6, true)
		3:
			_mc.draw_line(at + Vector2(-r, 0), at + Vector2(r, 0), col, 1.8, true)
			_mc.draw_line(at + Vector2(r, 0), at + Vector2(r * 0.25, -r * 0.65), col, 1.8, true)
			_mc.draw_line(at + Vector2(r, 0), at + Vector2(r * 0.25, r * 0.65), col, 1.8, true)


## A Warlock's chambers (Chambers.cs): one place each, the hex by its colour and its omen drawn in it; it blazes while its omen is
## true of your foe - that is when to loose it. To the left, the omen the next one will wait for.
func _draw_chambers() -> void:
	var v = get_tree().current_scene
	var w = v.get("npcs") if v else null
	var k = w.get("chambers") if w else null
	if not (k is Dictionary) or not k.has("held"):
		return
	var held: Array = k.held
	var p := _player()
	if held.is_empty() and (p == null or not p.in_combat):
		return
	var Hex = preload("res://game/combat/hex_fx.gd")
	var most := maxi(int(k.most), held.size())
	var mask := int(k.mask)
	var step := 32.0
	var x0 := -step * (most - 1) * 0.5
	var t := Time.get_ticks_msec()
	var lit := clampf(1.0 - (t - int(k.get("lit", 0))) / 260.0, 0.0, 1.0)
	var told := ""
	for i in most:
		var at := _mark(x0 + step * i)
		var full := i < held.size()
		var is_true := full and (mask & (1 << i)) != 0
		var col: Color = Hex.COLORS[clampi(int(held[i][0]), 0, 5)] if full else Color(0.05, 0.05, 0.07)
		var r := 11.0 + (3.0 + 5.0 * lit if is_true else 0.0)
		if is_true:
			told = "IT " + String(Hex.OMENS[clampi(int(held[i][1]), 0, 3)])
			_mc.draw_circle(at, r * 1.9, Color(1.0, 0.86, 0.45, 0.16 + 0.3 * lit + 0.06 * sin(t * 0.02)))
		_mc.draw_circle(at, r + 2.5, Color(0, 0, 0, 0.5))
		_mc.draw_circle(at, r, Color(col.darkened(0.45), 0.92 if full else 0.45))
		if full:
			_mc.draw_circle(at + Vector2(-r * 0.25, -r * 0.3), r * 0.5, Color(col.lightened(0.2), 0.35))
			_omen_sign(at, int(held[i][1]), r * 0.55, Color.WHITE if is_true else col.lerp(Color.WHITE, 0.55))
		_mc.draw_arc(at, r + 1.0, 0.0, TAU, 28, Color(1.0, 0.86, 0.45) if is_true else Color(0.9, 0.84, 0.66, 0.75 if full else 0.4), 2.4 if is_true else 1.3, true)
	var nx := _mark(x0 - step * 0.86)
	_omen_sign(nx, int(k.next), 5.5, Color(0.74, 0.62, 1.0, 0.95))
	_mc.draw_arc(nx, 9.0, 0.0, TAU, 22, Color(0.62, 0.45, 1.0, 0.6), 1.0, true)
	if told != "":
		_mark_word(told, Color(1.0, 0.88, 0.5), -x0 + 12.0, 11)


## A Banneret's decree that stands (Banneret.cs): a small pennon in its colour with its name.
func _draw_decree() -> void:
	var v = get_tree().current_scene
	var w = v.get("npcs") if v else null
	var which := int(w.get("decree")) if w and w.get("decree") != null else 0
	if which <= 0:
		return
	var Court = w.CourtFx
	var col: Color = Court.DECREE_COLORS[clampi(which, 0, 3)]
	var font := UiArt.font()
	var text: String = Court.DECREES[clampi(which, 0, 3)]
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
	var y := -CROWN_R if _crown else 0.0
	var x := -(tw + 26.0) * 0.5
	var t := Time.get_ticks_msec() / 1000.0
	var top := PackedVector2Array()
	var low := PackedVector2Array()
	for i in 6:                                              # (it stirs)
		var k := i / 5.0
		var s := sin(t * 4.0 - k * 4.0) * 1.6 * k
		top.append(Vector2(x + 2.0 + 17.0 * k, y - 9.0 + s))
		low.append(Vector2(x + 2.0 + 17.0 * k - (4.0 if i == 5 else 0.0), y + 1.0 + s * 0.8))
	var flag := top.duplicate()
	flag.append(Vector2(x + 14.0, y - 4.0))                  # (the swallow's tail)
	for i in range(5, -1, -1):
		flag.append(low[i])
	_mc.draw_line(Vector2(x, y - 13.0), Vector2(x, y + 10.0), Color(0, 0, 0, 0.6), 4.0, true)
	_mc.draw_line(Vector2(x, y - 12.0), Vector2(x, y + 9.0), Color(0.9, 0.84, 0.66), 1.8, true)
	_mc.draw_circle(Vector2(x, y - 13.0), 2.4, Color(1.0, 0.8, 0.36))
	for i in 5:
		_mc.draw_colored_polygon(PackedVector2Array([top[i], top[i + 1], low[i + 1], low[i]]), Color(col.darkened(0.15 if i % 2 else 0.0), 0.95))
	var at := Vector2(x + 26.0, y + 1.0)
	_mc.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, 3, Color(0, 0, 0, 0.6))
	_mc.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, col.lerp(Color.WHITE, 0.45))


var _ford: Decal = null

## The ford a Geisbound swore not to leave: its edge on the ground.
func _step_ford() -> void:
	var v = get_tree().current_scene
	var w = v.get("npcs") if v else null
	var g: Dictionary = w.get("geis") if w and w.get("geis") is Dictionary else {}
	if g.is_empty() or float(g.get("r", 0.0)) <= 0.0 or not g.has("at"):
		if _ford and is_instance_valid(_ford):
			_ford.queue_free()
		_ford = null
		return
	if _ford == null or not is_instance_valid(_ford):
		_ford = _area_decal(_area_texture("ring", 360), float(g.r), Color(0.98, 0.86, 0.5), 0.6, 1.2)
		v.add_child(_ford)
	_ford.global_position = g.at
	var out := int(g.state) == 2
	_ford.modulate = Color(1.0, 0.3, 0.15) if out else Color(0.98, 0.86, 0.5)
	_ford.emission_energy = 2.4 + 1.6 * sin(Time.get_ticks_msec() * 0.014) if out else 0.7 + 0.12 * int(g.strokes)


## A Veilblade's echoes: a small diamond for each it can have, over the orb - lit when there (ServerWorld "#ECHOES").
func _draw_echoes() -> void:
	var v = get_tree().current_scene
	var w = v.get("npcs") if v else null
	var most: int = int(w.get("echo_max")) if w and w.get("echo_max") != null else 0
	if most <= 0:
		return
	for i in most:
		var at := _mark((i - (most - 1) * 0.5) * 17.0)
		var lit: bool = i < int(w.echo_count)
		var d := PackedVector2Array([at + Vector2(0, -7), at + Vector2(5, 0), at + Vector2(0, 7), at + Vector2(-5, 0)])
		_mc.draw_colored_polygon(d, Color(0.72, 0.95, 0.88, 0.95) if lit else Color(0, 0, 0, 0.35))
		d.append(d[0])
		_mc.draw_polyline(d, Color(1, 1, 1, 0.9) if lit else Color(0.75, 0.9, 0.86, 0.5), 1.2, true)


func _draw_hud() -> void:
	var p := _player()
	if p == null or not on:
		return
	var now := Time.get_ticks_msec()
	var c := hud.size * 0.5
	var font := ThemeDB.fallback_font
	if _locked() and not _editing:
		_draw_lock(p, now)
	elif _show.get("crosshair", true) and (not p.action_cursor or _editing):
		var cross := Color(1, 1, 1, 0.85)
		if is_instance_valid(_aim):
			cross = Color(0.35, 1.0, 0.45, 0.95) if _ally(_aim) else Color(1.0, 0.35, 0.3, 0.95)
		hud.draw_circle(c, 1.6, cross)
		for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
			hud.draw_line(c + d * 6.0, c + d * 12.0, cross, 1.5)
	_draw_marks_row(c)
	# the controller's style button held for the sweep: the same ring as a power attack
	var sweep: float = Pad.charge_of("style_aoe") if _drawn() else -1.0
	if _show.get("charge", true) and sweep >= 0.0:
		hud.draw_arc(c, 16.0, -PI * 0.5, -PI * 0.5 + TAU * sweep, 40,
				Color(1.0, 0.82, 0.3) if sweep >= 1.0 else Color(1, 1, 1, 0.7), 2.5 if sweep >= 1.0 else 2.0)
	# a held attack charging toward the anytime style
	elif _show.get("charge", true) and _atk_down and (_anytime_ready() or _counter_ready()):
		var f := clampf((now - _atk_at) / (HOLD_S * 1000.0), 0.0, 1.0)
		hud.draw_arc(c, 16.0, -PI * 0.5, -PI * 0.5 + TAU * f, 40,
				Color(1.0, 0.82, 0.3) if f >= 1.0 else Color(1, 1, 1, 0.7), 2.5 if f >= 1.0 else 2.0)
	elif _show.get("charge", true) and _atk_down and _has_anytime and now < _style_at:
		# held before the power attack can go: a dim ring fills toward it (gold above once the style is ready)
		var r := clampf(float(now - _atk_at) / float(maxi(1, _style_at - _atk_at)), 0.0, 1.0)
		hud.draw_arc(c, 16.0, 0.0, TAU, 40, Color(0, 0, 0, 0.3), 2.0)
		hud.draw_arc(c, 16.0, -PI * 0.5, -PI * 0.5 + TAU * r, 40, Color(1, 1, 1, 0.45), 2.0)
	# the bow's draw: a ring filling around the crosshair through its stages - white to the quick point (a quick shot
	# can go), pale blue to the full draw (a standard shot), gold for the critical, then red as it overdraws; a basic
	# pulling shot (no bow spec) and a moving shot stop at their last stage
	if _drawing and _show.get("draw", true):
		var held := now - _draw_at
		var full := float(_draw_full) if _draw_full > 0 else 1.0e9
		var quick := float(_draw_quick) if _draw_quick > 0 else full
		var crit := float(_draw_crit_ms) if _draw_crit_ms > 0 else -1.0
		var over := float(_draw_over_ms) if _draw_over_ms > 0 else -1.0
		var r := 26.0
		var stage := ""
		hud.draw_arc(c, r, 0.0, TAU, 48, Color(0, 0, 0, 0.35), 4.0)
		if _draw_kind == "basic":
			var fb := clampf(held / quick, 0.0, 1.0)
			if held < quick:
				hud.draw_arc(c, r, -PI * 0.5, -PI * 0.5 + TAU * fb, 48, Color(1, 1, 1, 0.85), 3.0)
			else:
				hud.draw_arc(c, r, 0.0, TAU, 48, Color(0.85, 0.95, 1.0), 3.5)
				stage = "READY"
		elif held < quick:
			hud.draw_arc(c, r, -PI * 0.5, -PI * 0.5 + TAU * clampf(held / full, 0.0, 1.0), 48, Color(1, 1, 1, 0.55), 3.0)
		elif held < full:
			hud.draw_arc(c, r, -PI * 0.5, -PI * 0.5 + TAU * clampf(held / full, 0.0, 1.0), 48, Color(0.75, 0.9, 1.0, 0.95), 3.0)
			stage = "QUICK"
		elif (over < 0.0 or held < over) and not _overdraw and (crit < 0.0 or held < crit):
			hud.draw_arc(c, r, 0.0, TAU, 48, Color(0.85, 0.95, 1.0), 3.5)
			if crit > 0.0:
				hud.draw_arc(c, r + 6.0, -PI * 0.5, -PI * 0.5 + TAU * clampf((held - full) / (crit - full), 0.0, 1.0), 48,
						Color(1.0, 0.82, 0.3, 0.8), 2.0)
			stage = "STANDARD"
		elif (over < 0.0 or held < over) and not _overdraw:
			hud.draw_arc(c, r, 0.0, TAU, 48, Color(1.0, 0.82, 0.3), 3.5)          # the critical stage: loose now
			stage = "CRITICAL"
		else:
			var o := clampf((held - over) / 2500.0, 0.0, 1.0)
			var pulse := 0.6 + 0.4 * sin(now * 0.02)
			hud.draw_arc(c, r, 0.0, TAU, 48, Color(1.0, 0.82 * (1.0 - o), 0.3 * (1.0 - o), pulse), 3.5 + 2.0 * o)
			hud.draw_arc(c, r + 6.0, -PI * 0.5, -PI * 0.5 + TAU * o, 48, Color(1.0, 0.2, 0.15, 0.9), 2.5)
			stage = "OVERDRAW"
		if _draw_move:
			stage = ("MOVING " + stage).strip_edges()
		if stage != "":
			hud.draw_string(font, c + Vector2(-60, r + 22.0), stage, HORIZONTAL_ALIGNMENT_CENTER, 120.0, 11,
					Color(1.0, 0.85, 0.35, 0.9) if stage.ends_with("CRITICAL") else Color(0.9, 0.95, 1.0, 0.9))
		# out of the bow's reach (the server's own range: the bow's type, Archery Range, the arrows, height): said here
		var tgt = viewer.npcs.target if viewer and viewer.npcs else null
		if _draw_reach > 0 and is_instance_valid(tgt):
			var tn := tgt as Node3D
			var dist := Vector2(tn.global_position.x - p.global_position.x, tn.global_position.z - p.global_position.z).length() / 0.025
			var reach := _draw_reach + (p.global_position.y - tn.global_position.y) / 0.025 / 2.0
			if dist > reach:
				hud.draw_string(font, c + Vector2(-80, r + 36.0), "OUT OF RANGE  %d / %d" % [roundi(dist), roundi(reach)],
						HORIZONTAL_ALIGNMENT_CENTER, 160.0, 11, Color(1.0, 0.4, 0.3, 0.95))
	# the swing timer: the arc under the crosshair empties as your weapon recovers - grey until a plain swing can go,
	# then white (a swing now lands for part of its damage) until it's whole (full damage, styles ready)
	if _show.get("timer", true) and now < _timer_until:
		var r := float(_timer_until - now) / float(_timer_len)
		var col := Color(0.6, 0.6, 0.6, 0.35) if now < _quick_at else Color(1, 1, 1, 0.6)
		hud.draw_arc(c, 24.0, PI * 0.5 - PI * 0.35 * r, PI * 0.5 + PI * 0.35 * r, 24, col, 2.0)
	# monsters winding up a blow at you: a ring closing in on each of them (an arrow at the screen's edge when one is
	# off screen or behind you) - gold while a parry would catch it
	if _show.get("windup", true):
		for w in _windups:
			_draw_attacker_ring(w, now, font)
		for oid in _guards:
			_draw_guard(int(oid), _guards[oid], now)
	if _show.get("windup_cross", false):
		for w in _windups:
			var total := maxf(1.0, float(int(w.end) - int(w.start)))
			var t := clampf((now - int(w.start)) / total, 0.0, 1.0)
			var left := int(w.end) - now
			var hot := left <= _press_window() and left > -60
			var rad := lerpf(78.0, 20.0, t)
			hud.draw_arc(c, rad, 0.0, TAU, 56, Color(1.0, 0.82, 0.3) if hot else Color(1.0, 0.3, 0.2, 0.85), 3.0 if hot else 2.0)
		if not _windups.is_empty():
			hud.draw_arc(c, 20.0, 0.0, TAU, 40, Color(1, 1, 1, 0.25), 1.0)
	# the ready lights
	if _ranged() and not _editing:
		if _show.get("lights", true):
			var ar := _part_rect("lights")
			var q := int(Server.get("active_quiver"))
			var e: Dictionary = PlayerData.entry(13 + q) if q > 0 else {}
			var it: Dictionary = PlayerData.item_at(13 + q) if q > 0 else {}
			var txt := "NO ARROWS SELECTED (CTRL+Q)" if it.is_empty() else "%s  x%d   [%d/4]" % [String(it.get("name", "")).to_upper(), int(e.get("count", 1)), q]
			hud.draw_string(font, ar.position + Vector2(0, 15), txt, HORIZONTAL_ALIGNMENT_CENTER, ar.size.x, 12,
					Color(1.0, 0.45, 0.35) if it.is_empty() else Color(0.9, 0.9, 0.85, 0.9))
	elif (_show.get("lights", true) or _editing) and not row_shown:
		var lr := _part_rect("lights")
		var names := [["ac_position", "POSITION", Color(0.45, 0.85, 1.0)], ["ac_reactive", "REACTIVE", Color(1.0, 0.8, 0.3)],
				["ac_chain", "CHAIN", Color(0.8, 0.55, 1.0)]]
		var w := 86.0
		var dim := 1.0 if _show.get("lights", true) else 0.35
		for i in names.size():
			var lit := _ready.length() > i and _ready[i] == "1"
			var col: Color = names[i][2] if lit else Color(0.6, 0.6, 0.6, 0.35)
			col.a *= dim
			var rect := Rect2(lr.position + Vector2(i * w + 4.0, 0), Vector2(w - 8.0, 20.0))
			hud.draw_rect(rect, Color(0, 0, 0, (0.45 if lit else 0.25) * dim))
			hud.draw_rect(rect, col, false, 1.5)
			var keys: Array = Keybinds.bindings.get(String(names[i][0]), [])
			var label := "%s %s" % [String(keys[0]), String(names[i][1])] if keys.size() > 0 else String(names[i][1])
			hud.draw_string(font, rect.position + Vector2(0, 15), label, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 12, col)
		if (_ready.length() > 3 and _ready[3] == "1") or _editing:
			hud.draw_string(font, lr.position + Vector2(69, 38), "HOLD: ANYTIME", HORIZONTAL_ALIGNMENT_CENTER, 120.0, 11,
					Color(1, 1, 1, 0.55 * dim))
		if _bag_used() and not _editing:                    # the poison set on its way to your weapons
			var bag: Dictionary = Server.poison_bag
			var set_i := int(bag.get("set", 0))
			var sl: Array = bag.get("slots", [])
			var a_name := String(sl[set_i * 2].get("name", "-")) if sl.size() > set_i * 2 else "-"
			var b_name := String(sl[set_i * 2 + 1].get("name", "-")) if sl.size() > set_i * 2 + 1 else "-"
			hud.draw_string(font, lr.position + Vector2(0, 54), "POISONS %d: %s / %s" % [set_i + 1,
					a_name if a_name != "" else "-", b_name if b_name != "" else "-"], HORIZONTAL_ALIGNMENT_CENTER, lr.size.x, 10,
					Color(0.6, 0.95, 0.5, 0.8 * dim))
	# (the defense text that was drawn here is your own combat text now: _flash)
	if _editing:
		for id in DEFAULT_OFFSET:
			if (String(id) == "lights" and row_shown) or String(id) == "flash":
				continue                                   # (the style lights are the bars' buttons, the defense text your combat text)
			var r := _part_rect(String(id))
			hud.draw_rect(r, Color(1, 1, 1, 0.7 if _drag == id else 0.35), false, 1.0)
