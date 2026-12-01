extends Node
## Debug (claude 2026-11-30, sun shafts in storms - owner: "in bad weather they can be blinding"): the same spot facing
## the sun under each kind of weather, with how much of the sun comes through (SkySystem.sun_open) and the light's
## numbers. PNGs into --out.
##   Godot --path new-client/godot -- --zone=200 --probe=sun_shots --mute --no-npcs [--spot=x,z] [--out=<folder>]
var v: Node
var cam: Camera3D


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ready() -> void:
	get_tree().create_timer(600.0).timeout.connect(func(): print("[sun] timed out"); get_tree().quit())
	v = get_parent()
	var args: Dictionary = v.args
	var out := String(args.get("out", "E:/Offline DAOC 036c/claude-work/sun/shots"))
	DirAccess.make_dir_recursive_absolute(out)
	await get_tree().create_timer(12.0).timeout
	get_window().size = Vector2i(960, 540)
	for n in ["hud", "ui"]:
		if v.get(n):
			v.get(n).visible = false
	var sky = v.sky
	var base: Vector3 = v.player.global_position
	if args.has("spot"):
		var xz := String(args["spot"]).split(",")
		base = Vector3(float(xz[0]), 0.0, float(xz[1]))
		base.y = v.zone.height_at(base.x, base.z)
		v.player.global_position = base
	v.player.visible = false
	cam = Camera3D.new()
	cam.near = 0.05
	cam.far = 6000.0
	cam.fov = 70.0
	v.add_child(cam)
	cam.make_current()
	cam.global_position = base + Vector3(0, 1.8, 0)
	print("[sun] remastered %s" % sky.remastered)
	sky.season_forced = 1
	sky.snow_forced = 0.0
	for c in [["clear", 0], ["fair", 1], ["overcast", 2], ["mist", 3], ["rain", 6], ["thunder", 7]]:
		sky.wx_forced = int(c[1])
		sky.set_hour(float(v.args.get("hour", "12.0")))
		sky._wx_left = 0.0
		await _frames(30)
		for k in (3 if c[0] in ["fair", "clear"] else 1):
			sky._cloud_clock += 400.0 * k                # (the wind moved the clouds on: another moment)
			sky.sun_open = sky._cloud_transmit(sky.sun.global_basis.z)
			await get_tree().create_timer(4.0).timeout
			var d: Vector3 = sky.sun.global_basis.z
			cam.look_at(cam.global_position + Vector3(d.x, 0.12, d.z))
			await _frames(20)
			var name := "%s_%d" % [c[0], k]
			get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
			print("[sun] %-12s sun_open %.2f  sun %.2f  fog light %.2f  aniso %.2f  ambient %.2f  shadows %.2f" % [name, sky.sun_open,
					sky.sun.light_energy, sky.sun.light_volumetric_fog_energy, sky.environment.volumetric_fog_anisotropy,
					sky.environment.ambient_light_energy, sky.sun.shadow_opacity])
	# cloud shadows from above: fair weather, the sun behind, the land below - three moments as the clouds drift
	sky.wx_forced = 1
	sky.set_hour(float(v.args.get("hour", "12.0")))
	await _frames(20)
	for k in 3:
		sky._cloud_clock += 6.0
		await get_tree().create_timer(1.5).timeout
		var d: Vector3 = sky.sun.global_basis.z
		cam.global_position = base + Vector3(0, 70.0 + 120.0 * k, 0)
		cam.look_at(cam.global_position + Vector3(-d.x, -0.45 - 0.5 * k, -d.z))
		await _frames(20)
		get_viewport().get_texture().get_image().save_png("%s/patches_%d.png" % [out, k])
		print("[sun] patches_%d sun_open %.2f sun_sky %.2f" % [k, sky.sun_open, sky.sun_sky])
		if sky._cs_vp:
			var im: Image = sky._cs_vp.get_texture().get_image()
			im.save_png("%s/csmap_%d.png" % [out, k])
			var lo := 0
			for yy in range(0, im.get_height(), 4):
				for xx in range(0, im.get_width(), 4):
					if im.get_pixel(xx, yy).r < 0.5:
						lo += 1
			print("[sun] map shaded share %.2f  global %s" % [lo / float((im.get_width() / 4) * (im.get_height() / 4)), RenderingServer.global_shader_parameter_get("cloud_shadow_map")])
	print("[sun] done")
	get_tree().quit()
