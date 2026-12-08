# (no class_name: preloaded where used - new scripts are not in the class cache)
extends RefCounted
## What the GM build tool has placed (owner 2026-12-05: "create a marker in the placement of it that's easy for you to
## read and learn from, so you know what I did" ... "what we make here needs to go in the world file, because when I
## share it with others, it'll have to all come out the same way"). Two copies of one file, zone-local metres:
##   res://game/world/gm_builds.json - the game's own, shipped with every release (the world file's partner:
##     zone_additions.json is what the quest builders place and rewrite; this one is yours, and they never touch it)
##   user://world/gm_builds.json     - the same, in your save folder, which the save sync carries to your other PCs
## Each has "saved" (when, unix seconds): the newer one is used, and a newer save-folder copy is written back into the
## game's (so working on another PC comes home). Every change writes both. A player who never builds has only the
## game's copy. Per piece:
##   {"version": 1, "zones": {"200": [{
##     "id": "gm-20261205-131500-1",                       unique, never reused
##     "model": "Celtic Cottage", "cat": "Houses & Huts",  what it is (the catalog's name and category)
##     "file": "models/hceltcottage.gltf", "zone": 200,    the model: its file in that zone's content folder
##     "pos": [x, y, z], "yaw": 90.0, "scale": 1.0,        where (y is the height it stands at, after any raise / sink)
##     "name": "Eithne's cottage",                         what you called it
##     "group": "Mag Mell south lane",                     the place it belongs to (a hamlet, a camp, a farm)
##     "note": "Eithne lives here; Brid across the lane",  anything else
##     "clear": 0.0,                                       metres of the zone's own trees and rocks hidden under it
##     "placed": "2026-12-05 13:15", "edited": "...",      when
##     "baked": false}]}}                                  (kept for a piece moved into zone_additions.json: not drawn)

const SHIPPED := "res://game/world/gm_builds.json"
const MINE := "user://world/gm_builds.json"
static var _data := {}
static var _loaded := false
static var _lock := Mutex.new()
static var _undo: Array = []                 # [["add" | "remove" | "edit", zone id, entry before, entry after]]
static var _seq := 0


static func path() -> String:
	return ProjectSettings.globalize_path(SHIPPED)


static func for_zone(id: int) -> Array:
	_lock.lock()
	_load()
	var out := (_zones().get(str(id), []) as Array).duplicate(true)
	_lock.unlock()
	return out


static func count(id: int) -> int:
	return for_zone(id).filter(func(e): return not bool(e.get("baked", false))).size()


static func get_entry(zid: int, id: String) -> Dictionary:
	for e in for_zone(zid):
		if String(e.get("id", "")) == id:
			return e
	return {}


static func new_id() -> String:
	_seq += 1
	var t := Time.get_datetime_dict_from_system()
	return "gm-%04d%02d%02d-%02d%02d%02d-%d" % [t.year, t.month, t.day, t.hour, t.minute, t.second, _seq]


static func now() -> String:
	var t := Time.get_datetime_dict_from_system()
	return "%04d-%02d-%02d %02d:%02d" % [t.year, t.month, t.day, t.hour, t.minute]


## A new piece in a zone (its "id" set already), saved.
static func add(zid: int, e: Dictionary, undoable := true) -> void:
	_lock.lock()
	_load()
	var z := _zones()
	if not z.has(str(zid)):
		z[str(zid)] = []
	e["placed"] = String(e.get("placed", now()))
	(z[str(zid)] as Array).append(e.duplicate(true))
	if undoable:
		_push(["add", zid, {}, e.duplicate(true)])
	_save()
	_lock.unlock()


## A piece's fields changed (moved, turned, renamed...), saved. Returns the entry as it is now.
static func update(zid: int, id: String, fields: Dictionary, undoable := true) -> Dictionary:
	_lock.lock()
	_load()
	var out := {}
	for e in _zones().get(str(zid), []):
		if String(e.get("id", "")) == id:
			var before: Dictionary = (e as Dictionary).duplicate(true)
			for k in fields:
				e[k] = fields[k]
			e["edited"] = now()
			out = (e as Dictionary).duplicate(true)
			if undoable:
				_push(["edit", zid, before, out])
			_save()
			break
	_lock.unlock()
	return out


static func remove(zid: int, id: String, undoable := true) -> Dictionary:
	_lock.lock()
	_load()
	var out := {}
	var list: Array = _zones().get(str(zid), [])
	for i in list.size():
		if String(list[i].get("id", "")) == id:
			out = list[i]
			list.remove_at(i)
			if undoable:
				_push(["remove", zid, out.duplicate(true), {}])
			_save()
			break
	_lock.unlock()
	return out


## Moving a piece across a zone border: out of one zone's list, into the other's (same id).
static func move_zone(from_zid: int, to_zid: int, e: Dictionary) -> void:
	remove(from_zid, String(e.get("id", "")), false)
	add(to_zid, e, false)


## The last change taken back: ["add" | "remove" | "edit", zone id, entry before, entry after] (what the tool must
## redraw), or [] when there's nothing to undo.
static func undo() -> Array:
	if _undo.is_empty():
		return []
	var u: Array = _undo.pop_back()
	var zid := int(u[1])
	match String(u[0]):
		"add":
			remove(zid, String((u[3] as Dictionary).get("id", "")), false)
		"remove":
			add(zid, u[2], false)
		"edit":
			var before: Dictionary = u[2]
			remove(zid, String(before.get("id", "")), false)
			add(zid, before, false)
	return u


static func can_undo() -> bool:
	return not _undo.is_empty()


static func _push(u: Array) -> void:
	_undo.append(u)
	if _undo.size() > 100:
		_undo.pop_front()


static func _zones() -> Dictionary:
	if not _data.has("zones") or not (_data.zones is Dictionary):
		_data["zones"] = {}
	return _data.zones


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var shipped := _read(SHIPPED)
	var mine := _read(MINE)
	_data = {"version": 1, "saved": 0.0, "zones": {}}
	if shipped.is_empty() and mine.is_empty():
		return
	if float(mine.get("saved", 0.0)) > float(shipped.get("saved", -1.0)):
		_data = mine                                   # (built on another PC since, or never shipped yet: bring it home)
		_write(SHIPPED)
	else:
		_data = shipped


static func _read(p: String) -> Dictionary:
	if not FileAccess.file_exists(p):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(p))
	if not (d is Dictionary):
		return {}
	if not d.has("saved"):
		d["saved"] = 0.0                               # (the first build tool's file: older than anything stamped)
	return d


static func _save() -> void:
	_data["version"] = 1
	_data["saved"] = Time.get_unix_time_from_system()
	_write(MINE)
	_write(SHIPPED)


static func _write(p: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(p.get_base_dir()))
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(_data, "\t", false))
	else:
		push_warning("gm_builds: can't write %s (%s)" % [p, error_string(FileAccess.get_open_error())])
