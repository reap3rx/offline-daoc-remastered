extends Node
## Debug (claude 2026-12-04, quest conversations): the story dialogue pages offline, fed the server's #DLG lines for The
## Roane Wife's new conversation (an offer, a talk with a reply already asked, a decision, a scene, an answer with what
## to do now), each photographed; then what the pad's B does on the page.
##   Godot --path <client> -- --zone=200 --probe=dlg_shots --mute --no-npcs
var v: Node
var n := 0
const OUT := "E:/Offline DAOC 036c/playable-v0.36c/claude-work/qa/qr1/shots"


func _shot(tag: String) -> void:
	for i in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	n += 1
	get_viewport().get_texture().get_image().save_png("%s/%02d_%s.png" % [OUT, n, tag])
	print("[dlg] shot %s" % tag)


func _send(d: Dictionary) -> void:
	preload("res://game/ui/parchment_page.gd").of(v.ui).story(JSON.stringify(d))
	await get_tree().create_timer(0.6).timeout


func _q(goal := "") -> Dictionary:
	return {"id": "roane", "title": "The Roane Wife", "level": 14, "group": false,
			"summary": "Fergal hid his selkie wife's skin to keep her. She found it and went back to the sea - and now the roane are being hunted.",
			"goal": goal}


func _ready() -> void:
	get_tree().create_timer(120.0).timeout.connect(func(): print("[dlg] timed out"); get_tree().quit())
	v = get_parent()
	DirAccess.make_dir_recursive_absolute(OUT)
	await get_tree().create_timer(12.0).timeout
	get_window().size = Vector2i(1600, 900)
	v.sky.set_hour(13.0)
	v.ui.set_style("modern", false)
	await get_tree().create_timer(1.0).timeout
	await _send({"oid": 1, "name": "Fergal the Fisher", "kind": "offer", "reply_to": "#r roane offer gone", "quest": _q(),
			"text": "A month ago the roof leaked, and she climbed up to mend it and found the chest I'd hidden in the thatch. She went back to the sea that same night.\n\nAnd now there's talk on the jetty that the roane on the east shore are being hunted for their skins. If she's out there among them...",
			"rewards": {"xp": 41200, "copper": 1078, "marks": 13, "items": [], "choice": [], "endings": 2},
			"replies": [{"i": 0, "text": "Who would hunt them?", "role": "go", "asked": true},
				{"i": 1, "text": "Where is the east shore?", "role": "go", "asked": false},
				{"i": 2, "text": "I'll find her.", "role": "accept", "asked": false},
				{"i": 3, "text": "Let me think about it.", "role": "leave", "asked": false}]})
	await _shot("offer")
	var page = preload("res://game/ui/parchment_page.gd").of(v.ui)
	var f = get_viewport().gui_get_focus_owner()
	print("[dlg] focus %s actions %s" % [str(f), str(f.call("pad_actions") if f and f.has_method("pad_actions") else "-")])
	await _send({"oid": 2, "name": "Aoibhe", "kind": "talk", "reply_to": "#r roane s1 roof", "quest": _q("Talk to Aoibhe by the nets"),
			"text": "Tell her the roof's fixed. Da fixed it the next morning. Tell her she can come home and it won't ever leak on her again.",
			"replies": [{"i": 0, "text": "I'll tell her.", "role": "done", "asked": false},
				{"i": 1, "text": "Where did she go?", "role": "go", "asked": true}]})
	await _shot("talk")
	await _send({"oid": 3, "name": "Muirne of the Roane", "kind": "choice", "reply_to": "#r roane s6 skin", "quest": _q("Free Muirne"),
			"text": "(She takes the grey-and-silver skin and holds it against her like a child.)\n\nMy own skin, in my own hands. Then the choice is mine at last.\n\nI could go home - with my skin kept where I can reach it, and stay because I choose to. Fergal would have to live knowing I might leave.\n\nOr I take Aoibhe into the sea. She's half roane; she'd learn the water in a summer. Fergal would keep the house, and the boat, and an empty bed.\n\nTell me what you'd do. I've only ever been told.",
			"replies": [{"i": 0, "text": "Go home, with your skin in your own keeping.", "role": "choose", "asked": false},
				{"i": 1, "text": "Take Aoibhe into the sea with you.", "role": "choose", "asked": false},
				{"i": 2, "text": "It's your choice, not mine.", "role": "go", "asked": false},
				{"i": 3, "text": "She said the roof's fixed, and it won't leak on you again - and that she misses you, every single day, and keeps looking at the water.", "role": "go", "asked": false}]})
	await _shot("choice")
	await _send({"oid": 0, "name": "The Roane Wife", "kind": "scene", "quest": _q("Speak with the wounded roane on the shore"),
			"text": "The seals in the shallows lie too still, watching the land. On the rocks, the dark marks of something dragged down to the water and back up again.\n\nAt the edge of the water a woman sits with her arm bound in kelp, a seal's grey cloak over her shoulders. She is watching you."})
	await _shot("scene")
	await _send({"oid": 2, "name": "Aoibhe", "kind": "talk", "quest": _q("Go to the east shore where the roane lie out"),
			"text": "Go east, past the reeds. That's where the seals are. Find her before the bad men do.", "options": []})
	await _shot("answer")
	# B on the page: the pad's action for B on the focused element
	f = get_viewport().gui_get_focus_owner()
	var acts = f.call("pad_actions") if f and f.has_method("pad_actions") else []
	var b_closes := false
	for a in acts:
		if String(a[0]) == "b" and a.size() > 2 and (a[2] as Callable).is_valid():
			(a[2] as Callable).call()
			b_closes = true
	await get_tree().create_timer(0.4).timeout
	print("[dlg] B callable %s page open after B %s" % [str(b_closes), str(page.is_open())])
	print("[dlg] done %d" % n)
	get_tree().quit()
