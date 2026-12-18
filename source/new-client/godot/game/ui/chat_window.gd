class_name ChatWindow
extends ClassicWindow
## The chat, ours (owner 2026-12-04: "update and modernize the chat windows (getting rid of the default ones) with tabs,
## clear scale buttons, etc. I want the combat window to be able to be put in as a tab with the chat"; the tabs
## "General (all chat, as it is now) / Local (/say and /yell only) / Loot / Combat"). One parchment window with a row
## of tabs, each tab its own log of the message types chosen for it (Options > CHAT); a tab with new lines you
## haven't seen is marked. A- / A+ make this window's text smaller or bigger. Any tab but GENERAL can be pulled out
## into a window of its own - drag the tab out, or its [^] button - and put back the same way ([v], or drag it onto
## the chat's tabs); the second window ("chat_combat", the old combat box) holds what is pulled out, and is hidden
## while it holds nothing. The typing line stays at the bottom of the main window. No tells: since 2026-11-16 all talk
## is aloud (/say - bubbles over heads) but for the zone (/z) and realm defense (/rvr) channels.
## Kept in settings.cfg [chat_tabs]: each tab's types ("types_<tab>") and which are pulled out ("out"); each window's
## text size in [chat_<id>] "text_k".

const TYPES := [
	["say", "SAY"], ["yell", "YELLS"], ["zone", "ZONE (/Z)"], ["rvr", "REALM DEFENSE (/RVR)"], ["group", "GROUP"], ["guild", "GUILD"],
	["officer", "OFFICER"],
	["alliance", "ALLIANCE"], ["broadcast", "BROADCAST"], ["emote", "EMOTES"], ["advice", "ADVICE"],
	["chatgroup", "CHAT GROUP"], ["help", "HELP / COMMANDS"], ["system", "SYSTEM MESSAGES"], ["combat", "YOUR COMBAT"],
	["combat_others", "OTHERS' COMBAT"], ["damage_taken", "DAMAGE TAKEN"], ["spells", "SPELLS"],
	["resists", "RESISTS CHANGED"], ["loot", "LOOT / MONEY"], ["merchant", "MERCHANTS / TRADE"], ["error", "ERRORS"],
	["npc", "NPC SPEECH"]]
## [id, name, the types it shows at first]
const TABS := [
	# GENERAL is people talking and nothing else (owner 2026-12-04: it "has the combat and loot logs in it. Should only
	# be /zone /say /yell" - they came in as system messages, which it showed): the channels people speak on. What the
	# game says (system, errors, command output) is with the combat log; NPCs and emotes are LOCAL.
	["general", "GENERAL", ["say", "yell", "zone", "rvr", "group", "guild", "officer", "alliance", "broadcast", "advice",
			"chatgroup"]],
	["local", "LOCAL", ["say", "yell", "emote", "npc"]],
	["loot", "LOOT", ["loot", "merchant"]],
	["combat", "COMBAT", ["combat", "combat_others", "damage_taken", "spells", "resists", "system", "error", "help"]]]
const TYPES_VERSION := 2                         # (a tab's kept types from before this are dropped once: the new split)
const DEFAULTS := {                              # (each window's types as they were: the options' old two columns)
	"main": ["say", "yell", "zone", "rvr", "group", "guild", "officer", "alliance", "broadcast", "emote", "advice", "chatgroup",
			"help", "npc"],
	"combat": ["system", "combat", "combat_others", "damage_taken", "spells", "resists", "loot", "merchant", "error"]}
## Each message type's ink on the parchment.
const COLORS := {"system": Color(0.36, 0.26, 0.10), "say": Color(0.22, 0.12, 0.06), "help": Color(0.10, 0.30, 0.50),
		"error": Color(0.62, 0.12, 0.08), "loot": Color(0.16, 0.40, 0.12), "merchant": Color(0.30, 0.34, 0.10),
		"zone": Color(0.55, 0.32, 0.04), "rvr": Color(0.62, 0.16, 0.10), "yell": Color(0.66, 0.14, 0.10),
		"group": Color(0.08, 0.32, 0.55), "guild": Color(0.10, 0.42, 0.14), "emote": Color(0.45, 0.30, 0.18),
		"combat": Color(0.50, 0.24, 0.06), "combat_others": Color(0.42, 0.34, 0.26), "damage_taken": Color(0.62, 0.12, 0.08),
		"spells": Color(0.26, 0.20, 0.52), "resists": Color(0.30, 0.22, 0.48), "npc": Color(0.32, 0.18, 0.30)}
const MAX_LINES := 600
const TAB_H := 16.0
const K_MIN := 0.7
const K_MAX := 1.9

var role := "main"                            # "main" (with the typing line and GENERAL) or "combat" (pulled-out tabs)
var types: Array = []                         # (every type its tabs show - for whoever asks)
var tabs: Array = []                          # [{id, name, types, lg (its log), button, unread}]
var current := ""
var text_k := 1.0
var _strip: HBoxContainer
var _tools: HBoxContainer
var _pop: Button
var _input: LineEdit
var _log: RichTextLabel                       # (the shown tab's log)


## Its sheet: parchment, as every window of ours.
func set_frame(frame_bitmap: String, _frame_rect := Rect2()) -> void:
	frame_name = frame_bitmap
	if frame:
		frame.queue_free()
	if size == Vector2.ZERO:
		size = Vector2(312, 120)
	var style: String = load("res://game/ui/ui_skin.gd").style_of("chat")   # (UI SETTINGS, owner 2026-12-06)
	frame = load("res://game/ui/parchment_skin.gd").paper(size) if style == "parchment" \
			else load("res://game/ui/ui_skin.gd").sheet(style, size)
	add_child(frame)
	move_child(frame, 0)
	_fit_frame()


func _fit_frame() -> void:
	if frame and frame.name == "Paper":
		load("res://game/ui/parchment_skin.gd").fit(frame, size)
	_layout()


func build() -> void:
	closable = false
	min_size = Vector2(200, 64)
	max_size = Vector2(1000, 560)
	var cfg := UiArt.load_settings()
	text_k = clampf(float(cfg.get_value("chat_" + window_id, "text_k", 1.0)), K_MIN, K_MAX)
	_strip = HBoxContainer.new()
	_strip.add_theme_constant_override("separation", 2)
	_strip.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_strip)
	_tools = HBoxContainer.new()
	_tools.add_theme_constant_override("separation", 2)
	add_child(_tools)
	_pop = _tool_button("^" if role == "main" else "v", "PULL THIS TAB OUT INTO ITS OWN WINDOW" if role == "main" else "PUT THIS TAB BACK IN THE CHAT")
	_pop.pressed.connect(_pop_pressed)
	var smaller := _tool_button("A-", "SMALLER TEXT")
	smaller.pressed.connect(func(): set_text_k(text_k - 0.1))
	var bigger := _tool_button("A+", "BIGGER TEXT")
	bigger.pressed.connect(func(): set_text_k(text_k + 0.1))
	if role == "main":
		_input = LineEdit.new()
		_input.add_theme_font_override("font", UiArt.font(true, "chat"))
		_input.visible = false
		_input.placeholder_text = "SAY SOMETHING, OR /COMMAND"
		_input.text_submitted.connect(_send)
		_input.gui_input.connect(func(e: InputEvent):
			if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
				stop_typing()
				_input.accept_event())
		add_child(_input)
		var out: Array = cfg.get_value("chat_tabs", "out", [])
		for t in TABS:
			if not String(t[0]) in out or String(t[0]) == "general":
				_add_tab(_make_tab(t, cfg))
		_show_tab(String(cfg.get_value("chat_tabs", "current", "general")))
	resized_by_user.connect(_layout)
	load("res://game/ui/parchment_skin.gd").dress_panel(self, "chat")
	apply_text()


func _tool_button(t: String, tip: String) -> Button:
	var b := UiArt.button(t, Vector2(20, TAB_H - 2), 8)
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	_tools.add_child(b)
	return b


## The main window's pulled-out tabs, into the other window (GameUI calls this once both are built).
func take_out_saved(main: ChatWindow) -> void:
	if role != "combat":
		return
	var cfg := UiArt.load_settings()
	var out: Array = cfg.get_value("chat_tabs", "out", [])
	for t in TABS:
		if String(t[0]) in out and String(t[0]) != "general":
			_add_tab(_make_tab(t, cfg))
	_show_tab(String(cfg.get_value("chat_tabs", "current_out", "")))
	visible = not tabs.is_empty()


func _make_tab(t: Array, cfg: ConfigFile) -> Dictionary:
	var id := String(t[0])
	var lg := RichTextLabel.new()
	lg.scroll_following = true
	lg.bbcode_enabled = true
	lg.selection_enabled = true
	lg.mouse_filter = Control.MOUSE_FILTER_PASS
	lg.set_meta("no_ink", true)                           # (its lines are inked as they come: COLORS)
	UiArt.themed(lg)
	var kept = cfg.get_value("chat_tabs", "types_" + id, null) if int(cfg.get_value("chat_tabs", "types_version", 1)) >= TYPES_VERSION else null
	return {"id": id, "name": String(t[1]), "types": kept if kept is Array else (t[2] as Array).duplicate(),
			"lg": lg, "button": null, "unread": false}


func _add_tab(tab: Dictionary) -> void:
	var lg: RichTextLabel = tab.lg
	if lg.get_parent():
		lg.get_parent().remove_child(lg)
	add_child(lg)
	lg.visible = false
	var b := TabButton.new()
	b.chat = self
	b.tab_id = String(tab.id)
	b.text = String(tab.name)
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, TAB_H)
	b.add_theme_font_override("font", UiArt.font(true))
	b.add_theme_font_size_override("font_size", 8)
	b.pressed.connect(_show_tab.bind(String(tab.id)))
	_strip.add_child(b)
	tab.button = b
	tabs.append(tab)
	_refresh_types()
	_style_tabs()


func _remove_tab(id: String) -> Dictionary:
	for i in tabs.size():
		if String(tabs[i].id) == id:
			var tab: Dictionary = tabs[i]
			tabs.remove_at(i)
			if tab.button:
				(tab.button as Control).queue_free()
				tab.button = null
			if current == id:
				current = ""
				_show_tab(String(tabs[0].id) if not tabs.is_empty() else "")
			_refresh_types()
			return tab
	return {}


func find_tab(id: String) -> Dictionary:
	for t in tabs:
		if String(t.id) == id:
			return t
	return {}


func _show_tab(id: String) -> void:
	if find_tab(id).is_empty():
		id = String(tabs[0].id) if not tabs.is_empty() else ""
	current = id
	_log = null
	for t in tabs:
		var on := String(t.id) == id
		(t.lg as Control).visible = on
		if on:
			_log = t.lg
			t.unread = false
	if _pop:
		_pop.visible = not tabs.is_empty() and (role != "main" or id != "general")
	_style_tabs()
	_layout()
	if id != "" and is_inside_tree():
		var cfg := UiArt.load_settings()
		cfg.set_value("chat_tabs", "current" if role == "main" else "current_out", id)
		UiArt.save_settings(cfg)


## The tabs' look: the shown one red-inked and underlined, one with unseen lines marked.
var _tab_style := ""


func _style_tabs() -> void:
	if _tab_style == "":
		_tab_style = String(load("res://game/ui/ui_skin.gd").style_of("chat"))
	for t in tabs:
		var b: Button = t.button
		if b == null:
			continue
		var on := String(t.id) == current
		b.text = String(t.name) + (" *" if bool(t.unread) and not on else "")
		var col := Color(0.55, 0.12, 0.06) if on else (Color(0.62, 0.40, 0.06) if bool(t.unread) else Color(0.30, 0.15, 0.08))
		var hover := Color(0.55, 0.12, 0.06)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.98, 0.92, 0.76, 0.9) if on else Color(0.86, 0.76, 0.56, 0.55)
		sb.border_color = Color(0.30, 0.15, 0.08, 0.55)
		if _tab_style != "parchment":                      # (stone / simple: dark tabs, light writing - UI SETTINGS)
			col = Color(1.0, 0.86, 0.5) if on else (Color(1.0, 0.7, 0.3) if bool(t.unread) else Color(0.78, 0.74, 0.66))
			hover = Color(1.0, 0.92, 0.7)
			if _tab_style == "stone":
				sb.bg_color = Color(0.25, 0.24, 0.23, 0.95) if on else Color(0.12, 0.12, 0.12, 0.75)
				sb.border_color = Color(0.62, 0.5, 0.28, 0.8)
			else:
				sb.bg_color = Color(0.2, 0.24, 0.3, 0.85) if on else Color(0.04, 0.05, 0.07, 0.55)
				sb.border_color = Color(0.8, 0.85, 0.95, 0.35)
		b.add_theme_color_override("font_color", col)
		b.add_theme_color_override("font_hover_color", hover)
		sb.set_border_width_all(1)
		sb.border_width_bottom = 0 if on else 1
		sb.set_corner_radius_all(2)
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		sb.set_meta("_washed", true)
		for k in ["normal", "hover", "pressed", "focus"]:
			b.add_theme_stylebox_override(k, sb)


func _refresh_types() -> void:
	var all: Array = []
	for t in tabs:
		for k in t.types:
			if not k in all:
				all.append(k)
	types = all


## A tab's types (Options > CHAT), kept.
func set_tab_types(id: String, t: Array) -> void:
	var tab := find_tab(id)
	if tab.is_empty():
		return
	tab.types = t
	_refresh_types()
	var cfg := UiArt.load_settings()
	if int(cfg.get_value("chat_tabs", "types_version", 1)) < TYPES_VERSION:      # (the old split's kept lists go)
		for tb in TABS:
			if cfg.has_section_key("chat_tabs", "types_" + String(tb[0])):
				cfg.erase_section_key("chat_tabs", "types_" + String(tb[0]))
		for tb2 in tabs:
			if String(tb2.id) != id:
				cfg.set_value("chat_tabs", "types_" + String(tb2.id), tb2.types)
		cfg.set_value("chat_tabs", "types_version", TYPES_VERSION)
	cfg.set_value("chat_tabs", "types_" + id, t)
	UiArt.save_settings(cfg)


## (the old two-box options, kept for anything that still calls it: the shown tab's types)
func set_types(t: Array) -> void:
	set_tab_types(current, t)


func set_text_k(k: float) -> void:
	text_k = clampf(snappedf(k, 0.05), K_MIN, K_MAX)
	var cfg := UiArt.load_settings()
	cfg.set_value("chat_" + window_id, "text_k", text_k)
	UiArt.save_settings(cfg)
	apply_text()


## Its text size: Options > Interface > TEXT AND FONTS ("chat"), times this window's A- / A+.
func apply_text() -> void:
	var fs := maxi(6, roundi(UiArt.tsize(10, "chat") * text_k))
	for t in tabs:
		var lg: RichTextLabel = t.lg
		lg.add_theme_font_override("normal_font", UiArt.font(false, "chat"))
		lg.add_theme_font_override("bold_font", UiArt.font(true, "chat"))
		lg.add_theme_font_size_override("normal_font_size", fs)
		lg.add_theme_font_size_override("bold_font_size", fs)
		lg.add_theme_color_override("default_color", Color(0.30, 0.15, 0.08))
	if _input:
		_input.add_theme_font_size_override("font_size", maxi(6, roundi(UiArt.tsize(9, "chat") * text_k)))
	_layout()


func _layout() -> void:
	if _strip == null:
		return
	_strip.position = Vector2(16, 2)
	_strip.size = Vector2(size.x - 16 - 72, TAB_H)
	_tools.position = Vector2(size.x - 70, 2)
	_tools.size = Vector2(68, TAB_H)
	var ih := maxf(16.0, UiArt.tsize(9, "chat") * text_k + 7.0) if _input else 0.0
	for t in tabs:
		var lg: RichTextLabel = t.lg
		lg.position = Vector2(8, TAB_H + 8)
		lg.size = Vector2(size.x - 14, size.y - TAB_H - 12 - (ih + 4.0 if _input else 0.0))
	if _input:
		_input.position = Vector2(6, size.y - 4 - ih)
		_input.size = Vector2(size.x - 12, ih)


func typing() -> bool:
	return _input != null and _input.visible and _input.has_focus()


func start_typing(prefill := "") -> void:
	if _input == null:
		return
	_input.visible = true
	_input.text = prefill
	_input.grab_focus()
	_input.caret_column = prefill.length()


func stop_typing() -> void:
	if _input == null:
		return
	_input.release_focus()
	_input.visible = false
	_input.text = ""


## A message of one type, into every tab of this window that shows that type (GameUI sends every message to both
## windows; a tab lives in only one of them).
func add_line(text: String, kind := "system") -> void:
	var c: Color = load("res://game/ui/parchment_skin.gd").adapt(self, COLORS.get(kind, Color(0.30, 0.15, 0.08)))
	var line := "[color=#%s]%s[/color]\n" % [c.to_html(false), text.replace("[", "[lb]")]
	var marked := false
	for t in tabs:
		if not kind in t.types:
			continue
		var lg: RichTextLabel = t.lg
		lg.append_text(line)
		if lg.get_paragraph_count() > MAX_LINES:
			lg.remove_paragraph(0)
		if String(t.id) != current and not bool(t.unread):
			t.unread = true
			marked = true
	if marked:
		_style_tabs()


func scroll(pages: int) -> void:
	if _log == null:
		return
	var sb := _log.get_v_scroll_bar()
	sb.value += pages * _log.size.y * 0.9


## The other chat window (the main one's pulled-out tabs live there).
func _other() -> ChatWindow:
	var ui = get_parent().get_parent() if get_parent() else null
	if ui == null:
		return null
	var o = ui.get("chat_combat") if role == "main" else ui.get("chat")
	return o as ChatWindow


func _pop_pressed() -> void:
	if role == "main":
		pull_out(current)
	else:
		put_back(current)


## A tab out of the main window into the other (shown), or back.
func pull_out(id: String) -> void:
	var o := _other()
	if o == null or role != "main" or id == "general" or find_tab(id).is_empty():
		return
	var tab := _remove_tab(id)
	o._add_tab(tab)
	o._show_tab(id)
	o.apply_text()
	if not o.visible:
		o.show_window()
	_save_out()


func put_back(id: String) -> void:
	var o := _other()
	if o == null or role == "main" or find_tab(id).is_empty():
		return
	var tab := _remove_tab(id)
	o._add_tab(tab)
	o._show_tab(id)
	o.apply_text()
	if tabs.is_empty():
		hide_window()
	_save_out()


func _save_out() -> void:
	var main := self if role == "main" else _other()
	if main == null:
		return
	var out: Array = []
	for t in TABS:
		if main.find_tab(String(t[0])).is_empty():
			out.append(String(t[0]))
	var cfg := UiArt.load_settings()
	cfg.set_value("chat_tabs", "out", out)
	UiArt.save_settings(cfg)


## A tab dropped on this window's tabs: taken in.
func take_dropped(id: String) -> void:
	if not find_tab(id).is_empty():
		return
	if role == "main":
		var o := _other()
		if o:
			o.put_back(id)
	else:
		var o := _other()
		if o:
			o.pull_out(id)


## A tab's button: click to show it; drag it out of the window to pull it out, onto the other window's tabs to move
## it there.
class TabButton extends Button:
	var chat: ChatWindow
	var tab_id := ""

	func _get_drag_data(_p: Vector2) -> Variant:
		if tab_id == "general":
			return null
		var l := Label.new()
		l.text = text
		set_drag_preview(l)
		return {"kind": "chat_tab", "id": tab_id, "from": chat.role}

	func _can_drop_data(_p: Vector2, data: Variant) -> bool:
		return data is Dictionary and String(data.get("kind", "")) == "chat_tab" and String(data.get("from", "")) != chat.role

	func _drop_data(_p: Vector2, data: Variant) -> void:
		chat.take_dropped(String(data.id))

	func _notification(what: int) -> void:
		# dragged off its window and let go anywhere else: pulled out (from the chat) / put back (from the other)
		if what == NOTIFICATION_DRAG_END and chat and is_instance_valid(chat) and tab_id != "general":
			var vp := get_viewport()
			if vp and not vp.gui_is_drag_successful() and _dragging:
				_dragging = false
				var mp := chat.get_global_mouse_position()
				if not chat.get_global_rect().has_point(mp):
					if chat.role == "main":
						chat.pull_out(tab_id)
					else:
						chat.put_back(tab_id)
		if what == NOTIFICATION_DRAG_BEGIN:
			var d = get_viewport().gui_get_drag_data()
			_dragging = d is Dictionary and String(d.get("kind", "")) == "chat_tab" and String(d.get("id", "")) == tab_id

	var _dragging := false


## /macro <name> <command>: the client's own macro command (owner 2026-10-11: "/macro bard /spawn bard") - a macro
## in the first empty quickbar slot. True when the line was a /macro.
func _macro(text: String) -> bool:
	var parts := text.split(" ", false, 2)
	if parts.is_empty() or String(parts[0]).to_lower() != "/macro":
		return false
	if parts.size() < 3:
		PlayerData.message.emit("Usage: /macro <name> <command>", "help")
		return true
	# the macro on the mouse pointer, as the client gave it: click a quickbar slot to put it there (owner 2026-10-11)
	var name := String(parts[1]).substr(0, PlayerData.MACRO_NAME_MAX)
	var preview := Panel.new()
	preview.size = Vector2(32, 32)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.6)
	sb.border_color = UiArt.GOLD_HI
	sb.set_border_width_all(1)
	preview.add_theme_stylebox_override("panel", sb)
	var l := UiArt.label(name.to_upper(), 7, UiArt.GOLD_HI)
	l.size = preview.size
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	preview.add_child(l)
	force_drag({"kind": "macro", "id": String(parts[2]), "icon": -1, "name": name, "border": -1}, preview)
	PlayerData.message.emit("Macro %s created. Place it on a quickbar." % name, "system")
	return true


## The old client's own commands (game.dll's command table: &face &stick &follow &qbar &realmwar &rw &quit ...), handled
## here in the server's game - the server has none of them and answered "no such command" or took another command
## that starts the same way. /quit and /logout: the server's /quit (sit, its countdown, saved, the character screen).
func _client_command(text: String) -> bool:
	if not text.begins_with("/"):
		return false
	var parts := text.substr(1).split(" ", false)
	var cmd := String(parts[0]).to_lower() if parts.size() > 0 else ""
	var rest := text.substr(cmd.length() + 1).strip_edges()
	# the developer tools (owner 2026-11-11: "Make me a GM would enable some of the dev tools ... Otherwise those are
	# off"): the launcher starts the game with --dev when Make Me a GM is on (BootSettings.dev)
	if cmd in ["look", "light", "lights"] and not BootSettings.gm():
		PlayerData.message.emit("That is a GM tool: turn on GM MODE (Options > Tools), or tick Make Me a GM in the launcher.", "system")
		return true
	match cmd:
		"follow", "stick", "face":
			PlayerData.track_requested.emit(cmd)
		"realmwar", "rw":
			PlayerData.window_toggle.emit("warmap")
		"lightlog":                                        # the light watch's report now (world/light_watch.gd)
			PlayerData.message.emit(preload("res://game/world/light_watch.gd").report_now(), "system")
		"quiver":                                          # the quiver window (QuiverWindow)
			PlayerData.window_toggle.emit("quiver")
		"poisons", "poisonbag":                            # the poison bag (PoisonWindow)
			PlayerData.window_toggle.emit("poisons")
		"potions", "potionbag":                            # the potion bag (PotionWindow)
			PlayerData.window_toggle.emit("potions")
		"look":                                            # the look panel (ui/look_panel.gd): tune the remastered look
			var lv := get_tree().current_scene
			if lv and lv.has_method("toggle_look_panel"):
				lv.call("toggle_look_panel")
		"build", "gmbuild":                                # the GM build tool (world/gm_build_tool.gd)
			var bv := get_tree().current_scene
			if bv and bv.has_method("build_tool_toggle"):
				bv.call("build_tool_toggle")
		"light", "lights":                                 # lights you place yourself (world/placed_lights.gd)
			var v := get_tree().current_scene
			if v and v.has_method("light_command"):
				v.call("light_command", rest)
		"qbar":
			var ui := get_parent().get_parent() as GameUI
			var args := rest.split(" ", false)
			if args.size() == 0 or ui == null:
				PlayerData.message.emit("Usage: /qbar [bank#] [quickbar#(defaults to 1)]", "help")
			else:
				var qb := clampi(int(args[1]) if args.size() > 1 else 1, 1, 3)
				ui.quickbars[qb - 1].set_bank(clampi(int(args[0]), 1, 10) - 1)
		"quit", "q", "logout":
			Server.quit_world(false)
		"train" when rest == "":                            # the trainer window, anywhere (TrainWindowHandler; owner
			Server.client.call("TrainWindow")              # 2026-10-14: /train didn't open it away from a trainer)
		_:
			return false
	return true


## A line typed by a macro (the quickbar): as if typed here.
func run_line(text: String) -> void:
	_send(text)


func _send(text: String) -> void:
	stop_typing()
	text = text.strip_edges()
	if text == "":
		return
	if _macro(text):                                       # a client command: never sent to the server
		return
	if text.to_lower() == "/loc" or text.to_lower().begins_with("/loc "):
		# the client's own /loc (game.dll "%s: loc=%d,%d,%d dir=%d"), never the server's - which has none and took it
		# for /loco (owner 2026-10-14: "/loc ... shows loc in chat clearly like the old client did")
		var v := get_tree().current_scene
		if v and v.has_method("loc_line"):
			PlayerData.message.emit(String(v.call("loc_line")), "system")
		return
	if text.to_lower() == "/weather" or text.to_lower().begins_with("/weather "):
		_weather_command(text.substr(8).strip_edges().to_lower())
		return
	if Server.active:                                      # the server's game: every line and command goes to it, as the old
		if not _client_command(text):                      # client sent them (its replies come back as server messages) -
			Server.command(text)                           # except the client's own commands
		return
	add_line(text, "say")                                   # no server (test runs): the line is only shown - the
	                                                       # old standalone game's own commands went 2026-11-15


const WeatherModel := preload("res://game/weather_model.gd")
const Clock := preload("res://game/world_clock.gd")


## /weather (owner 2026-11-29): the weather where you stand, what's coming from the west, the date and season. And to
## look at them without waiting: /weather preview <kind>, /weather season <spring|summer|autumn|winter>,
## /weather snow <0-100>, /weather time <hour>, /weather date <day> <month 1-12>, /weather off (the real weather and
## clock again).
func _weather_command(arg: String) -> void:
	var v := get_tree().current_scene
	var sky = v.get("sky") if v else null
	if sky == null or not sky is SkySystem:
		PlayerData.message.emit("There is no sky here.", "system")
		return
	var parts := arg.split(" ", false)
	if parts.size() >= 1 and parts[0] == "off":
		sky.wx_forced = -1
		sky.season_forced = -1
		sky.snow_forced = -1.0
		sky._snow_left = 0.0
		sky._shift_s = 0.0
		sky._wx_left = 0.0
		PlayerData.message.emit("Weather: the real weather and clock again.", "system")
		return
	if parts.size() >= 2 and parts[0] == "preview":
		var k := WeatherModel.KINDS.find(" ".join(parts.slice(1)))
		if k < 0:
			PlayerData.message.emit("Weather kinds: " + ", ".join(WeatherModel.KINDS), "system")
			return
		sky.wx_forced = k
		sky._wx_left = 0.0
		PlayerData.message.emit("Weather preview: %s (/weather off to stop)." % WeatherModel.KINDS[k], "system")
		return
	if parts.size() >= 2 and parts[0] == "season":
		var sn := WeatherModel.SEASONS.find(parts[1])
		if sn < 0:
			PlayerData.message.emit("Seasons: spring, summer, autumn, winter.", "system")
			return
		sky.season_forced = sn
		sky._wx_left = 0.0
		PlayerData.message.emit("Season preview: %s (/weather off to stop)." % parts[1], "system")
		return
	if parts.size() >= 2 and parts[0] == "snow":
		sky.snow_forced = clampf(float(parts[1]) / 100.0, 0.0, 1.0)
		sky._wx_left = 0.0
		PlayerData.message.emit("Snow on the ground: %d%% (/weather off to stop)." % int(sky.snow_forced * 100.0), "system")
		return
	if parts.size() >= 2 and parts[0] == "time":
		sky.set_hour(clampf(float(parts[1]), 0.0, 23.99))
		PlayerData.message.emit("Your clock: %s (/weather off for the world's)." % Clock.time_text(sky.hour()), "system")
		return
	if parts.size() >= 3 and parts[0] == "date":
		var day := clampi(int(parts[1]), 1, 31)
		var month := clampi(int(parts[2]), 1, 12)
		var doy := day - 1
		for m in month - 1:
			doy += int(Clock.MONTH_DAYS[m])
		sky.set_date(doy)
		PlayerData.message.emit("Your date: %s (/weather off for the world's)." % sky.calendar().date, "system")
		return
	if sky.dungeon:
		PlayerData.message.emit("No weather underground.", "system")
		return
	var zid := int(sky.zone.info.get("id", -1)) if sky.zone else -1
	var unix: float = sky.now_unix()
	var xy: Vector2 = sky.region_xy()
	var zm: float = sky.height_m()
	var w := WeatherModel.at(zid, xy.x, xy.y, zm, unix)
	var names := {0: "clear skies", 1: "fair, a few clouds", 2: "overcast", 3: "mist", 4: "drizzle", 5: "showers",
			6: "rain", 7: "a thunderstorm", 8: "snow flurries", 9: "snow", 10: "a blizzard", 11: "a gale",
			12: "a severe thunderstorm", 13: "a storm-force gale"}
	var cal: Dictionary = sky.calendar()
	var here := String(names[int(w.kind)])
	if float(w.cell) > 0.2:
		here += " - a storm cell passing over"
	var ol := WeatherModel.outlook(zid, xy.x, xy.y, zm, unix)
	PlayerData.message.emit("Weather here: %s, %d C (%s). %s" % [here, int(round(float(w.temp))),
			String(WeatherModel.TYPES[int(w.type)]), " ".join(ol.get("lines", []))], "system")
	var feast := String(cal.feast)
	PlayerData.message.emit("%s, %s%s. Sunrise %s, sunset %s. Climate here: %s." % [cal.time, cal.date,
			(" - " + feast) if feast != "" else "", Clock.time_text(float(cal.rise)), Clock.time_text(float(cal.set)),
			WeatherModel.climate_name(zid).replace("_north", " (north)")], "system")
