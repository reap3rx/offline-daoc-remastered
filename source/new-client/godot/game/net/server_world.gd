class_name ServerWorld
extends NpcManager
## The server's world in the game (Offline DAoC Rebuilt, owner 2026-10-11): every NPC, monster and bot the Claude
## version's server shows you - NPCCreate / ObjectUpdate / RemoveObject / EquipmentUpdate - drawn with the game's own
## views (Npc: Catacombs figures for the player races, the classic monster models, name plates, click targeting),
## as the old DAoC client drew them. Nothing here thinks: the server runs their brains, fights and movement; between
## its updates a mover keeps walking toward where the server said it is going (the client's own dead reckoning).
## Also the server's chat lines, your health / power / endurance, swings, casts, emotes and deaths.

const ActionCombatMode := preload("res://game/combat/action_combat.gd")
const Housing := preload("res://game/world/housing.gd")      # player housing: houses, lot markers (no class cache needed)
const CampObjects := preload("res://game/world/camp_objects.gd")   # campfires, cooking pots, soulbind stones (2026-11-11)
const GraveObjects := preload("res://game/world/grave_objects.gd")
const GroundFitS := preload("res://game/world/ground_fit.gd")   # props fitted to the ground (owner 2026-12-18)   # the Hardcore world's graveyards (2026-11-30)
const TreeSwapP := preload("res://game/tree_swap.gd")
## Item models the client has no picture for that the story scenes stand up as trees (claude 2026-12-16: 4210
## Spring_TreeWhite, the thorn trees of the sheerie rings, Merlin's thorn ... drew as tan slabs): model -> [species, metres]
const PROP_TREES := {4210: ["hollytree", 7.5]}
const HcUi := preload("res://game/ui/hc_ui.gd")                     # the Hardcore world's windows (2026-11-30)
const Mounts := preload("res://game/world/mounts.gd")        # personal horses (ControlledHorse)
const RUN_UNITS := 150.0                     # a mover faster than this (units / s) runs, slower walks
const SNAP_M := 6.0                          # an update this far from where it is drawn: jump there
# eChatType -> the chat window's kinds
const CHAT_KINDS := {0: "system", 1: "say", 2: "broadcast", 3: "group", 4: "guild", 5: "broadcast", 6: "emote", 7: "help",
		8: "chatgroup", 9: "advice", 10: "officer", 11: "alliance", 12: "group", 13: "group", 15: "broadcast",
		16: "spells", 17: "combat", 18: "damage_taken", 19: "combat", 20: "merchant", 21: "system", 22: "combat_others",
		23: "combat_others", 24: "combat", 25: "spells", 26: "loot", 27: "resists", 28: "system", 29: "damage_taken",
		30: "combat", 31: "spells", 32: "combat_others", 33: "combat_others", 34: "combat_others", 35: "system",
		36: "merchant", 100: "system"}
# the player races' models whose monsters.json entry has no figure race (named "Norse Male" ...)
const RACE_WORDS := {"briton": "bri", "avalonian": "ava", "highlander": "hig", "saracen": "sar", "inconnu": "inc",
		"norse": "nor", "troll": "tro", "dwarf": "dwa", "kobold": "kob", "valkyn": "val", "celt": "cel",
		"firbolg": "fir", "elf": "elf", "lurikeen": "lur", "sylvan": "syl"}

var viewer: Node
var by_oid := {}                             # object id -> NpcState
var _mover := {}
var objects := {}                            # object id -> Node3D: things the server shows on the ground (ObjectCreate)
const OBJECT_PICK := 1 << 11                 # click layer for ground objects
const PICK_M := 6.0
const BAG_MODEL := 488                       # "bag of coins": what lies there when an item has no world model
const BAKED_M := 2.0                         # a server object this close to a baked zone prop is that prop                          # WorldMgr.PICKUP_DISTANCE-ish: in reach to pick up                             # NpcState -> {speed (units/s), dest (Vector3 or null), target}


func setup_server(v: Node, zone_loader: ZoneLoader, p: Node3D) -> void:
	viewer = v
	zone = zone_loader
	player = p
	tiers.clear()
	bot_tiers.clear()
	vit.clear()
	var m = JSON.parse_string(FileAccess.get_file_as_string("res://content/monsters/monsters.json"))
	models = m if m is Dictionary else {}
	data = {"equipment": {}, "spawns": []}
	var t = JSON.parse_string(FileAccess.get_file_as_string(zone.dir.path_join("npcs.json"))) \
			if FileAccess.file_exists(zone.dir.path_join("npcs.json")) else null
	if t is Dictionary:
		_con = (t as Dictionary).get("con", [])           # the old server's con table (ConLevels), the same everywhere
		data["examine"] = (t as Dictionary).get("examine", {})
	set_physics_process(true)
	var plates := NamePlates.new()
	plates.manager = self
	add_child(plates)
	var bars = preload("res://game/npcs/health_plates.gd").new()   # WoW-style nameplates
	bars.manager = self
	add_child(bars)
	Server.world.connect(_on_world)
	Server.channel_changed.connect(_channel_released)
	# a new region's world (a teleport to the Shrouded Isles): your speed as the server last sent it - it isn't sent
	# again while it stays the same (owner 2026-10-14: a skald companion's speed song stopped working after a zone
	# change until the group was re-formed)
	_apply_max_speed(Server.max_speed_pct)


func _exit_tree() -> void:
	super._exit_tree()
	if Server.world.is_connected(_on_world):
		Server.world.disconnect(_on_world)


## A neighbour zone streamed in / out (RegionWorld): nothing of the game's own joins or goes - the server shows every
## NPC, monster and bot, and removes them itself. (Owner 2026-10-14: NpcManager's add_zone loaded the neighbour's
## offline npcs.json spawns here - client-only fakes on top of the real ones, the Raumerik bounty hunter that only
## said "you target", a second Wretch of Winter, Sheeroe Hills / Malmohus littered - and simulated them every tick.)
func add_zone(_z: ZoneLoader) -> void:
	for id in doors:                                     # the server's doors whose zone just came in (keep gates)
		_bind_door(int(id))


func remove_zone(_zone_id: int) -> void:
	pass


func _current_zone() -> int:
	return int(region.current.info.id) if region and region.current else int(zone.info.id)


## Region units -> the scene (the zone you are in at the origin).
func scene_pos(gx: float, gy: float, gz: float) -> Vector3:
	return Server.to_local(_current_zone(), gx, gy, gz)


## A zone's offsets (ObjectUpdate) -> the scene.
func _zone_pos(zone_id: int, xoff: int, yoff: int, z: int) -> Vector3:
	var zi := Server.zone_info(zone_id)
	if zi.is_empty():
		return Vector3.INF
	return scene_pos(float(zi.x) * 8192.0 + xoff, float(zi.y) * 8192.0 + yoff, float(z))


func _on_world(kind: String, d: Dictionary) -> void:
	match kind:
		"npc": _add_npc(d)
		"object": _add_object(d)
		"house": _house(d)
		"mount": _mount(d)
		"garden": _garden(d)
		"house_occupied": _house_occupied(d)
		"house_enter": _house_enter(d)
		"house_exit": _house_exit(d)
		"furniture": _furniture(d)
		"move": _move(d)
		"remove": _remove(int(d.oid), true, int(d.get("type", 1)))
		"equipment": _equip(d)
		"emblem_dialog":                                  # the guild emblem picker (EmblemDialogue)
			if viewer and viewer.ui and viewer.ui.has_method("open_emblem_picker"):
				viewer.ui.open_emblem_picker(_my_emblem())
		"message": _message(d)
		"status": _status(d)
		"combat": _combat(d)
		"cast": _cast(d)
		"spell_effect": _spell_effect(d)
		"interrupt": _interrupt(int(d.caster))
		"emote": _emote(d)
		"death": _death(int(d.oid))
		"revive":
			if int(d.oid) == Server.me_oid:
				_revived_at = Time.get_ticks_msec()
			if int(d.oid) == Server.me_oid and viewer and viewer.player:
				viewer.player.revive()
				if viewer.ui:
					viewer.ui.show_release(false)
		"los": _los(int(d.source), int(d.target))
		"merchant": _merchant(d)
		"pet_window": _pet_window(d)
		"visual_effect": _visual_effect(d)
		"model_change": _model_change(d)
		"riding": _riding(d)
		"raid":                                             # the companion raid window (/raid 40, /raid 80)
			if viewer and viewer.ui:
				viewer.ui.raid_packet(d)
		"max_speed":                                       # your speed in percent of the base run speed (encumbrance,
			if viewer and viewer.player:                     # buffs, snares - the server's, as the old client used it)
				_apply_max_speed(int(d.percent))
		"detail":
			if Server.take_detail(d):                        # an item's hover text (kept for the hover box)
				return
			if viewer and viewer.ui:
				if String(d.caption).to_upper().begins_with("QUEST GUIDE"):   # the guide pages: their own window
					viewer.ui.show_server_guide(d.lines)
				else:
					viewer.ui.show_lines(String(d.caption), d.lines)
		"trainer":
			if viewer and viewer.ui and viewer.ui.modern:      # the modern style trains in the Hero panel
				var h = viewer.ui.hero
				if h == null or not (h.visible and h.page == "skills") and not h.asked_trainer():
					_train_service(func(): viewer.ui.open_hero("spec", false))
				return
			if viewer and viewer.ui and viewer.ui.trainer and not viewer.ui.trainer.visible:
				_train_service(func(): viewer.ui.trainer.open())
		"dialog": _dialog(d)
		"sound_effect": _sound_effect(d)
		"door_state": _door_state(d)
		"siege_window", "siege_close": _siege_window(kind, d)
		"siege_anim": _siege_anim(d)
		"warmap_keeps", "warmap_fights":
			if viewer and viewer.ui and viewer.ui.warmap:
				viewer.ui.warmap.server_update(kind, d)


## The server's SoundEffect: a client sound by its cc_sounds id, as the old client played it (owner 2026-10-14: no
## sound when a quest was taken or done - the server sends QuestBegun 7 / QuestCompleted 11, bells, keep horns; this
## client dropped the packet). Placed (zone + x / y / z, heard within radius) or, all 0, just played.
static var _sound_rows := {}
static var _sound_streams := {}


func _sound_effect(d: Dictionary) -> void:
	if _sound_rows.is_empty():
		var t = JSON.parse_string(FileAccess.get_file_as_string("res://content/sounds/sounds.json"))
		_sound_rows = t.get("sounds", {}) if t is Dictionary else {"_": {}}
	var row: Dictionary = _sound_rows.get(str(int(d.id)), {})
	if row.is_empty():
		push_warning("server sound %d: not in sounds.json (pipeline/build_sounds.py --events)" % int(d.id))
		return
	var file := String(row.file)
	if not _sound_streams.has(file):
		_sound_streams[file] = AudioStreamWAV.load_from_file(ProjectSettings.globalize_path("res://content/sounds".path_join(file)))
	var gain := randf_range(float(row.vol[0]), float(row.vol[1]))
	var placed := int(d.zone) > 0 and int(d.radius) > 0
	var p: Node
	if placed and player:
		var at := _zone_pos(int(d.zone), int(d.x), int(d.y), int(d.z))
		if player.global_position.distance_to(at) > float(d.radius) * 0.025:
			return                                               # out of its radius
		var p3 := AudioStreamPlayer3D.new()
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		p3.position = at
		p = p3
	else:
		p = AudioStreamPlayer.new()
	p.stream = _sound_streams[file]
	p.bus = "Effects"
	p.pitch_scale = randf_range(float(row.rate[0]), float(row.rate[1]))
	p.volume_db = linear_to_db(maxf(gain, 0.001))
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


# ---------------------------------------------------------------- the living

# ---------------------------------------------------------------- the F12 report (owner 2026-10-17)
## Owner 2026-10-17: some gamebots (druids, hunters, bonedancers) and pets are not drawn at all - no body, no name. F12
## (Keybinds "bot_report") appends a report to user://bot_report.log: every living the client holds near you and why
## it is or isn't drawn, the object ids the server still talks about that the client no longer holds (and why each
## was dropped), and the recent drops. Nothing in the game changes.
var _ever := {}                              # oid -> [name, model, msec created]
var _unknown := {}                           # oid -> {"update": n, "combat": n, "last": msec, "pos": Vector3}
var _dropped := {}                           # oid -> [name, why, msec, had a view, parked]


## A living the server talks about that this client never had created: asked for (CreateObjectRequest), at most every
## 3 s an id - the server's broadcast updates can mark a living as sent without its create, and only an update ever
## came (owner 2026-10-17: invisible gamebots and pets, "hidden forever").
var _asked := {}                             # oid -> msec last asked


func _request_object(oid: int) -> void:
	if oid <= 0 or oid == Server.me_oid or door_oids.has(oid) or objects.has(oid):
		return
	var now := Time.get_ticks_msec()
	if now - int(_asked.get(oid, -100000)) < 3000:
		return
	_asked[oid] = now
	if Server.client and Server.client.has_method("RequestObject"):    # (the C# side built: tools/build_csharp.ps1)
		Server.client.call("RequestObject", oid)


func _note_unknown(oid: int, what: String, pos: Vector3) -> void:
	var u: Dictionary = _unknown.get(oid, {"update": 0, "combat": 0, "last": 0, "pos": Vector3.INF})
	u[what] = int(u.get(what, 0)) + 1
	u["last"] = Time.get_ticks_msec()
	if pos != Vector3.INF:
		u["pos"] = pos
	_unknown[oid] = u


func write_bot_report(from: Vector3) -> String:
	var now := Time.get_ticks_msec()
	var out := PackedStringArray()
	out.append("==== %s  you at %s (zone %d) ====" % [Time.get_datetime_string_from_system(), str(from.snapped(Vector3.ONE)),
			_current_zone()])
	var problems := PackedStringArray()
	var fine := PackedStringArray()
	for oid in by_oid:
		var st: NpcState = by_oid[oid]
		var d := Vector2(st.pos.x - from.x, st.pos.z - from.z).length()
		if d > 100.0:
			continue
		var v = st.view
		var valid := v != null and is_instance_valid(v)
		var act = active.get(st.index)
		var why := PackedStringArray()
		if st.info.has("missing") or (not st.info.has("gltf") and not st.info.has("race") and not st.info.has("object_model")
				and not st.info.has("effects")):
			why.append("NO MODEL for model %s in the client's tables (%s)" % [st.spawn.get("model", "?"), st.info.get("name", "")])
		if v == null:
			if act != null and is_instance_valid(act):
				why.append("view slot %d is held by another view (%s)" % [st.index, (act as Npc).spawn.get("name", "?")])
			elif d > VIEW_RANGE:
				why.append("beyond the view range")
			elif st.prep_since > 0:
				why.append("view waiting for its files %d ms" % (now - st.prep_since))
			else:
				why.append("no view built")
		elif not valid:
			why.append("its view was freed but is still referenced")
		else:
			var n := v as Npc
			if not n.visible:
				why.append("view HIDDEN (alive=%s corpse_left=%.0f stealthed=%s process=%d)" % [st.alive, st.corpse_left,
						st.stealthed, n.process_mode])
			if not n.is_inside_tree():
				why.append("view not in the scene")
			if act != v:
				why.append("view not in the active list (slot %d: %s)" % [st.index, "empty" if act == null else "another"])
			if n.model == null and not n.info.has("effects"):
				why.append("view has no model")
			elif n.model and not (n.model as Node3D).visible:
				why.append("view's model hidden")
			if n.global_position.distance_to(st.pos) > 3.0:
				why.append("view %.0f m from where the server has it" % n.global_position.distance_to(st.pos))
		if not st.alive:
			why.append("dead (health %.0f%%)" % (st.health * 100.0))
		var line := "%6d %-22s lvl%-2d model %-5s %5.0f m  seen %4.1f s ago  %s" % [oid, String(st.spawn.get("name", "")),
				st.level, str(st.spawn.get("model", "")), d, (now - st.seen_at) / 1000.0,
				("race %s" % st.info.race) if st.info.has("race") else String(st.info.get("gltf", "")).get_file()]
		if why.is_empty():
			fine.append(line)
		else:
			problems.append(line + "\n         -> " + "; ".join(why))
	out.append("-- livings within 100 m with a problem: %d" % problems.size())
	out.append_array(problems)
	out.append("-- the server talks about these, the client doesn't hold them (no body, no name):")
	var n_unknown := 0
	for oid in _unknown:
		var u: Dictionary = _unknown[oid]
		if now - int(u.last) > 120000:
			continue
		n_unknown += 1
		var who: Array = _ever.get(oid, ["(never created on this client)", 0, 0])
		var dr: Array = _dropped.get(oid, [])
		var at: Vector3 = u.pos
		var dropped_text := "never (the server never created it for this client)"
		if not dr.is_empty():
			dropped_text = "%s, %.0f s ago%s" % [dr[1], (now - int(dr[2])) / 1000.0,
					", had a view" if dr[3] else ", never had a view"]
		out.append("%6d %-22s model %-5d updates %d combat %d, last %4.1f s ago%s  dropped: %s" % [oid, String(who[0]),
				int(who[1]), int(u.get("update", 0)), int(u.get("combat", 0)), (now - int(u.last)) / 1000.0,
				("  %.0f m away" % Vector2(at.x - from.x, at.z - from.z).length()) if at != Vector3.INF else "",
				dropped_text])
	out.append("-- drawn fine within 100 m: %d" % fine.size())
	out.append_array(fine)
	out.append("-- dropped in the last 5 minutes:")
	for oid in _dropped:
		var dr: Array = _dropped[oid]
		if now - int(dr[2]) < 300000:
			out.append("%6d %-22s %s, %.0f s ago" % [oid, String(dr[0]), dr[1], (now - int(dr[2])) / 1000.0])
	var path := "user://bot_report.log"
	var f := FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	if f:
		f.seek_end()
		f.store_string("\n".join(out) + "\n\n")
		f.close()
	return "Character report written: %d problems near you, %d the server talks about but this client doesn't hold (bot_report.log)." % [
			problems.size(), n_unknown]


func _model_info(model: int) -> Dictionary:
	var info: Dictionary = models.get(str(model), {})
	if info.is_empty() and not WeaponModels.info(model).is_empty():
		# the server's siege weapons (GameSiegeRam / Catapult / Trebuchet / Ballista / Cauldron - NPCs whose model is an
		# objects.csv row, the client's Heavy Siege Ram 2602, Ranged Catapult 2598, Mounted Trebuchet 2606 ...): drawn
		# with the object's own model (owner 2026-10-14: keep sieges in the new client)
		return {"object_model": model, "name": String(WeaponModels.info(model).get("name", ""))}
	if info.has("race") and info.race == null:                 # player-race models without a figure race in the table
		var nm := String(info.get("name", "")).strip_edges().to_lower()
		for w in RACE_WORDS:
			if nm.begins_with(w):
				info = info.duplicate()
				info["race"] = "%s_%s" % [RACE_WORDS[w], "f" if nm.contains("female") else "m"]
				break
	return info


func _add_npc(d: Dictionary) -> void:
	var oid := int(d.oid)
	_mark_seen(oid)
	_ever[oid] = [String(d.name), int(d.model), Time.get_ticks_msec()]          # (the F12 report: who an oid was)
	_unknown.erase(oid)
	# the server sends a living again when you target it (PlayerTargetHandler -> UpdateObjectForPlayer) and when it
	# changes: the same model is updated in place - the view, your target and its name stay
	var old: NpcState = by_oid.get(oid)
	if old and String(old.spawn.get("model", "")) == str(int(d.model)):
		_update_npc(old, d)
		return
	if old:
		_remove(oid, false)
	var f := int(d.flags)
	var f2 := int(d.flags2)
	# the packet's flags -> the database's eFlags (what Npc / NamePlates read)
	var flags := 0
	if f & 0x01: flags |= 0x01                                  # ghost
	if f2 & 0x04: flags |= 0x02                                 # stealthed
	if f2 & 0x02: flags |= 0x04                                 # don't show the name
	if f2 & 0x01: flags |= 0x08                                 # can't target
	if f & 0x10: flags |= 0x10                                  # peace
	if f & 0x20: flags |= 0x20                                  # flying
	if f & 0x04: flags |= 0x40                                  # torch
	var p := scene_pos(float(d.x), float(d.y), float(d.z))
	var spawn := {"id": "srv%d" % oid, "oid": oid, "name": String(d.name), "guild": String(d.guild),
			"realm": f >> 6, "flags": flags, "level": int(d.level) & 0x7F, "size": int(d.size), "model": str(int(d.model)),
			"heading": int(d.heading), "pos": [p.x, p.y, p.z], "equipment": "srv%d" % oid, "aggro_level": 0,
			"aggro_range": 0, "roam": 0, "pet": (f2 & 0x80) != 0, "temp": true}
	spawn["quest"] = _quest_indicator(d)
	var st := NpcState.new(states.size(), spawn, _model_info(int(d.model) & 0x7FFF))
	st.level = int(d.level) & 0x7F
	st.yaw = Server.yaw_of(int(d.heading))
	st.stealthed = false                                        # (the server only sends what you can see)
	st.wait = 1e9                                               # (no roaming of its own)
	states.append(st)
	by_oid[oid] = st
	st.seen_at = Time.get_ticks_msec()
	_mover[st] = {"speed": float(int(d.speed)), "dest": null, "target": 0, "flying": (flags & 0x20) != 0, "sy": p.y}
	_ground(st)
	_unpark(oid, st)


## Livings that just left your view: the server removes them at its visibility edge (~45 m) and sends them again
## when they come back - a bot pacing around that edge had its figure built from scratch each time (15-25 ms a
## build, the stutter near bots even out of combat - owner 2026-10-13). Their built views wait here hidden a while
## and are taken back when the same living returns with the same model, size and flags (new gear: EquipmentUpdate
## dresses it again as before).
const PARK_S := 60.0
const PARK_MAX := 64
var _parked := {}                             # object id -> [view, model, size, flags, name, guild, msec parked]


## A Veilblade's echoes (the server's "#ECHO|its oid|its maker's oid" before each): your own copies, made and gone every
## few seconds in a fight. A figure takes tens of ms to build, so a spent echo's view waits here hidden and the next
## echo takes it back, whatever its object id.
var echoes := {}                              # object id -> its maker's
var brand := {}                          # a Caliburn's slots, as last told (Brands.cs): next, mantle, slots [[magic, blows] ...]
var blades := {}                         # object id -> the magic on its weapon (you too)
const ClassFx := preload("res://game/combat/class_fx.gd")
var _rising := {}                        # rocks on their way up out of the ground: oid -> when told
var _rocks := {}                         # ... and those that stand
var geis := {}                           # a Geisbound's vow, as last told (Geasa.cs)
const CourtFx := preload("res://game/combat/court_fx.gd")
var _court := {}                         # a Banneret's court (Banneret.cs): oid -> when told; 0 once it has been seen to arrive
var _court_views := {}                   # ... their figures, kept for the next call: "name|guild|model" -> view
const COURT_KEPT := 24
const COURT_MS := 620                     # (Banneret.ArriveMs)
var court_due := []                      # the last call seen: [when, whom]
var decree := 0                          # yours, as last told
var hammer := {}                         # a Hammer-Heir's, as last told: out, heat, white
var chambers := {}                       # a Warlock's (Chambers.cs): most, next, mask, held [[hex, omen] ...]
var echo_count := 0
var echo_max := 0
const EchoMist := preload("res://game/npcs/echo_mist.gd")
var _echo_views: Array = []
var _gathering := {}                     # echoes just made: shown gathering as soon as they stand (when told)
const ECHO_VIEWS := 4
var _gathered_by := {}                   # a maker's own mist, once for several echoes at a time


func _park(oid: int, st: NpcState) -> void:
	var v := st.view as Npc
	if echoes.has(oid):
		echoes.erase(oid)
		if v.visible:
			EchoMist.gone(self, v.global_position)
		v.visible = false
		v.process_mode = Node.PROCESS_MODE_DISABLED
		if _echo_views.size() < ECHO_VIEWS:
			_echo_views.append(v)
		else:
			v.queue_free()
		return
	if _court.has(oid):                                      # one of a Banneret's court: gone in gold, the figure kept
		_court.erase(oid)
		if v.visible and ClassFx.near(v):
			CourtFx.depart(self, v.global_position)
		v.visible = false
		v.process_mode = Node.PROCESS_MODE_DISABLED
		var ck := _court_key(st)
		if _court_views.has(ck) or _court_views.size() >= COURT_KEPT:
			v.queue_free()
		else:
			_court_views[ck] = v
		return
	if _rocks.has(oid) or _rising.has(oid):                 # a rock elemental: it falls to pieces, nothing is kept
		_rocks.erase(oid)
		_rising.erase(oid)
		if v.visible and ClassFx.near(v):
			ClassFx.crumble(self, v.global_position)
		v.queue_free()
		return
	var was: Array = _parked.get(oid, [])
	if not was.is_empty() and is_instance_valid(was[0]) and was[0] != v:
		(was[0] as Node).queue_free()
	v.visible = false
	v.process_mode = Node.PROCESS_MODE_DISABLED              # (its click box leaves the physics world with it)
	_parked[oid] = [v, String(st.spawn.get("model", "")), int(st.spawn.get("size", 50)), int(st.spawn.get("flags", 0)),
			String(st.spawn.get("name", "")), String(st.spawn.get("guild", "")), Time.get_ticks_msec(), st]
	while _parked.size() > PARK_MAX:                         # the longest parked goes
		var oldest := -1
		for k in _parked:
			if oldest < 0 or int(_parked[k][6]) < int(_parked[oldest][6]):
				oldest = k
		_drop_parked(oldest)


func _court_key(st: NpcState) -> String:
	return "%s|%s|%s" % [st.spawn.get("name", ""), st.spawn.get("guild", ""), st.spawn.get("model", "")]


func _unpark(oid: int, st: NpcState) -> void:
	if _court.has(oid):
		var cv = _court_views.get(_court_key(st))
		_court_views.erase(_court_key(st))
		if cv is Npc and is_instance_valid(cv):
			if cv.info != st.info:
				cv.queue_free()
				return
			(cv as Npc).rebind(st)
			if cv.get("model") is Node3D:
				(cv.model as Node3D).visible = false
			st.view = cv
			active[st.index] = cv
		return
	if echoes.has(oid):
		st.spawn["echo_of"] = int(echoes[oid])
		if int(echoes[oid]) == Server.me_oid:                # (your own: no name over it - a small mark, only for you)
			st.spawn["flags"] = int(st.spawn.get("flags", 0)) | Npc.FLAG_DONTSHOWNAME
		while not _echo_views.is_empty():
			var ev = _echo_views.pop_back()
			if not is_instance_valid(ev):
				continue
			if ev.info != st.info or String(ev.spawn.get("name", "")) != String(st.spawn.name):
				ev.queue_free()                                 # (another character's, another shape's)
				continue
			(ev as Npc).rebind(st)
			st.view = ev
			active[st.index] = ev
			return
		return
	var p: Array = _parked.get(oid, [])
	if p.is_empty():
		return
	_parked.erase(oid)
	var v := p[0] as Npc
	if not is_instance_valid(v):
		return
	# (another living's figure under a reused object id - a fresh companion after a call or a role change, owner
	# 2026-11-19: "respawning with different equipment" - is never taken: a different name builds a new one)
	if String(p[1]) != String(st.spawn.get("model", "")) or int(p[2]) != int(st.spawn.get("size", 50)) 			or int(p[3]) != int(st.spawn.get("flags", 0)) or v.info != st.info 			or String(p[4]) != String(st.spawn.get("name", "")):
		v.queue_free()
		return
	v.rebind(st)
	if String(p[4]) != String(st.spawn.get("name", "")) or String(p[5]) != String(st.spawn.get("guild", "")):
		for l in v.get_meta("plate", []):                       # its name plate shows the new name
			(l as Node).queue_free()
		v.set_meta("plate", [])
		v.set_meta("plate_shown", false)
	st.view = v
	if blades.has(oid) and v is Npc:
		(v as Npc).set_brand(blades[oid])
	active[st.index] = v


## An update for a living we let go while the server still has it in view (the server creates a living once, then
## only updates it: dropped here - no word of it for STALE_MS - it never came back; owner 2026-10-16: a gamebot fighting
## next to you with no body and no name): its parked view and state come back as they were.
func _revive_parked(oid: int) -> NpcState:
	var p: Array = _parked.get(oid, [])
	if p.size() < 8 or not (p[7] is NpcState) or not is_instance_valid(p[0]):
		return null
	var st := p[7] as NpcState
	st.index = states.size()
	states.append(st)
	by_oid[oid] = st
	st.seen_at = Time.get_ticks_msec()
	_mover[st] = {"speed": 0.0, "dest": null, "target": 0, "flying": false, "sy": st.pos.y}
	st.view = null
	_unpark(oid, st)                                           # (its view back, or a new one built if it can't be)
	if st.view and is_instance_valid(st.view):
		(st.view as Node3D).visible = true
		(st.view as Node).process_mode = Node.PROCESS_MODE_INHERIT
	return st


func _drop_parked(oid: int) -> void:
	var p: Array = _parked.get(oid, [])
	_parked.erase(oid)
	if not p.is_empty() and _dropped.has(oid):
		_dropped[oid][1] = String(_dropped[oid][1]) + "; its parked view let go"
	if not p.is_empty() and is_instance_valid(p[0]):
		(p[0] as Node).queue_free()


## The NPC's quest indicator for you (NPCCreate flags, as eQuestIndicator: 1 available, 2 finish, 4 lesson, 8 lore,
## 16 pending) - QuestMarkers draws its ground circle and map mark.
static func _quest_indicator(d: Dictionary) -> int:
	var f2 := int(d.get("flags2", 0))
	var f3 := int(d.get("flags3", 0))
	if f2 & 0x08: return 1
	if f2 & 0x10: return 2
	if f3 & 0x01: return 4
	if f3 & 0x02: return 8
	if f3 & 0x20: return 16
	return 0


## VisualEffect (0x4C): subtype 7 = an NPC's quest indicator changed (SendNPCsQuestEffect).
func _visual_effect(d: Dictionary) -> void:
	if int(d.effect) != 7:
		return
	var st: NpcState = by_oid.get(int(d.oid))
	if st:
		st.spawn["quest"] = int(d.value)
		quest_marks_changed.emit()


signal quest_marks_changed


func _update_npc(st: NpcState, d: Dictionary) -> void:
	var f := int(d.flags)
	var renamed := String(st.spawn.name) != String(d.name) or String(st.spawn.get("guild", "")) != String(d.guild)
	st.spawn["name"] = String(d.name)
	st.spawn["guild"] = String(d.guild)
	st.spawn["realm"] = f >> 6
	st.spawn["level"] = int(d.level) & 0x7F
	st.level = int(d.level) & 0x7F
	st.spawn["quest"] = _quest_indicator(d)
	var p := scene_pos(float(d.x), float(d.y), float(d.z))
	if st.pos.distance_to(p) > SNAP_M:
		st.pos = p
		if _mover.has(st):
			_mover[st]["sy"] = p.y
		_ground(st)
	if renamed and st.view and is_instance_valid(st.view):        # its name plate shows the new name
		for l in st.view.get_meta("plate", []):
			(l as Node).queue_free()
		st.view.set_meta("plate", [])
		st.view.set_meta("plate_shown", false)


func _move(d: Dictionary) -> void:
	if door_oids.has(int(d.oid)):                                  # a door's health (keep doors under attack)
		var info: Dictionary = doors.get(door_oids[int(d.oid)], {})
		info["health"] = int(d.health)
		if target_door == int(d.oid):
			PlayerData.target["health"] = float(d.health) / 100.0
			PlayerData.target_changed.emit()
		return
	var st: NpcState = by_oid.get(int(d.oid))
	if st == null:
		st = _revive_parked(int(d.oid))
	if st == null:
		_note_unknown(int(d.oid), "update", _zone_pos(int(d.zone), int(d.x), int(d.y), int(d.z)))
		_request_object(int(d.oid))
		return
	var p := _zone_pos(int(d.zone), int(d.x), int(d.y), int(d.z))
	if p == Vector3.INF:
		return                                                  # (not seen: a place we can't draw keeps nothing alive)
	st.seen_at = Time.get_ticks_msec()
	var mv: Dictionary = _mover.get(st, {})
	mv["srv_pos"] = p                                           # where the server has it (a rider: checked by _seat_riders)
	mv["srv_at"] = st.seen_at
	mv["flying"] = (int(d.flags) & 0x20) != 0 and st.alive    # (a dead flier lies on the ground)
	mv["water"] = (int(d.flags) & 0x10) != 0                    # the server's "underwater" (npc.IsUnderwater)
	mv["sy"] = p.y                                              # the server's Z: every height is found from it (_ground)
	mv["speed"] = float(int(d.speed))                           # (before _ground: a mover goes on the ground)
	_mover[st] = mv
	var ridden := _ridden(st)
	# a ridden steed at 37 m/s is a few metres off the server's place at every update: snapping it there (SNAP_M) made
	# the mount and its rider jump; it eases back instead, unless it is really lost (two seconds' travel)
	var snap := maxf(SNAP_M, float(int(d.speed)) * 0.025 * 2.0) if ridden else SNAP_M
	if st.pos.distance_to(p) > snap or float(d.speed) == 0.0:
		st.pos = p
	else:
		st.pos = st.pos.lerp(p, 0.25 if ridden else 0.5)       # close: ease into the server's place
	if not (ridden and String(st.info.get("figure", "")).to_lower() in FLIER_FIGURES):
		_ground(st)
	if not ridden:
		st.yaw = Server.yaw_of(int(d.heading))
	else:                                                       # (turned smoothly by _move_ridden, never flipped)
		st.yaw = lerp_angle(st.yaw, Server.yaw_of(int(d.heading)), 0.5)
	mv["target"] = int(d.target)
	# the server's attack state (ObjectUpdate's target: > 0 while it attacks - PacketLib168, "enables the NPC's attack
	# state"): once a living's updates have carried a target, one without ends its fight at once, as the old client
	# put the weapons away (owner 2026-10-17: dread commanders, boneguards kept them out several seconds after - the
	# 6 s after its last blow ran on). One whose updates never carry a target keeps that 6 s (a bot bard's drum)
	if int(d.target) != 0:
		mv["saw_target"] = true
	elif bool(mv.get("saw_target", false)):
		mv["saw_target"] = false
		st.combat_until = 0
	mv["dest"] = null
	if int(d.tx) != 0 or int(d.ty) != 0:
		var dp := _zone_pos(int(d.tzone), int(d.tx), int(d.ty), int(d.tz))
		if dp != Vector3.INF:
			mv["dest"] = dp
	var hp := int(d.health)
	_set_health(st, hp)
	if int(d.oid) == pet_oid and not PlayerData.pet.is_empty():   # your pet's health on the pet window
		PlayerData.pet["health"] = st.health
		PlayerData.pet_changed.emit()


## A living's health in percent. Only the server's death (dead = true: its death packet, a removal as dead) kills it
## here: a health of 0 in an update or a blow is a monster below 1% - still alive and fighting (owner 2026-10-26: such
## monsters became untargetable "zombies" that kept attacking until their health came back to 1%).
func _set_health(st: NpcState, pct: int, dead := false) -> void:
	var was := st.alive
	st.health = pct / 100.0
	st.alive = pct > 0 or (was and not dead)
	if was and not st.alive:
		st.mode = NpcState.Mode.DEAD
		st.corpse_left = 1e9                                    # the body stays until the server removes it
		_interrupt(int(st.spawn.get("oid", 0)), false)          # its cast's hand glows go with it (no fizzle)
		var mv: Dictionary = _mover.get(st, {})
		if bool(mv.get("flying", false)):                       # a flier's body comes down to the ground (owner
			mv["flying"] = false                                 # 2026-10-16: dead fliers hung in the air)
			_ground(st)
		if st.view:
			(st.view as Npc).play_death(true)
	elif not was and st.alive:
		st.mode = NpcState.Mode.IDLE


func _ground(st: NpcState) -> void:
	var mv: Dictionary = _mover.get(st, {})
	if bool(mv.get("flying", false)):
		return
	# Every height is found from the server's own Z for it (its last update), never from where it is drawn now
	# (owner 2026-10-14: bots stood on each other and up in a pine tree): the floor pick looks 1.2 m above the height
	# it starts from, so starting from the drawn height let a walker that met a tree, a fixture or a rock ratchet up it
	# 1.2 m at a time, tick after tick - the server's next update only pulled it halfway back.
	var ref := float(mv.get("sy", st.pos.y))
	var at := Vector3(st.pos.x, ref, st.pos.z)
	# in deep water (owner 2026-10-14: companion bots stood on top of the water): the server holds a swimmer at the
	# surface (AutonomousNavigationSurface) and flags it underwater; it swims there - your own swim height
	# (Player.SWIM_FLOAT) - unless a floor above the water is under it (a bridge, a pier). A creature the server keeps
	# deep down (a water beetle) stays at its own depth.
	var w := _water_at(at)
	if w > -INF and w - _grid_at(at) > Player.SWIM_DEPTH and (bool(mv.get("water", false)) or ref < w + 0.5):
		var f := floor_at(at)
		if f <= w:
			st.swimming = true
			# a character (a race figure: players, gamebots, companions) swims at the surface wherever the server has it
			# - 1.65 has no diving (owner 2026-10-17: companions following you over a lake walked its bed, drawn far
			# below you and the gamebots); a creature the server keeps deep down (a water beetle) stays at its depth
			var character := st.info.has("race")
			st.pos.y = w - Player.SWIM_FLOAT if character or ref > w - 1.5 else ref
			return
	st.swimming = false
	# the drawn surface under the server's Z: the ground, or a building floor / porch / bridge just below it (the
	# ground alone pulled indoor NPCs down through house floors - owner 2026-10-11: merchants sunk into the floor)
	var g := floor_at(at)
	# a walker the server has far above everything under it is on the ground (owner 2026-10-15: stable masters' route
	# horses galloping at treetop height): the server moves along a path in straight lines between its points, and
	# the horse routes' points sit ~65 m apart, on the ground - over a dip the line runs up to 50 m in the air. Only a
	# mover: one standing still keeps the server's Z (an upper floor the drawn world has no floor for).
	if g > -INF and ref - g >= 4.0 and float(mv.get("speed", 0.0)) > 0.0:
		st.pos.y = g
		return
	st.pos.y = g if g > -INF and absf(g - ref) < 4.0 else ref  # the server's Z, on the drawn ground where they agree


## kind: the server's RemoveObject type - 0 a dead NPC (its body stays a while: Npc.make_corpse), 1 a living NPC,
## 2 a player.
func _remove(oid: int, park := true, kind := 1, why := "") -> void:
	_obj_wait.erase(oid)
	NamePlates.bots.erase(oid)                           # (its id may be something else's next)
	if door_oids.has(oid):
		doors.erase(door_oids[oid])
		door_oids.erase(oid)
		if target_door == oid:
			target_door = 0
			PlayerData.set_target({})
		return
	if objects.has(oid):
		var o: Node3D = objects[oid]
		objects.erase(oid)
		if int(_beams.get(oid, 0)) != 5:                    # (a reward chest's column waits for it to come back in sight)
			_beams.erase(oid)
		if target_object == oid:                              # (a gravestone prayed at, loot picked up)
			target_object = 0
			PlayerData.set_target({})
		if is_instance_valid(o):
			o.queue_free()
		return
	_mounts.erase(oid)                                        # (back in view: the server's refresh says again)
	var st: NpcState = by_oid.get(oid)
	if st == null:
		return
	if kind == 0 and st.alive:
		_set_health(st, 0, true)                                     # removed dead without a health update first (a pet's,
															# a spell's, another's kill): dead all the same - attack
															# mode on it ends (owner 2026-10-14)
	by_oid.erase(oid)
	_mover.erase(st)
	_dropped[oid] = [String(st.spawn.get("name", "")), why if why != "" else ("server removed it (type %d)" % kind),
			Time.get_ticks_msec(), st.view != null and is_instance_valid(st.view), park and st.alive and st.view != null]
	if st.view:
		if st.view == target:
			clear_target()
		if kind == 0 and st.view is Npc and is_instance_valid(st.view):
			(st.view as Npc).make_corpse()                    # (frees itself once it has sunk)
		elif park and st.alive and is_instance_valid(st.view):
			_park(oid, st)
		else:
			st.view.queue_free()
		st.view = null
	states.erase(st)
	var views := {}
	for i in states.size():                                     # indices are the views' keys
		var s: NpcState = states[i]
		s.index = i
		if s.view:
			views[i] = s.view
	active = views


func _equip(d: Dictionary) -> void:
	var oid := int(d.oid)
	var rows := []
	for it in d.get("items", []):
		rows.append({"slot": int(it.slot), "model": int(it.model), "color": int(it.get("color", 0)),
				"effect": int(it.get("effect", 0)), "emblem": int(it.get("emblem", 0))})   # (a cloak / shield's guild emblem)
	var st: NpcState = by_oid.get(oid)
	var gear := {"hood": (int(d.get("hood", 0)) & 1) != 0, "cloak_hidden": (int(d.get("hidden", 0)) & 1) != 0,
			"helm_hidden": (int(d.get("hidden", 0)) & 2) != 0}
	# the same gear again (the server sends it with every create - a living coming back into view): nothing to redo
	var same: bool = data.equipment.get("srv%d" % oid) == rows and (st == null or st.spawn.get("gear") == gear)
	data.equipment["srv%d" % oid] = rows
	if st:                                                         # its cloak hood and hidden cloak / helm (/hood ...)
		st.spawn["gear"] = gear
	var ws := int(d.get("weapon_slots", 0xFF))
	if same:
		# the same gear, maybe another weapon set active (a bow drawn): only the weapons hang again
		if st and int(st.spawn.get("weapon_slots", -1)) != ws:
			if st.view and st.view.has_method("set_weapon_slots"):
				st.view.set_weapon_slots(ws)
			else:
				st.spawn["weapon_slots"] = ws
		return
	if st:
		st.spawn["weapon_slots"] = ws
	if st and st.view and st.view.has_meta("echo_rows") and st.view.get_meta("echo_rows") == [rows, gear]:
		return                                                  # (a waiting echo taken back: dressed as it was)
	if st and st.view:                                          # dressed again with the new gear
		if st.view == target:
			target = null
		active.erase(st.index)
		st.view.queue_free()
		st.view = null


## ModelChange (0xDB): a living takes another model - a necromancer's shade (822), a berserker's Vendo form, illusions,
## a companion's or bot's too (owner 2026-10-11: companion necromancers stayed human). Its view is made again with
## the new model; yours morphs (Player.morph).
func _model_change(d: Dictionary) -> void:
	var oid := int(d.oid)
	var info := _model_info(int(d.model) & 0x7FFF)
	if oid == Server.me_oid:
		if viewer and viewer.player:
			viewer.player.morph(info)
		return
	var st: NpcState = by_oid.get(oid)
	if st == null or String(st.spawn.get("model", "")) == str(int(d.model)):
		return
	st.spawn["model"] = str(int(d.model))
	if int(d.get("size", 0)) > 0:
		st.spawn["size"] = int(d.size)
	st.info = info
	if st.view:                                                  # drawn again with the new model
		var was_target: bool = st.view == target
		if was_target:
			target = null
		active.erase(st.index)
		st.view.queue_free()
		st.view = null


func _death(oid: int) -> void:
	if oid == Server.me_oid:
		if viewer and viewer.player:
			if not viewer.player.dead and viewer.player.sounds:
				viewer.player.sounds.event("die")
			viewer.player.die()
			if viewer.ui:
				viewer.ui.show_release(true)                    # the death window (RELEASE sends /release)
		return
	var st: NpcState = by_oid.get(oid)
	if st:
		_set_health(st, 0, true)


## The mover: between the server's updates each moving living walks on toward its destination (or along its heading)
## at the speed the server gave - no thinking of its own.
## Livings the server no longer shows (owner 2026-10-14: companions dismissed long ago still stood where they were left,
## client-side dummies after a death, a release or a teleport): the server re-sends every NPC in your range every
## world_npc_update_interval (5 s) and simply stops once one is out of range (6,000 units) or gone - it sends no
## RemoveObject then (ClientService.UpdateNpcs). The old client dropped what wasn't updated any more; so does this:
## no word of it for STALE_MS and it goes.
const STALE_MS := 15000
var _stale_check := 0.0


func _mark_seen(oid: int) -> void:
	var st: NpcState = by_oid.get(oid)
	if st:
		st.seen_at = Time.get_ticks_msec()


func _drop_stale(delta: float) -> void:
	_stale_check -= delta
	if _stale_check > 0.0:
		return
	_stale_check = 2.0
	var now := Time.get_ticks_msec()
	var gone := []
	for oid in by_oid:
		var st: NpcState = by_oid[oid]
		if st.alive and now - st.seen_at > STALE_MS and int(oid) != pet_oid:
			gone.append(int(oid))
	for oid in gone:
		_remove(oid, true, 1, "no word from the server for %d s (stale drop)" % (STALE_MS / 1000))


func _physics_body(delta: float) -> void:
	_drop_stale(delta)
	_sweep_gathers()
	var now_ms := Time.get_ticks_msec()
	for st in _mover:
		var s: NpcState = st
		var mv: Dictionary = _mover[st]
		var speed := float(mv.speed)
		if not s.alive:
			continue
		# riding someone else's steed (a taxi horse): the steed carries it (_seat_riders); on its own horse it moves as
		# anyone does (owner 2026-11-16: bots riding behind you - "their mount does not animate and they seem to have a
		# weird jitter": skipped here, they only jumped from one server update to the next and their horse stood still)
		if s.ride_clip != "" and not _mounts.has(int(s.spawn.get("oid", 0))):
			continue
		if speed <= 0.0:
			s.mode = NpcState.Mode.FIGHT if int(mv.target) != 0 or now_ms < s.combat_until else NpcState.Mode.IDLE
			s.running = false
			s.fighting = int(mv.target) != 0 or now_ms < s.combat_until
			_face_foe(s, mv, delta)
			continue
		var step := speed * 0.025 * delta
		var dest = mv.dest
		if _ridden(s):
			_move_ridden(s, mv, step, delta)
			continue
		if dest is Vector3:
			var to: Vector3 = dest - s.pos
			to.y = 0.0
			if to.length() <= step:
				s.pos = Vector3(dest.x, s.pos.y, dest.z)
				mv["speed"] = 0.0
			else:
				s.pos += to.normalized() * step
				s.yaw = atan2(to.x, to.z)
		else:
			s.pos += Vector3(sin(s.yaw), 0.0, cos(s.yaw)) * step
		_ground(s)
		s.mode = NpcState.Mode.WALK
		s.running = speed >= RUN_UNITS
		s.fighting = int(mv.target) != 0 or now_ms < s.combat_until   # chasing its target: weapons stay drawn
		_track_foe(s, mv)
	_seat_riders()
	_dress_mounts()


## Whom it fights and where they are (owner 2026-11-16: "make sure the bot's head tracking faces their target when
## they're fighting someone, not the player. Also, sometimes they face the wrong direction when fighting (their back is
## to the monster)"). The foe is its target from the position updates, else the last one it swung, shot or cast at
## (_combat; a gamebot's updates carry no target). Its head looks at the foe (Npc._look_point).
func _track_foe(s: NpcState, mv: Dictionary) -> void:
	if int(mv.target) > 0:
		s.foe_oid = int(mv.target)
	if not s.fighting or s.foe_oid == 0:
		s.foe_oid = 0
		s.foe_pos = Vector3.INF
		return
	var fst: NpcState = by_oid.get(s.foe_oid)
	if fst != null and not fst.alive:
		s.foe_pos = Vector3.INF
		return
	s.foe_pos = _view_pos(s.foe_oid)


const FACE_FOE_M := 40.0                     # a foe this near is faced (melee, and casters and archers at range)


## ...and, standing still while it fights, it turns to face them - the server only turns a monster as it moves or as
## it swings, and a standing bot often never (its back to what it was fighting). Eased, so it turns as a body would.
func _face_foe(s: NpcState, mv: Dictionary, delta: float) -> void:
	_track_foe(s, mv)
	if s.foe_pos == Vector3.INF or s.ride_clip != "":
		return
	var to := s.foe_pos - s.pos
	to.y = 0.0
	if to.length() < 0.3 or to.length() > FACE_FOE_M:
		return
	s.yaw = lerp_angle(s.yaw, atan2(to.x, to.z), clampf(delta * 8.0, 0.0, 1.0))


## A ridden steed between the server's updates (owner 2026-10-17: stable horses jittered beside their riders, flights
## turned wildly): it never stops at its next path point - it runs on along its way until the server says it stopped -
## and never turns back toward a point it has already passed (that flipped it round); it turns smoothly. A flying
## mount (its figure a gryphon, amphitere or dragonfly) flies at the server's height, eased; a horse runs on the ground.
const FLIER_FIGURES := ["gryphon", "amphitere", "dragonfly", "dfly"]


func _move_ridden(s: NpcState, mv: Dictionary, step: float, delta: float) -> void:
	var dest = mv.dest
	var aim := s.yaw
	if dest is Vector3:
		var to: Vector3 = dest - s.pos
		to.y = 0.0
		var ahead := Vector3(sin(s.yaw), 0.0, cos(s.yaw))
		if to.length() > step and to.normalized().dot(ahead) > 0.0:
			aim = atan2(to.x, to.z)                            # still ahead: steer for it
	s.yaw = lerp_angle(s.yaw, aim, minf(1.0, delta * 6.0))
	s.pos += Vector3(sin(s.yaw), 0.0, cos(s.yaw)) * step
	if String(s.info.get("figure", "")).to_lower() in FLIER_FIGURES:
		s.pos.y = lerpf(s.pos.y, float(mv.get("sy", s.pos.y)), minf(1.0, delta * 4.0))
	else:
		_ground(s)
		# over a rise the server's straight line between route points runs under the hill (owner 2026-10-17: Huginfell
		# to Raumarik, the horse sank into the slopes): a ridden walker stays on the land, where _ground only pulled
		# one down from a line in the air
		var grid := _grid_at(s.pos)
		if grid > -INF and s.pos.y < grid - 0.3:
			var f := floor_at(Vector3(s.pos.x, grid, s.pos.z))
			s.pos.y = f if f > -INF and f >= grid - 0.3 else grid
	_gallop(s)
	s.mode = NpcState.Mode.WALK
	s.running = true


## The old server's con table (npcs.json "con"); without it the level difference.
func con_level(player_level: int, npc_level: int) -> int:
	if _con.is_empty() or player_level < 0 or player_level >= _con.size():
		return clampi(npc_level - player_level, -3, 3)
	var row: Array = _con[player_level]
	return int(row[npc_level]) if npc_level >= 0 and npc_level < row.size() else 3


# ---------------------------------------------------------------- you and the server

## Targeting on the server, as the old client did: "You target [X]." here, the examine line from the server (the
## examine bit), the in-view bits so it doesn't answer "Target is not in view."
func select(n: Npc) -> void:
	if n == null or not n.state.alive:
		return
	target = n
	target_object = 0
	target_door = 0                                          # (claude 2026-12-13: a door's health filled this bar)
	var nm := String(n.spawn.name)
	var lower := nm.length() > 0 and nm[0] == nm[0].to_lower()
	PlayerData.message.emit(("You target the [%s]." % nm) if lower else ("You target [%s]." % nm), "system")
	PlayerData.set_target({"name": nm, "level": n.state.level, "con_color": n.con_color(PlayerData.level),
			"health": n.state.health, "guild": String(n.spawn.get("guild", ""))})
	if Server.client:
		Server.client.call("Target", int(n.spawn.get("oid", 0)), 0x8000 | 0x6000)


func clear_target() -> void:
	target_door = 0
	target_object = 0
	super.clear_target()
	if Server.client and Server.playing:
		Server.client.call("Target", 0, 0)


## Resting at a campfire (owner 2026-11-29: "fade out the screen to black for about 5 seconds, and then adjust the time
## to the time selected"): black over a second and a half, the world's clock moved on while it is dark (the sky, the
## weather, the date), then the new hour fades in.
const WorldClock := preload("res://game/world_clock.gd")
var _rest_layer: CanvasLayer


func _rest_fade(offset: float, which: String) -> void:
	if _rest_layer and is_instance_valid(_rest_layer):
		_rest_layer.queue_free()
	_rest_layer = CanvasLayer.new()
	_rest_layer.layer = 120
	add_child(_rest_layer)
	var black := ColorRect.new()
	black.color = Color(0, 0, 0, 0)
	black.set_anchors_preset(Control.PRESET_FULL_RECT)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rest_layer.add_child(black)
	var words := UiArt.label("You rest by the fire until %s..." % which if which != "" else "You rest by the fire...", 14, UiArt.CREAM)
	words.set_anchors_preset(Control.PRESET_FULL_RECT)
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	words.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	words.modulate.a = 0.0
	_rest_layer.add_child(words)
	var layer := _rest_layer
	var tw := create_tween()
	tw.tween_property(black, "color:a", 1.0, 1.5)
	tw.parallel().tween_property(words, "modulate:a", 1.0, 1.5)
	tw.tween_callback(func():
		WorldClock.offset_s = offset
		if viewer and viewer.get("sky") and viewer.sky.has_method("clock_jumped"):
			viewer.sky.clock_jumped())
	tw.tween_interval(2.0)
	tw.tween_property(words, "modulate:a", 0.0, 0.5)
	tw.tween_property(black, "color:a", 0.0, 1.5)
	tw.tween_callback(func():
		if is_instance_valid(layer):
			layer.queue_free())


## A ferry crossing (owner 2026-12-04: "a nice fade to black and then reappearance at the other dock"): black with the
## crossing's words while the server moves you (StoryQuestManager.Ferry: 1.7 s in), then the far shore.
func _crossing_fade(words: String) -> void:
	if _rest_layer and is_instance_valid(_rest_layer):
		_rest_layer.queue_free()
	_rest_layer = CanvasLayer.new()
	_rest_layer.layer = 120
	add_child(_rest_layer)
	var black := ColorRect.new()
	black.color = Color(0, 0, 0, 0)
	black.set_anchors_preset(Control.PRESET_FULL_RECT)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rest_layer.add_child(black)
	var label := UiArt.label(words, 14, UiArt.CREAM)
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.modulate.a = 0.0
	_rest_layer.add_child(label)
	var layer := _rest_layer
	var tw := create_tween()
	tw.tween_property(black, "color:a", 1.0, 1.2)
	tw.parallel().tween_property(label, "modulate:a", 1.0, 1.2)
	tw.tween_interval(2.6)                                   # (the move lands under the black, and the world loads)
	tw.tween_property(label, "modulate:a", 0.0, 0.5)
	tw.tween_property(black, "color:a", 0.0, 1.4)
	tw.tween_callback(func():
		if is_instance_valid(layer):
			layer.queue_free())


func interact(n: Npc) -> void:
	if n == null or Server.client == null:
		return
	var r := Server.to_region(_current_zone(), player.global_position)
	Server.client.call("Interact", int(n.spawn.get("oid", 0)), int(r.x), int(r.y))


var _poses := {}                         # oid -> [a story person's pose (#POSE), when]: put on its view whenever one is built


## Where a living's head is: its head bone, or near its top.
func _head_of(v: Node3D, tall: float) -> Vector3:
	for sk in v.find_children("*", "Skeleton3D", true, false):
		var s := sk as Skeleton3D
		for i in s.get_bone_count():
			if s.get_bone_name(i).to_lower().ends_with("head"):
				return s.global_transform * s.get_bone_global_pose(i).origin
	return v.global_position + Vector3(0, tall * 0.88, 0)


## A weapon's light: at once - or, its bearer calling a brand down on it, as the magic reaches the blade (ClassFx._lay).
func _blade(oid: int, magic: int) -> void:
	blades[oid] = magic
	var wait := int(ClassFx.holding.get(oid, 0)) - Time.get_ticks_msec()
	if wait > 0:
		await get_tree().create_timer(wait / 1000.0).timeout
		if int(blades.get(oid, 0)) != magic:
			return
	var v := _view_of(oid)
	if v and is_instance_valid(v) and v.has_method("set_brand"):
		v.call("set_brand", magic)


func update_views(max_build: int) -> void:
	super.update_views(max_build)
	_objects_ready()
	# an echo fights from the moment it is there: in its maker's own stance, never at ease, never in a seat or a saddle that
	# someone before it with its object id had
	for oid in echoes:
		var hst: NpcState = by_oid.get(oid)
		if hst:
			hst.combat_until = Time.get_ticks_msec() + 2000
			hst.ride_clip = ""
			_mounts.erase(oid)
			_riders.erase(oid)
			_poses.erase(oid)
	for oid in _gathering.keys():
		var est: NpcState = by_oid.get(oid)
		var ev := est.view as Npc if est and is_instance_valid(est.view) else null
		if ev and ev.visible:
			EchoMist.gather(self, ev.global_position)
			# (and over its maker, the same: which of them is new nobody can say - Ryan, 26 Dec 2026)
			var maker: Node = player if int(echoes.get(oid, 0)) == Server.me_oid else _view_of(int(echoes.get(oid, 0)))
			if maker is Node3D and is_instance_valid(maker) and (maker as Node3D).visible \
					and (maker as Node3D).global_position.distance_to(ev.global_position) > 0.6 \
					and Time.get_ticks_msec() - int(_gathered_by.get(maker.get_instance_id(), -9999)) > 300:
				_gathered_by[maker.get_instance_id()] = Time.get_ticks_msec()
				EchoMist.gather(self, (maker as Node3D).global_position)
			SpellFx.sound(player.sounds if int(echoes.get(oid, 0)) == Server.me_oid and player else _sounds_of(ev), EchoMist.GATHER_SOUND, "hit")
			_gathering.erase(oid)
		elif Time.get_ticks_msec() - int(_gathering[oid]) > 2000:
			_gathering.erase(oid)
	for oid in _court.keys():
		if int(_court[oid]) == 0:
			continue
		var cst: NpcState = by_oid.get(oid)
		var cv := cst.view as Npc if cst and is_instance_valid(cst.view) else null
		if cv and cv.visible and cv.get("model") is Node3D:
			# (made at the horn's first note, seen when the sword has come down)
			var there := Time.get_ticks_msec() - int(_court[oid]) >= COURT_MS
			(cv.model as Node3D).visible = there
			if not there:
				continue
			_court[oid] = 0
			if not String(cst.spawn.get("name", "")).begins_with("chaplain"):
				cst.combat_until = Time.get_ticks_msec() + 12000      # (weapons in hand)
				cst.fighting = true
			if String(cst.spawn.get("name", "")).begins_with("archer"):
				cv.bow_draw()
			CourtFx.arrive(self, cv)
		elif Time.get_ticks_msec() - int(_court[oid]) > 12000:
			_court.erase(oid)
	for oid in _rising.keys():
		var rst: NpcState = by_oid.get(oid)
		var rv := rst.view as Npc if rst and is_instance_valid(rst.view) else null
		if rv and ClassFx.rise(self, rv):
			_rising.erase(oid)
			_rocks[oid] = true
		elif Time.get_ticks_msec() - int(_rising[oid]) > 2000:
			_rising.erase(oid)
	for oid in _poses.keys():
		var pst: NpcState = by_oid.get(oid)
		if pst == null:
			if not _parked.has(oid) and Time.get_ticks_msec() - int(_poses[oid][1]) > 60000:
				_poses.erase(oid)                         # (long gone: its object id may be someone else's next)
			continue
		_poses[oid][1] = Time.get_ticks_msec()
		if pst.view is Npc and (pst.view as Npc).pose != String(_poses[oid][0]):
			(pst.view as Npc).set_pose(String(_poses[oid][0]))
	var now := Time.get_ticks_msec()
	for oid in _parked.keys():                                   # parked too long: let go
		if now - int(_parked[oid][6]) > PARK_S * 1000.0:
			_drop_parked(oid)
	if target and is_instance_valid(target):
		PlayerData.target["health"] = target.state.health


var _sheet_parts := ""
var _parts := {}                         # a long line's pieces: id -> [pieces] (NewClient.Send splits lines over ~1.8 KB)


func _message(d: Dictionary) -> void:
	var t := int(d.type)
	if String(d.text).begins_with("#PART|"):              # #PART|id|i|n|piece: put back together, then handled whole
		var f := String(d.text).split("|", true, 4)
		if f.size() < 5:
			return
		var n := int(f[3])
		if not _parts.has(f[1]):
			_parts[f[1]] = []
			_parts[f[1]].resize(n)
		var arr: Array = _parts[f[1]]
		var i := int(f[2])
		if i >= 0 and i < arr.size():
			arr[i] = f[4]
		if arr.has(null):
			return
		_parts.erase(f[1])
		var whole := d.duplicate()
		whole.text = "".join(PackedStringArray(arr))
		_message(whole)
		return
	if String(d.text).begins_with("#CSELL|"):             # selling to your companion (PersonalCompanions.Sell.cs)
		var cs = JSON.parse_string(String(d.text).substr(7))
		if cs is Dictionary and viewer and viewer.ui:
			viewer.ui.open_companion_sell(cs)
		return
	if String(d.text).begins_with("#BAG|"):               # backpack places bought (Backpack.cs): the bags grow
		PlayerData.bag_extra = clampi(int(String(d.text).substr(5)), 0, PlayerData.MAX_EXTRA)
		PlayerData.inventory_changed.emit()
		return
	if String(d.text).begins_with("#WAL|"):               # your wallet (PlayerWallet.cs): the modern inventory shows it
		preload("res://game/ui/modern_bags.gd").receive_wallet(String(d.text).substr(5))
		return
	if String(d.text).begins_with("#LOOT|"):              # the loot feed (LootFeed.cs): the modern HUD's, never the chat
		if viewer and viewer.ui and viewer.ui.modern:
			viewer.ui.modern.loot.receive(String(d.text).substr(6))
		return
	if String(d.text).begins_with("#SMENU|"):             # the interact menu (SocialMenuCommandHandler): title|label=action..
		var mf := String(d.text).substr(7).split("|")
		var entries := []
		for i in range(1, mf.size()):
			var kv := String(mf[i]).split("=", true, 1)
			if kv.size() == 2:
				entries.append([kv[0], kv[1]])
		if viewer and viewer.ui and viewer.ui.get("social_menu") and not entries.is_empty():
			viewer.ui.social_menu.open(String(mf[0]), entries)
		return
	if String(d.text).begins_with("#COMPANION|"):         # your companion's name (PersonalCompanions.cs): its abilities show
		PlayerData.set_meta("companion", String(d.text).substr(11))
		Server.skills_changed.emit()
		return
	if String(d.text).begins_with("#CMARK|"):             # your companion's idea, on the maps (PersonalCompanions.Mind)
		preload("res://game/ui/group_marks.gd").set_mark(String(d.text))
		return
	if String(d.text).begins_with("#CAMP|"):              # sitting at a campfire (CampingSupplies.cs): seconds to its warmth
		var secs := String(d.text).substr(6)
		if secs == "" or int(secs) <= 0:
			Server.effects.erase(-1)
		else:                                             # the effects bar's own icon, counting down (a fire's spell icon)
			Server.effects[-1] = {"icon": 3161, "name": "Campfire: warmth coming", "negative": 0,
					"until": Time.get_ticks_msec() + int(secs) * 1000}
		PlayerData.effects_changed.emit()
		return
	if String(d.text).begins_with("#FX|"):                # a novelty potion's look on you (NoveltyPotions.cs): kind|value|secs|name
		var ff := String(d.text).substr(4).split("|")
		if ff.size() >= 3:
			if viewer and viewer.player and viewer.player.has_method("fx"):
				viewer.player.fx(String(ff[0]), String(ff[1]))
			var key: int = FX_ICONS.get(String(ff[0]), [0, 0])[0]
			if key != 0:
				if int(ff[2]) <= 0:
					Server.effects.erase(key)
				else:
					Server.effects[key] = {"icon": FX_ICONS[String(ff[0])][1], "name": String(ff[3]) if ff.size() > 3 else "",
							"negative": 1 if String(ff[0]) == "deathshadow" else 0, "until": Time.get_ticks_msec() + int(ff[2]) * 1000}
				PlayerData.effects_changed.emit()
		return
	if String(d.text).begins_with("#ITAG|"):              # what kind of thing your items are (ItemTags.cs): slot:tag;...
		for part in String(d.text).substr(6).split(";"):
			var kv := String(part).split(":")
			if kv.size() == 2:
				if kv[1] == "":
					Server.item_tags.erase(int(kv[0]))
				else:
					Server.item_tags[int(kv[0])] = kv[1]
		PlayerData.inventory_changed.emit()
		return
	if String(d.text).begins_with("#GRAVE|"):             # where your gravestone stands (GraveMarks.cs), or none
		preload("res://game/ui/grave_mark.gd").receive(String(d.text).substr(7))
		return
	if String(d.text).begins_with("#BLOCK|"):             # build-tool doors still shut for you (BuildLocks.cs): zone|x|y|r|words;...
		build_locks.clear()
		for part in String(d.text).substr(7).split(";", false):
			var lf := part.split("|")
			if lf.size() >= 5:
				build_locks.append({"zone": int(lf[0]), "x": float(lf[1]), "y": float(lf[2]), "r": float(lf[3]), "words": lf[4]})
		return
	if String(d.text).begins_with("#EVWARD|"):            # who an event has you keep alive (DynamicEventRuntime.SayWards)
		preload("res://game/npcs/health_plates.gd").guard(String(d.text).substr(8))
		return
	if String(d.text).begins_with("#EVCARRY|"):           # who carries / holds a key / bears one (SayWards)
		preload("res://game/npcs/health_plates.gd").carry(String(d.text).substr(9))
		return
	if String(d.text).begins_with("#EVBOSS|"):            # an event stage's boss: a crest over its head (SayWards)
		preload("res://game/npcs/health_plates.gd").boss(String(d.text).substr(8))
		return
	if String(d.text).begins_with("#EVSND|"):             # an event's horn: stage|realm (a new stage), max|realm (you won it)
		var sf := String(d.text).substr(7).split("|")
		event_horn(self, sf[0] == "max", sf[1] if sf.size() > 1 else "hibernia")
		return
	if String(d.text).begins_with("#BEAM|"):              # a Superior / Legendary drop's light column (LootOverhaul.Beam): oid|tier
		var bf := String(d.text).substr(6).split("|")
		if bf.size() >= 2:
			_beams[int(bf[0])] = int(bf[1])
			if objects.has(int(bf[0])):
				_add_beam(objects[int(bf[0])], int(bf[1]))
		return
	if String(d.text).begins_with("#STYLE|"):             # the STYLE page's state (CharacterStyle.cs)
		Server.style_line(String(d.text).split("|"))
		return
	if String(d.text).begins_with("#CRAFT|"):             # a crafter's commissions (Commissions.cs): the parchment page's order
		var cf := String(d.text).split("|", true, 2)
		var pp = preload("res://game/ui/parchment_page.gd").of(self)
		if pp == null or cf.size() < 3:
			return
		if cf[1] == "svc":
			var sf := String(d.text).split("|")
			if sf.size() >= 7:
				var coid := int(sf[2])
				var ckey := String(sf[3])
				pp.npc_service(coid, String(sf[5]), String(sf[6]), "craft_" + ckey, String(sf[4]),
						func(): Server.command("/commission open %d %s" % [coid, ckey]))
		else:
			pp.craft(String(cf[1]), String(cf[2]))
		return
	if String(d.text).begins_with("#CSTYLE|"):            # your companion's gear and looks (CharacterStyle.cs)
		Server.cstyle_line(String(d.text).split("|"))
		return
	if String(d.text).begins_with("#RESPEC|"):            # banked respecs (LootUses.SendRespecs): full|single|realm
		var rf := String(d.text).split("|")
		if rf.size() > 3:
			PlayerData.respecs = {"full": int(rf[1]), "single": int(rf[2]), "realm": int(rf[3])}
			PlayerData.respecs_changed.emit()
		return
	if String(d.text).begins_with("#PHEN|"):              # a realm's wonder (RealmPhenomena.cs): id|x|y|z|extra..
		if phenomena == null:
			phenomena = PhenomenaScript.new()
			phenomena.name = "Phenomena"
			phenomena.set("sw", self)
			add_child(phenomena)
		phenomena.call("play", String(d.text).split("|"))
		return
	if String(d.text).begins_with("#HCDEATH|") or String(d.text).begins_with("#HCGHOST|") or String(d.text).begins_with("#HCWORLD|") \
			or String(d.text).begins_with("#EPITAPH|") or String(d.text).begins_with("#MEMORIAL|") or String(d.text).begins_with("#MEMIDX|") or String(d.text).begins_with("#MEMLIST|") \
			or String(d.text).begins_with("#REGIDX|") or String(d.text).begins_with("#REGLIST|"):   # the Hardcore world (Hardcore.cs; the registry: owner 2026-12-02, "a combat window chat message still")
		HcUi.handle(self, String(d.text))
		return
	if String(d.text).begins_with("#DIFF|"):              # the world's difficulty (WorldDifficulty.cs): level|name
		var df := String(d.text).split("|")
		if df.size() >= 3:
			Server.set_meta("world_difficulty", [int(df[1]), String(df[2])])
		return
	if String(d.text).begins_with("#ACH|"):               # the ACHIEVEMENTS page's state (Achievements.cs)
		Server.ach_line(String(d.text).split("|"))
		return
	if String(d.text).begins_with("#UNLOCK|"):            # a look, dye, mount or achievement unlocked: kind|model|name
		var uf := String(d.text).split("|")
		if uf.size() >= 4:
			Server.style_unlocked.emit(String(uf[1]), int(uf[2]), String(uf[3]))
		return
	if String(d.text).begins_with("#WCLK|"):              # the world's clock (WorldCalendar.cs): its offset, real seconds
		WorldClock.offset_s = float(String(d.text).substr(6))
		if viewer and viewer.get("sky") and viewer.sky.has_method("clock_jumped"):
			viewer.sky.clock_jumped()
		return
	if String(d.text).begins_with("#REST|"):              # resting at a campfire (WorldRest.cs): offset|dawn/noon/dusk/midnight
		var rf := String(d.text).substr(6).split("|")
		_rest_fade(float(rf[0]), String(rf[1]) if rf.size() > 1 else "")
		return
	if String(d.text).begins_with("#POSE|"):              # how a story person holds itself (StoryQuestManager): oid|pose
		var pf := String(d.text).substr(6).split("|")
		if pf.size() >= 2:
			_poses[int(pf[0])] = [pf[1], Time.get_ticks_msec()]   # (often before the living itself arrives)
			var pst: NpcState = by_oid.get(int(pf[0]))
			if pst and pst.view is Npc:
				(pst.view as Npc).set_pose(pf[1])
		return
	if String(d.text).begins_with("#FADE|"):              # a ferry crossing (StoryQuestManager.Ferry): words on the black
		_crossing_fade(String(d.text).substr(6))
		return
	if String(d.text).begins_with("#SIT|"):               # a bot sitting at a campfire (AutonomousCampfireVisits): oid|1/0
		var sf := String(d.text).substr(5).split("|")
		if sf.size() >= 2:
			var sst: NpcState = by_oid.get(int(sf[0]))
			if sst and sst.view is Npc:
				(sst.view as Npc).set_sitting(sf[1] == "1")
		return
	if String(d.text).begins_with("#PET|"):               # your commander's retinue (HeroInfo.cs): the modern pet window
		preload("res://game/ui/modern_hud.gd").receive_pets(String(d.text).substr(5))
		return
	if String(d.text).begins_with("#CFG|"):               # a setting kept on the character (HeroInfo.cs)
		Server.cfg_line(String(d.text).substr(5))
		return
	if String(d.text).begins_with("#CH|"):                # a channelled cast (ChannelCasting.cs): the channel bar
		Server.channel_line(String(d.text).substr(4))
		return
	if String(d.text).begins_with("#BOOK|"):              # the spellbook roadmap (HeroInfo.cs): the modern Hero panel
		Server.book_line(String(d.text).substr(6))
		return
	if String(d.text).begins_with("#BTIER|"):             # bots' strength next to you (MonsterTiers.BotStrengthTo)
		for part in String(d.text).substr(7).split(";", false):
			var kv := part.split(":")
			if kv.size() == 2:
				bot_tiers[int(kv[0])] = int(kv[1])
		return
	if String(d.text).begins_with("#DEAD|"):              # fallen bots: lying where they fell (MonsterMoves.PushVitals)
		for part in String(d.text).substr(6).split(";", false):
			var kv := part.split(":")
			if kv.size() < 4:
				continue
			var st: NpcState = by_oid.get(int(kv[0]))
			if st == null:
				continue
			var at := scene_pos(float(kv[1]), float(kv[2]), float(kv[3]))
			var mv: Dictionary = _mover.get(st, {})
			if not st.alive and st.pos.distance_to(at) < 1.0:
				continue
			mv["speed"] = 0.0
			mv["dest"] = null
			mv["target"] = 0
			mv["sy"] = at.y
			st.pos = at
			_ground(st)
			if st.view:
				(st.view as Node3D).global_position = st.pos
			if st.alive:
				_set_health(st, 0, true)
		return
	if String(d.text).begins_with("#VIT|"):               # endurance / power under the plates (MonsterMoves.PushVitals)
		for part in String(d.text).substr(5).split(";", false):
			var kv := part.split(":")
			if kv.size() == 3:
				vit[int(kv[0])] = [int(kv[1]), int(kv[2])]
		return
	if String(d.text).begins_with("#DBF|") or String(d.text).begins_with("#BUF|"):   # a monster's debuffs (and its buffs:
		# the target window, 2026-12-06), over its plate (TargetDebuffs.cs): oid|icon:secs;..
		var into: Dictionary = buffs if String(d.text).begins_with("#BUF|") else debuffs
		var parts := String(d.text).substr(5).split("|")
		if parts.size() >= 2:
			var list := []
			var now := Time.get_ticks_msec()
			for e in parts[1].split(";", false):
				var kv := e.split(":")
				if kv.size() == 2:
					list.append([int(kv[0]), now + int(kv[1]) * 1000 if int(kv[1]) > 0 else 0])
			if list.is_empty():
				into.erase(int(parts[0]))
			else:
				into[int(parts[0])] = list
		return
	if String(d.text).begins_with("#TIER|"):              # monsters' fixed con tiers (MonsterTiers.cs): oid:tier;...
		for part in String(d.text).substr(6).split(";", false):
			var kv := part.split(":")
			if kv.size() == 2:
				tiers[int(kv[0])] = int(kv[1])
		return
	if String(d.text).begins_with("#ELV|"):               # the level you fight your target at (LevelScaling)
		Server.set_fight_level(String(d.text).substr(5))
		return
	if String(d.text).begins_with("#SNG|"):               # the Song Wheel's songs (HibernianKits.cs)
		preload("res://game/ui/song_wheel.gd").receive(String(d.text).substr(5))
		return
	if String(d.text).begins_with("#BOT|"):               # this object is a bot (PacketLib1124.SendNPCCreate; names options)
		NamePlates.bots[int(String(d.text).substr(5))] = true
		return
	if String(d.text).begins_with("#ECHO|"):              # a Veilblade's echo: whose (PacketLib1124; Echoes.cs)
		var ec := String(d.text).substr(6).split("|")
		if ec.size() == 2:
			echoes[int(ec[0])] = int(ec[1])
			_gathering[int(ec[0])] = Time.get_ticks_msec()
		return
	if String(d.text).begins_with("#STING|"):             # what struck an echo: its head wrung (Echoes.Sting)
		var wst: NpcState = by_oid.get(int(String(d.text).substr(7)))
		var wv: Node3D = wst.view as Node3D if wst and is_instance_valid(wst.view) else null
		if wv == null and int(String(d.text).substr(7)) == Server.me_oid:
			wv = player
		if wv and wv.is_inside_tree():
			var tall := float(wv.get("height")) if wv is Npc else 1.8
			EchoMist.sting(self, _head_of(wv, tall), tall)
			SpellFx.land(EchoMist.STING_FX, wv, tall, player.sounds if player else null, false, true, true)
		return
	if String(d.text).begins_with("#RAGE|"):              # enraged by an echo it struck: oid|how much (0: over)|ms (Echoes.SetRage)
		var rg := String(d.text).substr(6).split("|")
		var rv: Node = _view_of(int(rg[0])) if rg.size() >= 3 else null
		if rv is Npc and is_instance_valid(rv):
			(rv as Npc).set_rage(int(rg[1]), int(rg[2]))
		return
	if String(d.text).begins_with("#ECHOES|"):            # how many you have (Echoes.Pips)
		var ep := String(d.text).substr(8).split("|")
		echo_count = int(ep[0])
		echo_max = int(ep[1]) if ep.size() > 1 else 0
		return
	if String(d.text).begins_with("#BRAND|"):             # a Caliburn's slots: next up|mantle|magic|blows|magic|blows ... (Brands.Tell)
		var bp := String(d.text).substr(7).split("|")
		if bp.size() >= 4:
			var slots := []
			for i in range(2, bp.size() - 1, 2):
				slots.append([int(bp[i]), int(bp[i + 1])])
			if int(brand.get("next", -1)) != int(bp[0]):
				brand["turned"] = Time.get_ticks_msec()
			brand["next"] = int(bp[0])
			brand["mantle"] = int(bp[1]) > 0
			brand["slots"] = slots
		return
	if String(d.text).begins_with("#BLADE|"):             # whose weapon holds which magic: its light, on anyone near
		var lp := String(d.text).substr(7).split("|")
		if lp.size() >= 2:
			_blade(int(lp[0]), int(lp[1]))
		return
	if String(d.text).begins_with("#ARRIVE|"):            # one of a Banneret's court (PacketLib1124, before it is made)
		_court[int(String(d.text).substr(8))] = Time.get_ticks_msec()
		return
	if String(d.text).begins_with("#CHAMBERS|"):          # yours: how many|next omen|which are true now|hex|omen ...
		var kp := String(d.text).substr(10).split("|")
		if kp.size() >= 3:
			var kept := []
			for i in range(3, kp.size() - 1, 2):
				kept.append([int(kp[i]), int(kp[i + 1])])
			var mask := int(kp[2])
			if mask & ~int(chambers.get("mask", 0)):
				chambers["lit"] = Time.get_ticks_msec()
			chambers["most"] = int(kp[0])
			chambers["next"] = int(kp[1])
			chambers["mask"] = mask
			chambers["held"] = kept
			var sp = ClassFx.spirits(Server.me_oid)
			if sp:                                        # (the ones that see it coming cry out)
				sp.glow = {}
				for i in kept.size():
					if mask & (1 << i):
						sp.glow[i] = 0.6
		return
	if String(d.text).begins_with("#DECREE|"):            # the decree of yours that stands (Banneret.Tell)
		decree = int(String(d.text).substr(8))
		return
	if String(d.text).begins_with("#RISE|"):              # a rock elemental climbs out of the ground (Brands.Stand)
		_rising[int(String(d.text).substr(6))] = Time.get_ticks_msec()
		return
	if String(d.text).begins_with("#") and ClassFx.receive(self, String(d.text)):
		return
	if String(d.text).begins_with("#GEIS|"):              # a Geisbound's vow (Geasa.Tell): vows|strokes|state|x|y|z|radius
		var gp := String(d.text).substr(6).split("|")
		if gp.size() >= 7:
			geis = {"vows": int(gp[0]), "strokes": int(gp[1]), "state": int(gp[2]), "r": int(gp[6]) * 0.025}
			if int(gp[6]) > 0:
				geis["at"] = scene_pos(float(gp[3]), float(gp[4]), float(gp[5]))
		return
	if String(d.text).begins_with("#BOTN|"):              # a realm bot's map dot: its name (AutonomousBotMapMarkers)
		var bn := String(d.text).substr(6).split("|", true, 1)
		if bn.size() == 2:
			Server.bot_names[int(bn[0])] = bn[1]
		return
	if String(d.text).begins_with("#SIEGE|"):             # the zone's siege in the zone panel (ZoneSiege.cs)
		preload("res://game/ui/event_tracker.gd").receive_siege(String(d.text).substr(7))
		return
	if String(d.text).begins_with("#REP|"):               # the zone panel's reputation bars (ReputationService.Push)
		preload("res://game/ui/event_tracker.gd").receive_rep(String(d.text).substr(5))
		return
	if String(d.text).begins_with("#REPW|"):              # the Reputation window (/rep, ReputationService.SendWindow)
		var rw = viewer.ui.get("reputation_window") if viewer and viewer.ui else null
		if rw:
			rw.receive(String(d.text).substr(6))
		return
	if String(d.text).begins_with("#REPUP|"):             # a new rank with a faction or the realm: a moment for it
		var ru := String(d.text).substr(7).split("|")
		if ru.size() >= 2 and viewer and viewer.ui:
			viewer.ui.center_message("%s: %s" % [ru[0].to_upper(), ru[1].to_upper()])
			if ru.size() >= 3 and ru[2] != "":
				viewer.ui.center_message("You may now be called %s" % ru[2], true)
			var rws = viewer.ui.get("reputation_window")
			if rws and rws.visible:
				Server.command("/rep window")
		return
	if String(d.text).begins_with("#TITLES|"):            # the titles the bots near you wear (ReputationService.PushTitles)
		NamePlates.receive_titles(String(d.text).substr(8))
		return
	if String(d.text).begins_with("#ZXP|"):               # the zone panel: name, rating, your rate here (ZoneRates.cs)
		preload("res://game/ui/event_tracker.gd").receive_zone(String(d.text).substr(5))
		return
	if String(d.text).begins_with("#QMK|"):               # every story quest's goal (StoryQuestManager.PushPins)
		preload("res://game/quests/quest_pins.gd").receive(String(d.text).substr(5))
		return
	if String(d.text).begins_with("#EV|"):                # the dynamic events of this zone (DynamicEventManager.cs)
		preload("res://game/ui/event_tracker.gd").receive(String(d.text).substr(4))
		return
	if String(d.text).begins_with("#CSHEETP|"):           # a piece of the companion sheet (the rest follows)
		_sheet_parts += String(d.text).substr(9)
		return
	if String(d.text).begins_with("#CSHEET|"):            # your companion's character sheet (PersonalCompanions.Sheet)
		var whole := _sheet_parts + String(d.text).substr(8)
		_sheet_parts = ""
		var cs = viewer.ui.get("companion_sheet") if viewer and viewer.ui else null
		if cs:
			cs.receive(whole)
		return
	if String(d.text).begins_with("#EVL|"):               # the /events window's list (DynamicEventsCommandHandler)
		var ew = viewer.ui.get("events_window") if viewer and viewer.ui else null
		if ew:
			ew.receive(String(d.text).substr(5))
		return
	if String(d.text).begins_with("#TUNE|"):              # the /tier tune window's numbers (MonsterTiers.cs)
		var tw = viewer.ui.get("tune_window") if viewer and viewer.ui else null
		if tw:
			tw.receive(String(d.text).substr(6))
		return
	if String(d.text).begins_with("#PRIV|"):              # your account level, and whether it may switch (DevMode.cs)
		var pp := String(d.text).split("|")
		if pp.size() >= 3:
			Server.priv_level = int(pp[1])
			Server.can_gm = pp[2] == "1"
			Server.priv_changed.emit()
		return
	if String(d.text).begins_with("#ZMARK|"):             # the /zmark window's lists and nearby marks (ZoneMarks.cs)
		var zw = viewer.ui.get("zmark_window") if viewer and viewer.ui else null
		if zw:
			zw.receive(String(d.text).substr(7))
		return
	if String(d.text).begins_with("#DLG|"):               # a story NPC talking to you (StoryDialog.cs): its window
		var sd = viewer.ui.get("story_dialog") if viewer and viewer.ui else null
		if sd:
			sd.receive(String(d.text).substr(5))
		return
	if String(d.text).begins_with("#JBOOK|") or String(d.text).begins_with("#JPAGE|"):   # the journal's book (JournalBook.cs)
		var jw = viewer.ui.get("journal") if viewer and viewer.ui else null
		if jw:
			jw.receive(String(d.text).substr(0, 6), String(d.text).substr(7))
		return
	if String(d.text).begins_with("#QLOG|"):              # a story quest's lore and rewards, for the journal
		Server.story_line(String(d.text).substr(6))
		return
	if String(d.text).begins_with("#SAY|"):               # an NPC speaking aloud (NpcSpeech.cs): a bubble over its head
		_speech(String(d.text).substr(5))
		return
	if String(d.text).begins_with("#AC|"):                # Action Combat's own lines (ActionCombat.cs): not chat
		var ac: Node = viewer.get("action_combat") if viewer else null
		if ac:
			ac.on_line(String(d.text).substr(4))
		return
	var acq: Node = viewer.get("action_combat") if viewer else null
	if acq and acq.has_method("quiet_sprint_line") and acq.quiet_sprint_line(String(d.text)):
		return                                          # (hold-Shift sprint's own on / off lines: ActionCombatMode)
	if t == 0x64:                                       # CT_SocialInterface: the social window's data, not chat
		_social(String(d.text))
		return
	var kind := String(CHAT_KINDS.get(t, "system"))
	var text := String(d.text)
	if bool(d.get("popup", false)) and viewer and viewer.ui and viewer.ui.npc_dialog:
		# an NPC talking to you (SayTo -> the popup window): its words in the NPC window, [keywords] as choices -
		# unless it offers none (a greeting, a "you're too far"): then they float over it (owner 2026-11-11: "Things that
		# don't need a dialogue box anymore ... use the floating text prompt"), and go to the chat
		var who := String(PlayerData.target.get("name", ""))
		var sv = by_oid.get(_target_oid())
		var page = preload("res://game/ui/parchment_page.gd").of(self)
		if NpcDialog.keywords_in(text).is_empty() and text.length() < 320 and sv != null and sv.view is Node3D \
				and not page.wants_words(_target_oid()):
			_speech("%d|%s|%s" % [_target_oid(), who, text.replace("\n", " ")])
			return
		viewer.ui.npc_dialog.say("srv%d" % _target_oid(), who, text)
		PlayerData.message.emit(text, "npc")
		return
	if kind == "broadcast":                                   # the zone and realm defense channels (RealmChatChannels)
		if text.begins_with("[Zone] "):
			kind = "zone"
		elif text.begins_with("[RvR] "):
			kind = "rvr"
	if kind == "say" and (text.contains(" yells, \"") or text.begins_with("You yell, \"")):
		kind = "yell"                                        # a yell: red, in the chat and over the head (2026-11-16)
	if kind == "say" or kind == "yell":
		_say_bubble(text)
	if t >= 0xC8 and t <= 0xCB:                                 # screen centre (zone names, warnings)
		if viewer and viewer.ui and viewer.ui.has_method("center_message"):
			viewer.ui.center_message(text, t == 0xC9 or t == 0xCB)      # (the Smaller pair: area descriptions)
		if t < 0xCA:
			return
		kind = "system"
	PlayerData.message.emit(text, kind)


## Anyone's words aloud float over their head too (owner 2026-11-13: "Floating text for everyone, bots included, when
## they speak"): "Name says, "...""; "You say, "..."" over you. The speaker is found by name among those near.
var _says_re: RegEx
func _say_bubble(text: String) -> void:
	if viewer == null:
		return
	if _says_re == null:
		_says_re = RegEx.create_from_string("^(.+?) (says|say|yells|yell|shouts|shout)(?: to [^,]+)?, \"(.*)\"\\.?$")
	var m := _says_re.search(text.strip_edges())
	if m == null:
		return
	var who := m.get_string(1)
	var words := m.get_string(3)
	var loud := m.get_string(2).begins_with("yell") or m.get_string(2).begins_with("shout")
	var v: Node3D = null
	var height := 1.8
	if who == "You":
		v = viewer.get("player") as Node3D
	else:
		var me: Vector3 = viewer.player.global_position if viewer.get("player") else Vector3.ZERO
		var best := INF
		for oid in by_oid:
			var st = by_oid[oid]
			if st == null or not (st.spawn is Dictionary) or String(st.spawn.get("name", "")) != who:
				continue
			var sv = st.view
			if sv != null and is_instance_valid(sv) and sv is Node3D:
				var d := (sv as Node3D).global_position.distance_squared_to(me)
				if d < best:
					best = d
					v = sv
		if v != null and v.get("height") != null:
			height = float(v.get("height"))
	if v != null:
		preload("res://game/ui/speech_bubbles.gd").show(v, words, height, YELL_COLOR if loud else Color(1.0, 0.97, 0.86))


const YELL_COLOR := Color(1.0, 0.42, 0.36)


## "<object id>|<name>|<text>": the words float over the NPC (ui/speech_bubbles.gd) and go into the chat.
func _speech(line: String) -> void:
	var f := line.split("|", true, 2)
	if f.size() < 3:
		return
	var st = by_oid.get(int(f[0]))
	var v = st.view if st != null else null
	if v != null and is_instance_valid(v) and v is Node3D:
		preload("res://game/ui/speech_bubbles.gd").show(v, f[2], float(v.get("height")) if v.get("height") != null else 1.8)
	PlayerData.message.emit("%s says, \"%s\"" % [f[1], f[2]], "say")


## The server's social-window lines (CT_SocialInterface - the old client filled its social window with them; they were
## printed raw: 'N,0,0,1 day,"The forces of Hibernia have captured Caer Benowyc!"'): /friend window's friends
## ("TF" clears, "F,place,name,level,class,"zone or last played"") and /news ("N,type,place,when,"text"") as lists in
## the information window; the guild roster's ("TE" / "E", the alliance "TA" / "A") go to the guild window.
var _social_title := ""
var _social_lines: Array = []
var _social_due := false


func _social(text: String) -> void:
	var f := _csv(text)
	if f.is_empty():
		return
	match String(f[0]):
		"TE", "E", "TA", "A":                            # the guild window's roster (/gc who window ...)
			if viewer and viewer.ui and viewer.ui.get("guild_window"):
				viewer.ui.guild_window.receive(f)
			return
		"TF":
			_social_title = "FRIENDS"
			_social_lines = []
		"F":
			if f.size() >= 6:
				_social_title = "FRIENDS"
				var cls := Server.class_name_of(int(f[4]))
				_social_lines.append("%s  (level %s %s)  %s" % [f[2], f[3], cls, f[5]])
		"N":
			if f.size() >= 5:
				if _social_title != "NEWS":
					_social_title = "NEWS"
					_social_lines = []
				_social_lines.append("%s - %s ago" % [f[4], f[3]])
		_:
			return
	if not _social_due:                                  # the lines come in a burst: shown once it has passed
		_social_due = true
		get_tree().create_timer(0.4).timeout.connect(func():
			_social_due = false
			if viewer and viewer.ui:
				viewer.ui.show_lines(_social_title, _social_lines if not _social_lines.is_empty() else ["(none)"])
			if _social_title == "NEWS":
				_social_title = "")


## Comma-separated fields, "quoted" ones whole.
static func _csv(text: String) -> Array:
	var out := []
	var cur := ""
	var quoted := false
	for ch in text:
		if ch == "\"":
			quoted = not quoted
		elif ch == "," and not quoted:
			out.append(cur)
			cur = ""
		else:
			cur += ch
	out.append(cur)
	return out


func _status(d: Dictionary) -> void:
	# (no pain cry here: hurts come with the server's CombatAnimation - blows, spells, DoT ticks - _combat_sounds. A
	# health update also comes from gear and buffs changing your Constitution - owner 2026-10-15: a cry on equipping)
	PlayerData.max_hp = maxi(1, int(d.max_health))
	PlayerData.hp = int(d.health)
	PlayerData.health = float(d.health_pct) / 100.0
	PlayerData.max_power = int(d.max_mana)
	PlayerData.power_pts = int(d.mana)
	PlayerData.power = float(d.mana_pct) / 100.0
	PlayerData.end_pts = int(d.endurance)
	PlayerData.endurance = float(d.endurance_pct) / 100.0
	Server.max_conc = int(d.get("max_conc", 0))
	Server.conc_left = int(d.get("conc", 0))
	# the server's word on sitting (0x02): /sit, /rest, /quit's countdown sit you there; a sit it refused stands you
	var sit := (int(d.get("sitting", 0)) & 0x02) != 0
	if viewer and viewer.player and viewer.player.sitting != sit and not viewer.player.dead 			and Time.get_ticks_msec() - int(viewer.sit_changed_at) > 1500:
		viewer.player.sit(sit)
	PlayerData.changed.emit()


func _view_of(oid: int) -> Node:
	if oid == Server.me_oid and viewer:
		return viewer.player
	var st: NpcState = by_oid.get(oid)
	return st.view if st else null


func _view_call(oid: int, method: String) -> void:
	var v := _view_of(oid)
	if v and v.has_method(method):
		v.call(method)


const SPELL_RESULT := 0x14                     # CombatAnimation's result for spell damage (SpellHandler.DamageTarget)


const BOW_PREPARE := 0x3E80                     # CombatAnimation's style for a bow drawn (PacketLib186.BowPrepare)
const BOW_SHOOT := 0x3E83                       # ... and loosed (BowShoot; the stance byte = the arrow's flight time)
const ONE_DUAL := 0x3E81                        # ... a dual wielder's left weapon blow (OneDualWeaponHit)
const BOTH_DUAL := 0x3E82                       # ... both weapons (BothDualWeaponHit)


func _combat(d: Dictionary) -> void:
	for k in ["attacker", "defender"]:
		if int(d.get(k, 0)) > 0 and int(d[k]) != Server.me_oid and not by_oid.has(int(d[k])):
			_note_unknown(int(d[k]), "combat", Vector3.INF)
			_request_object(int(d[k]))
	var a := _view_of(int(d.attacker))
	# the battle music: you struck or took a blow (not a bow being drawn - that is BOW_PREPARE, no blow yet)
	if (int(d.attacker) == Server.me_oid or int(d.defender) == Server.me_oid) and int(d.style) != BOW_PREPARE \
			and viewer and viewer.has_method("note_combat"):
		viewer.note_combat()
	# a bow drawn / loosed (AttackAction's ranged attack): the archer's bow clips, not a melee swing (owner 2026-10-15:
	# the bone archers swung a sword at range); the arrow's hit (a bow as the weapon) swings nothing either
	var bow_anim := int(d.style) == BOW_PREPARE or int(d.style) == BOW_SHOOT
	var ranged := int(d.weapon) > 0 and int(WeaponModels.info(int(d.weapon)).get("stance", 0)) in [5, 6, 8]
	if bow_anim:
		var shoot := int(d.style) == BOW_SHOOT
		if a is Npc:
			if shoot:
				(a as Npc).bow_release()
			else:
				(a as Npc).bow_draw()
		elif a is Player and int(d.attacker) == Server.me_oid:
			if shoot:
				(a as Player).bow_release(true)
			else:
				(a as Player).bow_draw()
		if not shoot:
			return                                     # (no target, nothing hit yet)
	# a dual wielder's blow (WeaponAction: OneDualWeaponHit - the left weapon -, BothDualWeaponHit): canims Att Left /
	# Att Dual (owner 2026-10-15: "all clips need to be proper ... so nothing is incorrect or using the wrong clip")
	var hand: String = {ONE_DUAL: "left", BOTH_DUAL: "dual"}.get(int(d.style), "")
	var styled := not bow_anim and hand == "" and int(d.style) > 0 and int(d.result) == 11      # a styled hit: its style animation (and chain swing)
	if styled and a is Node3D and a.get("hammer_out"):
		styled = false                                 # (a style of the hammer's, struck with the fist)
	var style_anim := _style_anim(int(d.style)) if styled else 0
	# spell damage - a damage over time's tick, a bolt landing - only hurts the target: the caster doesn't swing
	# (owner 2026-10-14: "when a damage over time spell does damage ... the caster swings his hand like a melee
	# attack even at range")
	var spell := (int(d.result) & 0x7F) == SPELL_RESULT
	# its weapons out while it fights (owner 2026-10-15: a gamebot bard used its styles with the drum still in its hand
	# - its position packets carry no target, so it never counted as fighting)
	var ast: NpcState = by_oid.get(int(d.attacker))
	if ast and int(d.defender) > 0 and int(d.defender) != int(d.attacker):
		ast.foe_oid = int(d.defender)                 # whom it fights: faced, and looked at (_track_foe)
	if ast and not spell:
		ast.combat_until = Time.get_ticks_msec() + 6000
		ast.fighting = true
		if a is Npc and not bow_anim and not ranged:
			(a as Npc).show_weapon_for(int(d.weapon))
	if spell or bow_anim or ranged:
		pass
	elif a is Npc and int(d.defender) == Server.me_oid and ActionCombatMode.swung_early(int(d.attacker)):
		pass                                       # action combat: this blow's swing was drawn with its wind-up
	elif a is Npc:
		if styled:
			(a as Npc).play_style(style_anim)
		else:
			(a as Npc).play_attack(hand)
	elif a is Player and int(d.attacker) == Server.me_oid:
		if not styled or (a as Player).play_style(style_anim) == "":
			(a as Player).swing((a as Player).weapon_stance(), hand)
		if not spell and int(d.result) >= 10 and viewer and viewer.get("action_combat"):
			viewer.action_combat.on_my_hit(styled)
	if styled and not spell and a is Node3D:
		# the style's coloured afterimages along the swing (styles.csv: StyleTrail - the offline game's own trail)
		var body: Node = (a as Npc).model if a is Npc else (a.get("_model") if a is Player else null)
		var trail: Variant = StyleTrail.of_row(int(d.style))
		# timed to the swing playing: styles.csv's Buildup / Duration are the client's own swing's (400 of 1000 ms);
		# ours plays its clip at its own length and speed, and the trail lagged behind it - "really delayed" (owner
		# 2026-10-17). The same share of the swing, stretched to the clip that is actually playing
		var ap: AnimationPlayer = (a as Npc).anim if a is Npc else (a.get("_anim") as AnimationPlayer)
		if trail is Dictionary and ap and ap.current_animation != "":
			var secs := ap.current_animation_length / maxf(absf(ap.get_playing_speed()), 0.01)
			var full := maxf(float(trail.ms), 1.0)
			if secs > 0.05:
				trail["buildup"] = float(trail.buildup) * secs * 1000.0 / full
				trail["ms"] = secs * 1000.0
		StyleTrail.play((a as Node3D).get_parent(), StyleTrail.held(body), trail)
	var v := _view_of(int(d.defender))
	var result := int(d.result)
	var kind: String = {1: "parry", 2: "block", 3: "evade"}.get(result, "")
	_combat_sounds(a, v, d, styled)
	if v is Npc:
		if kind != "":
			(v as Npc).play_defend(kind)
		elif result >= 10:
			(v as Npc).flinch()
	elif v is Player:
		if kind != "":
			(v as Player).defend(kind)
		elif result >= 10:
			(v as Player).flinch()
	var st: NpcState = by_oid.get(int(d.defender))
	if st and int(d.health) <= 100:
		_set_health(st, int(d.health))
	if target and is_instance_valid(target) and target.state == st:
		PlayerData.target["health"] = st.health
		PlayerData.target_changed.emit()


## The blow's sounds, the client's sheets as offline combat plays them (owner 2026-10-13: "no damage taken for
## players or monsters, no weapon attack sounds, no death sounds, no monster sounds"): the attacker's swing - its
## weapon's sound set (cc_weapons 'use', 'style_use' for a style) or a monster's attack cry (cc_creatures) - then
## on the defender the weapon striking it (hit_light / hit_medium by the share of health it took, style_hit) and
## its pain cry, a parried / blocked clang, an evade. Deaths cry out where the death is seen (_set_health, _death).
const WEAPONLESS := 19                          # cc_weapons.csv: a creature's bare attacks (Combat.WEAPONLESS)


func _combat_sounds(a: Node, v: Node, d: Dictionary, styled: bool) -> void:
	var ws := int(WeaponModels.info(int(d.weapon)).get("sound_set", 0)) if int(d.weapon) > 0 else 0
	var a_snd := _sounds_of(a) if (int(d.result) & 0x7F) != SPELL_RESULT else null   # (a spell: its own sounds)
	# an arrow's hit (a bow as the weapon, not the BowShoot packet): the bow already sounded when it was loosed - the
	# hit is only the arrow striking (the bow set's hit sounds) (owner 2026-11-10: "sounds like a double shot")
	if a_snd and ws > 0 and int(d.style) != BOW_SHOOT \
			and int(WeaponModels.info(int(d.weapon)).get("stance", 0)) in [5, 6, 8]:
		a_snd = null
	if a_snd:
		if ws > 0:
			a_snd.weapon(ws, "style_use" if styled else "use")
		else:
			a_snd.event("attack")
	var v_snd := _sounds_of(v)
	if v_snd == null:
		return
	var result := int(d.result)
	if (result & 0x7F) == SPELL_RESULT:                    # spell damage (a bolt, a DoT's tick): the target's pain only
		var sst: NpcState = by_oid.get(int(d.defender))
		var was: float = sst.health if sst else (PlayerData.health if v is Player else 1.0)
		if int(d.health) > 0:
			_pain(v, "pain_medium" if was - float(int(d.health)) / 100.0 >= 0.1 else "pain_light")
		return
	match result:
		1, 2:                                            # parried / blocked: by the defender's weapon / shield
			var dws := int(WeaponModels.info(int(d.shield)).get("sound_set", 0)) if int(d.shield) > 0 else 0
			v_snd.weapon(dws if dws > 0 else WEAPONLESS, "parried" if result == 1 else "blocked")
		3:
			v_snd.event("evade")
		10, 11:
			var st: NpcState = by_oid.get(int(d.defender))
			var before: float = st.health if st else (PlayerData.health if v is Player else 1.0)
			var after := float(int(d.health)) / 100.0
			var heavy := before - after >= 0.1
			v_snd.weapon(ws if ws > 0 else WEAPONLESS, "style_hit" if result == 11 else ("hit_medium" if heavy else "hit_light"))
			if int(d.health) > 0:
				_pain(v, "pain_heavy" if result == 11 else ("pain_medium" if heavy else "pain_light"))


## A pain cry, at most one a PAIN_MS per character (a blow and the health update after it are one hurt).
const PAIN_MS := 700


func _pain(v: Node, key: String) -> void:
	var snd := _sounds_of(v)
	if snd == null or not is_instance_valid(v):
		return
	var now := Time.get_ticks_msec()
	if now - int(v.get_meta("pain_at", -100000)) < PAIN_MS:
		return
	v.set_meta("pain_at", now)
	snd.event(key)


# ---------------------------------------------------------------- spells (the client's effects: SpellFx)
# SpellCastAnimation / SpellEffectAnimation carry the spell's client effect (spells.csv): the caster's casting style
# and hand glows while it casts, then the cast effect, the bolt flying, the hit (or resist) on the target.

var _gathers := {}                           # caster object id -> [client effect, the hand-glow handles]
var _burst := {}                             # "caster:effect" -> when its last effect packet came (msec)
const BURST_MS := 400
const RESTORE_QUIET_MS := 3000               # after PlayerInit: your restored buffs' effects are not shown (_spell_effect)


func _sounds_of(v: Node) -> CharacterSounds:
	if v is Npc:
		return (v as Npc).sounds
	if v is Player:
		return v.get("sounds")
	return null


func _cast(d: Dictionary) -> void:
	var oid := int(d.caster)
	var v := _view_of(oid)
	var ce := int(d.spell)
	SpellFx.prefetch(ce)                                          # its effects load now, on a worker, not as it lands
	_late_cast.erase(oid)
	if v == null:
		if by_oid.has(oid) and int(d.get("time", 0)) > 0:
			_cast_late(oid, ce, int(d.time) / 10.0)
		return
	if int(d.get("time", 0)) == 0 and oid == Server.me_oid and Time.get_ticks_msec() - Server.channel_fired_at < 800:
		return                                         # (a channel let go: its gathering stays for the spell's release - ChannelCasting)
	_interrupt(oid, false)
	if int(d.get("time", 0)) == 0:
		# an instant (the server sends a harmful instant's cast at 0 s - SpellHandler): the old client showed no casting
		# motion and no gathering glow, only the spell on its target (owner 2026-10-15: the Sluaghbinder's instant
		# DoTs had a little cast animation and an effect under the character) - _spell_effect lands it plainly
		_instant[oid] = [ce, Time.get_ticks_msec()]
		return
	_cast_begin(oid, v, ce, int(d.get("time", 0)) / 10.0)          # cast time in tenths of a second


## A casting monster's cast: oid -> [start, end] (ticks ms) for its nameplate's cast bar (HealthPlates).
var cast_until := {}


func _cast_begin(oid: int, v: Node, ce: int, seconds: float) -> void:
	var anims: Array = SpellFx.effect(ce).get("anims", [])
	# a song: the instrument it is played on in hand for the cast, whatever weapon is drawn (owner 2026-11-16)
	var kind := ClassDb.song_instrument(ce)
	if kind > 0 and v and v.has_method("hold_instrument"):
		v.call("hold_instrument", WeaponModels.song_model(kind, v.call("equipped_models")))
	if v is Player:
		(v as Player).cast_start(anims, seconds)
	elif v is Npc:
		(v as Npc).cast_start(anims, seconds)
		var t := Time.get_ticks_msec()
		cast_until[oid] = [t, t + int(seconds * 1000.0)]
	_gathers[oid] = [ce, SpellFx.begin(ce, v as Node3D, _sounds_of(v)),
			Time.get_ticks_msec() + int(seconds * 1000.0) + GATHER_GRACE_MS]


## Casts the server ends without a word (owner 2026-10-15: a companion's hands glowed on forever once the monster it
## was casting at died, or once it broke off the cast to follow you - no spell effect, no interrupt): the hand glow
## and the casting pose go GATHER_GRACE_MS past the cast's time, or the moment the caster moves.
const GATHER_GRACE_MS := 1500


## A channelled spell let go that reached no one (a point-blank area spell with nothing near: no spell effect comes
## back - owner 2026-11-19, Disenchanting Emission "does nothing"): your release still plays - the end motion and the
## cast burst - instead of the gathering hanging on.
func _channel_released() -> void:
	if not Server.channel.is_empty() or Server.channel_last.is_empty() or String(Server.channel_last.how) == "fizzle":
		return
	var at := int(Server.channel_last.at)
	await get_tree().create_timer(0.6).timeout
	if int(Server.channel_last.get("at", -1)) != at or not Server.channel.is_empty():
		return
	var oid := Server.me_oid
	var g: Array = _gathers.get(oid, [])
	if g.is_empty():
		return
	_gathers.erase(oid)
	var v := _view_of(oid)
	if v is Player:
		(v as Player).cast_end(true)
	SpellFx.fire(int(g[0]), g[1], v as Node3D, _sounds_of(v))


func _sweep_gathers() -> void:
	var now := Time.get_ticks_msec()
	var done := []
	for oid in _gathers:
		var g: Array = _gathers[oid]
		var st: NpcState = by_oid.get(oid)
		var moving := st != null and float((_mover.get(st, {}) as Dictionary).get("speed", 0.0)) > 0.0
		if moving or now > int(g[2]):
			done.append(oid)
	for oid in done:
		var g: Array = _gathers[oid]
		_gathers.erase(oid)
		SpellFx.drop(g[1])
		var v := _view_of(oid)
		if v is Npc:
			(v as Npc).cast_end(false)


## A cast by a living whose view isn't built yet (owner 2026-10-15: a "/spawn necromancer" companion casts its Call
## Minor Zombie Servant the moment it appears, while its figure and gear still load on a worker - NpcManager._prepared,
## up to PREP_GIVE_UP_MS - and the cast showed no animation at all): it starts once the view is there, for the time
## left. A newer cast, the spell landing or an interrupt in between drops it.
var _late_cast := {}                        # caster oid -> msec its cast packet came


func _cast_late(oid: int, ce: int, seconds: float) -> void:
	var at := Time.get_ticks_msec()
	_late_cast[oid] = at
	var v := await _view_soon(oid, NpcManager.PREP_GIVE_UP_MS + 1500)
	if v == null or int(_late_cast.get(oid, -1)) != at:
		return
	_late_cast.erase(oid)
	var left := seconds - (Time.get_ticks_msec() - at) / 1000.0
	if left > 0.3:
		_cast_begin(oid, v, ce, left)


var _instant := {}                          # caster oid -> [client effect, msec]: a 0 s cast packet (an instant spell)
var _revived_at := -100000                  # when you last came back to life (Revive)
const REVIVE_QUIET_MS := 5000


## Resurrection illness: on a release or a resurrection the server makes you cast it on yourself (GamePlayer
## OnRevive: CastSpell 2435 / 8181, ClientEffect 3421 "Sickening Spores", no cast packet before it). The old client
## showed no casting motion for it (owner 2026-10-15: "resurrecting at a bindstone casts a cast animation of
## resurrection illness on yourself") - only its effect on you.
func _revive_sickness(d: Dictionary, now: int) -> bool:
	return int(d.caster) == Server.me_oid and int(d.target) == Server.me_oid and now - _revived_at < REVIVE_QUIET_MS


func _spell_effect(d: Dictionary) -> void:
	var caster := _view_of(int(d.caster)) as Node3D
	var target := _view_of(int(d.target)) as Node3D
	var ce := int(d.spell)
	_late_cast.erase(int(d.caster))                              # (landed before its caster was drawn: no cast now)
	var handles: Array = []
	var g: Array = _gathers.get(int(d.caster), [])
	var was_cast := not g.is_empty()
	if was_cast:
		handles = g[1]
		_gathers.erase(int(d.caster))
	var now := Time.get_ticks_msec()
	if not was_cast and int(d.caster) == Server.me_oid and int(d.target) == Server.me_oid \
			and now - Server.init_at < RESTORE_QUIET_MS:
		# logging in: PlayerInit restarts every saved buff of yours at once (EffectHelper.RestoreAllEffects - each a
		# new StartSpell and its effect animation); the old client shows none of them (owner 2026-10-14: a shaman's
		# concentration buffs all went off at once, "almost sounds like an actual explosion")
		SpellFx.drop(handles)
		return
	var toid := int(d.target)
	if was_cast and target == null and by_oid.has(toid):
		# a summon (owner 2026-10-14: pet summons' casting animation / sound timing - bonedancer, sluaghbinder ...): the
		# server sends the spell's effect on the pet the moment it enters the world, and in the old client the pet was
		# drawn that same moment - the caster's release (end clip, cast effect, cast sound), the pet and its summon
		# effect all together. Here the pet's files load on a worker first (NpcManager._prepared), so the caster holds
		# its casting pose until the pet is drawn, then everything goes off at once.
		target = await _view_soon(toid)
		if caster and not is_instance_valid(caster):
			caster = null
	var resisted := int(d.success) == 0
	var key := "%d:%d" % [int(d.caster), ce]
	var repeat := now - int(_burst.get(key, -100000)) < BURST_MS
	var inst: Array = _instant.get(int(d.caster), [])
	var instant := not was_cast and inst.size() == 2 and int(inst[0]) == ce and now - int(inst[1]) < 3000
	if instant:
		_instant.erase(int(d.caster))
	if was_cast:
		if caster is Player:
			(caster as Player).cast_end(true)
		elif caster is Npc:
			(caster as Npc).cast_end(true)
	elif caster and not repeat and not instant and not _revive_sickness(d, now) and ClassDb.effect_pulses(ce):
		# no cast before it, a song's pulse: the caster plays the spell's own cast motion and, for an instrument song,
		# its music (owner 2026-10-11: a minstrel's regeneration song had no animation or sound - the Lute set's only
		# sound is the instrument's, played when a cast starts). An instant spell or a proc (a style's PBAoE) shows no
		# casting motion at all (owner 2026-11-01)
		var anims: Array = SpellFx.effect(ce).get("anims", [])
		var clip := ""
		for c in [1, 0, 2]:
			if c < anims.size() and String(anims[c]) != "":
				clip = String(anims[c])
				break
		if clip != "" and caster.has_method("_one_shot") and not (caster is Player and (caster as Player).casting_spell):
			caster.call("_one_shot", clip)
		SpellFx.sound(_sounds_of(caster), int(SpellFx.effect(ce).get("sound_set", 0)), "gather")
	# one burst, one sound: the server sends a spell's effect once per target (a group buff on eight: eight packets
	# at once) - the old client's sound engine didn't stack the same sound eight times (owner 2026-10-11: druid buffs
	# "almost like explosions"); every target still shows its effect
	_burst[key] = now
	var quiet := int(d.get("no_sound", 0)) != 0                 # the server's "no sound" (a song's pulses)
	var cast_snd: CharacterSounds = null if repeat or quiet else _sounds_of(caster)
	var land := func():
		var t: Node3D = target
		if t == null and by_oid.has(toid):
			t = await _view_soon(toid)                     # just created (a summoned pet): its view is still loading
		if t and is_instance_valid(t):
			# the spell's landing sound from the target - or, from a target with no sound set of its own (a new pet's
			# model), from the caster: the sound is the spell's, not the model's
			var own: CharacterSounds = _sounds_of(t)
			var hit_snd: CharacterSounds = null if repeat or quiet else (own if own else cast_snd)
			# an enemy hit (you on a monster, a monster on you): remastered, it scorches the ground and throws sparks
			var cv: bool = caster != null and is_instance_valid(caster)
			var hostile: bool = cv and ((caster is Player and t is Npc and int((t as Npc).spawn.get("realm", 0)) == 0) \
					or (caster is Npc and int((caster as Npc).spawn.get("realm", 0)) == 0 and t is Player))
			var mine: bool = (cv and caster is Player) or t is Player   # (always shown: a kill's last hit too)
			SpellFx.land(ce, t, float(t.get("height")) if t is Npc else 1.8, hit_snd, resisted, hostile, mine)
	if instant and int(SpellFx.effect(ce).get("projectile", 0)) == 0:
		SpellFx.sound(cast_snd, int(SpellFx.effect(ce).get("sound_set", 0)), "cast")   # (its sound, then the target's)
		land.call()
	elif caster and is_instance_valid(caster):
		SpellFx.fire(ce, handles, caster, cast_snd, target, land)
	else:
		SpellFx.drop(handles)
		land.call()


## A living the server just created, once its view is built (its files load on a worker first - NpcManager._prepared):
## the summon effect lands on a necromancer's servant the moment it appears (owner 2026-10-14: "the zombie just
## appears"). Null after 3 s, or when it is gone.
func _view_soon(oid: int, wait_ms := 3000) -> Node3D:
	var until := Time.get_ticks_msec() + wait_ms
	while Time.get_ticks_msec() < until and by_oid.has(oid):
		await get_tree().process_frame
		var v := _view_of(oid)
		if v:
			return v as Node3D
	return null


func _interrupt(oid: int, fizzle := true) -> void:
	_late_cast.erase(oid)
	cast_until.erase(oid)
	if fizzle:                                        # (the server's InterruptAnimation: a drawn bow is lowered too)
		var bv := _view_of(oid)
		if bv is Npc:
			(bv as Npc).bow_cancel()
		elif bv is Player and oid == Server.me_oid and bool(bv.get("_bow_hold")):
			(bv as Player).bow_release(false)
	var g: Array = _gathers.get(oid, [])
	if g.is_empty():
		return
	_gathers.erase(oid)
	var v := _view_of(oid)
	if fizzle:
		SpellFx.fizzle(int(g[0]), g[1], _sounds_of(v))
		if v is Player:
			(v as Player).cast_end(false)
		elif v is Npc:
			(v as Npc).cast_end(false)
	else:
		SpellFx.drop(g[1])


func _emote(d: Dictionary) -> void:
	var v := _view_of(int(d.oid))
	if v and v.has_method("play_emote"):
		v.call("play_emote", int(d.emote))
	# the emote's own effect and sound, as the client's emotes.csv "Spell" column gives them: a level gained
	# (GamePlayer.OnLevelUp, eEmote.LvlUp 0x2A) the trifecta (owner 2026-10-15: none at 1 -> 2 on the server), /bind
	# (GamePlayer.Bind sends the realm's bind emote to everyone in view, you too) the bindstone rings and sound
	# (owner 2026-10-16) - the server only sends the emote id, the client draws the rest
	if int(d.emote) == HORSE_WHISTLE and v is Node3D:
		_whistle(v as Node3D)
	var fx := int(EMOTE_FX.get(int(d.emote), 0))
	var mine_level := int(d.emote) == 42 and int(d.oid) == Server.me_oid
	if fx and v is Node3D:
		var snd = v.get("sounds")
		SpellFx.emote(fx, v, null if mine_level else snd as CharacterSounds)
	if mine_level:
		SpellFx.level_fanfare(self, String(PlayerData.character.get("realm", "hib")))
	elif int(d.emote) == 42 and v is Node3D:
		# a bot or your companion gaining a level (GameBot.LevelFlourish): its fanfare from where it stands
		var st: NpcState = by_oid.get(int(d.oid))
		var r := int(st.spawn.get("realm", 0)) if st and st.spawn is Dictionary else 0
		SpellFx.level_fanfare_at(v as Node3D, ["hib", "alb", "mid", "hib"][clampi(r, 0, 3)])



## Summoning a horse (eEmote.Horse_whistle, 0x43 - GamePlayer.UseSlot's five-second whistle, a bot's AutonomousBotMounts):
## a hand raised to the lips and a two-note whistle (owner 2026-11-16: "There should be a whistle sound and animation that
## can be tied with the summon mount ability"). The 1.65 data has neither for it: the beckon gesture, and a whistle made
## for it (content/sounds/files/horse_whistle.wav, pipeline/make_whistle.py).
const HORSE_WHISTLE := 0x43
const WHISTLE_CLIP_EMOTE := 1                   # (Beckon: "come here")
const WHISTLE_SOUND := "res://content/sounds/files/horse_whistle.wav"
static var _whistle_stream: AudioStream = null


func _whistle(v: Node3D) -> void:
	if v.has_method("play_emote"):
		v.call("play_emote", WHISTLE_CLIP_EMOTE)
	if _whistle_stream == null and FileAccess.file_exists(WHISTLE_SOUND):
		_whistle_stream = AudioStreamWAV.load_from_file(ProjectSettings.globalize_path(WHISTLE_SOUND))
	if _whistle_stream == null:
		return
	var a := AudioStreamPlayer3D.new()
	a.stream = _whistle_stream
	a.bus = "Effects" if AudioServer.get_bus_index("Effects") >= 0 else "Master"
	a.unit_size = 12.0
	a.max_distance = 60.0
	a.position = Vector3(0, 1.6, 0)
	v.add_child(a)
	a.play()
	a.finished.connect(a.queue_free)


## emotes.csv (gamedata.mpk): emote id -> its client effect (Spell column), every row that has one
const EMOTE_FX := {18: 8001, 20: 8000, 21: 8300, 42: 8007, 43: 8005, 44: 8006, 45: 4054, 72: 8008, 73: 8010,
		74: 8006, 75: 8009}


## The server asks whether one living can see another (its LoS checks for spells, archery, aggro): a ray between their
## heads against the zone's walls, floors and buildings, as the client answered from its own world.
## The server's line-of-sight question (its spells and attacks wait for the client's answer). One chest-to-chest ray
## said "not in view" through a tree-house platform, a branch or a floor edge between two chests (owner 2026-10-15,
## Grove of Domnann: "you can't see your target from here" on an instant DoT, "not in view" on a monster hitting you
## in melee). Within melee reach it is always seen; further, seen when any of three heights (knees, chest, head) is
## clear, each ray starting a little outside both bodies.
const LOS_NEAR_M := 6.0
const LOS_HEIGHTS := [0.6, 1.5, 2.2]


func _los(source: int, target_oid: int) -> void:
	var a := _view_pos(source)
	var b := _view_pos(target_oid)
	Server.client.call("LosReply", source, target_oid, a == Vector3.INF or b == Vector3.INF or sees(a, b))


func sees(a: Vector3, b: Vector3) -> bool:
	if Vector2(a.x - b.x, a.z - b.z).length() <= LOS_NEAR_M:
		return true
	var dir := Vector3(b.x - a.x, 0, b.z - a.z).normalized() * 0.4
	var space := get_world_3d().direct_space_state
	for h in LOS_HEIGHTS:
		var q := PhysicsRayQueryParameters3D.create(a + dir + Vector3(0, h, 0), b - dir + Vector3(0, h, 0),
				ZoneLoader.LAYER_WALL | ZoneLoader.LAYER_FLOOR)
		q.hit_back_faces = false
		if space.intersect_ray(q).is_empty():
			return true
	return false


## Your target in view, for the position packets' action flags (the server's melee needs it: AttackComponent's
## "IsObjectInFront && TargetInView", set from every position update - ProcessActionFlags).
func target_in_view(from: Vector3) -> bool:
	if target_door != 0:
		# a keep door (claude 2026-12-13, frontier bugs): it is not an Npc, so this said "not in view" and the server
		# refused melee and siege aim at any door more than a step away
		var info: Dictionary = doors.get(int(door_oids.get(target_door, -1)), {})
		if not info.has("pos"):
			return false
		var dp: Vector3 = info.pos
		var toward := Vector3(from.x - dp.x, 0, from.z - dp.z)
		if toward.length() > 0.01:
			dp += toward.normalized() * 1.2                  # (a step on this side of the leaf: the ray must not hit the door itself)
		return sees(from, dp + Vector3(0, 1.0, 0))
	if target == null or not is_instance_valid(target):
		return false
	return sees(from, target.global_position)


func _view_pos(oid: int) -> Vector3:
	if oid == Server.me_oid and viewer and viewer.player:
		return viewer.player.global_position
	var st: NpcState = by_oid.get(oid)
	return st.pos if st else Vector3.INF


# ---------------------------------------------------------------- objects on the ground (ObjectCreate)

## A world object the server shows: monster drops, items people dropped, the server's own placed objects. Doors are
## the zone's own (drawn with the land); everything else gets its item model where the server says.
## A ground object's model loads on the worker first, like a view's files (the health check 2026-11-14: "object
## model 1596 78 ms" - the first of each model parsed its file in the frame its packet came): the object appears a
## quarter of a second later, the first time only.
var _obj_wait := {}                          # oid -> [its create packet, the model's file, since (ms)]


func _add_object(d: Dictionary) -> void:
	var t_obj := Time.get_ticks_usec()
	var model := int(d.model) & 0x7FFF
	if int(d.door) < 0 and not Housing.has_object(model) and not CampObjects.is_custom(model) and not GraveObjects.is_custom(model) \
			and not PROP_TREES.has(model):
		var wp := WeaponModels.path_of(model)
		if wp != "" and not WeaponModels._scenes.has(wp):
			_remove(int(d.oid))
			_obj_wait[int(d.oid)] = [d, wp, Time.get_ticks_msec()]
			if not _prep_jobs.has("weapon:" + wp):
				_prep_next["weapon:" + wp] = ["weapon", wp]
			return
	_add_object_inner(d)
	Perf.note("object model %d" % model, t_obj)


func _objects_ready() -> void:
	if _obj_wait.is_empty():
		return
	var now := Time.get_ticks_msec()
	for oid in _obj_wait.keys():
		var w: Array = _obj_wait[oid]
		if WeaponModels._scenes.has(String(w[1])) or now - int(w[2]) > PREP_GIVE_UP_MS:
			_obj_wait.erase(oid)
			_add_object_inner(w[0])


func _add_object_inner(d: Dictionary) -> void:
	var oid := int(d.oid)
	_remove(oid)
	if int(d.door) >= 0:
		# a door (GameDoor / GameKeepDoor / GameRelicDoor): the zone draws it - this is the server's object for it, the
		# one to target (keep doors are attacked) and whose health the server's updates carry
		doors[int(d.door)] = {"oid": oid, "name": String(d.name), "health": 100, "realm": (int(d.flags) >> 4) & 3,
				"pos": scene_pos(float(d.x), float(d.y), float(d.z))}
		door_oids[oid] = int(d.door)
		_bind_door(int(d.door))
		return
	var model := int(d.model) & 0x7FFF
	var p := scene_pos(float(d.x), float(d.y), float(d.z))
	if not (model in RELIC_MODELS) and not (model in USE_MODELS) and not CampObjects.is_custom(model) and not GraveObjects.is_custom(model) \
			and _baked_prop_near(p):
		return                                                     # the zone already has it (baked, with its fixes)
		# (never a relic: it lies on its pad - a baked world object right under it)
	var m: Node3D = Housing.make_object(model) if Housing.has_object(model) else null   # lot markers (housing)
	if m == null and PROP_TREES.has(model):
		m = TreeSwapP.single(String(PROP_TREES[model][0]), oid, float(PROP_TREES[model][1]))   # a scene's thorn tree
	if m == null and GraveObjects.is_custom(model):
		m = GraveObjects.make(model)                               # a monument, tomb, mausoleum, the wall (grave_objects.gd)
	if m == null and CampObjects.is_custom(model):
		m = CampObjects.make(model)                               # a campfire, a pot, a soulbind stone
	if m == null:
		m = WeaponModels.make_world(model)
	if m == null:
		m = WeaponModels.make_world(BAG_MODEL)                     # loot without a world model: the brown bag
	if m == null:
		return
	var holder := Node3D.new()
	add_child(holder)
	holder.add_child(m)
	var yaw := float(Server.yaw_of(int(d.heading)))
	var g := ground_at(p)
	holder.position = p
	holder.rotation.y = yaw
	# ON THE GROUND (owner 2026-12-18: the scripts' props "quit floating"; the fit survey: half of them hung 10 cm or
	# more over the ground - the server's own ground sits a little above ours, and a piece set by the ground under its
	# middle floats downhill). Within a metre of our ground - not on a floor, a roof, a cart - it is fitted to the ground
	# under its whole base (GroundFit: laid along it, tilted along a slope or kept upright, by its kind); else where the
	# server says.
	var on_land := g > -INF and p.y - g < 1.0 and p.y - g > -4.0 and absf(_grid_at(p) - g) < 0.05
	if not on_land and g > -INF and p.y - g >= 1.0 and absf(_grid_at(p) - g) < 0.05:
		# higher than that: on something - a floor, a rock, a roof - if there is anything under it here; nothing (the
		# server's own ground found a crown or a ledge ours hasn't got): on the ground after all
		var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 0.6, 0), p - Vector3(0, 1.5, 0),
				ZoneLoader.LAYER_FLOOR | ZoneLoader.LAYER_SCENERY | ZoneLoader.LAYER_WALL)
		var hit := holder.get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty():
			on_land = true
		else:
			holder.position.y = float(hit.position.y)
	if on_land and not GraveObjects.is_custom(model) and not (model in GraveObjects.STOCK_STONES) and not (model in RELIC_MODELS):
		var box := GroundFitS.box_of(m)
		if box.size != Vector3.ZERO:
			holder.transform = GroundFitS.fit(box, p, yaw, GroundFitS.kind_of(model, box),
					func(x: float, z: float) -> float: return _grid_at(Vector3(x, 0.0, z)))
		else:
			holder.position.y = g
	elif g > -INF and p.y < g and g - p.y < 4.0:
		holder.position.y = g
	var body := StaticBody3D.new()
	body.collision_layer = OBJECT_PICK
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.45
	shape.shape = sphere
	shape.position.y = 0.2
	body.add_child(shape)
	holder.add_child(body)
	body.set_meta("server_object", oid)
	if GraveObjects.is_custom(model) or model in GraveObjects.STOCK_STONES:
		GraveObjects.placed(self, holder, m, model)          # (the plaza laid on the ground; collision, a whole-shape pick)
		if m.has_meta("pick_box"):
			var pb: Array = m.get_meta("pick_box")
			var pick_shape := BoxShape3D.new()
			pick_shape.size = pb[0]
			shape.shape = pick_shape
			shape.position = pb[1]
	holder.set_meta("name", String(d.name))
	holder.set_meta("model", model)
	objects[oid] = holder
	if _beams.has(oid):
		_add_beam(holder, int(_beams[oid]))


## The loot beams (owner 2026-11-18, the loot proposal): a good drop on the ground shows a light column in its tier's
## colour - Superior blue, Legendary gold - so it is noticed with auto loot off.
const FX_ICONS := {"size": [-10, 8090], "shape": [-11, 8093], "stealth": [-12, 8095], "jump": [-13, 8071], "glow": [-14, 8075],
		"deathshadow": [-20, 4159]}                 # (the Hardcore world's Death's Shadow: Hardcore.ShowShadow)
const BEAM_COLOURS := {3: Color(0.35, 0.6, 1.0, 0.55), 4: Color(1.0, 0.75, 0.25, 0.65), 5: Color(1.0, 0.84, 0.45, 0.8)}
# 5: an event's reward chest (TreasureChests.PlaceReward; owner 2026-12-07, Bugs & Fixes: "have it also have a large
# light pillar so it's easier to see. Sometimes it spawns in an area you don't expect") - a tall, wide gold column with
# a warm light at its foot, kept for the chest while it stands even if you walk out of sight of it and back
var _beams := {}                              # object id -> its tier (the line may come before or after the object)
## The build-tool doors still shut for you ({zone, x, y, r (zone metres), words}): a story not yet taken - Ryan's grain
## store until Short Measures (owner 2026-12-08). ZoneViewer.use_door asks before one opens.
static var build_locks: Array = []


## An event's horn (owner 2026-12-08: "upgradekeeportower ... can be played for new stages", the max one "at the
## successful completion of an event you're participating in", in your realm's version): the old client's keep-upgrade
## fanfares, copied into content/sounds/files, on the music bus like the level fanfare.
static func event_horn(parent: Node, won: bool, realm: String) -> void:
	if not realm in ["albion", "midgard", "hibernia"]:
		realm = "hibernia"
	var path := ProjectSettings.globalize_path("res://content/sounds/files/upgradekeeportower%s_%s.wav" % ["max" if won else "", realm])
	if parent == null or not parent.is_inside_tree() or not FileAccess.file_exists(path):
		return
	var p := AudioStreamPlayer.new()
	p.stream = AudioStreamWAV.load_from_file(path)
	if p.stream == null:
		p.free()
		return
	p.bus = "Music" if AudioServer.get_bus_index("Music") >= 0 else "Master"
	parent.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


## Words for why a door won't open (a build-tool door inside a lock still shut), or "".
static func door_locked(zone_id: int, x: float, y: float) -> String:
	for l in build_locks:
		if int(l.zone) == zone_id and Vector2(x - float(l.x), y - float(l.y)).length() <= float(l.r):
			return String(l.words)
	return ""
static var _beam_shader: Shader


func _add_beam(holder: Node3D, tier: int) -> void:
	if holder == null or not is_instance_valid(holder) or holder.get_node_or_null("LootBeam"):
		return
	if _beam_shader == null:
		_beam_shader = Shader.new()
		_beam_shader.code = """shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 tint : source_color = vec4(1.0);
uniform float span = 6.0;
uniform float fade = 1.6;
varying float h;
void vertex() { h = clamp(VERTEX.y / span + 0.5, 0.0, 1.0); }
void fragment() {
	float pulse = 0.8 + 0.2 * sin(TIME * 2.5);
	ALBEDO = tint.rgb;
	ALPHA = tint.a * pow(1.0 - h, fade) * pulse;
}"""
	var mi := MeshInstance3D.new()
	mi.name = "LootBeam"
	var cyl := CylinderMesh.new()
	var tall := tier == 5
	cyl.top_radius = 0.6 if tall else 0.05
	cyl.bottom_radius = 1.2 if tall else 0.16
	cyl.height = 48.0 if tall else 6.0
	cyl.radial_segments = 16 if tall else 10
	cyl.rings = 1
	mi.mesh = cyl
	var mat := ShaderMaterial.new()
	mat.shader = _beam_shader
	mat.set_shader_parameter("tint", BEAM_COLOURS.get(tier, BEAM_COLOURS[3]))
	mat.set_shader_parameter("span", cyl.height)
	mat.set_shader_parameter("fade", 0.9 if tall else 1.6)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position.y = cyl.height * 0.5
	holder.add_child(mi)
	if tall:
		var glow := OmniLight3D.new()
		glow.name = "LootBeamLight"
		glow.light_color = Color(1.0, 0.8, 0.45)
		glow.light_energy = 3.0
		glow.omni_range = 9.0
		glow.shadow_enabled = false
		glow.position.y = 0.8
		holder.add_child(glow)


var houses := {}                             # house number -> its node (housing regions: HouseCreate)


## Crossing into the next zone of the region moves the scene's origin (ZoneViewer._cross): the ground objects and the
## houses move with it like the NPCs (they are placed once, from the server's region spots).
const PhenomenaScript := preload("res://game/phenomena.gd")
var phenomena: Node3D = null                 # the realms' wonders drawn (phenomena.gd)


func rebase(d: Vector3) -> void:
	super.rebase(d)
	if phenomena and is_instance_valid(phenomena):
		phenomena.call("rebase", d)
	for oid in objects:
		var h = objects[oid]
		if h is Node3D and is_instance_valid(h):
			(h as Node3D).position -= d
	for num in houses:
		var h = houses[num]
		if h is Node3D and is_instance_valid(h):
			(h as Node3D).position -= d
	if interior and is_instance_valid(interior):
		interior.position -= d


# ---------------------------------------------------------------- housing (owner 2026-11-02)
# Houses (HouseCreate 0xD1) with their looks and gardens (0xD2); the interior you are in (HouseEnter 0x08 / HouseExit
# 0x0A) with its furniture (HousingItem 0x09). Left click a house's door to go in, the door inside to go out; right
# click a house (or the door inside) for its menu - its shops (garden, furniture, deeds, hookpoint pieces), its looks
# (roof, walls, door, supports, porch, awning, carpets: HouseEdit), its information, its lockbox. Decorating: drag an
# item onto the floor or a wall inside (HousePlaceItem: the placement plane under it), onto a hookpoint (the house menu
# shows them), or onto your garden outside (the nearest free garden spot); right click a piece to turn or take it back.

const HouseMenu := preload("res://game/ui/house_menu.gd")
const GARDEN_REACH := 6.0                      # metres from the drop to a garden spot
const HOOK_REACH := 4.0                        # metres from the drop to a hookpoint
const ROTATE_STEP := 45                        # a furniture turn (the server's rotation units: degrees)
const LAYER_FLOOR_MASK := 2                    # the ground / floors (ZoneLoader.LAYER_FLOOR)

var interior: Node3D = null                   # the house you are in (HouseEnter), its furniture under it
var inside_house := 0                         # its number (0: outside)
var furniture := {}                           # index -> {node, d}
var gardens := {}                             # house number -> {index -> node}
var _hook_markers: Node3D = null


## A house on its lot: model 0 takes it down (SendRemoveHouse, a lot given up / repossessed). The same model again only
## changes its looks (a roof bought); a new one (a deed: an upgrade) rebuilds it. The lot marker is a separate ground
## object (GameLotMarker) the server removes itself when the house goes up.
func _house(d: Dictionary) -> void:
	var num := int(d.number)
	var model := int(d.model)
	var old: Node3D = houses.get(num)
	if old and is_instance_valid(old) and model > 0 and int(old.get_meta("model", 0)) == model:
		Housing.apply_look(old, d)
		old.set_meta("look", d)
		old.set_meta("name", String(d.get("name", "")))
		return
	if old and is_instance_valid(old):
		old.queue_free()
	houses.erase(num)
	gardens.erase(num)
	if model <= 0:
		return
	var m := Housing.make_house(model, d)
	if m == null:
		push_warning("house %d: no model %d" % [num, model])
		return
	m.position = scene_pos(float(d.x), float(d.y), float(d.z))
	m.rotation.y = Housing.house_yaw(int(d.heading))
	m.name = "House_%d" % num
	m.set_meta("name", String(d.get("name", "")))
	m.set_meta("model", model)
	m.set_meta("house_number", num)
	m.set_meta("look", d)
	add_child(m)
	houses[num] = m


## Someone is in the house (the client lit its windows): nothing to draw yet.
func _house_occupied(_d: Dictionary) -> void:
	pass


## A house's garden pieces (HouseChangeGarden): each stands on its garden spot (the house NIF's GPointN: Position),
## turned by its Rotation (0-255 = a full turn). A full list replaces them all.
func _garden(d: Dictionary) -> void:
	var num := int(d.number)
	var house: Node3D = houses.get(num)
	if house == null or not is_instance_valid(house):
		return
	var g: Dictionary = gardens.get(num, {})
	if bool(d.full):
		for k in g:
			if is_instance_valid(g[k]):
				(g[k] as Node3D).queue_free()
		g = {}
	var pts := Housing.garden_points(int(house.get_meta("model", 0)))
	for it in d.get("items", []):
		var idx := int(it.index)
		if g.has(idx) and is_instance_valid(g[idx]):
			(g[idx] as Node3D).queue_free()
		g.erase(idx)
		if int(it.model) <= 0 or not pts.has(int(it.position)):
			continue
		var n := Housing.make_object(int(it.model))
		if n == null:
			n = WeaponModels.make_world(int(it.model))
		if n == null:
			continue
		n.position = pts[int(it.position)]
		n.rotation.y = float(int(it.rotation)) * TAU / 256.0
		n.set_meta("garden_position", int(it.position))
		_pick_sphere(n, 0.8).set_meta("house_part", "garden")
		house.add_child(n)
		g[idx] = n
	gardens[num] = g


## You are inside (HouseEnter): the interior, unturned, at the house's spot 25000 units up (the server moves you to
## its entry next, a jump in the same region).
func _house_enter(d: Dictionary) -> void:
	_drop_interior()
	var model := int(d.model)
	var n := Housing.make_interior(model, d)
	if n == null:
		PlayerData.message.emit("This house's inside isn't built yet (content/housing: interior %d)." % model, "error")
		return
	n.position = scene_pos(float(d.x), float(d.y), float(Housing.INTERIOR_Z))
	n.name = "Interior_%d" % int(d.number)
	n.set_meta("house_number", int(d.number))
	n.set_meta("model", model)
	n.set_meta("look", d)
	add_child(n)
	interior = n
	inside_house = int(d.number)


func _house_exit(_d: Dictionary) -> void:
	_drop_interior()


func _drop_interior() -> void:
	if interior and is_instance_valid(interior):
		interior.queue_free()
	interior = null
	inside_house = 0
	furniture.clear()
	_hook_markers = null


## The furniture inside (HousingItem): floor pieces (method 3) stand on their floor plane (Position) at X / Y (DAoC
## units from the house's spot: east / south), turned by Rotation (the server's: your heading / 10); wall pieces
## (method 2) hang on their wall plane (Position) X units along it and Y up (Housing.wall_frame), facing out of it.
## Model 0: taken away.
func _furniture(d: Dictionary) -> void:
	if interior == null or not is_instance_valid(interior) or int(d.number) != inside_house:
		return
	if bool(d.full):
		for k in furniture:
			if is_instance_valid(furniture[k].node):
				(furniture[k].node as Node3D).queue_free()
		furniture.clear()
	for it in d.get("items", []):
		var idx := int(it.index)
		if furniture.has(idx) and is_instance_valid(furniture[idx].node):
			(furniture[idx].node as Node3D).queue_free()
		furniture.erase(idx)
		if int(it.model) <= 0:
			continue
		var n := Housing.make_object(int(it.model))
		if n == null:
			n = WeaponModels.make_world(int(it.model))
		if n == null:
			continue
		var planes: Dictionary = interior.get_meta("planes", {})
		var method := int(it.method)
		if method == 2:
			var fr := Housing.wall_frame(planes.get("wallp%d" % int(it.position), PackedVector3Array()))
			if fr.is_empty():
				n.position = Vector3(float(it.x) * 0.025, 1.5, float(it.y) * 0.025)
			else:
				n.position = (fr.origin as Vector3) + (fr.u as Vector3) * float(it.x) * 0.025 + Vector3.UP * float(it.y) * 0.025
				var nn: Vector3 = fr.normal
				n.rotation.y = atan2(nn.x, nn.z)
		else:
			var x := float(it.x) * 0.025
			var z := float(it.y) * 0.025
			var y := Housing.plane_height(planes.get("floorp%d" % int(it.position), PackedVector3Array()), x, z)
			if is_nan(y):
				y = _interior_floor(x, z)
			n.position = Vector3(x, y, z)
			n.rotation.y = Server.yaw_of(int(it.rotation) * 10)
		n.scale = Vector3.ONE * clampf(float(it.size) / 100.0, 0.1, 2.55)
		if int(it.color) > 0 and not bool(it.emblem):
			WeaponModels.dye(n, int(it.color))
		var body := _pick_sphere(n, 0.6)
		body.set_meta("house_part", "item")
		body.set_meta("index", idx)
		body.set_meta("method", method)
		interior.add_child(n)
		furniture[idx] = {"node": n, "d": it}


## The highest floor plane under (x, z) in the interior (a piece whose own plane isn't known).
func _interior_floor(x: float, z: float) -> float:
	var best := NAN
	var planes: Dictionary = interior.get_meta("planes", {})
	for k in planes:
		if String(k).begins_with("floorp"):
			var y := Housing.plane_height(planes[k], x, z)
			if not is_nan(y) and (is_nan(best) or y > best):
				best = y
	return 0.0 if is_nan(best) else best


func _pick_sphere(n: Node3D, r: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = OBJECT_PICK
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = r
	shape.shape = sphere
	shape.position.y = r
	body.add_child(shape)
	n.add_child(body)
	return body


## The house part under the cursor: {number, part ("door" / "body" / "exit" / "item" / "garden"), body}, or {}.
func house_at(cam: Camera3D, screen_pos: Vector2) -> Dictionary:
	var from := cam.project_ray_origin(screen_pos)
	var q := PhysicsRayQueryParameters3D.create(from, from + cam.project_ray_normal(screen_pos) * 80.0, OBJECT_PICK)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or not hit.collider.has_meta("house_part"):
		return {}
	var n: Node = hit.collider
	while n and not n.has_meta("house_number"):
		n = n.get_parent()
	if n == null:
		return {}
	return {"number": int(n.get_meta("house_number")), "part": String(hit.collider.get_meta("house_part")),
			"body": hit.collider, "at": hit.position}


## A click on a house. Left: its door goes in, the door inside goes out. Right: its menu (a piece's, inside / in the
## garden). True when it was a house's.
func house_click(cam: Camera3D, screen_pos: Vector2, right: bool) -> bool:
	if Server.client == null:
		return false
	var h := house_at(cam, screen_pos)
	if h.is_empty():
		return false
	var num := int(h.number)
	match String(h.part):
		"door":
			if right:
				house_menu(num)
			else:
				Server.client.call("HouseEnterLeave", num, 1)
		"exit":
			if right:
				house_menu(num)
			else:
				Server.client.call("HouseEnterLeave", num, 0)
		"body":
			if right:
				house_menu(num)
			else:
				return false
		"item":
			if right:
				_item_menu(num, int(h.body.get_meta("index")), int(h.body.get_meta("method")))
		"garden":
			if right:
				var pos := int((h.body.get_parent() as Node).get_meta("garden_position", -1))
				HouseMenu.open(viewer.ui.root, "Garden", [
					["Take it back", func(): Server.client.call("HousePickup", num, pos, 1)],
					["Close", Callable()]])
	return true


## Action Combat's interact key (owner 2026-11-02: "the interact button needs to allow you to go in the house"): the
## house under the crosshair - its door or its walls go in, the door inside goes out - else the nearest door within a
## few metres in front of you (the one inside when you're in). True when it did.
func house_interact(cam: Camera3D, screen_pos: Vector2, from: Vector3) -> bool:
	if Server.client == null:
		return false
	var h := house_at(cam, screen_pos)
	if not h.is_empty() and from.distance_to(h.at) <= 8.0:
		match String(h.part):
			"door", "body":
				Server.client.call("HouseEnterLeave", int(h.number), 1)
				return true
			"exit":
				Server.client.call("HouseEnterLeave", int(h.number), 0)
				return true
	var best := -1
	var leave := false
	var best_d := 6.0
	var cands := []
	if interior and is_instance_valid(interior):
		cands.append([interior, int(interior.get_meta("house_number", -1))])
	else:
		for num in houses:
			var hn: Node3D = houses[num]
			if hn and is_instance_valid(hn) and hn.global_position.distance_to(from) < 40.0:
				cands.append([hn, int(num)])
	for c in cands:
		var at = _door_at(c[0])
		if at == null:
			continue
		var d := Vector2((at as Vector3).x - from.x, (at as Vector3).z - from.z).length()
		if d < best_d and absf((at as Vector3).y - from.y) < 4.0:
			best_d = d
			best = int(c[1])
			leave = c[0] == interior
	if best < 0:
		return false
	Server.client.call("HouseEnterLeave", best, 0 if leave else 1)
	return true


## The middle of a house's (or an interior's) door click shape, in world space; null without one.
func _door_at(house: Node3D):
	var body := house.find_child("HouseDoor", true, false) as StaticBody3D
	if body == null:
		return null
	if not body.has_meta("door_local"):
		var mid := Vector3.ZERO
		var cs := body.get_child(0) as CollisionShape3D if body.get_child_count() > 0 else null
		var faces: PackedVector3Array = (cs.shape as ConcavePolygonShape3D).get_faces() if cs and cs.shape is ConcavePolygonShape3D else PackedVector3Array()
		if faces.is_empty():
			return null
		for v in faces:
			mid += v
		body.set_meta("door_local", cs.transform * (mid / faces.size()))
	return body.global_transform * (body.get_meta("door_local") as Vector3)


## The house's menu: outside - go in, the garden shop, its looks, deeds, information, lockbox; inside - go out, the
## furniture shop, the interior's looks, the hookpoint shops, show the hookpoints, information, lockbox.
func house_menu(num: int) -> void:
	if viewer == null or viewer.ui == null:
		return
	var c = Server.client
	var house: Node3D = houses.get(num)
	var title := "House %d" % num
	if house and is_instance_valid(house) and String(house.get_meta("name", "")) != "":
		title = "%s's house" % String(house.get_meta("name"))
	var e := []
	if inside_house == num:
		e.append(["Leave the house", func(): c.call("HouseEnterLeave", num, 0)])
		e.append(["Furniture shop", func(): c.call("HouseMenu", num, 1)])
		e.append(["Interior: carpets, emblems", func(): c.call("HouseMenu", num, 8)])
		e.append(["Hookpoint: servants", func(): c.call("HouseMenu", num, 4)])
		e.append(["Hookpoint: vaults", func(): c.call("HouseMenu", num, 5)])
		e.append(["Hookpoint: crafting", func(): c.call("HouseMenu", num, 6)])
		e.append(["Hookpoint: bindstones", func(): c.call("HouseMenu", num, 7)])
		e.append(["Hide hookpoints" if _hook_markers else "Show hookpoints", func(): _toggle_hookpoints()])
	else:
		e.append(["Enter", func(): c.call("HouseEnterLeave", num, 1)])
		e.append(["Garden shop", func(): c.call("HouseMenu", num, 0)])
		e.append(["Exterior: roof, walls, door ...", func(): c.call("HouseMenu", num, 3)])
	e.append(["Deeds", func(): c.call("HouseMenu", num, 2)])
	e.append(["House information", func(): c.call("HouseMenu", num, 9)])
	e.append(["Lockbox: add 10 gold", func(): c.call("HousePayIn", num, 246, 10)])
	e.append(["Lockbox: add 100 gold", func(): c.call("HousePayIn", num, 246, 100)])
	e.append(["Close", Callable()])
	HouseMenu.open(viewer.ui.root, title, e)


func _item_menu(num: int, index: int, method: int) -> void:
	var c = Server.client
	var nm := "Furniture"
	if furniture.has(index):
		nm = String(Housing.info().get("objects", {}).get(str(int(furniture[index].d.model)), {}).get("name", nm))
	var e := []
	if method == 3:
		e.append(["Turn left", func(): c.call("HouseRotate", num, index, -ROTATE_STEP)])
		e.append(["Turn right", func(): c.call("HouseRotate", num, index, ROTATE_STEP)])
	e.append(["Take it back", func(): c.call("HousePickup", num, index, method)])
	e.append(["Close", Callable()])
	HouseMenu.open(viewer.ui.root, nm, e)


## The interior's hookpoints shown (glowing markers): drop a hookpoint piece (a servant, vault, crafting table,
## bindstone - from the hookpoint shops) onto one.
func _toggle_hookpoints() -> void:
	if _hook_markers and is_instance_valid(_hook_markers):
		_hook_markers.queue_free()
		_hook_markers = null
		return
	if interior == null:
		return
	_hook_markers = Node3D.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.4, 0.9, 1.0, 0.7)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	var hp := Housing.hookpoints(int(interior.get_meta("model", 0)))
	for id in hp:
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.25
		sm.height = 0.5
		sm.material = mat
		mi.mesh = sm
		mi.position = hp[id][0]
		var lb := Label3D.new()
		lb.text = "hookpoint %d" % int(id)
		lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lb.fixed_size = true
		lb.pixel_size = 0.0012
		lb.no_depth_test = true
		lb.position = Vector3(0, 0.45, 0)
		mi.add_child(lb)
		_hook_markers.add_child(mi)
	interior.add_child(_hook_markers)
	if hp.is_empty():
		PlayerData.message.emit("This house has no hookpoints.", "system")


## An inventory item let go over the world, in housing: inside - onto a floor / wall plane (furniture), near a
## hookpoint (a hookpoint piece); outside - onto a house (deeds: an upgrade, a porch, a consignment merchant, guild
## pieces) or into its garden (a garden piece: the nearest free garden spot). True when housing took it.
func housing_drop(slot: int, cam: Camera3D, screen_pos: Vector2) -> bool:
	if Server.client == null:
		return false
	var it: Dictionary = PlayerData.item_at(slot)
	var ot := int(it.get("object_type", 0))
	var from := cam.project_ray_origin(screen_pos)
	var dir := cam.project_ray_normal(screen_pos)
	var space := get_world_3d().direct_space_state
	if inside_house > 0 and interior and is_instance_valid(interior):
		var origin := interior.global_position
		if ot in [53, 54, 55, 68]:                     # a hookpoint piece: the nearest hookpoint to where it fell
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + dir * 60.0, LAYER_FLOOR_MASK | Housing.PLACE_PICK))
			var at: Vector3 = hit.position if not hit.is_empty() else player.global_position
			var best := -1
			var bd := HOOK_REACH
			var hp := Housing.hookpoints(int(interior.get_meta("model", 0)))
			for id in hp:
				var dd := (origin + (hp[id][0] as Vector3)).distance_to(at)
				if dd < bd:
					bd = dd
					best = int(id)
			if best < 0:
				PlayerData.message.emit("Drop it onto a hookpoint (the house menu shows them).", "system")
			else:
				Server.client.call("HousePlaceItem", slot, inside_house, best, 5, 0, 0, 0)
			return true
		var hit2 := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + dir * 60.0, Housing.PLACE_PICK))
		if hit2.is_empty():
			# (deeds and the like inside: the server decides by the item)
			Server.client.call("HousePlaceItem", slot, inside_house, 0, 3, 0, 0, 0)
			return true
		var plane := String(hit2.collider.get_meta("plane", ""))
		var local: Vector3 = (hit2.position as Vector3) - origin
		if plane.begins_with("wallp"):
			var fr := Housing.wall_frame((interior.get_meta("planes", {}) as Dictionary).get(plane, PackedVector3Array()))
			var u := 0.0
			var v := 0.0
			if not fr.is_empty():
				u = (local - (fr.origin as Vector3)).dot(fr.u as Vector3)
				v = local.y - (fr.origin as Vector3).y
			Server.client.call("HousePlaceItem", slot, inside_house, int(plane.substr(5)), 2, 0, int(round(u / 0.025)), int(round(v / 0.025)))
		else:
			Server.client.call("HousePlaceItem", slot, inside_house, int(plane.substr(6)), 3, 0,
					int(round(local.x / 0.025)), int(round(local.z / 0.025)))
		return true
	# outside: a house under the cursor, or the one whose garden it fell into
	var h := house_at(cam, screen_pos)
	var ground := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + dir * 80.0, LAYER_FLOOR_MASK))
	var num := int(h.get("number", 0))
	var at2: Vector3 = ground.position if not ground.is_empty() else (h.get("at", Vector3.INF) as Vector3)
	if at2 == Vector3.INF and player:
		at2 = player.global_position                  # (nothing under the cursor: by you)
	if num == 0 and at2 != Vector3.INF:
		var bd2 := 30.0
		for k in houses:
			var hn: Node3D = houses[k]
			if is_instance_valid(hn) and hn.global_position.distance_to(at2) < bd2:
				bd2 = hn.global_position.distance_to(at2)
				num = int(k)
	if num == 0:
		return false
	if ot == 49:                                      # a garden piece: the nearest free garden spot
		var house: Node3D = houses[num]
		var taken := {}
		for k in gardens.get(num, {}):
			var gn = gardens[num][k]
			if is_instance_valid(gn):
				taken[int((gn as Node3D).get_meta("garden_position", -1))] = true
		var best2 := -1
		var bd3 := GARDEN_REACH
		var pts := Housing.garden_points(int(house.get_meta("model", 0)))
		for p in pts:
			if taken.has(p):
				continue
			var dd2 := (house.global_transform * (pts[p] as Vector3)).distance_to(at2)
			if dd2 < bd3:
				bd3 = dd2
				best2 = int(p)
		if best2 < 0:
			PlayerData.message.emit("Drop it on a free spot of the garden, near the house.", "system")
		else:
			Server.client.call("HousePlaceItem", slot, num, best2, 1, 0, 0, 0)
		return true
	Server.client.call("HousePlaceItem", slot, num, 0, 0, 0, 0, 0)    # deeds, porch, guild pieces: the server's call
	return true


var target_object := 0                       # the targeted ground object's id (loot, a gravestone, a relic)


## A left click on a ground object targets it, as the client did - picking it up is the Get Item key (get_object),
## a separate action in game.dll's key list ("Get", beside "Nearest Loot"). Owner 2026-10-17: a click on your own
## gravestone asked the server to pick it up ("too far away to pick up" / "You can't get that!") instead of targeting
## it for /pray (GamePlayer.Pray: the target must be your gravestone). True when the click hit one.
func click_object(cam: Camera3D, screen_pos: Vector2) -> bool:
	var oid := object_at(cam, screen_pos)
	if oid == 0:
		return false
	_target_ground(oid)
	return true


## A right click on a lot marker (or a relic): targeted and used, as the use key does. True when it was one.
func use_object_at(cam: Camera3D, screen_pos: Vector2) -> bool:
	var oid := object_at(cam, screen_pos)
	var h = objects.get(oid)
	if oid == 0 or not (h is Node3D) or not is_instance_valid(h):
		return false
	var model := int((h as Node3D).get_meta("model", 0))
	# (the graveyards' monuments, tombs, mausoleums, walls and ossuaries - Graveyard.cs 32041-32080: read with a use)
	if not (Housing.is_lot_marker(model) or model in RELIC_MODELS or model in USE_MODELS or (model >= 32041 and model <= 32080)):
		return false
	_target_ground(oid)
	get_object()
	return true


## The ground object under the cursor (its server id), 0 for none.
func object_at(cam: Camera3D, screen_pos: Vector2) -> int:
	var from := cam.project_ray_origin(screen_pos)
	var q := PhysicsRayQueryParameters3D.create(from, from + cam.project_ray_normal(screen_pos) * 60.0, OBJECT_PICK)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or not hit.collider.has_meta("server_object"):
		return 0
	return int(hit.collider.get_meta("server_object"))


func _target_ground(oid: int) -> void:
	var holder: Node3D = objects.get(oid)
	target = null
	target_door = 0
	target_object = oid
	var nm := String(holder.get_meta("name", "")) if holder else ""
	PlayerData.set_target({"name": nm, "level": 0, "con_color": Color.WHITE, "health": 1.0})
	Server.client.call("Target", oid, 0x8000 | 0x6000)          # (the server's examine bit names it in chat)


const LOOT_RANGE := 1500 * 0.025                 # game.dll 0x4375c4: Nearest Loot's radius, 1500 units


## The Nearest Loot key (keyboard.dat F7 / - / H): the nearest ground object within 1500 units targeted, as game.dll
## 0x4375c4 -> 0x43646f mode 3: any ground object but a gravestone (0x43e2ff: its name holding "'s Grave"), else
## "No lootable object in range." (owner 2026-10-17).
func target_nearest_loot() -> void:
	var best := 0
	var best_d := LOOT_RANGE
	for oid in objects:
		var h: Node3D = objects[oid]
		if not is_instance_valid(h) or String(h.get_meta("name", "")).contains("'s Grave"):
			continue
		var d := h.global_position.distance_to(player.global_position)
		if d <= best_d:
			best = int(oid)
			best_d = d
	if best == 0:
		PlayerData.message.emit("No lootable object in range.", "system")
	else:
		_target_ground(best)


## The Get Item key: the targeted ground object picked up - the server picks up what you have targeted
## (PlayerPickUpRequestHandler) and answers itself (too far, can't get that). A relic is taken with a use
## (GameRelic.Interact -> TryPickup: carried to your realm's pad), not picked up (owner 2026-10-14: relic raids).
func get_object() -> void:
	if Server.client == null:
		return
	# a gravestone: Get / Interact prays at it (owner 2026-11-15: /pray needed the keyboard - nothing for a controller).
	# The server's own rule stands (GamePlayer.Pray: it must be your grave, and close) and answers in chat.
	var grave = objects.get(target_object)
	if grave is Node3D and is_instance_valid(grave) and String((grave as Node3D).get_meta("name", "")).contains("'s Grave"):
		Server.command("/pray")
		return
	var r := Server.to_region(_current_zone(), player.global_position)
	var holder: Node3D = objects.get(target_object)
	if holder and (int(holder.get_meta("model", 0)) in RELIC_MODELS or int(holder.get_meta("model", 0)) in USE_MODELS \
			or Housing.is_lot_marker(int(holder.get_meta("model", 0)))):
		# a relic is carried off with a use; a lot marker is used too (GameLotMarker.Interact: buy the lot, or the
		# deeds to build on it when it is yours)
		Server.client.call("Interact", target_object, int(r.x), int(r.y))
	else:
		Server.client.call("PickUp", int(r.x), int(r.y), target_object)


## Your guild's emblem as you wear it (your cloak's or shield's - the server sends the guild's emblem on them), else 0:
## the picker starts from it.
func _my_emblem() -> int:
	for slot in [26, 11]:
		var it: Dictionary = PlayerData.item_at(slot)
		if int(it.get("emblem", 0)) > 0:
			return int(it.emblem)
	return 0


func _target_oid() -> int:
	return int(target.spawn.get("oid", 0)) if target and is_instance_valid(target) else 0


# ---------------------------------------------------------------- the server's windows

var _merchant_pages := {}                    # page -> [runtime item ids] for the merchant window
var _merchant_at := 0


func _merchant(d: Dictionary) -> void:
	if viewer == null or viewer.ui == null or viewer.ui.merchant == null:
		return
	var now := Time.get_ticks_msec()
	if now - _merchant_at > 1500:                              # a new window (its pages come together)
		_merchant_pages = {}
	_merchant_at = now
	var pg := int(d.page)
	var ids := []
	for it in d.get("items", []):
		var id := "srvm:%d:%d" % [pg, int(it.index)]
		ItemDb.add_runtime(id, {"id": id, "name": String(it.name), "level": int(it.level), "dps_af": int(it.value1),
				"spd_abs": int(it.spd_abs), "hand": int(it.hand), "type_damage": int(it.type_damage),
				"object_type": int(it.object_type), "weight": int(it.value2), "price": int(it.price), "model": int(it.model),
				"icon": Server.item_icon(int(it.model)), "maxcondition": 100, "condition": 100, "maxdurability": 100,
				"durability": 100, "quality": 100, "server": true})
		ids.append(id)
	_merchant_pages[pg] = ids
	var who := String(PlayerData.target.get("name", "Merchant"))
	# (owner 2026-12-01: the merchant's page first, "Browse wares" opens the shop)
	var win := int(d.window)
	preload("res://game/ui/parchment_page.gd").of(self).npc_service(_target_oid(), who,
			String(PlayerData.target.get("guild", "")), "shop", "Browse wares",
			func(): viewer.ui.merchant.open_server(who, _merchant_pages, win))


var _open_notes := {}                         # the OK boxes showing (their text): the same one isn't stacked


func _dialog(d: Dictionary) -> void:
	if viewer == null or viewer.ui == null:
		return
	var text := String(d.text)
	# the free-level notice (GamePlayer.OnLevelUp sends it as an OK box at every level while you could take one): the
	# owner never had it pop up in the original client - a line in the system window instead (owner 2026-10-13: it
	# popped up non stop)
	if int(d.type) == 0 and int(d.code) == 0 and text.to_lower().contains("free level"):
		PlayerData.message.emit(text, "system")
		return
	var reply := func(answer: int):
		Server.client.call("DialogResponse", int(d.data1), int(d.data2), int(d.data3), int(d.code), answer)
	if int(d.type) == 0:
		if _open_notes.has(text):
			return
		_open_notes[text] = true
		var done := func():
			_open_notes.erase(text)
			reply.call(1)
		UiArt.confirm(viewer.ui.root, "", text, "OK", "CLOSE", done, done)
	else:
		UiArt.confirm(viewer.ui.root, "", String(d.text), "ACCEPT", "DECLINE", func(): reply.call(1), func(): reply.call(0))


# ---------------------------------------------------------------- your pet (PetWindow)

var pet_oid := 0
var max_speed_pct := 100


## Your speed (the server's MaxSpeed percent) on your figure.
func _apply_max_speed(pct: int) -> void:
	max_speed_pct = pct
	if viewer and viewer.player:
		viewer.player.encumbrance = clampf(float(pct) / 100.0, 0.0, 3.0) if pct > 0 else 1.0


func _pet_window(d: Dictionary) -> void:
	Server.pet_icons = d.get("icons", []) if int(d.action) != 0 else []
	if int(d.action) == 0:
		pet_oid = 0
		PlayerData.set_pet({})
		return
	pet_oid = int(d.oid)
	var st: NpcState = by_oid.get(pet_oid)
	var mode: String = {1: "aggressive", 2: "defensive", 3: "passive"}.get(int(d.aggro), "defensive")
	PlayerData.set_pet({"name": String(st.spawn.name) if st else "Pet", "health": st.health if st else 1.0, "mode": mode})


# ---------------------------------------------------------------- keeps: doors, siege weapons, relics (owner 2026-10-14)

const RELIC_MODELS := [630, 631, 632, 633, 634, 635]     # objects.csv: the six realm relics
# ground objects that are used, not picked up (owner 2026-11-11): a treasure chest (TreasureChests - opening it), a
# soulbind stone, a campfire and its pot (they tell you about themselves)
const USE_MODELS := [1596, 32001, 32002, 32003, 32011, 32012, 32013, 32014, 32015, 32016, 32017, 32021, 32022, 32023,
		32024, 32025, 32026, 32027, 32031, 32032]                # (32031: a story quest's search spot - searched, not taken;
		# 32032: a pot of gold - used to take it, owner 2026-11-30)
var doors := {}                              # the client's door id -> {oid, name, health %, realm}: the server's doors
var door_oids := {}                          # object id -> door id
var target_door := 0                         # the targeted door's object id (its health on the target window)


## A door clicked (ZoneDoor, the zone's own): the server is asked (DoorRequest: it opens it for whoever may pass, an
## enemy keep door stays shut) and, when it has an object for the door, the door is targeted - keep doors are
## attacked like any target (GameKeepDoor: health, broken = open for good). As the client did.
func request_door(door: ZoneDoor) -> void:
	if door == null or door.door_id < 0 or Server.client == null:
		return
	var info: Dictionary = doors.get(door.door_id, {})
	if not info.is_empty():
		if target:
			target = null
		target_object = 0
		target_door = int(info.oid)
		PlayerData.set_target({"name": String(info.name) if String(info.name) != "" else "door", "level": 0,
				"con_color": Color.WHITE, "health": float(info.health) / 100.0})
		Server.client.call("Target", int(info.oid), 0x8000 | 0x6000)
	Server.client.call("DoorRequest", door.door_id, 0 if door.is_open else 1)


## The server's door ids name the zone's fixtures by the server's own fixtures table, which numbers some fixtures
## differently from the zone's (owner 2026-11-01: Breifine's keeps are fixtures 59-62 here and 61-64 to the server,
## Emain Macha's portal keeps 122-124 here and 156-158 there): no leaf had the server's id, so a keep gate could not be
## clicked, targeted or seen to open. A server door no loaded leaf answers to takes the leaves of the same piece
## (door001 = piece 1 ...) nearest its position (within DOOR_BIND_M) - their id becomes the server's.
const DOOR_BIND_M := 40.0


func _bind_door(id: int) -> void:
	var info: Dictionary = doors.get(id, {})
	if info.is_empty() or not info.has("pos"):
		return
	var loaders: Array = (viewer.region.zones.values() if viewer and viewer.get("region") and viewer.region else [])
	if loaders.is_empty() and zone:
		loaders = [zone]
	var at: Vector3 = info.pos
	for zl in loaders:
		if zl and (zl as ZoneLoader).door_by_id.has(id):
			# (the zone already knows it by that id - but only if that door stands here: claude 2026-12-13, frontier
			# bugs - Breifine's fixture 61 is another keep's gate, so the server's door 61 took the wrong leaf)
			var known = (zl as ZoneLoader).door_by_id[id]
			var kd: ZoneDoor = (known[0] if known is Array and not known.is_empty() else known) as ZoneDoor
			if kd == null or not is_instance_valid(kd):
				return
			var kw := kd.doorway()
			if kw == Vector3.INF:
				kw = kd.global_position
			if Vector2(kw.x - at.x, kw.z - at.z).length() < DOOR_BIND_M:
				return
	var best: ZoneDoor = null
	var bd := DOOR_BIND_M
	for zl in loaders:
		if zl == null:
			continue
		for dd in (zl as ZoneLoader).doors:
			var door := dd as ZoneDoor
			if door == null or door.door_id < 0 or door.door_id % 100 != id % 100 or doors.has(door.door_id):
				continue                                     # (another piece, or a door the server already named)
			var w := door.doorway()
			if w == Vector3.INF:
				w = door.global_position
			var dist := Vector2(w.x - at.x, w.z - at.z).length()
			if dist < bd:
				bd = dist
				best = door
	if best == null:
		return
	var old := best.door_id
	for zl in loaders:
		var by: Dictionary = (zl as ZoneLoader).door_by_id
		if by.has(old):
			var leaves: Array = by[old]
			by.erase(old)
			if by.has(id):
				# (the leaves that had this id stand elsewhere - another keep's gate: they step aside under a spare id,
				# same piece, so their own server door can still find them)
				var spare := 900000000 + id
				for leaf in by[id]:
					(leaf as ZoneDoor).door_id = spare
				by[spare] = by[id]
			for leaf in leaves:
				(leaf as ZoneDoor).door_id = id
			by[id] = leaves


## DoorState: open / shut a door of a loaded zone (both leaves of a double door).
func _door_state(d: Dictionary) -> void:
	var id := int(d.door_id)
	var loaders: Array = (viewer.region.zones.values() if viewer and viewer.get("region") and viewer.region else [])
	if loaders.is_empty() and zone:
		loaders = [zone]
	for zl in loaders:
		if zl and (zl as ZoneLoader).door_by_id.has(id):
			for door in zl.door_by_id[id]:
				(door as ZoneDoor).set_server_state(bool(d.open))


## The siege weapon you control (SiegeWeaponInterface): its window - load, arm, aim, fire, move, stop, repair,
## salvage, release - with its ammunition; closed when you let it go.
func _siege_window(kind: String, d: Dictionary) -> void:
	if viewer == null or viewer.ui == null:
		return
	# (claude 2026-12-13, siege controls) the action-combat siege controls follow the window (SiegeControl); in action
	# combat the classic window stays hidden (GameUI.siege_window_open)
	var ac = viewer.get("action_combat")
	if ac != null and ac.get("siege") != null:
		ac.siege.on_window(kind, d)
	if kind == "siege_close":
		viewer.ui.siege_window_close()
	else:
		viewer.ui.siege_window_open(d)


## SiegeWeaponAnimation: a siege weapon aiming / arming / loading / firing (every siege weapon in view, yours or
## not). Firing plays its spell effect (SiegeWeapon.Effect, a spells.csv effect: the catapult's boulder 0x89C, the
## ballista's bolt 0x89A ...) on what it hit.
func _siege_anim(d: Dictionary) -> void:
	var sst: NpcState = by_oid.get(int(d.oid))
	if sst and sst.view:
		(sst.view as Npc).play_siege(int(d.action))        # the weapon itself: winding up, loading, firing
	if int(d.action) != 4 or int(d.effect) <= 0:
		return
	var at := Vector3.INF
	var tst: NpcState = by_oid.get(int(d.target))
	if tst:
		at = tst.pos
	elif int(d.target) == Server.me_oid and viewer and viewer.player:
		at = viewer.player.global_position
	else:
		at = scene_pos(float(d.x), float(d.y), float(d.z))      # the ground target (region units)
	if at == Vector3.INF:
		return
	var mark := Node3D.new()
	add_child(mark)
	mark.global_position = at
	SpellFx.play(int(d.effect), mark, 1.8)
	get_tree().create_timer(8.0).timeout.connect(mark.queue_free)


# ---------------------------------------------------------------- riders (Riding)

var _riders := {}                            # rider object id -> steed object id


func _riding(d: Dictionary) -> void:
	if int(d.rider) == Server.me_oid:                          # you, on a stable master's horse (or off it)
		if viewer:
			viewer.call("_server_mount", int(d.steed) if int(d.mount) != 0 else 0)
		if int(d.mount) == 0:
			_gallop_off()                                       # (down: its hooves quiet again)
		return
	var rider: NpcState = by_oid.get(int(d.rider))
	if int(d.mount) == 0:
		_riders.erase(int(d.rider))
		if rider:
			rider.ride_clip = ""
		return
	_riders[int(d.rider)] = int(d.steed)
	if rider:
		rider.ride_clip = "ride_horse"


## Each rider sits in its steed's saddle (the model's saddle node, else 1.3 m up its back), facing its way. A ride the
## server has left behind ends here (owner 2026-10-15: stable masters' horses lingering, along zone borders most, long
## after the riding bot had moved on): the rider's own server position more than RIDE_LOST_M from its steed - a
## dismount we never got (out of range), a horse whose updates stopped at a zone edge - and the rider goes on alone;
## the riderless horse then lasts only as long as the server keeps sending it (STALE_MS).
const RIDE_LOST_M := 12.0


## Personal horses (mounts' first pass, owner 2026-11-02): who rides what - ControlledHorse (0x4E, also the bots':
## AutonomousBotMounts). You: Player.set_mount (you keep steering). Others (bots, NPC views): a horse under their view,
## their figure in its saddle (ride_horse), its legs at their pace - dressed each frame (views come and go).
var _mounts := {}                             # object id -> horse id
var _mounted_views := {}                      # object id -> the view that has its horse


func _mount(d: Dictionary) -> void:
	var oid := int(d.oid)
	var horse := int(d.horse)
	if oid == 0:
		return                                                 # (your horse's details: its look comes with the ride)
	if oid == Server.me_oid:
		if viewer == null or viewer.player == null:
			return
		var p: Player = viewer.player
		if horse <= 0:
			if p.mount:
				p.set_mount(null)
		elif p.mount == null or int(p.mount.get_meta("horse", 0)) != horse:
			p.set_mount(Mounts.make(horse, self, models))
		return
	if horse <= 0:
		_mounts.erase(oid)
	else:
		_mounts[oid] = horse


func _dress_mounts() -> void:
	for oid in _mounted_views.keys():
		var v = _mounted_views[oid]
		var st: NpcState = by_oid.get(oid)
		var still: bool = _mounts.has(oid) and st != null and st.view == v and is_instance_valid(v) \
				and (v as Node).has_meta("mount") and int(((v as Node).get_meta("mount") as Node3D).get_meta("horse", 0)) == int(_mounts[oid])
		if still:
			continue
		if is_instance_valid(v) and (v as Node).has_meta("mount"):
			var m = (v as Node).get_meta("mount")
			if is_instance_valid(m):
				(m as Node3D).queue_free()
			(v as Node).remove_meta("mount")
			if (v as Npc).model:
				(v as Npc).model.position = Vector3.ZERO
			if (v as Npc).anim:
				(v as Npc).anim.speed_scale = 1.0
		if st and st.ride_clip == "ride_horse" and not _riders.has(oid):
			st.ride_clip = ""
		_mounted_views.erase(oid)
	for oid in _mounts:
		var st: NpcState = by_oid.get(oid)
		if st == null or st.view == null or not is_instance_valid(st.view):
			continue
		var v: Npc = st.view as Npc
		if not v.has_meta("mount"):
			var m := Mounts.make(int(_mounts[oid]), self, models)
			if m == null:
				continue
			v.add_child(m)
			v.set_meta("mount", m)
			_mounted_views[oid] = v
		var mn: Node3D = v.get_meta("mount")
		st.ride_clip = "ride_horse"
		var mv: Dictionary = _mover.get(st, {})
		var spd := float(mv.get("speed", 0.0)) * 0.025 if st.mode == NpcState.Mode.WALK else 0.0
		Mounts.animate(mn, spd)
		if v.model:
			v.model.position = Mounts.seat_point(mn)
		Mounts.rider_pose(v.anim, mn, spd)


func _seat_riders() -> void:
	var now := Time.get_ticks_msec()
	for r in _riders.keys():
		var rider: NpcState = by_oid.get(r)
		var steed: NpcState = by_oid.get(_riders[r])
		if rider == null or steed == null:
			if rider:
				rider.ride_clip = ""
			_riders.erase(r)
			continue
		var rm: Dictionary = _mover.get(rider, {})
		if rm.get("srv_pos") is Vector3 and now - int(rm.get("srv_at", 0)) < 3000 				and Vector2((rm.srv_pos as Vector3).x - steed.pos.x, (rm.srv_pos as Vector3).z - steed.pos.z).length() > RIDE_LOST_M:
			rider.ride_clip = ""
			rider.pos = rm.srv_pos
			_riders.erase(r)
			_ground(rider)
			continue
		rider.pos = seat_of(steed)
		rider.yaw = steed.yaw
		rider.mode = NpcState.Mode.IDLE


## A steed's saddle: its model's saddle node, else 1.3 m up its back.
## The seat comes from the steed's own place this tick (its state, which its view is drawn at) and the saddle's offset
## in the steed's space - not the saddle node's world position: that is the view's place from the frame before, read
## while the view is moved on its animation thread; at a stable steed's 37 m/s the rider sat a body length beside or
## behind the horse and jittered (owner 2026-10-17).
var _saddle_off := {}                         # steed object id -> the saddle's last offset in that steed's space


func seat_of(steed: NpcState) -> Vector3:
	# measured on this very steed every frame, relative to its own view (the stable sizes each mount to its rider's
	# race - an offset kept per model came from a companion's differently sized mount and sat the rider off the
	# saddle, owner 2026-10-17), then put on the steed's place this tick
	var key := steed.index
	for oid in by_oid:
		if by_oid[oid] == steed:
			key = int(oid)
			break
	if steed.view and is_instance_valid(steed.view) and steed.view.is_inside_tree():
		var sn := steed.view.find_child("saddle*", true, false) as Node3D
		if sn:
			var off: Vector3 = (steed.view as Node3D).global_transform.affine_inverse() * sn.global_position
			if off.y > 0.3:                               # (a saddle not yet posed sits at the root: keep the last)
				_saddle_off[key] = off
	var o: Vector3 = _saddle_off.get(key, Vector3(0, 1.3, 0))
	return steed.pos + Basis(Vector3.UP, steed.yaw) * o


## A steed someone rides (yours, or a rider the server named): it runs a stable route at a fixed 1500 units/s.
## Your own steed's hooves (the client's sheet: horse set 41, "also player mount", move_dirt g_Gallop_OnDirt): its
## view's footsteps on while you ride it, off once you are down or on another (NPC views are built without footsteps).
var _gallop_view: Npc = null


func _gallop(s: NpcState) -> void:
	var mine: bool = viewer != null and int(viewer.get("_server_steed")) != 0 and by_oid.get(int(viewer.get("_server_steed"))) == s
	var v: Npc = s.view as Npc if mine and s.view and is_instance_valid(s.view) else null
	if v == _gallop_view:
		return
	if v == null and not mine:
		return
	_gallop_off()
	if v and v.sounds:
		v.sounds.set_steps(true)
		_gallop_view = v


func _gallop_off() -> void:
	if _gallop_view and is_instance_valid(_gallop_view) and _gallop_view.sounds:
		_gallop_view.sounds.set_steps(false)
	_gallop_view = null


func _ridden(st: NpcState) -> bool:
	if viewer and int(viewer.get("_server_steed")) != 0 and by_oid.get(int(viewer.get("_server_steed"))) == st:
		return true
	for r in _riders:
		if by_oid.get(_riders[r]) == st:
			return true
	return false


## A raid window slot clicked: target that member (its view if drawn, else straight on the server).
func target_oid(oid: int) -> void:
	if oid <= 0:
		return
	if oid == Server.me_oid and viewer:
		viewer.target_self()
		return
	var st: NpcState = by_oid.get(oid)
	if st and st.view and is_instance_valid(st.view):
		select(st.view as Npc)
	elif Server.client:
		Server.client.call("Target", oid, 0x8000 | 0x6000)


## The zones' baked props (pipeline/build_zone.py world_objects: the old server's WorldObject rows - tents,
## campfires, banners - placed with the land and hand-fixed) stand where the server's same objects are; a server
## object within BAKED_M of one is it, so it isn't drawn twice.
func _baked_prop_near(p: Vector3) -> bool:
	var zls: Array = region.zones.values() if region else [zone]
	for zl in zls:
		var z := zl as ZoneLoader
		if z == null:
			continue
		var off: Vector3 = z.position
		for f in z.info.get("fixtures", []):
			if String(f.get("source", "")) != "world_object":
				continue
			var fp: Array = f.pos
			if Vector2(float(fp[0]) + off.x - p.x, float(fp[2]) + off.z - p.z).length() <= BAKED_M:
				return true
	return false


## The packet's style number (a styles.csv row: the style's Icon / TwoHandAnimation) -> its canims animation.
static var _style_anims := {}


static func _style_anim(style: int) -> int:
	if _style_anims.is_empty():
		var t = JSON.parse_string(FileAccess.get_file_as_string("res://content/rules/style_anims.json")) 				if FileAccess.file_exists("res://content/rules/style_anims.json") else null
		_style_anims = t if t is Dictionary else {"_": 0}
	return int(_style_anims.get(str(style), 0))


## A trainer's training: a choice on its page (owner 2026-12-01: the NPC's page first).
func _train_service(open: Callable) -> void:
	preload("res://game/ui/parchment_page.gd").of(self).npc_service(_target_oid(),
			String(PlayerData.target.get("name", "Trainer")), String(PlayerData.target.get("guild", "")), "train", "Train", open)
