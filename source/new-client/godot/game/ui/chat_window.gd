class_name ChatWindow
extends ClassicWindow
## One chat box. The game has two, as separate windows (owner 2026-10-09: "two separate boxes like the new
## version" - default.ini ChatWindow0 "Main" and ChatWindow1 "Combat"):
##   Main   - chat (say, group, guild, zone, realm defense ...) with the typing line at its bottom. No tells: since
##            2026-11-16 all talk is aloud (/say - bubbles over heads) but for the zone (/z) and realm defense (/rvr)
##            channels, where your realm asks for and answers help
##   Combat - combat, spells, loot and system messages (the client's "PageUpSys / PageDownSys" box; patch 1.65 added
##            a toggleable "Resists Changed" channel to it)
## Each box moves by its corner handle, resizes by its top or right edge, and shows the message types chosen for it
## in Options > CHAT (saved in settings [chat_<id>]). The client keeps 65 per-channel switches per chat window
## (default.ini ChatChannels0 / 1, SystemMessages0 / 1); its names for them are in its text tables (not decoded
## yet), so the type names below are ours, grouped like the client's chat tabs.
## Placement (owner 2026-10-09): the combat box on top, the chat box below it at the bottom left. Frame: chatext.bmp
## holds two stacked 512x64 boxes; Combat uses the upper one, Main the lower, each as a nine-patch.

const TYPES := [
	["say", "SAY"], ["yell", "YELLS"], ["zone", "ZONE (/Z)"], ["rvr", "REALM DEFENSE (/RVR)"], ["group", "GROUP"], ["guild", "GUILD"],
	["officer", "OFFICER"],
	["alliance", "ALLIANCE"], ["broadcast", "BROADCAST"], ["emote", "EMOTES"], ["advice", "ADVICE"],
	["chatgroup", "CHAT GROUP"], ["help", "HELP / COMMANDS"], ["system", "SYSTEM MESSAGES"], ["combat", "YOUR COMBAT"],
	["combat_others", "OTHERS' COMBAT"], ["damage_taken", "DAMAGE TAKEN"], ["spells", "SPELLS"],
	["resists", "RESISTS CHANGED"], ["loot", "LOOT / MONEY"], ["merchant", "MERCHANTS / TRADE"], ["error", "ERRORS"],
	["npc", "NPC SPEECH"]]
const DEFAULTS := {
	"main": ["say", "yell", "zone", "rvr", "group", "guild", "officer", "alliance", "broadcast", "emote", "advice", "chatgroup",
			"help", "npc"],
	"combat": ["system", "combat", "combat_others", "damage_taken", "spells", "resists", "loot", "merchant", "error"]}
const COLORS := {"system": Color(0.95, 0.9, 0.6), "say": Color(1, 1, 1), "help": Color(0.6, 0.85, 1.0),
		"error": Color(1.0, 0.5, 0.4), "loot": Color(0.6, 1.0, 0.6), "zone": Color(1.0, 0.8, 0.45),
		"rvr": Color(1.0, 0.5, 0.45), "yell": Color(1.0, 0.42, 0.36),
		"group": Color(0.55, 0.85, 1.0), "guild": Color(0.5, 1.0, 0.5), "emote": Color(1.0, 0.85, 0.6),
		"combat": Color(1.0, 0.75, 0.55), "spells": Color(0.75, 0.75, 1.0)}

var role := "main"                            # "main" (with the typing line) or "combat"
var types: Array = []
var _log: RichTextLabel
var _input: LineEdit


## The box frame: the upper chatext box for Main, the lower for Combat, stretched as a nine-patch.
func set_frame(frame_bitmap: String, frame_rect := Rect2()) -> void:
	frame_name = frame_bitmap
	if frame:
		frame.queue_free()
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.scale = Vector2(0.25, 0.25)
	var np := NinePatchRect.new()
	np.texture = UiArt.tex(frame_bitmap)
	np.region_rect = Rect2(0, (0 if role == "combat" else 64) * UiArt.K, 512 * UiArt.K, 64 * UiArt.K)
	var sides := [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]
	var m := [3, 12, 12, 3]
	for i in 4:
		np.set_patch_margin(sides[i], int(m[i] * UiArt.K))
	np.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(np)
	add_child(holder)
	move_child(holder, 0)
	frame = holder
	if size == Vector2.ZERO:
		size = Vector2(312, 120)
	_fit_frame()


func _fit_frame() -> void:
	if frame and frame.get_child_count() > 0:
		frame.size = size * 4.0
		(frame.get_child(0) as Control).size = size * 4.0
	_layout()


func build() -> void:
	closable = role != "main"
	min_size = Vector2(160, 50)
	max_size = Vector2(900, 480)
	var cfg := UiArt.load_settings()
	types = cfg.get_value("chat_" + window_id, "types", (DEFAULTS[role] as Array).duplicate())
	# (2026-11-16: the zone and realm defense channels are new - a chat box saved before them gets them where it had
	# tells or broadcasts; tells are gone)
	if not cfg.get_value("chat_" + window_id, "zone_rvr", false):
		if "send" in types or "broadcast" in types:
			for k in ["zone", "rvr"]:
				if not k in types:
					types.append(k)
		types.erase("send")
		cfg.set_value("chat_" + window_id, "types", types)
		cfg.set_value("chat_" + window_id, "zone_rvr", true)
		UiArt.save_settings(cfg)
	# (yells got their own type the same day: a box with say gets them)
	if not cfg.get_value("chat_" + window_id, "yell_type", false):
		if "say" in types and not "yell" in types:
			types.append("yell")
		cfg.set_value("chat_" + window_id, "types", types)
		cfg.set_value("chat_" + window_id, "yell_type", true)
		UiArt.save_settings(cfg)
	_log = RichTextLabel.new()
	_log.scroll_following = true
	_log.bbcode_enabled = true
	_log.add_theme_font_override("normal_font", UiArt.font(false, "chat"))
	_log.add_theme_font_override("bold_font", UiArt.font(true, "chat"))
	_log.add_theme_color_override("default_color", UiArt.CREAM)
	_log.mouse_filter = Control.MOUSE_FILTER_PASS
	UiArt.themed(_log)
	add_child(_log)
	if role == "main":
		_input = LineEdit.new()
		_input.add_theme_font_override("font", UiArt.font(true, "chat"))
		_input.add_theme_color_override("font_color", UiArt.CREAM)
		var box := StyleBoxFlat.new()
		box.bg_color = Color(0, 0, 0, 0.6)
		box.set_content_margin_all(1)
		_input.add_theme_stylebox_override("normal", box)
		_input.add_theme_stylebox_override("focus", box)
		_input.visible = false
		_input.text_submitted.connect(_send)
		_input.gui_input.connect(func(e: InputEvent):
			if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
				stop_typing()
				_input.accept_event())
		UiArt.themed(_input)
		add_child(_input)
	resized_by_user.connect(_layout)
	apply_text()


## Its text size (Options > Interface > TEXT AND FONTS: "chat").
func apply_text() -> void:
	if _log == null:
		return
	_log.add_theme_font_size_override("normal_font_size", UiArt.tsize(10, "chat"))
	_log.add_theme_font_size_override("bold_font_size", UiArt.tsize(10, "chat"))
	if _input:
		_input.add_theme_font_size_override("font_size", UiArt.tsize(9, "chat"))
	_layout()


func _layout() -> void:
	if _log == null:
		return
	_log.position = Vector2(8, 12)
	_log.size = Vector2(size.x - 22, size.y - ((19.0 + maxf(15.0, UiArt.tsize(9, "chat") + 6.0)) if _input else 16.0))
	if _input:
		var ih := maxf(15.0, UiArt.tsize(9, "chat") + 6.0)
		_input.position = Vector2(6, size.y - 4 - ih)
		_input.size = Vector2(size.x - 20, ih)


func set_types(t: Array) -> void:
	types = t
	var cfg := UiArt.load_settings()
	cfg.set_value("chat_" + window_id, "types", types)
	UiArt.save_settings(cfg)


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


## A message of one type; shown only if this box has that type switched on (GameUI sends every message to both).
func add_line(text: String, kind := "system") -> void:
	if not kind in types:
		return
	var c: Color = COLORS.get(kind, UiArt.CREAM)
	_log.append_text("[color=#%s]%s[/color]\n" % [c.to_html(false), text.replace("[", "[lb]")])


func scroll(pages: int) -> void:
	var sb := _log.get_v_scroll_bar()
	sb.value += pages * _log.size.y * 0.9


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
	var w := WeatherModel.at(zid, xy.x, xy.y, unix)
	var names := {0: "clear skies", 1: "fair, a few clouds", 2: "overcast", 3: "mist", 4: "drizzle", 5: "showers",
			6: "rain", 7: "a thunderstorm", 8: "snow flurries", 9: "snow", 10: "a blizzard", 11: "a gale",
			12: "a severe thunderstorm", 13: "a storm-force gale"}
	var mins := int(round((1.0 - float(w.f)) * WeatherModel.step_s() / 60.0))
	var cal: Dictionary = sky.calendar()
	var here := String(names[int(w.kind)])
	if float(w.cell) > 0.2:
		here += " - a storm cell passing over"
	PlayerData.message.emit("Weather here: %s. From the west: %s, in about %d minutes." % [here, names[int(w.next)],
			maxi(mins, 1)], "system")
	var feast := String(cal.feast)
	PlayerData.message.emit("%s, %s%s. Sunrise %s, sunset %s. Climate here: %s." % [cal.time, cal.date,
			(" - " + feast) if feast != "" else "", Clock.time_text(float(cal.rise)), Clock.time_text(float(cal.set)),
			WeatherModel.climate_name(zid).replace("_north", " (north)")], "system")
