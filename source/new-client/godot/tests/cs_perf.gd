extends Node
## Debug (claude 2026-11-30): frame time with the cloud shadows on and off, the same view held still (fair weather).
##   Godot --path new-client/godot -- --zone=200 --probe=cs_perf --mute --no-npcs
var v: Node


func _ms(n: int) -> float:
	var t0 := Time.get_ticks_usec()
	for i in n:
		await get_tree().process_frame
	return (Time.get_ticks_usec() - t0) / 1000.0 / n


func _ready() -> void:
	get_tree().create_timer(300.0).timeout.connect(func(): print("[shot] timed out"); get_tree().quit())
	v = get_parent()
	await get_tree().create_timer(12.0).timeout
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	v.sky.wx_forced = 1
	v.sky.set_hour(12.0)
	await _ms(120)
	for round in 2:
		for on in [1.0, 0.0]:
			SkySystem.opts["cloud_shadows"] = on
			await _ms(60)
			print("[shot] cloud shadows %s: %.2f ms a frame" % ["on" if on > 0.5 else "off", await _ms(300)])
	get_tree().quit()
