extends Node
## Probe (claude 2026-12-04, the quest dialogue pilot): The Roane Wife end to end on the TEST server and database, through
## its conversations - each page the server sends read back (what kind, which replies) and photographed, each reply
## picked as a player would (the testing commands: /storyquest talk / say / goto / click / done). Both endings: home, then
## from Muirne again, the sea. The TEST database only.
const OUT := "E:/Offline DAOC 036c/playable-v0.36c/claude-work/qa/qr1/live"
var _f: FileAccess
var _msgs: Array = []
var v: Node
var page: Node
var n := 0
var fails := 0


func _log(s: String) -> void:
	print("[qr] ", s)
	_f.store_line(s)
	_f.flush()


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _cmd(c: String, wait := 1.5) -> Array:
	var k := _msgs.size()
	Server.command(c)
	await _wait(wait)
	return _msgs.slice(k)


func _shot(tag: String) -> void:
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	n += 1
	get_viewport().get_texture().get_image().save_png("%s/%02d_%s.png" % [OUT, n, tag])


## The page on screen now: its kind, first words, replies.
func _page(tag: String, want_kind := "") -> Dictionary:
	await _wait(0.8)
	var d: Dictionary = page.get("_msg") if page else {}
	var open: bool = page.is_open() if page else false
	var reps: Array = d.get("replies", []) if d.get("replies") is Array else []
	var rs := ", ".join(PackedStringArray(reps.map(func(r): return "%d:%s(%s%s)" % [int(r.i), String(r.text).substr(0, 28), String(r.role), ",asked" if bool(r.asked) else ""])))
	_log("%s: open %s kind %s name %s | %s | replies [%s] | to %s" % [tag, str(open), String(d.get("kind", "")), String(d.get("name", "")),
			String(d.get("text", "")).replace("\n", " ").substr(0, 90), rs, String(d.get("reply_to", ""))])
	if want_kind != "" and (not open or String(d.get("kind", "")) != want_kind):
		_log("  !! expected an open %s page" % want_kind)
		fails += 1
	await _shot(tag)
	return d


func _say(npc: String, d: Dictionary, i: int) -> void:
	var to := String(d.get("reply_to", ""))
	if to == "":
		_log("  !! no reply_to on the page")
		fails += 1
		return
	var reps: Array = d.get("replies", [])
	_log("  > %s" % (String(reps[i].text) if i < reps.size() else "?"))
	await _cmd("/storyquest say %s %s %d" % [npc, to, i], 1.2)


func _step() -> String:
	var got := await _cmd("/storyquest list", 1.2)
	for l in got:
		for line in String(l).split("\n"):
			if line.begins_with("The Roane Wife") or line.begins_with("Done:"):
				_log("  list: " + line.strip_edges())
				if line.begins_with("The Roane Wife"):
					var at := line.find("step ")
					return line.substr(at + 5).split(" ")[0] if at >= 0 else ""
	return ""


func _expect_step(want: String) -> void:
	var s := await _step()
	if s != want:
		_log("  !! step %s, expected %s" % [s, want])
		fails += 1


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	_f = FileAccess.open(OUT + "/qr_probe.txt", FileAccess.WRITE)
	get_tree().create_timer(560.0).timeout.connect(func(): _log("timed out"); _f.close(); get_tree().quit())
	PlayerData.message.connect(func(t, _k = ""): _msgs.append(String(t)))
	for i in 240:
		await _wait(1.0)
		v = get_tree().current_scene
		if v and v.get("player") != null and Server.playing:
			break
	await _wait(8.0)
	page = preload("res://game/ui/parchment_page.gd").of(v.ui)
	await _cmd("/storyquest reset roane")
	await _cmd("/storyquest reset what_the_roane_saw")
	# ---- Fergal's offer
	await _cmd("/storyquest goto npc fergal", 5.0)
	await _cmd("/storyquest talk fergal")
	var d := await _page("offer_start", "offer")
	await _say("fergal", d, 0)                               # What happened to her?
	d = await _page("offer_gone", "offer")
	await _say("fergal", d, 0)                               # Who would hunt them?
	d = await _page("offer_who", "offer")
	await _say("fergal", d, 0)                               # Where is the east shore?
	d = await _page("offer_where_asked_marked", "offer")
	await _say("fergal", d, 1)                               # I'll find her.
	d = await _page("accepted_thanks", "talk")
	await _expect_step("s1")
	# ---- Aoibhe
	await _cmd("/storyquest goto npc aoibhe", 4.0)
	await _cmd("/storyquest talk aoibhe")
	d = await _page("aoibhe_start", "talk")
	await _say("aoibhe", d, 0)                               # Your father says you found the chest.
	d = await _page("aoibhe_chest", "talk")
	await _say("aoibhe", d, 1)                               # Do you want me to tell her something?
	d = await _page("aoibhe_message", "talk")
	await _say("aoibhe", d, 0)                               # I'll tell her. (done)
	d = await _page("aoibhe_answer_now", "talk")
	await _expect_step("s2")
	# ---- the shore: the scene, the witness
	await _cmd("/storyquest goto roane", 6.0)
	d = await _page("shore_scene", "scene")
	await _expect_step("s2b")
	await _wait(2.0)
	await _cmd("/storyquest goto npc roane_witness", 3.0)
	await _cmd("/storyquest talk roane_witness")
	d = await _page("sorcha_start", "talk")
	await _say("roane_witness", d, 1)                        # I'm looking for Muirne.
	d = await _page("sorcha_muirne", "talk")
	await _say("roane_witness", d, 0)                        # Where did they take her?
	d = await _page("sorcha_where", "talk")
	await _say("roane_witness", d, 0)                        # I'll stop them.
	d = await _page("sorcha_answer", "talk")
	await _expect_step("s3")
	# ---- the strand, the camp, the skinner (the fights skipped: their scenes)
	await _cmd("/storyquest done roane", 1.5)
	d = await _page("strand_scene", "scene")
	await _expect_step("s4")
	await _cmd("/storyquest goto roane", 5.0)
	await _cmd("/storyquest click", 1.5)
	d = await _page("camp_scene", "scene")
	await _expect_step("s5")
	await _cmd("/storyquest done roane", 1.5)
	d = await _page("skinner_scene", "scene")
	await _expect_step("s6")
	# ---- Muirne: one sitting, then home
	await _wait(2.0)
	await _cmd("/storyquest goto npc muirne", 3.0)
	await _cmd("/storyquest talk muirne")
	d = await _page("muirne_start", "talk")
	await _say("muirne", d, 1)                               # Your daughter sent me.
	d = await _page("muirne_aoibhe", "talk")
	await _say("muirne", d, 0)                               # She said the roof's fixed...
	d = await _page("muirne_roof", "talk")
	await _say("muirne", d, 0)                               # Here - your skin.
	d = await _page("muirne_choice", "choice")
	await _say("muirne", d, 0)                               # Go home
	d = await _page("muirne_home_answer", "talk")
	await _expect_step("s8")
	await _cmd("/storyquest goto npc fergal", 5.0)
	await _cmd("/storyquest talk fergal")
	d = await _page("fergal_home", "talk")
	await _say("fergal", d, 0)                               # Can you live with that?
	d = await _page("fergal_live", "talk")
	await _say("fergal", d, 0)                               # Look after them both. (done -> the ending)
	d = await _page("home_reward", "reward")
	var rw: Dictionary = d.get("rewards", {}) if d.get("rewards") is Dictionary else {}
	var ch: Array = rw.get("choice", [])
	if not ch.is_empty():
		await _cmd("/storyquest say fergal " + String(ch[0].name), 1.5)
	await _step()
	# ---- the other ending, from Muirne
	await _cmd("/storyquest reset roane")
	await _cmd("/storyquest start roane s6", 2.0)
	await _wait(2.0)
	await _cmd("/storyquest goto npc muirne", 3.0)
	await _cmd("/storyquest talk muirne")
	d = await _page("sea_muirne_start", "talk")
	await _say("muirne", d, 0)                               # Fergal sent me.
	d = await _page("sea_muirne_fergal", "talk")
	await _say("muirne", d, 1)                               # Here - your skin.
	d = await _page("sea_choice", "choice")
	await _say("muirne", d, 2)                               # It's your choice, not mine.
	d = await _page("sea_yours", "choice")
	await _say("muirne", d, 1)                               # Take Aoibhe into the sea
	d = await _page("sea_answer", "talk")
	await _expect_step("s9")
	await _cmd("/storyquest goto npc fergal", 5.0)
	await _cmd("/storyquest talk fergal")
	d = await _page("fergal_sea", "talk")
	await _say("fergal", d, 0)
	d = await _page("fergal_after", "talk")
	await _say("fergal", d, 0)
	d = await _page("sea_reward", "reward")
	rw = d.get("rewards", {}) if d.get("rewards") is Dictionary else {}
	ch = rw.get("choice", [])
	if not ch.is_empty():
		await _cmd("/storyquest say fergal " + String(ch[0].name), 1.5)
	await _step()
	_log("FAILS %d" % fails)
	_f.close()
	get_tree().quit()
