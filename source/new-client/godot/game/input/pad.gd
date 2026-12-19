extends Node
## Autoload "Pad": an Xbox-style gamepad (owner 2026-11-10: "a first pass at controller support ... only usable in
## action combat mode ... movement, menus and basic combat ... emulate WoW Forever's control scheme"). The pad and the
## mouse / keyboard take turns: the first stick push or button makes the pad the active device (its bar replaces the
## quickbars, the mouse pointer becomes a pad-driven one), the first real mouse move or key gives control back.
##
## In the world (Action Combat on - the first button turns it on) every button is a binding (Options > CONTROLS >
## CONTROLLER, owner 2026-11-10: "controller customization ... holding a button be a selectable input"): an input is a
## button, optionally with LB / RB / both held ("rb+x"), optionally held ("b:hold" - its plain binding then goes when
## you let go before HOLD_MS). Sticks: left moves (how far it's pushed is how fast you go), right looks. The defaults
## (DEFAULTS) are listed in the bindings page.
## With a window open (or the Alt cursor) the pad works the interface (owner 2026-11-10: "the cursor moving between each
## element you can interact with (indicated by highlighting that element) and then having the controls on the bottom of
## that UI element that tell you what you can do"): the d-pad jumps between the things you can use, the left stick moves
## the pointer freely, the one under it is framed with its tooltip, and a strip under its window lists what A / X / Y / B
## do there (an element may say itself: pad_actions(); otherwise A clicks, X right-clicks, Y picks it up to move, B
## closes). Carrying something, hold LB / RB / both and press a bar button to drop it on that controller slot.

signal active_changed(on: bool)
signal layer_changed(layer: int)
signal bindings_changed

const PATH := "user://pad_bindings.cfg"
const SongWheelScript := preload("res://game/ui/song_wheel.gd")
## A caster's or a healer's own set (owner 2026-11-16: "have the default controller binds for react, position, and chain
## be clear (not on the RB + X, Y, B) for controller when the character selects any of the mage classes (including the
## basic starting classes like Elementalist) or healer classes and their basic classes"): RB + X / Y / B are quickbar
## slots there, for spells. Kept apart, so a melee character's styles stay where they were.
const CASTER_PATH := "user://pad_bindings_caster.cfg"
const CASTER_CLASSES := ["Wizard", "Sorcerer", "Theurgist", "Cabalist", "Necromancer", "Mage", "Elementalist", "Disciple",
		"Runemaster", "Spiritmaster", "Bonedancer", "Warlock", "Mystic", "Eldritch", "Enchanter", "Mentalist", "Animist",
		"Magician", "Forester", "Cleric", "Acolyte", "Healer", "Shaman", "Seer", "Druid", "Naturalist"]
const STYLE_KEYS := {"rb+x": "style_reactive", "rb+y": "style_position", "rb+b": "parry_only", "rb+a": "style_chain"}
const CASTER_KEYS := {"rb+x": "qb2_5", "rb+y": "qb2_6", "rb+b": "qb2_7", "rb+a": "qb2_8"}
const DEADZONE := 0.18
const TRIGGER_ON := 0.45
const TRIGGER_OFF := 0.3
const LOOK_YAW := 3.4                   # rad / s at full right-stick throw (x the look speed setting)
const LOOK_PITCH := 2.0
const LOOK_CURVE := 1.8                 # small throws turn finely
const CURSOR_SPEED := 1300.0            # px / s at full throw
const SCROLL_MS := 90
const FLICK_ON := 0.8                   # locked on: a right-stick flick this far picks the next target
const FLICK_OFF := 0.35
const AUTO_ON_MS := 3000

## The buttons by name (bindings, the page) and back.
const BUTTONS := {"a": JOY_BUTTON_A, "b": JOY_BUTTON_B, "x": JOY_BUTTON_X, "y": JOY_BUTTON_Y,
		"lb": JOY_BUTTON_LEFT_SHOULDER, "rb": JOY_BUTTON_RIGHT_SHOULDER, "l3": JOY_BUTTON_LEFT_STICK,
		"r3": JOY_BUTTON_RIGHT_STICK, "view": JOY_BUTTON_BACK, "menu": JOY_BUTTON_START, "up": JOY_BUTTON_DPAD_UP,
		"down": JOY_BUTTON_DPAD_DOWN, "left": JOY_BUTTON_DPAD_LEFT, "right": JOY_BUTTON_DPAD_RIGHT}
const NAMES := {"a": "A", "b": "B", "x": "X", "y": "Y", "lb": "LB", "rb": "RB", "lt": "LT", "rt": "RT", "l3": "L3",
		"r3": "R3", "view": "VIEW", "menu": "MENU", "up": "D-UP", "down": "D-DOWN", "left": "D-LEFT", "right": "D-RIGHT"}
## The eight buttons of the bar, each diamond clockwise from the left: d-pad left, up, right, down; X, Y, B, A.
const SLOTS := ["left", "up", "right", "down", "x", "y", "b", "a"]
const LAYERS := ["", "lb+", "rb+", "lb+rb+"]

## [id, label, short (the bar), kind]: "tap" goes once; "held" is down while the input is (attack, jump, the wheel ...).
const ACTIONS := [
	["jump", "Jump", "JUMP", "held"],
	["attack", "Attack (hold: power attack)", "ATTACK", "held"],
	["defend", "Parry / Block", "PARRY", "held"],
	["parry_only", "Parry Only (with a shield up: a parry, not a block)", "PARRY", "tap"],
	["dodge", "Dodge", "DODGE", "tap"],
	["sprint_hold", "Sprint (while held)", "SPRINT", "held"],
	["sprint_toggle", "Sprint (toggle)", "SPRINT", "tap"],
	["style_auto", "Style (whichever is lit)", "STYLE", "tap"],
	["style_reactive", "Reactive Style", "REACT", "tap"],
	["style_position", "Positional Style", "POSITION", "tap"],
	["style_chain", "Chain Style", "CHAIN", "tap"],
	["style_aoe", "Sweep Style (your best area strike)", "SWEEP", "tap"],
	["interact", "Interact", "USE", "tap"],
	["interact_menu", "Interact Menu (players, bots, your pet)", "MENU", "tap"],
	["sheathe", "Weapon In / Out", "SHEATHE", "tap"],
	["weapon_cycle", "Cycle Weapons", "WEAPON", "tap"],
	["run_lock", "Autorun", "RUN", "tap"],
	["pull", "Pull (your group's puller starts the fight)", "PULL", "tap"],
	["orders_wheel", "Bot Orders Wheel (formations, wait, follow, rest, camp, buff, grind)", "ORDERS", "held"],
	["mount", "Mount / Dismount", "MOUNT", "tap"],
	["sit", "Sit / Stand", "SIT", "tap"],
	["torch", "Torch", "TORCH", "tap"],
	["lock_on", "Lock On", "LOCK", "tap"],
	["zoom_in", "Camera Zoom In (while held)", "ZOOM +", "held"],
	["zoom_out", "Camera Zoom Out (while held)", "ZOOM -", "held"],
	["target_enemy", "Target Nearest Enemy", "ENEMY", "tap"],
	["target_friend", "Target You / Your Group", "FRIEND", "tap"],
	["hero", "Hero Panel", "HERO", "tap"],
	["bags", "Bags", "BAGS", "tap"],
	["map", "Map", "MAP", "tap"],
	["journal", "Journal", "JOURNAL", "tap"],
	["styles_window", "Action Combat Styles", "STYLES", "tap"],
	["menu_wheel", "Menu Wheel", "MENU", "held"],
	["escape", "Esc / Close Windows", "ESC", "tap"],
]

static func _defaults(for_caster := false) -> Dictionary:
	# (owner 2026-11-12: "/pull ... default Up on the d-pad ... Autorun ... L3 ... Left on the d-pad will be default swap
	# weapon, hold it to sheath weapon, and right will be torch"; nearest enemy LB + RB + X, you / your group LB + RB + Y)
	var d := {"a": "jump", "b": "dodge", "b:hold": "sprint_hold", "x": "qb1_9", "y": "interact", "y:hold": "interact_menu",
			"up": "pull", "left": "weapon_cycle", "left:hold": "sheathe", "right": "torch", "down": "sit",
			"l3": "run_lock", "r3": "lock_on", "rt": "attack", "lt": "defend",
			"view": "hero", "view:hold": "menu_wheel", "menu": "escape"}
	for i in 8:
		d["lb+" + SLOTS[i]] = "qb1_%d" % (i + 1)
		d["lb+rb+" + SLOTS[i]] = "qb3_%d" % (i + 1)
	d["lb+rb+x"] = "target_enemy"
	d["lb+rb+y"] = "target_friend"
	d["lb+rb+b"] = "mount"                             # (owner 2026-11-16: "default being LB+RB+B to mount and dismount")
	d["up:hold"] = "orders_wheel"                      # (owner 2026-11-16: "holding up will bring up a radial window of commands")
	d["menu:hold"] = "map"                             # (owner 2026-12-18: his set - hold Menu for the map, hold
	d["down:hold"] = "bags"                            # d-pad down for the bags)
	for i in [0, 1, 2, 3, 7]:
		d["rb+" + SLOTS[i]] = "qb2_%d" % (i + 1)
	d["rb+x"] = "qb1_10"                               # (owner 2026-12-18: his Valewalker's pad made the default -
	d["rb+y"] = "qb2_5"                                # X, RB + X, RB + Y on quickbar slots, no hold-X / RB + A style)
	d["rb+b"] = "parry_only"                           # (owner 2026-11-30, Bugs & Fixes: RT + LT never fired - Parry on RB + B,
	if for_caster:
		for k in CASTER_KEYS:
			d[k] = CASTER_KEYS[k]
	return d


static var assume_connected := false     # (tests: injected pad events, no pad plugged in)
var active := false                      # the pad is the device in use now
var device := -1
var layer := 0                           # 0 none, 1 LB, 2 RB, 3 both
var sprint := false                      # the sprint toggle
var sprint_held := false
var _zoom := 0                           # held zoom: -1 in, 1 out (owner 2026-11-13: zoom in the controller button menu)
var ac: Node = null                      # the Action Combat node (ActionCombatMode.setup attaches it)
var viewer: Node = null
var bar: Control = null                  # the controller bar (pad_bar.gd)
var bindings := {}                       # input -> action id
var caster := false                      # the character in the world is a caster or a healer: CASTER_PATH's set
var hold_ms := 300                       # a button held this long is its ":hold" input
const SWEEP_MS := 1000                   # ... but the sweep charges as long as a power attack (action_combat HOLD_S) and fires on release
var look_speed := 1.0
var invert_look := false

var _down := {}                          # button name -> msec it went down
var _used_mod := {}                      # "lb" / "rb": another button went while it was held
var _pending := {}                       # button name -> [input (with mods), its hold fired]
var _held_actions := {}                  # button name -> [action] down now (to let go on release)
var _rt := false
var _lt := false
var _rt_chord := false                    # RT went down with LT held, on the LT + RT binding (Parry Only)
var _flick := 0
var _cursor := Vector2.ZERO
var _cursor_shown := false
var _scroll_at := 0
var _auto_at := -100000
var _group_pick := 0
var _group_pick_at := 0
var _layer: CanvasLayer
var _overlay: Control
var _a_drag := false                     # the pointer's left button is down (a click held, or carrying)
var _carrying := false
var _stick_was := false
var _capture: Callable                   # the bindings page waiting for a press
var _cap_mods := ""
var _cap_button := ""
var _cap_at := 0
## A slider taken with A (owner 2026-11-16: "when trying to adjust sliders when on the controller, it can be difficult
## because the cursor moves off of it. Maybe if you tap A to select a slider, it locks on it, and then use the joystick
## to adjust the bar"): the left stick (or the d-pad, a step at a time) moves it; A or B lets go.
var adjusting: Slider = null
const SLIDE_FULL_S := 2.5               # seconds to cross a slider's whole range at full throw


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_layer = CanvasLayer.new()
	_layer.layer = 128
	add_child(_layer)
	_overlay = Control.new()
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.draw.connect(_draw_overlay)
	_layer.add_child(_overlay)
	load_bindings()
	var cfg := UiArt.load_settings()
	hold_ms = int(cfg.get_value("pad", "hold_ms", 300))
	look_speed = float(cfg.get_value("pad", "look_speed", 1.0))
	invert_look = bool(cfg.get_value("pad", "invert_look", false))


# ---------------------------------------------------------------- bindings

func load_bindings() -> void:
	bindings = _defaults(caster)
	var cfg := ConfigFile.new()
	var from_shared := false
	var path := CASTER_PATH if caster else PATH
	if caster and not FileAccess.file_exists(CASTER_PATH) and FileAccess.file_exists(PATH):
		path = PATH                                        # (a caster's first time: your own set, the styles' buttons freed)
		from_shared = true
	if cfg.load(path) == OK and cfg.has_section("bindings"):
		bindings = {}
		for k in cfg.get_section_keys("bindings"):
			var a := String(cfg.get_value("bindings", k, ""))
			if a != "":
				bindings[k] = a
		# version 2 (owner 2026-11-11): hold Interact opens the interact menu - added to a saved set that lacks it
		var version := int(cfg.get_value("meta", "version", 1))
		if version < 2 and String(bindings.get("y", "")) == "interact" \
				and not bindings.has("y:hold") and inputs_of("interact_menu").is_empty():
			bindings["y:hold"] = "interact_menu"
		# version 3 (owner 2026-11-12): the new defaults, over the old defaults only (a binding of your own stays)
		if version < 3:
			_migrate(bindings, {"lb": "target_friend", "rb": "target_enemy"}, {"lb+rb+y": "target_friend", "lb+rb+x": "target_enemy"})
			_migrate(bindings, {"up": "weapon_cycle", "up:hold": "sheathe", "right": "run_lock", "left": "torch"},
					{"up": "pull", "left": "weapon_cycle", "left:hold": "sheathe", "right": "torch"})
			if String(bindings.get("l3", "")) == "sprint_toggle" and inputs_of("run_lock").is_empty():
				bindings["l3"] = "run_lock"
		# version 4 (owner 2026-11-16): hold d-pad up for the bot orders wheel, LB + RB + B mounts - where still free
		if version < 4:
			if String(bindings.get("up", "")) == "pull" and not bindings.has("up:hold") and inputs_of("orders_wheel").is_empty():
				bindings["up:hold"] = "orders_wheel"
			if String(bindings.get("lb+rb+b", "qb3_7")) == "qb3_7" and inputs_of("mount").is_empty():
				bindings["lb+rb+b"] = "mount"
		# version 5 (owner 2026-11-20): "the frontal cone AOE melee strikes ... map to holding the 'style' button"
		if version < 5:
			if String(bindings.get("x", "")) == "style_auto" and not bindings.has("x:hold") and inputs_of("style_aoe").is_empty():
				bindings["x:hold"] = "style_aoe"
		# version 6 (owner 2026-11-23, Bugs & Fixes: "a way to parry when using a shield on controller ... default
		# binding being LT + RT"): Parry Only on LT + RT, where it's still free
		if version < 6 and not bindings.has("lt+rt") and inputs_of("parry_only").is_empty():
			bindings["lt+rt"] = "parry_only"
		# version 7 (owner 2026-11-30, Bugs & Fixes: "RT+LT never fires ... make RB+B the default for Parry and move the
		# Chain style to RB+A"): over the old defaults only
		if version < 7:
			if String(bindings.get("lt+rt", "")) == "parry_only":
				bindings.erase("lt+rt")
			if String(bindings.get("rb+b", "")) == "style_chain" and String(bindings.get("rb+a", "qb2_8")) == "qb2_8" \
					and inputs_of("parry_only").is_empty():
				bindings["rb+b"] = "parry_only"
				bindings["rb+a"] = "style_chain"
		if from_shared:
			for k in STYLE_KEYS:
				if String(bindings.get(k, "")) == String(STYLE_KEYS[k]):
					bindings[k] = CASTER_KEYS[k]
			save_bindings()
			return
	bindings_changed.emit()


## The character entering the world (Server.enter_world): a caster's or a healer's set, or everyone else's.
func use_class(class_title: String) -> void:
	var c := class_title in CASTER_CLASSES
	if c == caster:
		return
	caster = c
	load_bindings()


## Old defaults that are still as they were become the new ones (each pair moves only when all of `old` is unchanged).
static func _migrate(b: Dictionary, old: Dictionary, now: Dictionary) -> void:
	for k in old:
		if String(b.get(k, "")) != String(old[k]):
			return
	for k in old:
		b.erase(k)
	for k in now:
		b[k] = now[k]


func save_bindings() -> void:
	var cfg := ConfigFile.new()
	for k in bindings:
		cfg.set_value("bindings", k, bindings[k])
	cfg.set_value("meta", "version", 7)
	cfg.save(CASTER_PATH if caster else PATH)
	bindings_changed.emit()


func reset_bindings() -> void:
	bindings = _defaults(caster)
	save_bindings()


## Bind an input to an action (one input does one thing: whatever had it loses it - returned, "" if nothing).
func bind(input: String, action: String) -> String:
	var old := String(bindings.get(input, ""))
	if action == "":
		bindings.erase(input)
	else:
		bindings[input] = action
	save_bindings()
	return old if old != action else ""


func unbind_action(action: String) -> void:
	for k in bindings.keys():
		if bindings[k] == action:
			bindings.erase(k)
	save_bindings()


## The inputs bound to an action, in a steady order.
func inputs_of(action: String) -> Array:
	var out := []
	for k in bindings:
		if bindings[k] == action:
			out.append(k)
	out.sort()
	return out


## Why a controller input can't hold a skill ("" when it can): a button bound to anything but a quickbar slot is a core
## button (owner 2026-11-10: "not let the player place skills ... onto core buttons"); holds, triggers, the bumpers on
## their own, the sticks' clicks and View / Menu are never slots.
func slot_refusal(input: String) -> String:
	if input.ends_with(":hold") or input in ["lt", "rt", "lt+rt", "lb", "rb", "l3", "r3", "view", "menu"] \
			or input.ends_with("+l3") or input.ends_with("+r3"):
		return "%s CAN'T HOLD A SKILL - USE THE D-PAD OR A FACE BUTTON, WITH LB / RB FOR MORE." % describe(input)
	var act := String(bindings.get(input, ""))
	if act != "" and not act.begins_with("qb"):
		return "%s IS FOR %s - PICK ANOTHER (OR REBIND IT IN THE CONTROLLER OPTIONS)." % [describe(input),
				String(action_info(act)[1]).to_upper()]
	var hold := String(bindings.get(input + ":hold", ""))
	if act == "" and hold != "":
		return "%s IS FOR %s WHEN HELD - PICK ANOTHER." % [describe(input), String(action_info(hold)[1]).to_upper()]
	return ""


## The controller slot (bar, slot - PlayerData.pad_bars) an input's skill goes in: the slot it is bound to, or -
## allocate - the first controller slot no button uses yet and nothing fills, bound to it.
func slot_for_input(input: String, allocate := false) -> Vector2i:
	var act := String(bindings.get(input, ""))
	if act.begins_with("qb"):
		var f := act.trim_prefix("qb").split("_")
		return Vector2i(int(f[0]) - 1, int(f[1]) - 1)
	if not allocate:
		return Vector2i(-1, -1)
	var used := {}
	for k in bindings:
		used[bindings[k]] = true
	for b in [0, 1, 2]:
		for sl in 10:
			var id := "qb%d_%d" % [b + 1, sl + 1]
			if used.has(id):
				continue
			if not (PlayerData.pad_bars[b][sl] as Dictionary).is_empty():
				continue
			bind(input, id)
			return Vector2i(b, sl)
	return Vector2i(-1, -1)


## "rb+x:hold" -> "HOLD RB + X".
static func describe(input: String) -> String:
	var hold := input.ends_with(":hold")
	var parts := input.trim_suffix(":hold").split("+")
	var names := []
	for p in parts:
		names.append(String(NAMES.get(p, p.to_upper())))
	return ("HOLD " if hold else "") + " + ".join(names)


static func action_info(id: String) -> Array:
	for a in ACTIONS:
		if a[0] == id:
			return a
	if id.begins_with("qb"):
		var f := id.trim_prefix("qb").split("_")
		return [id, "Quickbar %s Slot %s" % [f[0], f[1]], "", "held"]   # (held: its release lets a channel go)
	return [id, id, id.to_upper(), "tap"]


## The bindings page: the next press (with LB / RB held first for a combo, held for a hold) goes to `done(input)`.
func capture(done: Callable) -> void:
	_capture = done
	_cap_button = ""


func capturing() -> bool:
	return _capture.is_valid()


func cancel_capture() -> void:
	_capture = Callable()
	_cap_button = ""


func _player() -> Node:
	return viewer.get("player") if viewer and is_instance_valid(viewer) else null


## ActionCombatMode.setup: the world is up - the bar goes onto its interface.
func attach(combat: Node, v: Node) -> void:
	ac = combat
	viewer = v
	var ui = v.get("ui") if v else null
	if ui and ui.get("root"):
		if bar and is_instance_valid(bar):
			bar.queue_free()
		bar = preload("res://game/input/pad_bar.gd").new()
		bar.ui = ui
		(ui.root as Control).add_child(bar)


func _ui():
	return viewer.get("ui") if viewer and is_instance_valid(viewer) else null


## In the world with Action Combat on, the pointer away: the pad fights. Otherwise it works the interface.
func world_mode() -> bool:
	var p := _player()
	if ac == null or not is_instance_valid(ac) or p == null or not Server.playing:
		return false
	return bool(ac.get("on")) and not bool(p.get("action_cursor"))


## The left stick as a move: x right, y forward, length 0..1 (zero inside the dead zone, or when it isn't the pad's turn).
func move_vector() -> Vector2:
	if not active or not world_mode() or device < 0:
		return Vector2.ZERO
	return _stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y) * Vector2(1, -1)


func moving() -> bool:
	return move_vector() != Vector2.ZERO


func sprinting() -> bool:
	return (sprint or sprint_held) and moving()


func _stick(ax: JoyAxis, ay: JoyAxis) -> Vector2:
	var v := Vector2(Input.get_joy_axis(device, ax), Input.get_joy_axis(device, ay))
	var l := v.length()
	if l < DEADZONE:
		return Vector2.ZERO
	return v / l * clampf((l - DEADZONE) / (1.0 - DEADZONE), 0.0, 1.0)


func _set_active(on: bool) -> void:
	if on == active:
		return
	active = on
	if not on:
		_release_all()
		if Input.mouse_mode == Input.MOUSE_MODE_HIDDEN:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	active_changed.emit(on)


# ---------------------------------------------------------------- events

func _input(event: InputEvent) -> void:
	if event.has_meta("pad"):
		return                                             # (our own pointer and key presses)
	if event is InputEventJoypadButton:
		device = event.device
		_set_active(true)
		var name := _name_of(event.button_index)
		if name != "":
			_button(name, event.pressed)
		get_viewport().set_input_as_handled()              # (Godot's own ui_* pad mappings stay out of it)
	elif event is InputEventJoypadMotion:
		if absf(event.axis_value) > 0.5:
			device = event.device
			_set_active(true)
		get_viewport().set_input_as_handled()
	elif active and (event is InputEventKey and event.pressed or event is InputEventMouseButton and event.pressed
			or event is InputEventMouseMotion and (event as InputEventMouseMotion).relative.length() > 3.0
			and not (_cursor_shown and (event as InputEventMouseMotion).position.distance_to(_cursor) < 2.0)):
		_set_active(false)                                 # the mouse / keyboard again


func _name_of(b: JoyButton) -> String:
	for k in BUTTONS:
		if BUTTONS[k] == b:
			return k
	return ""


## The bow (or crossbow) drawn now in Action Combat - the trigger held on a shot.
func _drawing_bow() -> bool:
	return ac != null and is_instance_valid(ac) and bool(ac.get("on")) and bool(ac.get("_drawing"))


func _mods() -> String:
	var lb := _down.has("lb")
	var rb := _down.has("rb")
	return "lb+rb+" if lb and rb else ("lb+" if lb else ("rb+" if rb else ""))


func _button(name: String, pressed: bool) -> void:
	var now := Time.get_ticks_msec()
	if pressed:
		if _down.has(name):
			return
		_down[name] = now
		for m in ["lb", "rb"]:
			if m != name and _down.has(m):
				_used_mod[m] = true
	var since := now - int(_down.get(name, now))
	if not pressed:
		_down.erase(name)
	if _capture.is_valid():
		_capture_button(name, pressed, since)
		return
	if name in ["lb", "rb"]:
		if pressed:
			_used_mod[name] = false
		elif not bool(_used_mod.get(name, false)) and since < hold_ms and world_mode() and _drawing_bow():
			# a bumper tapped with the bow drawn: the next (RB) or previous (LB) arrows (owner 2026-11-16: "need a way to
			# select arrow in controller mode. Maybe cycle through with RB/LB when drawing an arrow?")
			Server.command("/ac quiver next" if name == "rb" else "/ac quiver prev")
		elif not bool(_used_mod.get(name, false)) and since < hold_ms and world_mode():
			_run(name, "tap")                              # a bumper tapped on its own
		_set_layer()
		return
	var world := world_mode()
	if not world and name in ["a", "b", "x", "y", "up", "down", "left", "right"]:
		_ui_button(name, pressed)
		if pressed and _player() and Server.playing and ac and not bool(ac.get("on")) and not bool(_player().get("action_cursor")) \
				and now - _auto_at > AUTO_ON_MS:
			_auto_at = now                                 # the pad plays in Action Combat: a button in the world turns it on
			ac.call("_toggle")
		return
	_bound_button(name, pressed, since)


func _set_layer() -> void:
	var l := (1 if _down.has("lb") else 0) + (2 if _down.has("rb") else 0)
	if l != layer:
		layer = l
		layer_changed.emit(layer)


## A bound button: its input with the bumpers held; a hold binding waits to see which it is.
func _bound_button(name: String, pressed: bool, since: int) -> void:
	if pressed:
		var input := _mods() + name
		if bindings.has(input + ":hold"):
			_pending[name] = [input, false]                # tap or hold: decided by the release or the clock (_process)
			return
		var act := String(bindings.get(input, ""))
		if act != "":
			_start(name, act)
		return
	if _pending.has(name):
		var p: Array = _pending[name]
		_pending.erase(name)
		if bool(p[1]) and String(bindings.get(String(p[0]) + ":hold", "")) == "style_aoe":
			_do("style_aoe", true)                         # the sweep, charged: it goes as you let go
			return
		if not bool(p[1]):
			var act := String(bindings.get(String(p[0]), ""))
			if act != "":
				_run(String(p[0]), "tap")                  # let go before the hold: its plain binding, start to finish
				return
	_finish(name)


func _start(name: String, act: String) -> void:
	if String(action_info(act)[3]) == "held":
		_held_actions[name] = act
		_do(act, true)
	else:
		_do(act, true)


func _finish(name: String) -> void:
	if _held_actions.has(name):
		var act := String(_held_actions[name])
		_held_actions.erase(name)
		_do(act, false)


## An input's action from start to finish at once (a tap; a held action pressed for a moment).
func _run(input: String, _how: String) -> void:
	var act := String(bindings.get(input, ""))
	if act == "":
		return
	_do(act, true)
	if String(action_info(act)[3]) == "held":
		get_tree().create_timer(0.12).timeout.connect(func(): _do(act, false))


func _check_holds() -> void:
	var now := Time.get_ticks_msec()
	for name in _pending.keys():
		var p: Array = _pending[name]
		var act := String(bindings.get(String(p[0]) + ":hold", ""))
		var need := SWEEP_MS if act == "style_aoe" else hold_ms
		if not bool(p[1]) and _down.has(name) and now - int(_down[name]) >= need:
			p[1] = true
			if act != "" and act != "style_aoe":           # (the sweep waits for the release - charge_of shows it ready)
				_start(name, act)


## How far a held button has charged toward its hold action (0..1; -1 when none is charging): the sweep's glow.
func charge_of(act: String) -> float:
	var now := Time.get_ticks_msec()
	for name in _pending.keys():
		var p: Array = _pending[name]
		if String(bindings.get(String(p[0]) + ":hold", "")) == act and _down.has(name):
			return clampf(float(now - int(_down[name])) / float(SWEEP_MS if act == "style_aoe" else hold_ms), 0.0, 1.0)
	return -1.0


## The input a hold action sits on (its tap's slot on the bar): "x" for the sweep by default.
func hold_input_of(act: String) -> String:
	for k in bindings.keys():
		if String(k).ends_with(":hold") and String(bindings[k]) == act:
			return String(k).trim_suffix(":hold")
	return ""


## What an action does: down = true when it starts (a tap's only call), false when a held one ends.
func _do(act: String, down: bool) -> void:
	var a = ac if ac and is_instance_valid(ac) else null
	if act.begins_with("qb"):
		if down:
			var f := act.trim_prefix("qb").split("_")
			var qb := int(f[0]) - 1
			var sl := int(f[1]) - 1
			if qb >= 0 and qb < PlayerData.pad_bars.size() and sl >= 0 and sl < PlayerData.SLOTS \
					and SongWheelScript.is_wheel(PlayerData.pad_bars[qb][sl]) and SongWheelScript.me:
				SongWheelScript.me.press(PlayerData.pad_bars[qb][sl], "pad:" + act)   # (tap: a song; hold: the wheel)
				return
			if qb >= 0 and qb < PlayerData.pad_bars.size() and sl >= 0 and sl < PlayerData.SLOTS:
				Server.channel_press(PlayerData.pad_bars[qb][sl], "pad:" + act)   # (held: channelled - ChannelCasting)
			Quickbar.hold_from = "pad:" + act               # (an orders wheel on the slot: open while it's held)
			_use_slot(qb, sl)
		else:
			if bar and is_instance_valid(bar) and String(bar.get("pad_hold")) == "pad:" + act:
				bar.radial_close()                         # (the orders wheel's button let go: the order pointed at)
				return
			if SongWheelScript.me and SongWheelScript.me.release("pad:" + act):
				return
			Server.channel_release("pad:" + act)
		return
	match act:
		"jump":
			Keybinds.pad_held["jump"] = down
		"attack":
			Keybinds.pad_held["ac_shot"] = down
			if a:
				a.call("pad_attack", down)
		"defend":
			Keybinds.pad_held["ac_crit_shot"] = down
			if a:
				a.call("pad_defend", down)
		"parry_only":
			if down and a and a.has_method("pad_parry_only"):
				a.call("pad_parry_only")
		"sprint_hold":
			sprint_held = down
		"zoom_in":
			_zoom = -1 if down else (0 if _zoom == -1 else _zoom)
		"zoom_out":
			_zoom = 1 if down else (0 if _zoom == 1 else _zoom)
		"menu_wheel":
			if bar and is_instance_valid(bar):
				if down:
					bar.radial_open()
				else:
					bar.radial_close()
		"orders_wheel":
			if bar and is_instance_valid(bar):
				if down:
					bar.radial_open(bar.ORDERS, "ORDERS")
				else:
					bar.radial_close()
	if not down:
		return
	match act:
		"dodge":
			if a:
				var mv := _stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y)
				a.call("pad_dodge", Vector3(mv.x, 0.0, mv.y))
		"sprint_toggle":
			sprint = not sprint
		"style_auto":
			if a:
				a.call("pad_style")
		"style_aoe":
			if a:
				a.call("pad_style_aoe")
		"style_reactive", "style_position", "style_chain":
			if a:
				a.call("pad_style", act.trim_prefix("style_"))
		"interact":
			if a:
				a.call("pad_interact")
		"interact_menu":
			if a:
				a.call("pad_interact_menu")
		"sheathe":
			_fire("attack_mode")
		"weapon_cycle":
			_fire("weapon_cycle")
		"run_lock":
			_fire("run_lock")
		"pull":
			Server.command("/pull")
		"mount":
			# your horse: called (the server's /summon - the whistle, standing still, out of combat) or got off
			var pl = _player()
			if pl and pl.get("mount"):
				pl.leave_mount()
			elif viewer and int(viewer.get("_server_steed")) != 0:
				viewer._server_dismount()
			else:
				Server.command("/summon")
		"sit":
			_fire("sit")
		"torch":
			_fire("torch")
		"lock_on":
			if a:
				a.call("pad_lock_tap")
		"target_enemy":
			_next_enemy()
		"target_friend":
			_next_friend()
		"hero":
			_open("hero")
		"bags":
			_open("bags")
		"map":
			_open("map")
		"journal":
			_open("journal")
		"styles_window":
			_open("ac_styles")
		"escape":
			if _carrying:
				_cancel_carry()
			else:
				_key(KEY_ESCAPE)


func _open(id: String) -> void:
	if bar and is_instance_valid(bar):
		bar.open_window(id)


## You, then each of your group and the pets near you in turn, nearest first (owner 2026-11-12: "start with you then
## cycle through every nearby group member/pet before getting back to yourself when nothing else is in range"); after
## a pause it starts with you again.
const FRIEND_RANGE_M := 40.0
const ZOOM_SPEED := 6.0                  # metres a second at a full push (LB + RB + the right stick)
func _next_friend() -> void:
	var now := Time.get_ticks_msec()
	var near := _friends_near()
	_group_pick = 0 if now - _group_pick_at > 4000 else (_group_pick + 1) % (near.size() + 1)
	_group_pick_at = now
	if _group_pick == 0:
		_fire("target_group_1")                          # (you)
		return
	var pick = near[_group_pick - 1]
	if pick is int:
		_fire("target_group_%d" % pick)                  # a player of your group: by their place in it
	elif viewer and viewer.get("npcs"):
		viewer.npcs.select(pick)                         # a bot or a pet: its model


## The group's bots and players and the pets in range, nearest first: a group place (int) or an NPC's view (Node3D).
func _friends_near() -> Array:
	var p := _player()
	if p == null or viewer == null or viewer.get("npcs") == null:
		return []
	var me: Vector3 = p.global_position
	var found := []                                       # [distance, pick]
	var npcs = viewer.npcs
	for i in PlayerData.group.size():                    # (the others: you are not in PlayerData.group)
		var m = PlayerData.group[i]
		if not (m is Dictionary):
			continue
		var st = npcs.by_oid.get(int(m.get("oid", 0)))
		if st and st.view and is_instance_valid(st.view):
			var d: float = (st.view.global_position as Vector3).distance_to(me)
			if d <= FRIEND_RANGE_M:
				found.append([d, st.view])
		elif m.has("pos"):
			var d2: float = (m.pos as Vector3).distance_to(me)
			if d2 <= FRIEND_RANGE_M:
				found.append([d2, i + 2])                     # (group place: 1 is you)
	var pet_name := String(PlayerData.pet.get("name", ""))
	if pet_name != "":                                   # your pet
		for i in npcs.active:
			var n = npcs.active[i]
			if is_instance_valid(n) and String(n.spawn.get("name", "")) == pet_name and n.state.alive:
				var d3: float = (n.global_position as Vector3).distance_to(me)
				if d3 <= FRIEND_RANGE_M and found.all(func(f): return f[1] != n):
					found.append([d3, n])
	found.sort_custom(func(a, b): return a[0] < b[0])
	return found.map(func(f): return f[1])


## The nearest enemy, then the next nearest, and on (owner 2026-11-12: "It should cycle through nearest enemies");
## after a pause it starts with the nearest again.
var _enemy_pick := 0
var _enemy_pick_at := 0
var _enemy_list: Array = []
func _next_enemy() -> void:
	var now := Time.get_ticks_msec()
	if now - _enemy_pick_at > 4000 or _enemy_list.is_empty():
		_enemy_list = _enemies_near()
		_enemy_pick = 0
	else:
		_enemy_pick += 1
		if _enemy_pick >= _enemy_list.size():
			_enemy_list = _enemies_near()
			_enemy_pick = 0
	_enemy_pick_at = now
	if _enemy_list.is_empty() or viewer == null:
		_fire("target_enemy")                            # (the keyboard's own, when we know of nobody)
		return
	var v = _enemy_list[_enemy_pick]
	if is_instance_valid(v):
		viewer.npcs.select(v)


func _enemies_near() -> Array:
	var p := _player()
	if p == null or viewer == null or viewer.get("npcs") == null:
		return []
	var me: Vector3 = p.global_position
	var found := []
	for i in viewer.npcs.active:                         # (NpcManager.nearest_enemy's test: a realm-less, targetable monster)
		var n = viewer.npcs.active[i]
		if not is_instance_valid(n) or int(n.spawn.realm) != 0 or (int(n.spawn.flags) & Npc.FLAG_CANTTARGET) \
				or n.state.stealthed or not n.state.alive:
			continue
		var d: float = (n.global_position as Vector3).distance_to(me)
		if d <= 60.0:
			found.append([d, n])
	found.sort_custom(func(a, b): return a[0] < b[0])
	return found.map(func(f): return f[1])


## A controller slot used: its own entry (PlayerData.pad_bars - never the keyboard bar's slot of the same number).
func _use_slot(qbar: int, slot: int) -> void:
	if qbar < 0 or qbar >= PlayerData.pad_bars.size() or slot < 0 or slot >= PlayerData.SLOTS:
		return
	Quickbar.use_entry(PlayerData.pad_bars[qbar][slot])
	if bar and is_instance_valid(bar):
		bar.flash("qb%d_%d" % [qbar + 1, slot + 1])


func _capture_button(name: String, pressed: bool, since: int) -> void:
	if name in ["lb", "rb"]:
		if pressed:
			_used_mod[name] = false
			_set_layer()
			return
		_set_layer()
		if not bool(_used_mod.get(name, false)) and _cap_button == "":
			_finish_capture(name)                          # a bumper on its own
		return
	if pressed:
		_cap_mods = _mods()
		_cap_button = name
		_cap_at = Time.get_ticks_msec()
		if name in ["l3", "r3", "view", "menu"] and _cap_mods != "":
			_cap_mods = ""                                 # (combos are for the bar's eight buttons)
		return
	if name == _cap_button:
		_finish_capture(_cap_mods + name + (":hold" if since >= hold_ms else ""))


func _finish_capture(input: String) -> void:
	var cb := _capture
	_capture = Callable()
	_cap_button = ""
	if cb.is_valid():
		cb.call(input)


# ---------------------------------------------------------------- the interface

func _ui_button(name: String, pressed: bool) -> void:
	var dirs := {"left": Vector2.LEFT, "right": Vector2.RIGHT, "up": Vector2.UP, "down": Vector2.DOWN}
	# carrying something: LB / RB held and a bar button drops it on that controller slot
	if pressed and _carrying and layer > 0 and name in SLOTS and bar and is_instance_valid(bar):
		var cell: Control = bar.cell_for(LAYERS[layer] + name)
		if cell and cell.is_visible_in_tree():
			_point_at(cell)
			_release_left()
		return
	if adjusting != null:
		if not is_instance_valid(adjusting) or not adjusting.is_visible_in_tree():
			adjusting = null
		elif pressed:
			if name in ["a", "b"]:
				adjusting = null
			elif name in ["left", "right", "up", "down"]:
				var st := adjusting.step if adjusting.step > 0.0 else (adjusting.max_value - adjusting.min_value) / 20.0
				adjusting.value += st * (1.0 if name in ["right", "up"] else -1.0)
			return
		else:
			return
	if dirs.has(name):
		if pressed:
			_nav(dirs[name])
		return
	var f := focused()
	if name == "a" and f is Slider and not _carrying:
		if pressed:
			adjusting = f as Slider                        # (taken: the stick moves it until A or B)
		return
	var acts := actions_for(f)
	for e in acts:
		if String(e[0]) == name and e.size() > 2 and (e[2] as Callable).is_valid():
			if pressed:
				(e[2] as Callable).call()
			return
	match name:
		"a":
			if _carrying:
				if not pressed:
					_release_left()
			else:
				_a_drag = pressed
				_mouse_button(MOUSE_BUTTON_LEFT, pressed)
		"x":
			_mouse_button(MOUSE_BUTTON_RIGHT, pressed)
		"y":
			if pressed and f and not _carrying and _scripted(f, "_get_drag_data"):
				_pick_up(f)
		"b":
			if pressed:
				if _carrying:
					_cancel_carry()
				else:
					_key(KEY_ESCAPE)


## A dropdown stepped by the pad: the next (or previous) item that can be picked, as if picked from its list.
func _option_step(o: OptionButton, by: int) -> void:
	var n := o.item_count
	if n == 0:
		return
	var i := o.selected
	for k in n:
		i = posmod(i + by, n)
		if not o.is_item_separator(i) and not o.is_item_disabled(i):
			break
	o.select(i)
	o.item_selected.emit(i)


# ---------------------------------------------------------------- one window at a time (the pad's)
# (owner 2026-11-18: "there should only be able to be one menu or window open at a time, and when it's open, that is
# the focus of the cursor ... whatever other UI windows were open will close and the new one will be the focus")
# With the pad in use, a menu window that opens closes the others (but those that work with it: the bags beside a
# merchant, the vault, the exchange, the hero panel); the d-pad and the pointer's snapping keep to it, and the pointer
# starts on its first element. The HUD (chat, group, the bars) is never closed. Mouse and keyboard play is untouched.

const COMPANIONS := {"merchant": ["bags", "panel"], "vault": ["bags", "panel"], "exchange": ["bags", "panel"],
		"companion_sell": ["bags", "panel"],
		"bags": ["merchant", "vault", "exchange", "hero", "panel", "poisons", "potions", "companion_sell"],
		"panel": ["merchant", "vault", "exchange", "bags"], "hero": ["bags"], "poisons": ["bags"], "potions": ["bags"]}
var _focus_win: Control = null
var _open_menus := {}                    # menu window -> true: open last frame


func _menu_windows() -> Array:
	var ui = _ui()
	if ui == null:
		return []
	var out := []
	var ws: Dictionary = ui.get("windows") if ui.get("windows") is Dictionary else {}
	for id in GameUI.CLOSE_ON_ESC:
		var w = ws.get(id)
		if w != null and is_instance_valid(w):
			out.append(w)
	var rp = ui.get("right_panel")
	if rp and is_instance_valid(rp) and ui.get("modern"):
		out.append(rp)                                     # (the modern sheet panel; the classic one is the HUD)
	var mw = ui.get("map_window")
	if mw and is_instance_valid(mw):
		out.append(mw)
	return out


static func _win_id(w: Control) -> String:
	return String(w.get("window_id")) if w.get("window_id") != null else String(w.name)


func _goes_with(a: Control, b: Control) -> bool:
	return _win_id(b) in (COMPANIONS.get(_win_id(a), []) as Array)


## The focus window and the open windows that go with it (the d-pad's world while it is open).
func _focus_group(w: Control) -> Array:
	var out: Array = [w]
	for o in _open_menus:
		if is_instance_valid(o) and o != w and o.visible and _goes_with(w, o):
			out.append(o)
	return out


func _track_windows() -> void:
	var now := {}
	var opened: Control = null
	for w in _menu_windows():
		if w.visible:
			now[w] = true
			if not _open_menus.has(w):
				opened = w
	if opened:
		for o in now.keys():
			if o != opened and not _goes_with(opened, o):
				if o.has_method("hide_window"):
					o.hide_window()
				else:
					o.visible = false
				now.erase(o)
		_focus_win = opened
		_start_in.call_deferred(opened)
	elif _focus_win == null or not is_instance_valid(_focus_win) or not now.has(_focus_win):
		_focus_win = null
		var best := -1
		for o in now:                                      # (it closed: the topmost one still open, if any)
			if o.get_index() > best:
				best = o.get_index()
				_focus_win = o
	_open_menus = now


## A window just opened with the pad: the pointer on its first element (top left).
func _start_in(w: Control) -> void:
	await get_tree().process_frame                         # (its contents laid out)
	if not is_instance_valid(w) or not w.visible or w != _focus_win:
		return
	var best: Control = null
	var bk := INF
	for c in _usables():
		var r := _screen_rect(c)
		var k := r.position.y * 4.0 + r.position.x
		if k < bk:
			bk = k
			best = c
	if best:
		_point_at(best)


## What the element under the pointer offers: [[button, label, Callable or null]] - its own pad_actions(), else the
## usual click / right-click / pick up / close.
func actions_for(f: Control) -> Array:
	var out := []
	if _carrying:
		out = [["a", "PLACE"], ["b", "CANCEL"]]
		if bar and is_instance_valid(bar) and bar.visible:
			out.append(["lb", "LB / RB + BUTTON: ONTO THE BAR"])
		return out
	if adjusting != null and is_instance_valid(adjusting):
		return [["a", "DONE"], ["b", "DONE"], ["lb", "LEFT STICK / D-PAD: ADJUST"]]
	if f == null:
		return [["b", "CLOSE"]]
	if f.has_method("pad_actions"):
		out = f.call("pad_actions")
	elif f is OptionButton:
		# a dropdown: its list is a popup the pad's pointer can't reach - step through it instead (owner 2026-11-18:
		# the map's zone list)
		out = [["a", "NEXT", _option_step.bind(f, 1)], ["x", "PREVIOUS", _option_step.bind(f, -1)]]
	else:
		if f is Slider:
			out.append(["a", "ADJUST"])
		elif f is BaseButton or _scripted(f, "_gui_input") or f is LineEdit or f is ItemList:
			out.append(["a", "SELECT"])
		if _scripted(f, "_get_drag_data"):
			out.append(["y", "MOVE"])
	var has_b := false
	for e in out:
		if String(e[0]) == "b":
			has_b = true
	if not has_b:
		out.append(["b", "CLOSE"])
	return out


## A bag / worn item's buttons (the modern bags' cells, the classic backpack rows and worn slots - owner 2026-11-10:
## "A equip, Y drop, B sell"): A wears it (or uses it; a worn one comes off), X picks it up to move, Y drops it (asked
## first), B sells it while a merchant is open.
func item_actions(slot: int) -> Array:
	var it := PlayerData.item_at(slot)
	if it.is_empty():
		return []
	var ui = _ui()
	var out := []
	var pack := PlayerData.is_backpack(slot)
	# A does the obvious thing (owner 2026-11-12: "make the A button contextual, so if it's an item, A will be equip. If
	# it's a usable item, A will be use. Y will be the options menu, which will have drop or assign to controller"):
	# wear it, take it off, or use it; X moves it; Y is the menu of everything else
	var gear := not PlayerData.slots_for(it).is_empty()
	if not pack:
		out.append(["a", "TAKE OFF", func(): PlayerData.unequip(slot)])
	elif gear:
		out.append(["a", "EQUIP", func(): PlayerData.equip(slot)])
	elif Server.active:
		out.append(["a", "USE", func(): Server.use("srv:%d" % slot)])
	out.append(["x", "MOVE", func(): _pick_up(focused())])
	out.append(["y", "OPTIONS", item_menu.bind(slot)])
	var m = ui.get("merchant") if ui else null
	if pack and m and is_instance_valid(m) and m.visible:
		out.append(["b", "SELL", func(): PlayerData.sell(slot, String(m.npc_name))])
	return out


## An item's menu (the interact menu's box): use, wear or take off, put on the controller, sell, drop.
func item_menu(slot: int) -> void:
	var ui = _ui()
	var it := PlayerData.item_at(slot)
	if ui == null or it.is_empty() or ui.get("social_menu") == null:
		return
	var pack := PlayerData.is_backpack(slot)
	var gear := not PlayerData.slots_for(it).is_empty()
	var entries := []
	if Server.active:
		entries.append(["Use", func(): Server.use("srv:%d" % slot)])     # (a charge, a potion, a bind stone, a poison)
	if pack and gear:
		entries.append(["Equip", func(): PlayerData.equip(slot)])
	elif not pack:
		entries.append(["Take Off", func(): PlayerData.unequip(slot)])
	if pack and Server.active:
		entries.append(["Put on Controller", _assign_item.bind(slot)])
	var m = ui.get("merchant")
	if pack and m and is_instance_valid(m) and m.visible:
		entries.append(["Sell", func(): PlayerData.sell(slot, String(m.npc_name))])
	elif pack and Server.active and String(PlayerData.get_meta("companion", "")) != "":
		# your companion takes it to sell in town - a tenth less than a merchant pays (owner 2026-11-13)
		entries.append(["Sell to %s" % String(PlayerData.get_meta("companion")), func(): Server.command("/companion sell %d" % slot)])
	if pack:
		entries.append(["Drop", _drop_asked.bind(slot)])
	ui.social_menu.open(String(it.get("name", "item")), entries)


## The item onto a controller button: press the buttons for the slot (PadAssign, as the spellbook's ASSIGN).
func _assign_item(slot: int) -> void:
	var ui = _ui()
	if ui == null or PlayerData.entry(slot).is_empty():
		return
	var d := InventorySheet._data(slot)
	load("res://game/input/pad_assign.gd").start(ui, d)


func _drop_asked(slot: int) -> void:
	var ui = _ui()
	if ui == null:
		return
	var name := String(PlayerData.item_at(slot).get("name", "item"))
	UiArt.confirm(ui.root, "DROP", "Drop the %s?" % name, "DROP", "KEEP",
			func(): ui.item_dropped_on_world.emit(slot, Vector2(1, 1)))


## Pick up what's under the pointer, as a press and a little pull with the left button: the game's own drag then
## carries it until A puts it down (or B / Esc lets it go back).
func _pick_up(f: Control) -> void:
	if f == null:
		return
	_point_at(f)
	_a_drag = true
	_carrying = true
	_mouse_button(MOUSE_BUTTON_LEFT, true)
	var at := _cursor
	await get_tree().process_frame                         # (moves in one frame are merged: each its own frame)
	_move_cursor(Vector2(14, 0), true)
	await get_tree().process_frame
	_move_cursor(at - _cursor, true)
	await get_tree().process_frame
	if not get_viewport().gui_is_dragging():
		_release_left()                                    # (nothing came up with it)


func _release_left() -> void:
	_mouse_button(MOUSE_BUTTON_LEFT, false)
	_a_drag = false
	_carrying = false


func _cancel_carry() -> void:
	get_viewport().gui_cancel_drag()
	_release_left()


func _ui_scale() -> float:
	var ui = _ui()
	return float(ui.root.scale.x) if ui and ui.get("root") else 1.0


## The element the pointer is on: the control under it, or the nearest of its parents that can be used.
func focused() -> Control:
	var c := get_viewport().gui_get_hovered_control()
	while c:
		if _usable(c):
			return c
		if c is ClassicWindow:
			return null
		c = c.get_parent() as Control
	return null


func _usable(c: Control) -> bool:
	if not c.is_visible_in_tree() or c.mouse_filter != Control.MOUSE_FILTER_STOP or c is ClassicWindow \
			or c is ScrollContainer or c is ScrollBar:
		return false
	var s := c.size * c.get_global_transform_with_canvas().get_scale()
	var wide := 1400.0 if c is BaseButton else 520.0         # (a button the width of its page still counts)
	if s.x < 6.0 or s.y < 6.0 or ((s.x > wide or s.y > 260.0) and not c.has_method("pad_actions")):
		return false                                       # (a big control that says what the pad does on it - the map - counts)
	return c is BaseButton or c is LineEdit or c is Slider or c is ItemList or c.has_method("pad_actions") \
			or _scripted(c, "_get_drag_data") or _scripted(c, "_gui_input") or c.tooltip_text != ""


static var _script_methods := {}


## A method the control's own script defines (Control's virtuals are there on every control).
static func _scripted(c: Object, m: String) -> bool:
	var sc = c.get_script()
	if sc == null:
		return false
	if not _script_methods.has(sc):
		var names := {}
		for d in (sc as Script).get_script_method_list():
			names[String(d.name)] = true
		_script_methods[sc] = names
	return (_script_methods[sc] as Dictionary).has(m)


func _screen_rect(c: Control) -> Rect2:
	return c.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, c.size)


## Every element that can be used in the open windows (and the controller bar): the d-pad's targets.
func _usables() -> Array:
	var out := []
	var vp := get_viewport().get_visible_rect()
	var ui = _ui()
	var stack: Array = [ui] if ui else [get_tree().root]       # (in the world: the interface only, not the scene)
	if _focus_win and is_instance_valid(_focus_win) and _focus_win.visible:
		stack = _focus_group(_focus_win)                   # (a window open: it and the ones that go with it only)
		if _carrying and bar and is_instance_valid(bar):
			stack.append(bar)                              # (carrying something: the controller bar to drop it on)
	var modals := get_tree().get_nodes_in_group("ui_modal")
	if not modals.is_empty() and is_instance_valid(modals[-1]):
		stack = [modals[-1]]                               # (a question on screen: only its answers)
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if (n is CanvasItem and not (n as CanvasItem).visible) or (n is CanvasLayer and not (n as CanvasLayer).visible):
			continue
		if n is Control and _usable(n as Control):
			var r := _screen_rect(n as Control)
			if vp.intersects(r):
				out.append(n)
		for ch in n.get_children():
			stack.append(ch)
	return out


func _window_of(c: Control) -> ClassicWindow:
	var n: Node = c
	while n:
		if n is ClassicWindow:
			return n
		n = n.get_parent()
	return null


## The d-pad in a window: the nearest usable element that way (its own window first).
func _nav(dir: Vector2) -> void:
	var here := _cursor
	var cur := focused()
	if cur == null and is_instance_valid(_last_focus) and _last_focus.is_visible_in_tree():
		cur = _last_focus                                  # (carrying: the pointer's control is the drag's)
	if cur:
		here = _screen_rect(cur).get_center()
	var win := _window_of(cur) if cur else null
	var best: Control = null
	var best_score := INF
	for c in _usables():
		if c == cur:
			continue
		var d: Vector2 = _screen_rect(c).get_center() - here
		var along := d.dot(dir)
		if along < 6.0:
			continue
		var side := absf(d.cross(dir))
		if side > along * 2.5:
			continue                                       # (well off to the side: not "that way")
		var score := along + side * 2.0 + (0.0 if win == null or _window_of(c) == win else 400.0)
		if score < best_score:
			best_score = score
			best = c
	if best == null and cur and not get_tree().get_nodes_in_group("ui_modal").is_empty():
		# a menu on screen (an item's or a person's): off its last entry the d-pad wraps round to the first, and back
		# (owner 2026-11-23)
		var far := -INF
		for c in _usables():
			if c == cur:
				continue
			var d2: Vector2 = here - _screen_rect(c).get_center()
			var back := d2.dot(dir)
			if back > far and absf(d2.cross(dir)) <= maxf(back, 1.0) * 2.5:
				far = back
				best = c
	if best:
		_point_at(best)


var _last_focus: Control = null


func _point_at(c: Control) -> void:
	_last_focus = c
	# in a scrolled list (a shop's goods, the spellbook, the journal): scrolled into view first (owner 2026-11-12:
	# "highlight the items with the plus pad")
	var sc := _scroll_of(c)
	if sc and not _screen_rect(sc).grow(1.0).encloses(_screen_rect(c)):
		sc.ensure_control_visible(c)
		await get_tree().process_frame
		if not is_instance_valid(c) or not c.is_visible_in_tree():
			return
	_move_cursor(_screen_rect(c).get_center() - _cursor)


func _scroll_of(c: Control) -> ScrollContainer:
	var n := c.get_parent()
	while n:
		if n is ScrollContainer:
			return n
		if n is ClassicWindow:
			return null
		n = n.get_parent()
	return null


func _move_cursor(by: Vector2, force := false) -> void:
	var size := get_viewport().get_visible_rect().size
	var to := (_cursor + by).clamp(Vector2.ZERO, size - Vector2.ONE)
	if to == _cursor and not force:
		return
	var e := InputEventMouseMotion.new()
	e.position = to
	e.global_position = to
	e.relative = to - _cursor
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if _a_drag else 0
	e.set_meta("pad", true)
	_cursor = to
	Input.parse_input_event(e)
	if not _a_drag:
		get_viewport().warp_mouse(to)                      # (the window's own pointer there too: hover, tooltips)
	_overlay.queue_redraw()


func _mouse_button(button: MouseButton, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = pressed
	e.position = _cursor
	e.global_position = _cursor
	e.button_mask = (MOUSE_BUTTON_MASK_LEFT if button == MOUSE_BUTTON_LEFT and pressed else 0)
	e.set_meta("pad", true)
	Input.parse_input_event(e)


## A key press and release, as the keyboard would send it.
func _key(k: Key, shift := false, ctrl := false, alt := false) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = down
		e.shift_pressed = shift
		e.ctrl_pressed = ctrl
		e.alt_pressed = alt
		e.set_meta("pad", true)
		Input.parse_input_event(e)


## One of the game's bindable actions, by the key it is bound to now (nothing when it has no key).
func _fire(id: String) -> void:
	for d in (Keybinds._held as Dictionary).get(id, []):
		if int(d.get("key", KEY_NONE)) != KEY_NONE:
			_key(d.key, bool(d.shift), bool(d.ctrl), bool(d.alt))
			return


# ---------------------------------------------------------------- every frame

func _process(delta: float) -> void:
	var t_live := Time.get_ticks_usec()
	_process_timed(delta)
	Perf.proc_add("gamepad", Time.get_ticks_usec() - t_live)   # (the live log: process by part, and its hitch lines)


func _process_timed(delta: float) -> void:
	if device >= 0 and not assume_connected and not Input.get_connected_joypads().has(device):
		device = -1
		_set_active(false)
	if active:
		_track_windows()
	var cursor_mode := active and not world_mode()
	if cursor_mode != _cursor_shown:
		_cursor_shown = cursor_mode
		Keybinds.pad_held.clear()                          # (a jump / a drawn shot doesn't stay held across)
		for n in _held_actions.keys():
			_finish(n)
		_pending.clear()
		if cursor_mode:
			_cursor = get_viewport().get_mouse_position()
	_overlay.visible = cursor_mode
	if not active or device < 0:
		return
	_check_holds()
	_triggers()
	if cursor_mode:
		if Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_HIDDEN     # (the pad's own pointer is drawn instead)
		var mv := _stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y)
		if bar and is_instance_valid(bar) and bar.radial_shown():
			mv = Vector2.ZERO                              # (the wheel takes the sticks)
		if adjusting != null:
			if not is_instance_valid(adjusting) or not adjusting.is_visible_in_tree():
				adjusting = null
			else:
				if absf(mv.x) > 0.0:
					var span := adjusting.max_value - adjusting.min_value
					adjusting.value += span * mv.x * absf(mv.x) * delta / SLIDE_FULL_S
				_point_at(adjusting)                       # (the pointer stays on it)
				_overlay.queue_redraw()
				return
		if mv != Vector2.ZERO:
			_move_cursor(mv * pow(mv.length(), 0.6) / maxf(mv.length(), 0.001) * CURSOR_SPEED * delta)
		elif _stick_was and focused() == null:
			_snap_near()                                   # let go of the stick near something: onto it
		_stick_was = mv != Vector2.ZERO
		var rs := _stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y)
		var now := Time.get_ticks_msec()
		if absf(rs.y) > 0.4 and now - _scroll_at > int(SCROLL_MS / absf(rs.y)):
			_scroll_at = now
			_mouse_button(MOUSE_BUTTON_WHEEL_DOWN if rs.y > 0.0 else MOUSE_BUTTON_WHEEL_UP, true)
			_mouse_button(MOUSE_BUTTON_WHEEL_DOWN if rs.y > 0.0 else MOUSE_BUTTON_WHEEL_UP, false)
		_overlay.queue_redraw()
		return
	if sprint and not moving():
		sprint = false
	_look(delta)


func _snap_near() -> void:
	var best: Control = null
	var bd := 48.0
	for c in _usables():
		var d := _screen_rect(c).get_center().distance_to(_cursor)
		if d < bd:
			bd = d
			best = c
	if best:
		_point_at(best)


func _triggers() -> void:
	var rt := Input.get_joy_axis(device, JOY_AXIS_TRIGGER_RIGHT)
	var lt := Input.get_joy_axis(device, JOY_AXIS_TRIGGER_LEFT)
	var rt_on := rt >= TRIGGER_ON or (_rt and rt > TRIGGER_OFF)
	var lt_on := lt >= TRIGGER_ON or (_lt and lt > TRIGGER_OFF)
	for t in [["rt", rt_on, _rt], ["lt", lt_on, _lt]]:
		if t[1] == t[2]:
			continue
		if t[0] == "rt":
			_rt = rt_on
		else:
			_lt = lt_on
		if _capture.is_valid():
			if t[1]:
				_finish_capture("lt+rt" if t[0] == "rt" and _lt else String(t[0]))
			continue
		if t[1] and not world_mode():
			continue                                       # (not in a window)
		# LT + RT: RT pressed while LT is held is its own input (Parry Only by default), when it's bound
		var input := String(t[0])
		if input == "rt" and t[1] and _lt and bindings.has("lt+rt"):
			input = "lt+rt"
			_rt_chord = true
		elif input == "rt" and not t[1] and _rt_chord:
			input = "lt+rt"
			_rt_chord = false
		var act := String(bindings.get(input, ""))
		if act == "":
			continue
		if t[1]:
			_start(input, act)
		else:
			_finish(input)


func _look(delta: float) -> void:
	var p := _player()
	if p == null:
		return
	var rs := _stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y)
	if bar and is_instance_valid(bar) and bar.radial_shown():
		return
	if _zoom != 0 and p.has_method("pad_zoom"):
		p.call("pad_zoom", float(_zoom) * ZOOM_SPEED * 0.7 * delta)
	# LB + RB held: the right stick up / down zooms the camera in / out (owner 2026-11-12)
	if layer == 3:
		if absf(rs.y) > 0.0 and p.has_method("pad_zoom"):
			p.call("pad_zoom", rs.y * ZOOM_SPEED * delta)
		return
	# locked on: a flick sideways is the next target that way (the camera stays on the lock)
	if ac and is_instance_valid(ac) and bool(ac.call("_locked")):
		if _flick == 0 and absf(rs.x) >= FLICK_ON:
			_flick = 1 if rs.x > 0.0 else -1
			ac.call("pad_lock_cycle", _flick)
		elif absf(rs.x) < FLICK_OFF:
			_flick = 0
		rs.x = 0.0
	if rs == Vector2.ZERO:
		return
	var curved := Vector2(signf(rs.x) * pow(absf(rs.x), LOOK_CURVE), signf(rs.y) * pow(absf(rs.y), LOOK_CURVE))
	if invert_look:
		curved.y = -curved.y
	p.call("pad_look", curved.x * LOOK_YAW * look_speed * delta, curved.y * LOOK_PITCH * look_speed * delta)


func _release_all() -> void:
	for n in _held_actions.keys():
		_finish(n)
	_rt = false
	_lt = false
	Keybinds.pad_held.clear()
	if _a_drag:
		if _carrying:
			get_viewport().gui_cancel_drag()
		_release_left()
	_down.clear()
	_pending.clear()
	sprint = false
	sprint_held = false
	_zoom = 0
	if layer != 0:
		layer = 0
		layer_changed.emit(0)
	_cursor_shown = false
	_overlay.visible = false


# ---------------------------------------------------------------- the pointer, the frame, the hints

const GLYPH_COLORS := {"a": Color(0.38, 0.74, 0.25), "b": Color(0.86, 0.25, 0.2), "x": Color(0.26, 0.5, 0.95),
		"y": Color(0.95, 0.78, 0.2)}


static func glyph(ci: CanvasItem, at: Vector2, button: String, r := 7.0) -> void:
	var font := UiArt.font()
	var col: Color = GLYPH_COLORS.get(button, Color(0.62, 0.6, 0.56))
	ci.draw_circle(at, r, Color(0.05, 0.05, 0.05, 0.9))
	ci.draw_circle(at, r - 1.0, col)
	var t: String = {"up": "^", "down": "v", "left": "<", "right": ">"}.get(button, String(NAMES.get(button, button)))
	var fs := int(r * 1.3)
	var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	ci.draw_string(font, at + Vector2(-w * 0.5, fs * 0.38), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.05, 0.05, 0.05))


func _draw_overlay() -> void:
	var f := focused()
	if f and not _carrying:
		var r := _screen_rect(f).grow(2.0)
		_overlay.draw_rect(r, Color(1.0, 0.85, 0.4, 0.12))
		_overlay.draw_rect(r, Color(1.0, 0.85, 0.4, 0.95), false, 2.0)
	_draw_hints(f)
	var s := 1.4
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(0, 17), Vector2(4.5, 13), Vector2(7.5, 20), Vector2(10, 19),
			Vector2(7, 12), Vector2(12.5, 12)])
	for i in pts.size():
		pts[i] = _cursor + pts[i] * s
	_overlay.draw_colored_polygon(pts, Color(0.95, 0.88, 0.62))
	var outline := pts.duplicate()
	outline.append(pts[0])
	_overlay.draw_polyline(outline, Color(0.1, 0.07, 0.03), 1.5, true)


## The strip under the element's window: what each button does here.
func _draw_hints(f: Control) -> void:
	var acts := actions_for(f)
	if acts.is_empty():
		return
	var font := UiArt.font()
	var fs := int(round(10.0 * maxf(1.0, _ui_scale())))
	var r := 8.0 * maxf(1.0, _ui_scale())
	var w := 0.0
	for e in acts:
		w += r * 2.0 + 4.0 + font.get_string_size(String(e[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 14.0
	var anchor := Rect2(_cursor, Vector2(1, 1))
	var win := _window_of(f) if f else null
	if win and win.is_visible_in_tree():
		anchor = _screen_rect(win)
	elif f:
		anchor = _screen_rect(f)
	var vp := get_viewport().get_visible_rect().size
	var h := r * 2.0 + 8.0
	var at := Vector2(anchor.get_center().x - w * 0.5, anchor.end.y + 4.0)
	if at.y + h > vp.y:
		at.y = anchor.position.y - h - 4.0                 # (no room under it: over it)
	at = at.clamp(Vector2.ZERO, (vp - Vector2(w, h)).max(Vector2.ZERO))
	_overlay.draw_rect(Rect2(at, Vector2(w, h)), Color(0.06, 0.055, 0.05, 0.92))
	_overlay.draw_rect(Rect2(at, Vector2(w, h)), Color(0.62, 0.5, 0.28), false, 1.0)
	var x := at.x + 8.0
	for e in acts:
		glyph(_overlay, Vector2(x + r, at.y + h * 0.5), String(e[0]), r)
		x += r * 2.0 + 4.0
		_overlay.draw_string(font, Vector2(x, at.y + h * 0.5 + fs * 0.36), String(e[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
				UiArt.CREAM)
		x += font.get_string_size(String(e[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 14.0
