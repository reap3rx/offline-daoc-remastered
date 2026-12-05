extends Node
## Debug (claude 2026-12-04): the rain's splashes at night, photographed.
##   Godot --path new-client/godot -- --zone=200 --probe=rain_shot --mute
func _ready() -> void:
	get_tree().create_timer(90.0).timeout.connect(func(): get_tree().quit())
	var v := get_parent()
	var out := "E:/Offline DAOC 036c/playable-v0.36c/claude-work/qa/minishots"
	await get_tree().create_timer(14.0).timeout
	get_window().size = Vector2i(1600, 900)
	v.sky.set_hour(23.0)
	v.sky.wx_forced = 7
	await get_tree().create_timer(10.0).timeout
	var sp = v.sky.get("_splash")
	if sp != null:
		var mm: MultiMesh = sp._mm[0]
		var p: Vector3 = mm.get_instance_transform(0).origin
		print("[rain] emitting %s shown %d first at %s player %s ground %.2f" % [str(sp.emitting), mm.visible_instance_count, str(p),
				str(v.player.global_position), float(v.zone.height_at(p.x, p.z)) if v.get("zone") else -1.0])
	for i in 3:
		for k in 8:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/rain_night_%d.png" % [out, i])
	print("[rain] done")
	get_tree().quit()
