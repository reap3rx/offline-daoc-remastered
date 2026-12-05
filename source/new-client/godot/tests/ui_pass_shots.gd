extends Node
## Debug (claude 2026-12-04, the UI pass: parchment everywhere, bag places, the tabbed chat, the trackers): the modern
## interface offline with made-up zone, event and chat lines, each window opened and photographed.
##   Godot --path new-client/godot -- --zone=200 --probe=ui_pass_shots --mute --no-npcs [--out=<folder>]
var v: Node
var out := ""
var n := 0


func _shot(tag: String) -> void:
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	n += 1
	get_viewport().get_texture().get_image().save_png("%s/%02d_%s.png" % [out, n, tag])
	print("[ui] shot %s" % tag)


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _ready() -> void:
	get_tree().create_timer(200.0).timeout.connect(func(): print("[ui] timed out"); get_tree().quit())
	v = get_parent()
	out = String(v.args.get("out", "E:/Offline DAOC 036c/playable-v0.36c/claude-work/qa/uishots"))
	DirAccess.make_dir_recursive_absolute(out)
	await _wait(12.0)
	get_window().size = Vector2i(1600, 900)
	v.sky.set_hour(13.0)
	v.sky.wx_forced = 0
	await _wait(2.0)
	var ui = v.ui
	if ui.map_window:
		ui.map_window.visible = false
	ui.set_style("modern", false)
	await _wait(1.0)
	var ET := preload("res://game/ui/event_tracker.gd")
	ET.receive_zone("Lough Derg|Wild|1.25|0.2|14")
	ET.receive_rep('{"zone":"Lough Derg","factions":[{"name":"Fomorian Raiders","rank":"Familiar","points":120,"lo":100,"hi":400}]}')
	ET.receive(JSON.stringify([
		{"id": "a", "title": "The Siabra Raid", "stage": "Hold the crossing", "kind": "defend",
				"objective": "Keep the Siabra raiders from burning the ferry houses on the eastern bank of the lough", "line": "Raiders slain 14 / 30",
				"progress": 0.46, "time_left": 312, "x": 10, "y": 10, "r": 60, "zone": 200, "levels": [20, 26], "near": true, "state": "active"},
		{"id": "b", "title": "Bloated Spiders", "zone": 200, "x": 400, "y": -200, "state": "active", "levels": [22, 28]},
		{"id": "c", "hint": "Something is stirring in the reeds", "zone": 200, "x": -300, "y": 220, "state": "dormant"},
		{"id": "d", "hint": "A ferryman asks for help", "giver": "Ferryman Aed", "zone": 200, "x": 90, "y": 500, "state": "giver"}]))
	for i in 3:
		ui.message("Brannoc says, \"We should move on before dark.\"", "say")
		ui.message("[Zone] Kael: anyone near the lough?", "zone")
		ui.message("You hit the siabra raider for 42 damage!", "combat")
		ui.message("You get 1 silver, 12 copper.", "loot")
		ui.message("Welcome to Lough Derg.", "system")
	await _wait(2.0)
	await _shot("hud")
	# the bags with places bought
	PlayerData.bag_extra = 20
	PlayerData.inventory_changed.emit()
	ui.toggle_bags()
	await _wait(1.0)
	print("[ui] bags size %s cells %d visible %d" % [str(ui.bags.size), ui.bags._cells.size(),
			ui.bags._cells.filter(func(c): return c.visible).size()])
	await _shot("bags")
	ui.toggle_bags()
	PlayerData.bag_extra = 0
	PlayerData.inventory_changed.emit()
	# the chat's tabs: the combat tab pulled out, then back
	ui.chat._show_tab("combat")
	await _shot("chat_combat_tab")
	ui.chat.pull_out("combat")
	await _wait(0.5)
	await _shot("chat_pulled_out")
	ui.chat_combat.put_back("combat")
	ui.chat._show_tab("general")
	ui.chat.set_text_k(1.3)
	await _shot("chat_bigger")
	ui.chat.set_text_k(1.0)
	# an item's menu (the controller's Y), the companion's selling window, a question
	var slot := -1
	for s in range(40, 80):
		if not PlayerData.item_at(s).is_empty():
			slot = s
			break
	if slot >= 0:
		Pad.item_menu(slot)
		await _wait(0.5)
		await _shot("item_menu")
		ui.social_menu.close()
	var items: Array = []
	for s in range(40, 80):
		if not PlayerData.item_at(s).is_empty():
			items.append({"slot": s, "pays": 137 * (s - 30)})
	ui.open_companion_sell({"name": "Brannoc", "fee": 10, "items": items})
	await _wait(0.5)
	await _shot("companion_sell")
	ui.companion_sell.hide_window()
	UiArt.confirm(ui.root, "DROP", "Drop the rusty dagger?", "DROP", "KEEP", func(): pass)
	await _wait(0.4)
	await _shot("confirm")
	for c in ui.root.get_children():
		if c is ColorRect and c.is_in_group("ui_modal"):
			c.queue_free()
	# options: UI TRANSPARENCY, then the chat at 40%
	ui.options.show_window()
	ui.options.show_page("opacity")
	await _wait(0.5)
	await _shot("options_opacity")
	ui.options.hide_window()
	preload("res://game/ui/ui_opacity.gd").set_value("chat", 0.4, get_tree())
	preload("res://game/ui/ui_opacity.gd").set_value("events", 0.6, get_tree())
	await _shot("faded")
	preload("res://game/ui/ui_opacity.gd").set_value("chat", 1.0, get_tree())
	preload("res://game/ui/ui_opacity.gd").set_value("events", 1.0, get_tree())
	if ui.quiver:
		ui.quiver.show_window()
		await _shot("quiver")
	print("[ui] done %d" % n)
	get_tree().quit()
