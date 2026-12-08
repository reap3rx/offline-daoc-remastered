class_name JournalWindow
extends ClassicWindow
## The Quest Journal as a book (owner 2026-12-01: "a book ... the left side being kind of like a menu, defaulting to open
## to Active Quests and Bounties/tasks underneath that. At the top of that page, there would be selectable elements like
## Active Quests, Completed Quests, Zone Quests, Realm Quests, Companion Quests, Epic Quests ... If there isn't any
## active quests under those categories, there would be like breadcrumbs that give you an idea of where to start ...
## If there are truly no quests available ... No Quests Available. The completed quests tab would organize by type and
## location ... The right side of the book would produce the quest window that you see when you talk to the quest
## giver ... can also be used as a summary for completed quests ... make sure that the quest journal locks you out of
## doing any other things with those buttons ... and you close it with B or Escape").
##
## Left page: the tabs (Q / E, LB / RB) and that tab's list - your quests grouped by zone (the Active tab: Bounties &
## Tasks under them), then Where to Begin: the quests you could take now, as a line about who to find and where.
## Right page: the chosen one as its giver's page - the chain so far (each quest's recap), their words, Objectives, what
## to do now, the rewards; a finished one's ending and what it gave. The server sends both (JournalBook.cs: "/journal
## list" -> "#JBOOK|", "/journal page <key>" -> "#JPAGE|"); offline it lists the local quests.
## Up / Down (the d-pad) moves through the list, G (X) opens the QUEST GUIDE, Delete (Y, twice) gives a quest up. While
## it's open it is the pad's only window ("ui_modal"); Esc / B closes it.

const PP := preload("res://game/ui/parchment_page.gd")
const StoryDialogScript := preload("res://game/ui/story_dialog.gd")

const SIZE := Vector2(880, 520)
const SPINE := 440.0
const LEFT := Rect2(22, 16, 404, 488)
const RIGHT := Rect2(458, 16, 402, 488)

const INK := Color(0.30, 0.13, 0.07)
const SOFT := Color(0.40, 0.27, 0.16)
const FAINT := Color(0.45, 0.36, 0.26, 0.85)
const LINK := Color(0.55, 0.12, 0.06)
const BANNER := Color(0.83, 0.72, 0.52)

const TABS := [["active", "Active"], ["zone", "Zone"], ["realm", "Realm"], ["class", "Class"], ["epic", "Epic"],
		["companion", "Companion"], ["done", "Completed"]]
const CAT_NAMES := {"zone": "Zone Quests", "realm": "Realm Quests", "class": "Class Quests", "epic": "Epic Quests",
		"companion": "Companion Quests", "bounty": "Bounties & Tasks"}
const RECAP_TODO := "A summary of this part of the story is still to be written."

signal guide_requested(quest_id: String)
signal remove_requested(quest_id: String)

var selected := ""                       # the key of the entry on the right page
var tab := "active"
var _data := {}                          # the last #JBOOK: active, done, leads, here, cls, lvl
var _page := {}                          # the last #JPAGE shown
var _rows: Array = []                    # [key, Button] down the list, in order
var _tabs := {}
var _list: VBoxContainer
var _list_scroll: ScrollContainer
var _head: VBoxContainer
var _body: VBoxContainer
var _body_scroll: ScrollContainer
var _foot: HBoxContainer
var _guide: Button
var _remove: Button
var _abandon_armed := 0
var _asked_at := 0
static var reading := false              # open: the player's keys are the book's (player.gd _ui_typing)
var _track: Button

## Tracking (owner 2026-12-04: "In the Quest journal, give buttons to track quests, and only tracked quests will go in
## the quest tracker"): a quest is tracked from the moment you take it; TRACK / UNTRACK on its page (T, the pad's R3)
## takes it off the tracker or puts it back. Kept by the quest's name in settings.cfg [quests] untracked.
## The book's active list as the server last sent it (key "a:<journal index>" -> its entry): the tracker takes each
## quest's step from it (QuestLog) - the same line the book's left page shows under the title.
static var book_active := {}
static var book_ms := 0
static var _untracked = null


static func track_name(title: String) -> String:
	return LEVEL_TAIL.sub(title, "").strip_edges()


static func is_tracked(title: String) -> bool:
	if _untracked == null:
		_untracked = UiArt.load_settings().get_value("quests", "untracked", [])
	return not track_name(title) in (_untracked as Array)


static func set_tracked(title: String, on: bool) -> void:
	is_tracked(title)
	var n := track_name(title)
	var l := (_untracked as Array).duplicate()
	l.erase(n)
	if not on:
		l.append(n)
	_untracked = l
	var cfg := UiArt.load_settings()
	cfg.set_value("quests", "untracked", l)
	UiArt.save_settings(cfg)


func build() -> void:
	closable = true
	max_size = SIZE
	min_size = SIZE
	set_window_size(SIZE)
	var spine := Spine.new()
	spine.position = Vector2(SPINE - 14, 6)
	spine.size = Vector2(28, SIZE.y - 12)
	add_child(spine)
	# the left page: its name, the tabs, the list
	var lp := VBoxContainer.new()
	lp.position = LEFT.position
	lp.size = LEFT.size
	lp.add_theme_constant_override("separation", 6)
	lp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(lp)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lp.add_child(top)
	var t := _label("Quest Journal", 17, INK, true)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(t)
	top.add_child(_keys("Q", "LB"))
	top.add_child(_label("  tabs  ", 9, FAINT))
	top.add_child(_keys("E", "RB"))
	var tabs := HFlowContainer.new()
	tabs.add_theme_constant_override("h_separation", 3)
	tabs.add_theme_constant_override("v_separation", 3)
	tabs.custom_minimum_size = Vector2(LEFT.size.x, 0)
	lp.add_child(tabs)
	for tb in TABS:
		var b := TabButton.new()
		b.text = String(tb[1])
		b.focus_mode = Control.FOCUS_NONE                  # (Q / E and the bumpers: the d-pad keeps to the list)
		b.add_theme_font_override("font", PP.face(true))
		b.add_theme_font_size_override("font_size", UiArt.tsize(10, "quests"))
		b.custom_minimum_size = Vector2(0, 20)
		b.pressed.connect(set_tab.bind(String(tb[0])))
		tabs.add_child(b)
		_tabs[String(tb[0])] = b
	lp.add_child(Rule.new())
	_list_scroll = ScrollContainer.new()
	_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list_scroll.custom_minimum_size = Vector2(LEFT.size.x, 0)
	lp.add_child(_list_scroll)
	_list = VBoxContainer.new()
	_list.custom_minimum_size = Vector2(LEFT.size.x - 12, 0)
	_list.add_theme_constant_override("separation", 2)
	_list_scroll.add_child(_list)
	var hint := HBoxContainer.new()
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.add_child(_keys("Up/Down", "D-pad"))
	hint.add_child(_label("  choose a quest", 9, FAINT))
	lp.add_child(hint)
	# the right page: the quest's header, its page (scrolled), the foot
	var rp := VBoxContainer.new()
	rp.position = RIGHT.position
	rp.size = RIGHT.size
	rp.add_theme_constant_override("separation", 6)
	rp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rp)
	_head = VBoxContainer.new()
	_head.add_theme_constant_override("separation", 0)
	_head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rp.add_child(_head)
	rp.add_child(Rule.new())
	_body_scroll = ScrollContainer.new()
	_body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rp.add_child(_body_scroll)
	_body = VBoxContainer.new()
	_body.custom_minimum_size = Vector2(RIGHT.size.x - 14, 0)
	_body.add_theme_constant_override("separation", 7)
	_body_scroll.add_child(_body)
	_foot = HBoxContainer.new()
	_foot.add_theme_constant_override("separation", 10)
	_foot.alignment = BoxContainer.ALIGNMENT_END
	rp.add_child(_foot)
	_track = _foot_button("Untrack", "T", "R3", _on_track)
	_foot.add_child(_track)
	_guide = _foot_button("Guide", "G", "X", _on_guide)
	_remove = _foot_button("Abandon", "Del", "Y", _on_abandon)
	var close := _foot_button("Close", "Esc", "B", hide_window)
	_foot.add_child(_guide)
	_foot.add_child(_remove)
	_foot.add_child(close)
	PlayerData.quests_changed.connect(_quests_changed)
	_paint_tabs()


# ---------------------------------------------------------------- opening, closing, asking

func show_window() -> void:
	super.show_window()
	var area := get_parent_area_size()
	position = ((area - size * scale) * 0.5).floor()      # (a book opens in the middle of the view)
	if not is_in_group("ui_modal"):
		add_to_group("ui_modal")                           # (the pad keeps to it while it's open)
	reading = true
	tab = "active"
	selected = ""
	_paint_tabs()
	refresh()


func hide_window() -> void:
	if is_in_group("ui_modal"):
		remove_from_group("ui_modal")
	reading = false
	super.hide_window()


func refresh() -> void:
	if not visible or _list == null:
		return
	if Server.active:
		_ask("/journal list")
	else:
		_offline()


func _ask(cmd: String) -> void:
	Server.command(cmd)


func _quests_changed() -> void:
	if visible and Server.active:
		var now := Time.get_ticks_msec()
		if now - _asked_at > 250:
			_asked_at = now
			refresh.call_deferred()


## A line from the server: the book's list or one quest's page.
func receive(tag: String, json: String) -> void:
	var d = JSON.parse_string(json)
	if not (d is Dictionary):
		return
	if tag == "#JBOOK":
		_data = d
		var m := {}
		for e in d.get("active", []):
			m[String(e.get("k", ""))] = e
		book_active = m
		book_ms = Time.get_ticks_msec()
		if visible:                                        # (the tracker asks for the list too: QuestLog)
			_fill_list()
	elif tag == "#JPAGE" and String((d as Dictionary).get("k", "")) == selected:
		_page = d
		_show_page(d)


## Offline: the local quests (QuestDb) as the Active tab.
func _offline() -> void:
	var active: Array = []
	for id in PlayerData.quests.keys():
		var q := QuestDb.quest(id)
		var steps: Array = q.get("steps", [])
		var n := int(PlayerData.quests.get(id, {}).get("step", 1))
		var st: Dictionary = steps[n - 1] if n >= 1 and n <= steps.size() else {}
		active.append({"k": "o:" + String(id), "cat": "zone", "title": String(q.get("name", id)), "lvl": int(q.get("min", 0)),
				"zone": String(q.get("giver", "")), "goal": String(st.get("text", ""))})
	if not _data.has("demo"):
		_data = {"active": active, "done": [], "leads": [], "here": "", "lvl": PlayerData.level}
	_fill_list()


# ---------------------------------------------------------------- the tabs

func set_tab(id: String) -> void:
	if id == tab:
		return
	tab = id
	selected = ""
	_paint_tabs()
	_fill_list()


func _step_tab(by: int) -> void:
	var i := 0
	for k in TABS.size():
		if String(TABS[k][0]) == tab:
			i = k
	set_tab(String(TABS[posmod(i + by, TABS.size())][0]))


func _paint_tabs() -> void:
	for id in _tabs:
		(_tabs[id] as TabButton).lit = id == tab
		(_tabs[id] as TabButton).paint()


# ---------------------------------------------------------------- the list (left page)

func _fill_list() -> void:
	for c in _list.get_children():
		c.queue_free()
	_rows.clear()
	var active: Array = _data.get("active", [])
	var done: Array = _data.get("done", [])
	var leads: Array = _data.get("leads", [])
	match tab:
		"active":
			var quests := active.filter(func(e): return String(e.get("cat", "")) != "bounty")
			var tasks := active.filter(func(e): return String(e.get("cat", "")) == "bounty")
			_head_line("Quests")
			if quests.is_empty():
				_note("You have no quests under way. The other tabs say where to begin.")
			_by_zone(quests)
			_head_line("Bounties & Tasks")
			if tasks.is_empty():
				_note("No bounties or tasks taken.")
			_by_zone(tasks)
		"done":
			if done.is_empty():
				_note("No quests finished yet.")
			for cat in ["zone", "class", "epic", "companion", "realm", "bounty"]:
				var mine := done.filter(func(e): return String(e.get("cat", "")) == cat)
				if not mine.is_empty():
					_head_line(String(CAT_NAMES[cat]))
					_by_zone(mine, true)
		_:
			var mine := active.filter(func(e): return String(e.get("cat", "")) == tab)
			var ways := leads.filter(func(e): return String(e.get("cat", "")) == tab)
			if mine.is_empty() and ways.is_empty():
				_head_line(String(CAT_NAMES.get(tab, "Quests")))
				_note("No Quests Available.")
			if not mine.is_empty():
				_head_line("Under Way")
				_by_zone(mine)
			if not ways.is_empty():
				_head_line("Where to Begin")
				for e in ways:
					_row(e, true)
	# the one shown: the same as before if it's still here, else the first
	var keys := _rows.map(func(r): return String(r[0]))
	if not keys.has(selected):
		selected = String(keys[0]) if not keys.is_empty() else ""
	_mark_rows()
	if selected == "":
		_blank()
	else:
		_open_entry(selected)
		_point_first.call_deferred()


func _by_zone(entries: Array, compact := false) -> void:
	var zones := {}
	var order: Array = []
	for e in entries:
		var z := String(e.get("zone", ""))
		if not zones.has(z):
			zones[z] = []
			order.append(z)
		(zones[z] as Array).append(e)
	var here := String(_data.get("here", ""))
	order.sort_custom(func(a, b): return (a == here and b != here) or ((a == here) == (b == here) and String(a) < String(b)))
	for z in order:
		if order.size() > 1 or z != "":
			_zone_head(z if z != "" else "Elsewhere")
		for e in zones[z]:
			_row(e, false, compact)


func _head_line(t: String) -> void:
	var l := _label(t, 13, LINK, true)
	l.custom_minimum_size = Vector2(0, 22)
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_list.add_child(l)


func _zone_head(t: String) -> void:
	var l := _label("   " + t, 10, SOFT, true)
	_list.add_child(l)


func _note(t: String) -> void:
	var l := _label(t, 11, SOFT, false, LEFT.size.x - 20)
	_list.add_child(l)


static var LEVEL_TAIL := RegEx.create_from_string(" *\\(Level [0-9]+\\)$")


## One entry: its title (in its level's con colour when it's above you) and under it what to do now, or where.
func _row(e: Dictionary, lead: bool, compact := false) -> void:
	var key := String(e.get("k", ""))
	var b := Row.new()
	b.book = self
	b.key = key
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(LEFT.size.x - 14, 22 if compact else 34)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", -2)
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 10
	col.offset_right = -6
	b.add_child(col)
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(line)
	var lvl := int(e.get("lvl", 0))
	var title := LEVEL_TAIL.sub(String(e.get("title", "")), "")
	var tl := _label(("» " if lead else "") + title, 12, _con(lvl, INK), not lead)
	tl.clip_text = true
	tl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(tl)
	if bool(e.get("sad", false)):
		line.add_child(_label("a sad end  ", 9, FAINT, false))
	if not compact and not lead and key.begins_with("a:"):   # (an active quest on the tracker says so)
		var mk := _label("tracked  ", 9, FAINT, false)
		mk.visible = is_tracked(String(e.get("title", "")))
		line.add_child(mk)
		b.set_meta("track_mark", mk)
	if lvl > 0:
		line.add_child(_label("%d" % lvl, 11, _con(lvl, SOFT), true))
	if not compact and not lead:
		var sub := String(e.get("goal", "")).replace("\n", "  ")
		if sub == "":
			sub = String(e.get("zone", ""))
		var sl := _label(sub, 10, SOFT, false)
		sl.clip_text = true
		sl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		col.add_child(sl)
	elif lead:
		b.custom_minimum_size.y = 24
	b.pressed.connect(func():
		selected = key
		_mark_rows()
		_open_entry(key))
	_list.add_child(b)
	_rows.append([key, b])


func _mark_rows() -> void:
	for r in _rows:
		(r[1] as Row).lit = String(r[0]) == selected
		(r[1] as Row).paint()


func _point_first() -> void:
	for r in _rows:
		if String(r[0]) == selected:
			_point(r[1] as Control)
			return


func _point(c: Control) -> void:
	if c == null or not is_instance_valid(c) or not c.is_visible_in_tree():
		return
	var pad: Node = get_tree().root.get_node_or_null("Pad")
	if pad and bool(pad.get("active")):
		pad.call_deferred("_point_at", c)
	else:
		_list_scroll.ensure_control_visible(c)


## Up / Down: the next quest in the list, shown at once.
func _step_row(by: int) -> void:
	if _rows.is_empty():
		return
	var i := 0
	for k in _rows.size():
		if String(_rows[k][0]) == selected:
			i = k
	var r: Array = _rows[clampi(i + by, 0, _rows.size() - 1)]
	selected = String(r[0])
	_mark_rows()
	_open_entry(selected)
	_point(r[1] as Control)


## The right page for an entry: drawn at once from the list's line, filled in when the server sends the page.
func _open_entry(key: String) -> void:
	_abandon_armed = 0
	var e := _entry(key)
	_show_page({"k": key, "state": "lead" if key.begins_with("h:") else ("done" if tab == "done" else "active"),
			"title": e.get("title", ""), "lvl": e.get("lvl", 0), "zone": e.get("zone", ""), "goal": e.get("goal", ""),
			"cat": e.get("cat", ""), "loading": Server.active})
	if Server.active and not key.begins_with("o:"):
		_ask("/journal page " + key)


func _entry(key: String) -> Dictionary:
	for list in [_data.get("active", []), _data.get("done", []), _data.get("leads", [])]:
		for e in list:
			if String(e.get("k", "")) == key:
				return e
	return {}


# ---------------------------------------------------------------- the page (right side)

func _blank() -> void:
	for c in _head.get_children():
		c.queue_free()
	for c in _body.get_children():
		c.queue_free()
	_head.add_child(_label(String(CAT_NAMES.get(tab, "Quest Journal")) if tab != "active" else "Quest Journal", 18, INK, true))
	_body.add_child(_label("Nothing to read here yet.", 12, SOFT, false, RIGHT.size.x - 20))
	_guide.disabled = true
	_remove.disabled = true
	_guide.visible = false
	_remove.visible = false
	_track.visible = false


## The quest's page, laid out as its giver's: the header (medallion, title, level - giver - where), then the chain so far,
## their words, Objectives, what to do now, what you carry, Rewards; a finished one's ending and what it gave.
func _show_page(d: Dictionary) -> void:
	for c in _head.get_children():
		c.queue_free()
	for c in _body.get_children():
		c.queue_free()
	var state := String(d.get("state", "active"))
	var w := RIGHT.size.x - 16
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_head.add_child(head)
	var med := PP.Medallion.new()
	med.role = "quest" if state != "lead" else "travel"
	med.k = 0.8
	med.custom_minimum_size = Vector2(40, 40)
	med.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(med)
	var names := VBoxContainer.new()
	names.add_theme_constant_override("separation", -2)
	names.alignment = BoxContainer.ALIGNMENT_CENTER
	names.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(names)
	names.add_child(_label(LEVEL_TAIL.sub(String(d.get("title", "")), ""), 17, INK, true, w - 54))
	var bits: Array = []
	var lvl := int(d.get("lvl", 0))
	if lvl > 0:
		bits.append("Level %d%s" % [lvl, " - group" if bool(d.get("group", false)) else ""])
	if String(d.get("giver", "")) != "" and state != "lead":
		bits.append("from " + String(d.giver))
	if String(d.get("zone", "")) != "":
		bits.append(String(d.zone))
	if not bits.is_empty():
		names.add_child(_label("  -  ".join(PackedStringArray(bits)), 10, _con(lvl, SOFT) if state != "done" else SOFT, false, w - 54))
	if String(d.get("classes", "")) != "":
		names.add_child(_label("For " + String(d.classes), 10, SOFT, false, w - 54))
	# the chain so far
	var chain: Dictionary = d.get("chain", {}) if d.get("chain") is Dictionary else {}
	if not chain.is_empty():
		_chain(chain, w)
	match state:
		"done":
			var end: Dictionary = d.get("ending", {}) if d.get("ending") is Dictionary else {}
			_body.add_child(_banner("A Sad End" if bool(end.get("sad", false)) else "Quest Complete"))
			_body.add_child(_label("What happened", 12, LINK, true))
			_body.add_child(_recap(String(d.get("recap", "")), w))
			if String(end.get("text", "")) != "":
				_body.add_child(_words("\"" + String(end.text).strip_edges() + "\"", 12, w, SOFT))
			if String(d.get("offer", "")) != "":
				_body.add_child(_label("How it began", 12, LINK, true))
				_body.add_child(_words(String(d.offer), 11, w, SOFT))
			_rewards(d.get("rewards", {}) if d.get("rewards") is Dictionary else {}, w, true, String(d.get("chosen", "")))
		"lead":
			_body.add_child(_banner("Where to Begin"))
			_body.add_child(_words(String(d.get("offer", d.get("title", ""))), 13, w))
			if String(d.get("goal", "")) != "" and not bool(d.get("loading", false)):
				_body.add_child(_banner("Objectives"))
				_body.add_child(_words(String(d.goal), 12, w))
		_:
			if String(d.get("offer", "")) != "":
				_body.add_child(_words(String(d.offer), 13, w))
			if String(d.get("summary", "")) != "":
				_body.add_child(_banner("Objectives"))
				_body.add_child(_words(String(d.summary), 12, w))
			if String(d.get("goal", "")) != "":
				_body.add_child(_banner("Now"))
				_body.add_child(_words(String(d.goal), 12, w, SOFT))
			var carry: Array = d.get("carry", []) if d.get("carry") is Array else []
			if not carry.is_empty():
				_body.add_child(_label("You carry: " + ", ".join(PackedStringArray(carry.map(func(x): return String(x)))), 11, SOFT, false, w))
			_rewards(d.get("rewards", {}) if d.get("rewards") is Dictionary else {}, w, false, "")
	if bool(d.get("loading", false)):
		_body.add_child(_label("...", 12, FAINT, false))
	var active := state == "active"
	# (owner 2026-12-02: "X does not [work]. We will need to have quest guides built in for every one of our quests if
	# we're going to have this button ... We should just disable this feature for now")
	_guide.disabled = true
	_remove.disabled = not active or int(d.get("idx", -1)) < 0 and not String(d.get("k", "")).begins_with("o:")
	_guide.visible = not _guide.disabled                   # (a finished quest or a lead: Close alone)
	_remove.visible = not _remove.disabled
	_track.visible = active
	_track.set_meta("title", String(d.get("title", "")))
	(_track.get_meta("label") as Label).text = "Untrack" if is_tracked(String(d.get("title", ""))) else "Track"
	_remove_text()
	_body_scroll.scroll_vertical = 0


## The chain: its name and part, then each quest of it you've done with its recap (a placeholder until they're written:
## owner 2026-12-01, "There will probably have to be a next pass ... create summaries for history").
func _chain(chain: Dictionary, w: float) -> void:
	var quests: Array = chain.get("quests", [])
	var n := int(chain.get("count", quests.size()))
	var at := quests.size()
	_body.add_child(_banner("%s  -  part %d of %d" % [String(chain.get("name", "")), at, n]))
	var before := quests.filter(func(q): return String(q.get("state", "")) == "done")
	if before.is_empty():
		_body.add_child(_label("The first part of this story.", 11, SOFT, false, w))
		return
	_body.add_child(_label("The story so far", 12, LINK, true))
	for q in before:
		var row := VBoxContainer.new()
		row.add_theme_constant_override("separation", 0)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(_label("+  " + String(q.get("title", "")), 11, INK, true, w))
		var r := _recap(String(q.get("recap", "")), w - 14)
		r.position.x = 14
		var pad := MarginContainer.new()
		pad.add_theme_constant_override("margin_left", 14)
		pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pad.add_child(r)
		row.add_child(pad)
		_body.add_child(row)


func _recap(t: String, w: float) -> Control:
	if t.strip_edges() == "":
		return _label(RECAP_TODO, 11, FAINT, false, w)
	return _words(t, 11, w, SOFT)


func _rewards(rw: Dictionary, w: float, finished: bool, chosen: String) -> void:
	if rw.is_empty():
		return
	var items: Array = rw.get("items", [])
	var choice: Array = rw.get("choice", [])
	var parts: Array = []
	if int(rw.get("xp", 0)) > 0:
		parts.append("%s experience" % StoryDialogScript._num(int(rw.xp)))
	if int(rw.get("copper", 0)) > 0:
		parts.append(StoryDialogScript._money(int(rw.copper)))
	if int(rw.get("marks", 0)) > 0:
		parts.append("%d Marks of Valor" % int(rw.marks))
	if parts.is_empty() and items.is_empty() and choice.is_empty():
		return
	_body.add_child(_banner("Rewards" if not finished else "What it gave"))
	if not parts.is_empty():
		_body.add_child(_label("   ".join(PackedStringArray(parts)), 12, INK, true, w))
	for it in items:
		_body.add_child(_item(it, w, false))
	if not choice.is_empty():
		var picked := chosen != "" and choice.any(func(it): return String(it.get("id", "")) == chosen)
		var note := "You chose:" if picked else ("One of these, by your choice:" if finished else
				("And one of these - which, depends on how it ends:" if int(rw.get("endings", 1)) > 1 else "And choose one of these:"))
		_body.add_child(_label(note, 11, SOFT, false, w))
		for it in choice:
			if picked and String(it.get("id", "")) != chosen:
				continue
			_body.add_child(_item(it, w, picked))


## A reward item: its icon, its name in the colour it cons to you, its slot, level and first bonuses; its lore on hover.
func _item(it: Dictionary, w: float, mark: bool) -> Control:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	var card := StyleBoxFlat.new()
	card.bg_color = Color(1.0, 0.97, 0.88, 0.45)
	card.border_color = Color(LINK, 0.8) if mark else Color(INK, 0.3)
	card.set_border_width_all(2 if mark else 1)
	card.set_corner_radius_all(3)
	card.content_margin_left = 5
	card.content_margin_right = 5
	card.content_margin_top = 3
	card.content_margin_bottom = 3
	card.set_meta("_washed", true)
	p.add_theme_stylebox_override("panel", card)
	p.custom_minimum_size = Vector2(w, 0)
	var lore := String(it.get("lore", ""))
	if lore != "":
		p.tooltip_text = lore
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(row)
	var icon := TextureRect.new()
	icon.texture = ItemDb.icon(Server.item_icon(int(it.get("model", 0))))
	icon.custom_minimum_size = Vector2(28, 28)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(icon)
	var txt := VBoxContainer.new()
	txt.add_theme_constant_override("separation", -2)
	txt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(txt)
	var con: Color = ItemTooltip.con_color(int(it.get("level", 0)), PlayerData.level)
	txt.add_child(_label(String(it.get("name", "")), 12, con.darkened(0.45), true, w - 50))
	var bon: Array = it.get("lines", [])
	var sub := ("%s  -  level %d" % [String(it.get("slot", "")), int(it.get("level", 0))]).trim_prefix("  -  ")
	if not bon.is_empty():
		sub += "  -  " + ", ".join(PackedStringArray(bon.slice(0, 3).map(func(l): return String(l).strip_edges())))
	var sl := _label(sub, 10, SOFT, false, w - 50)
	txt.add_child(sl)
	return p


# ---------------------------------------------------------------- the foot: guide, abandon

func _on_guide() -> void:
	if _guide.disabled:
		return
	if Server.active:
		Server.command("/task")                            # (the server's QUEST GUIDE: QuestGuide.cs)
	else:
		guide_requested.emit(selected.trim_prefix("o:"))


## On the tracker or off it.
func _on_track() -> void:
	if _track == null or not _track.visible:
		return
	var title := String(_track.get_meta("title", ""))
	if title == "":
		return
	var on := not is_tracked(title)
	set_tracked(title, on)
	(_track.get_meta("label") as Label).text = "Untrack" if on else "Track"
	for r in _rows:                                        # (its mark in the list)
		var mk = (r[1] as Row).get_meta("track_mark", null)
		if mk != null and is_instance_valid(mk) and String(r[0]) == selected:
			(mk as Label).visible = on


func _on_abandon() -> void:
	if _remove.disabled:
		return
	var now := Time.get_ticks_msec()
	if now - _abandon_armed > 3000:                       # (twice to give it up: the first press asks)
		_abandon_armed = now
		_remove_text()
		get_tree().create_timer(3.1).timeout.connect(_remove_text)
		return
	_abandon_armed = 0
	if selected.begins_with("o:"):
		remove_requested.emit(selected.substr(2))
	elif Server.active and int(_page.get("idx", -1)) >= 0:
		_ask("/journal abandon %d" % int(_page.idx))
	_remove_text()


func _remove_text() -> void:
	if _remove == null or not is_instance_valid(_remove):
		return
	var armed := Time.get_ticks_msec() - _abandon_armed <= 3000
	(_remove.get_meta("label") as Label).text = "Press again" if armed else "Abandon"


# ---------------------------------------------------------------- keys and the pad

func _input(event: InputEvent) -> void:
	if not visible:
		return
	var vp := get_viewport()
	if event is InputEventJoypadButton and event.pressed:
		var jb := (event as InputEventJoypadButton).button_index
		if jb == JOY_BUTTON_LEFT_SHOULDER or jb == JOY_BUTTON_RIGHT_SHOULDER:
			_step_tab(-1 if jb == JOY_BUTTON_LEFT_SHOULDER else 1)
			vp.set_input_as_handled()                      # (the bumpers turn the pages here, nothing else)
		return
	if not (event is InputEventKey) or not event.pressed:
		return
	var f := vp.gui_get_focus_owner()
	if f is LineEdit or f is TextEdit:
		return                                             # (typing in the chat)
	var k := (event as InputEventKey).keycode
	if k == KEY_ESCAPE:
		# the book is "ui_modal" while open, so GameUI leaves Esc to it (its rule for a question on screen): it closes
		# itself - the key, or the pad's B made into Esc
		hide_window()
		vp.set_input_as_handled()
		return
	if event.has_meta("pad"):
		return
	match k:
		KEY_Q:
			_step_tab(-1)
		KEY_E:
			_step_tab(1)
		KEY_UP:
			_step_row(-1)
		KEY_DOWN:
			_step_row(1)
		KEY_G:
			_on_guide()
		KEY_T:
			_on_track()
		KEY_DELETE:
			_on_abandon()
		_:
			return
	vp.set_input_as_handled()


## A quest in the list: the pad's A reads it, X the guide, Y gives it up (twice), the bumpers turn the tabs.
class Row extends Button:
	var book: JournalWindow
	var key := ""
	var lit := false

	func _init() -> void:
		flat = false
		paint()

	func paint() -> void:
		var none := StyleBoxEmpty.new()
		var on := StyleBoxFlat.new()
		on.bg_color = Color(0.83, 0.72, 0.52, 0.55)
		on.border_color = Color(0.55, 0.12, 0.06, 0.7)
		on.border_width_left = 3
		on.set_corner_radius_all(3)
		on.set_meta("_washed", true)
		var hover := on.duplicate() as StyleBoxFlat
		hover.bg_color = Color(0.83, 0.72, 0.52, 0.3)
		hover.set_meta("_washed", true)
		add_theme_stylebox_override("normal", on if lit else none)
		add_theme_stylebox_override("hover", on if lit else hover)
		add_theme_stylebox_override("focus", on)
		add_theme_stylebox_override("pressed", on)

	func pad_actions() -> Array:
		var acts: Array = [["a", "READ", func(): pressed.emit()]]
		if book and not book._guide.disabled and book.selected == key:
			acts.append(["x", "GUIDE", book._on_guide])
		if book and not book._remove.disabled and book.selected == key:
			acts.append(["y", "ABANDON (TWICE)", book._on_abandon])
		if book and book._track != null and book._track.visible and book.selected == key:
			acts.append(["r3", "TRACK / UNTRACK", book._on_track])
		acts.append(["lb", "LB / RB: TABS"])
		acts.append(["b", "CLOSE"])
		return acts


class TabButton extends Button:
	var lit := false

	func paint() -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.62, 0.21, 0.14, 0.92) if lit else Color(0.86, 0.76, 0.56, 0.55)
		sb.border_color = Color(0.36, 0.12, 0.06, 0.9) if lit else Color(0.30, 0.13, 0.07, 0.35)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(3)
		sb.content_margin_left = 7
		sb.content_margin_right = 7
		sb.set_meta("_washed", true)
		for st in ["normal", "hover", "pressed", "focus"]:
			add_theme_stylebox_override(st, sb)
		var ink := Color(0.98, 0.94, 0.85) if lit else Color(0.30, 0.13, 0.07)
		var hover_ink := Color(0.55, 0.12, 0.06)
		if not lit and is_inside_tree() and load("res://game/ui/parchment_skin.gd").on_dark(self):
			sb.bg_color = Color(0.14, 0.13, 0.12, 0.8)    # (Classic Stone / Simple: a dark tab, light writing)
			sb.border_color = Color(0.62, 0.5, 0.28, 0.55)
			ink = Color(0.86, 0.81, 0.7)
			hover_ink = Color(1.0, 0.88, 0.6)
		for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			add_theme_color_override(key, ink if not (key == "font_hover_color" and not lit) else hover_ink)
		set_meta("no_ink", true)                       # (its own colours: the skin leaves them)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_ENTER_TREE:
			paint.call_deferred()                          # (in the window now: which sheet it's on is known)


## The book's fold: a soft shadow either side of the gutter and a stitched line down it.
class Spine extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var mid := size.x * 0.5
		for i in 10:
			var a := 0.10 * (1.0 - float(i) / 10.0)
			draw_line(Vector2(mid - i, 4), Vector2(mid - i, size.y - 4), Color(0.25, 0.13, 0.05, a), 1.0)
			draw_line(Vector2(mid + i, 4), Vector2(mid + i, size.y - 4), Color(0.25, 0.13, 0.05, a), 1.0)
		draw_line(Vector2(mid, 2), Vector2(mid, size.y - 2), Color(0.36, 0.20, 0.09, 0.55), 1.4)
		var y := 10.0
		while y < size.y - 10:
			draw_line(Vector2(mid - 2, y), Vector2(mid + 2, y + 4), Color(0.45, 0.30, 0.15, 0.5), 1.0)
			y += 14.0


class Rule extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(0, 3)

	func _draw() -> void:
		draw_line(Vector2(0, 1.5), Vector2(size.x, 1.5), Color(0.30, 0.13, 0.07, 0.35), 1.0)


# ---------------------------------------------------------------- the pen

func _label(text: String, px: float, col := INK, bold := false, width := 0.0) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", PP.face(bold))
	l.add_theme_font_size_override("font_size", UiArt.tsize(px, "quests"))
	l.add_theme_color_override("font_color", col)
	if width > 0.0:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = width
	return l


## Their words: paragraphs apart, each [keyword] in dark red (to read here, not to click).
func _words(t: String, px: float, width: float, col := INK) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.custom_minimum_size = Vector2(width, 0)
	r.mouse_filter = Control.MOUSE_FILTER_PASS
	r.add_theme_font_override("normal_font", PP.face(false))
	r.add_theme_font_override("bold_font", PP.face(true))
	r.add_theme_font_size_override("normal_font_size", UiArt.tsize(px, "quests"))
	r.add_theme_font_size_override("bold_font_size", UiArt.tsize(px, "quests"))
	r.add_theme_color_override("default_color", col)
	r.add_theme_constant_override("line_separation", 2)
	var re := RegEx.create_from_string("\\[([^\\]]+)\\]")
	var body := t.strip_edges().replace("\n", "\n\n").replace("\n\n\n\n", "\n\n")
	r.text = re.sub(body.replace("[lb]", "("), "[b][color=#%s]$1[/color][/b]" % LINK.to_html(false), true)
	return r


func _banner(t: String) -> Control:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(BANNER, 0.75)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	sb.set_meta("_washed", true)
	p.add_theme_stylebox_override("panel", sb)
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	p.add_child(_label(t, 13, INK, true))
	return p


## A key and its pad button, side by side as little caps: [Q] (LB).
func _keys(key: String, padb: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_cap(key, false))
	row.add_child(_cap(padb, true))
	return row


func _cap(t: String, pad: bool) -> Control:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	var cols := {"A": Color(0.22, 0.55, 0.2), "B": Color(0.7, 0.18, 0.14), "X": Color(0.2, 0.38, 0.75), "Y": Color(0.8, 0.6, 0.1)}
	sb.bg_color = cols.get(t, Color(0.24, 0.2, 0.17)) if pad else Color(0.16, 0.13, 0.1, 0.85)
	sb.set_corner_radius_all(8 if pad else 3)
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	sb.set_meta("_washed", true)
	p.add_theme_stylebox_override("panel", sb)
	var l := Label.new()
	l.text = t
	l.add_theme_font_override("font", PP.face(true))
	l.add_theme_font_size_override("font_size", 9)
	l.add_theme_color_override("font_color", Color(0.98, 0.95, 0.88))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.set_meta("no_ink", true)                      # (light on its dark cap: the skin leaves it)
	p.add_child(l)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return p


## A foot button: its key and pad button at its left, its name.
func _foot_button(text: String, key: String, padb: String, on: Callable) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE                      # (the pad reaches them by their buttons: X, Y, B)
	b.custom_minimum_size = Vector2(0, 24)
	for st in ["normal", "hover", "pressed", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = {"normal": Color(0.86, 0.76, 0.56, 0.9), "hover": Color(0.92, 0.83, 0.62), "pressed": Color(0.74, 0.62, 0.42),
				"disabled": Color(0.8, 0.74, 0.62, 0.4)}[st]
		sb.border_color = Color(LINK, 0.8) if st == "hover" else Color(INK, 0.45)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(3)
		sb.set_meta("_washed", true)
		b.add_theme_stylebox_override(st, sb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 5
	row.offset_right = -6
	b.add_child(row)
	row.add_child(_cap(key, false))
	row.add_child(_cap(padb, true))
	var l := _label(text, 11, INK, true)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	b.set_meta("label", l)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL    # (the three share the page's width)
	b.pressed.connect(on)
	return b


## A level's con colour when it's above you (as the old journal), darkened to ink; else the usual.
func _con(rec: int, usual: Color) -> Color:
	if rec <= 0 or PlayerData.level <= 0:
		return usual
	var con := ItemTooltip.con_value(rec, PlayerData.level)
	return (ItemTooltip.CON.get(con, usual) as Color).darkened(0.45) if con > 0 else usual


## A quest's recommended level, from the server's "(Level N)" tail (0: none given). (The quest tracker uses these.)
static var LEVEL_NUM := RegEx.create_from_string("\\(Level ([0-9]+)\\)$")


static func quest_level(name: String) -> int:
	var m := LEVEL_NUM.search(name)
	return int(m.get_string(1)) if m else 0


## Its title's colour: the recommended level's con colour when it's above you, else the usual (owner 2026-11-22: "it
## will appear as a Purple con color text in their quest menu").
static func level_color(rec: int, usual: Color) -> Color:
	if rec <= 0 or PlayerData.level <= 0:
		return usual
	var con := ItemTooltip.con_value(rec, PlayerData.level)
	return ItemTooltip.CON.get(con, usual) if con > 0 else usual
