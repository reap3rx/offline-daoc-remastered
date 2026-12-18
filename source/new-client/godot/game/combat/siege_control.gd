extends Node
## (claude 2026-12-13, siege controls) Siege weapons in action combat, and placing a deploy kit.
##
## Controlling: active while the server says you operate a siege weapon (its SiegeWeaponInterface - ServerWorld hands
## every siege_window / siege_close here). In action combat the classic siege window is hidden and a compact HUD shows
## the weapon (name, what it is doing and how long, a READY light, ammunition, health, what is queued); the mouse aims:
##   RMB  aim - a catapult / trebuchet at the ground under the crosshair (its landing ring: green inside the weapon's
##        reach, red outside), a ballista at the reticle's target (up to 100 m) or the keep door under the crosshair, a
##        ram at the door under the crosshair. The server queues an aim pressed while it is still arming.
##   LMB  fire (queued by the server until armed and aimed)     Wheel  next / previous ammunition (when it has any)
##   R    repair (a field siege repair kit, or woodworking)     X      stop moving
##   W    (a weapon that moves) roll it 10 m ahead the way you look, every 2 s - you walk along with it
##   F    let go of it
## Melee, the bow, weapon drawing and sprint are off meanwhile; the camera pulls back and comes in again on release.
## Classic mode keeps the classic window (its X lets go) and the ground target follows the cursor without a spell reach.
##
## Placing (both modes): using a catapult / trebuchet / ballista deploy kit from the bags (Server.use_entry asks
## try_place first) shows the engine where the crosshair (action combat) or the mouse (classic) meets the ground, green
## within 20 m of you on walkable ground, red otherwise. LMB / Interact sets it up there (/siegeplace - the server checks
## the spot again), RMB / Esc cancels. A ram kit is used as before (it needs a door target).

const KIND_NAMES := {1: "CATAPULT", 2: "TREBUCHET", 3: "BALLISTA", 4: "RAM", 5: "BOILING OIL"}
## The server's reach (GameSiegeCatapult 1000-3000, GameSiegeTrebuchet 2000-5000, GameSiegeBallista 50-4000 units)
## when the window packet doesn't carry it.
const RANGES_M := {1: [25.0, 75.0], 2: [50.0, 125.0], 3: [1.25, 100.0]}
const SPLASH_M := 150.0 * 0.025           # GameSiegeCatapult.AttackRadius: the landing ring
const BALLISTA_RETICLE_M := 100.0
const DOOR_PICK_M := 100.0
const SIEGE_CAM_M := 12.0                  # (Player.CAM_MAX is 12.5)
const MOVE_AHEAD_M := 10.0
const MOVE_COOLDOWN_MS := 2000
const CLOSE_GRACE_MS := 400                # PreAction closes and reopens the window on a re-aim: not a release
const PLACE_RANGE_M := 20.0                # PlayerSiegeControls.PLACE_RANGE (800 units)
const PLACE_HEIGHT_M := 10.0               # ... PLACE_MAX_HEIGHT (400 units)
const PLACE_SLOPE := 0.75                  # the ground's normal: up at least this much (about 41 degrees)
## The deploy kits' engines (scripts/siege/SummonSiege*.cs models): catapult 0xA26, trebuchet 0xA2E, ballista 0xA55.
const PLACE_MODELS := {1: 2598, 2: 2606, 3: 2645}
## Every siege engine model (objects.csv): catapult, trebuchet, ballista, the rams (2600-2602, mini 2605), the
## cauldron (0xA2F).
const ENGINE_MODELS := [2598, 2606, 2645, 2600, 2601, 2602, 2605, 2607]

var ac                                     # ActionCombatMode (untyped: preloaded scripts, no class cache needed)
var viewer: Node
var active := false                        # you control a siege weapon
var data := {}                             # the last siege_window packet (DaocClient)
var kind := 0                              # KIND_NAMES
var min_m := -1.0
var max_m := -1.0
var _close_at := 0
var _time_left := 0.0
var _time_total := 0.0
var _last_action := -1
var _cam_saved := -1.0
var _ac_was := false
var _move_ready_at := 0
var _aim_point := Vector3.INF              # catapult / trebuchet: the ground under the crosshair
var _aim_ok := false
var _ring: MeshInstance3D
var _ring_mat: StandardMaterial3D
var _layer: CanvasLayer
var _hud: Control
# placing
var placing := false
var _place_slot := -1
var _place_kind := 0
var _place_pos := Vector3.INF
var _place_ok := false
var _place_why := ""
var _preview: Node3D
var _preview_mats: Array = []


func setup(a) -> void:
	ac = a
	viewer = a.viewer
	_layer = CanvasLayer.new()
	_layer.layer = 5
	add_child(_layer)
	_hud = Control.new()
	_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.draw.connect(_draw_hud)
	_layer.add_child(_hud)


func _player() -> Player:
	return viewer.player if viewer else null


func _ac_on() -> bool:
	return ac != null and bool(ac.on)


## A siege engine (its view): Interact takes control of it without making it your target.
static func is_engine(n) -> bool:
	return n != null and is_instance_valid(n) and n.info is Dictionary and n.info.has("object_model") \
			and int(n.info.object_model) in ENGINE_MODELS


## Action combat's reticle reaches further while you work a ballista.
func reticle_range(normal: float) -> float:
	return BALLISTA_RETICLE_M if active and kind == 3 and _ac_on() else normal


## ... and picks nothing while you work a catapult / trebuchet / ram: they aim at the ground or a door, and a target
## the reticle picked meanwhile would be newer than your ground target (the server aims at the newer of the two).
func reticle_off() -> bool:
	return active and kind in [1, 2, 4] and _ac_on()


## Sprint is off while you control a siege weapon.
func controlling() -> bool:
	return active


# ---------------------------------------------------------------- the server's siege window

func on_window(k: String, d: Dictionary) -> void:
	if k == "siege_close":
		if active:
			_close_at = Time.get_ticks_msec() + CLOSE_GRACE_MS
		return
	_close_at = 0
	data = d
	var t := float(d.get("time", 0)) / 10.0
	var act := int(d.get("action", 0))
	if act != _last_action or t > _time_total + 0.15:
		_time_total = t
	_last_action = act
	_time_left = t
	kind = int(d.get("siege_kind", 0))
	if kind == 0:
		var nm := String(d.get("name", "")).to_lower()
		for w in [["trebuchet", 2], ["catapult", 1], ["ballista", 3], ["ram", 4], ["oil", 5], ["cauldron", 5]]:
			if nm.contains(String(w[0])):
				kind = int(w[1])
				break
	var r: Array = RANGES_M.get(kind, [-1.0, -1.0])
	min_m = float(d.min_range) * 0.025 if d.has("min_range") and int(d.min_range) != 0xFFFF else float(r[0])
	max_m = float(d.max_range) * 0.025 if d.has("max_range") and int(d.max_range) != 0xFFFF else float(r[1])
	if not active:
		_begin()


func _begin() -> void:
	active = true
	_ac_was = _ac_on()
	if _ac_was:
		_enter_action_view()


func _end() -> void:
	active = false
	_close_at = 0
	data = {}
	kind = 0
	_aim_point = Vector3.INF
	if _ring:
		_ring.visible = false
	_leave_action_view()
	_hud.queue_redraw()


func _enter_action_view() -> void:
	var ui = viewer.get("ui") if viewer else null
	var w = ui.get("siege") if ui else null
	if w != null and is_instance_valid(w) and w.visible:
		w.server_hide()                                    # (hidden, not let go)
	var p := _player()
	if p and _cam_saved < 0.0:
		_cam_saved = float(p.cam_distance)
		p.cam_distance = maxf(float(p.cam_distance), SIEGE_CAM_M)


func _leave_action_view() -> void:
	var p := _player()
	if p and _cam_saved > 0.0:
		p.cam_distance = _cam_saved
	_cam_saved = -1.0


## The engine you control (its NpcState, by the window's object id).
func _engine_pos() -> Vector3:
	var npcs = viewer.get("npcs") if viewer else null
	if npcs == null or not ("by_oid" in npcs):
		return Vector3.INF
	var st = npcs.by_oid.get(int(data.get("oid", 0)))
	if st == null:
		return Vector3.INF
	return st.pos


func _cmd(action: int, arg := 0) -> void:
	if Server.client:
		Server.client.call("SiegeCommand", action, arg)


# ---------------------------------------------------------------- input (ActionCombatMode._input asks first)

## True when the event was taken.
func handle_input(event: InputEvent) -> bool:
	if placing:
		return _placing_input(event)
	if not active or not _ac_on():
		return false
	var p := _player()
	if p == null or p.dead or not p.input_enabled or p._ui_typing() or p.action_cursor:
		return false
	if not (event is InputEventKey or event is InputEventMouseButton):
		return false
	var down: bool = event.is_pressed() and not event.is_echo()
	var mouse := event is InputEventMouseButton
	# fire / aim: the mouse buttons and whatever the attack / parry / bow buttons are bound to - presses and releases
	# are both taken, so no swing, parry or bow draw starts (and no weapon is drawn)
	if (mouse and event.button_index == MOUSE_BUTTON_LEFT) or Keybinds.matches(event, "ac_attack") \
			or Keybinds.matches(event, "ac_shot"):
		if down:
			_fire()
		return true
	if (mouse and event.button_index == MOUSE_BUTTON_RIGHT) or Keybinds.matches(event, "ac_parry") \
			or Keybinds.matches(event, "ac_crit_shot") or Keybinds.matches(event, "ac_parry_only"):
		if down:
			_aim()
		return true
	if Keybinds.matches(event, "ac_dodge") or Keybinds.matches(event, "ac_style"):
		return true                                        # (no dodging off the weapon)
	if not down:
		return false
	if mouse and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var ammo: Array = data.get("ammo", [])
		if ammo.is_empty():
			return false                                   # (no ammunition to choose: the wheel zooms as ever)
		_cycle_ammo(1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1)
		return true
	if Keybinds.pressed(event, "ac_interact"):
		_cmd(8)                                            # let go
		return true
	if event is InputEventKey and not event.shift_pressed and not event.ctrl_pressed and not event.alt_pressed:
		var k: Key = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		if k == KEY_R:
			_cmd(6)                                        # repair
			return true
		if k == KEY_X:
			_cmd(9)                                        # stop
			return true
	if Keybinds.pressed(event, "move_forward") and bool(data.get("can_move", false)):
		_move_ahead()
		return false                                       # (you walk along with it: the key still moves you)
	return false


func _fire() -> void:
	_cmd(4 if kind != 4 else 10)                           # (a ram swings)


func _aim() -> void:
	var npcs = viewer.get("npcs") if viewer else null
	match kind:
		1, 2:
			if _aim_point == Vector3.INF:
				PlayerData.message.emit("There is no ground there to aim at.", "system")
				return
			if viewer.has_method("_send_gt"):
				viewer._send_gt(_aim_point)                # the server aims at the newer of ground target / target
		3:
			if not _target_door_at_crosshair(npcs):
				var aim = ac.get("_aim")
				if aim != null and is_instance_valid(aim) and aim.state.alive and npcs and npcs.target != aim:
					ac._select_quiet(aim)
		4:
			_target_door_at_crosshair(npcs)
	_cmd(3)


## The keep door under the crosshair becomes your target (as a click on it, without asking it to open).
func _target_door_at_crosshair(npcs) -> bool:
	var p := _player()
	if p == null or p.camera == null or npcs == null or not ("doors" in npcs):
		return false
	var centre := get_viewport().get_visible_rect().size * 0.5
	var from: Vector3 = p.camera.project_ray_origin(centre)
	var to: Vector3 = from + p.camera.project_ray_normal(centre) * DOOR_PICK_M
	var q := PhysicsRayQueryParameters3D.create(from, to, ZoneDoor.PICK_LAYER | ZoneLoader.LAYER_WALL)
	var hit := p.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or not hit.collider.has_meta("door"):
		return false
	var door: ZoneDoor = hit.collider.get_meta("door")
	if door == null or not is_instance_valid(door) or door.door_id < 0:
		return false
	var info: Dictionary = npcs.doors.get(door.door_id, {})
	if info.is_empty() or Server.client == null:
		return false
	npcs.target = null
	npcs.target_object = 0
	npcs.target_door = int(info.oid)
	PlayerData.set_target({"name": String(info.name) if String(info.name) != "" else "door", "level": 0,
			"con_color": Color.WHITE, "health": float(info.health) / 100.0})
	Server.client.call("Target", int(info.oid), 0x8000 | 0x6000)
	return true


func _cycle_ammo(step: int) -> void:
	var ammo: Array = data.get("ammo", [])
	if ammo.is_empty():
		return
	var cur := int(data.get("ammo_slot", 0))
	var at := 0
	for i in ammo.size():
		if int((ammo[i] as Dictionary).get("index", -1)) == cur:
			at = i
			break
	at = posmod(at + step, ammo.size())
	var idx := int((ammo[at] as Dictionary).get("index", 0))
	data["ammo_slot"] = idx
	_cmd(1, idx)


func _move_ahead() -> void:
	var now := Time.get_ticks_msec()
	if now < _move_ready_at:
		return
	var p := _player()
	var from := _engine_pos()
	if p == null or p.camera == null or from == Vector3.INF or not viewer.has_method("_send_gt"):
		return
	var fwd: Vector3 = -p.camera.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length() < 0.01:
		return
	var xz := from + fwd.normalized() * MOVE_AHEAD_M
	var q := PhysicsRayQueryParameters3D.create(Vector3(xz.x, xz.y + 20.0, xz.z), Vector3(xz.x, xz.y - 40.0, xz.z),
			ZoneLoader.LAYER_FLOOR)
	var down := p.get_world_3d().direct_space_state.intersect_ray(q)
	if down.is_empty():
		return
	_move_ready_at = now + MOVE_COOLDOWN_MS
	viewer._send_gt(down.position)
	_cmd(5)


# ---------------------------------------------------------------- placing a deploy kit

## A bag slot used (Server.use_entry): a catapult / trebuchet / ballista kit starts placing instead. False: use it.
func try_place(slot: int) -> bool:
	if slot < 40 or slot > 79 or Server.client == null:
		return false
	var nm := String(ItemDb.item("srv:%d" % slot).get("name", "")).to_lower()
	var k := 0
	for w in [["trebuchet", 2], ["catapult", 1], ["ballista", 3]]:
		if nm.contains(String(w[0])):
			k = int(w[1])
			break
	if k == 0:
		return false                                       # (a ram kit, anything else: used as always)
	_cancel_place()
	var model := WeaponModels.make_world(int(PLACE_MODELS[k]))
	if model == null:
		return false                                       # (no model to show: the kit drops it at your feet)
	placing = true
	_place_slot = slot
	_place_kind = k
	_preview = model
	_preview_mats.clear()
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.3, 1.0, 0.4, 0.45)
	_preview_mats.append(mat)
	for g in model.find_children("*", "GeometryInstance3D", true, false):
		(g as GeometryInstance3D).material_override = mat
		(g as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	viewer.add_child(model)
	model.visible = false
	PlayerData.message.emit("Place the %s: %s sets it up, %s or Esc cancels." % [String(KIND_NAMES[k]).to_lower(),
			"Left click / Interact" if _ac_on() else "Left click", "Right click"], "system")
	return true


func _placing_input(event: InputEvent) -> bool:
	if not (event is InputEventKey or event is InputEventMouseButton):
		return false
	var p := _player()
	if p == null or p._ui_typing():
		return false
	var mouse := event is InputEventMouseButton
	if mouse and not _ac_on() and get_viewport().gui_get_hovered_control() != null:
		return false                                       # (classic: a click on a window is the window's)
	if mouse and _ac_on() and p.action_cursor:
		return false
	var down: bool = event.is_pressed() and not event.is_echo()
	if (mouse and event.button_index == MOUSE_BUTTON_RIGHT) or (event is InputEventKey and event.keycode == KEY_ESCAPE):
		if down:
			_cancel_place()
			PlayerData.message.emit("Placement cancelled.", "system")
		return true
	if (mouse and event.button_index == MOUSE_BUTTON_LEFT) or Keybinds.matches(event, "ac_attack") \
			or Keybinds.matches(event, "ac_shot") or Keybinds.pressed(event, "ac_interact"):
		if down:
			_confirm_place()
		return true
	return false


func _confirm_place() -> void:
	if not _place_ok or _place_pos == Vector3.INF:
		PlayerData.message.emit(_place_why if _place_why != "" else "You can't set it up there.", "error")
		return
	var npcs = viewer.get("npcs") if viewer else null
	if npcs == null or not npcs.has_method("_current_zone"):
		_cancel_place()
		return
	var r := Server.to_region(int(npcs._current_zone()), _place_pos)
	Server.command("/siegeplace %d %d %d %d" % [_place_slot, int(round(r.x)), int(round(r.y)), int(round(r.z))])
	_cancel_place()


func _cancel_place() -> void:
	placing = false
	_place_slot = -1
	_place_pos = Vector3.INF
	_place_ok = false
	if _preview and is_instance_valid(_preview):
		_preview.queue_free()
	_preview = null
	if _hud:
		_hud.queue_redraw()


func _place_tick() -> void:
	var p := _player()
	if p == null or p.camera == null or p.dead or String(ItemDb.item("srv:%d" % _place_slot).get("name", "")) == "":
		_cancel_place()                                    # (dead, or the kit left the bag)
		return
	var screen: Vector2 = get_viewport().get_visible_rect().size * 0.5 \
			if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else get_viewport().get_mouse_position()
	var from: Vector3 = p.camera.project_ray_origin(screen)
	var to: Vector3 = from + p.camera.project_ray_normal(screen) * 120.0
	var q := PhysicsRayQueryParameters3D.create(from, to, ZoneLoader.LAYER_FLOOR | ZoneLoader.LAYER_WALL)
	var hit := p.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		_place_pos = Vector3.INF
		_place_ok = false
		_place_why = "There is no ground there."
		_preview.visible = false
		return
	_place_pos = hit.position
	var flat: Vector3 = _place_pos - p.global_position
	var rise := flat.y
	flat.y = 0.0
	_place_why = ""
	if flat.length() > PLACE_RANGE_M or absf(rise) > PLACE_HEIGHT_M:
		_place_why = "That spot is too far away (20 m at most)."
	elif (hit.normal as Vector3).y < PLACE_SLOPE:
		_place_why = "The ground there is too steep."
	_place_ok = _place_why == ""
	_preview.visible = true
	_preview.global_position = _place_pos
	if flat.length() > 0.5:
		_preview.rotation.y = atan2(flat.x, flat.z)        # facing away from you (the server's PlacedHeading)
	var col := Color(0.3, 1.0, 0.4, 0.45) if _place_ok else Color(1.0, 0.25, 0.2, 0.45)
	for m in _preview_mats:
		(m as StandardMaterial3D).albedo_color = col


# ---------------------------------------------------------------- every frame

func _process(delta: float) -> void:
	if placing:
		_place_tick()
	if _close_at > 0 and Time.get_ticks_msec() >= _close_at:
		_end()
	if not active:
		if placing:
			_hud.queue_redraw()                            # (the placing crosshair)
		return
	_time_left = maxf(0.0, _time_left - delta)
	var on := _ac_on()
	if on != _ac_was:                                      # action combat turned on / off while you work it
		_ac_was = on
		var ui = viewer.get("ui") if viewer else null
		if on:
			_enter_action_view()
		else:
			_leave_action_view()
			if ui and ui.has_method("siege_window_open"):
				ui.siege_window_open(data)                 # (the classic window back)
	_aim_tick(on)
	_hud.queue_redraw()


## Catapult / trebuchet in action combat: the ground under the crosshair (no spell reach) and its landing ring.
func _aim_tick(on: bool) -> void:
	_aim_point = Vector3.INF
	if not on or kind not in [1, 2] or viewer == null or not viewer.has_method("_gt_ray"):
		if _ring:
			_ring.visible = false
		return
	var p := _player()
	if p == null or p.action_cursor:
		if _ring:
			_ring.visible = false
		return
	var hit = viewer._gt_ray(get_viewport().get_visible_rect().size * 0.5)
	if hit == null:
		if _ring:
			_ring.visible = false
		return
	_aim_point = hit
	var eng := _engine_pos()
	var d := -1.0
	if eng != Vector3.INF:
		d = Vector2(_aim_point.x - eng.x, _aim_point.z - eng.z).length()
	_aim_ok = d >= 0.0 and (min_m < 0.0 or d >= min_m) and (max_m < 0.0 or d <= max_m)
	if _ring == null or not is_instance_valid(_ring):
		_ring = MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = SPLASH_M - 0.25
		torus.outer_radius = SPLASH_M
		torus.rings = 48
		_ring.mesh = torus
		_ring.scale = Vector3(1.0, 0.15, 1.0)
		_ring_mat = StandardMaterial3D.new()
		_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ring_mat.no_depth_test = true                     # (seen over the ground's bumps)
		_ring.material_override = _ring_mat
		_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		viewer.add_child(_ring)
	_ring.visible = true
	_ring.global_position = _aim_point + Vector3(0, 0.15, 0)
	_ring_mat.albedo_color = Color(0.35, 1.0, 0.45, 0.85) if _aim_ok else Color(1.0, 0.3, 0.25, 0.85)


# ---------------------------------------------------------------- the siege HUD

func _ready_now() -> bool:
	return int(data.get("state", -1)) == 3 and _time_left <= 0.05 if data.has("state") \
			else String(data.get("name", "")).contains("(Ready)")


func _state_text() -> String:
	var acts := ["", "AIMING", "ARMING", "LOADING", "FIRING"]
	var a := int(data.get("action", 0))
	if _time_left > 0.05 and a > 0 and a < acts.size():
		return "%s  %.1fs" % [acts[a], _time_left]
	if _ready_now():
		return "READY"
	var st := int(data.get("state", -1))
	if st == 1:
		return "ARMED - AIM (RMB)"
	if st == 2:
		return "AIMED - ARMING"
	return "IDLE"


func _draw_hud() -> void:
	if GameUI.interface_hidden:
		return
	if placing and _ac_on():
		var c := _hud.size * 0.5
		var col := Color(0.35, 1.0, 0.45, 0.95) if _place_ok else Color(1.0, 0.35, 0.3, 0.95)
		_hud.draw_arc(c, 10.0, 0.0, TAU, 32, col, 2.0)
	if not active or not _ac_on():
		return
	var font := UiArt.font(true)
	var size := Vector2(300, 96)
	var at := Vector2((_hud.size.x - size.x) * 0.5, _hud.size.y - size.y - 150.0)
	_hud.draw_rect(Rect2(at, size), Color(0.05, 0.04, 0.03, 0.72))
	_hud.draw_rect(Rect2(at, size), UiArt.GOLD, false, 1.0)
	var nm := String(data.get("name", "siege weapon"))
	var paren := nm.find(" (")
	if paren > 0:
		nm = nm.substr(0, paren)
	_hud.draw_string(font, at + Vector2(10, 16), nm.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, size.x - 60, 12, UiArt.GOLD_HI)
	if data.has("health"):
		_hud.draw_string(font, at + Vector2(size.x - 60, 16), "%d%%" % int(data.health), HORIZONTAL_ALIGNMENT_RIGHT, 50, 11,
				UiArt.GREEN if int(data.health) > 50 else UiArt.RED)
	# the READY light and what it is doing
	var is_ready := _ready_now()
	_hud.draw_circle(at + Vector2(16, 34), 6.0, Color(0.3, 1.0, 0.4) if is_ready else Color(0.25, 0.22, 0.18))
	_hud.draw_arc(at + Vector2(16, 34), 6.0, 0.0, TAU, 20, UiArt.GOLD, 1.0)
	var state := _state_text()
	var q := int(data.get("queued", 0))
	if q & 1:
		state += "  · AIM QUEUED"
	if q & 2:
		state += "  · FIRE QUEUED"
	_hud.draw_string(font, at + Vector2(28, 38), state, HORIZONTAL_ALIGNMENT_LEFT, size.x - 36, 10,
			UiArt.GREEN if is_ready else UiArt.CREAM)
	# progress of the current action
	var bar := Rect2(at + Vector2(10, 46), Vector2(size.x - 20, 5))
	_hud.draw_rect(bar, Color(0, 0, 0, 0.6))
	if _time_total > 0.05:
		var f := clampf(1.0 - _time_left / _time_total, 0.0, 1.0)
		_hud.draw_rect(Rect2(bar.position, Vector2(bar.size.x * f, bar.size.y)), UiArt.GOLD)
	elif is_ready:
		_hud.draw_rect(bar, Color(0.3, 1.0, 0.4, 0.8))
	# ammunition and range
	var line := ""
	var ammo: Array = data.get("ammo", [])
	for a in ammo:
		if int((a as Dictionary).get("index", -1)) == int(data.get("ammo_slot", -2)):
			line = "AMMO: " + String((a as Dictionary).get("name", "")).to_upper()
	if kind in [1, 2] and _aim_point != Vector3.INF:
		var eng := _engine_pos()
		if eng != Vector3.INF:
			var d := Vector2(_aim_point.x - eng.x, _aim_point.z - eng.z).length()
			line += ("   " if line != "" else "") + "RANGE %d M (%d-%d)" % [int(d), int(min_m), int(max_m)]
	elif kind == 3:
		line += ("   " if line != "" else "") + "REACH %d M" % int(max_m)
	if line != "":
		_hud.draw_string(font, at + Vector2(10, 66), line, HORIZONTAL_ALIGNMENT_LEFT, size.x - 20, 10,
				UiArt.GREEN if (kind not in [1, 2] or _aim_ok) else UiArt.RED)
	var hints := "LMB %s  RMB AIM  F RELEASE  R REPAIR  X STOP" % ("SWING" if kind == 4 else "FIRE")
	if bool(data.get("can_move", false)):
		hints += "  W MOVE"
	if not ammo.is_empty():
		hints += "  WHEEL AMMO"
	_hud.draw_string(font, at + Vector2(10, 86), hints, HORIZONTAL_ALIGNMENT_LEFT, size.x - 20, 9, UiArt.DIM)
