extends Control
## The realm stand (claude 2026-12-06; owner: "The Health Orb/experience/level/name I want to be stylized ... For the
## health orb, I want it to be smooth animation, and look like a sloshing liquid a bit when it fills or depletes. The
## little orbs on the sides are the EXP bubbles that are reminiscent of DAoC's exp bubbles, with each representing a
## 10th of a level. The bar at the bottom will fill and filling once fills a bubble. All 10 bubbles get filled it's a
## level. I want them to have a nice glow as they fill, and look empty. Texturize and give everything a nice, fantasy
## feel. The thing that holds the health orb will be the emblem for each realm (chalice for Albion, Tree for Hibernia,
## Hammer for Midgard, with the EXP bubbles evenly following the edge of those logos. The player's level will be in the
## middle of the XP bar ... The name at the bottom will be the player's name and their class" ... "keeping them [the
## endurance and power] as the top part of the glass orb of health ... textured to look like curved glass phials of
## liquid endurance and power on top of the glass health orb. The EXP bubbles and bar at the bottom can have a glass
## orb feel as well, with it filling with a glowing EXP blue energy").
## Pieces, each its own shader: the emblem (a signed distance field made from the game's own emblem silhouettes -
## art/emblem_<realm>.png - lit as bevelled enamel and gold, carved stone, or flat glass by UI style), the health orb
## (liquid that springs to its level and sloshes: a tilt and a wave from how fast it moved), the two phials over it,
## ten bubbles along the emblem's edge, and the name plate with the experience tube along its top and your level on it.
## UI SETTINGS id "orb" (its style and how solid its plate is).

const S := 240.0                         # the emblem's square, in UI units (owner 2026-12-06: "maybe the tree itself
                                         # needs to be a bit bigger, so it doesn't look like the orb is spilling from it")
const ORB_R := 47.0                      # the orb's radius (kept as it was while the emblem grew round it)
const RING_T := 1.27                     # the setting's outer edge over the top (round the phials), in orb radii
const RING_B := 1.08                     # and round the bottom (a lip hugging the orb)
## The name plate (2026-12-06, the owner's sketch; then "I think the health orb should be separate from the name plate.
## The name plate should not be movable ... I want those [EXP] orbs to be built into the marble above the bar. So the
## name plate bar and XP bar will be it's own unit. Have the part of the XP bar where the level rests be solid, and make
## the gold level number look like it's carved into that spot"): a low marble mound at the bottom centre - its top a
## shallow arch as wide as the name, the ten experience bubbles set in a row under the arch (five either side of the
## middle), the experience channel under them broken in the middle by a solid boss with your level carved in gold, the
## name carved under it, its ends sweeping down in a Greek base's curve into the bezel along the bottom of the screen.
const FLARE := 46.0                      # how far each end sweeps out
## (then, 2026-12-06 again: "I liked the curve of the XP bar that you had made previously ... The bar being broken up by
## the level number doesn't work, so instead have it embedded in the marble above it, and the 5 bubbles curved along
## the XP bar above it" ... "The number should just look carved into the marble between the XP bubbles"): one channel
## following the arch, the bubbles in a row following it above, the level carved in the gap between their halves.
const ARCH := 6.0                        # how far the top falls from the middle to the name's ends
const TOP0 := 2.0
const BUB_D := 12.0                      # the bubbles' centres, down from the arch
const BUB_R := 6.5
const CH_D := 29.0                       # the channel's centre line, down from the arch
const CH_H := 6.0                        # its half height
const MIN_SHAFT := 320.0                 # the plate's narrowest (its arch, bubbles and channel keep their look)
const GAP := 20.0                        # half the gap between the bubbles' halves, where the level is carved
const NAME_Y := 56.0                     # the name's baseline
const BASE_Y := 66.0                     # where it meets the bezel
const PLATE_H := 72.0
const BEZEL_H := PLATE_H - BASE_Y        # the strip along the bottom of the screen
const ART := "res://game/ui/art/"
## (tools: hud/emblems.py and hud/layout.py) per realm: its emblem file and the orb's centre, in 0..1 of the square.
## "size": the emblem's drawn square (owner 2026-12-06: "The orb looks good on the Hibernia one, but the albion one was
## much too big" - the chalice smaller round the same orb, the orb sitting down in its cup, as his sketch).
const REALMS := {
	"alb": {"file": "emblem_albion.png", "col": Color(0.62, 0.10, 0.09), "orb": [0.5, 0.25], "size": 170.0},
	"hib": {"file": "emblem_hibernia.png", "col": Color(0.14, 0.46, 0.16), "orb": [0.5, 0.33], "size": 240.0},
	"mid": {"file": "emblem_midgard.png", "col": Color(0.13, 0.26, 0.62), "orb": [0.5, 0.26], "size": 240.0}}
const PAD := 0.3                         # the emblem's rect reaches this far (of its size) past its square each side:
                                         # room for the setting where the orb stands out of a small emblem
const FOOT := 0.925                      # the emblem's foot, down its square

const HEALTH := Color(0.80, 0.08, 0.07)
const HEALTH_DEEP := Color(0.30, 0.01, 0.02)
const ENDURANCE := Color(0.30, 0.86, 0.28)
const POWER := Color(0.98, 0.80, 0.22)
const EXP := Color(0.28, 0.62, 1.0)
const GOLD := Color(0.86, 0.68, 0.32)

var realm := ""
var style := "parchment"
var plate_style := "parchment"
var emblem: TextureRect
var orb: ColorRect
var phials: ColorRect
var setting: ColorRect                   # the shadow the setting casts into the glass
var words: Control                       # the orb's numbers
## The name plate's pieces live in plate_root - a piece of its own (the HUD puts it in plate_host, fixed at the bottom
## centre; without a host it hangs under the emblem, for the test runs).
var plate_host: Control
var plate_root: Control
var plate: ColorRect
var bezel: ColorRect                     # runs the width of the screen (set_screen)
var bubbles: Array[ColorRect] = []
var plate_words: Control                 # the level and the name, carved
var _shaft_w := 200.0
var _plate_w := 292.0
var _crack := 0.0                        # how broken the orb's glass is (eases with the health)

# the liquid: its level springs to your health; the tilt and wave come from how fast it moved
var _level := 1.0
var _vel := 0.0
var _tilt := 0.0
var _tilt_v := 0.0
var _wave := 0.0
var _en := 1.0
var _pw := 1.0
var _bar := 0.0
var _lit := []                           # each bubble's glow (eases in when it fills)
var _last_full := -1
var _last_level := -1
var _flash := 0.0                        # a new level: the bubbles flash and drain


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in 10:
		_lit.append(0.0)


func _ready() -> void:
	add_to_group("hud_orb_stand")                         # (your own combat text can come off the orb: float_text.gd)
	build()


func orb_radius() -> float:
	return ORB_R


func _exit_tree() -> void:
	if plate_root and is_instance_valid(plate_root) and plate_root.get_parent() != self:
		plate_root.queue_free()


## (Built again when the realm or a style changes.)
func build() -> void:
	for c in get_children():
		c.queue_free()
	if plate_root and is_instance_valid(plate_root):
		plate_root.queue_free()
	bubbles.clear()
	realm = String(PlayerData.realm_key()) if REALMS.has(String(PlayerData.realm_key())) else "hib"
	var Skin = load("res://game/ui/ui_skin.gd")
	style = String(Skin.style_of("orb"))
	plate_style = String(Skin.style_of("nameplate_own"))
	var R: Dictionary = REALMS[realm]
	var st := ["parchment", "stone", "simple"].find(style)
	var pst := ["parchment", "stone", "simple"].find(plate_style)
	var oc := orb_centre()
	var es := float(R.size)
	# the emblem, its setting for the orb cut in its own shape (so its gold rim runs on round the orb)
	emblem = TextureRect.new()
	emblem.texture = _texture(String(R.file))
	emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	emblem.stretch_mode = TextureRect.STRETCH_SCALE
	emblem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	emblem.size = Vector2(es, es) * (1.0 + 2.0 * PAD)
	emblem.position = _emblem_at() - Vector2(es, es) * PAD
	var em := ShaderMaterial.new()
	em.shader = _shader("emblem", EMBLEM_SHADER)
	em.set_shader_parameter("base_col", R.col)
	em.set_shader_parameter("style", st)
	em.set_shader_parameter("pad", PAD)
	em.set_shader_parameter("orb_c", (oc - _emblem_at()) / es)
	em.set_shader_parameter("orb_r", ORB_R / es)
	em.set_shader_parameter("ring_t", ORB_R * RING_T / es)
	em.set_shader_parameter("ring_b", ORB_R * RING_B / es)
	emblem.material = em
	add_child(emblem)
	# the phials in the setting's top half, between its inner and outer gold, then the orb in its hole
	phials = _rect("phials", PHIAL_SHADER)
	var pr := ORB_R * 1.32
	phials.position = oc - Vector2(pr, pr)
	phials.size = Vector2(2 * pr, 2 * pr)
	(phials.material as ShaderMaterial).set_shader_parameter("r_in", (ORB_R + 2.0) / pr)
	(phials.material as ShaderMaterial).set_shader_parameter("r_out", (ORB_R * RING_T - 2.5) / pr)
	add_child(phials)
	orb = _rect("orb", ORB_SHADER)
	orb.position = oc - Vector2(ORB_R, ORB_R)
	orb.size = Vector2(2 * ORB_R, 2 * ORB_R)
	add_child(orb)
	setting = _rect("setting", SETTING_SHADER)
	setting.position = orb.position
	setting.size = orb.size
	add_child(setting)
	words = Control.new()
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.size = Vector2(S, S)
	words.draw.connect(_words.bind(words))           # (its own canvas: an old one, going, draws nothing)
	add_child(words)
	size = Vector2(S, S * 0.93)
	set_meta("ui_id", "orb")
	# the name plate, a piece of its own
	plate_root = Control.new()
	plate_root.name = "NamePlate"
	plate_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate_root.set_meta("ui_id", "nameplate_own")
	bezel = _rect("bezel", PLATE_SHADER)
	bezel.material = (bezel.material as ShaderMaterial).duplicate()
	(bezel.material as ShaderMaterial).set_shader_parameter("style", pst)
	(bezel.material as ShaderMaterial).set_shader_parameter("band", 1)
	plate_root.add_child(bezel)
	plate = _rect("plate", PLATE_SHADER)
	(plate.material as ShaderMaterial).set_shader_parameter("style", pst)
	(plate.material as ShaderMaterial).set_shader_parameter("col", EXP)
	plate_root.add_child(plate)
	for i in 10:
		var q := _rect("bubble", BUBBLE_SHADER)
		q.material = (q.material as ShaderMaterial).duplicate()
		q.size = Vector2(BUB_R, BUB_R) * 3.4
		(q.material as ShaderMaterial).set_shader_parameter("col", EXP)
		plate_root.add_child(q)
		bubbles.append(q)
	plate_words = Control.new()
	plate_words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate_words.draw.connect(_plate_words.bind(plate_words))
	plate_root.add_child(plate_words)
	if plate_host and is_instance_valid(plate_host):
		plate_host.add_child(plate_root)
	else:
		add_child(plate_root)                              # (no HUD: under the emblem's foot)
	_lay()


func _rect(key: String, code: String) -> ColorRect:
	var r := ColorRect.new()
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = _shader(key, code)
	r.material = m
	return r


static var _shaders := {}


static func _shader(key: String, code: String) -> Shader:
	if not _shaders.has(key):
		var s := Shader.new()
		s.code = code
		_shaders[key] = s
	return _shaders[key]


static var _tex := {}


static func _texture(file: String) -> Texture2D:
	if not _tex.has(file):
		var img := Image.load_from_file(ProjectSettings.globalize_path(ART + file))
		_tex[file] = ImageTexture.create_from_image(img) if img else null
	return _tex[file]


## The emblem's square's top-left in the stand: centred, its foot on the stand's bottom (where the plate's top is).
func _emblem_at() -> Vector2:
	var es := float(REALMS[realm].size)
	return Vector2((S - es) * 0.5, S * 0.93 - FOOT * es + 2.0)


## The orb's centre in the stand.
func orb_centre() -> Vector2:
	var R: Dictionary = REALMS[realm]
	return _emblem_at() + Vector2(float(R.orb[0]), float(R.orb[1])) * float(R.size)


## The orb's piece: the emblem's square (a little less tall: its foot stands on the plate).
func stand_size() -> Vector2:
	return Vector2(S, S * 0.93)


## The name plate's size.
func plate_size() -> Vector2:
	return Vector2(_plate_w, PLATE_H)


## Where the hotbars' bottoms go, down the stand: level with the plate's top when the stand sits on it.
func bar_line() -> float:
	return S * 0.93


## The bezel along the bottom of the screen: the screen's width and the plate's left edge, in the plate's units.
var _screen := Vector2.ZERO                  # (the last set_screen: width, left)


func set_screen(width: float, left: float) -> void:
	_screen = Vector2(width, left)
	if bezel == null:
		return
	bezel.position = Vector2(-left, BASE_Y)
	bezel.size = Vector2(width, BEZEL_H + 2.0)
	(bezel.material as ShaderMaterial).set_shader_parameter("px_size", bezel.size)


func _lay() -> void:
	var f := UiArt.font(true)
	var tw := f.get_string_size(_who(), HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	# (owner 2026-12-06: "there needs to be a minimum width of the nameplate/xp bar marble so that the look of the
	# bars/bubbles maintain integrity" - wide enough for ten bubbles well spaced and a long channel; a long name widens it)
	_shaft_w = maxf(MIN_SHAFT, tw + 52.0)
	_plate_w = _shaft_w + 2.0 * FLARE
	plate_root.size = plate_size()
	if plate_root.get_parent() == self:
		plate_root.position = Vector2((S - _plate_w) * 0.5, S * 0.93)
	plate.position = Vector2.ZERO
	plate.size = plate_size()
	var pm := plate.material as ShaderMaterial
	pm.set_shader_parameter("px_size", plate.size)
	pm.set_shader_parameter("shaft_w", _shaft_w)
	# the bubbles: five either side of the level's gap, evenly out to the channel's ends, each down the arch's curve
	var cx := _plate_w * 0.5
	var reach := _shaft_w * 0.5 - 14.0
	var step := (reach - GAP) / 5.0
	pm.set_shader_parameter("bub_step", step)
	for i in 10:
		var k := i if i < 5 else i - 5
		var x := cx - reach + step * (k + 0.5) if i < 5 else cx + GAP + step * (k + 0.5)
		bubbles[i].position = Vector2(x, _arch(x - cx) + BUB_D) - bubbles[i].size * 0.5
	plate_words.size = plate_size()
	if _screen.x > 0.0:
		set_screen(_screen.x, _screen.y)
	else:
		set_screen(_plate_w, 0.0)
		_screen = Vector2.ZERO


## The plate's top edge's height at dx from its middle (over the name's width: the arch).
func _arch(dx: float) -> float:
	var t := clampf(absf(dx) / (_shaft_w * 0.5), 0.0, 1.0)
	return TOP0 + ARCH * t * t


func _who() -> String:
	var n := PlayerData.display_name()
	var c := PlayerData.class_title()
	return n if c == "" else "%s, the %s" % [n, c]


func _process(delta: float) -> void:
	if orb == null or not is_instance_valid(orb):
		return
	if String(PlayerData.realm_key()) != realm and REALMS.has(String(PlayerData.realm_key())) and not has_meta("fixed"):
		build()
		return
	var dt := minf(delta, 0.05)
	# the health: a spring with a little overshoot; its speed tips the surface and stirs a wave
	var hp := clampf(PlayerData.health, 0.0, 1.0)
	var acc := (hp - _level) * 38.0 - _vel * 9.0
	_vel += acc * dt
	_level += _vel * dt
	if not UiArt.anim("orb_slosh"):                        # (Options > Interface > ANIMATIONS: it just stands level)
		_level = hp
		_vel = 0.0
	_tilt_v += (-_vel * 0.9 - _tilt) * 60.0 * dt - _tilt_v * 7.0 * dt
	_tilt += _tilt_v * dt
	_wave = move_toward(_wave, 0.0, dt * 0.25) + absf(_vel) * dt * 0.9
	_wave = minf(_wave, 0.09)
	var om := orb.material as ShaderMaterial
	om.set_shader_parameter("level", clampf(_level, 0.0, 1.0))
	om.set_shader_parameter("tilt", clampf(_tilt, -0.5, 0.5))
	om.set_shader_parameter("amp", _wave + 0.012)
	om.set_shader_parameter("low", 1.0 if hp < 0.25 else 0.0)
	# the glass cracks as the health goes (owner 2026-12-06: "have the orb crack as you get lower on health, getting more
	# and more destroyed looking, and repairing of course as your health comes back") - from three quarters down
	var want_crack := clampf((0.75 - hp) / 0.7, 0.0, 1.0) if UiArt.anim("orb_cracks") else 0.0
	_crack = move_toward(_crack, want_crack, dt * (1.5 if want_crack > _crack else 0.35))
	om.set_shader_parameter("crack", _crack)
	# the phials ease
	_en = lerpf(_en, clampf(PlayerData.endurance, 0.0, 1.0), minf(1.0, dt * 6.0))
	_pw = lerpf(_pw, clampf(PlayerData.power, 0.0, 1.0) if PlayerData.max_power > 0 else 0.0, minf(1.0, dt * 6.0))
	var phm := phials.material as ShaderMaterial
	phm.set_shader_parameter("en", _en)
	phm.set_shader_parameter("pw", _pw)
	phm.set_shader_parameter("has_power", 1.0 if PlayerData.max_power > 0 else 0.0)
	# the experience: whole bubbles lit, the channel the part of the next one
	var xp := clampf(PlayerData.exp_frac, 0.0, 0.99999) * 10.0
	var full := int(floor(xp))
	if PlayerData.level != _last_level:
		if _last_level > 0 and PlayerData.level > _last_level:
			_flash = 1.0 if UiArt.anim("xp_glow") else 0.0    # a new level: all ten flash, then drain
		_last_level = PlayerData.level
		_lay()
	_bar = lerpf(_bar, xp - full, minf(1.0, dt * 5.0)) if full == _last_full or _last_full < 0 else 0.0
	_last_full = full
	_flash = move_toward(_flash, 0.0, dt * 0.8)
	for i in bubbles.size():
		var want := 1.0 if i < full else 0.0
		_lit[i] = move_toward(float(_lit[i]), want, dt * 1.6)
		var bm := bubbles[i].material as ShaderMaterial
		var fill := maxf(float(_lit[i]), _flash)
		bm.set_shader_parameter("fill", fill)
		var glow := clampf(fill * 0.8 + _flash * 0.8 + (0.35 if i == full else 0.0) * _bar, 0.0, 1.4)
		bm.set_shader_parameter("glow", glow if UiArt.anim("xp_glow") else 0.0)
	var pm := plate.material as ShaderMaterial
	pm.set_shader_parameter("fill", _bar)
	var Op = load("res://game/ui/ui_opacity.gd")
	var fade: float = Op.value("nameplate_own")
	pm.set_shader_parameter("fade", fade)
	(bezel.material as ShaderMaterial).set_shader_parameter("fade", fade)
	(emblem.material as ShaderMaterial).set_shader_parameter("fade", Op.value("orb"))
	if Engine.get_process_frames() % 6 == 0:
		words.queue_redraw()
		plate_words.queue_redraw()


func _words(ci: Control = null) -> void:
	if ci != null and ci != words:
		return
	var f := UiArt.font(true)
	var thin := UiArt.font(false)
	var oc := orb_centre()
	var cfg_on := _numbers()
	# the health, on the orb (Options > Interface: HEALTH NUMBER ON THE ORB)
	var hp := clampf(PlayerData.health, 0.0, 1.0)
	if bool(cfg_on[0]):
		var hp_txt := "%d" % PlayerData.hp if PlayerData.max_hp > 1 else "%d%%" % roundi(hp * 100)
		_text(words, f, hp_txt, oc + Vector2(0, 5), 17, Color(1.0, 0.95, 0.9), true)
		_text(words, thin, "%d%%" % roundi(hp * 100), oc + Vector2(0, 19), 9, Color(1.0, 0.9, 0.85, 0.85), true)
	# the endurance and power, in the middle of their phials, white and outlined as the health is (owner 2026-12-06:
	# "have them placed in the health and endurance curved bars themselves, in the middle of them with a white color and
	# border like the health" - Options > Interface: ENDURANCE AND POWER NUMBERS)
	# (then, owner 2026-12-06: "curved on the bars themselves ... as if they're being written on the inner (bottom)
	# curved line"): each letter stood on the tube's inner edge, turned to follow it, read left to right over the top
	if bool(cfg_on[1]):
		var base_r := ORB_R + 3.5                        # (the tube's inner edge, ORB_R + 2, and a hair in)
		_arc_text(words, f, "%d" % PlayerData.end_pts, oc, base_r, deg_to_rad(-135.0), 9)
		if PlayerData.max_power > 0:
			_arc_text(words, f, "%d" % PlayerData.power_pts, oc, base_r, deg_to_rad(-45.0), 9)


## Text along a circle round `c`: its letters' feet on radius r, centred on angle `mid` (y down: -90 degrees the top),
## reading clockwise, white with a dark outline as the health is.
func _arc_text(ci: CanvasItem, f: Font, t: String, c: Vector2, r: float, mid: float, fs: int) -> void:
	var ws: Array = []
	var total := 0.0
	for ch in t:
		var w := f.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		ws.append(w)
		total += w
	var at := -total * 0.5
	for i in t.length():
		var w: float = ws[i]
		var a := mid + (at + w * 0.5) / r
		var p := c + Vector2(cos(a), sin(a)) * r
		ci.draw_set_transform(p, a + PI * 0.5)
		ci.draw_string_outline(f, Vector2(-w * 0.5, 0), t[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0.05, 0.02, 0.0, 0.9))
		ci.draw_string(f, Vector2(-w * 0.5, 0), t[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1))
		at += w
	ci.draw_set_transform(Vector2.ZERO)


static var _num_at := -10.0
static var _num := [true, true]


## [health number on, endurance and power numbers on] (settings.cfg [interface] orb_hp_number / orb_phial_numbers).
static func _numbers() -> Array:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _num_at > 1.0:
		_num_at = now
		var cfg := UiArt.load_settings()
		_num = [bool(cfg.get_value("interface", "orb_hp_number", true)), bool(cfg.get_value("interface", "orb_phial_numbers", true))]
	return _num


func _plate_words(ci: Control = null) -> void:
	if ci != null and ci != plate_words:
		return
	var f := UiArt.font(true)
	var cx := _plate_w * 0.5
	# the level, carved into the boss in the channel's middle and gilded; the name carved under
	_gilt(f, str(PlayerData.level), Vector2(cx, TOP0 + BUB_D + 7.0), 18)
	_carve(f, _who(), Vector2(cx, NAME_Y), 15)


## Letters cut into the marble: lit along their lower edges, shadowed in; on the black marble (Simple) gold-filled.
func _carve(f: Font, t: String, at: Vector2, fs: int) -> void:
	var w := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var p := (at - Vector2(w * 0.5, 0)).round()
	var light := Color(1, 1, 1, 0.55)
	var cut := Color(0.2, 0.18, 0.17, 0.92)
	var top := Color(0, 0, 0, 0.35)
	if plate_style == "stone":
		light = Color(1, 1, 1, 0.35)
		cut = Color(0.12, 0.11, 0.11, 0.95)
	elif plate_style == "simple":
		light = Color(1, 1, 1, 0.12)
		cut = Color(0.86, 0.7, 0.4)
		top = Color(0, 0, 0, 0.7)
	plate_words.draw_string(f, p + Vector2(0, 1), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, light)
	plate_words.draw_string(f, p + Vector2(0, -1), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, top)
	plate_words.draw_string(f, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, cut)


## A number cut in and gilded: the cut's shadow up and left, the gold in it, a bright edge along its lower right.
func _gilt(f: Font, t: String, at: Vector2, fs: int) -> void:
	var w := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var p := (at - Vector2(w * 0.5, 0)).round()
	# (cut into the marble itself - no plate of its own: its lit lower lip, the shadow along its upper edge, the gold
	# laid in it)
	plate_words.draw_string(f, p + Vector2(0, 1), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 1.0, 1.0, 0.5))
	plate_words.draw_string(f, p + Vector2(0, -1), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.15, 0.1, 0.04, 0.7))
	plate_words.draw_string(f, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.74, 0.55, 0.22))
	plate_words.draw_string(f, p + Vector2(0, 0.5), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.95, 0.78, 0.42, 0.45))


func _text(ci: CanvasItem, f: Font, t: String, at: Vector2, fs: int, col: Color, outline: bool, ow := 3) -> void:
	var w := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var p := at - Vector2(w * 0.5, 0)
	if outline:
		ci.draw_string_outline(f, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ow, Color(0.05, 0.02, 0.0, 0.9))
	ci.draw_string(f, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


const NOISE := """
float h21(vec2 p) {
	uvec2 q = uvec2(ivec2(floor(p)) + ivec2(8192));
	uint h = (q.x * 1597334677u) ^ (q.y * 3812015801u);
	h = (h ^ (h >> 15u)) * 2246822519u;
	h ^= h >> 13u;
	return float(h) * (1.0 / 4294967295.0);
}
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { float v = 0.0; float a = 0.5; for (int k = 0; k < 5; k++) { v += a * vn(p); p *= 2.03; a *= 0.5; } return v; }
"""

## The emblem: its distance field (0.5 = the edge, 64 texels across the range) lit as a bevelled piece - enamel in the
## realm's colour in a gold rim (parchment), carved stone with a gold inlay (stone), or flat coloured glass (simple) -
## with a soft shadow under it.
const EMBLEM_SHADER := "shader_type canvas_item;\nuniform vec3 base_col : source_color = vec3(0.6, 0.1, 0.1);\nuniform int style = 0;\nuniform float flash = 0.0;\nuniform float fade = 1.0;\nuniform vec2 orb_c = vec2(0.5, 0.33);\nuniform float orb_r = 0.196;\nuniform float ring_t = 0.25;\nuniform float ring_b = 0.21;\nuniform float pad = 0.0;\n" + NOISE + """
// the emblem's own shape joined with the orb's setting - a ring round the orb, wide over the top where the phials lie,
// a lip round the bottom - and the orb's hole cut out of it: one shape, so its gold rim runs on round the setting and
// round the hole (owner 2026-12-06: "it doesn't look like the tree's gold border merges with the gold ring around the
// orb. If it did that, it would feel more set in the tree"). Distances in the texture's texels (512 across).
float sd(sampler2D t, vec2 uv) {
	float d = (texture(t, uv).r - 0.5) * 64.0;
	vec2 p = uv * 512.0;
	vec2 c = orb_c * 512.0;
	float rr = length(p - c);
	float top = smoothstep(0.1, -0.1, (p.y - c.y) / (orb_r * 512.0));
	float d_out = mix(ring_b, ring_t, top) * 512.0 - rr;
	float d_hole = rr - orb_r * 512.0;
	d = max(d, min(d_out, d_hole));
	return min(d, d_hole);
}
void fragment() {
	vec2 uv = UV * (1.0 + 2.0 * pad) - pad;          // (the rect reaches past the square: PAD)
	float d = sd(TEXTURE, uv);
	vec2 e = vec2(1.0 / 512.0, 0.0);
	float dx = sd(TEXTURE, uv + e.xy) - sd(TEXTURE, uv - e.xy);
	float dy = sd(TEXTURE, uv + e.yx) - sd(TEXTURE, uv - e.yx);
	float cov = smoothstep(-1.2, 1.2, d);
	float shd = sd(TEXTURE, uv - vec2(0.008, 0.012));
	float shadow = smoothstep(-10.0, 3.0, shd) * 0.55;
	vec3 L = normalize(vec3(-0.45, -0.65, 0.62));
	float bev = 1.0 - clamp(d / 10.0, 0.0, 1.0);
	vec3 n = normalize(vec3(-dx * bev * 1.6, -dy * bev * 1.6, 1.0));
	float lam = clamp(dot(n, L), 0.0, 1.0);
	vec3 h = normalize(L + vec3(0.0, 0.0, 1.0));
	float spec = pow(clamp(dot(n, h), 0.0, 1.0), 28.0);
	vec2 p = uv * 512.0;
	float g = fbm(p * 0.035) * 0.6 + fbm(p * 0.2) * 0.4;
	vec3 gold = vec3(0.86, 0.66, 0.30);
	vec3 c;
	float a = 1.0;
	if (style == 1) {                     // carved stone, the realm's colour faint in its face, a thin gold inlay
		vec3 stone = vec3(0.40, 0.39, 0.38) * (0.75 + 0.45 * g) + h21(floor(p)) * 0.04;
		stone = mix(stone, base_col * 0.9 + 0.12, 0.28);
		c = stone * (0.45 + 0.85 * lam);
		float inlay = smoothstep(1.0, 0.3, abs(d - 5.0));
		c = mix(c, gold * (0.6 + 0.7 * lam), inlay * 0.9);
		c += spec * 0.08;
	} else if (style == 2) {              // flat glass in the realm's colour, a pale edge
		c = base_col * (0.75 + 0.35 * lam) + 0.05;
		a = 0.78;
		float edge = smoothstep(2.2, 0.0, d);
		c = mix(c, vec3(0.92, 0.95, 1.0), edge * 0.7);
		a = mix(a, 0.95, edge);
		c += spec * 0.25;
	} else {                              // enamel in a gold rim, an engraved line inside it
		vec3 enamel = base_col * (0.78 + 0.35 * g);
		c = enamel * (0.35 + 0.95 * lam) + spec * 0.35;
		float rim = 1.0 - smoothstep(3.2, 4.6, d);
		vec3 metal = gold * (0.45 + 0.9 * lam) + spec * 0.9 + (fbm(p * 0.6) - 0.5) * 0.08;
		c = mix(c, metal, rim);
		float line = smoothstep(0.8, 0.2, abs(d - 9.0)) * step(12.0, 64.0);
		c = mix(c, gold * (0.55 + 0.6 * lam), line * 0.75);
	}
	c = mix(c, vec3(1.0, 0.95, 0.8), flash * 0.4);
	vec4 body = vec4(c, a * cov * fade);
	vec4 sh = vec4(0.0, 0.0, 0.0, shadow * (1.0 - cov) * fade);
	COLOR = body + sh * (1.0 - body.a);
	COLOR.rgb = (body.rgb * body.a + sh.rgb * sh.a * (1.0 - body.a)) / max(COLOR.a, 0.001);
}
"""

## The health orb: a glass ball with liquid in it. level 0..1, tilt (the surface's slope as it sloshes), amp (its wave).
const ORB_SHADER := "shader_type canvas_item;\nuniform float level = 1.0;\nuniform float tilt = 0.0;\nuniform float amp = 0.01;\nuniform float low = 0.0;\nuniform vec3 col : source_color = vec3(0.80, 0.08, 0.07);\nuniform vec3 deep : source_color = vec3(0.30, 0.01, 0.02);\nuniform float crack = 0.0;\n" + NOISE + """
vec2 h22(vec2 p) { return vec2(h21(p), h21(p + 17.3)); }
// cracks in the glass: the cells' edges (Voronoi) where a cell's turn has come, a spray of them from the impact
// low on the right, more as the damage grows; out: x = the line, y = a shard gone dark
vec2 cracks(vec2 p, float amount) {
	if (amount <= 0.0) { return vec2(0.0); }
	vec2 q = p * 3.2 + vec2(3.7, 1.3);
	vec2 g = floor(q); vec2 f = fract(q);
	float d1 = 9.0; float d2 = 9.0; vec2 id1 = vec2(0.0);
	for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
		vec2 o = vec2(float(x), float(y));
		vec2 c = o + h22(g + o) * 0.85;
		float d = length(c - f);
		if (d < d1) { d2 = d1; d1 = d; id1 = g + o; } else if (d < d2) { d2 = d; }
	}
	float near = length(p - vec2(0.35, 0.45));
	float turn = h21(id1) * 0.7 + near * 0.35;          // cells near the impact break first
	float on = smoothstep(turn - 0.12, turn, amount * 1.15);   // (a cell breaks once the damage passes its turn)
	float line = smoothstep(0.07, 0.0, d2 - d1) * on;
	float shard = step(0.82, h21(id1 + 4.1)) * smoothstep(0.55, 0.95, amount) * on;
	return vec2(line, shard);
}
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float aa = fwidth(r) * 1.5;
	float inside = 1.0 - smoothstep(1.0 - aa, 1.0, r);
	if (inside <= 0.0) { COLOR = vec4(0.0); }
	else {
		float t = TIME;
		float surf = 1.0 - 2.0 * level + tilt * p.x + amp * sin(p.x * 5.5 + t * 3.1) + amp * 0.5 * sin(p.x * 11.0 - t * 4.7);
		float liquid = smoothstep(surf - 0.015, surf + 0.015, p.y);
		// the liquid: darker deep down, a slow swirl, light from inside
		float sw = fbm(p * 2.6 + vec2(t * 0.15, -t * 0.22)) ;
		float pulse = low * (0.5 + 0.5 * sin(t * 6.0));
		vec3 lc = mix(col * 1.15, deep, clamp((p.y - surf) * 0.55 + r * 0.35, 0.0, 1.0));
		lc *= 0.82 + 0.4 * sw;
		lc += col * 0.35 * (1.0 - r) + pulse * col * 0.25;
		// the surface: a bright meniscus and the light on it
		float men = smoothstep(0.05, 0.0, abs(p.y - surf)) * liquid;
		lc = mix(lc, col * 1.6 + 0.15, men * 0.6);
		// the empty glass above it
		vec3 gc = vec3(0.07, 0.03, 0.035) + vec3(0.06, 0.05, 0.06) * (1.0 - r);
		vec3 c = mix(gc, lc, liquid);
		// the glass: dark at the edge, a highlight top left, a soft one bottom right
		c *= 1.0 - smoothstep(0.75, 1.0, r) * 0.45;
		float hl = smoothstep(0.42, 0.0, length((p - vec2(-0.33, -0.42)) * vec2(1.0, 1.6)));
		c += vec3(1.0) * hl * 0.35;
		float hl2 = smoothstep(0.25, 0.0, length((p - vec2(0.42, 0.52)) * vec2(1.6, 1.0)));
		c += vec3(1.0, 0.8, 0.8) * hl2 * 0.08;
		// the cracks: dark lines with a bright edge, some shards gone dark and clouded
		vec2 ck = cracks(p, crack);
		c = mix(c, c * 0.35 + vec3(0.02), ck.y * 0.75);
		c = mix(c, vec3(0.03, 0.01, 0.01), ck.x * 0.85);
		vec2 ck2 = cracks(p + vec2(0.012, 0.012), crack);
		c += vec3(1.0, 0.92, 0.9) * max(ck2.x - ck.x, 0.0) * 0.55;
		// the gold bezel
		float bez = smoothstep(0.9, 0.94, r);
		float bl = clamp(dot(normalize(p + 1e-4), normalize(vec2(-0.6, -0.8))), -1.0, 1.0);
		vec3 gold = vec3(0.86, 0.66, 0.30) * (0.55 + 0.45 * bl) + smoothstep(0.96, 0.975, r) * 0.15;
		c = mix(c, gold, bez);
		COLOR = vec4(c, inside);
	}
}
"""

## The endurance (up the left) and power (up the right) phials: curved glass tubes over the orb's top, each holding
## its liquid from its low end; r_in / r_out the tube's radii (of the rect's half size).
const PHIAL_SHADER := "shader_type canvas_item;\nuniform float en = 1.0;\nuniform float pw = 1.0;\nuniform float has_power = 1.0;\nuniform float r_in = 0.8;\nuniform float r_out = 0.95;\nuniform vec3 ecol : source_color = vec3(0.30, 0.86, 0.28);\nuniform vec3 pcol : source_color = vec3(0.98, 0.80, 0.22);\n" + NOISE + """
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.y, p.x);             // -PI .. PI; the top is -PI/2 (y down)
	float w = r_out - r_in;
	float u = (r - r_in) / w;             // across the tube, 0 .. 1
	float gap = 0.07;
	float span = 1.5707963 - gap;
	float side = a < -1.5707963 ? 0.0 : 1.0;   // the left (endurance) or the right (power), over the top half only
	float along = side < 0.5 ? (a + 3.1415927) / span : (-a) / span;   // 0 at the low end, 1 at the top
	float inband = step(0.0, u) * step(u, 1.0) * step(along, 1.0) * step(p.y, 0.0);
	// rounded ends
	float endc = smoothstep(1.0, 0.975, along) * smoothstep(0.0, 0.03, along);
	float edgeaa = smoothstep(0.0, 0.08, u) * smoothstep(1.0, 0.92, u);
	float m = inband * endc * edgeaa;
	if (m <= 0.0) { COLOR = vec4(0.0); }
	else {
		float fill = side < 0.5 ? en : pw;
		vec3 lcol = side < 0.5 ? ecol : pcol;
		if (side > 0.5 && has_power < 0.5) { fill = 0.0; }
		float cyl = sin(u * 3.1415927);
		// a liquid: its front lapping across the tube, currents moving in it, small bubbles rising to the front
		float front = fill + 0.018 * sin(u * 7.0 + TIME * 4.0 + side * 2.0) * step(0.01, fill) * step(fill, 0.99);
		float filled = smoothstep(front + 0.012, front - 0.012, along);
		float flow = fbm(vec2(along * 9.0 - TIME * 0.9, u * 3.0 + TIME * 0.3));
		vec3 liq = lcol * (0.45 + 0.75 * cyl) * (0.8 + 0.4 * flow);
		liq += lcol * smoothstep(0.035, 0.0, abs(along - front)) * 0.8 * step(0.002, fill);
		vec2 bq = vec2(along * 26.0 - TIME * 1.6, u * 3.0);
		vec2 bc = fract(bq) - 0.5;
		float bub = smoothstep(0.16, 0.08, length(bc * vec2(1.0, 0.9))) * step(0.7, h21(floor(bq) + side * 9.0));
		liq += vec3(1.0) * bub * 0.35 * (1.0 - smoothstep(0.0, 0.03, along - front + 0.03));
		vec3 glass = vec3(0.06, 0.06, 0.07) * (0.6 + 0.6 * cyl);
		vec3 c = mix(glass, liq, filled);
		c += vec3(1.0) * smoothstep(0.12, 0.0, abs(u - 0.28)) * 0.35;     // the light along the glass
		c *= 1.0 - smoothstep(0.75, 1.0, u) * 0.35;     // (the setting's rim lies along its outer side)
		COLOR = vec4(c, m * mix(0.85, 1.0, filled));
	}
}
"""

## The setting's shadow down into the glass round its edge (the gold round it is the emblem's own: EMBLEM_SHADER).
const SETTING_SHADER := "shader_type canvas_item;\n" + """
void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float a = smoothstep(0.72, 1.0, r) * step(r, 1.0) * 0.5;
	COLOR = vec4(0.0, 0.0, 0.0, a);
}
"""

## An experience bubble: a glass sphere (its radius 1/1.7 of the rect's half size - the rest is its glow) that fills
## with glowing blue from the bottom.
const BUBBLE_SHADER := "shader_type canvas_item;\nuniform float fill = 0.0;\nuniform float glow = 0.0;\nuniform vec3 col : source_color = vec3(0.28, 0.62, 1.0);\n" + NOISE + """
void fragment() {
	vec2 p = (UV * 2.0 - 1.0) * 1.7;
	float r = length(p);
	float aa = fwidth(r) * 1.5;
	float inside = 1.0 - smoothstep(1.0 - aa, 1.0, r);
	vec4 halo = vec4(col * 1.2, glow * 0.55 * exp(-(r - 1.0) * 3.0) * step(1.0, r));
	if (inside <= 0.0) { COLOR = halo; }
	else {
		float surf = 1.0 - 2.0 * fill + 0.06 * sin(p.x * 6.0 + TIME * 3.0) * step(0.02, fill) * step(fill, 0.98);
		float liquid = smoothstep(surf - 0.06, surf + 0.06, p.y);
		float sw = fbm(p * 2.0 + vec2(TIME * 0.4, -TIME * 0.7));
		vec3 energy = col * (0.8 + 0.7 * sw) + vec3(0.6, 0.85, 1.0) * (1.0 - r) * 0.6;
		vec3 empty = vec3(0.07, 0.10, 0.16) + vec3(0.06, 0.09, 0.14) * (1.0 - r);   // clear dark glass
		vec3 c = mix(empty, energy, liquid);
		c *= 1.0 - smoothstep(0.7, 1.0, r) * 0.35;
		c += smoothstep(0.75, 1.0, r) * vec3(0.5, 0.7, 1.0) * 0.35;        // the glass's edge, catching light
		c += vec3(1.0) * smoothstep(0.38, 0.0, length((p - vec2(-0.35, -0.42)) * vec2(1.0, 1.5))) * 0.55;
		float ring = smoothstep(0.86, 0.93, r);
		c = mix(c, vec3(0.86, 0.66, 0.30) * 0.85, ring * 0.8);
		COLOR = vec4(c, inside);
	}
}
"""

## The experience pooled on the pillar: a channel cut along its capital, the blue energy lying in it up to fill - its
## surface lapping, a bright meniscus, light flowing through it - and a glow on the marble round it.
const TUBE_SHADER := "shader_type canvas_item;\nuniform float fill = 0.0;\nuniform vec2 px_size = vec2(200.0, 18.0);\nuniform vec3 col : source_color = vec3(0.28, 0.62, 1.0);\n" + NOISE + """
void fragment() {
	vec2 p = UV * px_size;
	vec2 ch = px_size - vec2(8.0);                 // the channel, inside a 4 px margin
	vec2 q = p - vec2(4.0);
	float rad = ch.y * 0.5;
	vec2 k = vec2(max(abs(q.x - ch.x * 0.5) - (ch.x * 0.5 - rad), 0.0), q.y - rad);
	float d = length(k) - rad;                     // < 0 in the channel
	float u = clamp(q.x / ch.x, 0.0, 1.0);
	float v = clamp(q.y / ch.y, 0.0, 1.0);
	float wet = step(0.001, fill) * smoothstep(fill + 0.006, fill - 0.006, u);
	// the glow on the marble round the pool
	float halo = wet * smoothstep(4.0, 0.0, d) * step(0.0, d) * (0.6 + 0.4 * sin(TIME * 2.0));
	if (d > 0.0) { COLOR = vec4(col * 1.2, halo * 0.45); }
	else {
		float inside = smoothstep(0.0, -0.8, d);
		// the cut: dark, its upper wall in shadow, its lower lip catching the light
		vec3 cut = vec3(0.09, 0.1, 0.12) * (0.6 + 0.8 * v);
		cut += vec3(1.0) * smoothstep(-1.6, -0.2, d) * step(0.6, v) * 0.35;
		// the energy: lying in the lower part, its surface lapping
		float surf = 0.22 + 0.06 * sin(p.x * 0.16 - TIME * 2.2) + 0.04 * sin(p.x * 0.37 + TIME * 1.4);
		float below = smoothstep(surf - 0.04, surf + 0.04, v);
		float flow = fbm(vec2(p.x * 0.07 - TIME * 1.3, v * 2.5 + TIME * 0.2));
		vec3 energy = col * (0.55 + 0.9 * flow) * (0.75 + 0.5 * (1.0 - v));
		energy += vec3(0.75, 0.92, 1.0) * smoothstep(0.07, 0.0, abs(v - surf)) * 0.9;          // the meniscus
		float front = smoothstep(0.02, 0.0, abs(u - fill)) * step(0.003, fill);
		energy += vec3(0.8, 0.95, 1.0) * front * 0.8;
		vec3 c = mix(cut, energy, wet * below);
		COLOR = vec4(c, inside);
	}
}
"""

## The name plate (band = 0) or the bezel along the bottom of the screen (band = 1), in marble of the plate's style -
## warm white (parchment), grey-veined (Classic Stone) or black (Simple). Its top a shallow arch as wide as the name
## (shaft_w); along the arch, a row of ten sockets for the experience bubbles (five either side of the middle, bub_step
## apart) and under them the experience channel, the blue energy lying in it up to fill; past the name its ends sweep
## down to the bezel in a logarithmic curve, steep from the top and flattening into the base.
const PLATE_SHADER := "shader_type canvas_item;\nuniform vec2 px_size = vec2(300.0, 72.0);\nuniform int style = 0;\nuniform int band = 0;\nuniform float fade = 1.0;\nuniform float shaft_w = 260.0;\nuniform float fill = 0.0;\nuniform float bub_step = 20.0;\nuniform vec3 col : source_color = vec3(0.28, 0.62, 1.0);\n" + NOISE + """
const float FL = 46.0; const float BASE = 66.0; const float ARCH = 6.0; const float TOP0 = 2.0;
const float BUB_D = 12.0; const float BUB_R = 6.5; const float CH_D = 29.0; const float CH_H = 6.0; const float GAP = 20.0;
vec3 marble(vec2 p, int st) {
	vec3 base = vec3(0.92, 0.89, 0.83);
	vec3 vein = vec3(0.55, 0.5, 0.45);
	if (st == 1) { base = vec3(0.6, 0.6, 0.6); vein = vec3(0.28, 0.28, 0.3); }
	if (st == 2) { base = vec3(0.1, 0.105, 0.12); vein = vec3(0.45, 0.42, 0.38); }
	float n = fbm(p * 0.03);
	float v1 = pow(1.0 - abs(sin((p.x * 0.012 + p.y * 0.03 + n * 4.0) * 3.14159)), 16.0);
	float v2 = pow(1.0 - abs(sin((p.x * 0.035 - p.y * 0.02 + fbm(p * 0.06 + 7.0) * 3.0) * 3.14159)), 34.0);
	vec3 c = base * (0.9 + 0.14 * fbm(p * 0.15));
	c = mix(c, vein, clamp(v1 * 0.55 + v2 * 0.35, 0.0, 1.0));
	return c;
}
float arch(float dx, float hw) { float t = min(dx / hw, 1.0); return TOP0 + ARCH * t * t; }
float top_at(float dx, float hw) {
	if (dx <= hw) { return arch(dx, hw); }
	float t = clamp((dx - hw) / FL, 0.0, 1.0);
	float y0 = TOP0 + ARCH;
	return y0 + (BASE - y0) * log(1.0 + 24.0 * t) / log(25.0);
}
void fragment() {
	vec2 p = UV * px_size;
	float a = (style == 2) ? 0.92 : 1.0;
	if (band == 1) {
		vec3 c = marble(p + vec2(0.0, 300.0), style);
		c *= 0.8 + 0.2 * smoothstep(px_size.y, 0.0, p.y);
		c += vec3(0.18) * smoothstep(1.6, 0.0, p.y);
		COLOR = vec4(c, a * fade);
	} else {
		float cx = px_size.x * 0.5;
		float s = p.x - cx;
		float dx = abs(s);
		float hw = shaft_w * 0.5;
		float ty = top_at(dx, hw);
		float d = ty - p.y;
		if (p.y >= BASE) { d = -9.0; }
		float slope = abs(top_at(dx + 0.5, hw) - top_at(max(dx - 0.5, 0.0), hw));
		float de = d / sqrt(1.0 + slope * slope);
		float inside = smoothstep(0.7, -0.7, de);
		if (inside <= 0.0) { COLOR = vec4(0.0); }
		else {
			vec3 c = marble(p, style);
			c += vec3(0.2) * smoothstep(2.2, 0.0, -de);
			c *= 0.78 + 0.22 * smoothstep(0.0, 7.0, -de);
			float sweep = smoothstep(hw, hw + FL, dx) * step(p.y, BASE);
			c *= 1.0 - 0.18 * sweep * (1.0 - smoothstep(BASE - 6.0, BASE, p.y));
			c *= 1.0 - 0.22 * smoothstep(BASE - 4.0, BASE, p.y) * step(p.y, BASE);
			float reach = hw - 14.0;
			float depth = p.y - arch(dx, hw);              // how far under the arch
			// the bubbles' sockets: a dark cup round each, its lower lip lit
			if (dx > GAP - 2.0 && dx < reach + 2.0) {
				float k = clamp(floor((dx - GAP) / bub_step), 0.0, 4.0);
				float bx = GAP + bub_step * (k + 0.5);
				float by = arch(bx, hw) + BUB_D;
				float bd = length(vec2(dx - bx, p.y - by)) - (BUB_R + 1.6);
				c *= 1.0 - 0.45 * smoothstep(1.2, -0.4, bd) * smoothstep(-4.0, -0.5, bd);
				c += vec3(0.22) * smoothstep(1.2, 0.0, abs(bd)) * step(by, p.y);
			}
			// the channel along the arch, one piece end to end
			float dc = length(vec2(max(dx - (reach - CH_H), 0.0), depth - CH_D)) - CH_H;
			float u = clamp((s + reach) / (2.0 * reach), 0.0, 1.0);
			float wet = step(0.001, fill) * smoothstep(fill + 0.004, fill - 0.004, u);
			c += col * 0.35 * wet * smoothstep(3.5, 0.6, dc) * step(0.6, dc);
			if (dc < 0.6) {
				float inch = smoothstep(0.6, -0.4, dc);
				float v = clamp((depth - (CH_D - CH_H)) / (2.0 * CH_H), 0.0, 1.0);
				vec3 cut = vec3(0.08, 0.085, 0.1) * (0.55 + 0.9 * v);
				if (style == 2) { cut = vec3(0.02, 0.022, 0.03) * (0.6 + 0.9 * v); }
				cut += vec3(1.0) * smoothstep(-1.4, -0.1, dc) * step(0.55, v) * 0.28;
				float surf = 0.2 + 0.07 * sin(p.x * 0.16 - TIME * 2.2) + 0.04 * sin(p.x * 0.37 + TIME * 1.4);
				float below = smoothstep(surf - 0.05, surf + 0.05, v);
				float flow = fbm(vec2(p.x * 0.07 - TIME * 1.3, v * 2.5 + TIME * 0.2));
				vec3 energy = col * (0.55 + 0.9 * flow) * (0.75 + 0.5 * (1.0 - v));
				energy += vec3(0.75, 0.92, 1.0) * smoothstep(0.08, 0.0, abs(v - surf)) * 0.9;
				energy += vec3(0.8, 0.95, 1.0) * smoothstep(0.006, 0.0, abs(u - fill)) * step(0.003, fill) * 0.8;
				c = mix(c, mix(cut, energy, wet * below), inch);
			}
			COLOR = vec4(c, inside * a * fade);
		}
	}
}
"""
