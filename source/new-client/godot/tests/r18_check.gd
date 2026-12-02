extends Node
## Debug (claude 2026-12-02, r18): the changed scripts load; the snow map is built and handed to the shaders (a forced
## snow, then a thaw eased); the sun behind a ridge; the tree and terrain shaders compile (errors show in the log).
##   Godot --path new-client/godot res://game/zone_viewer.tscn -- --zone=200 --probe=r18_check --mute --no-npcs
const WeatherModel := preload("res://game/weather_model.gd")
var v: Node


func _ready() -> void:
	get_tree().create_timer(150.0).timeout.connect(func(): print("[shot] timed out"); get_tree().quit())
	v = get_parent()
	for path in ["res://game/sky_system.gd", "res://game/weather_model.gd", "res://game/nif_materials.gd",
			"res://game/net/server.gd", "res://game/net/server_world.gd", "res://game/ui/journal_window.gd",
			"res://game/ui/parchment_skin.gd"]:
		var s = load(path)
		print("[shot] load %s: %s" % [path, s != null and (s as Script).can_instantiate()])
	for path in ["res://game/terrain.gdshader", "res://game/tree_far.gdshader", "res://game/tree_leaves.gdshader"]:
		var sh = load(path)
		print("[shot] shader %s: %s" % [path, sh != null])
	await get_tree().create_timer(10.0).timeout
	var sky = v.get("sky")
	print("[shot] snow map rect %s, max %.3f, local %.3f" % [RenderingServer.global_shader_parameter_get("snow_map"), sky.get("_sm_max"), sky.snow_cover])
	var t0 := Time.get_ticks_usec()
	var a: float = WeatherModel.snow_cover(200, 100000.0, Time.get_unix_time_from_system())
	print("[shot] snow_cover(200) %.3f in %d us (first)" % [a, Time.get_ticks_usec() - t0])
	t0 = Time.get_ticks_usec()
	for i in 40:
		WeatherModel.snow_cover(200, 100000.0 + i * 8000.0, Time.get_unix_time_from_system())
	print("[shot] 40 more in %d us" % (Time.get_ticks_usec() - t0))
	sky.snow_forced = 0.8
	await get_tree().create_timer(1.5).timeout
	print("[shot] forced 0.8: max %.3f global %.3f" % [sky.get("_sm_max"), RenderingServer.global_shader_parameter_get("snow_cover")])
	sky.snow_forced = -1.0
	await get_tree().create_timer(3.0).timeout
	print("[shot] released: max %.3f (easing back)" % sky.get("_sm_max"))
	print("[shot] ridge k %.2f" % sky._sun_over_ridge(Vector3(0.9, 0.02, 0.1).normalized()))
	# the torch key (Ctrl+T) against an action-combat button bound to T (matched with modifiers ignored)
	var kb = Keybinds
	var saved = (kb.bindings.get("ac_style", []) as Array).duplicate()
	var saved_t = (kb.bindings.get("torch", []) as Array).duplicate()
	kb.bindings["ac_style"] = ["T"]
	kb.bindings["torch"] = ["Ctrl+T"]
	kb._apply()
	var e := InputEventKey.new()
	e.keycode = KEY_T
	e.physical_keycode = KEY_T
	e.ctrl_pressed = true
	e.pressed = true
	var plain := InputEventKey.new()
	plain.keycode = KEY_T
	plain.physical_keycode = KEY_T
	plain.pressed = true
	print("[shot] Ctrl+T: ac_style matches %s (want false), torch pressed %s (want true); plain T: ac_style %s (want true)" % [
			kb.matches(e, "ac_style"), kb.pressed(e, "torch"), kb.matches(plain, "ac_style")])
	kb.bindings["ac_style"] = saved
	kb.bindings["torch"] = saved_t
	kb._apply()
	print("[shot] done")
	get_tree().quit()
