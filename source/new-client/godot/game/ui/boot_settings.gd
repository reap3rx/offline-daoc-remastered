extends Node
## Autoload "BootSettings": applies the player's saved display settings (window mode, resolution, frame cap) the
## moment the game starts, before the login screen - they used to apply only once the world loaded, so the game
## opened windowed and switched on entering (owner 2026-10-09). Test runs (--ui-test, --shots ...) are left alone so
## they stay in their own window. Options > VIDEO applies changes through apply_display() too.
## Modes: "windowed" (a normal window at the resolution), "borderless" (a borderless window over the whole screen),
## "fullscreen" (exclusive full screen) - the last two render the world at the chosen resolution (res_scale).

const TEST_FLAGS := ["ui-test", "ui-shots", "shots", "probe", "live-probe", "tour", "bench", "pregame-shot", "login-shot"]

## Developer mode (owner 2026-10-13: "make sure debug mode like ctrl f12 is disabled on the godot release"): the debug
## text (Ctrl+F12), the bot inspector (Ctrl+F11) and the Ctrl+F1..F11 test keys work only with a dev_mode.txt file in
## the game folder (godot/ - the owner's working copy has one; a release package leaves it out) or --dev on the
## command line; test runs always. Everything else is the same either way.
static var dev: bool = _dev_mode()


## The GM tools (/look, /light, the debug text, the bot inspector, the Ctrl+F test keys, the hair fit sliders): on
## with the launcher's Make Me a GM (dev) or with GM MODE switched on in game - Options > Tools, the account's level
## the server sends (#PRIV, DevMode.cs). Owner 2026-11-30: "I'd like all GM functions enabled when you enable this
## mode in the options menu" (/look said to tick Make Me a GM even in GM mode).
static func gm() -> bool:
	return dev or Server.priv_level > 1


static func _dev_mode() -> bool:
	if FileAccess.file_exists("res://dev_mode.txt"):
		return true
	for a in OS.get_cmdline_user_args():
		if a == "--dev" or a.trim_prefix("--").split("=")[0] in TEST_FLAGS:
			return true
	return false


func _ready() -> void:
	# the window's name (owner 2026-11-11: Offline DAoC Remastered) - set here, not as the project's name, which names
	# the folder every player's settings live in
	DisplayServer.window_set_title("Offline DAoC Remastered")
	UiArt.warm_fonts()
	_build_fps_counter()
	for a in OS.get_cmdline_user_args():
		if a.trim_prefix("--").split("=")[0] in TEST_FLAGS:
			report = "a test run: left as it is"
			return
	var cfg := UiArt.load_settings()
	var why := ""
	if cfg.get_sections().is_empty():
		why = "no settings found" if not FileAccess.file_exists(UiArt.settings_path) else "the settings file couldn't be read"
	elif not (cfg.has_section_key("display", "window_mode") or cfg.has_section_key("display", "resolution")):
		why = "no display settings saved yet"
	if why != "":
		# the spare copy of the display settings (written beside the file with every save that had them)
		var spare := ConfigFile.new()
		if UiArt.settings_path == "user://settings.cfg" and spare.load(UiArt.DISPLAY_COPY) == OK \
				and (spare.has_section_key("display", "window_mode") or spare.has_section_key("display", "resolution")):
			print("[display] %s - the spare copy (%s) used" % [why, ProjectSettings.globalize_path(UiArt.DISPLAY_COPY)])
			_spare = why
			if why == "no display settings saved yet":     # (put back in the file, which read fine otherwise)
				for k in spare.get_section_keys("display"):
					cfg.set_value("display", k, spare.get_value("display", k))
				UiArt.save_settings(cfg)
			cfg = spare
		else:
			report = why
			print("[display] %s (%s)" % [report, ProjectSettings.globalize_path(UiArt.settings_path)])
			if cfg.get_sections().is_empty():
				return
	if cfg.has_section_key("display", "fps_cap"):
		apply_fps(int(cfg.get_value("display", "fps_cap", 0)))
	# the monitor it was kept on (a work PC's second screen: the game came up on the other one, not at 4K)
	var screen := int(cfg.get_value("display", "screen", -1))
	if screen >= 0 and screen < DisplayServer.get_screen_count() and screen != DisplayServer.window_get_current_screen():
		DisplayServer.window_set_current_screen(screen)
	show_fps(bool(cfg.get_value("display", "show_fps", false)))
	if cfg.has_section_key("display", "window_mode") or cfg.has_section_key("display", "resolution"):
		_keep_display(String(cfg.get_value("display", "window_mode", "windowed")), cfg.get_value("display", "resolution", []), screen)
	else:
		report = "no display settings saved yet"
		print("[display] %s (%s)" % [report, ProjectSettings.globalize_path(UiArt.settings_path)])


## What happened to the saved display at start, for Options > VIDEO (owner 2026-11-14: the work PC still came up windowed
## and smaller, on its one screen - this shows why without digging in the log).
static var report := ""
var _spare := ""


## The saved window, applied - and again a moment later if the window has come out otherwise (owner 2026-11-14: on the
## work PC the game "still" came up windowed after KEEP. A window moved onto a screen with another scaling is resized
## by Windows to keep its size in that screen's scale, and the window isn't shown yet when this first runs; on one
## screen at 100% neither happens, which is why the main PC never showed it). What was asked and what came out go in
## the log (user://logs/godot.log) under [display].
func _keep_display(mode: String, res, screen: int) -> void:
	apply_display(mode, res)
	print("[display] saved: %s %s on screen %d - applied" % [mode, str(res), screen])
	for wait in [0.0, 0.4, 1.5]:
		if wait > 0.0:
			await get_tree().create_timer(wait).timeout
		else:
			await get_tree().process_frame
			await get_tree().process_frame
		if display_matches(mode, res):
			continue
		print("[display] came out %s: applied again" % _now_text())
		apply_display(mode, res)
	print("[display] now %s" % _now_text())
	var w := DisplayServer.window_get_size()
	report = "%s %s saved; the window is %d x %d%s%s" % [mode.to_upper(), ("%d X %d" % [int(res[0]), int(res[1])]) if res is Array and res.size() == 2 else "",
			w.x, w.y, "" if display_matches(mode, res) else " - NOT AS SAVED",
			"" if _spare == "" else " (from the spare copy: %s)" % _spare]


static func _now_text() -> String:
	var s := DisplayServer.window_get_current_screen()
	return "screen %d (%s), window %s at %s, mode %d, borderless %s" % [s, str(DisplayServer.screen_get_size(s)),
			str(DisplayServer.window_get_size()), str(DisplayServer.window_get_position()), DisplayServer.window_get_mode(),
			str(DisplayServer.window_get_flag(DisplayServer.WINDOW_FLAG_BORDERLESS))]


## Is the window as the saved settings have it?
static func display_matches(mode: String, res) -> bool:
	var screen := DisplayServer.window_get_current_screen()
	var full := DisplayServer.screen_get_size(screen)
	match mode:
		"fullscreen":
			return DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
		"borderless":
			return DisplayServer.window_get_flag(DisplayServer.WINDOW_FLAG_BORDERLESS) \
					and DisplayServer.window_get_size() == full \
					and DisplayServer.window_get_position() == DisplayServer.screen_get_position(screen)
		_:
			var want := Vector2i(int(res[0]), int(res[1])) if res is Array and res.size() == 2 else full
			return DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_WINDOWED \
					and not DisplayServer.window_get_flag(DisplayServer.WINDOW_FLAG_BORDERLESS) \
					and DisplayServer.window_get_size() == want.min(full)


static func apply_fps(cap: int) -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED if cap < 0 else DisplayServer.VSYNC_ENABLED)
	Engine.max_fps = maxi(cap, 0)


## The world's render size against the window (owner 2026-11-08: a lower resolution in borderless left a small window
## in the middle of the screen, "not stretched to take up my whole screen as it should"): borderless and full screen
## always cover the screen; a resolution below the screen's renders the 3D world at that size and stretches it, the
## interface staying sharp at the screen's own. Graphics.apply_viewport multiplies its render scale by this.
static var res_scale := 1.0


static func apply_display(mode: String, res) -> void:
	var screen := DisplayServer.window_get_current_screen()
	var full := DisplayServer.screen_get_size(screen)
	var want := Vector2i(int(res[0]), int(res[1])) if res is Array and res.size() == 2 else full
	if mode == "fullscreen":
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
	else:
		if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, mode == "borderless")
		if mode == "borderless":                           # (the whole screen, whatever the resolution)
			DisplayServer.window_set_size(full)
			DisplayServer.window_set_position(DisplayServer.screen_get_position(screen))
		else:
			var area := DisplayServer.screen_get_usable_rect(screen)
			var size := want.min(full)
			DisplayServer.window_set_size(size)
			DisplayServer.window_set_position(area.position + (area.size - size) / 2)
	res_scale = 1.0
	if mode != "windowed" and want.y > 0 and want.y < full.y:
		res_scale = clampf(float(want.y) / float(full.y), 0.25, 1.0)
	var g := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Graphics") if Engine.get_main_loop() else null
	if g:
		g.apply_viewport()


# ---------------------------------------------------------------- the FPS counter (owner 2026-11-08: "an FPS counter that I
# can tick on ... small in one of the corners of the screen (probably top left)"): Options > VIDEO, [display] show_fps
var _fps_layer: CanvasLayer
var _fps_label: Label
var _fps_t := 0.0


func _build_fps_counter() -> void:
	_fps_layer = CanvasLayer.new()
	_fps_layer.layer = 120
	_fps_layer.visible = false
	add_child(_fps_layer)
	_fps_label = Label.new()
	_fps_label.position = Vector2(6, 4)
	_fps_label.add_theme_font_size_override("font_size", 13)
	_fps_label.add_theme_color_override("font_color", Color(0.95, 0.9, 0.6))
	_fps_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_fps_label.add_theme_constant_override("outline_size", 4)
	_fps_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fps_layer.add_child(_fps_label)
	set_process(false)


func show_fps(on: bool) -> void:
	if _fps_layer == null:
		return
	_fps_layer.visible = on
	set_process(on)
	_fps_t = 1.0


func _process(delta: float) -> void:
	_fps_t += delta
	if _fps_t >= 0.25:                                     # (four times a second: readable, not flickering)
		_fps_t = 0.0
		_fps_label.text = "%d FPS" % roundi(Engine.get_frames_per_second())
