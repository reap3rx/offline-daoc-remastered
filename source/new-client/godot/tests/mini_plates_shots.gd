extends Node
## Debug (claude 2026-12-04, mini friendly nameplates): offline, the people near you made your realm's and hurt by
## steps, photographed with the full friendly plates and with the mini ones in three set-ups, then the options page.
## The settings file is not written: the plates' options are set in memory only.
##   Godot --path new-client/godot -- --zone=200 --probe=mini_plates_shots --mute [--out=<folder>]
const HP := preload("res://game/npcs/health_plates.gd")
var v: Node
var out := ""
var n := 0


func _shot(tag: String) -> void:
	for i in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	n += 1
	get_viewport().get_texture().get_image().save_png("%s/%02d_%s.png" % [out, n, tag])
	print("[mini] shot %s" % tag)


func _plate_opts(o: Dictionary) -> void:
	var base := {"show": 2, "friendly": true, "health_text": 0, "scale": 1.0, "stack": true, "cast_bar": true, "lines": true,
			"line_px": 4.0, "friendly_mini": false, "mini_stack": false, "mini_width": 56.0, "mini_thick": 4.0,
			"mini_name": false, "mini_pct": false}
	base.merge(o, true)
	HP._opts = base
	HP._opts_at = Time.get_ticks_msec() / 1000.0 + 100000.0        # (never read from the file again in this run)


func _ready() -> void:
	get_tree().create_timer(170.0).timeout.connect(func(): print("[mini] timed out"); get_tree().quit())
	v = get_parent()
	out = String(v.args.get("out", "E:/Offline DAOC 036c/playable-v0.36c/claude-work/qa/minishots"))
	DirAccess.make_dir_recursive_absolute(out)
	await get_tree().create_timer(14.0).timeout
	get_window().size = Vector2i(1600, 900)
	v.sky.set_hour(13.0)
	v.sky.wx_forced = 0
	var m = v.npcs
	var near: Array = []
	for i in m.active:
		var npc = m.active[i]
		if is_instance_valid(npc) and npc.state.alive and npc.global_position.distance_to(v.player.global_position) < 38.0:
			near.append(npc)
	print("[mini] %d people within 38 m (of %d shown)" % [near.size(), m.active.size()])
	var steps := [1.0, 0.85, 0.6, 0.45, 0.3, 0.2, 0.1, 0.7, 0.5, 0.05]
	for k in near.size():
		near[k].spawn["realm"] = PlayerData.realm_id()
		near[k].state.health = steps[k % steps.size()]
		near[k].state.fighting = true
	_plate_opts({})
	await _shot("friendly_full")
	_plate_opts({"friendly_mini": true})
	await _shot("mini_bare")
	_plate_opts({"friendly_mini": true, "mini_name": true, "mini_pct": true})
	await _shot("mini_names_percent")
	_plate_opts({"friendly_mini": true, "mini_pct": true, "mini_width": 100.0, "mini_thick": 9.0, "mini_stack": true})
	await _shot("mini_long_thick_stacked")
	if not near.is_empty():
		if m.has_method("select"):
			m.select(near[0])
		await _shot("mini_with_a_target")
	# the rain's splashes on the ground (thunder: the hardest rain)
	v.sky.wx_forced = 7
	await get_tree().create_timer(9.0).timeout
	var sp = v.sky.get("_splash")
	if sp != null:
		print("[mini] splashes emitting %s ratio %.2f shown %d" % [str(sp.emitting), float(sp.amount_ratio),
				int((sp._mm[0] as MultiMesh).visible_instance_count)])
	await _shot("rain_splashes")
	v.sky.wx_forced = 0
	_plate_opts({"friendly_mini": true})
	v.ui.options.show_window()
	v.ui.options.show_page("interface")
	await get_tree().create_timer(0.6).timeout
	await _shot("options")
	v.ui.options.show_page("video")
	await get_tree().create_timer(0.6).timeout
	await _shot("options_video")
	print("[mini] done %d" % n)
	get_tree().quit()
