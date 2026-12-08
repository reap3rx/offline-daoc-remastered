extends Node
## The GM build tool (owner 2026-12-05: "Build the GM placement tool (it should be available in tools section of the
## options menu, when I enable GM mode there) and make the UI as friendly as possible ... Easily picking them up and
## rotating them/deleting them, naming them, etc. ... I'll do it all mouse and keyboard"). Options > TOOLS > BUILD TOOL
## (or /build) opens ui/build_window.gd. Pick a model from the window and it follows the cursor as a ghost: the wheel
## steps through its category, Shift+wheel turns it, Ctrl+wheel raises / lowers it, Alt+wheel sizes it, a left click
## puts it down. Click a placed piece to select it: name it, note what it's for, turn / raise / size it, move, copy or
## delete it. Every piece is kept (world/gm_builds.gd: user://world/gm_builds.json) with its name, its place, its note
## and when - and drawn by the zone (ZoneLoader.make_gm_piece) from then on. A child of the zone viewer: its _input
## comes before the viewer's and the player's, so the clicks and the wheel it uses stop here.

const Store := preload("res://game/world/gm_builds.gd")
const BuildWindow := preload("res://game/ui/build_window.gd")
const CATALOG := "res://game/world/gm_catalog.json"
const REACH_M := 300.0
const SAVE_AFTER_S := 0.5

var viewer                                   # the zone viewer (zone_viewer.gd)
var window                                   # ui/build_window.gd
var labels_on := true
var category := ""
var sticky_group := ""                       # the PLACE you typed last: new pieces start in it

var _cats := {}                              # category -> [catalog item]
var _order: Array = []
var _held := {}                              # the piece in hand (holding) or selected: an entry + "lift"
var _holding := false
var _moving := {}                            # holding a placed piece: {zid, entry} as it was (put back on cancel)
var _ghost: Node3D
var _ghost_key := ""
var _sel_zid := -1                           # the selected piece's zone
var _ring: MeshInstance3D
var _labels: Array = []
var _rdown := Vector2.INF
var _rdrag := 0.0                            # how far the mouse moved with the right button down
var _eat_release := false
var _mouse := Vector2.ZERO                   # the cursor, while it's free (the camera drag parks it)
var _save_left := 0.0
var _pending := {}                           # the selected piece's fields to save once the wheel stops
var _hover_text := ""


# ---------------------------------------------------------------- open / close

func toggle() -> void:
	if window and window.visible:
		window.hide_window()
		return
	if Server.priv_level <= 1:
		PlayerData.message.emit("The build tool is a GM tool: turn on GM MODE (Options > Tools).", "system")
		return
	if window == null:
		_load_catalog()
		var ui = viewer.ui
		window = BuildWindow.new()
		window.tool_ref = self
		window.resizable = true
		window.patch = [6, 19, 13, 33]
		window.min_size = BuildWindow.BODY
		window.max_size = BuildWindow.BODY
		window.size = BuildWindow.BODY
		var at := Vector2(ui.area().x - BuildWindow.BODY.x - 20, 60)
		window.setup("gmbuild", "interact", Rect2(), at)
		ui._add(window, at, false)
		window.build()
		window.closed.connect(_closed)
		if category == "" and not _order.is_empty():
			category = "Houses & Huts" if _cats.has("Houses & Huts") else String(_order[0])
	window.show_window()
	window.show_category()
	_show_labels()
	window.say("Pick a model from the list, or click a placed piece.")


func _closed() -> void:
	drop()
	_clear_labels()


func active() -> bool:
	return window != null and window.visible


# ---------------------------------------------------------------- the catalog

func _load_catalog() -> void:
	_cats.clear()
	_order.clear()
	if not FileAccess.file_exists(CATALOG):
		push_warning("build tool: no " + CATALOG)
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(CATALOG))
	if not (d is Dictionary) or not (d.get("categories") is Dictionary):
		return
	for c in d.categories:
		var items: Array = []
		for it in d.categories[c]:
			if it is Dictionary and FileAccess.file_exists("res://content/zones/zone%03d/%s" % [int(it.zone), String(it.file)]):
				var item: Dictionary = it.duplicate()
				item["cat"] = String(c)
				items.append(item)
		if not items.is_empty():
			_cats[String(c)] = items
			_order.append(String(c))


func categories() -> Array:
	return _order


func items_in(c: String) -> Array:
	return _cats.get(c, [])


func search(words: String) -> Array:
	var out: Array = []
	for c in _order:
		for it in _cats[c]:
			if String(it.name).to_lower().contains(words) or String(it.file).to_lower().contains(words):
				out.append(it)
	return out


func set_category(c: String) -> void:
	category = c
	if window:
		window.show_category()


# ---------------------------------------------------------------- what the window shows

func is_holding() -> bool:
	return _holding


func current() -> Dictionary:
	return _held


func can_undo() -> bool:
	return Store.can_undo()


func file_path() -> String:
	return Store.path()


func zone_name() -> String:
	var z: ZoneLoader = viewer.zone
	return String(z.info.get("name", "")) if z else ""


func zone_count() -> int:
	var z: ZoneLoader = viewer.zone
	return Store.count(int(z.info.get("id", -1))) if z else 0


func _refresh() -> void:
	if window:
		window.refresh()


func _say(t: String) -> void:
	if window:
		window.say(t)


# ---------------------------------------------------------------- holding

## A model from the list in hand (what you held before is let go; a selected piece is deselected).
func pick_up(item: Dictionary) -> void:
	var keep := {}
	if _holding:
		keep = _held
	elif not _held.is_empty():
		_deselect()
	_holding = true
	_moving = {}
	_held = {"model": String(item.name), "cat": String(item.cat), "file": String(item.file), "zone": int(item.zone),
			"ambient": bool(item.get("ambient", false)), "yaw": float(keep.get("yaw", 0.0)),
			"scale": float(keep.get("scale", 1.0)), "lift": float(keep.get("lift", 0.0)),
			"name": String(keep.get("name", "")), "group": String(keep.get("group", sticky_group)),
			"note": String(keep.get("note", "")), "clear": float(keep.get("clear", 0.0))}
	if String(item.cat) != category and window and window._search.text == "":
		category = String(item.cat)
		window.show_category()
	_make_ghost()
	_refresh()
	_say("Holding %s: left click to put it down." % String(item.name))


## The next / previous model of the category in hand (the wheel).
func _cycle(step: int) -> void:
	var items := items_in(String(_held.get("cat", category)))
	if items.is_empty():
		return
	var i := 0
	for k in items.size():
		if String(items[k].file) == String(_held.file) and int(items[k].zone) == int(_held.zone):
			i = k
			break
	pick_up(items[(i + step + items.size()) % items.size()])


## Let go of what's in hand (a placed piece being moved goes back where it was) and deselect.
func drop() -> void:
	if _holding and not _moving.is_empty():
		var z := _zone_by_id(int(_moving.zid))
		if z and z.gm_root:
			z.gm_root.add_child(z.make_gm_piece(_moving.entry))
		_refresh_labels()
	_holding = false
	_moving = {}
	_free_ghost()
	_deselect()
	_refresh()


func _make_ghost() -> void:
	var key := "%s|%d|%.2f" % [String(_held.file), int(_held.zone), float(_held.scale)]
	if _ghost and key == _ghost_key:
		return
	_free_ghost()
	var z: ZoneLoader = viewer.zone
	if z == null:
		return
	_ghost = z.make_gm_piece(_held, true)
	_ghost.name = "BuildGhost"
	z.add_child(_ghost)
	_ghost_key = key
	_place_ghost()


func _free_ghost() -> void:
	if _ghost and is_instance_valid(_ghost):
		_ghost.queue_free()
	_ghost = null
	_ghost_key = ""


func _place_ghost() -> void:
	if _ghost == null:
		return
	var hit := _ray(ZoneLoader.LAYER_FLOOR | ZoneLoader.LAYER_WALL)
	if hit.is_empty():
		_ghost.visible = false
		return
	_ghost.visible = true
	_ghost.global_position = (hit.at as Vector3) + Vector3(0, float(_held.get("lift", 0.0)), 0)
	_ghost.global_rotation = Vector3(0, deg_to_rad(float(_held.get("yaw", 0.0))), 0)


## Put down what's in hand where the ghost stands. Shift: keep holding another of it.
func _put_down(again: bool) -> void:
	if _ghost == null or not _ghost.visible:
		_say("Point at the ground (within %d m) first." % int(REACH_M))
		return
	var at := _ghost.global_position
	var z := _zone_of(at)
	if z == null or z.gm_root == null:
		_say("That spot isn't in a loaded zone.")
		return
	var zid := int(z.info.get("id", -1))
	var l := z.to_local(at)
	var e := _held.duplicate()
	e.erase("lift")
	e["pos"] = [snappedf(l.x, 0.01), snappedf(l.y, 0.01), snappedf(l.z, 0.01)]
	e["lift"] = float(_held.get("lift", 0.0))
	e["yaw"] = snappedf(wrapf(float(_held.yaw), 0.0, 360.0), 0.1)
	e["scale"] = snappedf(float(_held.scale), 0.01)
	if not _moving.is_empty():
		e["id"] = String(_moving.entry.id)
		e["placed"] = String(_moving.entry.get("placed", ""))
		var from := int(_moving.zid)
		if from != zid:
			Store.move_zone(from, zid, e)
		Store.update(zid, String(e.id), e)
		_moving = {}
	else:
		e["id"] = Store.new_id()
		Store.add(zid, e)
	z.gm_root.add_child(z.make_gm_piece(e))
	if e.get("group", "") != "":
		sticky_group = String(e.group)
	_say("Put down %s%s." % [String(e.model), "" if String(e.get("name", "")) == "" else " (" + String(e.name) + ")"])
	if again:
		e.erase("id")
		e["name"] = ""
		e["note"] = ""
		_held = e
		_refresh_labels()
		_refresh()
		return
	_holding = false
	_free_ghost()
	_select(zid, String(e.id))
	_refresh_labels()


# ---------------------------------------------------------------- selected

func _select(zid: int, id: String) -> void:
	var e := Store.get_entry(zid, id)
	if e.is_empty():
		return
	_flush()
	_sel_zid = zid
	_held = e
	_held["lift"] = float(e.get("lift", 0.0))
	_show_ring()
	_refresh()
	_say("Selected %s." % (String(e.name) if String(e.get("name", "")) != "" else String(e.model)))


func _deselect() -> void:
	_flush()
	if not _holding:
		_held = {}
	_sel_zid = -1
	if _ring and is_instance_valid(_ring):
		_ring.queue_free()
	_ring = null
	if window:
		window.release_text()


func _selected_node() -> Node3D:
	if _holding or _held.is_empty() or _sel_zid < 0:
		return null
	var z := _zone_by_id(_sel_zid)
	return z.gm_piece(String(_held.get("id", ""))) if z else null


func move_selected() -> void:
	var node := _selected_node()
	if node == null:
		return
	_flush()
	var z := _zone_by_id(_sel_zid)
	_moving = {"zid": _sel_zid, "entry": Store.get_entry(_sel_zid, String(_held.id))}
	var keep := _held.duplicate()
	z.remove_gm_piece(node)
	_deselect()
	_held = keep
	_holding = true
	_make_ghost()
	_refresh_labels()
	_refresh()
	_say("Moving %s: left click to put it down, Esc to put it back." % String(keep.model))


func copy_selected() -> void:
	if _selected_node() == null:
		return
	var keep := _held.duplicate()
	_deselect()
	keep.erase("id")
	keep.erase("placed")
	keep.erase("edited")
	keep["name"] = ""
	keep["note"] = ""
	_held = keep
	_holding = true
	_moving = {}
	_make_ghost()
	_refresh()
	_say("Holding a copy of %s." % String(keep.model))


func delete_selected() -> void:
	var node := _selected_node()
	if node == null:
		return
	_flush()
	var z := _zone_by_id(_sel_zid)
	var what := String(_held.get("name", "")) if String(_held.get("name", "")) != "" else String(_held.model)
	Store.remove(_sel_zid, String(_held.id))
	z.remove_gm_piece(node)
	_deselect()
	_refresh_labels()
	_refresh()
	_say("Deleted %s (Ctrl+Z brings it back)." % what)


## The window's turn / height / size buttons and the modifier wheel: on what's in hand, or on the selected piece.
func nudge(what: String, by: float) -> void:
	if _held.is_empty():
		return
	match what:
		"turn":
			_held["yaw"] = wrapf(float(_held.get("yaw", 0.0)) + by, 0.0, 360.0)
		"lift":
			_held["lift"] = snappedf(float(_held.get("lift", 0.0)) + by, 0.01)
		"scale":
			_held["scale"] = clampf(snappedf(float(_held.get("scale", 1.0)) + by, 0.01), 0.1, 10.0)
	if _holding:
		if what == "scale":
			_make_ghost()
		_place_ghost()
	else:
		var node := _selected_node()
		if node:
			if what == "turn":
				node.rotation.y = deg_to_rad(float(_held.yaw))
				_pending["yaw"] = snappedf(float(_held.yaw), 0.1)
			elif what == "lift":
				node.position.y += by
				var p: Array = _held.pos
				p[1] = snappedf(node.position.y, 0.01)
				_pending["pos"] = p
				_pending["lift"] = float(_held.lift)
			else:
				_pending["scale"] = float(_held.scale)
			_save_left = SAVE_AFTER_S
			_show_ring()
	_refresh()


func toggle_clear() -> void:
	if _held.is_empty():
		return
	_held["clear"] = 0.0 if float(_held.get("clear", 0.0)) > 0.0 else _clear_radius()
	if not _holding:
		_pending["clear"] = _held.clear
		_save_left = SAVE_AFTER_S
		if float(_held.clear) <= 0.0:
			_say("Trees come back when the zone is next loaded.")
	_refresh()


func _clear_radius() -> float:
	var n: Node3D = _ghost if _holding else _selected_node()
	return snappedf(float(n.get_meta("radius", 3.0)) if n else 3.0, 0.5)


## NAME / PLACE / NOTE typed in the window.
func set_text(key: String, value: String) -> void:
	if _held.is_empty():
		return
	_held[key] = value
	if key == "group":
		sticky_group = value
	if not _holding:
		_pending[key] = value
		_save_left = SAVE_AFTER_S * 2.0
		if key == "name":
			_refresh_labels()


## Write the selected piece's waiting changes (a size change also rebuilds it: its walls are made at its size).
func _flush() -> void:
	if _pending.is_empty() or _sel_zid < 0 or _held.is_empty():
		_pending = {}
		return
	var zid := _sel_zid
	var e := Store.update(zid, String(_held.id), _pending)
	var rebuilt := _pending.has("scale") or _pending.has("clear")
	_pending = {}
	if rebuilt and not e.is_empty():
		var z := _zone_by_id(zid)
		var old: Node3D = z.gm_piece(String(e.id)) if z else null
		if old:
			z.remove_gm_piece(old)
			z.gm_root.add_child(z.make_gm_piece(e))
			_show_ring.call_deferred()
	_refresh_labels()
	_refresh()


func undo() -> void:
	_flush()
	var u := Store.undo()
	if u.is_empty():
		_say("Nothing to undo.")
		return
	var z := _zone_by_id(int(u[1]))
	var before: Dictionary = u[2]
	var after: Dictionary = u[3]
	if z and z.gm_root:
		var id := String(after.get("id", before.get("id", "")))
		var node := z.gm_piece(id)
		if node:
			z.remove_gm_piece(node)
		if not before.is_empty():
			z.gm_root.add_child(z.make_gm_piece(before))
	_deselect()
	_refresh_labels()
	_refresh()
	_say({"add": "Took back the last piece put down.", "remove": "Brought back the deleted piece.",
			"edit": "Took back the last change."}.get(String(u[0]), "Undone."))


# ---------------------------------------------------------------- the world: input, ghost, ring, labels

func _input(event: InputEvent) -> void:
	if not active():
		return
	if event is InputEventMouseMotion:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			_mouse = event.position
		if _rdown != Vector2.INF:
			_rdrag += (event as InputEventMouseMotion).relative.length()
	if event is InputEventKey and event.pressed and not event.echo:
		if window.typing():
			if event.keycode == KEY_ESCAPE:
				window.release_text()
				get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_ESCAPE and (_holding or not _held.is_empty()):
			drop()
			_say("Put down.")
			get_viewport().set_input_as_handled()
		elif event.keycode in [KEY_DELETE, KEY_BACKSPACE] and not _holding and not _held.is_empty():
			delete_selected()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_Z and event.ctrl_pressed:
			undo()
			get_viewport().set_input_as_handled()
		return
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.button_index == MOUSE_BUTTON_RIGHT:              # (a click, not a drag of the camera: put down)
		if mb.pressed:
			_rdown = mb.position
			_rdrag = 0.0
		else:
			if _rdown != Vector2.INF and _rdrag < 6.0 and (_holding or not _held.is_empty()) and not _over_ui():
				drop()
				_say("Put down.")
			_rdown = Vector2.INF
		return
	if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed and _eat_release:
		_eat_release = false
		get_viewport().set_input_as_handled()
		return
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or _over_ui():
		return
	match mb.button_index:
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if not mb.pressed:
				return
			var d := 1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1
			if mb.shift_pressed:
				nudge("turn", d * (1.0 if mb.ctrl_pressed else 15.0))
			elif mb.ctrl_pressed:
				nudge("lift", d * 0.1)
			elif mb.alt_pressed:
				nudge("scale", d * 0.05)
			elif _holding:
				_cycle(-d)
			else:
				return                                      # (no modifier, nothing in hand: the camera's zoom)
			get_viewport().set_input_as_handled()
		MOUSE_BUTTON_LEFT:
			if not mb.pressed:
				return
			if _holding:
				_put_down(mb.shift_pressed)
			else:
				var hit := _ray(ZoneLoader.LAYER_GM)
				if hit.is_empty():
					return                                  # (the world's own click: targeting)
				var piece := _piece_of(hit.collider)
				if piece == null:
					return
				var z := piece.get_parent().get_parent() as ZoneLoader
				_select(int(z.info.get("id", -1)), String(piece.get_meta("gm_id", "")))
			_eat_release = true
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not active():
		return
	if _holding:
		_place_ghost()
	elif _save_left > 0.0:
		_save_left -= delta
		if _save_left <= 0.0:
			_flush()
	if not _holding and Engine.get_process_frames() % 6 == 0:
		var t := ""
		if not _over_ui():
			var hit := _ray(ZoneLoader.LAYER_GM)
			var piece: Node3D = _piece_of(hit.get("collider")) if not hit.is_empty() else null
			if piece:
				var z := piece.get_parent().get_parent() as ZoneLoader
				var e := Store.get_entry(int(z.info.get("id", -1)), String(piece.get_meta("gm_id", "")))
				t = "Click to select: %s" % (String(e.get("name", "")) if String(e.get("name", "")) != "" else String(e.get("model", "")))
		if t != _hover_text:
			_hover_text = t
			if t != "":
				_say(t)


func _ray(mask: int) -> Dictionary:
	var player = viewer.player
	if player == null or player.camera == null:
		return {}
	var cam: Camera3D = player.camera
	var sp := _mouse if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else get_viewport().get_mouse_position()
	var from := cam.project_ray_origin(sp)
	var q := PhysicsRayQueryParameters3D.create(from, from + cam.project_ray_normal(sp) * REACH_M, mask)
	q.exclude = [player.get_rid()]
	var r: Dictionary = viewer.get_world_3d().direct_space_state.intersect_ray(q)
	return {} if r.is_empty() else {"at": r.position, "normal": r.normal, "collider": r.collider}


func _piece_of(o) -> Node3D:
	var n := o as Node
	while n and not n.has_meta("gm_id"):
		n = n.get_parent()
	return n as Node3D


func _over_ui() -> bool:
	var c := get_viewport().gui_get_hovered_control()
	while c:
		if c is ClassicWindow or c is BaseButton or c is LineEdit or c is TextEdit or c is ScrollContainer:
			return c.is_visible_in_tree()
		c = c.get_parent() as Control
	return false


func _zone_of(at: Vector3) -> ZoneLoader:
	return viewer.call("_zone_at", at) as ZoneLoader


func _zone_by_id(zid: int) -> ZoneLoader:
	for z in viewer.call("_loaded_zones"):
		if is_instance_valid(z) and int((z as ZoneLoader).info.get("id", -1)) == zid:
			return z
	return null


## A gold ring on the ground round the selected piece.
func _show_ring() -> void:
	var node := _selected_node()
	if node == null:
		return
	if _ring == null or not is_instance_valid(_ring):
		_ring = MeshInstance3D.new()
		var t := TorusMesh.new()
		t.inner_radius = 0.92
		t.outer_radius = 1.0
		t.rings = 48
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(1.0, 0.8, 0.3)
		m.no_depth_test = true
		t.material = m
		_ring.mesh = t
		_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		viewer.add_child(_ring)
	var r := float(node.get_meta("radius", 2.0)) + 0.4
	_ring.global_position = node.global_position + Vector3(0, 0.15, 0)
	_ring.scale = Vector3(r, 1.0, r)


func toggle_labels() -> void:
	labels_on = not labels_on
	_refresh_labels()
	_refresh()


func _show_labels() -> void:
	_refresh_labels()


func _clear_labels() -> void:
	for l in _labels:
		if is_instance_valid(l):
			l.queue_free()
	_labels.clear()


## Each placed piece's name over it (its model when it has none), while the window is open.
func _refresh_labels() -> void:
	_refresh_labels_now.call_deferred()


func _refresh_labels_now() -> void:
	_clear_labels()
	if not labels_on or not active():
		return
	for z in viewer.call("_loaded_zones"):
		if not is_instance_valid(z) or (z as ZoneLoader).gm_root == null:
			continue
		var zid := int((z as ZoneLoader).info.get("id", -1))
		var names := {}
		for e in Store.for_zone(zid):
			names[String(e.get("id", ""))] = e
		for piece in (z as ZoneLoader).gm_root.get_children():
			if piece.is_queued_for_deletion():
				continue
			var e: Dictionary = names.get(String(piece.get_meta("gm_id", "")), {})
			var l := Label3D.new()
			l.text = String(e.get("name", "")) if String(e.get("name", "")) != "" else String(e.get("model", "?"))
			if String(e.get("group", "")) != "":
				l.text += "\n" + String(e.group)
			l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			l.no_depth_test = true
			l.fixed_size = true
			l.pixel_size = 0.0012
			l.font_size = 28
			l.outline_size = 8
			l.modulate = Color(1.0, 0.88, 0.55)
			l.visibility_range_end = 150.0
			piece.add_child(l)
			l.position = Vector3(0, float(piece.get_meta("height", 3.0)) + 0.8, 0)
			_labels.append(l)
