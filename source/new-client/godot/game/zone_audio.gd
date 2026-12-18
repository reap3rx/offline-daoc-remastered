class_name ZoneAudio
extends Node
## Zone ambience exactly as the client's data drives it (zones/zoneNNN/sounds.dat, exported by build_sounds.py into
## content/zones/zoneNNN/audio.json; sound rows from app/sounds/cc_sounds.csv in content/sounds/sounds.json).
## Client files only: nothing is replaced or substituted. Per region:
##   - shapes (circles/rects, zone units) unless zone_wide; leaving/entering fades over fade_time
##   - Type 2 = loop while its time window + weather match (chance rolled each time it starts)
##   - Type 1 = every Period seconds roll Chance %, then play once (random_sound_spacing = min gap in the region)
##   - Start/End game time HHMM (wraps past midnight; 0/0 = always); Weather 0 any / 1 clear / 2 raining / 3 fog
##   - version 2 rows (162 zones) name a structure instead of an id: an s_ row, a g_ group (one member at random each
##     time), a q_ queue (its members in turn, interval apart); their spacing may be a range ("20-60" s) and a 9th
##     field 2 = underwater only (1.65 has no diving: never). Owner 2026-10-10: Muspelheim's lava was silent.
##   - Volume 0..100 (music uses 111) x the cc_sounds vol range; rate range -> pitch; pan range -> panned bus
##   - sound_type 2 = ambient music (Music bus, one part per region at a time); fade_on_mp3 ducks it under mp3s
## Interpretations where the client data is silent (mine, see WORLD IMPORT LESSONS.md): a random sound doesn't
## retrigger while it is still playing; a full polygroup (cc_sounds POLYGROUPS: ambient_sfx limit 6, cutoff 1) steals
## its oldest voice with a short fade (cutoff 1), or skips the new sound (any other cutoff, e.g. TutorialVO's 2).

const M := 0.025
const PAN_STEPS := 9                       # panned buses at -1 .. +1
const RAIN_LEVEL := 0.125                  # storm level where SkySystem starts drawing rain

var sky: SkySystem
var listener: Node3D
var data := {}
var table := {}
var named := {}                            # sounds.json 'named' / 'groups' / 'queues' (version 2 structure names)
var groups := {}
var queues := {}
var mp3_table := {}
var polygroups := {}
var _regions: Array = []
var _streams := {}
var _rng := RandomNumberGenerator.new()
var _mp3: AudioStreamPlayer
var _voices := {}                          # polygroup -> playing one-shots, oldest first
var _time := 0.0
var stats := {}                            # debug: region name -> {played, full}


static func ensure_buses() -> void:
	# Effects (owner 2026-10-17: their own volume, apart from the zone's ambience): spells, melee, creature voices,
	# footsteps, doors, the server's sounds - CharacterSounds, ServerWorld, ZoneDoor; Ambient keeps the zone's own
	for bus_name in ["Ambient", "Music", "Effects"]:
		if AudioServer.get_bus_index(bus_name) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, bus_name)
			AudioServer.set_bus_send(i, "Master")
	# the zone's own music goes through ZoneMusic (into Music, so the music volume still applies) - it fades out
	# under the battle music while the player is in attack mode
	if AudioServer.get_bus_index("ZoneMusic") < 0:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, "ZoneMusic")
		AudioServer.set_bus_send(AudioServer.bus_count - 1, "Music")
	for bus_name in ["Ambient", "Music"]:
		for k in PAN_STEPS:
			var n := "%s_pan%d" % [bus_name, k]
			if AudioServer.get_bus_index(n) >= 0:
				continue
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, n)
			AudioServer.set_bus_send(i, "ZoneMusic" if bus_name == "Music" else bus_name)
			var panner := AudioEffectPanner.new()
			panner.pan = lerpf(-1.0, 1.0, float(k) / (PAN_STEPS - 1))
			AudioServer.add_bus_effect(i, panner)


## start = false: load everything but stay silent until begin() (owner 2026-10-09: the title music plays on through
## the loading screen; the zone's music starts only once you are in the world).
func setup(zone_dir: String, sky_system: SkySystem, follow: Node3D, start := true) -> void:
	sky = sky_system
	listener = follow
	_rng.randomize()
	ensure_buses()
	var idx = JSON.parse_string(FileAccess.get_file_as_string("res://content/sounds/sounds.json"))
	var a = JSON.parse_string(FileAccess.get_file_as_string(zone_dir.path_join("audio.json")))
	if idx == null or a == null:
		push_warning("ZoneAudio: no audio data for %s (run pipeline/build_sounds.py)" % zone_dir)
		return
	table = idx.get("sounds", {})
	named = idx.get("named", {})
	groups = idx.get("groups", {})
	queues = idx.get("queues", {})
	mp3_table = idx.get("mp3", {})
	polygroups = idx.get("polygroups", {})
	data = a
	for reg in data.get("regions", []):
		var state := {"def": reg, "fade": 0.0, "last_random": -1e9, "busy": null, "sounds": []}
		for s in reg["sounds"]:
			state["sounds"].append({"def": s, "player": null, "gain": 0.0, "rolled": false, "on": false,
					"next": _time + _rng.randf() * maxf(float(s["period"]), 1.0)})   # stagger the first rolls
		_regions.append(state)
	_mp3 = AudioStreamPlayer.new()
	_mp3.bus = "ZoneMusic"
	add_child(_mp3)
	if sky and not sky.lightning.is_connected(_on_lightning):
		sky.lightning.connect(_on_lightning)
	if sky and not sky.far_lightning.is_connected(_on_far_lightning):
		sky.far_lightning.connect(_on_far_lightning)
	if sky and not sky.strike.is_connected(_on_strike):
		sky.strike.connect(_on_strike)
	if start:
		begin()
	else:
		set_process(false)


## fade_in_s > 0 (a zone line crossed - ZoneViewer._switch_audio): the entry music and the first music parts come in
## from silence over that time while the old zone's fade out (claude 2026-12-11, bug doc: zone music crossfade).
func begin(entry_music := true, fade_in_s := 0.0) -> void:
	set_process(true)
	_fade_in_s = fade_in_s
	_fade_in_until = _time + fade_in_s
	if entry_music and data.get("entry_music_id") != null:
		play_mp3(int(data["entry_music_id"]))
		if fade_in_s > 0.0:
			fade_amp(create_tween(), _mp3, 0.0, 1.0, fade_in_s)


## (claude 2026-12-11, bug doc: zone music crossfade) Was 2 s, tweened in dB: -60 dB reached linearly sounds gone in
## well under a second (half way it is already -30 dB) - an abrupt cut. Now 3.5 s, faded in amplitude (fade_amp), and
## the next zone's music fades in over the same time, so the two overlap: a crossfade.
const CROSS_FADE_S := 3.5
var _fade_in_s := 0.0
var _fade_in_until := 0.0


## Fades a player's loudness linearly in amplitude (from / to: 0 .. 1 of the volume it is set to now - the full
## volume to fade in to, or the one to fade out from) - an even, audible fade, not the dB tween's sudden drop.
static func fade_amp(tw: Tween, p: AudioStreamPlayer, from: float, to: float, secs: float) -> void:
	var base := db_to_linear(p.volume_db)
	p.volume_db = linear_to_db(maxf(base * from, 0.0001))
	var step := func(a: float) -> void:
		if is_instance_valid(p):
			p.volume_db = linear_to_db(maxf(base * a, 0.0001))
	tw.tween_method(step, from, to, secs)


## Crossing a zone line inside a region - no loading screen (owner 2026-10-14: "when I cross zone lines my music
## abruptly resets its track"; the zone audio was thrown away and built again, as when zones had loading screens).
## This zone's beds and one-shots fade out while `next` (set up, not begun) comes in; the entry music still playing
## goes on in `next` when it is the next zone's own entry track too (else it fades out here and the next zone's
## starts), and the battle music carries on. Returns whether `next` should start its entry music.
func hand_over(next: ZoneAudio) -> bool:
	set_process(false)
	var start_entry := true
	var next_id = next.data.get("entry_music_id")
	if next_id == null or int(next_id) == _mp3_id:       # the same track (or none of the next zone's): not again -
		start_entry = false                                # it plays on if it still is, else the realm stays quiet
		next._mp3_id = _mp3_id
		if _mp3 and _mp3.playing:
			next._mp3.queue_free()
			_mp3.reparent(next)
			next._mp3 = _mp3
			_mp3 = null
	if _battle:
		if _battle_tween:
			_battle_tween.kill()
		_battle.reparent(next)
		next._battle = _battle
		_battle = null
	var tw := create_tween().set_parallel(true)
	var any := false
	for c in get_children():
		if c is AudioStreamPlayer and (c as AudioStreamPlayer).playing:
			fade_amp(tw, c, 1.0, 0.0, CROSS_FADE_S)        # (claude 2026-12-11: amplitude, not dB - see CROSS_FADE_S)
			any = true
	if any:
		tw.chain().tween_callback(queue_free)
	else:
		tw.kill()
		queue_free()
	return start_entry


## Attack mode: the client's hard-coded battle tracks (cc_mp3s.csv 4 combat.mp3 / 22 combat2.mp3, "hard-coded; not
## referenced on mp3 sheet") take over from the zone music; leaving attack mode fades back (owner: "when in attack
## mode the music switches from zone music to battle music").
func set_battle(on: bool) -> void:
	if _battle == null:
		_battle = AudioStreamPlayer.new()
		_battle.bus = "Music"
		add_child(_battle)
	var zone_bus := AudioServer.get_bus_index("ZoneMusic")
	if _battle_tween:
		_battle_tween.kill()
	_battle_tween = create_tween().set_parallel(true)
	if on:
		var row: Dictionary = mp3_table.get(["4", "22"][_rng.randi() % 2], {})
		if not row.is_empty() and not _battle.playing:
			var st := AudioStreamMP3.new()
			st.data = FileAccess.get_file_as_bytes("res://content/sounds".path_join(row["file"]))
			st.loop = true
			_battle.stream = st
			_battle.volume_db = -40.0
			_battle.play()
		_battle_tween.tween_property(_battle, "volume_db", 0.0, 1.5)
		_battle_tween.tween_method(func(v: float): AudioServer.set_bus_volume_db(zone_bus, v),
				AudioServer.get_bus_volume_db(zone_bus), -60.0, 1.5)
	else:
		_battle_tween.tween_property(_battle, "volume_db", -60.0, 2.5)
		_battle_tween.tween_method(func(v: float): AudioServer.set_bus_volume_db(zone_bus, v),
				AudioServer.get_bus_volume_db(zone_bus), 0.0, 2.5)
		_battle_tween.chain().tween_callback(_battle.stop)


var _battle: AudioStreamPlayer
var _battle_tween: Tween


var _mp3_id := -1                          # the entry music track playing (cc_mp3s id)


func play_mp3(id: int) -> void:
	var row: Dictionary = mp3_table.get(str(id), {})
	if row.is_empty():
		return
	_mp3_id = id
	var st := AudioStreamMP3.new()
	st.data = FileAccess.get_file_as_bytes("res://content/sounds".path_join(row["file"]))
	_mp3.stream = st
	_mp3.play()


func _process(delta: float) -> void:
	var t_live := Time.get_ticks_usec()
	_process_timed(delta)
	Perf.proc_add("zone audio", Time.get_ticks_usec() - t_live)   # (the live log: process by part, and its hitch lines)


func _process_timed(delta: float) -> void:
	if data.is_empty() or sky == null or listener == null:
		return
	_time += delta
	if sky.remastered:
		_storm_sounds(delta)
	_weather_beds(delta)
	var p := listener.global_position / M          # zone units: x east, z south
	var minute := fposmod(sky.hour() * 60.0, 1440.0)
	var raining := (sky.rain_amount() > 0.05) if not sky.wx.is_empty() else sky.storm > RAIN_LEVEL
	var mp3_on := _mp3.playing
	for st in _regions:
		var reg: Dictionary = st["def"]
		var inside := bool(reg["zone_wide"]) or _inside(reg["shapes"], p.x, p.z)
		if bool(reg.get("fade_on_mp3", false)) and mp3_on:
			inside = false
		var fade_time := maxf(float(reg["fade_time"]), 0.1)
		st["fade"] = move_toward(st["fade"], 1.0 if inside else 0.0, delta / fade_time)
		var music := int(reg["sound_type"]) == 2
		for snd in st["sounds"]:
			var s: Dictionary = snd["def"]
			var active := _in_window(minute, int(s["start"]), int(s["end"])) and _weather_ok(int(s["weather"]), raining) 					and int(s.get("env", 1)) != 2           # underwater-only rows: no diving in 1.65
			if int(s["type"]) == 2:
				_loop(st, snd, active and inside, fade_time, delta, music)
			elif _time >= snd["next"]:
				var lo := maxf(float(s["period"]), 1.0)
				snd["next"] = _time + (_rng.randf_range(lo, maxf(lo, float(s["period_max"]))) if s.has("period_max") else lo)
				if active and st["fade"] > 0.5 and _rng.randf() * 100.0 < float(s["chance"]):
					_one_shot(st, snd, music)


func _loop(st: Dictionary, snd: Dictionary, want: bool, fade_time: float, delta: float, music: bool) -> void:
	var s: Dictionary = snd["def"]
	if want and not snd["on"]:                     # just became active: roll its chance once
		snd["on"] = true
		snd["rolled"] = _rng.randf() * 100.0 < float(s["chance"])
	elif not want:
		snd["on"] = false
	var target := 1.0 if (snd["on"] and snd["rolled"]) else 0.0
	snd["gain"] = move_toward(snd["gain"], target, delta / fade_time)
	var player: AudioStreamPlayer = snd["player"]
	if snd["gain"] <= 0.0:
		if player != null:
			player.queue_free()
			snd["player"] = null
		return
	if player == null:
		var row: Dictionary = _row_of(s)
		if row.is_empty():
			return                                 # dead reference: silent in the client too
		player = _make_player(row, true, music)
		if player == null:
			return                                 # its file is still being read: next frame
		snd["player"] = player
		snd["vol"] = _pick(row["vol"])
		player.play(_rng.randf() * player.stream.get_length())   # don't start every bed at its first sample
	var weather := 1.0
	if sky.remastered and String(player.get_meta("file", "")).begins_with("files/ran"):
		weather = lerpf(0.55, 1.35, sky.rain_amount())       # the rain beds follow how hard it rains
	player.volume_db = linear_to_db(maxf(float(s["volume"]) / 100.0 * snd["vol"] * snd["gain"] * weather, 0.0001))


## The cc_sounds row a sound plays now: its id (version 1), or its structure (version 2): an s_ row as is, a g_ group's
## member picked at random (groups nest), a q_ queue's next member in turn.
func _row_of(s: Dictionary) -> Dictionary:
	var name := String(s.get("name", ""))
	if name == "":
		return table.get(str(int(s["id"])), {})
	return _resolve(name, 0)


var _queue_at := {}                        # queue name -> the member it plays next


func _resolve(name: String, depth: int) -> Dictionary:
	var key := name.strip_edges().to_lower()
	if depth > 6 or key == "" or key == "s_null":
		return {}
	if named.has(key):
		return named[key]
	if groups.has(key):
		var members: Array = groups[key]
		return _resolve(String(members[_rng.randi() % members.size()]), depth + 1) if not members.is_empty() else {}
	if queues.has(key):
		var members: Array = queues[key].get("members", [])
		if members.is_empty():
			return {}
		var i := int(_queue_at.get(key, 0)) % members.size()
		_queue_at[key] = i + 1
		return _resolve(String(members[i]), depth + 1)
	return {}


func _one_shot(st: Dictionary, snd: Dictionary, music: bool) -> void:
	var s: Dictionary = snd["def"]
	var row: Dictionary = _row_of(s)
	if row.is_empty():
		return
	if _time - st["last_random"] < float(st["def"]["random_sound_spacing"]):
		return
	if sky.remastered and String(row.get("file", "")).contains("thunder"):
		return                                     # (remastered: the thunder follows the lightning - storm_thunder)
	if snd["player"] != null and is_instance_valid(snd["player"]):
		return                                     # still playing
	if music and st["busy"] != null and is_instance_valid(st["busy"]):
		return                                     # one music part per region at a time
	if _stream(row["file"], false) == null:
		return                                     # not read yet (or missing): this one is skipped, the next plays
	var group: String = row.get("polygroup", "")
	var stat: Dictionary = stats.get_or_add(st["def"]["name"], {"played": 0, "full": 0})
	if group != "" and polygroups.has(group):
		var voices: Array = _voices.get_or_add(group, [])
		voices = voices.filter(func(v): return is_instance_valid(v) and v.playing and not v.has_meta("stolen"))
		_voices[group] = voices
		if voices.size() >= int(polygroups[group]["limit"]):
			stat["full"] += 1
			if int(polygroups[group]["cutoff"]) != 1:
				return
			var old: AudioStreamPlayer = voices.pop_front()
			old.set_meta("stolen", true)
			var tw := create_tween()
			tw.tween_property(old, "volume_db", -60.0, 0.25)
			tw.tween_callback(old.queue_free)
	stat["played"] += 1
	var player := _make_player(row, false, music)
	player.volume_db = linear_to_db(maxf(float(s["volume"]) / 100.0 * _pick(row["vol"]) * st["fade"], 0.0001))
	snd["player"] = player
	st["last_random"] = _time
	if music:
		st["busy"] = player
	if group != "" and _voices.has(group):
		_voices[group].append(player)
	player.finished.connect(player.queue_free)
	player.play()
	if music and _time < _fade_in_until:
		# (claude 2026-12-11, bug doc: zone music crossfade) a music part starting while the old zone's fades out
		# comes in gently over the rest of the crossfade (at least a second)
		fade_amp(create_tween(), player, 0.0, 1.0, maxf(_fade_in_until - _time, 1.0))


func _make_player(row: Dictionary, loop: bool, music: bool) -> AudioStreamPlayer:
	var stream := _stream(row["file"], loop)
	if stream == null:
		return null
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.set_meta("snd", String(row.get("name", "")))     # which client sound it is (debug_text, probes)
	player.set_meta("file", String(row.get("file", "")))
	player.pitch_scale = _pick(row["rate"])
	var pan := _pick(row["pan"])
	var k := clampi(roundi((pan + 1.0) * 0.5 * (PAN_STEPS - 1)), 0, PAN_STEPS - 1)
	player.bus = "%s_pan%d" % ["Music" if music else "Ambient", k]
	add_child(player)
	return player


static var load_us := 0                          # time spent reading sound files (debug: tests/walk_perf.gd)


## A sound's stream, or null while its file is read on a worker (2026-11-15: read here at its first play it held the
## frame - 164 ms once in the owner's session, "sound loads" in the live log). Null too, for good, when there is no
## such file. Callers skip a sound that is not ready; the beds try again every frame.
func _stream(file: String, loop: bool) -> AudioStream:
	var key := file + ("#loop" if loop else "")
	if _streams.has(key):
		return _streams[key]
	if not _reading.has(key):
		_reading[key] = true
		var path := ProjectSettings.globalize_path("res://content/sounds".path_join(file))
		var me := get_instance_id()
		WorkerThreadPool.add_task(func():
			var t0 := Time.get_ticks_usec()
			var st := AudioStreamWAV.load_from_file(path) if FileAccess.file_exists(path) else null
			if loop and st != null:
				var frame_bytes := (2 if st.stereo else 1) * 2
				st.loop_mode = AudioStreamWAV.LOOP_FORWARD
				st.loop_begin = 0
				st.loop_end = st.data.size() / frame_bytes
			load_us += Time.get_ticks_usec() - t0
			ZoneAudio._stream_in.call_deferred(me, key, st), false, "zone sound")
	return null


var _reading := {}


static func _stream_in(id: int, key: String, st: AudioStream) -> void:
	var za := instance_from_id(id) as ZoneAudio
	if za:
		za._streams[key] = st
		za._reading.erase(key)


func _pick(r) -> float:
	return _rng.randf_range(float(r[0]), float(r[1]))


static func _in_window(minute: float, start: int, end: int) -> bool:
	if start == 0 and end == 0:
		return true
	var a := (start / 100) * 60 + start % 100
	var b := (end / 100) * 60 + end % 100
	return (minute >= a and minute <= b) if a <= b else (minute >= a or minute <= b)


static func _weather_ok(w: int, raining: bool) -> bool:
	# 3 = fog: the 1.65 sky (sky_*.dat) has no fog weather of its own, so those beds stay quiet (mine)
	return w == 0 or (w == 1 and not raining) or (w == 2 and raining)


static func _inside(shapes: Array, x: float, y: float) -> bool:
	for sh in shapes:
		if sh.has("circle"):
			var c: Array = sh["circle"]
			if Vector2(x - c[0], y - c[1]).length() <= c[2]:
				return true
		elif sh.has("rect"):
			var r: Array = sh["rect"]
			if x >= minf(r[0], r[2]) and x <= maxf(r[0], r[2]) and y >= minf(r[1], r[3]) and y <= maxf(r[1], r[3]):
				return true
	return false


func debug_text() -> String:
	var playing := 0
	for c in get_children():
		if c is AudioStreamPlayer and c.playing:
			playing += 1
	return "audio: %d voices%s" % [playing, " + entry music" if _mp3 != null and _mp3.playing else ""]


# ---------------------------------------------------------------- remastered storms (claude 2026-10-30)
## The client's own thunder and wind files, timed to the remastered weather: thunder after each lightning flash (the
## nearer the strike, the sooner and louder), distant rumbles in a building storm with no flash yet, and wind gusts
## that come more often and louder as the storm grows. The zone's own random thunder is held back meanwhile.
const THUNDER := ["files/thunder1.wav", "files/thunder2.wav", "files/thunder3.wav", "files/thunder4.wav",
		"files/thunder5.wav", "files/thunder6.wav"]
var _gust_at := 0.0
var _rumble_at := 0.0


func _on_lightning(strength: float) -> void:
	if not is_processing() or not sky.remastered:
		return
	var near := _rng.randf()                       # 0 far off .. 1 overhead
	var delay := lerpf(3.5, 0.25, near)
	get_tree().create_timer(delay).timeout.connect(func():
		if is_instance_valid(self) and is_processing():
			_weather_shot(THUNDER[_rng.randi() % THUNDER.size()], lerpf(0.22, 0.7, near) * clampf(strength, 0.3, 1.0) * _loud(),
					_rng.randf_range(0.85, 1.05)))


## A far bolt over the horizon (SkySystem.far_lightning: a thunderstorm coming in from the west): its thunder long
## after, low and quiet.
func _on_far_lightning(strength: float, delay_s: float) -> void:
	if not is_processing() or not sky.remastered:
		return
	get_tree().create_timer(delay_s).timeout.connect(func():
		if is_instance_valid(self) and is_processing():
			_weather_shot(THUNDER[_rng.randi() % THUNDER.size()], 0.1 * clampf(strength, 0.2, 1.0) * SkySystem._t("lightning", 1.0),
					_rng.randf_range(0.72, 0.85)))


func _storm_sounds(delta: float) -> void:
	var storm := sky.storm
	var thunder := SkySystem._t("lightning", 1.0)
	# a storm building: now and then a far rumble (no flash: it is beyond the horizon) - with the world's weather,
	# only while a thunderstorm is on its way (its far bolts bring their own thunder)
	var building := storm > 0.35 and storm <= 0.6
	if not sky.wx.is_empty():
		building = float(sky.wx.get("next_bolt", 0.0)) > 0.3 and float(sky.wx.get("f", 0.0)) > 0.3 and float(sky.wx.get("bolt", 0.0)) < 0.3
	if building and thunder > 0.0:
		_rumble_at -= delta
		if _rumble_at <= 0.0:
			_rumble_at = _rng.randf_range(18.0, 45.0)
			_weather_shot(THUNDER[_rng.randi() % THUNDER.size()], 0.08 * thunder, _rng.randf_range(0.75, 0.9))
	# gusts: more and louder the harder it blows (a blustery clear day too - the wind, not the storm)
	var wind := SkySystem._t("storm_wind", 1.5)
	var blow := clampf((sky.wind_now - 1.3) / 3.0, 0.0, 1.0)
	if (storm > 0.3 or blow > 0.05) and wind > 0.0:
		var k := maxf(storm, blow)
		_gust_at -= delta
		if _gust_at <= 0.0:
			_gust_at = lerpf(14.0, 2.5, k) * _rng.randf_range(0.7, 1.3)
			_weather_shot("files/wind%02d.wav" % _rng.randi_range(1, 27), lerpf(0.04, 0.3, k) * minf(wind / 1.5, 1.5),
					_rng.randf_range(0.85, 1.1))


## A bolt to the ground (SkySystem.strike): its thunder as far behind the flash as sound takes to come that far (a
## third of a kilometre a second) - close, a splitting crack and then the roll; far, a long low rumble. Owner
## 2026-12-03: "loud, oppressive thunder".
func _on_strike(distance_m: float, strength: float) -> void:
	if not is_processing():
		return
	var delay := distance_m / 343.0
	var close := clampf(1.0 - (distance_m - 70.0) / 900.0, 0.0, 1.0)
	get_tree().create_timer(maxf(delay, 0.05)).timeout.connect(func():
		if not (is_instance_valid(self) and is_processing()):
			return
		if close > 0.15:
			_weather_shot("weather/thunder_crack%d.wav" % _rng.randi_range(1, 3), lerpf(0.35, 1.0, close) * _loud(),
					_rng.randf_range(0.92, 1.05), true)
		_weather_shot(THUNDER[_rng.randi() % THUNDER.size()], lerpf(0.3, 0.85, close) * clampf(strength, 0.5, 1.2) * _loud(),
				lerpf(0.78, 0.95, close), true))


func _loud() -> float:
	return SkySystem._t("thunder", 1.0)


# ---------------------------------------------------------------- the weather's own beds (owner 2026-12-03)
## "Stronger and louder sounding rain and wind effects": beds of rain and wind under the zone's own sounds, as hard as
## it rains and blows - a light rain's patter, a downpour's roar, the wind's low rush, a gale's or a blizzard's howl -
## eased in and out, the wind's swelling with its gusts. Made for the remaster (content/sounds/weather, synthesized);
## the zone's own rain sounds play on as they did.
const BEDS := {"rain_light": "weather/rain_light.wav", "rain_heavy": "weather/rain_heavy.wav",
		"wind_low": "weather/wind_low.wav", "wind_howl": "weather/wind_howl.wav"}
var _beds := {}                            # name -> AudioStreamPlayer
var _bed_vol := {}                         # name -> its volume now (linear)


func _weather_beds(delta: float) -> void:
	var want := {"rain_light": 0.0, "rain_heavy": 0.0, "wind_low": 0.0, "wind_howl": 0.0}
	if sky.remastered and not sky.dungeon:
		var rain := sky.rain_amount()                     # (the drops' share: squared already - a drizzle low)
		var heavy := smoothstep(0.3, 0.95, rain)
		want.rain_light = (smoothstep(0.0, 0.08, rain) * 0.55 * (1.0 - 0.55 * heavy)) if rain > 0.003 else 0.0
		want.rain_heavy = heavy * 0.95
		var w := sky.wind_now
		var snow := sky.snow_amount()
		want.wind_low = smoothstep(1.1, 3.2, w) * 0.7
		want.wind_howl = smoothstep(2.3, 4.6, w) * 0.75 + smoothstep(0.6, 1.0, snow) * smoothstep(1.8, 3.0, w) * 0.25
	var gain := SkySystem._t("weather_audio", 1.0)
	# under a roof (owner 2026-12-18: shelter): the rain and the wind heard through it - muffled, the wind much lower,
	# the rain a drumming on the roof
	_cover_k = move_toward(_cover_k, 1.0 if sky.has_method("is_sheltered") and sky.is_sheltered() else 0.0, delta / 0.8)
	want.rain_light *= 1.0 - 0.15 * _cover_k
	want.rain_heavy *= 1.0 - 0.3 * _cover_k
	want.wind_low *= 1.0 - 0.55 * _cover_k
	want.wind_howl *= 1.0 - 0.65 * _cover_k
	_bed_bus()
	if _lowpass:
		_lowpass.cutoff_hz = lerpf(20000.0, 900.0, pow(_cover_k, 0.6))
	for n in want:
		var v := float(_bed_vol.get(n, 0.0))
		v = move_toward(v, float(want[n]) * gain, delta / 2.5)
		_bed_vol[n] = v
		var p: AudioStreamPlayer = _beds.get(n)
		if v <= 0.002:
			if p and p.playing:
				p.stop()
			continue
		if p == null:
			var st := _stream(String(BEDS[n]), true)
			if st == null:
				continue                                   # (being read: next frame)
			p = AudioStreamPlayer.new()
			p.stream = st
			p.bus = "WeatherBeds" if AudioServer.get_bus_index("WeatherBeds") >= 0 else "Ambient"
			add_child(p)
			_beds[n] = p
		if not p.playing:
			p.play(_rng.randf_range(0.0, 6.0))
		p.volume_db = linear_to_db(maxf(v, 0.0001))


var _cover_k := 0.0
var _lowpass: AudioEffectLowPassFilter


## The rain and wind beds' own bus (into Ambient), with the low-pass a roof over you closes.
func _bed_bus() -> void:
	if _lowpass:
		return
	var i := AudioServer.get_bus_index("WeatherBeds")
	if i < 0:
		AudioServer.add_bus()
		i = AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, "WeatherBeds")
		AudioServer.set_bus_send(i, "Ambient")
	for k in AudioServer.get_bus_effect_count(i):
		if AudioServer.get_bus_effect(i, k) is AudioEffectLowPassFilter:
			_lowpass = AudioServer.get_bus_effect(i, k)
			return
	_lowpass = AudioEffectLowPassFilter.new()
	_lowpass.cutoff_hz = 20000.0
	AudioServer.add_bus_effect(i, _lowpass)


func _weather_shot(file: String, volume: float, pitch: float, centred := false) -> void:
	var st := _stream(file, false)
	if st == null:
		if _reading.has(file):                     # being read: the gust or the thunder a moment late, not lost
			get_tree().create_timer(0.1).timeout.connect(_weather_shot.bind(file, volume, pitch, centred))
		return
	var player := AudioStreamPlayer.new()
	player.stream = st
	player.pitch_scale = pitch
	player.volume_db = linear_to_db(maxf(volume, 0.0001))
	player.bus = "Ambient" if centred else "Ambient_pan%d" % _rng.randi_range(1, PAN_STEPS - 2)
	add_child(player)
	player.finished.connect(player.queue_free)
	player.play()
