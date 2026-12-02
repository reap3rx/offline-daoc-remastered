extends Node
## Debug (claude 2026-12-02, the bugs doc's items): the changed scripts load; tooltips are solid on the default theme;
## a Hardcore death's end gives the body back (dead cleared, the death window shut, no hidden "ui_modal" left).
##   Godot --path new-client/godot res://game/zone_viewer.tscn -- --zone=200 --probe=r17_check --mute --no-npcs
var v: Node


func _ready() -> void:
	get_tree().create_timer(120.0).timeout.connect(func(): print("[shot] timed out"); get_tree().quit())
	v = get_parent()
	for path in ["res://game/ui/hc_ui.gd", "res://game/pregame.gd", "res://game/ui/ui_art.gd", "res://game/ui/game_ui.gd"]:
		var s = load(path)
		print("[shot] load %s: %s" % [path, s != null and (s as Script).can_instantiate()])
	await get_tree().create_timer(8.0).timeout
	var sb = ThemeDB.get_default_theme().get_stylebox("panel", "TooltipPanel")
	print("[shot] tooltip panel: %s alpha %.2f" % [sb.get_class(), (sb as StyleBoxFlat).bg_color.a if sb is StyleBoxFlat else -1.0])
	var p = v.get("player")
	p.die()
	var stray := Control.new()
	stray.visible = false
	stray.add_to_group("ui_modal")
	add_child(stray)
	var hc = load("res://game/ui/hc_ui.gd")
	hc.handle(self, "#HCDEATH|120|0|a wolf")
	await get_tree().process_frame
	hc.handle(self, "#HCDEATH|0")
	await get_tree().process_frame
	print("[shot] after #HCDEATH|0: dead=%s stray_modal=%s" % [p.dead, stray.is_in_group("ui_modal")])
	p.die()
	hc.handle(self, "#HCGHOST|1|7|Tester")
	await get_tree().process_frame
	print("[shot] after #HCGHOST|1: dead=%s ghost=%s" % [p.dead, p.get("ghost")])
	await get_tree().create_timer(3.5).timeout
	print("[shot] done")
	get_tree().quit()
