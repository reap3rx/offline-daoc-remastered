extends Control
## The modern interface (owner 2026-11-02, "User Interface": a first pass at a GW2-style HUD that keeps a DAoC feel -
## the client's fonts and stone, married with the modern layout). Options > INTERFACE > STYLE: CLASSIC / MODERN.
##   - bottom centre: the health orb, the endurance (left) and power (right) arcs over it, the experience arc under
##     it, your name and level; quickbars 1 and 2 either side of it; the target plate above it; your effects above
##     the right quickbar;
##   - top left: the menu bar (owner 2026-11-02: "the 6 orbs ... a transparent one locked to the top left of the screen
##     like GW2"): the sheets' orbs from control.bmp, then bags, quests, map and options; the party under it;
##   - top centre: the compass strip (the classic window, kept);
##   - top right: the event tracker (EventTracker), the quest log under it;
##   - bottom right: the minimap (the zone's painted map around you, north up, the wheel zooms it, a click opens
##     the map) with the clock and the zone's name over it.
## Everything is drawn in GameUI's layout units, so UI SCALE applies to it all. The classic status / target / mini
## group / time windows are hidden while it is on; the sheets, chat and the other windows are shared.

const ORB_R := 44.0
const ARC_R := 52.0
const ARC_W := 7.0
const MINI := 168.0
const PARTY_W := 190.0
const QUEST_W := 236.0
const RED := Color(0.78, 0.14, 0.12)
const RED_DARK := Color(0.28, 0.04, 0.04)
const GREEN := Color(0.35, 0.78, 0.3)
const YELLOW := Color(0.92, 0.78, 0.25)
const BLUE := Color(0.3, 0.55, 0.95)
const STONE := Color(0.09, 0.085, 0.08, 0.86)
const RIM := Color(0.62, 0.5, 0.28)
const RIM_HI := Color(0.86, 0.71, 0.38)
const PSkin := preload("res://game/ui/parchment_skin.gd")
const UiSkin := preload("res://game/ui/ui_skin.gd")
const UiOpacity := preload("res://game/ui/ui_opacity.gd")
const StyleRowScript := preload("res://game/ui/style_row.gd")
var style_rows: Array = []

var ui: GameUI
var player: Node3D
var orb: Orb
var nameplate: Control
var target_win: TargetWin
var party: Party
var minimap: Minimap
var quests: QuestLog
var loot: LootFeed
var pet: PetPanel
var calendar: Calendar
var menu: Control
var _zone_label: Label
var _clock: Label
var mini := MINI                                         # the minimap's side (its corner grip; [modern_zoom] minimap)
## Pieces moved by EDIT UI (owner 2026-11-04: "make sure every new UI element is movable"): id -> its place as a share
## of the room the screen leaves it (0,0 top left .. 1,1 bottom right), so it keeps its corner at any size or UI scale.
## Kept in settings.cfg [modern_layout]; a piece not listed sits where layout() puts it.
var custom := {}
const LAYOUT_SECTION := "modern_layout"
## The controller's layout (owner 2026-11-10: the controller bar "overlapping ... the buffs, the target health ... Maybe
## they can be moved to different locations in the controller UI"): while the pad's bar is up the HUD has a layout of
## its own - the bar's two halves where the quickbars were, your effects and the pet window moved up out of their way,
## every piece movable by EDIT UI and kept apart from the mouse layout ([modern_layout_pad]).
const PAD_SECTION := "modern_layout_pad"
var pad_mode := false


func _section() -> String:
	return PAD_SECTION if pad_mode else LAYOUT_SECTION


func _load_custom() -> void:
	custom.clear()
	var cfg := UiArt.load_settings()
	if cfg.has_section(_section()):
		for k in cfg.get_section_keys(_section()):
			var v = cfg.get_value(_section(), k)
			if v is Vector2 or v is Vector4:
				custom[k] = v
	links.clear()
	var l = cfg.get_value(_section() + "_links", "list", [])
	if l is Array:
		for e in l:
			if e is Dictionary and e.has("a") and e.has("b"):
				links.append(e)


# ---------------------------------------------------------------- linked pieces
# (owner 2026-12-06: "the event tracker and quest log both change sizes, so if they're near each other they overlap ...
# in the edit ui section, if you bring two windows' edges together, they both turn blue. And when that happens, they
# get linked together as one window, and they will adjust to not overlap each other? There would be a little lock icon
# that appears between them where they're linked, and you can click on that to unlink them. They can be linked up and
# down, or to each other's sides")
## [{a: id, b: id, side: "v" (b under a) / "h" (b right of a), off: b's offset along a's edge, in HUD units}] - b
## follows a: it stays against a's bottom (or right) edge whatever size a grows or shrinks to. Kept per layout.
var links: Array = []
const LINK_GAP := 4.0


func _save_links() -> void:
	var cfg := UiArt.load_settings()
	cfg.set_value(_section() + "_links", "list", links)
	UiArt.save_settings(cfg)


## The piece b follows (its link), or {}.
func link_of(b: String) -> Dictionary:
	for l in links:
		if String(l.b) == b:
			return l
	return {}


## The piece a group is moved by: up its links to the one that follows nobody.
func link_root(id: String) -> String:
	var seen := {}
	while not seen.has(id):
		seen[id] = true
		var l := link_of(id)
		if l.is_empty():
			return id
		id = String(l.a)
	return id


## Can b be put after a (b follows nothing yet, and a isn't somewhere after b)?
func can_link(a: String, b: String) -> bool:
	return a != b and link_of(b).is_empty() and link_root(a) != b


func add_link(a: String, b: String, side: String, off: float) -> void:
	if not can_link(a, b):
		return
	links.append({"a": a, "b": b, "side": side, "off": off})
	_save_links()
	apply_links()


func remove_link(l: Dictionary) -> void:
	links.erase(l)
	_save_links()


## A piece's rect on the canvas (an empty or hidden one: nothing, at its corner).
static func canvas_rect(c: Control) -> Rect2:
	var r := c.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, c.size)
	if not c.is_visible_in_tree() or c.size.y < 1.0:
		r.size = Vector2.ZERO
	return r


## Every link's follower put against its leader, leaders first (a chain: down it in order).
func apply_links() -> void:
	if links.is_empty() or ui == null:
		return
	var by_id := {}
	for e in movable():
		if e[2] != null and is_instance_valid(e[2]):
			by_id[String(e[0])] = e[2]
	var k: float = ui.root.scale.x if ui.root else 1.0
	for _pass in links.size():
		var moved := false
		for l in links:
			var a: Control = by_id.get(String(l.a))
			var b: Control = by_id.get(String(l.b))
			if a == null or b == null:
				continue
			var ra := canvas_rect(a)
			var rb := b.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, b.size)
			var gap := LINK_GAP * k if ra.size.y > 0.0 else 0.0
			var want := Vector2(ra.position.x + float(l.off) * k, ra.end.y + gap) if String(l.side) == "v" \
					else Vector2(ra.end.x + gap, ra.position.y + float(l.off) * k)
			var d := want - rb.position
			if d.length() > 0.5:
				var par := b.get_parent() as CanvasItem
				b.position += par.get_global_transform_with_canvas().affine_inverse().basis_xform(d) if par else d
				moved = true
		if not moved:
			break


## The pad's bar came up / went away (PadBar): the matching layout.
## EDIT UI holds one layout while you arrange it (owner 2026-11-23: "it won't auto switch back to the KB/M UI when you
## use a mouse to move controller UI elements around"): -1 free, 0 keyboard and mouse, 1 controller.
var lock_mode := -1


func set_pad_mode(on: bool) -> void:
	if lock_mode >= 0:
		on = lock_mode == 1
	if on == pad_mode:
		return
	pad_mode = on
	_load_custom()
	layout()


func _pad_bar():
	return Pad.bar if Pad.bar and is_instance_valid(Pad.bar) else null


func _ready() -> void:
	var cfg := UiArt.load_settings()
	mini = clampf(float(cfg.get_value("modern_zoom", "minimap", MINI)), 110.0, 380.0)
	_load_custom()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_vignette()
	# the name plate with the experience: a piece of its own at the bottom centre, not moved by EDIT UI (owner
	# 2026-12-06: "the health orb should be separate from the name plate. The name plate should not be movable in the UI
	# settings, but you can change the transparency and style") - the realm stand lays its parts in it
	nameplate = Control.new()
	nameplate.name = "NamePlateHost"
	nameplate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	orb = Orb.new()
	orb.hud = self
	orb.stand.plate_host = nameplate
	add_child(orb)
	add_child(nameplate)                                   # (over the orb: dragged down onto it, the orb goes behind -
	                                                       # owner 2026-12-06)
	target_win = TargetWin.new()
	target_win.hud = self
	add_child(target_win)
	party = Party.new()
	party.hud = self
	add_child(party)
	minimap = Minimap.new()
	minimap.hud = self
	add_child(minimap)
	quests = QuestLog.new()
	quests.hud = self
	add_child(quests)
	loot = LootFeed.new()
	loot.hud = self
	add_child(loot)
	pet = PetPanel.new()
	pet.hud = self
	add_child(pet)
	calendar = Calendar.new()
	calendar.hud = self
	calendar.visible = Calendar.shown()
	add_child(calendar)
	_zone_label = UiArt.label("", 9, UiArt.GOLD_HI)
	_zone_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_zone_label.clip_text = true
	_zone_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_zone_label)
	_clock = UiArt.label("", 9, UiArt.CREAM)
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_clock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_clock)
	_build_menu()
	# the style buttons, one row over each bar's inner end (style_row.gd: owner 2026-12-06)
	for kinds in []:                                         # (none now: they're buttons you put on a bar - Quickbar)
		var r = StyleRowScript.new()
		r.kinds = kinds
		r.visible = false
		add_child(r)
		style_rows.append(r)
	# the group, the calendar and the menu buttons on parchment like every window (owner 2026-12-04: "pull the event
	# tracker, quest tracker, group UI, weather window, and menu buttons in the top left into it for consistency");
	# the quest log and the event tracker dress themselves once they have something to show
	PSkin.dress_panel(party, "party")
	PSkin.dress_panel(target_win, "target_win")
	PSkin.dress_panel(calendar, "calendar")
	PSkin.dress_panel(menu, "menu")
	layout()


## The menu bar, top left.
func _build_menu() -> void:
	menu = HudMenu.new()
	menu.hud = self
	add_child(menu)


## Places everything for the screen size (GameUI._rescale) and parks the classic windows the modern HUD replaces.
func layout() -> void:
	if ui == null:
		return
	var a: Vector2 = ui.area()
	var cx := a.x * 0.5
	var bottom := a.y - 8.0
	# the name plate on the bottom of the screen, its bezel the screen's width; the realm stand (the emblem holding the
	# orb) standing on it - where EDIT UI hasn't put it elsewhere
	var ps: Vector2 = orb.stand.plate_size()
	nameplate.size = ps
	nameplate.position = Vector2(cx - ps.x * 0.5, a.y - ps.y)
	orb.stand.set_screen(a.x, nameplate.position.x)
	orb.size = orb.stand.stand_size()
	orb.position = Vector2(cx - orb.size.x * 0.5 * orb.scale.x, nameplate.position.y + 3.0 - orb.size.y * orb.scale.y)
	target_win.position = Vector2(cx - TargetWin.W * 0.5, orb.position.y - 58.0)
	menu.position = Vector2(6, 4)
	menu.size = Vector2(HudMenu.ITEMS.size() * (HudMenu.ICON + HudMenu.GAP), HudMenu.ICON)
	party.position = Vector2(8, menu.position.y + HudMenu.ICON + 8)
	party.size = Vector2(PARTY_W, 8 * Party.ROW + 2 * Party.PAD)
	minimap.position = Vector2(a.x - mini - 8, a.y - mini - 8)
	minimap.size = Vector2(mini, mini)
	# (Options > Interface > MAPS: SHOW THE MINIMAP - off, it's gone and what sat over it comes down to the corner)
	var mini_on := bool(UiArt.load_settings().get_value("modern_show", "minimap", true))
	minimap.visible = mini_on
	if not mini_on:
		minimap.position.y = a.y + 6.0 - 8.0
	loot.size = Vector2(LootFeed.W, LootFeed.ROW * LootFeed.MAX_ROWS)
	loot.position = Vector2(a.x - LootFeed.W - 8, minimap.position.y - 22 - loot.size.y)
	# the quickbars either side of the orb, the compass top centre, the effects over the right bar
	var pb = _pad_bar()
	if pad_mode and pb:
		# the controller's layout: the bar's halves either side of the orb, your effects over the right one (clear of
		# the target plate), the pet window over the left one
		pb.place_default()
		var r: Control = pb.right
		var l: Control = pb.left
		if ui._effects_bar:
			ui._effects_bar.position = Vector2(cx + 135.0, r.position.y - 44.0)
		pet.size = Vector2(PetPanel.W, PetPanel.MAX_H)
		pet.position = Vector2(maxf(8.0, cx - 135.0 - PetPanel.W), l.position.y - 12.0 - PetPanel.MAX_H)
	elif ui.quickbars.size() >= 2:
		var q1: Quickbar = ui.quickbars[0]
		var q2: Quickbar = ui.quickbars[1]
		for q in [q1, q2]:
			if q.vertical:
				q.set_vertical(false)
			q.visible = q.enabled()                         # (UI SETTINGS: HOTBARS > BAR n ON)
		# either side of the emblem, sitting on the name plate's line (owner 2026-12-06: "Fit the action bars, both
		# controller and keyboard, on either side of the health orbs")
		var half := 120.0 * orb.scale.x + 4.0
		# their size as UI SETTINGS has it, made smaller if that won't fit between the stand and the minimap
		var want := clampf(float(UiArt.load_settings().get_value("hotbars", "size", 1.0)), 0.7, 1.5)
		var room := minf(minimap.position.x - 8.0 - (cx + half), cx - half - 8.0)
		var k := clampf(minf(want, room / maxf(q1.size.x, 1.0)), 0.55, 1.5)
		for q in ui.quickbars:
			q.scale = Vector2(k, k)
		var bar_bottom := nameplate.position.y - 2.0       # (on the name plate's shoulders' line)
		q1.position = Vector2(cx - half - q1.size.x * q1.scale.x, bar_bottom - q1.size.y * q1.scale.y)
		q2.position = Vector2(cx + half, bar_bottom - q2.size.y * q2.scale.y)
		var fx_y := q2.position.y - 50
		if ui.quickbars.size() >= 3 and ui.quickbars[2].visible and not ui.quickbars[2].vertical:
			var q3: Quickbar = ui.quickbars[2]             # a third bar lying flat: stacked over the right one
			q3.position = Vector2(q2.position.x, q2.position.y - q3.size.y - 4)
			fx_y = q3.position.y - 50
		if ui._effects_bar:
			ui._effects_bar.position = Vector2(q2.position.x, fx_y)
		_lift_chat(Rect2(q1.position, q1.size * q1.scale))
		pet.size = Vector2(PetPanel.W, PetPanel.MAX_H)
		pet.position = Vector2(maxf(8.0, q1.position.x + q1.size.x - PetPanel.W), q1.position.y - 12.0 - PetPanel.MAX_H)
	if ui.windows.has("compass"):
		var comp: Control = ui.windows["compass"]
		comp.position = Vector2(cx - comp.size.x * 0.5, 4)
	if ui.event_tracker:
		ui.event_tracker.position = Vector2(a.x - QUEST_W - 8.0, 46.0)
	quests.position = Vector2(a.x - QUEST_W - 8.0, 46.0)
	quests.size = Vector2(QUEST_W, 200)
	for id in ["status", "target", "minigroup", "time", "minipet"]:
		if ui.windows.has(id):
			ui.windows[id].visible = false
	# what EDIT UI moved goes where it was put
	_place_custom()
	# the style buttons over the bars, wherever the bars are now
	if pad_mode and pb:
		_place_rows(Rect2(pb.left.position, pb.left.size), Rect2(pb.right.position, pb.right.size))
	elif ui.quickbars.size() >= 2:
		var b1: Control = ui.quickbars[0]
		var b2: Control = ui.quickbars[1]
		_place_rows(Rect2(b1.position, b1.size * b1.scale), Rect2(b2.position, b2.size * b2.scale))
	_zone_label.visible = mini_on
	_zone_label.position = Vector2(minimap.position.x, minimap.position.y - 13)
	_zone_label.size = Vector2(mini - 44, 12)
	_clock.position = Vector2(minimap.position.x + mini - 44, minimap.position.y - 13)
	_clock.size = Vector2(44, 12)
	_clock.visible = mini_on and not calendar.visible     # (the calendar has the time)
	# the calendar over the minimap, its right edge on the minimap's (EDIT UI can move it)
	if not custom.has("calendar"):
		calendar.position = Vector2(minimap.position.x + mini - Calendar.W, minimap.position.y - 16 - Calendar.H)
	# the loot feed over the calendar when it shows (it slid under it - its rows come in at the bottom)
	if not custom.has("loot") and link_of("loot").is_empty() and calendar.visible:
		loot.position.y = minf(loot.position.y, calendar.position.y - 6.0 - loot.size.y)


## The chat boxes where the game first put them (bottom left) would sit over the left bar on a narrow screen: lifted
## just clear of it, and back down when there's room. Boxes the player has moved are left where they are.
func _lift_chat(bar: Rect2) -> void:
	var main = ui.get("chat")
	var comb = ui.get("chat_combat")
	if main == null or comb == null:
		return
	var a: Vector2 = ui.area()
	var homes := {main: Vector2(0, a.y - 126), comb: Vector2(0, a.y - 126 - 104)}
	var lift := 0.0
	if main.position.x + main.size.x > bar.position.x - 4.0:
		lift = maxf(0.0, a.y - 4.0 - bar.position.y)
	for c in homes:
		var was := float(c.get_meta("lift", 0.0))
		var home: Vector2 = homes[c]
		if (c.position - (home - Vector2(0, was))).length() < 2.0 or (c.position - home).length() < 2.0:
			c.position = home - Vector2(0, lift)
			c.set_meta("lift", lift)


## The style buttons over the two bars' inner ends (the left pair over the left bar's, the right over the right's).
func _place_rows(left: Rect2, right: Rect2) -> void:
	if style_rows.size() < 2:
		return
	var a: Control = style_rows[0]
	var b: Control = style_rows[1]
	a.position = Vector2(left.end.x - a.size.x, left.position.y - a.size.y - 2.0)
	b.position = Vector2(right.position.x, right.position.y - b.size.y - 2.0)
	_rows_visible()


func _rows_visible() -> void:
	# (the old style lights stay off: the combat-style buttons on the bars show it - owner 2026-12-06)
	var ac = Pad.ac
	if ac != null and is_instance_valid(ac):
		ac.set("row_shown", true)


## Every piece EDIT UI can move: [id, name, Control].
func movable() -> Array:
	var out: Array = [["orb", "HEALTH ORB", orb], ["target", "TARGET", target_win], ["menu", "MENU BAR", menu], ["party", "PARTY", party],
			["minimap", "MINIMAP", minimap], ["quests", "QUEST LOG", quests], ["loot", "LOOT FEED", loot],
			["pet", "PET WINDOW", pet]]
	if calendar.visible:
		out.append(["calendar", "CALENDAR", calendar])
	if ui == null:
		return out
	if ui.event_tracker:
		out.append(["events", "EVENT TRACKER", ui.event_tracker])
	var pb = _pad_bar()
	if pad_mode and pb:
		out.append(["pad_left", "CONTROLLER: D-PAD", pb.left])
		out.append(["pad_right", "CONTROLLER: BUTTONS", pb.right])
	else:
		for i in ui.quickbars.size():
			if i < 3 and ui.quickbars[i].visible:
				out.append(["bar%d" % (i + 1), "QUICKBAR %d" % (i + 1), ui.quickbars[i]])
	if ui._effects_bar:
		out.append(["effects", "YOUR EFFECTS", ui._effects_bar])
	if ui.windows.has("compass"):
		out.append(["compass", "COMPASS", ui.windows["compass"]])
	if ui._channel_bar:                                    # (owner 2026-11-23: "needs to be movable in the edit ui")
		out.append(["channel", "SPELL CHARGE", ui._channel_bar])
	return out


## EDIT UI let go of a piece: its place kept.
func keep_place(id: String, c: Control) -> void:
	keep_places([[id, c]])


## Several pieces' places kept at once (a linked group: every piece saved before the layout runs again - one at a time,
## the ones not yet saved went back to where the game puts them and took the group with them; owner 2026-12-06).
## Each is kept by the edge nearer the screen's edge (owner: "It should grow up or down based on if it's going to go
## off screen either way"): a piece in the lower half keeps its bottom where you put it and grows up, one in the upper
## half keeps its top and grows down; the same left and right.
func keep_places(pieces: Array) -> void:
	var a: Vector2 = ui.area()
	for pc in pieces:
		var c: Control = pc[1]
		var r := _rect_in_parent(c)
		var right := r.get_center().x > a.x * 0.5
		var low := r.get_center().y > a.y * 0.5
		custom[String(pc[0])] = Vector4((r.end.x if right else r.position.x) / a.x, (r.end.y if low else r.position.y) / a.y,
				1.0 if right else 0.0, 1.0 if low else 0.0)
	_save_custom()
	layout()


## A piece's rect where it is drawn, in its parent's units (its own scale and pivot counted).
static func _rect_in_parent(c: Control) -> Rect2:
	return c.get_transform() * Rect2(Vector2.ZERO, c.size)


## Every piece EDIT UI placed put back at its kept edges (and kept on the screen), then the linked ones against
## their leaders, then each linked group kept on the screen as a whole.
func _place_custom() -> void:
	if ui == null:
		return
	var a: Vector2 = ui.area()
	for e in movable():
		var c: Control = e[2]
		var id := String(e[0])
		if c == null or not custom.has(id) or not link_of(id).is_empty():
			continue
		var v = custom[id]
		if v is Vector4:
			var r := _rect_in_parent(c)
			var want := Vector2(v.x * a.x - (r.size.x if v.z > 0.5 else 0.0), v.y * a.y - (r.size.y if v.w > 0.5 else 0.0))
			want = want.clamp(Vector2.ZERO, (a - r.size).max(Vector2.ZERO))
			c.position = (c.position + want - r.position).round()
		else:                                                # (a place kept before 2026-12-06)
			var room := (a - c.size).max(Vector2.ONE)
			c.position = ((v as Vector2) * room).round()
	apply_links()
	_keep_groups_on_screen()


## A linked group running off the screen (a piece in it grew): the whole group moved back on.
func _keep_groups_on_screen() -> void:
	if links.is_empty():
		return
	var a: Vector2 = ui.area()
	var by_id := {}
	for e in movable():
		if e[2] != null and is_instance_valid(e[2]):
			by_id[String(e[0])] = e[2]
	var roots := {}
	for l in links:
		roots[link_root(String(l.a))] = true
	for root in roots:
		var rc: Control = by_id.get(root)
		if rc == null:
			continue
		var box := Rect2()
		var first := true
		for id in by_id:
			if link_root(String(id)) != root:
				continue
			var r := _rect_in_parent(by_id[id])
			if r.size == Vector2.ZERO or not (by_id[id] as Control).visible:
				continue
			box = r if first else box.merge(r)
			first = false
		if first:
			continue
		var d := Vector2.ZERO
		d.x = minf(0.0, a.x - box.end.x)
		d.y = minf(0.0, a.y - box.end.y)
		d.x = maxf(d.x, -box.position.x)
		d.y = maxf(d.y, -box.position.y)
		if d.length() > 0.5:
			rc.position += d
			apply_links()


func reset_places() -> void:
	custom.clear()
	links.clear()
	_save_links()
	_save_custom()
	layout()


func _save_custom() -> void:
	var cfg := UiArt.load_settings()
	if cfg.has_section(_section()):
		cfg.erase_section(_section())
	for k in custom:
		cfg.set_value(_section(), k, custom[k])
	UiArt.save_settings(cfg)


const MINIMAP_MS := 100
var _minimap_at := 0


func _process(_delta: float) -> void:
	var t_live := Time.get_ticks_usec()
	_process_timed(_delta)
	Perf.proc_add("modern hud", Time.get_ticks_usec() - t_live)   # (the live log: process by part, and its hitch lines)


func _process_timed(_delta: float) -> void:
	if not visible:
		return
	_tick_vignette(_delta)
	if Engine.get_process_frames() % 4 == 0:
		orb.queue_redraw()
	var now := Time.get_ticks_msec()
	if now >= _minimap_at:                                 # (about ten times a second, however high the frame rate)
		_minimap_at = now + MINIMAP_MS
		minimap.queue_redraw()
	if Engine.get_process_frames() % 10 == 0:
		if nameplate.size != orb.stand.plate_size():
			layout()                                       # (the name came in or changed: the plate's width with it)
		_rows_visible()
		calendar.queue_redraw()
		party.queue_redraw()
		pet.queue_redraw()
		menu.queue_redraw()
		quests.queue_redraw()
		if ui.map_window:
			_zone_label.text = String(ui.map_window._zone(ui.map_window.current_zone).get("name", "")).to_upper()
		if ui.sky and ui.sky.has_method("clock_text"):
			_clock.text = String(ui.sky.clock_text()).to_upper()
		else:
			var t := Time.get_time_dict_from_system()
			_clock.text = "%02d:%02d" % [t.hour, t.minute]
	if lock_mode < 0 and not custom.is_empty() and Engine.get_process_frames() % 3 == 0:
		_place_custom()                                    # (a piece grew or shrank: it keeps the edge it was put by)
	elif not links.is_empty():
		apply_links()                                      # (a linked piece grew or shrank: the one after it moves)
	if ui.event_tracker and not custom.has("quests") and link_of("quests").is_empty():   # the quest log sits under the tracker, at its own height
		var h: float = ui.event_tracker.content_height()
		quests.position = ui.event_tracker.position + Vector2(ui.event_tracker.size.x - QUEST_W, h + 8.0 if h > 0.0 else 0.0)


# ---------------------------------------------------------------- near death
# (owner 2026-12-06: "a vignette and reddening of the screen border also happen when you start to get close to death.
# We already have some work done for this because the big hits flash the edges of your screen. It should be togglable
# in the options" - Options > Interface: LOW HEALTH VIGNETTE, settings.cfg [interface] low_health_vignette)
## Under a third of your health the screen's corners darken and its edges redden, deeper the lower you are; under a
## sixth they beat like a heart. Behind every piece of the HUD, over the world.
const VIGNETTE_FROM := 0.35
const VIGNETTE_SHADER := """shader_type canvas_item;
uniform float k = 0.0;
uniform float beat = 0.0;
void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float round_edge = smoothstep(0.45, 1.35, length(uv));
	float square_edge = smoothstep(0.72, 1.0, max(abs(uv.x), abs(uv.y)));
	float dark = round_edge * (0.35 + 0.4 * k);
	float red = (square_edge * 0.75 + round_edge * 0.35) * (0.45 + 0.55 * k) * (0.8 + 0.35 * beat);
	vec3 col = mix(vec3(0.0), vec3(0.55, 0.0, 0.0), clamp(red / max(dark + red, 0.001), 0.0, 1.0));
	COLOR = vec4(col, clamp((dark + red) * k, 0.0, 0.85));
}
"""
var _vignette: ColorRect
var _vig_on := true
var _vig_at := -10.0
var _vig_k := 0.0


func _build_vignette() -> void:
	_vignette = ColorRect.new()
	_vignette.name = "LowHealthVignette"
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = VIGNETTE_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	_vignette.material = m
	_vignette.visible = false
	add_child(_vignette)
	move_child(_vignette, 0)


func _tick_vignette(delta: float) -> void:
	if _vignette == null:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - _vig_at > 1.0:
		_vig_at = now
		_vig_on = bool(UiArt.load_settings().get_value("interface", "low_health_vignette", true))
	var hp := clampf(PlayerData.health, 0.0, 1.0)
	var want := 0.0
	if _vig_on and hp > 0.0 and hp < VIGNETTE_FROM:
		want = 1.0 - hp / VIGNETTE_FROM
	_vig_k = move_toward(_vig_k, want, delta * 1.5)             # (it eases in and out, no snapping)
	_vignette.visible = _vig_k > 0.005
	if _vignette.visible:
		_vignette.position = -position                         # (the whole screen, whatever the HUD's own size)
		_vignette.size = ui.area() if ui else get_viewport_rect().size
		var m := _vignette.material as ShaderMaterial
		m.set_shader_parameter("k", _vig_k)
		var beat := 0.0
		if hp < VIGNETTE_FROM * 0.5:                              # (low: a heartbeat, quicker the lower)
			var rate := lerpf(1.1, 1.9, 1.0 - hp / (VIGNETTE_FROM * 0.5))
			var ph := fposmod(now * rate, 1.0)
			beat = maxf(exp(-pow((ph - 0.05) / 0.06, 2.0)), 0.7 * exp(-pow((ph - 0.25) / 0.07, 2.0)))
		m.set_shader_parameter("beat", beat)


## A piece of the HUD: outlined text and stone plates, as every part draws them.
class Part extends Control:
	var hud: Control

	## On a sheet of parchment (ParchmentSkin.dress_panel): its writing in ink, its plates a tan wash.
	func paper_on() -> bool:
		return has_meta("parchment")

	func text(f: Font, at: Vector2, s: String, fs: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0) -> void:
		if paper_on():
			if PSkin.con_of(col) != PSkin.NOT_CON:          # (a con colour: bright in a dark outline, as on the cards)
				draw_string_outline(f, at, s, align, w, fs, maxi(3, roundi(fs * 0.28)), PSkin.CON_LINE)
				draw_string(f, at, s, align, w, fs, col)
				return
			draw_string(f, at, s, align, w, fs, PSkin.ink_of(col))
			return
		draw_string_outline(f, at, s, align, w, fs, 2, Color(0, 0, 0, 0.85))
		draw_string(f, at, s, align, w, fs, col)

	func plate(r: Rect2) -> void:
		if paper_on():
			draw_rect(r, Color(PSkin.TAN, 0.18))
			draw_rect(r, Color(PSkin.INK, 0.35), false, 1.0)
			return
		draw_rect(r, STONE)
		draw_rect(r, RIM, false, 1.0)

	## A line colour for the drawing: ink on parchment.
	func line_col(c: Color) -> Color:
		return Color(PSkin.INK, c.a) if paper_on() else c

	## Its sheet shown only while it has something on it.
	func sheet(on: bool) -> void:
		var r := get_node_or_null("Paper") as CanvasItem
		if r and r.visible != on:
			r.visible = on


## The calendar (owner 2026-11-29: "Something above and tied to the minimap, stylized, that shows the date and time in
## game, along with an arch that shows the sun/moon position/moon phase ... Also, some sort of weather indicator next to
## that, that shows the previous and current weather, and if possible, the predicted next"): the arc of the sky with the
## sun on it by day (rising at its left end, noon at the top, setting at its right) and the moon by night, in its phase;
## the time, the date in the realm's own names (and the feast day, if it is one); the weather before, now and coming.
## EDIT UI moves it and can hide it (settings.cfg [modern_show] calendar).
class Calendar extends Part:
	const W := 206.0
	const H := 88.0
	const BG := Color(0.035, 0.045, 0.055, 0.74)
	const LINE := Color(0.82, 0.74, 0.52, 0.85)
	const SUN := Color(1.0, 0.82, 0.35)
	const MOON := Color(0.86, 0.88, 0.95)
	const NAMES := ["CLEAR", "FAIR", "OVERCAST", "MIST", "DRIZZLE", "SHOWERS", "RAIN", "THUNDERSTORM", "FLURRIES", "SNOW",
			"BLIZZARD", "GALE", "SEVERE STORM", "STORM GALE"]

	static func shown() -> bool:
		return bool(UiArt.load_settings().get_value("modern_show", "calendar", true))

	static func set_shown(on: bool) -> void:
		var cfg := UiArt.load_settings()
		cfg.set_value("modern_show", "calendar", on)
		UiArt.save_settings(cfg)

	func _init() -> void:
		size = Vector2(W, H)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var t_draw := Time.get_ticks_usec()
		_draw_timed()
		Perf.note("drawing: Calendar modern_hud", t_draw)

	func _draw_timed() -> void:
		var sky = hud.ui.sky if hud and hud.ui else null
		if sky == null or not sky.has_method("calendar"):
			return
		var cal: Dictionary = sky.calendar()
		var r := Rect2(Vector2.ZERO, size)
		var ln := line_col(LINE)
		if not paper_on():
			draw_rect(r, BG)
			draw_rect(r, LINE * Color(1, 1, 1, 0.55), false, 1.0)
		var f := UiArt.font(true)
		var thin := UiArt.font(false)
		# the arc of the sky: dotted horizon to horizon, the sun on it by day, the moon by night
		var c := Vector2(36, 44)
		var rad := 24.0
		var pts := PackedVector2Array()
		for i in 25:
			var a := PI * float(i) / 24.0
			pts.append(c + Vector2(-cos(a) * rad, -sin(a) * rad))
		draw_polyline(pts, ln * Color(1, 1, 1, 0.7), 1.2, true)
		draw_line(Vector2(8, c.y), Vector2(64, c.y), ln * Color(1, 1, 1, 0.5), 1.0)
		var hour := float(cal.hour)
		var rise := float(cal.rise)
		var set_ := float(cal.set)
		var day := hour >= rise and hour < set_
		var t := (hour - rise) / maxf(set_ - rise, 0.1) if day else fposmod(hour - set_, 24.0) / maxf(24.0 - (set_ - rise), 0.1)
		var a := PI * clampf(t, 0.0, 1.0)
		var at := c + Vector2(-cos(a) * rad, -sin(a) * rad)
		if day:
			for k in 8:
				var ra := TAU * float(k) / 8.0
				draw_line(at + Vector2(cos(ra), sin(ra)) * 6.5, at + Vector2(cos(ra), sin(ra)) * 9.5, SUN, 1.4, true)
			draw_circle(at, 5.2, SUN)
			draw_circle(at, 3.0, Color(1.0, 0.95, 0.75))
		else:
			_moon(at, 6.0, float(cal.phase))
		# the time and the date
		text(f, Vector2(74, 30), String(cal.time), 20, UiArt.CREAM)
		var date := String(cal.date)
		text(thin, Vector2(74, 45), date, 9, UiArt.CREAM.darkened(0.08), HORIZONTAL_ALIGNMENT_LEFT, W - 78)
		var feast := String(cal.feast)
		# the rule and its jewel
		var ry := 53.0
		draw_line(Vector2(8, ry), Vector2(W - 8, ry), ln * Color(1, 1, 1, 0.55), 1.0)
		var dm := Vector2(W * 0.5, ry)
		draw_colored_polygon(PackedVector2Array([dm + Vector2(0, -3), dm + Vector2(3, 0), dm + Vector2(0, 3), dm + Vector2(-3, 0)]), ln)
		if feast != "":
			text(f, Vector2(8, 50), feast.to_upper(), 8, UiArt.GOLD_HI)
		# the weather: before, now, coming
		if bool(cal.dungeon):
			text(thin, Vector2(0, 75), "UNDERGROUND", 9, UiArt.DIM, HORIZONTAL_ALIGNMENT_CENTER, W)
			return
		# (owner 2026-12-18: "the HUD clock can change ... to just the current weather and previous weather" - the
		# outlook is the calendar's now, and the folk's talk)
		var night := not day
		var row := 72.0
		_icon(Vector2(26, row), int(cal.prev), night, 0.55, 7.0)
		_chevron(Vector2(46, row))
		_icon(Vector2(70, row), int(cal.now), night, 1.0, 9.5)
		var kname := String(NAMES[clampi(int(cal.now), 0, NAMES.size() - 1)])
		if float(cal.cell) > 0.3:
			kname = "STORM CELL"
		var col := Color(1.0, 0.45, 0.35) if bool(cal.severe) else UiArt.CREAM
		text(thin, Vector2(92, row - 7), "NOW", 7, UiArt.DIM)
		text(f, Vector2(92, row + 4), kname, 8, col, HORIZONTAL_ALIGNMENT_LEFT, W - 136)
		if cal.has("temp"):
			text(f, Vector2(W - 44, row + 3), "%d°" % int(round(float(cal.temp))), 11, UiArt.CREAM, HORIZONTAL_ALIGNMENT_RIGHT, 38)

	func _chevron(p: Vector2) -> void:
		draw_polyline(PackedVector2Array([p + Vector2(-2, -4), p + Vector2(2, 0), p + Vector2(-2, 4)]), LINE * Color(1, 1, 1, 0.6), 1.2, true)

	## The moon in its phase: the lit disc, the shadow laid over it from the side it waxes from.
	func _moon(p: Vector2, r: float, phase: float) -> void:
		draw_circle(p, r + 1.0, Color(0, 0, 0, 0.35))
		draw_circle(p, r, MOON)
		var off := 0.0
		if phase < 0.5:
			off = -2.0 * r * (phase / 0.5)                       # waxing: the shadow slides off to the left
		else:
			off = 2.0 * r * (1.0 - (phase - 0.5) / 0.5)          # waning: it comes in from the right
		if absf(off) < 2.0 * r - 0.3:
			draw_circle(p + Vector2(off, 0), r * 1.02, Color(0.06, 0.07, 0.09, 0.96))

	## A small picture of a kind of weather.
	func _icon(p: Vector2, kind: int, night: bool, alpha: float, s: float) -> void:
		var w := Color(1, 1, 1, alpha)
		var cloud := Color(0.82, 0.84, 0.88) * w
		var dark := Color(0.48, 0.5, 0.56) * w
		var drop := Color(0.55, 0.72, 1.0) * w
		var flake := Color(0.92, 0.95, 1.0) * w
		var bolt := Color(1.0, 0.86, 0.3) * w
		match kind:
			0:
				if night:
					_moon(p, s * 0.6, 0.35)
				else:
					draw_circle(p, s * 0.55, SUN * w)
					for k in 8:
						var ra := TAU * float(k) / 8.0
						draw_line(p + Vector2(cos(ra), sin(ra)) * s * 0.75, p + Vector2(cos(ra), sin(ra)) * s * 1.0, SUN * w, 1.2, true)
			1:
				if night:
					_moon(p + Vector2(-s * 0.35, -s * 0.3), s * 0.45, 0.35)
				else:
					draw_circle(p + Vector2(-s * 0.35, -s * 0.3), s * 0.45, SUN * w)
				_cloud(p + Vector2(s * 0.15, s * 0.15), s * 0.75, cloud)
			2:
				_cloud(p + Vector2(-s * 0.2, -s * 0.2), s * 0.6, dark)
				_cloud(p + Vector2(s * 0.1, s * 0.15), s * 0.8, cloud)
			3:
				for k in 3:
					var y := p.y - s * 0.45 + float(k) * s * 0.45
					draw_line(Vector2(p.x - s + float(k % 2) * s * 0.25, y), Vector2(p.x + s - float((k + 1) % 2) * s * 0.25, y), cloud, 1.6, true)
			4, 5, 6, 7, 11, 12, 13:
				var heavy := kind in [6, 7, 12, 13]
				_cloud(p + Vector2(0, -s * 0.25), s * 0.85, dark if heavy else cloud)
				var n := 2 if kind == 4 else 3
				for k in n:
					var x := p.x - s * 0.45 + float(k) * s * 0.9 / float(maxi(n - 1, 1))
					var top := Vector2(x, p.y + s * 0.35)
					var ln := s * (0.35 if kind == 4 else 0.6)
					var slant := Vector2(-ln * 0.45, ln) if kind in [11, 13] else Vector2(-ln * 0.2, ln)
					draw_line(top, top + slant, drop, 1.4, true)
				if kind in [7, 12]:
					var b := PackedVector2Array([p + Vector2(s * 0.15, s * 0.05), p + Vector2(-s * 0.2, s * 0.6),
							p + Vector2(s * 0.05, s * 0.55), p + Vector2(-s * 0.15, s * 1.05)])
					draw_polyline(b, bolt if kind == 7 else Color(1.0, 0.4, 0.3) * w, 1.8, true)
				if kind in [11, 13]:
					for k in 2:
						var y := p.y - s * 0.95 - float(k) * s * 0.3
						draw_line(Vector2(p.x - s, y), Vector2(p.x + s * 0.6, y), cloud * Color(1, 1, 1, 0.8), 1.0, true)
				if kind in [12, 13]:
					text(UiArt.font(true), p + Vector2(s * 0.75, -s * 0.5), "!", 10, Color(1.0, 0.4, 0.3) * w)
			8, 9, 10:
				_cloud(p + Vector2(0, -s * 0.25), s * 0.85, cloud if kind != 10 else dark)
				var n2 := 2 if kind == 8 else 3
				for k in n2:
					var cpt := Vector2(p.x - s * 0.5 + float(k) * s * 1.0 / float(maxi(n2 - 1, 1)), p.y + s * 0.65)
					for ra in [0.0, PI / 3.0, 2.0 * PI / 3.0]:
						var dv := Vector2(cos(ra), sin(ra)) * s * 0.22
						draw_line(cpt - dv, cpt + dv, flake, 1.1, true)
				if kind == 10:
					draw_line(Vector2(p.x - s, p.y - s * 0.95), Vector2(p.x + s * 0.7, p.y - s * 0.95), cloud, 1.0, true)

	func _cloud(p: Vector2, s: float, col: Color) -> void:
		draw_circle(p + Vector2(-s * 0.45, s * 0.1), s * 0.38, col)
		draw_circle(p + Vector2(0, -s * 0.12), s * 0.5, col)
		draw_circle(p + Vector2(s * 0.45, s * 0.12), s * 0.36, col)
		draw_rect(Rect2(p + Vector2(-s * 0.8, s * 0.1), Vector2(s * 1.6, s * 0.36)), col)


## The health orb with its arcs, the target plate above, the name and level under.
class Orb extends Part:
	# the target plate over the orb can be turned off (owner 2026-11-13: "with name plates, it would be nice to be able
	# to toggle it"): Options > Interface > TARGET ON THE ORB (settings.cfg interface/orb_target)
	static var _show_target := true
	static var _show_at := -10.0

	static func show_target() -> bool:
		var now := Time.get_ticks_msec() / 1000.0
		if now - _show_at > 1.0:
			_show_at = now
			_show_target = bool(UiArt.load_settings().get_value("interface", "orb_target", true))
		return _show_target

	static func reload() -> void:
		_show_at = -10.0

	var stand: Control                   # the realm stand (realm_orb.gd: owner 2026-12-06)

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_PASS         # (the stand is big: clicks on the world beside it go through)
		tooltip_text = ""
		stand = preload("res://game/ui/realm_orb.gd").new()
		add_child(stand)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if show_target() and _target_rect().has_point(event.position) and not PlayerData.target.is_empty():
				PlayerData.attack_toggle_requested.emit()       # the target plate: attack mode on / off
				accept_event()

	func _centre() -> Vector2:
		return Vector2(ARC_R + 4, ARC_R + 2)

	func _target_rect() -> Rect2:
		return Rect2(size.x * 0.5 - 150, -34, 300, 30)

	func _draw() -> void:
		var t_draw := Time.get_ticks_usec()
		_draw_timed()
		Perf.note("drawing: Orb modern_hud", t_draw)


	func _draw_timed() -> void:
		pass                                             # (the target is a window of its own now: TargetWin)


## The target (owner 2026-12-06: "'Target on the orb' just needs to be a floating target window that's separate from the
## orb that can be enabled or disabled, and moved. It should have the same style options, and should have the targets
## buffs and debuffs on it"): its name in its con colour and its level, its health as a liquid bar with the percent,
## its debuffs (red-edged) and its buffs (green-edged) with their seconds - the server's #DBF / #BUF lists. Shown while
## you have a target and Options > Interface > TARGET WINDOW is on; EDIT UI moves it; UI SETTINGS "target_win" its look.
## A click on it: attack on / off.
class TargetWin extends Part:
	const W := 250.0
	const ICON := 18.0

	static func shown() -> bool:
		return bool(UiArt.load_settings().get_value("interface", "orb_target", true))

	func _init() -> void:
		size = Vector2(W, 40)
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _npc():
		var v = Server.viewer()
		if v == null or v.get("npcs") == null or v.npcs.target == null or not is_instance_valid(v.npcs.target):
			return null
		return v.npcs.target

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if not PlayerData.target.is_empty():
				PlayerData.attack_toggle_requested.emit()
				accept_event()

	var _on_at := -10.0
	var _on := true

	func _process(_d: float) -> void:
		if Engine.get_process_frames() % 3 != 0:
			return
		var now := Time.get_ticks_msec() / 1000.0
		if now - _on_at > 1.0:
			_on_at = now
			_on = shown()
		var editing: bool = hud != null and int(hud.get("lock_mode")) >= 0
		var want := _on and (not PlayerData.target.is_empty() or editing)
		if visible != want:
			visible = want
		if want:
			var h := 40.0 + (ICON + 14.0 if not _effects().is_empty() else 0.0)
			if size.y != h:
				size = Vector2(W, h)
			queue_redraw()

	func _effects() -> Array:
		var n = _npc()
		var v = Server.viewer()
		if n == null or v == null or v.get("npcs") == null:
			return []
		var oid := int(n.spawn.get("oid", -1))
		var now := Time.get_ticks_msec()
		var out := []
		for pair in [["debuffs", false], ["buffs", true]]:
			var src = v.npcs.get(String(pair[0]))
			if src is Dictionary:
				for e in (src as Dictionary).get(oid, []):
					if int(e[1]) == 0 or int(e[1]) > now:
						out.append([int(e[0]), int(e[1]), bool(pair[1])])
		return out

	var _shown_hp := 1.0
	var _ghost := 1.0

	func _draw() -> void:
		var t := PlayerData.target
		var f := UiArt.font(true)
		var thin := UiArt.font(false)
		var name_s := String(t.get("name", "TARGET")).to_upper() if not t.is_empty() else "TARGET"
		var col: Color = t.get("con_color", UiArt.CREAM)
		var n = _npc()
		var hpf := clampf(float(n.state.health) if n != null else float(t.get("health", 1.0)), 0.0, 1.0)
		var lvl := int(n.state.level) if n != null else int(t.get("level", 0))
		# the name in its con colour (ink of it on parchment), its level at the right
		text(f, Vector2(10, 16), name_s, 11, col, HORIZONTAL_ALIGNMENT_LEFT, W - 70)
		if lvl > 0:
			text(thin, Vector2(W - 60, 16), "L%d" % lvl, 10, UiArt.CREAM, HORIZONTAL_ALIGNMENT_RIGHT, 50)
		# the health: a liquid bar, what was lost draining behind it
		var bar := Rect2(10, 22, W - 20, 10)
		_shown_hp = lerpf(_shown_hp, hpf, 0.3)
		_ghost = maxf(hpf, move_toward(_ghost, hpf, 0.008))
		draw_rect(bar.grow(1.0), Color(0, 0, 0, 0.85))
		draw_rect(bar, Color(0.07, 0.03, 0.03, 0.95))
		if _ghost > _shown_hp:
			draw_rect(Rect2(bar.position + Vector2(bar.size.x * _shown_hp, 0), Vector2(bar.size.x * (_ghost - _shown_hp), bar.size.y)), Color(0.95, 0.5, 0.4, 0.45))
		if _shown_hp > 0.0:
			var xf := bar.position.x + bar.size.x * _shown_hp
			var now := Time.get_ticks_msec() / 1000.0
			var pts := PackedVector2Array([bar.position])
			for i in 7:
				var y := bar.position.y + bar.size.y * i / 6.0
				pts.append(Vector2(clampf(xf + (0.0 if _shown_hp >= 0.999 else 1.3 * sin(y * 1.2 + now * 8.0)), bar.position.x, bar.end.x), y))
			pts.append(Vector2(bar.position.x, bar.end.y))
			draw_colored_polygon(pts, RED)
			draw_rect(Rect2(bar.position, Vector2(xf - bar.position.x, 3)), Color(1, 1, 1, 0.22))
			draw_rect(Rect2(bar.position + Vector2(0, 6), Vector2(xf - bar.position.x, 4)), Color(0, 0, 0, 0.18))
		var pct := "%d%%" % roundi(hpf * 100)
		draw_string_outline(thin, Vector2(bar.position.x, bar.end.y - 1), pct, HORIZONTAL_ALIGNMENT_CENTER, bar.size.x, 9, 3, Color(0, 0, 0, 0.9))
		draw_string(thin, Vector2(bar.position.x, bar.end.y - 1), pct, HORIZONTAL_ALIGNMENT_CENTER, bar.size.x, 9, Color(1, 1, 1))
		# its effects: debuffs first (a red edge), then buffs (a green one), the seconds under each
		var x := 10.0
		var y := 38.0
		var now_ms := Time.get_ticks_msec()
		for e in _effects():
			if x + ICON > W - 8:
				break
			var ic := Server.skill_icon("spell", int(e[0]))
			var tex: Texture2D = ItemDb.icon(int(ic[0]))
			var box := Rect2(x, y, ICON, ICON)
			draw_rect(box.grow(1.5), Color(0.2, 0.75, 0.25) if bool(e[2]) else Color(0.75, 0.08, 0.06))
			if tex:
				draw_texture_rect(tex, box, false)
			if int(e[1]) > 0:
				var secs := ceili((int(e[1]) - now_ms) / 1000.0)
				var txt := "%d" % secs if secs < 60 else "%dm" % ceili(secs / 60.0)
				draw_string_outline(thin, Vector2(x, y + ICON + 9), txt, HORIZONTAL_ALIGNMENT_CENTER, ICON, 8, 2, Color(0, 0, 0, 0.9))
				draw_string(thin, Vector2(x, y + ICON + 9), txt, HORIZONTAL_ALIGNMENT_CENTER, ICON, 8, Color(1, 1, 1))
			x += ICON + 5.0


## The party, top left: a row per member - name, level and class, health bar with the power bar under it. The member
## you have selected (your target) is framed; while you lead the group, its row shows KICK (owner 2026-11-11:
## "highlight the group member ... little buttons that appear that let you kick them if you're the group leader").
class Party extends Part:
	const GAP := 7.0                                       # between two members (owner 2026-12-04: "More spacing")
	const ROW := 22.0 + GAP
	const BTNS := [["KICK", "/disband %s"]]                  # (no LEAD: the bots can't lead a group)
	const BTN_W := 34.0
	const PAD := 9.0                                       # the members kept in from the sheet's edges (owner 2026-12-06)

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		PlayerData.target_changed.connect(queue_redraw)

	## You lead your group (the server's group list: the leader first).
	static func leading() -> bool:
		var gm: Array = Server.group_members
		return not gm.is_empty() and int(gm[0].get("oid", 0)) == Server.me_oid

	static func selected(m: Dictionary) -> bool:
		return not bool(m.get("me", false)) and String(m.get("name", "")) != "" \
				and String(PlayerData.target.get("name", "")) == String(m.get("name", ""))

	func _btn_rect(row: int, k: int) -> Rect2:
		return Rect2(PARTY_W - PAD - (BTNS.size() - k) * (BTN_W + 2), PAD + row * ROW + 2, BTN_W, 10)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			var rows: Array = PlayerData.group_rows()
			var i := int((event.position.y - PAD) / ROW)
			if i >= 0 and i < rows.size() and not bool(rows[i].get("me", false)):
				if leading() and selected(rows[i]):
					for k in BTNS.size():
						if _btn_rect(i, k).has_point(event.position):
							Server.command(String(BTNS[k][1]) % String(rows[i].get("name", "")))
							accept_event()
							return
				PlayerData.member_clicked.emit(rows[i])
				accept_event()

	func _draw() -> void:
		var t_draw := Time.get_ticks_usec()
		_draw_timed()
		Perf.note("drawing: Party modern_hud", t_draw)


	func _process(_d: float) -> void:
		if Engine.get_process_frames() % 10 != 0:
			return
		var n: int = PlayerData.group_rows().size()
		sheet(n > 0)
		var want := Vector2(PARTY_W, maxf(n, 1) * ROW - GAP + 2.0 * PAD)
		if size != want:
			size = want

	func _draw_timed() -> void:
		var rows: Array = PlayerData.group_rows()
		if rows.is_empty():
			mouse_filter = Control.MOUSE_FILTER_IGNORE
			return
		mouse_filter = Control.MOUSE_FILTER_STOP
		var f := UiArt.font(true)
		var thin := UiArt.font(false)
		for i in rows.size():
			var m: Dictionary = rows[i]
			# (one sheet for the whole group - no box round each member - and a faint rule between them; owner 2026-12-06:
			# "each group member looks like has a border that's not a part of the window ... too close to the edge")
			var y := PAD + i * ROW
			var r := Rect2(PAD - 3, y - 2, PARTY_W - 2 * PAD + 6, ROW - GAP + 3)
			if i > 0:
				draw_line(Vector2(PAD, y - GAP * 0.5 - 1), Vector2(PARTY_W - PAD, y - GAP * 0.5 - 1), line_col(Color(RIM, 0.35)), 1.0)
			var sel := selected(m)
			if sel:
				draw_rect(r, Color(RIM_HI, 0.16))
			var who := String(m.get("name", "")).to_upper()
			var tag := "L%d %s" % [int(m.get("level", 0)), String(m.get("class_name", "")).to_upper()]
			# their colour on the map beside the name (owner 2026-11-12): a triangle, your companion's a star
			if not bool(m.get("me", false)):
				var comp := String(PlayerData.get_meta("companion", "")) if PlayerData.has_meta("companion") else ""
				var mk := {"colour": preload("res://game/ui/group_marks.gd").row_colour(rows, i), "star": comp != "" and String(m.get("name", "")) == comp}
				preload("res://game/ui/group_marks.gd").draw_member(self, Vector2(PAD + 4, y + 7), mk, 0.85)
			text(f, Vector2(PAD + 12, y + 10), who, 8, UiArt.GOLD_HI if bool(m.get("me", false)) or sel else UiArt.CREAM, \
					HORIZONTAL_ALIGNMENT_LEFT, PARTY_W - 102 if sel else -1.0)
			if sel and leading():
				for k in BTNS.size():
					var br := _btn_rect(i, k)
					draw_rect(br, Color(0.35, 0.07, 0.05, 0.95) if k == 0 else Color(0.18, 0.14, 0.07, 0.95))
					draw_rect(br, RIM_HI, false, 1.0)
					text(thin, Vector2(br.position.x, br.position.y + 8), String(BTNS[k][0]), 7, UiArt.CREAM, HORIZONTAL_ALIGNMENT_CENTER, BTN_W)
			else:
				text(thin, Vector2(PARTY_W - PAD - 90, y + 10), tag, 7, UiArt.DIM, HORIZONTAL_ALIGNMENT_RIGHT, 90)
			var hb := Rect2(PAD, y + 13, PARTY_W - 2 * PAD, 5)
			draw_rect(hb, Color(PSkin.TAN, 0.45) if paper_on() else RED_DARK)
			draw_rect(Rect2(hb.position, Vector2(hb.size.x * clampf(float(m.get("hp", 0.0)), 0.0, 1.0), hb.size.y)), RED)
			var pb := Rect2(PAD, y + 19, PARTY_W - 2 * PAD, 2)
			draw_rect(pb, Color(PSkin.TAN, 0.45) if paper_on() else YELLOW.darkened(0.75))
			draw_rect(Rect2(pb.position, Vector2(pb.size.x * clampf(float(m.get("power", 0.0)), 0.0, 1.0), pb.size.y)), YELLOW)


## The quest log under the event tracker, on parchment (owner 2026-12-04: "making the two trackers easier to read and
## more organized"): each quest's name with its level, and under it what's left to do - every open goal, each on as
## many lines as it needs - nearest-level quests first; a quest with nothing to do (the server's empty personal-task
## line) never shows (Server drops it).
class QuestLog extends Part:
	const PAD := 10.0
	const MAX := 6
	var _height := 0.0
	var _dressed := false
	var _ask_at := 0                                      # when to ask the server for the book's list again (ms; 0 never)

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _ready() -> void:
		PlayerData.quests_changed.connect(func(): _ask_at = Time.get_ticks_msec() + 400)
		_ask_at = Time.get_ticks_msec() + 3000

	## [[title, [what to do now], level], ...] for up to six TRACKED quests (JournalWindow.is_tracked: the book's TRACK
	## button), the ones nearest your level first. What to do now is the quest's step as the book's left page has it
	## (owner 2026-12-04: the tracker showed the quest's story - "Fergal hid his selkie wife's skin ..." - where the
	## book says "Return to Fergal."): the server's list (JournalWindow.book_active); until that has come, its goals.
	func entries() -> Array:
		var out: Array = []
		if Server.active:
			for i in Server.quests.keys():
				var q: Dictionary = Server.quests[i]
				var qn := String(q.get("name", ""))
				if not JournalWindow.is_tracked(qn):
					continue
				var goals: Array = []
				# (by its name: the journal packet's index is one past the book's - its line 0 is the personal task)
				for be in JournalWindow.book_active.values():
					if JournalWindow.track_name(String(be.get("title", ""))) == JournalWindow.track_name(qn):
						for l in String(be.get("goal", "")).split("\n", false):
							if l.strip_edges() != "":
								goals.append(l.strip_edges())
						break
				if goals.is_empty():
					for g in q.get("goals", []):
						if not bool(g.get("done", false)) and String(g.get("text", "")) != "":
							goals.append(String(g.get("text", "")))
				out.append([JournalWindow.track_name(qn), goals.slice(0, 3), JournalWindow.quest_level(qn)])
		else:
			for id in PlayerData.quests.keys():
				var q := QuestDb.quest(String(id))
				if not JournalWindow.is_tracked(String(q.get("name", id))):
					continue
				var steps: Array = q.get("steps", [])
				var n := int(PlayerData.quests[id].get("step", 1))
				var st: Dictionary = steps[n - 1] if n >= 1 and n <= steps.size() else {}
				var t := String(st.get("text", ""))
				out.append([String(q.get("name", id)), [t] if t != "" else [], 0])
		var me := PlayerData.level
		out.sort_custom(func(x, y):
			var dx := absi(int(x[2]) - me) if int(x[2]) > 0 else 99
			var dy := absi(int(y[2]) - me) if int(y[2]) > 0 else 99
			return dx < dy if dx != dy else String(x[0]) < String(y[0]))
		return out

	func _process(_d: float) -> void:
		if Engine.get_process_frames() % 10 != 0:
			return
		# the book's list, for each quest's step: asked for when your quests change, and now and then
		var now := Time.get_ticks_msec()
		if Server.active and Server.playing and _ask_at > 0 and now >= _ask_at and not Server.quests.is_empty():
			_ask_at = now + 45000
			Server.command("/journal list")
		var h := _lay(false)
		_height = h
		if h > 0.0 and size != Vector2(QUEST_W, h):
			size = Vector2(QUEST_W, h)
		if h > 0.0 and not _dressed:
			_dressed = true
			PSkin.dress_panel(self, "quests")
		var r := get_node_or_null("Paper") as CanvasItem
		if r:
			r.visible = h > 0.0
		queue_redraw()

	func _draw() -> void:
		var t_draw := Time.get_ticks_usec()
		_draw_timed()
		Perf.note("drawing: QuestLog modern_hud", t_draw)

	func _draw_timed() -> void:
		if _height > 0.0:
			_lay(true)

	## One pass: measures (drawing false) or draws; the height either way. Bold throughout, nothing cut short: a title
	## or a step too long for its line goes on to the next (owner 2026-12-04: "Bolder text, better spacing ... Make sure
	## the text isn't truncated, and instead wraps").
	func _lay(drawing: bool) -> float:
		var all := entries()
		if all.is_empty():
			return 0.0
		var list := all.slice(0, MAX)
		var pins = preload("res://game/quests/quest_pins.gd")
		pins.order = list.map(func(e): return String(e[0]))   # (the numbers the map, minimap and compass use)
		var f := UiArt.font(true, "quests")
		var k := UiArt.text_scale("quests")               # (its text size: the log drawn bigger from its top right)
		if not is_equal_approx(scale.x, k):
			pivot_offset = Vector2(QUEST_W, 0.0)
			scale = Vector2(k, k)
		var ink := Color(0.30, 0.15, 0.08)
		var soft := Color(0.42, 0.28, 0.16)
		var head := Color(0.55, 0.12, 0.06)
		if not paper_on():                                # (Classic Stone / Simple: light writing - owner 2026-12-06)
			ink = Color(0.93, 0.9, 0.82)
			soft = Color(0.78, 0.73, 0.62)
			head = Color(1.0, 0.78, 0.45)
		var y := PAD
		if drawing:
			draw_string(f, Vector2(PAD, y + 10), "QUESTS", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, soft)
			draw_line(Vector2(PAD, y + 15), Vector2(QUEST_W - PAD, y + 15), Color(ink, 0.45), 1.0)
		y += 21.0
		var first := true
		var num := 0
		for e in list:
			num += 1
			if not first:
				if drawing:
					draw_line(Vector2(PAD, y), Vector2(QUEST_W - PAD, y), Color(ink, 0.22), 1.0)
				y += 7.0
			first = false
			# (the recommended level, con-coloured when it's above you - JournalWindow.level_color - in ink)
			var rec := int(e[2]) if e.size() > 2 else 0
			var col: Color = head
			var lw := 0.0
			if rec > 0:
				var lc := JournalWindow.level_color(rec, UiArt.GOLD_HI)
				var lv := "LV %d" % rec
				lw = f.get_string_size(lv, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
				if drawing:
					var pc: Color = soft if lc == UiArt.GOLD_HI else (PSkin.ink_of(lc) if paper_on() else lc)
					draw_string(f, Vector2(QUEST_W - PAD - lw, y + 11), lv, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, pc)
			# its number, as its goal's pin on the map, minimap and compass (owner 2026-12-06)
			if drawing:
				pins.draw_pin(self, Vector2(PAD + 7, y + 7), num, 0.72)
			var tl: Array = UiArt.wrap(f, String(e[0]), 12, QUEST_W - 2 * PAD - lw - 6 - 18, 2)
			for i in tl.size():
				if drawing:
					draw_string(f, Vector2(PAD + 18, y + 11), String(tl[i]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
				y += 15.0
			y += 2.0
			var gl: Array = (e[1] as Array).duplicate()
			for p in pins.numbered():
				if int(p.n) == num and w_zone() >= 0 and pins.elsewhere(p, w_zone()) != "":
					gl.append("(" + pins.elsewhere(p, w_zone()) + ")")
			for g in gl:
				var lines: Array = UiArt.wrap(f, String(g), 10, QUEST_W - 2 * PAD - 12, 6)
				for i in lines.size():
					if drawing:
						if i == 0:
							draw_circle(Vector2(PAD + 4, y + 7), 1.8, ink)
						draw_string(f, Vector2(PAD + 11, y + 10), String(lines[i]), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, ink)
					y += 13.0
				y += 2.0
			y += 5.0
		var more := all.size() - list.size()
		if more > 0:
			if drawing:
				draw_string(f, Vector2(PAD, y + 8), "and %d more tracked" % more, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, soft)
			y += 12.0
		return y + PAD - 5.0

	func height() -> float:
		return _height * scale.y

	func w_zone() -> int:
		return Server.current_zone_id() if Server.active else -1

	static func _fit(f: Font, s: String, fs: int, w: float) -> String:
		return UiArt.fit(f, s, fs, w)


## The minimap: the zone's painted map around you, north up. The wheel zooms (a fifth to the whole zone across), a
## click opens the map window. Quest marks, events, your realm's bots and companions as on the map.
class Minimap extends Part:
	var span := 0.22                                      # the share of the zone map across the minimap

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		clip_contents = true
		tooltip_text = "THE MAP (M); THE WHEEL ZOOMS"

	# the grip in its top left corner (it sits in the screen's bottom right): drag to make it bigger or smaller
	const GRIP := 12.0
	var _sizing := false
	var _from := Vector2.ZERO
	var _start := 0.0

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE if _sizing or Rect2(0, 0, GRIP, GRIP).has_point(event.position) \
					else Control.CURSOR_ARROW
			if _sizing:
				var k: float = get_global_transform().get_scale().x
				var d := (get_global_mouse_position() - _from) / maxf(0.01, k)
				hud.mini = clampf(_start - maxf(d.x, d.y), 110.0, 380.0)
				hud.layout()
				accept_event()
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and Rect2(0, 0, GRIP, GRIP).has_point(event.position):
				_sizing = true
				_from = get_global_mouse_position()
				_start = hud.mini
				accept_event()
				return
			if not event.pressed and _sizing:
				_sizing = false
				var cfg := UiArt.load_settings()
				cfg.set_value("modern_zoom", "minimap", hud.mini)
				UiArt.save_settings(cfg)
				accept_event()
				return
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				span = maxf(0.06, span / 1.25)
				accept_event()
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				span = minf(1.0, span * 1.25)
				accept_event()
			elif event.button_index == MOUSE_BUTTON_LEFT and hud.ui.map_window:
				hud.ui.map_window.player = hud.ui.player
				hud.ui.map_window.toggle_window()
				accept_event()

	static var _near := {}

	## The outdoor zones touching a zone in its region: [[zone, dx, dy, w, h]] in its map's units (region units from
	## its corner) - zones_index.json's 8192-unit blocks.
	static func _neighbours(z: int) -> Array:
		if _near.has(z):
			return _near[z]
		var out := []
		var me: Dictionary = Server.zone_info(z)
		if not me.is_empty():
			var mx := float(me.x)
			var my := float(me.y)
			for key in Server._index:
				var o: Dictionary = Server._index[key]
				if int(key) == z or int(o.get("region", -1)) != int(me.get("region", -2)) or int(o.get("type", 0)) != 0:
					continue
				var gap_x := maxf(float(o.x) - (mx + float(me.w)), mx - (float(o.x) + float(o.w)))
				var gap_y := maxf(float(o.y) - (my + float(me.h)), my - (float(o.y) + float(o.h)))
				if gap_x <= 0.5 and gap_y <= 0.5:                # touching, corners too
					out.append([int(key), (float(o.x) - mx) * 8192.0, (float(o.y) - my) * 8192.0, float(o.w) * 8192.0, float(o.h) * 8192.0])
		_near[z] = out
		return out

	func _draw() -> void:
		var t_draw := Time.get_ticks_usec()
		_draw_timed()
		Perf.note("drawing: Minimap modern_hud", t_draw)


	func _draw_timed() -> void:
		var w: MapWindow = hud.ui.map_window if hud.ui else null
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.02, 0.03, 0.9))
		if w == null or w.current_zone < 0 or w.player == null:
			draw_rect(Rect2(Vector2.ZERO, size), RIM, false, 1.5)
			return
		var z := w.current_zone
		var u := w._player_units()
		var i := w._area_at(z, u)
		var mr := w.map_rect(z)
		var pic := ""
		var frac := Vector2.ZERO                           # your spot, as a fraction of the shown picture
		var to_frac: Callable
		if i >= 0:                                         # inside an area (a town, a dungeon wing): its map
			var a: Dictionary = (w._zone(z).areas as Array)[i]
			pic = String(a.get("map", ""))
			var r: Array = a.rect
			to_frac = func(uu: Vector2) -> Vector2:
				return (uu - mr.position - Vector2(float(r[0]), float(r[1]))) / Vector2(float(r[2]), float(r[3]))
		else:
			pic = String(w._zone(z).get("map", ""))
			to_frac = func(uu: Vector2) -> Vector2:
				return (uu - mr.position) / mr.size
		frac = to_frac.call(Vector2(u.x, u.y))
		var tex: Texture2D = w._texture(pic)
		var k := size.x / span                             # the picture's size on screen
		var origin := size * 0.5 - frac * k
		var mix := MapWindow.render_mix(0.6 / span) if i < 0 else 0.0
		# the zones next to this one, around it (owner 2026-11-12: "stitch map together so that minimap doesn't show black
		# at the edge of the zones"): each where it lies in the region, its painted map (and its render close in)
		if i < 0 and not w._zone(z).has("map_rect"):
			for n in _neighbours(z):
				var nr := Rect2(origin + Vector2(n[1], n[2]) / mr.size.x * k, Vector2(n[3], n[4]) / mr.size.x * k)
				if not nr.intersects(Rect2(Vector2.ZERO, size)):
					continue
				var nt: Texture2D = w._texture(String(w._zone(int(n[0])).get("map", "")))
				if nt:
					draw_texture_rect(nt, nr, false)
				var nrt: Texture2D = w.render_texture(int(n[0])) if mix > 0.0 else null
				if nrt:
					draw_texture_rect(nrt, nr, false, Color(1, 1, 1, mix))
		if tex:
			draw_texture_rect(tex, Rect2(origin, Vector2(k, k)), false)
		# the zone drawn from above over it when close in (MapWindow.render_texture), the painted map when far out
		var rt: Texture2D = w.render_texture(z) if mix > 0.0 else null
		if rt:
			draw_texture_rect(rt, Rect2(origin, Vector2(k, k)), false, Color(1, 1, 1, mix))
			w.draw_render_labels(self, z, origin, k, size.x / 0.55, mix, Rect2(Vector2.ZERO, size))
		var at := func(uu: Vector2) -> Vector2:
			return origin + (to_frac.call(uu) as Vector2) * k
		var inside := func(p: Vector2) -> bool:
			return Rect2(Vector2.ZERO, size).has_point(p)
		var edges: Array = []                              # [place, colour, is an event] past the minimap's edge
		for m in w.zone_quest_marks(z):
			var mp: Vector2 = at.call((m.at as Vector2) / 0.025)
			var col: Color = {"!": Color(1.0, 0.85, 0.15), "?": Color(0.3, 1.0, 0.35), "o": Color(1.0, 0.55, 0.1),
					"task": Color(0.8, 0.35, 1.0), "event": Color(0.35, 0.85, 1.0)}.get(String(m.kind), Color(0.95, 0.2, 0.15))
			if not inside.call(mp):
				if String(m.kind) in ["?", "step", "task"]:   # your quests' goals and hand-ins (not every giver)
					edges.append([mp, col, false])
				continue
			draw_circle(mp, 3.5, Color(0.08, 0.05, 0.0))
			draw_circle(mp, 2.5, col)
		# your gravestone (grave_mark.gd): past the rim, pointed to like a goal
		var gu: Vector2 = preload("res://game/ui/grave_mark.gd").units_in(z)
		if gu != Vector2.INF:
			var gp: Vector2 = at.call(gu)
			if inside.call(gp):
				preload("res://game/ui/grave_mark.gd").draw_stone(self, gp, 1.0)
			else:
				edges.append([gp, Color(0.88, 0.87, 0.82), false])
		for b in WorldLink.bot_dots():
			var bp: Vector2 = at.call(Vector2(b.x, b.z) / 0.025)
			if inside.call(bp):
				draw_circle(bp, 2.6, Color(0.02, 0.08, 0.02))
				draw_circle(bp, 1.8, Color(0.3, 0.95, 0.3))
		# your tracked quests' goals, numbered as the tracker (owner 2026-12-06), past the rim pinned to it
		var pin_lib = preload("res://game/quests/quest_pins.gd")
		var pin_edges: Array = []
		for pin in pin_lib.numbered():
			var lp: Vector3 = pin_lib.local(pin, z)
			if lp == Vector3.INF:
				continue
			var pp: Vector2 = at.call(Vector2(lp.x, lp.z) / 0.025)
			if inside.call(pp):
				if float(pin.r) > 0.0:                       # an area to search: its ring
					var rr: float = float(pin.r) / 0.025 / mr.size.x * k
					if rr > 10.0:
						var pc: Color = pin_lib.colour(int(pin.n))
						draw_arc(pp, rr, 0.0, TAU, 40, Color(pc.r, pc.g, pc.b, 0.6), 1.5)
				pin_lib.draw_pin(self, pp, int(pin.n), 0.8)
			else:
				pin_edges.append([pp, int(pin.n)])
		for cpn in WorldLink.companion_dots():
			var cp: Vector2 = at.call(Vector2(cpn.x, cpn.z) / 0.025)
			if inside.call(cp):
				draw_circle(cp, 3.0, Color(0.0, 0.03, 0.1))
				draw_circle(cp, 2.2, Color8(70, 150, 255))
		# your group: a triangle each in its colour, your companion a star (GroupMarks)
		for gm in preload("res://game/ui/group_marks.gd").members(get_tree()):
			var gp: Vector2 = at.call(Vector2(gm.pos.x, gm.pos.z) / 0.025)
			if inside.call(gp):
				preload("res://game/ui/group_marks.gd").draw_member(self, gp, gm)
			else:
				_member_on_rim(gp, gm)
		# your companion's idea: its star in a ring (past the edge, a pointer to it)
		var cm := preload("res://game/ui/group_marks.gd").live_mark(z, w.player.global_position)
		if not cm.is_empty():
			var cmp: Vector2 = at.call(Vector2(cm.pos.x, cm.pos.z) / 0.025)
			if inside.call(cmp):
				preload("res://game/ui/group_marks.gd").draw_mark(self, cmp)
			else:
				edges.append([cmp, preload("res://game/ui/group_marks.gd").MARK_COLOUR, false])
		for e in preload("res://game/ui/event_tracker.gd").in_zone(z):
			var ep: Vector2 = at.call(Vector2(float(e.x), float(e.y)) / 0.025)
			var st := String(e.get("state", "active"))
			var col := Color(1.0, 0.55, 0.1) if st in ["active", "next"] else (Color(0.4, 0.95, 0.35) if st == "success"
					else (Color(0.95, 0.85, 0.45) if st == "dormant" else (Color(0.35, 0.85, 1.0) if st == "giver" else Color(0.95, 0.3, 0.25))))
			var rad := maxf(5.0, float(e.get("r", 60.0)) / 0.025 / mr.size.x * k)
			if st == "giver":
				rad = 4.0
			if not inside.call(ep) and st in ["active", "next", "giver"]:   # (a giver: one waiting for you to start it)
				edges.append([ep, col, true])
			if ep.distance_to(size * 0.5) > size.x + rad:
				continue
			draw_circle(ep, rad, Color(col.r, col.g, col.b, 0.16))
			draw_arc(ep, rad, 0.0, TAU, 32, Color(col.r, col.g, col.b, 0.9), 1.5)
			if inside.call(ep):
				var pts := PackedVector2Array([ep + Vector2(0, -4), ep + Vector2(4, 0), ep + Vector2(0, 4), ep + Vector2(-4, 0)])
				draw_colored_polygon(pts, col)
		# where an event wants you (its goal: Safe, the next trail mark - owner 2026-12-19): a gold pin, or one on the rim
		for e in preload("res://game/ui/event_tracker.gd").in_zone(z):
			if not (e.get("goal") is Dictionary) or not bool(e.get("near", false)):
				continue
			var gp2: Vector2 = at.call(Vector2(float(e.goal.x), float(e.goal.y)) / 0.025)
			var gold := Color(1.0, 0.82, 0.32)
			if inside.call(gp2):
				var pin := PackedVector2Array([gp2 + Vector2(0, -7), gp2 + Vector2(5, 0), gp2 + Vector2(0, 7), gp2 + Vector2(-5, 0)])
				var rim := PackedVector2Array()
				for q in pin:
					rim.append(gp2 + (q - gp2) * 1.4)
				draw_colored_polygon(rim, Color(0.06, 0.04, 0.02, 0.9))
				draw_colored_polygon(pin, gold)
			else:
				edges.append([gp2, gold, true])
		_edge_marks(edges)
		_edge_pins(pin_edges)
		# you, in the middle
		var p := w.player as Player
		var c := size * 0.5
		if p:
			var fwd := Vector2(-sin(p.char_yaw), -cos(p.char_yaw))
			var side := Vector2(-fwd.y, fwd.x)
			var pts := PackedVector2Array([c + fwd * 7.0, c - fwd * 4.0 + side * 4.5, c - fwd * 2.0, c - fwd * 4.0 - side * 4.5])
			draw_colored_polygon(pts, Color(1.0, 0.85, 0.25))
			draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color(0.1, 0.05, 0.0), 1.0)
		draw_rect(Rect2(Vector2.ZERO, size), RIM, false, 1.5)
		for j in 3:                                        # the resize grip, top left
			var gk := 3.0 + j * 3.5
			draw_line(Vector2(1, gk), Vector2(gk, 1), Color(RIM_HI, 0.85), 1.2, true)
		text(UiArt.font(true), Vector2(size.x * 0.5 - 10, 10), "N", 8, UiArt.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER, 20)


	## A group member past the minimap's edge rides its rim in their direction, a small arrow pointing on (owner
	## 2026-11-16: "have them hug the edge of the map when they're out of range of the map, so you can see what direction
	## to go if you want to go find them").
	func _member_on_rim(p: Vector2, gm) -> void:
		var c := size * 0.5
		var d := p - c
		if d.length() < 0.001:
			return
		var half := c - Vector2(7, 7)
		var at := c + d * minf(half.x / maxf(absf(d.x), 0.001), half.y / maxf(absf(d.y), 0.001))
		var dir := d.normalized()
		var side := Vector2(-dir.y, dir.x)
		draw_colored_polygon(PackedVector2Array([at + dir * 7.0, at + dir * 3.0 + side * 3.5, at + dir * 3.0 - side * 3.5]),
				Color(0.08, 0.05, 0.0, 0.9))
		preload("res://game/ui/group_marks.gd").draw_member(self, at - dir * 1.5, gm, 0.85)


	## What lies beyond the minimap at this zoom (owner 2026-11-04: "an icon or indicator ... that alerts you to where
	## an event is if you're not able to see it at your current zoom level ... Same with quest objectives"): a glowing
	## pointer pinned to the rim in its direction, until it comes into the minimap. Events are diamonds, quest goals dots.
	func _edge_pins(pe: Array) -> void:
		var c := size * 0.5
		var half := c - Vector2(12, 12)
		for e in pe:
			var d: Vector2 = (e[0] as Vector2) - c
			if d.length() < 0.001:
				continue
			var t := minf(half.x / maxf(absf(d.x), 0.001), half.y / maxf(absf(d.y), 0.001))
			var at: Vector2 = c + d * t
			var dir := d.normalized()
			var side := Vector2(-dir.y, dir.x)
			var col: Color = preload("res://game/quests/quest_pins.gd").colour(int(e[1]))
			var tip := at + dir * 12.0
			draw_colored_polygon(PackedVector2Array([tip, at + dir * 5.0 + side * 6.0, at + dir * 5.0 - side * 6.0]), Color(0.08, 0.05, 0.0))
			draw_colored_polygon(PackedVector2Array([at + dir * 11.0, at + dir * 5.5 + side * 4.5, at + dir * 5.5 - side * 4.5]), col)
			preload("res://game/quests/quest_pins.gd").draw_pin(self, at, int(e[1]), 0.7)

	func _edge_marks(edges: Array) -> void:
		var c := size * 0.5
		var half := c - Vector2(10, 10)
		var pulse := 0.55 + 0.45 * sin(Time.get_ticks_msec() / 260.0)
		for e in edges:
			var d: Vector2 = (e[0] as Vector2) - c
			if d.length() < 0.001:
				continue
			var t := minf(half.x / maxf(absf(d.x), 0.001), half.y / maxf(absf(d.y), 0.001))
			var at: Vector2 = c + d * t
			var col: Color = e[1]
			var dir := d.normalized()
			var side := Vector2(-dir.y, dir.x)
			draw_circle(at, 11.0, Color(col.r, col.g, col.b, 0.2 * pulse))
			draw_circle(at, 7.5, Color(col.r, col.g, col.b, 0.3 * pulse))
			# the pointer: an arrowhead on the rim side, the mark itself inside it
			var tip := at + dir * 10.0
			draw_colored_polygon(PackedVector2Array([tip, at + dir * 4.0 + side * 5.0, at + dir * 4.0 - side * 5.0]), Color(0.08, 0.05, 0.0))
			draw_colored_polygon(PackedVector2Array([at + dir * 9.0, at + dir * 4.5 + side * 4.0, at + dir * 4.5 - side * 4.0]), col)
			if bool(e[2]):
				draw_colored_polygon(PackedVector2Array([at + Vector2(0, -5), at + Vector2(5, 0), at + Vector2(0, 5), at + Vector2(-5, 0)]), Color(0.08, 0.05, 0.0))
				draw_colored_polygon(PackedVector2Array([at + Vector2(0, -3.8), at + Vector2(3.8, 0), at + Vector2(0, 3.8), at + Vector2(-3.8, 0)]), col)
			else:
				draw_circle(at, 4.5, Color(0.08, 0.05, 0.0))
				draw_circle(at, 3.4, col)


## "#PET|oid,role,health,name|..." (HeroInfo.cs) -> Server.pet_retinue.
static func receive_pets(line: String) -> void:
	var out: Array = []
	for part in line.split("|", false):
		var f := part.split(",", true, 3)
		if f.size() == 4:
			out.append({"oid": int(f[0]), "role": f[1], "health": int(f[2]), "name": f[3]})
	Server.pet_retinue = out


## The pet window (owner 2026-11-04: "the new UI [doesn't have] a pet window element"): over the left quickbar - your
## pet's name, stance and health, its buffs, the commands as a row of plates (click; drag one onto a quickbar as on the
## classic window), and a commander's retinue under it - each retainer / minion with its role and health. Only while
## you have a pet; the classic pet window stays out of the way in this style.
class PetPanel extends Part:
	const W := 232.0
	const MAX_H := 150.0
	const CMDS := [["ATTACK", "attack"], ["FOLLOW", "follow"], ["STAY", "stay"], ["AGGR", "aggressive"],
			["DEF", "defensive"], ["PASS", "passive"], ["DISMISS", "release"]]
	const ROLE := {"healer": ["H", Color(0.4, 0.95, 0.45)], "melee": ["M", Color(0.95, 0.4, 0.3)],
			"caster": ["C", Color(0.45, 0.65, 1.0)], "debuffer": ["D", Color(0.8, 0.45, 1.0)],
			"archer": ["A", Color(0.95, 0.85, 0.3)], "buffer": ["B", Color(0.4, 0.9, 0.95)]}
	const BTN_Y := 30.0
	const BTN_H := 15.0
	var _hover := -1
	var _content_h := 0.0

	## The commands: a Druid's also FORM - its nature spirit's bear / wolf / wisp in turn (HibernianKits.cs: /druidform).
	func _cmds() -> Array:
		return CMDS + [["FORM", "form"]] if PlayerData.class_id() == 47 else CMDS

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		clip_contents = false

	## Only the drawn part takes the mouse (nothing at all without a pet).
	func _has_point(p: Vector2) -> bool:
		return not PlayerData.pet.is_empty() and p.x >= 0 and p.x <= W and p.y >= 0 and p.y <= _content_h

	func _btn_rect(i: int) -> Rect2:
		var bw := (W - 8.0 - (_cmds().size() - 1) * 2.0) / _cmds().size()
		return Rect2(4 + i * (bw + 2.0), BTN_Y, bw, BTN_H)

	func _btn_at(p: Vector2) -> int:
		for i in _cmds().size():
			if _btn_rect(i).has_point(p):
				return i
		return -1

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			var h := _btn_at(event.position)
			if h != _hover:
				_hover = h
				queue_redraw()
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			var i := _btn_at(event.position)
			if i >= 0:
				PlayerData.pet_command(String(_cmds()[i][1]))
				queue_redraw()
				accept_event()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_EXIT and _hover != -1:
			_hover = -1
			queue_redraw()

	## A command dragged onto a quickbar: the slot gives it, as the classic window's buttons do.
	func _get_drag_data(at: Vector2) -> Variant:
		var i := _btn_at(at)
		if i < 0:
			return null
		var prev := UiArt.button(String(_cmds()[i][0]), _btn_rect(i).size, 8)
		prev.modulate = Color(1, 1, 1, 0.8)
		set_drag_preview(prev)
		return {"kind": "petcmd", "id": String(_cmds()[i][1]), "icon": -1, "name": "PET " + String(_cmds()[i][1]).to_upper()}

	func _get_tooltip(at: Vector2) -> String:
		var i := _btn_at(at)
		return "" if i < 0 else "PET: %s (DRAG ONTO A QUICKBAR)" % String(_cmds()[i][1]).to_upper()

	func _draw() -> void:
		var t_draw := Time.get_ticks_usec()
		_draw_timed()
		Perf.note("drawing: PetPanel modern_hud", t_draw)


	func _draw_timed() -> void:
		var pd: Dictionary = PlayerData.pet
		if pd.is_empty():
			_content_h = 0.0
			return
		var f := UiArt.font(true)
		var thin := UiArt.font(false)
		var fx: Array = Server.pet_effects_list() if Server.active else []
		var subs: Array = Server.pet_retinue if Server.active else []
		var h := BTN_Y + BTN_H + 4.0 + (17.0 if not fx.is_empty() else 0.0) + (subs.size() * 15.0 + 4.0 if not subs.is_empty() else 0.0)
		_content_h = h
		draw_rect(Rect2(0, 0, W, h), Color(0.02, 0.02, 0.03, 0.66))
		draw_rect(Rect2(0, 0, W, h), Color(0.55, 0.45, 0.25, 0.75), false, 1.0)
		var mode := String(pd.get("mode", "defensive"))
		text(f, Vector2(6, 12), QuestLog._fit(f, String(pd.get("name", "")).to_upper(), 9, W - 90), 9, UiArt.GOLD_HI)
		text(thin, Vector2(W - 86, 12), mode.to_upper(), 7, UiArt.DIM, HORIZONTAL_ALIGNMENT_RIGHT, 80)
		var hp := clampf(float(pd.get("health", 1.0)), 0.0, 1.0)
		var hb := Rect2(6, 17, W - 12, 7)
		draw_rect(hb, RED_DARK)
		draw_rect(Rect2(hb.position, Vector2(hb.size.x * hp, hb.size.y)), RED)
		draw_rect(hb, Color(0, 0, 0, 0.6), false, 1.0)
		text(thin, Vector2(hb.position.x, hb.position.y + 6.5), "%d%%" % roundi(hp * 100.0), 6, UiArt.CREAM, HORIZONTAL_ALIGNMENT_CENTER, hb.size.x)
		for i in _cmds().size():
			var r := _btn_rect(i)
			var on := String(_cmds()[i][1]) == mode
			draw_rect(r, Color(0.16, 0.13, 0.09, 0.95) if i == _hover else STONE)
			draw_rect(r, RIM_HI if on or i == _hover else RIM, false, 1.0)
			text(f, Vector2(r.position.x, r.position.y + 10.5), String(_cmds()[i][0]), 7, UiArt.GOLD_HI if on else UiArt.CREAM,
					HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		var y := BTN_Y + BTN_H + 4.0
		if not fx.is_empty():
			var x := 6.0
			for e in fx.slice(0, 12):
				var tex: Texture2D = ItemDb.icon(int(e.icon))
				if tex:
					draw_texture_rect(tex, Rect2(x, y, 14, 14), false)
				draw_rect(Rect2(x, y, 14, 14), Color(0, 0, 0, 0.7), false, 1.0)
				x += 16.0
			y += 17.0
		if not subs.is_empty():
			draw_line(Vector2(6, y), Vector2(W - 6, y), Color(0.55, 0.45, 0.25, 0.45), 1.0)
			y += 3.0
			for sp in subs:
				var role: Array = ROLE.get(String(sp.role), ["?", UiArt.CREAM])
				var dead := int(sp.health) < 0
				var c := Vector2(13, y + 6.5)
				draw_circle(c, 6.0, Color(0, 0, 0, 0.7))
				draw_arc(c, 6.0, 0, TAU, 20, role[1], 1.2)
				text(f, Vector2(7, y + 10), String(role[0]), 8, role[1], HORIZONTAL_ALIGNMENT_CENTER, 12)
				text(thin, Vector2(24, y + 10), QuestLog._fit(thin, String(sp.name), 8, 100), 8, UiArt.DIM if dead else UiArt.CREAM)
				var sb := Rect2(128, y + 4, W - 134, 5)
				draw_rect(sb, RED_DARK)
				if not dead:
					var k := clampf(int(sp.health) / 100.0, 0.0, 1.0)
					draw_rect(Rect2(sb.position, Vector2(sb.size.x * k, sb.size.y)), RED if k > 0.35 else Color(1.0, 0.3, 0.1))
				y += 15.0


## The loot feed (owner 2026-11-04, after ESO's LootDrop Reborn: "loot that you pick up appears on a scrolling, and
## then disappearing graphic on the side of the screen ... the icon of the item, the name, the quality, and the sell
## value ... bordered by the color the item cons to you ... money, trash, and other currency drops"): over the minimap,
## the newest row at the bottom pushing the older ones up; each slides in, stays a while and fades. The same item
## again while its row is still up adds to its count. Fed by the server's "#LOOT|" lines (LootFeed.cs).
class LootFeed extends Part:
	const W := 250.0
	const ROW := 31.0
	const MAX_ROWS := 8
	const LIFE := 7.0
	const COIN_COLS := [Color(0.75, 0.85, 1.0), Color(0.85, 0.9, 0.95), Color(1.0, 0.82, 0.3), Color(0.8, 0.8, 0.82),
			Color(0.85, 0.5, 0.3)]
	var rows: Array = []                                 # [{kind, name, count, icon, quality, value, con, t, y}]
	## Its look (UI SETTINGS: LOOT FEED - owner 2026-12-06: "make sure they're included into the looks so they look like
	## they belong"): each row a slip of the style's sheet - parchment in ink, carved stone with its gold, dark glass.
	var _st := "simple"
	var _st_at := -10.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func paper_on() -> bool:
		return _st == "parchment"

	## A row's slip in the feed's style, `a` its fade, `edge` the colour the item cons.
	func _slip(r: Rect2, edge: Color, a: float) -> void:
		a *= UiOpacity.value("loot")
		match _st:
			"parchment":
				draw_rect(r, Color(0.86, 0.77, 0.58, 0.95 * a))
				draw_rect(Rect2(r.position, Vector2(r.size.x, 2)), Color(1.0, 0.95, 0.8, 0.5 * a))
				draw_rect(Rect2(r.position + Vector2(0, r.size.y - 2), Vector2(r.size.x, 2)), Color(0.45, 0.3, 0.15, 0.35 * a))
				draw_rect(r, Color(0.42, 0.27, 0.12, 0.85 * a), false, 1.0)
				draw_rect(Rect2(r.position, Vector2(4, r.size.y)), Color(edge.darkened(0.25), 0.95 * a))
			"stone":
				draw_rect(r, Color(0.15, 0.15, 0.16, 0.95 * a))
				draw_rect(Rect2(r.position, Vector2(r.size.x, 1.5)), Color(1, 1, 1, 0.14 * a))
				draw_rect(Rect2(r.position + Vector2(0, r.size.y - 1.5), Vector2(r.size.x, 1.5)), Color(0, 0, 0, 0.45 * a))
				draw_rect(r.grow(-2.5), Color(0.78, 0.62, 0.3, 0.35 * a), false, 1.0)       # (its gold inlay)
				draw_rect(r, Color(0.05, 0.05, 0.05, 0.9 * a), false, 1.0)
				draw_rect(Rect2(r.position, Vector2(3, r.size.y)), Color(edge, 0.95 * a))
			_:
				draw_rect(r, Color(0.03, 0.03, 0.035, 0.72 * a))
				draw_rect(Rect2(r.position, Vector2(3, r.size.y)), Color(edge, 0.95 * a))
				draw_rect(r, Color(edge.r, edge.g, edge.b, 0.55 * a), false, 1.0)

	## One "#LOOT|" line (after the prefix): "i|count|model|quality|value|level|con|kind|name" or "m|copper".
	func receive(line: String) -> void:
		var f := line.split("|", true, 8)
		var now := Time.get_ticks_msec() / 1000.0
		var r := {}
		if f.size() >= 2 and f[0] == "m":
			r = {"kind": "money", "name": "", "count": 1, "icon": 0, "quality": 0, "value": int(f[1]), "con": -99}
		elif f.size() >= 9 and f[0] == "i":
			r = {"kind": f[7], "name": f[8], "count": int(f[1]), "icon": Server.item_icon(int(f[2])), "quality": int(f[3]),
					"value": int(f[4]), "con": int(f[6])}
		else:
			return
		for o in rows:                                     # the same thing again while its row is up: one row
			if String(o.kind) == String(r.kind) and String(o.name) == String(r.name) and now - float(o.t) < LIFE - 1.0:
				o.count = int(o.count) + int(r.count)
				o.value = int(o.value) + int(r.value)
				o.t = now
				o.bump = now
				return
		r.t = now
		r.bump = now
		r.y = size.y
		rows.append(r)
		while rows.size() > MAX_ROWS:
			rows.pop_front()

	func _process(delta: float) -> void:
		if rows.is_empty():
			return
		var now := Time.get_ticks_msec() / 1000.0
		rows = rows.filter(func(o): return now - float(o.t) < LIFE)
		for i in rows.size():                              # the newest at the bottom, the others eased up into place
			var want := size.y - (rows.size() - i) * ROW
			rows[i].y = lerpf(float(rows[i].y), want, clampf(delta * 12.0, 0.0, 1.0))
		queue_redraw()

	func _draw() -> void:
		var t_draw := Time.get_ticks_usec()
		_draw_timed()
		Perf.note("drawing: LootFeed modern_hud", t_draw)


	func _draw_timed() -> void:
		var now := Time.get_ticks_msec() / 1000.0
		if now - _st_at > 1.0:
			_st_at = now
			_st = UiSkin.style_of("loot")
		var f := UiArt.font(true)
		var thin := UiArt.font(false)
		for o in rows:
			var age := now - float(o.t)
			var a := clampf((LIFE - age) / 1.2, 0.0, 1.0)  # the last second and a bit: fading
			var slide := clampf((now - float(o.get("bump", o.t))) / 0.22, 0.0, 1.0)
			var x := (1.0 - ease(slide, 0.4)) * 40.0
			var y := float(o.y)
			var con := int(o.con)
			var edge: Color = ItemTooltip.CON.get(con, RIM) if con > -10 else Color(1.0, 0.82, 0.3)
			if String(o.kind) == "trash":
				edge = ItemTooltip.CON[-3]
			var r := Rect2(x, y + 1, W - x, ROW - 3)
			_slip(r, edge, a)
			var ic := Rect2(x + 7, y + 3, 24, 24)
			if String(o.kind) == "money":
				draw_circle(ic.get_center(), 9.0, Color(0.35, 0.22, 0.05, a))
				draw_circle(ic.get_center(), 7.5, Color(1.0, 0.8, 0.3, a))
				draw_circle(ic.get_center() + Vector2(-2, -2), 3.0, Color(1.0, 0.95, 0.7, 0.8 * a))
			else:
				var tex: Texture2D = ItemDb.icon(int(o.icon)) if int(o.icon) > 0 else null
				draw_rect(ic.grow(1), Color(0.0, 0.0, 0.0, 0.8 * a))
				if tex:
					draw_texture_rect(tex, ic, false, Color(1, 1, 1, a))
				draw_rect(ic.grow(1), Color(edge, a), false, 2.0)
			var tx := x + 38
			if String(o.kind) == "money":
				text(f, Vector2(tx, y + 19), "COINS", 9, Color(UiArt.DIM, a))
				_coins(f, W - 6, y + 19, int(o.value), a)
				continue
			var nm := ("%dx " % int(o.count) if int(o.count) > 1 else "") + String(o.name)
			var name_col: Color = Color(edge.darkened(0.45) if _st == "parchment" else edge, a) if String(o.kind) == "item" else (Color(1.0, 0.85, 0.45, a) if String(o.kind) == "currency" else Color(0.75, 0.73, 0.7, a))
			text(f, Vector2(tx, y + 13), QuestLog._fit(f, nm, 9, W - tx - 8), 9, name_col)
			var sub := "CURRENCY" if String(o.kind) == "currency" else ("JUNK" if String(o.kind) == "trash" else ("QUA %d%%" % int(o.quality) if int(o.quality) > 0 else ""))
			text(thin, Vector2(tx, y + 25), sub, 7, Color(UiArt.DIM, a))
			if int(o.value) > 0:
				_coins(thin, W - 6, y + 25, int(o.value), a, 8)

	## Copper as "1g 2s 30c", right-aligned at x, each coin in its colour.
	func _coins(f: Font, right: float, y: float, copper: int, a: float, fs := 9) -> void:
		var parts: Array = []
		var m := copper / (100 * 100 * 1000 * 1000)
		var p := (copper / (100 * 100 * 1000)) % 1000
		var g := (copper / 10000) % 1000
		var sv := (copper / 100) % 100
		var c := copper % 100
		var vals := [m, p, g, sv, c]
		var tags := ["m", "p", "g", "s", "c"]
		for i in 5:
			if int(vals[i]) > 0 or (i == 4 and parts.is_empty()):
				parts.append([str(vals[i]) + tags[i], COIN_COLS[i]])
		var xx := right
		for i in range(parts.size() - 1, -1, -1):
			var w := f.get_string_size(String(parts[i][0]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			xx -= w
			text(f, Vector2(xx, y), String(parts[i][0]), fs, Color(parts[i][1], a))
			xx -= 4.0


## The menu bar (top left, no backing - GW2's): the sheets' orbs as the client paints them on control.bmp (character,
## skills, styles, spells, group), then drawn orbs in the same gold for the bags, quests, map and options. Hover: its
## name and key; lit while its window is open.
class HudMenu extends Part:
	const ICON := 24.0
	const GAP := 4.0
	# [id, name, key action, control.bmp tab index or -1]
	# (owner 2026-11-03: the Hero panel takes the character, skills, styles and spells sheets - HERO and SKILLS)
	const ITEMS := [["hero", "HERO", "show_stats", 0], ["skills", "SKILLS", "show_skills", 2],
			["group", "GROUP", "show_group", 5], ["bags", "INVENTORY", "show_inventory", -1],
			["quests", "QUEST JOURNAL", "show_journal", -1], ["map", "MAP", "show_map", -1], ["options", "OPTIONS", "", -1]]
	const TAB_X := [13, 41, 70, 98, 126, 154]
	var _hover := -1

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		tooltip_text = "MENU"

	func _index_at(p: Vector2) -> int:
		var i := int(p.x / (ICON + GAP))
		return i if i >= 0 and i < ITEMS.size() and p.x - i * (ICON + GAP) <= ICON and p.y >= 0 and p.y <= ICON else -1

	func _get_tooltip(at: Vector2) -> String:
		var i := _index_at(at)
		if i < 0:
			return ""
		var key := Keybinds.text(String(ITEMS[i][2])) if String(ITEMS[i][2]) != "" else "ESC"
		return String(ITEMS[i][1]) + ("  (%s)" % key if key != "" else "")

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			var i := _index_at(event.position)
			if i != _hover:
				_hover = i
				queue_redraw()
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			var i := _index_at(event.position)
			if i >= 0:
				open(String(ITEMS[i][0]))
				accept_event()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_EXIT and _hover != -1:
			_hover = -1
			queue_redraw()

	func open(id: String) -> void:
		var ui: GameUI = hud.ui
		match id:
			"bags":
				ui.toggle_bags()
			"quests":
				ui.journal.toggle_window()
			"map":
				ui.map_window.player = ui.player
				ui.map_window.toggle_window()
			"options":
				ui.options.toggle_window()
			"hero":
				ui.open_hero("equipment")
			"skills":
				ui.open_hero("skills")
			_:
				ui.show_sheet(id)

	func _is_open(id: String) -> bool:
		var ui: GameUI = hud.ui
		match id:
			"bags":
				return ui.bags != null and ui.bags.visible
			"quests":
				return ui.journal.visible
			"map":
				return ui.map_window.visible
			"options":
				return ui.options.visible
			"hero":
				return ui.hero != null and ui.hero.visible and ui.hero.page == "equipment"
			"skills":
				return ui.hero != null and ui.hero.visible and ui.hero.page == "skills"
		return ui.right_panel.visible and ui.sheet_tab == id

	func _draw() -> void:
		var t_draw := Time.get_ticks_usec()
		_draw_timed()
		Perf.note("drawing: HudMenu modern_hud", t_draw)


	func _draw_timed() -> void:
		for i in ITEMS.size():
			var r := Rect2(i * (ICON + GAP), 0, ICON, ICON)
			_orb(r.get_center(), ICON * 0.46, String(ITEMS[i][0]), i == _hover, _is_open(String(ITEMS[i][0])))

	## A button of ours (owner 2026-12-04: none of the old art - the control.bmp orbs are gone): an inked ring on the
	## parchment strip with the glyph drawn in it - red under the pointer, deep gold while its window is open.
	func _orb(c: Vector2, rad: float, id: String, hover: bool, lit := false) -> void:
		var ink := PSkin.INK
		var bg := Color(0.93, 0.85, 0.66) if not lit else Color(0.98, 0.88, 0.58)
		draw_circle(c, rad + 1.0, Color(ink, 0.65))
		draw_circle(c, rad, bg)
		draw_arc(c, rad - 2.0, 0.0, TAU, 28, Color(ink, 0.25), 1.0, true)
		var g := PSkin.LINK if hover else (Color(0.55, 0.36, 0.05) if lit else ink)
		var paper := bg
		var k := rad * 0.55
		match id:
			"hero":                                          # a helm: a dome with a nasal and a brim
				draw_circle(c + Vector2(0, -k * 0.1), k * 0.75, g)
				draw_rect(Rect2(c + Vector2(-k * 0.75, -k * 0.1), Vector2(k * 1.5, k * 0.7)), g)
				draw_rect(Rect2(c + Vector2(-k * 0.55, k * 0.05), Vector2(k * 0.4, k * 0.25)), paper)
				draw_rect(Rect2(c + Vector2(k * 0.15, k * 0.05), Vector2(k * 0.4, k * 0.25)), paper)
				draw_line(c + Vector2(-k * 0.95, k * 0.62), c + Vector2(k * 0.95, k * 0.62), g, 1.6)
			"skills":                                        # an open book
				draw_colored_polygon(PackedVector2Array([c + Vector2(-k, -k * 0.7), c + Vector2(-k * 0.05, -k * 0.5),
						c + Vector2(-k * 0.05, k * 0.8), c + Vector2(-k, k * 0.6)]), g)
				draw_colored_polygon(PackedVector2Array([c + Vector2(k, -k * 0.7), c + Vector2(k * 0.05, -k * 0.5),
						c + Vector2(k * 0.05, k * 0.8), c + Vector2(k, k * 0.6)]), g)
				for j in 2:
					var y := -k * 0.15 + j * k * 0.35
					draw_line(c + Vector2(-k * 0.8, y), c + Vector2(-k * 0.25, y + k * 0.08), paper, 1.0)
					draw_line(c + Vector2(k * 0.8, y), c + Vector2(k * 0.25, y + k * 0.08), paper, 1.0)
			"group":                                         # two heads and shoulders
				for dx in [-0.45, 0.45]:
					draw_circle(c + Vector2(k * dx, -k * 0.35), k * 0.32, g)
					draw_colored_polygon(PackedVector2Array([c + Vector2(k * (dx - 0.5), k * 0.8), c + Vector2(k * (dx - 0.35), k * 0.15),
							c + Vector2(k * (dx + 0.35), k * 0.15), c + Vector2(k * (dx + 0.5), k * 0.8)]), g)
			"bags":                                          # a pouch: a round sack with a tied neck
				draw_circle(c + Vector2(0, k * 0.25), k * 0.8, g)
				draw_rect(Rect2(c + Vector2(-k * 0.35, -k * 0.85), Vector2(k * 0.7, k * 0.45)), g)
				draw_line(c + Vector2(-k * 0.5, -k * 0.4), c + Vector2(k * 0.5, -k * 0.4), paper, 1.2)
			"quests":                                        # a scroll
				draw_rect(Rect2(c + Vector2(-k * 0.6, -k * 0.8), Vector2(k * 1.2, k * 1.6)), g)
				for j in 3:
					var y := -k * 0.4 + j * k * 0.4
					draw_line(c + Vector2(-k * 0.35, y), c + Vector2(k * 0.35, y), paper, 1.0)
				draw_circle(c + Vector2(0, -k * 0.85), k * 0.3, g)
				draw_circle(c + Vector2(0, k * 0.85), k * 0.3, g)
			"map":                                           # a folded map
				var pts := PackedVector2Array([c + Vector2(-k, -k * 0.7), c + Vector2(-k * 0.33, -k * 0.9), c + Vector2(k * 0.33, -k * 0.7),
						c + Vector2(k, -k * 0.9), c + Vector2(k, k * 0.7), c + Vector2(k * 0.33, k * 0.9), c + Vector2(-k * 0.33, k * 0.7),
						c + Vector2(-k, k * 0.9)])
				draw_colored_polygon(pts, g)
				draw_line(c + Vector2(-k * 0.33, -k * 0.9), c + Vector2(-k * 0.33, k * 0.7), paper, 1.0)
				draw_line(c + Vector2(k * 0.33, -k * 0.7), c + Vector2(k * 0.33, k * 0.9), paper, 1.0)
			"options":                                       # a cog
				for j in 8:
					var a := j * TAU / 8.0
					draw_line(c + Vector2(cos(a), sin(a)) * k * 0.6, c + Vector2(cos(a), sin(a)) * k * 1.05, g, 2.2)
				draw_circle(c, k * 0.7, g)
				draw_circle(c, k * 0.3, paper)
