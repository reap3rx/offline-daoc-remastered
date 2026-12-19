class_name UiArt
extends RefCounted
## Shared look for the 1.65 in-game interface: the client's original UI bitmaps (content/ui/classic, x4plus at 4x,
## pipeline/build_ui_classic.py) and the "new old" text style (NEW OLD UI DIRECTION.md: Minion Pro bold, ALL CAPS,
## gold headings, cream text, drop shadow). Art coordinates are in the original bitmap pixels (x4plus = x4).

const DIR := "res://content/ui/classic"
const FONT_DIR := "res://content/ui/fonts"
const K := 4.0                                   # x4plus scale
const GOLD := Color(0.86, 0.71, 0.38)
const GOLD_HI := Color(1.0, 0.85, 0.45)
const CREAM := Color(0.93, 0.89, 0.78)
const DIM := Color(0.6, 0.57, 0.52)
const RED := Color(1.0, 0.42, 0.35)
const GREEN := Color(0.45, 0.95, 0.45)
const SHADOW := Color(0, 0, 0, 0.95)

## Where the interface keeps its settings; test runs (--ui-test) use their own file so they never move the
## owner's windows.
static var settings_path := "user://settings.cfg"
## The interface a first start begins with (copied into the settings file once).
const DEFAULTS := "res://game/ui/default_settings.cfg"
static var _good: ConfigFile = null              # the settings as last read or written whole ...
static var _good_path := ""                      # ... and the file they are of
static var _retry := 0
## A spare copy of the [display] section, written with every save that has one (owner 2026-11-14: the work PC still came
## up windowed and smaller every start). The start falls back on it when the settings file has no display settings.
const DISPLAY_COPY := "user://display.cfg"
## Why the last save didn't reach the disk ("" when it did): Options > VIDEO shows it.
static var last_error := ""


## The settings file, read whole - or, when it can't be read just now, the copy last read or written whole (owner
## 2026-11-13: "Display settings do not save after client restart (on my work pc)": a virus scanner holding the file
## for a moment after a write made the next read fail, and that save wrote a file of one setting over all the rest).
## Every part of the game reads and writes the settings through here.
static func load_settings() -> ConfigFile:
	var cfg := ConfigFile.new()
	var err := cfg.load(settings_path)
	if err == OK:
		_good = _copy(cfg)
		_good_path = settings_path
		return cfg
	if not FileAccess.file_exists(settings_path):
		# a first start: the default interface (owner 2026-12-18: his layout, keys and look made the defaults),
		# written as the player's own file so every part of the game reads the same thing
		if settings_path == "user://settings.cfg" and cfg.load(DEFAULTS) == OK:
			save_settings(cfg)
			return _copy(cfg)
		return ConfigFile.new()                      # (nothing yet)
	if _good != null and _good_path == settings_path:
		return _copy(_good)
	if err == ERR_PARSE_ERROR:                       # (a damaged file: kept beside it, the rest read as far as it goes)
		DirAccess.copy_absolute(ProjectSettings.globalize_path(settings_path),
				ProjectSettings.globalize_path(settings_path + ".damaged"))
	return cfg


## Saved; a file the system won't let us write just now is tried again a moment later.
static func save_settings(cfg: ConfigFile) -> void:
	_good = _copy(cfg)
	_good_path = settings_path
	var err := cfg.save(settings_path)
	if err == OK:
		_retry = 0
		last_error = ""
		if settings_path == "user://settings.cfg" and cfg.has_section("display"):
			var d := ConfigFile.new()
			for k in cfg.get_section_keys("display"):
				d.set_value("display", k, cfg.get_value("display", k))
			d.save(DISPLAY_COPY)
		return
	last_error = "couldn't write %s (error %d)" % [ProjectSettings.globalize_path(settings_path), err]
	print("[settings] %s - trying again" % last_error)
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or _retry >= 6:
		return
	_retry += 1
	tree.create_timer(0.5 * _retry).timeout.connect(func():
		if _good != null and _good_path == settings_path:
			save_settings(_copy(_good)))


static func _copy(cfg: ConfigFile) -> ConfigFile:
	var c := ConfigFile.new()
	c.parse(cfg.encode_to_text())
	return c
static var _tex := {}
static var _fonts := {}


static func tex(name: String) -> Texture2D:
	if not _tex.has(name):
		var up := "%s/x4plus/%s.png" % [DIR, name]
		var img: Image = Image.load_from_file(ProjectSettings.globalize_path(up)) if FileAccess.file_exists(up) else null
		if img == null:
			img = Image.load_from_file(ProjectSettings.globalize_path("%s/original/%s.png" % [DIR, name]))
			if img:
				img.resize(img.get_width() * 4, img.get_height() * 4, Image.INTERPOLATE_LANCZOS)
		if img:
			img.generate_mipmaps()
		_tex[name] = ImageTexture.create_from_image(img) if img else null
	return _tex[name]


## A region of a classic bitmap, in original pixels.
static func region(name: String, r: Rect2) -> AtlasTexture:
	var a := AtlasTexture.new()
	a.atlas = tex(name)
	a.region = Rect2(r.position * K, r.size * K)
	a.filter_clip = true
	return a


## The interface's face for a part of it (TEXT_PARTS: "ui" the windows and menus, "chat", "names" ...), bold or not -
## its font family, weight and size are the player's (owner 2026-11-16: "text scale/style/weight options in the UI would
## be useful, because text like in the events window and quest window is small and thin hard to read ... Make sure UI
## elements, name plates, damage numbers from the name plates, etc are all included and separate, so they can be
## customized individually"; "DAoC, modern, and some other ones that would look good and have some sort of
## fantasy/visual appeal"). Options > Interface > TEXT AND FONTS. Each part's face is one FontVariation that
## reload_text() changes in place, so text already drawn takes a new family or weight at once; sizes apply as the part
## is next laid out (text_scale).
static func font(bold := true, part := "ui") -> Font:
	var key := "%s|%s" % [part, bold]
	if not _fonts.has(key):
		_fonts[key] = FontVariation.new()
		_set_face(_fonts[key], bold, part)
	return _fonts[key]


## The families: [shown name, bold file, regular file, variable weight axis (wght) or not]. Classic is the 1.65
## client's Minion Pro, Modern its Myriad Pro; the rest are SIL Open Font License faces (content/ui/fonts/OFL-*.txt).
const TEXT_FONTS := {
	"classic": ["DAoC Classic (Minion)", "minionpro-bold.ttf", "minionpro-regular.ttf", false],
	"modern": ["Modern (Myriad)", "myriadpro-semibold.ttf", "myriadpro-regular.ttf", false],
	"storybook": ["Storybook (Alegreya)", "alegreya.ttf", "alegreya.ttf", true],
	"engraved": ["Engraved (Cinzel)", "cinzel.ttf", "cinzel.ttf", true],
	"old_print": ["Old Print (IM Fell)", "imfell.ttf", "imfell.ttf", false],
	"readable": ["Easy Reading (Atkinson)", "atkinson-bold.ttf", "atkinson-regular.ttf", false],
}
const TEXT_FONT_ORDER := ["classic", "modern", "storybook", "engraved", "old_print", "readable"]
## [id, shown name, its own size range]: every part's family ("" = the windows' own), weight and size, separately.
const TEXT_PARTS := [["ui", "Windows and menus", 0.85, 1.25], ["events", "Events tracker", 0.8, 1.8],
		["quests", "Quest journal", 0.8, 1.6], ["chat", "Chat", 0.8, 1.8], ["tooltips", "Tooltips", 0.8, 1.6],
		["names", "Names over heads", 0.7, 1.8], ["plates", "Nameplate bars", 0.7, 1.8],
		["damage", "Combat text: enemies and pets", 0.6, 2.0], ["damage_own", "Combat text: yours", 0.6, 2.0],
		["bubbles", "Speech bubbles", 0.7, 1.8]]
const TEXT_WEIGHTS := ["Light", "Regular", "Bold", "Heavy"]
const _EMBOLDEN := [-0.22, 0.0, 0.45, 0.9]
const _WGHT := [-100, 0, 150, 250]
static var text_rev := 0                          # goes up with every change (parts that lay text out once watch it)
static var _text := {}                            # [text] settings, read once (reload_text)
static var _files := {}                           # file -> FontFile


static func _file(file: String) -> FontFile:
	if not _files.has(file):
		var f := FontFile.new()
		f.load_dynamic_font(ProjectSettings.globalize_path("%s/%s" % [FONT_DIR, file]))
		# the whole UI is drawn scaled (800x600 layout units -> the window); distance-field glyphs stay sharp at any
		# scale instead of a small bitmap font blown up (owner: "text too low res")
		f.multichannel_signed_distance_field = true
		f.msdf_pixel_range = 8
		f.msdf_size = 48
		_files[file] = f
	return _files[file]


static func _text_cfg() -> Dictionary:
	if _text.is_empty():
		var cfg := load_settings()
		_text["_"] = true
		if cfg.has_section("text"):
			for k in cfg.get_section_keys("text"):
				_text[k] = cfg.get_value("text", k)
	return _text


## A part's family ("classic" ...): its own, else the windows', else Classic.
static func text_family(part: String) -> String:
	var t := _text_cfg()
	var f := String(t.get("font_" + part, ""))
	if f == "" or not TEXT_FONTS.has(f):
		f = String(t.get("font_ui", "classic"))
	return f if TEXT_FONTS.has(f) else "classic"


static func text_weight(part: String) -> int:
	return clampi(int(_text_cfg().get("weight_" + part, 1)), 0, TEXT_WEIGHTS.size() - 1)


## A part's text size, as a multiplier (1.0 = as built).
static func text_scale(part: String) -> float:
	return clampf(float(_text_cfg().get("size_" + part, 1.0)), 0.5, 2.5)


## A size in font pixels for a part: `px` as built, times the player's size.
static func tsize(px: float, part := "ui") -> int:
	return maxi(5, roundi(px * text_scale(part)))


static func _set_face(v: FontVariation, bold: bool, part: String) -> void:
	var fam: Array = TEXT_FONTS[text_family(part)]
	v.base_font = _file(String(fam[1] if bold else fam[2]))
	var w := text_weight(part)
	if bool(fam[3]):
		v.variation_embolden = 0.0
		v.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): clampi((700 if bold else 400) + int(_WGHT[w]), 400, 900)}
	else:
		v.variation_opentype = {}
		v.variation_embolden = float(_EMBOLDEN[w]) + (0.35 if bold and fam[1] == fam[2] else 0.0)


## The [text] settings changed (Options): every face takes them now; sizes as each part lays its text out again.
static func reload_text() -> void:
	_text.clear()
	for key in _fonts:
		var f := String(key).split("|")
		_set_face(_fonts[key], f[1] == "true", f[0])
	text_rev += 1


## A line cut to a width, with "..." (the event tracker's and the quest log's). 2026-11-15: both cut a letter at a time
## and measured the whole line again after each - a long hint was a hundred measurements, a quarter of a second in the
## frame it first showed (found as the last of the "nothing ran" freezes). Halving finds the cut in about seven, and
## a line already cut is remembered.
static var _fit_cache := {}

static func fit(f: Font, s: String, fs: int, w: float) -> String:
	if s.length() <= 3 or f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= w:
		return s
	var key := "%d|%d|%d|%s" % [f.get_instance_id(), fs, int(w), s]
	if _fit_cache.has(key):
		return _fit_cache[key]
	var lo := 3                                           # the longest start known to fit (at least three letters stay)
	var hi := s.length()                                  # the shortest known not to
	while hi - lo > 1:
		var mid := (lo + hi) / 2
		if f.get_string_size(s.substr(0, mid) + "...", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w:
			hi = mid
		else:
			lo = mid
	if _fit_cache.size() > 400:
		_fit_cache.clear()
	_fit_cache[key] = s.substr(0, lo) + "..."
	return _fit_cache[key]


## A text broken into lines that fit a width (word by word; the last line cut with "..." past max_lines) - the
## trackers' objectives, whole instead of cut off (owner 2026-12-04: "making the two trackers easier to read").
static var _wrap_cache := {}

static func wrap(f: Font, s: String, fs: int, w: float, max_lines := 3) -> Array:
	var key := "%d|%d|%d|%d|%s" % [f.get_instance_id(), fs, int(w), max_lines, s]
	if _wrap_cache.has(key):
		return _wrap_cache[key]
	var lines: Array = []
	var cur := ""
	for word in s.split(" ", false):
		var t := word if cur == "" else cur + " " + word
		if cur != "" and f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w:
			lines.append(cur)
			cur = word
		else:
			cur = t
	if cur != "":
		lines.append(cur)
	if lines.size() > max_lines:
		var rest := " ".join(PackedStringArray(lines.slice(max_lines - 1)))
		lines = lines.slice(0, max_lines - 1)
		lines.append(rest)
	if not lines.is_empty():
		lines[lines.size() - 1] = fit(f, String(lines[lines.size() - 1]), fs, w)
	if _wrap_cache.size() > 400:
		_wrap_cache.clear()
	_wrap_cache[key] = lines
	return lines


## Every letter the interface is likely to draw, made ready at start on a worker (2026-11-15: the fonts are drawn from
## distance fields, sharp at any size, and each letter's field takes a few milliseconds to work out the first time it
## is drawn - the first paragraph in the regular face, an event's hint, held a frame a quarter of a second; so did
## every later text with enough new letters in it).
static var _fonts_warm := false

static var _bot_opts_at := -1.0
static var _bot_opts := {}


## Options > INTERFACE > BOTS: "names_gamebots", "names_companions", "map_dots" (all on by default). Read once a second.
## The interface's animations, each on or off (Options > Interface > ANIMATIONS, settings.cfg [animations]; owner
## 2026-12-06: "An animations button (which would contain options to disable or change any of the UI animations we've
## made"): read again at most once a second. All on unless turned off.
static var _anim := {}
static var _anim_at := -10.0


static func anim(key: String) -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _anim_at > 1.0:
		_anim_at = now
		_anim.clear()
		var cfg := load_settings()
		if cfg.has_section("animations"):
			for k in cfg.get_section_keys("animations"):
				_anim[k] = bool(cfg.get_value("animations", k, true))
	return bool(_anim.get(key, true))


static func anim_reload() -> void:
	_anim_at = -10.0


static func bot_option(key: String) -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _bot_opts_at > 1.0:
		_bot_opts_at = now
		var cfg := load_settings()
		for k in ["names_gamebots", "names_companions", "map_dots", "names_all"]:
			_bot_opts[k] = bool(cfg.get_value("bots", k, true))
		_bot_opts["names_cone"] = bool(cfg.get_value("bots", "names_cone", false))
		_bot_opts["names_cone_deg"] = float(cfg.get_value("bots", "names_cone_deg", 30.0))
	return bool(_bot_opts.get(key, true))


## Options > NAMES > ONLY IN FRONT: the cone's width in degrees (owner 2026-12-18).
static func names_cone_deg() -> float:
	bot_option("names_cone")
	return float(_bot_opts.get("names_cone_deg", 30.0))


static func warm_fonts() -> void:
	if _fonts_warm:
		return
	_fonts_warm = true
	var chars := ""
	for c in range(0x20, 0x7F):
		chars += char(c)
	for c in range(0xA1, 0x100):
		chars += char(c)
	chars += "\u2013\u2014\u2018\u2019\u201C\u201D\u2026\u2022"
	var faces := [font(true), font(false)]
	WorkerThreadPool.add_task(func():
		var t0 := Time.get_ticks_msec()
		for f in faces:
			(f as Font).get_string_size(chars, HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
		print("[fonts] %d letters of %d faces made ready in %d ms" % [chars.length(), faces.size(), Time.get_ticks_msec() - t0]), false, "interface fonts")


## A caps label in the new-old style.
static func label(text: String, size := 11, color := CREAM, bold := true) -> Label:
	var l := Label.new()
	l.text = text.to_upper()
	l.add_theme_font_override("font", font(bold))
	l.add_theme_font_size_override("font_size", tsize(size))
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", SHADOW)
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	themed(l)
	return l


## Make a control measure itself with its own font now. Outside the scene tree Godot sizes text controls with the
## default 16 px font, and a size set then never shrinks back: the owner's low status name, the 31-unit-tall chat
## input, the oversized buttons. Call after the theme overrides, before setting the size.
static func themed(c: Control) -> Control:
	c.notification(Control.NOTIFICATION_THEME_CHANGED)
	return c


## A picture of a classic bitmap (or a region of it) sized in original pixels.
static func picture(name: String, r := Rect2()) -> TextureRect:
	var t := TextureRect.new()
	t.texture = region(name, r) if r.size != Vector2.ZERO else tex(name)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_SCALE
	t.size = r.size if r.size != Vector2.ZERO else Vector2(t.texture.get_width(), t.texture.get_height()) / K
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t


## A text button in the client's own bar look - the pregame bar (misc_pieces_new: normal / hover / pressed /
## disabled, x4plus), the same buttons as the character screens - bold caps text shrunk to fit.
static func button(text: String, size := Vector2(56, 14), font_size := 9) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	var caption := text.to_upper()
	var fs := tsize(font_size)
	# shrink until the caption fits inside the bar art's rounded ends, outline included (owner: no cut-off text)
	while fs > 6 and font(true).get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 4 > size.x - minf(18.0, size.x * 0.12):
		fs -= 1
	b.add_theme_font_override("font", font(true))
	b.add_theme_font_size_override("font_size", fs)
	b.add_theme_color_override("font_color", CREAM)
	b.add_theme_color_override("font_hover_color", GOLD_HI)
	b.add_theme_color_override("font_pressed_color", Color(1.0, 0.75, 0.0))
	b.add_theme_color_override("font_hover_pressed_color", Color(1.0, 0.75, 0.0))
	b.add_theme_color_override("font_disabled_color", Color(0.45, 0.42, 0.38))
	b.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	b.add_theme_constant_override("outline_size", 2)
	var states := {"normal": 0, "hover": 1, "pressed": 2, "hover_pressed": 2, "disabled": 3}
	for k in states:
		b.add_theme_stylebox_override(k, bar_style(states[k]))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	themed(b)
	# text and size last: a Button sizes itself to its text, and with the text set first it measured it in Godot's
	# default 16 px font and kept that size (the owner's cut-off / overlapping buttons)
	b.text = caption
	b.custom_minimum_size = size
	b.size = size
	b.ready.connect(func(): b.size = size)                 # theme overrides only apply inside the tree
	return b


## A yes / no box in the black granite of the client's windows (owner 2026-10-10: not the engine's grey dialog): the
## chat box frame (chatext) as a nine-patch over a dimmed screen, gold title, cream text, the bar buttons. A click
## outside the box is the cancel.
static func confirm(parent: Control, title: String, text: String, ok_text: String, cancel_text: String,
		on_ok: Callable, on_cancel := Callable()) -> Control:
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.45)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(shade)
	var w := 300.0
	var h := 112.0 if title != "" else 96.0
	var box := Control.new()
	box.size = Vector2(w, h)
	var area := parent.size if parent.size != Vector2.ZERO else parent.get_viewport_rect().size
	box.position = ((area - box.size) * 0.5).floor()
	shade.add_child(box)
	var y := 16.0
	if title != "":
		var t := label(title.to_upper(), 11, GOLD_HI)
		t.position = Vector2(0, y)
		t.size = Vector2(w, 14)
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(t)
		y += 18.0
	var body := label(text.to_upper(), 9, CREAM)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART   # before the size: it wraps to the box, not the text
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	body.custom_minimum_size = Vector2(w - 28, 0)
	box.add_child(body)
	body.position = Vector2(14, y)
	body.size = Vector2(w - 28, 36)
	var done := func(ok: bool):
		shade.queue_free()
		if ok:
			on_ok.call()
		elif on_cancel.is_valid():
			on_cancel.call()
	var yes := button(ok_text, Vector2(84, 16), 9)
	yes.position = Vector2(w * 0.5 - 94, h - 30)
	yes.pressed.connect(done.bind(true))
	box.add_child(yes)
	var no := button(cancel_text, Vector2(84, 16), 9)
	no.position = Vector2(w * 0.5 + 10, h - 30)
	no.pressed.connect(done.bind(false))
	box.add_child(no)
	# on parchment, as every window (owner 2026-12-04: no old art - this was the chat box's chatext.bmp)
	load("res://game/ui/parchment_skin.gd").dress_panel(box, "tooltips")
	# a controller can answer it (owner 2026-11-13: group invites, resurrection, the constitution healer "should become
	# selectable with the controller"): the pointer comes out and sits on the first answer (A), B / Esc is the second;
	# while one shows, the pointer stays out (action combat) and the d-pad walks only its buttons (Pad._usables)
	shade.add_to_group("ui_modal")
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	var sc := Shortcut.new()
	sc.events = [esc]
	no.shortcut = sc
	no.shortcut_feedback = false
	no.shortcut_in_tooltip = false
	var tree := Engine.get_main_loop() as SceneTree
	var pad: Node = tree.root.get_node_or_null("Pad") if tree else null
	if pad and bool(pad.get("active")):
		pad.call_deferred("_point_at", yes)
	shade.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and not Rect2(box.position, box.size).has_point(e.position):
			done.call(false))
	return shade


static func bar_style(state: int) -> StyleBox:
	if not _tex.has("_bar"):
		var img := Image.load_from_file(ProjectSettings.globalize_path("res://content/pregame/ui/small/misc_pieces_new.png"))
		if img:
			img.generate_mipmaps()
		_tex["_bar"] = ImageTexture.create_from_image(img) if img else null
	var t: Texture2D = _tex["_bar"]
	if t == null:
		var f := StyleBoxFlat.new()
		f.bg_color = Color(0.12, 0.1, 0.08)
		f.border_color = GOLD.darkened(0.3)
		f.set_border_width_all(1)
		return f
	var s := StyleBoxTexture.new()
	s.texture = t
	s.region_rect = Rect2(0, (105 + state * 22) * 4, 102 * 4, 22 * 4)
	s.set_content_margin_all(2)
	return s


## Tooltips the client's way: a short caption in a dark box (the client's tooltips.csv is captions; item details
## live in the information window). Tooltips are their own little windows, so the size is screen pixels.
## Every tooltip the same dark box, wherever its control lives (owner 2026-12-02: the new windows outside the game UI's
## layer - the journal book, the parchment pages, the graveyard's tablets - showed Godot's own half-clear tooltip): the
## tooltip look put on the default theme every control falls back to.
static func install_tooltips() -> void:
	var t := tooltip_theme()
	var d := ThemeDB.get_default_theme()
	if d == null:
		return
	d.set_stylebox("panel", "TooltipPanel", t.get_stylebox("panel", "TooltipPanel"))
	d.set_font("font", "TooltipLabel", t.get_font("font", "TooltipLabel"))
	d.set_font_size("font_size", "TooltipLabel", t.get_font_size("font_size", "TooltipLabel"))
	for k in ["font_color", "font_shadow_color"]:
		d.set_color(k, "TooltipLabel", t.get_color(k, "TooltipLabel"))
	for k in ["shadow_offset_x", "shadow_offset_y"]:
		d.set_constant(k, "TooltipLabel", t.get_constant(k, "TooltipLabel"))


static func tooltip_theme() -> Theme:
	var t := Theme.new()
	var panel := StyleBoxFlat.new()
	# a card of parchment like every window (owner 2026-12-04: tooltips and small menus "in parchment" too) - solid, an
	# ink rim; room to breathe (owner 2026-11-16: "too cramped"); solid (owner 2026-12-02: "too transparent,
	panel.bg_color = Color(0.95, 0.89, 0.74, 0.99)
	panel.border_color = Color(0.30, 0.15, 0.08, 0.85)
	panel.shadow_color = Color(0, 0, 0, 0.45)              # hard to see against the new UI elements") with a soft
	panel.shadow_size = 4                                  # shadow to lift it off the parchment
	panel.set_border_width_all(1)
	panel.set_corner_radius_all(3)
	panel.content_margin_left = 10
	panel.content_margin_right = 10
	panel.content_margin_top = 6
	panel.content_margin_bottom = 8
	t.set_stylebox("panel", "TooltipPanel", panel)
	t.set_font("font", "TooltipLabel", font(true, "tooltips"))
	t.set_font_size("font_size", "TooltipLabel", tsize(13, "tooltips"))
	t.set_color("font_color", "TooltipLabel", Color(0.30, 0.15, 0.08))
	t.set_color("font_shadow_color", "TooltipLabel", Color(0, 0, 0, 0))
	t.set_constant("shadow_offset_x", "TooltipLabel", 1)
	t.set_constant("shadow_offset_y", "TooltipLabel", 1)
	return t
