class_name OptionsWindow
extends ClassicWindow
## The options window (options.bmp 384x420: list area with the client's scroll track, buttons on the stone below).
## Five pages: VIDEO (resolution, window mode, frame cap - the settings the client kept on its loading /
## character-select screens - and the render quality, owner 2026-10-13: presets, view distance, shadows, lighting,
## anti-aliasing, textures, grass, reset to defaults; Graphics), AUDIO, CONTROLS (key presets RPG / FPS / MMO from
## the client's keyboard.dat, every action with two bindings, Mouse 4 / 5 and the wheel bindable, movement style),
## INTERFACE (UI scale), WINDOWS (put closed windows back - owner 2026-10-09). Spell-icon options are left out
## (owner: the client's default icon set). Saved in user://settings.cfg (keys in user://keybinds.cfg).

const HEALTH_PLATES := preload("res://game/npcs/health_plates.gd")
const FLOAT_TEXT := preload("res://game/ui/float_text.gd")
const PAGES := ["video", "audio", "controls", "interface", "chat", "tools", "controller", "text", "opacity", "names", "anim", "maps"]
const PAGE_NAMES := ["VIDEO", "AUDIO", "CONTROLS", "INTERFACE", "CHAT", "TOOLS"]
## TOOLS (owner 2026-11-21: "Instead of those windows, I'd like that to be a Tools tab. It will have a button for all of
## the tools you've made for me ... The ones that are behind the GM wall can be greyed out unless GM mode is
## activated"): [caption, command, GM only, opens a window, what it does].
const TOOLS := [
	["TIER TUNING", "/tier tune", false, true, "EACH CON TIER'S HITS, TAKES AND PRESS, LIVE"],
	["ZONE MARKS", "/zmark", false, true, "MARK A SPOT FOR THE ZONE'S DESIGN, WITH NOTES"],
	["BUILD TOOL", "!build_tool_toggle", true, true, "PLACE, NAME AND NOTE BUILDINGS AND PROPS IN THE WORLD"],
	["EVENTS", "/events", false, true, "THE EVENTS IN THIS ZONE"],
	["ZONE BUILD REPORT", "/zonebuild", true, false, "WHAT THE ZONE REBUILDS PLACED (CHAT)"],
	["CLASS GUIDE EXPORT", "/classguide", true, false, "WRITE EVERY CLASS TO CLASS-GUIDE.JSON"]]
const RESOLUTIONS := [Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900), Vector2i(1920, 1080),
		Vector2i(2560, 1080), Vector2i(2560, 1440), Vector2i(3440, 1440), Vector2i(3840, 2160)]
const FPS_CAPS := [0, 30, 60, 75, 90, 120, 144, 165, 240, -1]   # 0 = monitor refresh (vsync), -1 = unlimited
const VOLUMES := [["Master", "MASTER VOLUME"], ["Effects", "SOUND EFFECTS"], ["Ambient", "AMBIENCE"], ["Music", "MUSIC"]]

signal movement_changed(mode: String)

var ui: GameUI
var page := "video"
var settings := ConfigFile.new()
var _tabs := {}
var _scroll: ScrollContainer
var _list: VBoxContainer
var _capture := []                       # [action id, slot, button] while waiting for a key
var _status: Label
var _sliding := 0                        # sliders being dragged now (the window goes see-through: _process)
## The character-select screen's copy (owner 2026-11-08: "graphics options and everything else also need to be
## available in the options menu you can access in the character select screen"): no EDIT UI / CHARACTER SELECT.
var pregame := false
# a display change on trial (owner 2026-11-08: "I didn't see any option in game to confirm my setting changes"):
# picked, then APPLY; kept only once KEEP is pressed, put back after CONFIRM_S seconds otherwise
const CONFIRM_S := 15.0
var _pend_res = null                     # [w, h] picked, not yet applied
var _pend_mode := ""
var _trial := {}                         # {"mode", "res"} to go back to while a change is on trial
var _trial_left := 0.0
var _trial_label: Label


func build() -> void:
	settings.load(UiArt.settings_path)
	for i in PAGE_NAMES.size():                            # (CONTROLLER opens from CONTROLS: no tab of its own)
		var b := UiArt.button(PAGE_NAMES[i], Vector2(58, 18), 9)
		b.position = Vector2(9 + i * 59.5, 23)
		b.pressed.connect(show_page.bind(PAGES[i]))
		add_child(b)
		_tabs[PAGES[i]] = b
	_scroll = ScrollContainer.new()
	_scroll.position = Vector2(12, 47)
	_scroll.size = Vector2(362, 331)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var grab := StyleBoxFlat.new()
	grab.bg_color = UiArt.GOLD.darkened(0.15)
	grab.set_corner_radius_all(2)
	var sb := _scroll.get_v_scroll_bar()
	for k in ["grabber", "grabber_highlight", "grabber_pressed"]:
		sb.add_theme_stylebox_override(k, grab)
	sb.add_theme_stylebox_override("scroll", StyleBoxEmpty.new())
	sb.custom_minimum_size.x = 6
	add_child(_scroll)
	_list = VBoxContainer.new()
	_list.custom_minimum_size = Vector2(344, 0)
	_list.add_theme_constant_override("separation", 4)
	_scroll.add_child(_list)
	_status = UiArt.label("", 9, UiArt.GOLD_HI)
	_status.position = Vector2(12, 380)
	_status.size = Vector2(360, 12)
	_status.clip_text = true
	add_child(_status)
	var buttons := [["EDIT UI", _edit_ui], ["CHARACTER SELECT", _to_character_select], ["QUIT", _quit_game],
			["CLOSE", hide_window]]
	if pregame:
		buttons = [["QUIT", _quit_game], ["CLOSE", hide_window]]
	for i in buttons.size():
		var b := UiArt.button(buttons[i][0], Vector2(86, 20), 9)
		b.position = Vector2(11 + (i + (2 if pregame else 0)) * 91, 394)
		b.pressed.connect(buttons[i][1])
		add_child(b)
	apply_saved()
	show_page(page)


## EDIT UI (owner 2026-11-04): the options close and every movable piece of the HUD is framed to be dragged
## (game/ui/ui_editor.gd).
func _edit_ui() -> void:
	var ui := _game_ui()
	if ui == null:
		return
	hide_window()
	var ed = preload("res://game/ui/ui_editor.gd").new()
	ui.add_child(ed)
	ed.open(ui)


## A style picked in UI SETTINGS: everything already on screen takes it now (ParchmentSkin.restyle), the realm stand
## and the HUD's pieces with it.
var _restyle_due := false


func _restyle() -> void:
	if not _restyle_due:                                   # (once for a burst: the reset sets every row)
		_restyle_due = true
		_restyle_now.call_deferred()


func _restyle_now() -> void:
	_restyle_due = false
	var gui = _game_ui()
	if gui == null:
		return
	load("res://game/ui/parchment_skin.gd").restyle(gui)
	if gui.modern:
		var orb = gui.modern.get("orb")
		if orb and orb.get("stand") and orb.stand.has_method("build"):
			orb.stand.build()
	_hud_relayout()


## The modern HUD's pieces laid out again (a hotbar's size, the style buttons shown or hidden).
func _hud_relayout() -> void:
	var gui = _game_ui()
	if gui and gui.modern and gui.modern.has_method("layout"):
		gui.modern.layout()


func _game_ui() -> GameUI:
	var n: Node = self
	while n != null and not (n is GameUI):
		n = n.get_parent()
	return n as GameUI


## Apply the saved video / audio settings (called once when the world loads).
## Only what the player actually chose: an unset window mode leaves the window as the game started it (it used to
## force "windowed" and the owner saw full screen flip to a window on entering the world).
## The window mode / resolution / frame cap are applied at start-up (BootSettings); here only the volumes, whose
## buses exist once the world's audio is set up.
func apply_saved() -> void:
	_apply_volumes()


func _current_mode() -> String:
	if DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN, DisplayServer.WINDOW_MODE_FULLSCREEN]:
		return "fullscreen"
	return "borderless" if DisplayServer.window_get_flag(DisplayServer.WINDOW_FLAG_BORDERLESS) else "windowed"


func show_window() -> void:
	super.show_window()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if Server.active and not pregame:
		Server.command("/devmode status")                  # the GM switch's state, for TOOLS
		if not Server.priv_changed.is_connected(_on_priv):
			Server.priv_changed.connect(_on_priv)
	show_page(page)


func _on_priv() -> void:
	if visible and page == "tools":
		show_page("tools")


func hide_window() -> void:
	_capture = []
	Pad.cancel_capture()
	if not _trial.is_empty():                              # (closed with a change on trial: put back)
		_end_trial(false)
	super.hide_window()


func show_page(p: String) -> void:
	settings = UiArt.load_settings()
	if p == "windows":
		p = "tools"
	if not p in PAGES:
		p = "video"
	page = p
	_capture = []
	_status.text = ""
	Pad.cancel_capture()
	for k in _tabs:
		var lit: bool = k == p or (k == "controls" and p == "controller") or (k == "interface" and p in ["text", "opacity", "names", "anim", "maps"])
		_tabs[k].add_theme_color_override("font_color", Color(1, 0.8, 0.2) if lit else UiArt.CREAM)
	for c in _list.get_children():
		c.queue_free()
	match p:
		"video": _video()
		"audio": _audio()
		"controls": _controls()
		"interface": _interface()
		"chat": _chat()
		"tools": _tools()
		"windows": _tools()
		"controller": _controller()
		"text": _text_page()
		"opacity": _interface()
		"names": _names_page()
		"anim": _anim_page()
		"maps": _maps_page()
	_scroll.scroll_vertical = 0
	_fit_rows.call_deferred()


## Every row inside the window's width (owner 2026-11-21: the window didn't stretch to hold the sliders and dropdowns
## - a long label, or bigger text, pushed a row past the edge and the whole page with it): a row too wide wraps its
## label onto two lines and lets its buttons' words clip, so the controls stay in view.
func _fit_rows() -> void:
	if not is_instance_valid(_list):
		return
	var avail := _scroll.size.x - 10.0
	for row in _list.get_children():
		if not (row is HBoxContainer) or (row as Control).get_combined_minimum_size().x <= avail:
			continue
		for c in row.get_children():
			if c is Label and not (c as Label).clip_text:
				(c as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				(c as Label).custom_minimum_size.x = 40.0
			elif c is Label:
				(c as Label).custom_minimum_size.x = 40.0
			elif c is Button:
				(c as Button).clip_text = true


# --- rows -----------------------------------------------------------------------------------------------------

func _row(text: String, control: Control) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var l := UiArt.label(text, 10, UiArt.CREAM)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size = Vector2(40, 20)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART       # (a long label wraps: the control stays in the window)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(l)
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(control)
	_list.add_child(row)


func _heading(text: String) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 1)
	var l := UiArt.label(text, 12, UiArt.GOLD_HI)
	l.custom_minimum_size.y = 20
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	box.add_child(l)
	var line := ColorRect.new()
	line.color = UiArt.GOLD.darkened(0.35)
	line.custom_minimum_size = Vector2(0, 1)
	box.add_child(line)
	_list.add_child(box)


func _hint(text: String) -> void:
	var h := UiArt.label(text, 9, UiArt.DIM)
	h.autowrap_mode = TextServer.AUTOWRAP_WORD
	h.custom_minimum_size = Vector2(344, 0)
	_list.add_child(h)


func _choice(items: Array, selected: int, on_pick: Callable) -> OptionButton:
	var o := OptionButton.new()
	o.custom_minimum_size = Vector2(176, 20)
	o.focus_mode = Control.FOCUS_NONE
	o.clip_text = true
	o.fit_to_longest_item = false                          # every dropdown the same width
	o.add_theme_font_override("font", UiArt.font(true))
	o.add_theme_font_size_override("font_size", 9)
	o.add_theme_color_override("font_color", UiArt.CREAM)
	o.add_theme_color_override("font_hover_color", UiArt.GOLD_HI)
	o.add_theme_stylebox_override("normal", UiArt.bar_style(0))
	o.add_theme_stylebox_override("hover", UiArt.bar_style(1))
	o.add_theme_stylebox_override("pressed", UiArt.bar_style(2))
	o.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for it in items:
		o.add_item(String(it).to_upper())
	o.select(clampi(selected, 0, items.size() - 1))
	o.item_selected.connect(on_pick)
	UiArt.themed(o)
	var pop := o.get_popup()
	pop.add_theme_font_override("font", UiArt.font(true))
	pop.add_theme_font_size_override("font_size", 14)
	pop.add_theme_color_override("font_color", UiArt.CREAM)
	pop.add_theme_color_override("font_hover_color", UiArt.GOLD_HI)
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.07, 0.065, 0.06, 0.97)
	panel.border_color = UiArt.GOLD.darkened(0.3)
	panel.set_border_width_all(1)
	panel.set_content_margin_all(4)
	pop.add_theme_stylebox_override("panel", panel)
	var hov := StyleBoxFlat.new()
	hov.bg_color = Color(0.3, 0.22, 0.1, 0.9)
	pop.add_theme_stylebox_override("hover", hov)
	return o


func _slider(value: float, lo: float, hi: float, step: float, on_change: Callable) -> HSlider:
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(176, 20)
	s.focus_mode = Control.FOCUS_NONE
	var groove := StyleBoxFlat.new()
	groove.bg_color = Color(0.05, 0.05, 0.05)
	groove.border_color = UiArt.GOLD.darkened(0.45)
	groove.set_border_width_all(1)
	groove.content_margin_top = 2
	groove.content_margin_bottom = 2
	var fill := StyleBoxFlat.new()
	fill.bg_color = UiArt.GOLD.darkened(0.25)
	s.add_theme_stylebox_override("slider", groove)
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill)
	s.value_changed.connect(on_change)
	s.drag_started.connect(func(): _sliding += 1)
	s.drag_ended.connect(func(_c: bool): _sliding = maxi(0, _sliding - 1))
	return s


## See-through while a slider moves (owner 2026-11-16: "the option menu is in the way when you are trying to see what
## you're adjusting. Perhaps the window can go like 80% transparent"): dragged with the mouse, or taken with the pad's A.
func _process(delta: float) -> void:
	if not _trial.is_empty():
		_trial_tick(delta)
	var pad_slider = Pad.adjusting
	var sliding := _sliding > 0 or (pad_slider != null and is_instance_valid(pad_slider) and is_ancestor_of(pad_slider))
	var want := 0.22 if sliding else 1.0
	if not is_equal_approx(modulate.a, want):
		modulate.a = move_toward(modulate.a, want, delta * 5.0)


func _toggle(on: bool, on_change: Callable) -> Button:
	var b := UiArt.button("ON" if on else "OFF", Vector2(70, 18), 9)
	b.toggle_mode = true
	b.button_pressed = on
	b.toggled.connect(func(v: bool):
		b.text = "ON" if v else "OFF"
		on_change.call(v))
	return b


func _plate_opt(key: String, value) -> void:
	_save("nameplates", key, value)
	HEALTH_PLATES.reload()


## Re-read the file first: other parts of the UI write it too (window positions, chat boxes, quickbars), and
## writing back an old copy erased them - the owner's windows forgot their places after a quit.
func _save(section: String, key: String, value) -> void:
	settings = UiArt.load_settings()
	settings.set_value(section, key, value)
	UiArt.save_settings(settings)


# --- pages ----------------------------------------------------------------------------------------------------

func _video() -> void:
	_heading("DISPLAY")
	var saved_mode := String(settings.get_value("display", "window_mode", _current_mode()))
	var saved_res = settings.get_value("display", "resolution", [])
	var screen := DisplayServer.screen_get_size(DisplayServer.window_get_current_screen())
	var cur := Vector2i(int(saved_res[0]), int(saved_res[1])) if saved_res is Array and saved_res.size() == 2 \
			else (screen if saved_mode != "windowed" else DisplayServer.window_get_size())
	if _pend_res is Array:
		cur = Vector2i(int(_pend_res[0]), int(_pend_res[1]))
	var names := []
	var sel := 0
	var list := RESOLUTIONS.duplicate()
	list = list.filter(func(r: Vector2i): return r.x <= screen.x and r.y <= screen.y)
	if not list.has(screen):
		list.append(screen)
	for i in list.size():
		names.append("%d X %d" % [list[i].x, list[i].y])
		if list[i] == cur:
			sel = i
	# where the settings live and what the start made of them (owner 2026-11-14: the work PC kept coming up windowed)
	if BootSettings.report != "":
		_hint("AT START: %s. SETTINGS FILE: %s" % [BootSettings.report.to_upper(), ProjectSettings.globalize_path(UiArt.settings_path)])
	if UiArt.last_error != "":
		_hint("SAVING: %s" % UiArt.last_error.to_upper())
	if not _trial.is_empty():                              # a change on trial: keep it or go back
		_trial_label = UiArt.label("", 10, UiArt.GOLD_HI)
		_trial_label.autowrap_mode = TextServer.AUTOWRAP_WORD
		_trial_label.custom_minimum_size = Vector2(344, 0)
		_list.add_child(_trial_label)
		_trial_tick(0.0)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var keep := UiArt.button("KEEP", Vector2(110, 20), 9)
		keep.pressed.connect(func(): _end_trial(true))
		row.add_child(keep)
		var back := UiArt.button("REVERT", Vector2(110, 20), 9)
		back.pressed.connect(func(): _end_trial(false))
		row.add_child(back)
		_list.add_child(row)
	_row("RESOLUTION", _choice(names, sel, func(i: int):
		_pend_res = [list[i].x, list[i].y]
		_status.text = "PRESS APPLY TO TRY IT"))
	var modes := ["windowed", "fullscreen", "borderless"]
	var mode_now := _pend_mode if _pend_mode != "" else saved_mode
	_row("WINDOW MODE", _choice(["WINDOWED", "FULLSCREEN", "BORDERLESS WINDOWED"], modes.find(mode_now), func(i: int):
		_pend_mode = modes[i]
		_status.text = "PRESS APPLY TO TRY IT"))
	var apply := UiArt.button("APPLY", Vector2(176, 20), 9)
	apply.pressed.connect(_try_display)
	_row("", apply)
	_hint("BORDERLESS AND FULL SCREEN ALWAYS FILL THE SCREEN: A LOWER RESOLUTION THERE DRAWS THE WORLD AT THAT SIZE AND STRETCHES IT (FASTER), THE INTERFACE STAYING SHARP. A CHANGE IS KEPT ONLY WHEN YOU PRESS KEEP - OTHERWISE IT GOES BACK AFTER %d SECONDS." % int(CONFIRM_S))
	_row("SHOW FPS COUNTER", _toggle(bool(settings.get_value("display", "show_fps", false)), func(v: bool):
		_save("display", "show_fps", v)
		BootSettings.show_fps(v)))
	var caps := []
	for c in FPS_CAPS:
		caps.append("MONITOR REFRESH (VSYNC)" if c == 0 else ("UNLIMITED (NO VSYNC)" if c < 0 else "%d FPS" % c))
	_row("FRAME RATE CAP", _choice(caps, maxi(0, FPS_CAPS.find(int(settings.get_value("display", "fps_cap", 0)))),
			func(i: int):
		_save("display", "fps_cap", FPS_CAPS[i])
		_apply_fps(FPS_CAPS[i])))
	_quality()
	# the frame-rate governor and upscalers (Perf, owner 2026-10-10)
	_heading("PERFORMANCE")
	_hint("GPU: %s" % Perf.gpu_name.to_upper())
	var targets := []
	for t in Perf.TARGETS:
		targets.append("OFF (NO CULLING, FULL DETAIL)" if t == 0 else "%d FPS" % t)
	_row("FPS TARGET", _choice(targets, maxi(0, Perf.TARGETS.find(Perf.target_fps)), func(i: int):
		_save("performance", "target_fps", Perf.TARGETS[i])
		Perf.set_option("target_fps", Perf.TARGETS[i])))
	var fxd := []
	for n in Perf.FX_DETAIL_NAMES:
		fxd.append(n)
	_row("SPELL EFFECTS", _choice(fxd, Perf.fx_detail, func(i: int):
		_save("performance", "fx_detail", i)
		Perf.set_option("fx_detail", i)))
	_hint("HOW MANY SPELL EFFECTS STAY ON SCREEN WHEN THE GAME IS BUSY: REDUCED CUTS FAR AND EXTRA EFFECTS SOONER, BALANCED LETS THE FPS TARGET DECIDE, HIGH KEEPS A GENEROUS SHARE EVEN UNDER LOAD, MAXIMUM NEVER CUTS SPELL EFFECTS (YOUR OWN ALWAYS SHOW).")
	_hint("WITH A TARGET SET, DETAIL DROPS ONLY WHILE THE GAME IS BELOW IT (A RAID CROWD): FAR SPELL EFFECTS, FAR ANIMATION RATE, NPC SHADOWS, SOUND VOICES. IT COMES BACK WHEN THE SCENE CALMS.")
	_hint("OFF: NOTHING IS CULLED OR SIMPLIFIED - FOR HARDWARE THAT CAN BRUTE FORCE A FULL RAID.")


# --- VIDEO: render quality (Graphics) ------------------------------------------------------------------------

var _preset_buttons := {}


func _quality() -> void:
	_heading("QUALITY PRESET")
	var rec: Array = Graphics.recommended()
	_hint("RECOMMENDED FOR THIS PC: %s  (%s)" % [String(rec[0]).to_upper(), String(rec[1]).to_upper()])
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	_preset_buttons = {}
	for n in Graphics.PRESET_NAMES:
		var b := UiArt.button(n.to_upper(), Vector2(65, 20), 9)
		b.pressed.connect(func():
			Graphics.use_preset(n)
			_status.text = "%s QUALITY" % n.to_upper()
			show_page("video"))
		row.add_child(b)
		_preset_buttons[n] = b
	_list.add_child(row)
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 6)
	var use_rec := UiArt.button("USE RECOMMENDED", Vector2(168, 20), 9)
	use_rec.pressed.connect(func():
		Graphics.use_preset(String(rec[0]))
		_status.text = "%s QUALITY (RECOMMENDED)" % String(rec[0]).to_upper()
		show_page("video"))
	row2.add_child(use_rec)
	var reset := UiArt.button("RESET TO DEFAULTS", Vector2(168, 20), 9)
	reset.pressed.connect(func():
		Graphics.use_preset("defaults")
		_status.text = "GRAPHICS BACK TO THE DEFAULTS"
		show_page("video"))
	row2.add_child(reset)
	_list.add_child(row2)
	_hint("HIGH IS THE GAME'S DEFAULT. ANY CHANGE BELOW MAKES IT CUSTOM.")
	_mark_preset()

	_heading("VIEW DISTANCE")
	_gfx_slider("VIEW DISTANCE", "view_distance", 0.5, Graphics.VIEW_MAX, 0.1, func(v: float): return "%.1fX" % v)
	_hint("STRETCHES EACH ZONE'S FOG, HOW FAR OBJECTS ARE DRAWN AND HOW MANY ZONES AROUND YOU ARE LOADED. 1X IS THE ORIGINAL CLIENT'S LOOK; HIGH VALUES NEED MORE VIDEO MEMORY. DUNGEON FOG IS NEVER CHANGED.")

	_heading("SHADOWS")
	_gfx_toggle("SUN SHADOWS", "shadows")
	_gfx_choice("SHADOW DETAIL", "shadow_size", [1024, 2048, 4096, 8192],
			["LOW (1024)", "MEDIUM (2048)", "HIGH (4096)", "ULTRA (8192)"])
	_gfx_slider("SHADOW DISTANCE", "shadow_distance", 60.0, 600.0, 10.0, func(v: float): return "%d M" % int(v))
	_gfx_choice("SHADOW SOFTNESS", "shadow_filter", [0, 1, 2, 3, 4, 5],
			["0 - HARD", "1 - VERY LOW", "2 - LOW", "3 - MEDIUM", "4 - HIGH", "5 - ULTRA"])

	# your torch (owner 2026-12-04: a brightness setting - what it was is the most, and it goes lower)
	_heading("YOUR TORCH")
	var torch_slider := _slider(float(settings.get_value("display", "torch_brightness", 1.0)), 0.2, 1.0, 0.05, func(_v: float): pass)
	_row("TORCH BRIGHTNESS", torch_slider)
	var torch_label := (torch_slider.get_parent() as HBoxContainer).get_child(0) as Label
	torch_label.text = "TORCH BRIGHTNESS  %d%%" % roundi(torch_slider.value * 100.0)
	torch_slider.value_changed.connect(func(x: float):
		torch_label.text = "TORCH BRIGHTNESS  %d%%" % roundi(x * 100.0)
		_save("display", "torch_brightness", x)
		if ui and ui.player and ui.player.has_method("set_torch_brightness"):
			ui.player.set_torch_brightness(x))
	_hint("HOW BRIGHT YOUR TORCH (THE BELT LANTERN WITH REMASTERED LIGHTING) BURNS. 100% IS AS IT WAS.")

	_heading("REMASTERED LIGHTING")
	_gfx_toggle("REMASTERED LIGHTING", "remastered")
	_gfx_toggle("REAL-TIME BOUNCE LIGHT (SDFGI)", "gi")
	_hint("VOLUMETRIC FOG WITH SUN SHAFTS AND GLOWING TORCHES, MORNING AND NIGHT MIST, A NEWER TONE CURVE, BLOOM, INDIRECT LIGHT, EYES THAT ADJUST TO THE DARK AND A COLOUR MOOD FOR EACH REALM AND HOUR. OFF IS THE CLASSIC LOOK. WHILE ON, IT TURNS BLOOM AND INDIRECT LIGHT ON TOO, FIRES FLICKER AND CAST SHADOWS, YOUR TORCH BECOMES A BELT LANTERN AND SPELLS AND GLOWING WEAPONS LIGHT THEIR SURROUNDINGS. BOUNCE LIGHT LETS SUNLIT GROUND AND WALLS LIGHT THE SHADE BESIDE THEM (REMASTERED ONLY): IT REPLACES EACH ZONE'S OWN AMBIENT TINT, SO NIGHTS GO MUCH DARKER - OFF BY DEFAULT, TRY IT.")

	# (owner 2026-11-08: "an old 'lighting' section ... with SSAO and SSIL in it. Do these conflict with our remastered
	# lighting?" - remastered turns its own indirect light and bloom on, so those two only show for the classic look)
	_heading("LIGHTING")
	_gfx_choice("AMBIENT OCCLUSION (SSAO)", "ssao", [-1, 0, 1, 2, 3, 4],
			["OFF", "VERY LOW", "LOW", "MEDIUM", "HIGH", "ULTRA"])
	if bool(Graphics.value("remastered")):
		_hint("AMBIENT OCCLUSION DARKENS CREVICES AND CONTACT SHADOWS. REMASTERED LIGHTING BRINGS ITS OWN INDIRECT LIGHT AND BLOOM.")
	else:
		_gfx_toggle("INDIRECT LIGHT (SSIL)", "ssil")
		_gfx_toggle("BLOOM", "glow")
		_hint("AMBIENT OCCLUSION DARKENS CREVICES AND CONTACT SHADOWS; INDIRECT LIGHT BOUNCES COLOUR OFF NEARBY SURFACES; BLOOM MAKES SPELLS AND LIGHTS GLOW. THE LAST TWO ARE NEW TO THE LOOK - OFF BY DEFAULT.")

	_heading("ANTI-ALIASING")
	_gfx_choice("MSAA", "msaa", [0, 2, 4, 8], ["OFF", "2X", "4X", "8X"])
	_gfx_choice("SCREEN-SPACE AA", "screen_aa", [0, 1, 2], ["OFF", "FXAA", "SMAA"])
	_gfx_toggle("TEMPORAL AA (TAA)", "taa")
	_gfx_choice("RENDER SCALE", "render_scale", [1.0, 1.25, 1.5, 1.75, 2.0],
			["100% (NATIVE)", "125%", "150%", "175%", "200%"])
	_hint("RENDER SCALE ABOVE 100% IS SUPERSAMPLING: SHARPER EDGES FOR A LOT OF GRAPHICS CARD TIME.")

	_heading("UPSCALING")
	var ups: Array = Graphics.UPSCALERS.keys()
	_gfx_choice("UPSCALER", "upscaler", ups, ups.map(func(k): return String(Graphics.UPSCALERS[k][2])))
	_hint("DRAWS THE WORLD SMALLER AND SCALES IT UP TO THE SCREEN (AMD FSR - ANY GRAPHICS CARD): A LOT MORE FRAMES FOR A LITTLE SOFTNESS. FSR 2 IS THE SHARPER AND DOES ITS OWN ANTI-ALIASING (MSAA AND TAA ARE OFF WITH IT); FSR 1 IS CHEAPER AND SOFTER. RENDER SCALE IS IGNORED WHILE AN UPSCALER IS ON.")

	_heading("TEXTURES")
	_gfx_choice("ANISOTROPIC FILTERING", "aniso", [1, 2, 4, 8, 16], ["OFF", "2X", "4X", "8X", "16X"])
	_hint("KEEPS GROUND AND WALL TEXTURES SHARP AT LOW ANGLES.")
	_gfx_toggle("REMASTERED TREES", "remastered_trees")
	_hint("NEW TREES EVERYWHERE: THE SAME KINDS AS THE ORIGINALS, NO TWO ALIKE, SWAYING IN THE WIND. OFF IS THE CLASSIC TREES. TAKES EFFECT AS ZONES LOAD - CHANGE ZONE OR RESTART TO SEE IT EVERYWHERE.")
	_gfx_slider("TREE DETAIL DISTANCE", "tree_detail", 40.0, 250.0, 5.0, func(v: float): return "%d M" % int(v))
	_hint("HOW FAR OUT THE TREES ARE THE FULL TREES; BEYOND IT, THEIR PICTURES. FURTHER: TREES CHANGE FURTHER AWAY, WHERE THEY ARE SMALLER AND HARDER TO SEE CHANGE, FOR MORE GRAPHICS CARD TIME. TALL TREES (PINES, THE GIANT TREES) CHANGE FURTHER OUT IN PROPORTION. MOST TREES CHANGE WHILE OUT OF VIEW.")
	_gfx_toggle("EXTRA FOLIAGE", "extra_foliage")
	_hint("BUSHES, SCRUB AND YOUNG TREES OVER THE OPEN GROUND, AND THICK UNDERGROWTH ALONG THE EDGE OF THE WORLD. YOU WALK THROUGH THEM LIKE TALL GRASS.")
	_gfx_slider("FOLIAGE DISTANCE", "foliage_distance", 60.0, 300.0, 10.0, func(v: float): return "%d M" % int(v))
	_hint("HOW FAR OUT THE BUSHES AND THICKETS ARE DRAWN BEFORE THEY FADE AWAY. FURTHER: LESS FADING IN AS YOU MOVE, FOR MORE GRAPHICS CARD TIME.")
	_gfx_toggle("COMPRESSED TEXTURES", "compressed_textures")
	_hint("KEEPS THE WORLD'S TEXTURES IN THE GRAPHICS CARD'S OWN COMPRESSED FORMAT: A QUARTER OF THE VIDEO MEMORY OR LESS AND FASTER LOADING, A LITTLE SOFTER UP CLOSE. EACH TEXTURE IS COMPRESSED THE FIRST TIME IT IS SEEN (THE FIRST VISIT TO A ZONE IS SLOWER), THEN KEPT. TAKES EFFECT AS ZONES LOAD - CHANGE ZONE OR RESTART TO SEE IT EVERYWHERE.")

	_heading("CHARACTERS")
	_gfx_slider("CHARACTER DETAIL DISTANCE", "character_detail", 10.0, 300.0, 5.0,
			func(v: float): return "ALL" if v >= 300.0 else "%d M" % int(v))
	_hint("HOW FAR OUT OTHER CHARACTERS ARE DRAWN IN FULL DETAIL. BEYOND IT THEY MOVE IN FEWER STEPS (10 A SECOND), CAST NO SHADOW AND LOSE THEIR CLOAK SWING AND SWAY - YOUR TARGET AND YOUR GROUP ALWAYS STAY FULL. NEARER: MUCH FASTER IN CROWDS (TOWNS, EVENTS, RAIDS) - IT IS YOUR PROCESSOR THAT DRAWS EVERY CHARACTER. ALL: EVERYONE IN FULL DETAIL.")

	_heading("GRASS")
	_gfx_slider("GRASS DISTANCE", "grass_distance", 30.0, 200.0, 5.0, func(v: float): return "%d M" % int(v))
	_gfx_slider("GRASS DENSITY", "grass_density", 0.0, 3.0, 0.05, func(v: float): return "%d%%" % roundi(v * 100.0))
	_hint("100% IS THE ORIGINAL GAME'S GRASS. UP TO 300% FOR THICK, LUSH FIELDS, FOR MORE GRAPHICS CARD AND PROCESSOR TIME - LOWER THE GRASS DISTANCE WITH IT IF FRAMES DROP.")

	_heading("WEATHER AND SKY")
	_gfx_toggle("SEASONS", "seasons")
	_hint("A SEASON A WEEK: FRESH GREEN IN SPRING, RED AND GOLD LEAVES FALLING IN AUTUMN, BARE BRANCHES IN WINTER, AND SNOW THAT BUILDS UP ON THE GROUND WHERE IT SNOWS AND MELTS AFTER. OFF: AN ENDLESS SUMMER, NO SNOW ON THE GROUND. WITH REMASTERED LIGHTING.")
	_gfx_toggle("CLOUD SHADOWS", "cloud_shadows")
	_hint("THE CLOUDS' SHADOWS SLIDE OVER THE LAND WITH THE WIND: PATCHES OF SUN AND SHADE, AND THE LIGHT ON YOU CHANGING AS ONE PASSES. OFF: THE SUN DIMS EVENLY UNDER THE CLOUDS. WITH REMASTERED LIGHTING.")
	_gfx_toggle("LOW CLOUDS AND VALLEY FOG", "low_clouds")
	_hint("CLOUD THAT COMES DOWN ON THE HILLS IN DRIZZLE, RAIN, MIST AND SNOW - HIDING THE TOPS, OR LYING BELOW YOU WHEN YOU CLIMB ABOVE IT - AND FOG FILLING THE VALLEYS ON SOME STILL MORNINGS, BURNING OFF AFTER SUNRISE. ONLY WITH THE WEATHER THAT BRINGS IT. A LITTLE MORE GRAPHICS CARD TIME WHILE IT IS THERE. WITH REMASTERED LIGHTING.")
	_gfx_toggle("REAL NIGHT SKY", "night_sky")
	_hint("OUR OWN STARS AND A BRIGHT MILKY WAY, TURNING THROUGH THE NIGHT AND WITH THE SEASONS, AND NOW AND THEN A SHOOTING STAR. OFF: THE CLASSIC STARS. WITH REMASTERED LIGHTING.")


## The preset buttons: the one the settings are now in gold (none: custom).
func _mark_preset() -> void:
	var cur := Graphics.current_preset()
	for n in _preset_buttons:
		var b: Button = _preset_buttons[n]
		if is_instance_valid(b):
			b.add_theme_color_override("font_color", UiArt.GOLD_HI if n == cur else UiArt.CREAM)


func _gfx_set(key: String, v: Variant) -> void:
	Graphics.set_value(key, v)
	_mark_preset()
	if key == "remastered":                                # (the lighting rows it governs: shown again, in place)
		var at := _scroll.scroll_vertical
		show_page("video")
		await get_tree().process_frame
		_scroll.scroll_vertical = at
	_status.text = "CUSTOM QUALITY" if Graphics.current_preset() == "" else "%s QUALITY" % Graphics.current_preset().to_upper()


func _gfx_toggle(caption: String, key: String) -> void:
	_row(caption, _toggle(bool(Graphics.value(key)), func(v: bool): _gfx_set(key, v)))


func _gfx_choice(caption: String, key: String, vals: Array, names: Array) -> void:
	var sel := 0
	for i in vals.size():
		if Graphics._same(vals[i], Graphics.value(key)):
			sel = i
	_row(caption, _choice(names, sel, func(i: int): _gfx_set(key, vals[i])))


## A slider with its value in the caption; applied once it stops moving (a shadow map or the grass rebuilt on every
## step of a drag would stutter).
func _gfx_slider(caption: String, key: String, lo: float, hi: float, step: float, fmt: Callable) -> void:
	var start := clampf(float(Graphics.value(key)), lo, hi)
	var s := _slider(start, lo, hi, step, func(_v: float): pass)
	_row(caption, s)
	var row := s.get_parent() as HBoxContainer
	var label := row.get_child(0) as Label
	label.text = "%s  %s" % [caption, fmt.call(start)]
	var ticket := [0]
	s.value_changed.connect(func(v: float):
		label.text = "%s  %s" % [caption, fmt.call(v)]
		ticket[0] += 1
		var mine: int = ticket[0]
		await get_tree().create_timer(0.35).timeout
		if mine == ticket[0] and is_instance_valid(s):
			_gfx_set(key, v))


func _audio() -> void:
	_heading("VOLUME")
	for v in VOLUMES:
		_row(v[1], _slider(_volume(String(v[0])), 0, 100, 1, func(x: float):
			_save("audio", String(v[0]).to_lower(), x)
			_apply_volumes()))


## The action combat camera over your shoulder (owner 2026-11-16: "make it in the option menu (under controls), near
## the top (right under movement). Then there should be no need for the control + F9 menu any longer"). Its HUD's parts
## are placed and shown in EDIT UI.
func _ac_camera() -> void:
	var scene := get_tree().current_scene if is_inside_tree() else null
	var ac = scene.get("action_combat") if scene else null
	_heading("ACTION COMBAT CAMERA")
	if ac == null:
		_hint("In the world, the camera's place over your shoulder is set here.")
		return
	for s in [["CAMERA: TO THE SIDE", "cam_side", -1.5, 1.5], ["CAMERA: HIGHER", "cam_up", -0.5, 1.2]]:
		var key := String(s[1])
		_row(String(s[0]), _slider(float(ac.get(key)), float(s[2]), float(s[3]), 0.05, func(x: float):
			ac.set(key, x)
			ac._save_layout()))
	_hint("The style lights and defense text are placed, and shown or hidden, in EDIT UI.")


func _controls() -> void:
	var pad := UiArt.button("CONTROLLER SETTINGS AND BUTTONS", Vector2(344, 20), 9)
	pad.pressed.connect(show_page.bind("controller"))
	_list.add_child(pad)
	_heading("LOOT")
	_row("AUTO LOOT", _toggle(Loot.autoloot(), func(on: bool): Loot.set_autoloot(on)))
	_hint("ON: COINS AND ITEMS FROM YOUR KILLS GO STRAIGHT INTO YOUR BACKPACK (NOT IN 1.65 - A QUALITY OF LIFE OPTION). OFF: THEY DROP AT THE MONSTER'S FEET FOR YOU TO PICK UP, AS IN THE ORIGINAL.")
	_heading("MOVEMENT")
	var styles := ["modern", "classic"]
	_row("MOVEMENT STYLE", _choice(["MODERN (FULL-SPEED STRAFE)", "CLASSIC DAOC"],
			styles.find(String(settings.get_value("player", "movement", "modern"))), func(i: int):
		_save("player", "movement", styles[i])
		movement_changed.emit(styles[i])))
	_row("MOUSE SENSITIVITY", _slider(float(settings.get_value("player", "mouse_sensitivity", 1.0)), 0.2, 3.0, 0.05,
			func(x: float):
		_save("player", "mouse_sensitivity", x)
		if ui and ui.player:
			ui.player.set("mouse_sensitivity", x)))
	_row("INVERT MOUSE", _toggle(bool(settings.get_value("player", "invert_mouse", false)),
			func(v: bool):
		_save("player", "invert_mouse", v)
		if ui and ui.player:
			ui.player.set("invert_mouse", v)))
	# owner 2026-11-03: "the option to make the Alt keypress a toggle instead of a hold to use the cursor"
	var modes := ["hold", "toggle"]
	_row("ACTION COMBAT CURSOR KEY", _choice(["HOLD (CURSOR WHILE HELD)", "TOGGLE (PRESS FOR CURSOR, PRESS AGAIN TO HIDE)"],
			1 if bool(settings.get_value("player", "ac_cursor_toggle", false)) else 0, func(i: int):
		_save("player", "ac_cursor_toggle", modes[i] == "toggle")
		preload("res://game/combat/action_combat.gd").cursor_toggle = modes[i] == "toggle"))
	# owner 2026-11-09: the weapon stays out after a kill unless this is on
	_row("ACTION COMBAT: SHEATHE WEAPON AFTER A KILL", _toggle(bool(settings.get_value("player", "ac_sheathe_after_kill", false)),
			func(v: bool):
		_save("player", "ac_sheathe_after_kill", v)
		preload("res://game/combat/action_combat.gd").sheathe_after_kill = v))
	_ac_camera()
	_heading("KEY CONFIGURATION")
	# shared by every character unless this one has its own (the WoW-style override, off by default)
	_row("CHARACTER-SPECIFIC KEY BINDINGS", _toggle(Keybinds.character_specific, func(v: bool):
		Keybinds.set_character_specific(v)
		show_page.call_deferred("controls")
		_status.text = "THIS CHARACTER NOW HAS ITS OWN KEYS" if v else "THIS CHARACTER USES THE SHARED KEYS"))
	var presets := HBoxContainer.new()
	presets.add_theme_constant_override("separation", 6)
	for p in [["default", "DEFAULT"], ["rpg", "RPG"], ["fps", "FPS"], ["mmo", "MMO"]]:
		var b := UiArt.button(p[1], Vector2(82, 18), 9)
		b.pressed.connect(func():
			Keybinds.use_preset(p[0])
			show_page("controls")
			_status.text = "%s KEYS LOADED" % p[1])
		presets.add_child(b)
	_list.add_child(presets)
	_hint("CLICK A KEY TO CHANGE IT, THEN PRESS A KEY OR MOUSE BUTTON (MOUSE 4 / 5 AND THE WHEEL WORK). ESC CANCELS, RIGHT-CLICK CLEARS.")
	var cats: Array = Keybinds.categories.duplicate()
	if not cats.has("Quickbars"):
		cats.append("Quickbars")
	for cat in cats:
		var acts: Array = Keybinds.actions.filter(func(a): return String(a.category) == String(cat))
		if acts.is_empty():
			continue
		_heading(String(cat))
		for a in acts:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 4)
			var l := UiArt.label(String(a.label), 9, UiArt.CREAM)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.custom_minimum_size.y = 18
			l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			l.clip_text = true
			row.add_child(l)
			var keys: Array = Keybinds.bindings.get(a.id, [])
			for slot in Keybinds.SLOTS:
				var b := UiArt.button(String(keys[slot]) if slot < keys.size() and keys[slot] != "" else "-", Vector2(92, 18), 9)
				b.pressed.connect(_start_capture.bind(String(a.id), slot, b))
				b.gui_input.connect(func(e: InputEvent):
					if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_RIGHT and _capture.is_empty():
						Keybinds.bind(String(a.id), slot, "")
						b.text = "-"
						b.accept_event())
				row.add_child(b)
			_list.add_child(row)


func _interface() -> void:
	# (owner 2026-12-06: "everything in the UI settings should be in the default Interface page in the options window.
	# Then, at the top, there should be buttons for Text and Fonts, Nameplates and Names ... An animations button ... A
	# maps button ... Autoloot would go under controls")
	var subs := HBoxContainer.new()
	subs.add_theme_constant_override("separation", 4)
	for pair in [["TEXT AND FONTS", "text"], ["NAMEPLATES AND NAMES", "names"], ["ANIMATIONS", "anim"], ["MAPS", "maps"]]:
		# two lines tall, the words wrapped and centred (owner 2026-12-06: "Nameplates and Names button runs out of room
		# so you can't read it all. Maybe make the buttons two rows big")
		var b := UiArt.button("", Vector2(82, 30), 8)
		b.add_theme_font_size_override("font_size", UiArt.tsize(8))
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.text = String(pair[0])
		b.custom_minimum_size = Vector2(82, 30)
		b.pressed.connect(show_page.bind(String(pair[1])))
		subs.add_child(b)
	_list.add_child(subs)
	_heading("INTERFACE")
	# (the Classic / Modern layout choice is gone, owner 2026-12-06 - the look of each piece is in UI SETTINGS)
	# the scale applies when the slider is let go (a wheel or key step at once): applied while dragging, the whole
	# interface - this window and its slider too - grew and shrank under the mouse (a player report 2026-10-17)
	var dragging := [false]
	var scale_slider := _slider(float(settings.get_value("interface", "ui_scale", 1.0)), 0.6, 1.6, 0.05, func(x: float):
		_save("interface", "ui_scale", x)
		if ui and not dragging[0]:
			ui.set_ui_scale(x))
	scale_slider.drag_started.connect(func(): dragging[0] = true)
	scale_slider.drag_ended.connect(func(_changed: bool):
		dragging[0] = false
		if ui and is_instance_valid(scale_slider):
			ui.set_ui_scale(scale_slider.value))
	_row("UI SCALE", scale_slider)
	_hint("THE INTERFACE KEEPS ITS SIZE ON SCREEN AT ANY RESOLUTION; UI SCALE MAKES ALL OF IT BIGGER OR SMALLER.")
	_row("TARGET WINDOW", _toggle(bool(settings.get_value("interface", "orb_target", true)), func(on: bool):
		_save("interface", "orb_target", on)))
	_hint("YOUR TARGET'S OWN WINDOW: ITS NAME, LEVEL, HEALTH, AND ITS BUFFS AND DEBUFFS. EDIT UI MOVES IT. OFF: THE NAMEPLATE OVER YOUR TARGET IS ENOUGH.")
	_row("HEALTH NUMBER ON THE ORB", _toggle(bool(settings.get_value("interface", "orb_hp_number", true)), func(on: bool):
		_save("interface", "orb_hp_number", on)))
	_row("ENDURANCE AND POWER NUMBERS", _toggle(bool(settings.get_value("interface", "orb_phial_numbers", true)), func(on: bool):
		_save("interface", "orb_phial_numbers", on)))
	_hint("YOUR HEALTH WRITTEN ON THE ORB, AND YOUR ENDURANCE AND POWER IN THE MIDDLE OF THEIR CURVED BARS OVER IT.")
	# (owner 2026-12-06: "a vignette and reddening of the screen border ... when you start to get close to death")
	_row("LOW HEALTH VIGNETTE", _toggle(bool(settings.get_value("interface", "low_health_vignette", true)), func(on: bool):
		_save("interface", "low_health_vignette", on)))
	_hint("UNDER A THIRD OF YOUR HEALTH THE SCREEN'S CORNERS DARKEN AND ITS EDGES REDDEN, DEEPER THE LOWER YOU GO, WITH A HEARTBEAT WHEN IT'S CLOSE.")
	_ui_settings()
	# owner 2026-11-16: new spells go on the hotbar ("the player can always clear them out ... an option in the
	# Interface to disable the feature")
	_heading("NEW SPELLS ON THE HOTBARS")
	_row("DISABLE AUTO SPELL POPULATION ON HOTBAR", _toggle(bool(settings.get_value("interface", "auto_spell_bar_off", false)),
			func(on: bool): _save("interface", "auto_spell_bar_off", on)))
	_hint("OFF (THE DEFAULT): A NEW SPELL YOU LEARN TAKES THE FIRST FREE SLOT ON YOUR BARS - A CONTROLLER BUTTON'S FIRST. A NEW CHARACTER'S FIRST SPELLS START ON LB + X (OFFENSIVE), LB + Y (HEALS) AND LB + THE D-PAD (BUFFS).")
	_row("REPLACE WEAKER SPELLS WITH UPGRADES", _toggle(bool(settings.get_value("interface", "auto_spell_upgrade", true)),
			func(on: bool): _save("interface", "auto_spell_upgrade", on)))
	_hint("ON (THE DEFAULT): A STRONGER VERSION OF A SPELL ON YOUR BARS (MOON RAY TO MOON STREAK) TAKES ITS PLACE WHEREVER IT SITS. WORKS WHETHER OR NOT NEW SPELLS ARE PLACED.")


## NAMEPLATES AND NAMES: the plates over heads, and the names over the bots.
func _names_page() -> void:
	_back_to_interface()
	# WoW-style nameplates over monsters (HealthPlates; owner 2026-11-13)
	_heading("NAMEPLATES")
	_row("SHOW", _choice(["Off", "Target only", "Target, hurt or fighting", "All enemies near"],
			int(HEALTH_PLATES.opt("show")), func(i: int): _plate_opt("show", i)))
	_hint("A SLIM HEALTH BAR OVER THE HEAD WITH THE NAME, A FRAME IN ITS CON COLOUR (HOW STRONG IT IS AGAINST YOU) AND A CAST BAR - RED HOSTILE, YELLOW NEUTRAL, GREEN FRIENDLY. YOUR TARGET'S IS BIGGER WITH A WHITE FRAME.")
	_row("FRIENDLY TOO", _toggle(bool(HEALTH_PLATES.opt("friendly")), func(on: bool): _plate_opt("friendly", on)))
	# mini plates for your own side (owner 2026-12-04); their own rows show only while it is on
	var mini_rows: Array = []
	var mini_show := func(on: bool):
		for r in mini_rows:
			if is_instance_valid(r):
				(r as Control).visible = on
	var mini_on := bool(HEALTH_PLATES.opt("friendly_mini"))
	_row("MINI FRIENDLY PLATES", _toggle(mini_on, func(on: bool):
		_plate_opt("friendly_mini", on)
		mini_show.call(on)))
	var mini_from := _list.get_child_count()
	_row("   MINI: STACK", _toggle(bool(HEALTH_PLATES.opt("mini_stack")), func(on: bool): _plate_opt("mini_stack", on)))
	_row("   MINI: LENGTH", _slider(float(HEALTH_PLATES.opt("mini_width")), 24.0, 120.0, 2.0, func(x: float): _plate_opt("mini_width", x)))
	_row("   MINI: THICKNESS", _slider(float(HEALTH_PLATES.opt("mini_thick")), 2.0, 12.0, 0.5, func(x: float): _plate_opt("mini_thick", x)))
	_row("   MINI: NAMES", _toggle(bool(HEALTH_PLATES.opt("mini_name")), func(on: bool): _plate_opt("mini_name", on)))
	_row("   MINI: PERCENT", _toggle(bool(HEALTH_PLATES.opt("mini_pct")), func(on: bool): _plate_opt("mini_pct", on)))
	_hint("MINI: WITH FRIENDLY TOO ON, YOUR SIDE GETS ONLY A THIN HEALTH BAR - GREEN, YELLOW UNDER HALF, ORANGE UNDER A QUARTER. WHOEVER YOU HAVE TARGETED KEEPS THE FULL PLATE.")
	for k in range(mini_from, _list.get_child_count()):
		mini_rows.append(_list.get_child(k))
	mini_show.call(mini_on)
	_row("HEALTH NUMBER", _choice(["None", "Percent"], int(HEALTH_PLATES.opt("health_text")), func(i: int): _plate_opt("health_text", i)))
	_row("SIZE", _slider(float(HEALTH_PLATES.opt("scale")), 0.7, 1.6, 0.05, func(x: float): _plate_opt("scale", x)))
	_row("STACK", _toggle(bool(HEALTH_PLATES.opt("stack")), func(on: bool): _plate_opt("stack", on)))
	_row("CAST BARS", _toggle(bool(HEALTH_PLATES.opt("cast_bar")), func(on: bool): _plate_opt("cast_bar", on)))
	_row("ENDURANCE / POWER", _toggle(bool(HEALTH_PLATES.opt("lines")), func(on: bool): _plate_opt("lines", on)))
	_row("THEIR THICKNESS", _slider(float(HEALTH_PLATES.opt("line_px")), 2.0, 8.0, 0.5, func(x: float): _plate_opt("line_px", x)))
	_hint("A GREEN ENDURANCE LINE UNDER EVERY PLATE AND A BLUE POWER LINE UNDER IT ON WHAT HAS POWER - WATCH A MONSTER TIRE: LOW ON ENDURANCE IT STOPS USING STYLES AND DEFENDS WORSE.")
	_hint("FRIENDLY TOO: YOUR GROUP, YOUR REALM'S BOTS AND GUARDS GET PLATES BY THE SAME RULE (HANDY FOR HEALERS). STACK: PLATES MOVE APART INSTEAD OF COVERING EACH OTHER.")
	# the bots' names and map dots (bot plan phase 3, owner 2026-10-10: all on by default, mix and match)
	_heading("FLOATING NAMES")
	_row("SHOW NAMES", _toggle(UiArt.bot_option("names_all"), func(on: bool): _save("bots", "names_all", on)))
	_row("ONLY IN FRONT", _toggle(UiArt.bot_option("names_cone"), func(on: bool): _save("bots", "names_cone", on)))
	_row("   ITS WIDTH (DEGREES)", _slider(UiArt.names_cone_deg(), 10.0, 120.0, 5.0, func(x: float): _save("bots", "names_cone_deg", x)))
	_row("COMPANION NAMES", _toggle(UiArt.bot_option("names_companions"), func(on: bool): _save("bots", "names_companions", on)))
	_row("GAMEBOT NAMES", _toggle(UiArt.bot_option("names_gamebots"), func(on: bool): _save("bots", "names_gamebots", on)))
	_hint("THE NAMES OVER EVERYONE'S HEADS. SHOW NAMES OFF HIDES THEM ALL; ONLY IN FRONT SHOWS ONLY THOSE IN A NARROW CONE STRAIGHT AHEAD OF THE CAMERA. COMPANION AND GAMEBOT NAMES EACH ON THEIR OWN. WHOEVER YOU TARGET ALWAYS SHOWS ITS NAME, AND THE NAMEPLATES ABOVE FOLLOW THEIR OWN SETTINGS.")
	_hint("THE BOT ROSTER AND THE SERVER SETTINGS (XP RATES, BOT GOALS AND THE REST) ARE IN THE OFFLINE DAOC REBUILT LAUNCHER.")




## ANIMATIONS: the damage numbers' style, and each of the interface's own animations on or off.
func _anim_page() -> void:
	_back_to_interface()
	# owner 2026-11-18 bugs doc: damage numbers that can't overlap, with a choice of how they move (ui/float_text.gd)
	# (owner 2026-12-06: Action Combat's defense text "wrapped up into the combat text options ... the player's can be
	# edited separately from the ones that come off of enemy nameplates")
	_heading("COMBAT TEXT")
	_row("ENEMIES AND PETS: STYLE", _choice(FLOAT_TEXT.STYLES, FLOAT_TEXT.style(), func(i: int):
		_save("interface", "fct_style", i)
		FLOAT_TEXT.reload()))
	_row("YOURS: STYLE", _choice(FLOAT_TEXT.STYLES, FLOAT_TEXT.own_style(), func(i: int):
		_save("interface", "fct_style_own", i)
		FLOAT_TEXT.reload()))
	_row("YOURS: COMES OFF", _choice(FLOAT_TEXT.FROM, FLOAT_TEXT.own_from(), func(i: int):
		_save("interface", "fct_own_from", i)
		FLOAT_TEXT.reload()))
	_hint("YOURS: THE DAMAGE YOU TAKE AND HOW YOU DEFENDED (PARRIED, BLOCKED, DODGED, PERFECT WARD, TOO TIRED, OUT OF POWER, YOUR BOW'S DRAW ...), FROM YOUR CHARACTER OR YOUR HEALTH ORB. THEIR FONT, WEIGHT AND SIZE: TEXT AND FONTS (COMBAT TEXT: ENEMIES AND PETS / COMBAT TEXT: YOURS).")
	_hint("RISE: UP AND FADE. RAINFALL: DROP FROM ABOVE. BLAST: KNOCKED OFF IN AN ARC. SCROLL: A COLUMN TO THE SIDE. FOUNTAIN: THROWN UP AND OUT TO EITHER SIDE. DRIP: THE NUMBER WELLS UP, SAGS AND RUNS, DROPS FALLING FROM IT. NUMBERS NEVER COVER EACH OTHER.")
	_heading("INTERFACE ANIMATIONS")
	for row in [["HOTBAR FLASH WHEN A SKILL GOES", "hotbar_flash"], ["STYLE BUTTON FLASH AND GLOW", "style_glow"],
			["HEALTH ORB SLOSHING", "orb_slosh"], ["HEALTH ORB CRACKS AS YOU'RE HURT", "orb_cracks"],
			["LIQUID HEALTH ON NAMEPLATES", "liquid_plates"], ["EXPERIENCE BUBBLES GLOW AND LEVEL FLASH", "xp_glow"],
			["COMPASS GLOW INSIDE EVENTS", "compass_glow"]]:
		var key := String(row[1])
		_row(String(row[0]), _toggle(UiArt.anim(key), func(on: bool):
			_save("animations", key, on)
			UiArt.anim_reload()))
	_hint("EACH OF THE INTERFACE'S MOVING TOUCHES ON ITS OWN. OFF: IT STAYS STILL (THE INFORMATION IS STILL THERE).")


## MAPS: the minimap, and what the maps show.
func _maps_page() -> void:
	_back_to_interface()
	_heading("MINIMAP")
	_row("SHOW THE MINIMAP", _toggle(bool(settings.get_value("modern_show", "minimap", true)), func(on: bool):
		_save("modern_show", "minimap", on)
		_hud_relayout()))
	_hint("OFF: NO MINIMAP IN THE CORNER (THE MAP WINDOW STILL OPENS WITH ITS KEY).")
	_heading("ON THE MAPS")
	_row("REALM BOTS ON MAP", _toggle(UiArt.bot_option("map_dots"), func(on: bool): _save("bots", "map_dots", on)))
	_hint("YOUR REALM'S GAMEBOTS AND COMPANIONS AS GREEN DOTS ON YOUR MAP AND MINIMAP (ALSO IN DUNGEONS). ENEMY BOTS NEVER SHOW.")


func _back_to_interface() -> void:
	var back := UiArt.button("BACK TO INTERFACE", Vector2(344, 20), 9)
	back.pressed.connect(show_page.bind("interface"))
	_list.add_child(back)


## UI TRANSPARENCY (owner 2026-12-04: "a submenu for UI transparency, and when you click on it, it brings up sliders
## to adjust the transparency on every window"): a slider per window and panel (UiOpacity) - how solid its parchment
## is, the writing on it unchanged. Each shows at once on the window if it is open.
func _ui_settings() -> void:
	var UiOpacity := load("res://game/ui/ui_opacity.gd")
	# UI SETTINGS (owner 2026-12-06: "The UI transparency button could instead become a UI Settings button ... it has the
	# transparency settings that it currently has, and then you could choose the look for each element as well. So the
	# 'Style' button could just be at the top ... and then underneath you could choose a dropdown under, for example,
	# Group, and change that to the stone style, and a certain transparency") - ui_skin.gd, ui_opacity.gd
	var SkinLib = load("res://game/ui/ui_skin.gd")
	_heading("UI SETTINGS")
	var picks := []
	var top := _choice(SkinLib.NAMES, SkinLib.STYLES.find(SkinLib.global()), func(i: int):
		SkinLib.set_global(SkinLib.STYLES[i])
		_restyle())
	_row("STYLE", top)
	_hint("THE LOOK OF EVERY WINDOW AND PANEL: PARCHMENT, CLASSIC STONE OR SIMPLE (DARK GLASS). EACH ONE BELOW CAN HAVE ITS OWN. IT CHANGES AT ONCE.")
	var all := _slider(1.0, UiOpacity.LOWEST, 1.0, 0.05, func(_x: float): pass)
	_row("ALL: HOW SOLID", all)
	_hint("HOW SOLID EACH ONE'S SHEET IS: 100% YOU CAN'T SEE THROUGH IT, LOWER LETS THE WORLD SHOW BEHIND. THE WRITING STAYS AS IT IS.")
	var sliders := []
	var own_names: Array = ["AS ABOVE"] + SkinLib.NAMES
	for w in UiOpacity.WINDOWS:
		var id := String(w[0])
		var s := _slider(UiOpacity.value(id), UiOpacity.LOWEST, 1.0, 0.05, func(x: float):
			UiOpacity.set_value(id, x, get_tree()))
		s.tooltip_text = "%d%%" % roundi(UiOpacity.value(id) * 100.0)
		s.value_changed.connect(func(x: float): s.tooltip_text = "%d%%" % roundi(x * 100.0))
		s.custom_minimum_size.x = 104
		sliders.append(s)
		var own: String = SkinLib.own(id)
		var pick := _choice(own_names, 0 if own == "" else SkinLib.STYLES.find(own) + 1, func(i: int):
			SkinLib.set_own(id, "" if i == 0 else String(SkinLib.STYLES[i - 1]))
			_restyle())
		pick.custom_minimum_size.x = 104
		pick.tooltip_text = "ITS LOOK"
		picks.append(pick)
		var both := HBoxContainer.new()
		both.add_theme_constant_override("separation", 4)
		both.add_child(pick)
		both.add_child(s)
		_row(String(w[1]), both)
	var dragging := [false]
	var spread := func():
		for s in sliders:
			(s as HSlider).value = all.value
	all.drag_started.connect(func(): dragging[0] = true)
	all.drag_ended.connect(func(_c: bool):
		dragging[0] = false
		spread.call())
	all.value_changed.connect(func(_x: float):            # (a wheel, a key or the pad's step: at once)
		if not dragging[0]:
			spread.call())
	var reset := UiArt.button("ALL BACK TO 100%, AS ABOVE", Vector2(344, 20), 9)
	reset.pressed.connect(func():
		for s in sliders:
			(s as HSlider).value = 1.0
		all.value = 1.0
		for p in picks:
			(p as OptionButton).select(0)
			(p as OptionButton).item_selected.emit(0))
	_list.add_child(reset)
	# HOTBARS (owner 2026-12-06: "drag-and-drop lock ... The combat/peace swap could be a toggle per hotbar, and share
	# the same keybinds" ... "The Style/Reactionary/Positional/Chain buttons could be a core part of the hotbar, and
	# hidable if you want") - quickbar.gd, style_row.gd, pad_bar.gd
	_heading("HOTBARS")
	var hb := UiArt.load_settings()
	_hint("THE COMBAT-STYLE BUTTONS (POSITION, REACTIVE, CHAIN, STYLE) ARE IN THE STYLES WINDOW (COMBAT > ACTION COMBAT STYLES): DRAG THEM ONTO ANY BAR.")
	var size := _slider(float(hb.get_value("hotbars", "size", 1.0)), 0.7, 1.5, 0.05, func(x: float):
		_save("hotbars", "size", x)
		var gui = _game_ui()
		if gui:
			for q in gui.quickbars:
				if q.has_method("apply_size"):
					q.apply_size(x)
		_hud_relayout())
	_row("HOTBAR SIZE", size)
	# the sheet round the buttons and the buttons themselves (owner 2026-12-06: "a background size and button size
	# slider in the hotbar settings")
	var metrics := func():
		var c := UiArt.load_settings()
		var gui2 = _game_ui()
		if gui2:
			for q in gui2.quickbars:
				if q.has_method("set_metrics"):
					q.set_metrics(float(c.get_value("hotbars", "margin", 7.0)), float(c.get_value("hotbars", "button", 31.0)))
		_hud_relayout()
	var frame_sl := _slider(float(hb.get_value("hotbars", "margin", 7.0)), 3.0, 16.0, 1.0, func(x: float):
		_save("hotbars", "margin", x)
		metrics.call())
	frame_sl.tooltip_text = "HOW MUCH OF THE BAR'S SHEET SHOWS ROUND ITS BUTTONS"
	_row("HOTBAR FRAME", frame_sl)
	var btn_sl := _slider(float(hb.get_value("hotbars", "button", 31.0)), 24.0, 48.0, 1.0, func(x: float):
		_save("hotbars", "button", x)
		metrics.call())
	btn_sl.tooltip_text = "THE SIZE OF EACH BUTTON ON THE BARS"
	_row("BUTTON SIZE", btn_sl)
	var bars: Array = _game_ui().quickbars if _game_ui() else []
	for i in bars.size():
		var q = bars[i]
		if not q.has_method("set_locked"):
			continue
		var pair := HBoxContainer.new()
		pair.add_theme_constant_override("separation", 4)
		var en := _toggle(bool(q.call("enabled")) if q.has_method("enabled") else true, func(on: bool):
			if q.has_method("set_enabled"):
				q.set_enabled(on)
			_hud_relayout())
		en.tooltip_text = "SHOW THIS HOTBAR (OFF: HIDDEN, AND ITS KEYS DO NOTHING)"
		var lk := _toggle(bool(q.get("locked")), func(on: bool): q.set_locked(on))
		lk.tooltip_text = "LOCKED: ITS SLOTS CAN'T BE DRAGGED OFF OR DROPPED ON"
		var sw := _toggle(bool(q.get("swap")), func(on: bool): q.set_swap(on))
		sw.tooltip_text = "COMBAT PAGE: ANOTHER PAGE SHOWS WHILE YOU FIGHT, ON THE SAME KEYS"
		# (narrow switches: three to a line stayed wider than the window and pushed every row out of it - owner
		# 2026-12-06: "Everything is sticking outside of it now")
		for pc in [["ON", en], ["LOCK", lk], ["COMBAT PAGE", sw]]:
			var l := UiArt.label(String(pc[0]), 8, UiArt.GOLD)
			l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			pair.add_child(l)
			var t: Button = pc[1]
			t.custom_minimum_size = Vector2(40, 18)
			t.size = Vector2(40, 18)
			pair.add_child(t)
		_row("BAR %d" % (i + 1), pair)
		var pr := _slider(float(q.get("per_row")), 2.0, 10.0, 1.0, func(x: float):
			q.set_per_row(int(x))
			_hud_relayout())
		pr.tooltip_text = "%d BUTTONS TO A ROW" % int(q.get("per_row"))
		pr.value_changed.connect(func(x: float): pr.tooltip_text = "%d BUTTONS TO A ROW" % int(x))
		_row("   BUTTONS PER ROW", pr)
	_row("CONTROLLER BAR LOCK", _toggle(bool(hb.get_value("hotbars", "lock_pad", false)), func(on: bool):
		_save("hotbars", "lock_pad", on)))
	_hint("LOCK: NOTHING DRAGS OFF OR ONTO THE BAR. COMBAT PAGE: THE BAR TURNS TO ITS COMBAT PAGE WHILE YOU FIGHT AND BACK AFTER (THE SWORD ICON AT ITS END SETS WHICH PAGE). THE MOUSE WHEEL OVER A BAR TURNS ITS PAGES.")


## TEXT AND FONTS (owner 2026-11-16: "text scale/style/weight options in the UI ... The more customization, the
## better ... UI elements, name plates, damage numbers from the name plates, etc are all included and separate, so they
## can be customized individually"; fonts "DAoC, modern, and some other ones that would look good and have some sort
## of fantasy/visual appeal"): each part of the interface its own family, weight and size, with a line of its text
## as it will look. Families and weights change at once; sizes as each part lays its text out again.
func _text_page() -> void:
	var back := UiArt.button("BACK TO INTERFACE", Vector2(344, 20), 9)
	back.pressed.connect(show_page.bind("interface"))
	_list.add_child(back)
	_hint("EVERY PART OF THE INTERFACE HAS ITS OWN FONT, WEIGHT AND SIZE. \"SAME AS WINDOWS\" FOLLOWS THE WINDOWS AND MENUS' FONT.")
	var fams: Array = UiArt.TEXT_FONT_ORDER
	for part in UiArt.TEXT_PARTS:
		var id := String(part[0])
		_heading(String(part[1]).to_upper())
		var sample := Label.new()
		sample.text = "Moon Gleam  +12 Strength  Barrow Wakes  1,250"
		sample.add_theme_font_override("font", UiArt.font(true, id))
		sample.add_theme_color_override("font_color", UiArt.GOLD_HI)
		sample.add_theme_color_override("font_shadow_color", UiArt.SHADOW)
		sample.add_theme_constant_override("shadow_offset_x", 1)
		sample.add_theme_constant_override("shadow_offset_y", 1)
		sample.clip_text = true
		sample.custom_minimum_size = Vector2(344, 0)
		var resize := func(): sample.add_theme_font_size_override("font_size", UiArt.tsize(12, id))
		resize.call()
		_list.add_child(sample)
		var names: Array = [] if id == "ui" else ["Same as windows"]
		for f in fams:
			names.append(String(UiArt.TEXT_FONTS[f][0]))
		var cur := String(settings.get_value("text", "font_" + id, "classic" if id == "ui" else ""))
		var at := fams.find(cur) + (0 if id == "ui" else 1)
		_row("FONT", _choice(names, maxi(0, at), func(i: int):
			var pick := ""
			if id == "ui":
				pick = String(fams[i])
			elif i > 0:
				pick = String(fams[i - 1])
			_text_set("font_" + id, pick)))
		_row("WEIGHT", _choice(UiArt.TEXT_WEIGHTS, int(settings.get_value("text", "weight_" + id, 1)), func(i: int):
			_text_set("weight_" + id, i)))
		_row("SIZE", _slider(float(settings.get_value("text", "size_" + id, 1.0)), float(part[2]), float(part[3]), 0.05,
				func(x: float):
			_text_set("size_" + id, x)
			resize.call()))
	_heading("RESET")
	var reset := UiArt.button("ALL TEXT BACK TO CLASSIC", Vector2(200, 18), 9)
	reset.pressed.connect(func():
		settings = UiArt.load_settings()
		if settings.has_section("text"):
			settings.erase_section("text")
		UiArt.save_settings(settings)
		UiArt.reload_text()
		if ui:
			ui.text_changed()
		show_page.call_deferred("text"))
	_list.add_child(reset)


func _text_set(key: String, value) -> void:
	_save("text", key, value)
	UiArt.reload_text()
	if ui:
		ui.text_changed()


## CHAT: which message types each of the chat's tabs shows (ChatWindow: GENERAL, LOCAL, LOOT, COMBAT), one ON / OFF
## per tab - wherever the tab is, in the chat or pulled out into its own window.
func _chat() -> void:
	_heading("CHAT TABS")
	_hint("THE CHAT HAS FOUR TABS. DRAG A TAB OUT OF THE CHAT (OR PRESS ITS ^) TO GIVE IT A WINDOW OF ITS OWN; DRAG IT BACK ONTO THE CHAT'S TABS (OR PRESS V) TO PUT IT BACK. A- AND A+ CHANGE THE TEXT SIZE. CHOOSE WHAT EACH TAB SHOWS.")
	if ui == null or ui.chat == null or ui.chat_combat == null:
		return
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 4)
	var hl := UiArt.label("MESSAGES", 9, UiArt.GOLD_HI)
	hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hl)
	for t in ChatWindow.TABS:
		var l := UiArt.label(String(t[1]), 8, UiArt.GOLD_HI)
		l.custom_minimum_size = Vector2(52, 16)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		head.add_child(l)
	_list.add_child(head)
	for spec in ChatWindow.TYPES:
		var kind: String = spec[0]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		var l := UiArt.label(spec[1], 9, UiArt.CREAM)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.custom_minimum_size.y = 18
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(l)
		for t in ChatWindow.TABS:
			var tid := String(t[0])
			var cw: ChatWindow = ui.chat if not ui.chat.find_tab(tid).is_empty() else ui.chat_combat
			var tab: Dictionary = cw.find_tab(tid)
			var tg := _toggle(kind in (tab.get("types", []) as Array), func(v: bool):
				var home: ChatWindow = ui.chat if not ui.chat.find_tab(tid).is_empty() else ui.chat_combat
				var lst: Array = (home.find_tab(tid).get("types", []) as Array).duplicate()
				if v and not lst.has(kind):
					lst.append(kind)
				elif not v:
					lst.erase(kind)
				home.set_tab_types(tid, lst))
			tg.custom_minimum_size = Vector2(52, 18)
			row.add_child(tg)
		_list.add_child(row)


## TOOLS: GM mode on the fly (/devmode, DevMode.cs), a button for each tool, and RESET ALL WINDOWS.
func _tools() -> void:
	_heading("GM MODE")
	if pregame or not Server.active:
		_hint("IN GAME ONLY.")
	else:
		var gm := _toggle(Server.priv_level > 1, func(v: bool):
			Server.command("/devmode " + ("on" if v else "off"))
			_status.text = "GM MODE %s" % ("ON" if v else "OFF"))
		gm.disabled = not Server.can_gm
		_row("GM MODE", gm)
		_hint("SWITCHES THIS ACCOUNT BETWEEN GM AND PLAYER AT ONCE, AND IT STAYS THAT WAY NEXT LOGIN. ONLY FOR AN ACCOUNT THAT HAS LOGGED IN AS A GM." if Server.can_gm
			else "THIS ACCOUNT HAS NEVER LOGGED IN AS A GM, SO IT CAN'T SWITCH.")
	_heading("TOOLS")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 5)
	for t in TOOLS:
		var b := UiArt.button(String(t[0]), Vector2(168, 20), 10)
		var locked: bool = bool(t[2]) and Server.priv_level <= 1
		b.disabled = locked or pregame or not Server.active
		b.tooltip_text = String(t[4]) + ("  (GM MODE ONLY)" if bool(t[2]) else "")
		var cmd := String(t[1])
		var opens := bool(t[3])
		b.pressed.connect(func():
			if cmd.begins_with("!"):                       # (a tool of the game's own, not the server's)
				var v := get_tree().current_scene
				if v and v.has_method(cmd.substr(1)):
					v.call(cmd.substr(1))
			else:
				Server.command(cmd)
			_status.text = "%s" % String(t[0])
			if opens:
				hide_window())
		grid.add_child(b)
	_list.add_child(grid)
	_hint("GREYED OUT: GM MODE ONLY. HOVER A BUTTON FOR WHAT IT DOES.")
	_heading("WINDOWS")
	var reset := UiArt.button("RESET ALL WINDOWS", Vector2(342, 20), 10)
	reset.pressed.connect(func():
		ui.reset_layout()
		_status.text = "EVERY WINDOW IS BACK IN ITS DEFAULT PLACE")
	if ui == null:
		reset.disabled = true
	_list.add_child(reset)


## WINDOWS (owner 2026-10-09; replaced by TOOLS 2026-11-21, kept for reference): one button per window that puts it back where it was before it was closed; RESET
## puts every window back in its default place.
func _windows() -> void:
	_heading("WINDOWS")
	_hint("OPEN OR CLOSE ANY WINDOW (LIT = OPEN). A WINDOW REOPENS WHERE IT WAS. THE PET WINDOW ALSO OPENS BY ITSELF WHEN YOU SUMMON A PET.")
	if ui == null:
		return
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 5)
	for spec in GameUI.RESTORABLE:
		var id: String = spec[0]
		var b := UiArt.button(spec[1], Vector2(168, 20), 10)
		var open: bool = ui.windows.has(id) and ui.windows[id].visible
		if open:
			b.add_theme_color_override("font_color", UiArt.GOLD_HI)
		if id == "minipet" and PlayerData.pet.is_empty():
			b.disabled = true
			b.tooltip_text = "YOU HAVE NO PET"
		if id == "raid" and not ui.raid_active:          # opens with /raid 40 or /raid 80 (level 50)
			b.disabled = true
			b.tooltip_text = "NO RAID - LEVEL 50: /RAID 40 OR /RAID 80"
		b.pressed.connect(func():
			if ui.windows.has(id) and ui.windows[id].visible:
				ui.windows[id].hide_window()
				_status.text = "%s CLOSED" % String(spec[1])
			else:
				ui.restore_window(id)
				_status.text = "%s OPENED" % String(spec[1])
			show_page("windows"))
		grid.add_child(b)
	var pb := UiArt.button("PET BUFFS", Vector2(168, 20), 10)          # the strip under the pet window
	var pb_on: bool = ui._pet_buffs != null and ui._pet_buffs.visible
	if pb_on:
		pb.add_theme_color_override("font_color", UiArt.GOLD_HI)
	pb.pressed.connect(func():
		ui.set_pet_buffs(not pb_on)
		_status.text = "PET BUFFS %s" % ("OFF" if pb_on else "ON")
		show_page("windows"))
	grid.add_child(pb)
	_list.add_child(grid)
	var gap := Control.new()
	gap.custom_minimum_size.y = 8
	_list.add_child(gap)
	var reset := UiArt.button("RESET ALL WINDOWS", Vector2(342, 20), 10)
	reset.pressed.connect(func():
		ui.reset_layout()
		_status.text = "EVERY WINDOW IS BACK IN ITS DEFAULT PLACE"
		show_page("windows"))
	_list.add_child(reset)


# --- the controller (owner 2026-11-10: "controller customization ... holding a button be a selectable input") -----

const PAD_GROUPS := [["COMBAT", ["attack", "defend", "parry_only", "dodge", "jump", "sprint_hold", "sprint_toggle", "sheathe",
		"weapon_cycle", "interact", "lock_on"]], ["STYLES", ["style_auto", "style_reactive", "style_position", "style_chain"]],
		["TARGETING", ["target_enemy", "target_friend"]], ["MOVING ABOUT", ["run_lock", "pull", "sit", "torch"]],
		["CAMERA", ["zoom_in", "zoom_out"]],
		["WINDOWS", ["hero", "bags", "map", "journal", "styles_window", "menu_wheel", "escape"]]]


func _controller() -> void:
	var back := UiArt.button("< KEYBOARD AND MOUSE", Vector2(344, 20), 9)
	back.pressed.connect(show_page.bind("controls"))
	_list.add_child(back)
	_heading("CONTROLLER")
	_row("LOOK SPEED", _slider(Pad.look_speed, 0.3, 2.5, 0.05, func(x: float):
		Pad.look_speed = x
		_save("pad", "look_speed", x)))
	_row("INVERT LOOK (UP / DOWN)", _toggle(Pad.invert_look, func(v: bool):
		Pad.invert_look = v
		_save("pad", "invert_look", v)))
	_row("HOLD TIME (A HELD BUTTON)", _slider(float(Pad.hold_ms), 150.0, 700.0, 10.0, func(x: float):
		Pad.hold_ms = int(x)
		_save("pad", "hold_ms", int(x))))
	_heading("CONTROLLER BUTTONS")
	var reset := UiArt.button("DEFAULT BUTTONS", Vector2(344, 18), 9)
	reset.pressed.connect(func():
		Pad.reset_bindings()
		show_page("controller")
		_status.text = "CONTROLLER BUTTONS BACK TO THE DEFAULTS")
	_list.add_child(reset)
	_hint("CLICK A BOX, THEN PRESS ON THE CONTROLLER. HOLD LB / RB (OR BOTH) FIRST FOR A COMBO; KEEP THE BUTTON DOWN FOR A HOLD. MENU OR ESC CANCELS, RIGHT-CLICK (X) CLEARS. A BUTTON DOES ONE THING: BINDING IT HERE TAKES IT FROM WHATEVER HAD IT.")
	var groups: Array = PAD_GROUPS.duplicate()
	for q in 3:
		var ids := []
		for slot in 10:
			ids.append("qb%d_%d" % [q + 1, slot + 1])
		groups.append(["QUICKBAR %d" % (q + 1), ids])
	for g in groups:
		_heading(String(g[0]))
		if String(g[0]) == "CAMERA":
			_hint("ALSO, ALWAYS: HOLD LB + RB AND PUSH THE RIGHT STICK UP TO ZOOM IN, DOWN TO ZOOM OUT.")
		for id in g[1]:
			_pad_row(String(id))


func _pad_row(id: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var l := UiArt.label(String(Pad.action_info(id)[1]).to_upper(), 9, UiArt.CREAM)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size.y = 18
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.clip_text = true
	row.add_child(l)
	var have: Array = Pad.inputs_of(id)
	for slot in 2:
		var input := String(have[slot]) if slot < have.size() else ""
		var b := UiArt.button(Pad.describe(input) if input != "" else "-", Vector2(104, 18), 8)
		b.clip_text = true
		b.pressed.connect(func():
			b.text = "PRESS..."
			_status.text = "PRESS ON THE CONTROLLER FOR %s" % String(Pad.action_info(id)[1]).to_upper()
			Pad.capture(func(got: String):
				if got == "menu":
					_status.text = "CANCELLED"
					b.text = Pad.describe(input) if input != "" else "-"
					return
				if input != "" and input != got:
					Pad.bind(input, "")
				var stolen := Pad.bind(got, id)
				var msg := "%s = %s%s" % [String(Pad.action_info(id)[1]).to_upper(), Pad.describe(got),
						("   (TAKEN FROM %s)" % String(Pad.action_info(stolen)[1]).to_upper()) if stolen != "" else ""]
				_reshow_page.call_deferred("controller", _scroll.scroll_vertical, msg)))
		b.gui_input.connect(func(e: InputEvent):
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_RIGHT and input != "":
				Pad.bind(input, "")
				b.text = "-"
				b.accept_event())
		row.add_child(b)
	_list.add_child(row)


func _reshow_page(p: String, at: int, message: String) -> void:
	show_page(p)
	_status.text = message
	await get_tree().process_frame
	if is_instance_valid(_scroll) and page == p:
		_scroll.scroll_vertical = at


# --- key capture ----------------------------------------------------------------------------------------------

func _start_capture(id: String, slot: int, b: Button) -> void:
	if not _capture.is_empty():
		_capture[2].text = _key_text(_capture[0], _capture[1])
	_capture = [id, slot, b]
	b.text = "PRESS A KEY"
	_status.text = "PRESS A KEY FOR %s" % Keybinds.label_of(id).to_upper()


func _key_text(id: String, slot: int) -> String:
	var keys: Array = Keybinds.bindings.get(id, [])
	return String(keys[slot]) if slot < keys.size() and keys[slot] != "" else "-"


func _input(event: InputEvent) -> void:
	if Pad.capturing() and visible and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		Pad.cancel_capture()
		show_page("controller")
		_status.text = "CANCELLED"
		get_viewport().set_input_as_handled()
		return
	if _capture.is_empty() or not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		_capture[2].text = _key_text(_capture[0], _capture[1])
		_capture = []
		_status.text = ""
		get_viewport().set_input_as_handled()
		return
	var pressed: bool = (event is InputEventKey and event.pressed and not event.echo) or \
			(event is InputEventMouseButton and event.pressed)
	if not pressed:
		return
	var binding := Keybinds.describe(event)
	if binding == "":
		return
	get_viewport().set_input_as_handled()
	var id: String = _capture[0]
	var slot: int = _capture[1]
	_capture = []
	var stolen := Keybinds.bind(id, slot, binding)
	_status.text = "%s = %s%s" % [Keybinds.label_of(id).to_upper(), binding.to_upper(),
			("   (TAKEN FROM %s)" % stolen.to_upper()) if stolen != "" else ""]
	_reshow_controls.call_deferred(_scroll.scroll_vertical, _status.text)


## The controls page drawn again with the new keys, where you were in it and with the binding's message kept (a player
## report 2026-10-17: every key bound jumped the list back to the top, and the rebuild wiped "TAKEN FROM ...").
func _reshow_controls(at: int, message: String) -> void:
	show_page("controls")
	_status.text = message
	await get_tree().process_frame                         # the rows laid out: the scroll range is back
	if is_instance_valid(_scroll) and page == "controls":
		_scroll.scroll_vertical = at


func capturing() -> bool:
	return not _capture.is_empty() or Pad.capturing()


# --- apply ----------------------------------------------------------------------------------------------------

## APPLY: the picked resolution / window mode tried, the old one kept to go back to.
func _try_display() -> void:
	if _pend_res == null and _pend_mode == "":
		_status.text = "NOTHING CHANGED"
		return
	var old_mode := String(settings.get_value("display", "window_mode", _current_mode()))
	var old_res = settings.get_value("display", "resolution", [])
	if not (old_res is Array and old_res.size() == 2):
		var ws := DisplayServer.window_get_size()
		old_res = [ws.x, ws.y]
	if _trial.is_empty():
		_trial = {"mode": old_mode, "res": old_res}
	var mode := _pend_mode if _pend_mode != "" else old_mode
	var res = _pend_res if _pend_res is Array else old_res
	_trial["new_mode"] = mode
	_trial["new_res"] = res
	_pend_res = null
	_pend_mode = ""
	_apply_window(mode, res)
	_trial_left = CONFIRM_S
	show_page("video")


func _trial_tick(delta: float) -> void:
	_trial_left -= delta
	if is_instance_valid(_trial_label):
		_trial_label.text = "KEEP THESE DISPLAY SETTINGS? GOING BACK IN %d SECONDS." % ceili(maxf(_trial_left, 0.0))
	if _trial_left <= 0.0:
		_end_trial(false)




## KEEP: saved (the game starts with it). REVERT / time up / closed: the old one put back.
func _end_trial(keep: bool) -> void:
	if _trial.is_empty():
		return
	var t := _trial
	_trial = {}
	if keep:
		_save("display", "window_mode", t.new_mode)
		_save("display", "resolution", t.new_res)
		_save("display", "screen", DisplayServer.window_get_current_screen())
		var back := ConfigFile.new()                       # (what the file on disk holds now - not the copy in memory)
		var err := back.load(UiArt.settings_path)
		print("[display] kept: %s %s on screen %d - in %s (read back: error %d): %s %s" % [t.new_mode, str(t.new_res),
				DisplayServer.window_get_current_screen(), ProjectSettings.globalize_path(UiArt.settings_path), err,
				str(back.get_value("display", "window_mode", "-")), str(back.get_value("display", "resolution", "-"))])
		if err == OK and String(back.get_value("display", "window_mode", "")) == String(t.new_mode):
			_status.text = "DISPLAY SETTINGS KEPT"
		else:
			_status.text = "DISPLAY SETTINGS KEPT FOR NOW - THE SETTINGS FILE DIDN'T TAKE THEM (%s)" % \
					(UiArt.last_error.to_upper() if UiArt.last_error != "" else "READ BACK: ERROR %d" % err)
	else:
		_apply_window(String(t.mode), t.res)
		_status.text = "DISPLAY SETTINGS PUT BACK"
	if visible and page == "video":
		show_page.call_deferred("video")


func _apply_fps(cap: int) -> void:
	BootSettings.apply_fps(cap)


func _apply_window(mode: String, res) -> void:
	BootSettings.apply_display(mode, res)                 # one place for the window rules (game/ui/boot_settings.gd)


## A bus's saved volume; sound effects start at the old shared "effects + ambience" level until set on their own.
func _volume(bus: String) -> float:
	var fallback = settings.get_value("audio", "ambient", 100) if bus == "Effects" else 100
	return float(settings.get_value("audio", bus.to_lower(), fallback))


func _apply_volumes() -> void:
	for v in VOLUMES:
		var i := AudioServer.get_bus_index(v[0])
		if i >= 0:
			var x := _volume(String(v[0]))
			AudioServer.set_bus_volume_db(i, linear_to_db(maxf(x / 100.0, 0.0001)))


func _to_character_select() -> void:
	if Server.active:                                      # the server's /quit: saved, then its Quit brings the
		hide_window()                                      # character screen (Server.quit_world)
		Server.quit_world(false)
		return
	PlayerData.save_character()
	get_tree().change_scene_to_file("res://game/pregame.tscn")


func _quit_game() -> void:
	if Server.active:                                      # saved by the server first, then out of the game
		hide_window()
		Server.quit_world(true)
		return
	get_tree().quit()
