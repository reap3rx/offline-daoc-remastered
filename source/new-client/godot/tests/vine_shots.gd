extends Node
## Debug (claude 2026-11-30, "blocky spell effects"): the vine wrap and thorn wrap roots on a figure, seen near and
## far (the far view used the textures' small blurred copies, where the cut-out cards turned into dark squares).
##   Godot --path new-client/godot -- --zone=200 --probe=vine_shots --mute --no-npcs [--spot=x,z] [--out=<folder>]
var v: Node


func _ready() -> void:
	get_tree().create_timer(300.0).timeout.connect(func(): print("[vine] timed out"); get_tree().quit())
	v = get_parent()
	var args: Dictionary = v.args
	var out := String(args.get("out", "E:/Offline DAOC 036c/claude-work/sun/vine"))
	DirAccess.make_dir_recursive_absolute(out)
	await get_tree().create_timer(10.0).timeout
	get_window().size = Vector2i(960, 540)
	for n in ["hud", "ui"]:
		if v.get(n):
			v.get(n).visible = false
	v.sky.set_hour(13.0)
	v.sky.wx_forced = 3                                   # (mist: as the owner's picture)
	var base: Vector3 = v.player.global_position
	if args.has("spot"):
		var xz := String(args["spot"]).split(",")
		base = Vector3(float(xz[0]), 0.0, float(xz[1]))
	base.y = v.zone.height_at(base.x, base.z)
	v.player.visible = false
	var cam := Camera3D.new()
	cam.fov = 60.0
	v.add_child(cam)
	cam.make_current()
	var figs := []
	for i in 2:
		var f := Fig3Figure.new()
		v.add_child(f)
		f.load_figure("cel_f")
		f.apply({"hair": 1, "face": 0})
		var p := base + Vector3(-1.2 + 2.4 * i, 0, 0)
		p.y = v.zone.height_at(p.x, p.z)
		f.global_position = p
		figs.append(f)
	SpellFx.prefetch(263)
	SpellFx.prefetch(249)
	await get_tree().create_timer(6.0).timeout
	for d in [4.0, 12.0, 25.0]:
		cam.global_position = base + Vector3(0, 1.6 + d * 0.08, d)
		cam.look_at(base + Vector3(0, 1.0, 0))
		var a = SpellFx.play(263, figs[0], 1.8, true)
		var b = SpellFx.play(249, figs[1], 1.8, true)
		print("[vine] played: %s %s" % [a, b])
		await get_tree().create_timer(1.2).timeout
		get_viewport().get_texture().get_image().save_png("%s/vine_%02d.png" % [out, int(d)])
		print("[vine] shot at %.0f m" % d)
	print("[vine] done")
	get_tree().quit()
