extends Node
## Debug (claude 2026-11-30, the housing lands' maps): the map window in a housing zone, whole and zoomed in, and its
## dropdown's entries.  Godot --path new-client/godot -- --zone=261 --probe=map_shot --mute --no-npcs [--out=<folder>]
var v: Node


func _ready() -> void:
	get_tree().create_timer(200.0).timeout.connect(func(): print("[map] timed out"); get_tree().quit())
	v = get_parent()
	var out := String(v.args.get("out", "E:/Offline DAOC 036c/claude-work/sun/map"))
	DirAccess.make_dir_recursive_absolute(out)
	await get_tree().create_timer(12.0).timeout
	get_window().size = Vector2i(1600, 900)
	var ui = v.get("ui")
	var mw = ui.map_window if ui else null
	if mw == null:
		print("[map] no map window")
		get_tree().quit()
		return
	mw.visible = true
	mw.set_wide(true, ui.area())
	await get_tree().create_timer(2.0).timeout
	var names := []
	for i in mw._pick.item_count:
		names.append(mw._pick.get_item_text(i))
	print("[map] dropdown: ", ", ".join(names))
	print("[map] shown: ", mw.shown, " title ", mw._title.text)
	get_viewport().get_texture().get_image().save_png(out + "/map_whole.png")
	mw._view.zoom = 3.0
	await get_tree().create_timer(2.0).timeout
	get_viewport().get_texture().get_image().save_png(out + "/map_zoom.png")
	print("[map] done")
	get_tree().quit()
