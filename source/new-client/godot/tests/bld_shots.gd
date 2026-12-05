extends Node
## Debug (claude 2026-12-04, the strongholds' buildings - zone_additions.json): each building the zone has had added,
## seen from three sides and from above, at midday in clear weather.
##   Godot --path new-client/godot -- --zone=106 --probe=bld_shots --mute --no-npcs [--out=<folder>]
var v: Node


func _ready() -> void:
	get_tree().create_timer(240.0).timeout.connect(func(): print("[bld] timed out"); get_tree().quit())
	v = get_parent()
	var args: Dictionary = v.args
	var out := String(args.get("out", "E:/Offline DAOC 036c/playable-v0.36c/claude-work/qa/bldshots"))
	DirAccess.make_dir_recursive_absolute(out)
	await get_tree().create_timer(10.0).timeout
	get_window().size = Vector2i(1280, 720)
	for n in ["hud", "ui"]:
		if v.get(n):
			v.get(n).visible = false
	v.sky.set_hour(13.0)
	v.sky.wx_forced = 0                                   # (clear, summer, no snow lying: the buildings, not the weather)
	v.sky.season_forced = 1
	v.sky.snow_forced = 0.0
	v.sky.storm_forced = 0.0
	await get_tree().create_timer(4.0).timeout
	v.player.visible = false
	var cam := Camera3D.new()
	cam.fov = 60.0
	cam.far = 3000.0
	v.add_child(cam)
	cam.make_current()
	var zone = v.zone
	var k := 0
	for f in zone.info.fixtures:
		if String(f.get("source", "")) != "added":
			continue
		k += 1
		var at := Vector3(f.pos[0], f.pos[1], f.pos[2])
		var r: float = float(zone.model_radius.get(int(f.m), 15.0)) * float(f.scale)
		print("[bld] %d %s at %s r %.1f yaw %.0f" % [k, f.name, at, r, float(f.yaw)])
		var d := maxf(r * 2.2, 28.0)
		var views := [[25.0, 0.3], [145.0, 0.3], [265.0, 0.3], [60.0, 1.1]]
		for i in views.size():
			var a := deg_to_rad(float(views[i][0]))
			var p := at + Vector3(sin(a) * d, 0.0, cos(a) * d)
			var g: float = zone.height_at(p.x, p.z)
			p.y = maxf(g + 1.8, at.y + d * float(views[i][1]))
			cam.global_position = p
			cam.look_at(at + Vector3(0, minf(r * 0.3, 6.0), 0))
			await get_tree().create_timer(2.5).timeout
			get_viewport().get_texture().get_image().save_png("%s/z%03d_b%d_v%d.png" % [out, int(zone.info.id), k, i])
	print("[bld] done %d" % k)
	get_tree().quit()
