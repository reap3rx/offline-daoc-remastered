extends Control
## The style buttons on the hotbar (claude 2026-12-06; owner: "The Style/Reactionary/Positional/Chain buttons could be a
## core part of the hotbar, and hidable if you want (which casters would might want to hide)" ... "when a style becomes
## usable, the button shows the style icon that you will use. I'd like it to have a little flare or animation for when
## you use the style, like it embiggens a bit and fades or something, and glowing borders when it's usable").
## Two buttons (the modern HUD puts one row over each bar's inner end): each shows the icon of the style its kind would
## fire now (the server's lights: ActionCombat "ready|1010|icons"), breathes a coloured border while lit, and flares -
## the icon swells and fades - when it's used, by a click here or by its key. Shown while Action Combat is on and you
## know styles (UI SETTINGS: STYLE BUTTONS - as needed / always / never).

const Look := preload("res://game/ui/hotbar_look.gd")
const BTN := 38.0
const GAP := 6.0
const INFO := {
	"position": ["POSITION", "ac_position", Color(0.45, 0.85, 1.0)],
	"reactive": ["REACTIVE", "ac_reactive", Color(1.0, 0.8, 0.3)],
	"chain": ["CHAIN", "ac_chain", Color(0.8, 0.55, 1.0)],
	"anytime": ["STYLE", "", Color(1.0, 0.5, 0.3)],
	"auto": ["STYLE", "", Color(1.0, 0.5, 0.3)]}

var kinds: Array = ["position", "reactive"]
var _flare := {}                         # kind -> when it was used (ms)
var _hooked: Object = null
var _auto_was := ""
var _last_tex := {}                      # kind -> the icon it showed last (the flash after it goes dark)                      # what the STYLE button showed last (its flare when that kind goes)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	size = Vector2(BTN * 2 + GAP, BTN + 12.0)


static func mode() -> String:
	return String(UiArt.load_settings().get_value("hotbars", "style_row", "auto"))


## Up now? (as needed: Action Combat on and a style known)
static func wanted() -> bool:
	var m := mode()
	if m == "never":
		return false
	var ac = Pad.ac
	var on: bool = ac != null and is_instance_valid(ac) and bool(ac.get("on"))
	if m == "always":
		return true
	if not on:
		return false
	for e in Server.skills:
		if e is Dictionary and String(e.get("kind", "")) == "style":
			return true
	return not Server.active                       # (offline: the test runs show it)


func _process(_d: float) -> void:
	var ac = Pad.ac
	if ac != null and is_instance_valid(ac) and _hooked != ac and ac.has_signal("style_used"):
		_hooked = ac
		ac.style_used.connect(func(kind: String):
			_flare[kind] = Time.get_ticks_msec()
			if kind == _auto_was:
				_flare["auto"] = Time.get_ticks_msec())
	if ac != null and is_instance_valid(ac) and ac.has_method("auto_kind"):
		var k := String(ac.auto_kind())
		if k != "":
			_auto_was = k
	if is_visible_in_tree():
		queue_redraw()


func _rect(i: int) -> Rect2:
	return Rect2(Vector2(i * (BTN + GAP), 12.0), Vector2(BTN, BTN))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		for i in kinds.size():
			if _rect(i).has_point(event.position):
				var ac = Pad.ac
				if ac != null and is_instance_valid(ac) and ac.has_method("use_style"):
					ac.use_style(String(kinds[i]))
				accept_event()
				return


func _get_tooltip(at: Vector2) -> String:
	for i in kinds.size():
		if _rect(i).has_point(at):
			var k := String(kinds[i])
			var keys: Array = Keybinds.bindings.get(String(INFO[k][1]), []) if String(INFO[k][1]) != "" else []
			var how := ("KEY " + String(keys[0]).to_upper()) if keys.size() > 0 else ("HOLD THE ATTACK" if k == "anytime" else ("CLICK: WHICHEVER IS LIT" if k == "auto" else ""))
			return "%s STYLE: LIT WHEN A PRESS WOULD FIRE ONE - THE ICON IS THE STYLE IT WOULD USE. %s" % [String(INFO[k][0]), how]
	return ""


func _draw() -> void:
	var ac = Pad.ac
	var have: bool = ac != null and is_instance_valid(ac)
	var st := Look.style()
	var f := UiArt.font(true)
	var now := Time.get_ticks_msec()
	for i in kinds.size():
		var k := String(kinds[i])
		var r := _rect(i)
		var info: Array = INFO[k]
		var col: Color = info[2]
		var lit: bool = have and bool(ac.call("style_lit", k))
		var icon: int = int(ac.call("style_icon", k)) if have and ac.has_method("style_icon") else -1
		Look.socket(self, r, st)
		if lit and icon >= 0:
			var tex: Texture2D = ItemDb.icon(icon)
			if tex:
				draw_texture_rect(tex, r.grow(-2.0), false)
		elif lit:
			draw_rect(r.grow(-3.0), Color(col.r, col.g, col.b, 0.35))
		else:                                          # dark: the kind's letter, faint
			var letter := String(info[0]).substr(0, 1)
			var lw := f.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
			draw_string(f, r.get_center() + Vector2(-lw * 0.5, 6), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(col.r, col.g, col.b, 0.3))
		if lit:
			Look.glow(self, r, col, 1.0 if UiArt.anim("style_glow") else 0.0)
		# used: the icon it fired leaps out and fades (Look.pop), in its kind's colour
		if icon >= 0 and ItemDb.icon(icon):
			_last_tex[k] = ItemDb.icon(icon)
		Look.pop(self, r, _last_tex.get(k), float(now - int(_flare.get(k, -100000))), col, "style_glow")
		# its name over it, its key in the corner
		var nm := String(info[0])
		var nw := f.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
		var nat := Vector2(r.get_center().x - nw * 0.5, 9)
		draw_string_outline(f, nat, nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, 3, Color(0, 0, 0, 0.8))
		draw_string(f, nat, nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, col if lit else Color(0.85, 0.82, 0.75, 0.7))
		var keys: Array = Keybinds.bindings.get(String(info[1]), []) if String(info[1]) != "" else []
		Look.key_label(self, r, String(keys[0]) if keys.size() > 0 else "")
