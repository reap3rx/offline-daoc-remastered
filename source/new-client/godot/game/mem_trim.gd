# (no class_name: preloaded where used - new scripts are not in the class cache)
extends Node
## MEMORY HOUSEKEEPING (claude 2026-12-07; owner: frames swinging from 80 down to 15 with the game at 11.5 of the
## graphics card's 12 GB, about 3 GB more after a region change than a fresh start). The shared caches - each race's
## figure, the figures' textures and hair flow maps, helms, weapons, tree species - kept everything the session ever
## saw: every region's on top of the last, every passing bot's armour and weapon. The lab (tests/mem_probe.gd, four
## region changes): the floor between regions rising 2.95 -> 3.34 -> 3.46 GB, and emptying the caches at the end let go
## of 1.5 of 4.3 GB with the scene untouched (race figures 0.8 GB, figure textures 0.35, weapons 0.19, trees 0.1).
## Now what nothing alive uses is let go:
##   - at a region change (ZoneViewer._ready, behind the loading screen): all of it;
##   - every couple of minutes in a region: figure textures and hair maps no figure wears, a race's figure once none of
##     that race has been about for a few minutes, helms and weapons no one has put on for a while.
## A thing let go is read again when it's next needed - on a worker, like any new bot's (NpcManager's preparation).

const TreeSwap := preload("res://game/tree_swap.gd")   # (no class name: preloaded, as ZoneLoader does)
const EVERY_S := 120.0                       # how often a region is tidied
const RACE_IDLE_MS := 180000                 # a race's figure kept this long after the last of that race went
const GEAR_IDLE_MS := 300000                 # a helm / weapon model kept this long after it was last put on
static var _race_seen := {}                  # race prefix -> msec one of that race was last about
static var last_report := ""
var _t := 0.0


func _process(delta: float) -> void:
	_t += delta
	if _t >= EVERY_S:
		_t = 0.0
		tidy(false)


## What only a cache holds: the reference count a value has when nothing but its dictionary keeps it (measured, not
## assumed - reading it through the dictionary adds its own).
static var _alone := -1


static func _alone_count() -> int:
	if _alone < 0:
		var d := {"x": ImageTexture.new()}
		_alone = (d["x"] as RefCounted).get_reference_count()
	return _alone


## In a region a texture goes only once no one has worn it for a minute: the views being built ask for theirs a moment
## before they wear them (NpcManager's preparation fills the caches first).
const UNWORN_MS := 60000
static var _unworn_since := {}               # cache key -> msec it was first seen unworn


static func _drop_unworn(cache: Dictionary, at_once: bool) -> int:
	var n := 0
	var alone := _alone_count()
	var now := Time.get_ticks_msec()
	for k in cache.keys():
		if cache[k] == null or not (cache[k] is RefCounted):
			continue                                   # (a remembered miss: keep it, it's nothing)
		if (cache[k] as RefCounted).get_reference_count() > alone:
			_unworn_since.erase(k)
			continue
		if not at_once and now - int(_unworn_since.get(k, now)) < UNWORN_MS:
			if not _unworn_since.has(k):
				_unworn_since[k] = now
			continue
		cache.erase(k)
		_unworn_since.erase(k)
		n += 1
	return n


static func _drop_idle(cache: Dictionary, used: Dictionary, idle_ms: int) -> int:
	var n := 0
	var now := Time.get_ticks_msec()
	for k in cache.keys():
		if not used.has(k):
			used[k] = now                              # (first seen now: made ready for a view about to be built)
			continue
		if now - int(used[k]) >= idle_ms:
			cache.erase(k)
			used.erase(k)
			n += 1
	return n


## A region change (true: everything the old region left - nothing of it is alive any more) or the in-region tidy.
static func tidy(region_change: bool) -> String:
	var v0 := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0
	var now := Time.get_ticks_msec()
	var alive := {}
	var tree := Engine.get_main_loop() as SceneTree
	if tree:
		for f in tree.get_nodes_in_group("fig3_figures"):
			if is_instance_valid(f):
				alive[String(f.get("race"))] = true
	for r in alive:
		_race_seen[r] = now
	var races := 0
	for prefix in Fig3Figure._scenes.keys():
		if alive.has(prefix):
			continue
		if not region_change and not _race_seen.has(prefix):
			_race_seen[prefix] = now                       # (made ready for a figure about to be built)
			continue
		if region_change or now - int(_race_seen[prefix]) >= RACE_IDLE_MS:
			Fig3Figure._scenes.erase(prefix)
			_race_seen.erase(prefix)
			races += 1
	var tex := _drop_unworn(Fig3Figure._tex_cache, region_change) + _drop_unworn(Fig3Figure._flow_cache, region_change) \
			+ _drop_unworn(Fig3Figure._hd_tex, region_change) + _drop_unworn(Fig3Figure._base_tex, region_change)
	var gear := 0
	if region_change:
		gear += Fig3Figure._helm_scenes.size() + WeaponModels._scenes.size()
		Fig3Figure._helm_scenes.clear()
		Fig3Figure._helm_used.clear()
		WeaponModels._scenes.clear()
		WeaponModels._used.clear()
		TreeSwap._mutex.lock()                         # (zones build trees on workers - none are building yet)
		gear += TreeSwap._species.size()
		TreeSwap._species.clear()
		TreeSwap._mutex.unlock()
	else:
		gear += _drop_idle(Fig3Figure._helm_scenes, Fig3Figure._helm_used, GEAR_IDLE_MS)
		gear += _drop_idle(WeaponModels._scenes, WeaponModels._used, GEAR_IDLE_MS)
	last_report = "[mem] %s: let go of %d race figures, %d textures, %d helms / weapons%s (video memory %.0f MB before)" % [
			"region change" if region_change else "tidy", races, tex, gear, " / tree kinds" if region_change else "", v0]
	if races + tex + gear > 0:
		print(last_report)
	return last_report
