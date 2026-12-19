class_name ClassicWindow
extends Control
## A window of the 1.65 interface: one of the client's frame bitmaps as its background, sized in the client's own
## pixels (the whole UI is laid out in 800x600-era units and scaled by GameUI). The client's frames carry a move
## handle in the top-left corner and a close button in the top-right corner: drag the handle (or the top band where
## nothing else sits) to move, click the cross to close. Resizable windows (chat) drag their top or right edge.
## Positions (and sizes) are saved per window and per screen shape, as the client kept a [Panels-800x600] section
## per resolution: user://settings.cfg [ui_layout_<w>x<h>] in layout units.

signal closed
signal resized_by_user

const HANDLE := Rect2(0, 0, 13, 13)          # the four-arrow move handle painted in the frames' top-left corner
const EDGE := 4.0

var window_id := ""
var movable := true
var closable := true
var resizable := false
var min_size := Vector2(160, 64)
var max_size := Vector2(900, 500)
var frame: Control                           # the frame bitmap (TextureRect, or a nine-patch when resizable)
var frame_name := ""
var patch := [8, 8, 8, 8]                    # resizable frames: border sizes left / top / right / bottom (art px)
var _drag := false
var _resize := ""                            # "", "top", "right", "topright"
var _drag_from := Vector2.ZERO
var _start_rect := Rect2()
# The modern style's corner grip (owner 2026-11-03: "Scalable individual elements by clicking on a corner and dragging,
# ensuring it stays in ratio"): the whole window scales, its shape kept; kept per window in [modern_zoom].
var scalable := false
var zoom := 1.0
var _grip: Control
const ZOOM_MIN := 0.6
const ZOOM_MAX := 2.2


func setup(id: String, frame_bitmap: String, frame_rect := Rect2(), pos := Vector2.ZERO) -> ClassicWindow:
	window_id = id
	name = id
	position = pos
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_frame(frame_bitmap, frame_rect)
	return self


## Swap the frame bitmap (the quickbar turning vertical / horizontal); the window takes the bitmap's size.
func set_frame(frame_bitmap: String, frame_rect := Rect2()) -> void:
	frame_name = frame_bitmap
	if frame:
		frame.queue_free()
	if has_meta("parchment") or has_meta("ui_skin"):    # (owner 2026-12-01: the storybook look - parchment_skin.gd;
		var sz := size if size != Vector2.ZERO else Vector2(200, 200)   # 2026-12-06: or stone / simple, ui_skin.gd)
		frame = load("res://game/ui/ui_skin.gd").sheet(String(get_meta("ui_skin")), sz) if has_meta("ui_skin") \
				else load("res://game/ui/parchment_skin.gd").paper(sz)
		add_child(frame)
		move_child(frame, 0)
		load("res://game/ui/ui_opacity.gd").apply(self)   # (its UI TRANSPARENCY slider)
		return
	var bg := UiArt.picture(frame_bitmap, frame_rect)
	if resizable:
		# a nine-patch at the art's x4 resolution inside a 1/4-scale holder, so the 8 px border stays 8 layout units
		var keep := size if size != Vector2.ZERO else bg.size
		var holder := Control.new()
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.scale = Vector2(0.25, 0.25)
		var np := NinePatchRect.new()
		np.texture = UiArt.tex(frame_bitmap)
		if frame_rect.size != Vector2.ZERO:
			np.region_rect = Rect2(frame_rect.position * UiArt.K, frame_rect.size * UiArt.K)
		var sides := [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]
		for i in 4:
			np.set_patch_margin(sides[i], int(patch[i] * UiArt.K))
		np.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(np)
		bg.free()
		frame = holder
		add_child(frame)
		move_child(frame, 0)
		size = keep
		_fit_frame()
	else:
		size = bg.size
		frame = bg
		add_child(frame)
		move_child(frame, 0)


func _fit_frame() -> void:
	if frame is ColorRect and frame.name == "Paper":
		load("res://game/ui/parchment_skin.gd").fit(frame, size)
		return
	if resizable and frame and frame.get_child_count() > 0:
		frame.size = size * 4.0
		(frame.get_child(0) as Control).size = size * 4.0


func set_window_size(s: Vector2) -> void:
	size = s.clamp(min_size, max_size)
	_fit_frame()
	if is_inside_tree():
		_clamp_to_screen()
	resized_by_user.emit()


func _edge_at(p: Vector2) -> String:
	if not resizable or HANDLE.has_point(p):
		return ""
	var top := p.y < EDGE
	var right := p.x > size.x - EDGE
	if top and right:
		return "topright"
	return "top" if top else ("right" if right else "")


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var p: Vector2 = event.position
			if closable and p.x > size.x - 16 and p.y < 14:
				hide_window()
				accept_event()
				return
			var edge := _edge_at(p)
			if edge != "":
				_resize = edge
				_drag_from = get_global_mouse_position()
				_start_rect = Rect2(position, size)
				move_to_front()
				accept_event()
				return
			if movable and (HANDLE.has_point(p) or p.y < 14):
				_drag = true
				_drag_from = p
				move_to_front()
				accept_event()
		elif _drag or _resize != "":
			_drag = false
			_resize = ""
			save_position()
	elif event is InputEventMouseMotion:
		if _drag:
			position += event.position - _drag_from
			_clamp_to_screen()
			accept_event()
		elif _resize != "":
			var d := (get_global_mouse_position() - _drag_from) / get_global_transform().get_scale()
			var r := _start_rect
			var w := r.size.x + (d.x if _resize in ["right", "topright"] else 0.0)
			var h := r.size.y - (d.y if _resize in ["top", "topright"] else 0.0)
			var ns := Vector2(w, h).clamp(min_size, max_size)
			position.y = r.position.y + r.size.y - ns.y            # the top edge moves, the bottom stays put
			set_window_size(ns)
			accept_event()
		else:
			var edge := _edge_at(event.position)
			mouse_default_cursor_shape = {"top": Control.CURSOR_VSIZE, "right": Control.CURSOR_HSIZE,
					"topright": Control.CURSOR_BDIAGSIZE}.get(edge, Control.CURSOR_ARROW)


## The whole window kept on the screen (owner 2026-12-18: "Make sure the UI can not go beyond the boundaries of the
## screen, and it will automatically push down if it is"): its drawn size (zoom counted) inside the area, a window
## bigger than the screen pinned to the top left.
func _clamp_to_screen() -> void:
	var area := get_parent_area_size()
	if area.x <= 1.0 or area.y <= 1.0:
		return
	var drawn := size * scale
	position = position.clamp(Vector2.ZERO, (area - drawn).max(Vector2.ZERO))


## A kept place for another screen shape moved onto this one: a window kept on the right / bottom half of the screen
## it was placed on keeps its distance from the right / bottom edge here (so a layout made on a wide screen lands
## the same way on a narrower one), then the whole window is kept on the screen.
func _anchored(p: Vector2, w: Vector2, ref: Vector2) -> Vector2:
	var area := get_parent_area_size()
	if ref.x <= 1.0 or ref.y <= 1.0 or area.x <= 1.0:
		return p
	var drawn := w * scale
	if p.x + drawn.x * 0.5 > ref.x * 0.5:
		p.x += area.x - ref.x
	if p.y + drawn.y * 0.5 > ref.y * 0.5:
		p.y += area.y - ref.y
	return p


## The screen changed shape (a new resolution, the UI scale): the window put back where it was kept for this shape,
## or its last place anchored to the nearest edges, and kept on the screen.
func refit() -> void:
	if window_id == "" or not is_inside_tree():
		_clamp_to_screen()
		return
	var cfg := UiArt.load_settings()
	if cfg.has_section_key(_section(), window_id):
		var v = cfg.get_value(_section(), window_id)
		if v is Array and v.size() >= 2:
			position = Vector2(v[0], v[1])
	elif cfg.has_section_key("ui_layout", window_id):
		var v = cfg.get_value("ui_layout", window_id)
		var ref = cfg.get_value("ui_layout_ref", window_id, null)
		if v is Array and v.size() >= 2 and ref is Vector2:
			position = _anchored(Vector2(v[0], v[1]), size, ref)
	_clamp_to_screen()


func show_window() -> void:
	load("res://game/ui/parchment_skin.gd").dress_if(self)   # (the storybook look, on first opening)
	visible = true
	move_to_front()
	save_position()


func hide_window() -> void:
	visible = false
	save_position()
	closed.emit()


func toggle_window() -> void:
	if visible:
		hide_window()
	else:
		show_window()


func _section() -> String:
	var a := get_parent_area_size()
	return "ui_layout_%dx%d" % [roundi(a.x), roundi(a.y)]


func save_position() -> void:
	if window_id == "" or not is_inside_tree():
		return
	var cfg := UiArt.load_settings()
	cfg.set_value(_section(), window_id, [position.x, position.y, visible, size.x, size.y])
	cfg.set_value("ui_layout", window_id, [position.x, position.y, visible, size.x, size.y])   # game-wide fallback
	cfg.set_value("ui_layout_ref", window_id, get_parent_area_size())                      # (the screen it was made on)
	UiArt.save_settings(cfg)


## Restore a saved position / size / visibility; otherwise keep the default.
func restore(default_visible: bool) -> void:
	var cfg := UiArt.load_settings()
	var v = cfg.get_value(_section(), window_id) if cfg.has_section_key(_section(), window_id) else null
	var ref = null
	if v == null and cfg.has_section_key("ui_layout", window_id):
		v = cfg.get_value("ui_layout", window_id)              # another window shape: the last layout, kept on screen
		ref = cfg.get_value("ui_layout_ref", window_id, null)
	if v is Array and v.size() >= 3:
		visible = bool(v[2])
		if resizable and v.size() >= 5:
			set_window_size(Vector2(v[3], v[4]))
		position = Vector2(v[0], v[1])
		if ref is Vector2:
			position = _anchored(position, size, ref)
	else:
		visible = default_visible
	_clamp_to_screen.call_deferred()


## Turn the corner grip on (the modern style) or off (classic: back to the window's own size).
func set_scalable(on: bool) -> void:
	scalable = on
	if on and _grip == null:
		_grip = Grip.new()
		_grip.win = self
		add_child(_grip)
	if _grip:
		_grip.visible = on
		_grip.move_to_front()
	var z := 1.0
	if on:
		var cfg := UiArt.load_settings()
		z = float(cfg.get_value("modern_zoom", window_id, 1.0))
	set_zoom(z, false)


func set_zoom(z: float, save := true) -> void:
	zoom = clampf(z, ZOOM_MIN, ZOOM_MAX)
	scale = Vector2(zoom, zoom)
	if _grip:
		_grip.place()
	if is_inside_tree():
		_clamp_to_screen()
	if save and window_id != "":
		var cfg := UiArt.load_settings()
		cfg.set_value("modern_zoom", window_id, zoom)
		UiArt.save_settings(cfg)


## The grip in the bottom right corner: drag it to scale the window.
class Grip extends Control:
	const S := 12.0
	var win: ClassicWindow
	var _from := Vector2.ZERO
	var _start := 1.0
	var _on := false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE
		tooltip_text = "DRAG TO RESIZE"
		size = Vector2(S, S)

	func place() -> void:
		position = win.size - Vector2(S, S)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_ENTER_TREE or what == NOTIFICATION_RESIZED:
			if win:
				place()

	func _draw() -> void:
		var c := Color(0.86, 0.71, 0.38, 0.85)
		for i in 3:
			var k := 3.0 + i * 3.5
			draw_line(Vector2(S - k, S - 1), Vector2(S - 1, S - k), c, 1.2, true)

	func _process(_d: float) -> void:
		if win and position != win.size - Vector2(S, S):
			place()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			_on = event.pressed
			_from = get_global_mouse_position()
			_start = win.zoom
			if not _on:
				win.set_zoom(win.zoom)
			accept_event()
		elif event is InputEventMouseMotion and _on:
			var parent_k: float = win.get_global_transform().get_scale().x / maxf(0.01, win.zoom)
			var d := (get_global_mouse_position() - _from) / maxf(0.01, parent_k)
			var grow := maxf(d.x / maxf(1.0, win.size.x), d.y / maxf(1.0, win.size.y))
			win.set_zoom(_start + grow, false)
			accept_event()
