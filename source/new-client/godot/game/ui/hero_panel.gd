extends ClassicWindow
## The Hero panel (owner 2026-11-03: "a GW2 inspired character panel that will have tabs on the left"): the modern
## style's one window for your character, in place of the classic sheets (docs/MODERN_UI.md). The menu bar's HERO and
## SKILLS orbs (and the character / skills / styles / spells keys) open it. Down the left, its pages:
##   EQUIPMENT - your figure with what you wear around it (the paper doll), the backpack beside it and your stats always
##     on the right, so they change as you put things on. Click a slot and the backpack shows only what fits there
##     (a caster's two-handed slot: the staves); click an item then to wear it there, or drag it.
##   SKILLS > SPECIALIZATION / REALM SKILLS - your specializations and abilities on the left, a copy of your quickbars
##     over the training list (train anywhere: spend points, TRAIN), and on the right the spellbook: everything the
##     chosen specialization will teach, in level order - what you know in full colour (drag it onto a bar), what
##     you don't yet greyed with the level that teaches it (HeroInfo.cs "/book").
##   STYLE > LOOK (owner 2026-11-30: GW2's wardrobe, "a main category in the side panel under Equipment ... separate so
##     you don't accidentally end up in the equipment window when you're trying to transmog"): the figure with the
##     slots that show; pick one and the looks you've unlocked that fit it are listed - click one to wear it (free; the
##     item keeps its stats), or the item's own look. Beside the slots: hide the helm, hide the cloak, its hood, and
##     each weapon hidden while sheathed (CharacterStyle.cs, /style).
##   ACHIEVEMENTS (owner 2026-11-30: "events, quests, killing certain named monsters, RvR/PvP achievements ... Not all
##     have to be dye rewards. Some will just give points"): your points, the categories down the left, and each
##     achievement in the one picked - its progress, its points and its reward (a dye for good, a title). Click an
##     earned one with a title to wear it (Achievements.cs, /achievements).

const SIZE := Vector2(860, 480)
const NAV_W := 132.0
const Parch := preload("res://game/ui/parchment_skin.gd")   # (the storybook look: pen / fill / shade)
const HEAD_H := 30.0
const PAD := 8.0
const COL1 := Vector2(NAV_W + 12.0, 196.0)       # x, width: the backpack / specializations column
const COL2 := Vector2(NAV_W + 216.0, 286.0)      # the doll / training column
const PadAssignScript := preload("res://game/input/pad_assign.gd")
const HotLook := preload("res://game/ui/hotbar_look.gd")
const COL3 := Vector2(NAV_W + 512.0, 206.0)      # the stats / spellbook column
const ModernBags := preload("res://game/ui/modern_bags.gd")
const PAGES := [["equipment", "EQUIPMENT", 0], ["ecomp", "Companion", 1], ["style", "STYLE", 0], ["look", "Look", 1], ["dye", "Dye", 1],
		["mount", "Mounts", 1], ["scomp", "Companion", 1], ["skills", "SKILLS", 0],
		["spec", "Specialization", 1], ["realm", "Realm Skills", 1], ["ach", "ACHIEVEMENTS", 0]]
const STYLE_LEFT := [21, 26, 25, 28, 22]                    # helm, cloak, torso, arms, hands
const STYLE_RIGHT := [27, 23]                                # legs, feet
const DOLL_LEFT := [21, 26, 29, 25, 28, 22, 24, 33, 35]      # helm, cloak, neck, torso, arms, hands, jewel, L wrist, L ring
const DOLL_RIGHT := [27, 23, 32, 34, 36, 37]                 # legs, feet, waist, R wrist, R ring, mythical
const DOLL_WEAPONS := [10, 11, 12, 13]

var ui: GameUI
var page := "equipment"
var _sub := "spec"                                # the skills page's centre: "spec" / "realm"
var _style_sub := "look"                          # the style page's: "look" (dyes and mounts to come)
var style_slot := 25                              # the slot the look list is for
var _look_list: VBoxContainer
var _look_head: Label
var _toggles := {}                                # "helm" / "cloak" / "hood" / "sheath10".. -> its button
var armed_dye := -1                               # the Dye page: the swatch picked (-1 none, 0 undyed)
var comp_slot := -1                               # EQUIPMENT > Companion: its slot picked (your bags show what fits)
var _comp_info: RichTextLabel
var _mount_list: VBoxContainer
var _mount_info: RichTextLabel
var _take_btn: Button
var _swatches: VBoxContainer
var _swatch_list: Array = []
var _dye_info: RichTextLabel
var ach_cat := "All"                               # the ACHIEVEMENTS page's category
var _ach_list: VBoxContainer
var _ach_cats: VBoxContainer
var _ach_head: Label
var _ach_sum: RichTextLabel
var _doll: Control
var _nav: Control
var _title: Label
var _who: Label
var _body: Control
var filter_slot := -1                             # the equipment slot picked (the backpack shows what fits it)
var _cells: Array = []
var _slots: Array = []
var _filter_label: Label
var _grid: GridContainer
var _stats: RichTextLabel
var _book_spec := -1                              # the spellbook's specialization (its trainable index)
var _train_sel := -1                              # the training list's pick (spec index / realm skill index)
var _book_list: VBoxContainer
var _book_head: Label
var _book_sub: Label
var _train_rows: VBoxContainer
var _train_head: Label
var _train_pts: Label
var _left_specs: VBoxContainer
var _left_abil: VBoxContainer
var _bars: Array = []
var _pending_book := false
const ABIL_SECTIONS := [["active", "ACTIVE ABILITIES", "WHAT YOU USE: DRAG ONTO A HOTBAR, DOUBLE-CLICK TO USE"],
		["group", "GROUP ABILITIES", "YOUR GROUP'S ORDERS: THE WHEEL (HOLD ITS BUTTON, POINT, LET GO) AND EACH ORDER ON ITS OWN"],
		["passive", "PASSIVE ABILITIES", "WHAT YOU SIMPLY HAVE: WEAPONRY, ARMOR, EVADE, SAFE FALL ..."]]
var _abil_open := "active"
var _abil_h := 0.0
var _abil_heads := {}
var _abil_lists := {}


## A section's heading clicked: it opens and the others close (clicked open: it closes).
func _open_abil(key: String) -> void:
	_abil_open = "" if _abil_open == key else key
	_abil_layout()


func _abil_layout() -> void:
	var w := COL1.y
	var y := 3.0
	var list_h := _abil_h - ABIL_SECTIONS.size() * 21.0 - 8.0
	for sec in ABIL_SECTIONS:
		var key := String(sec[0])
		var b: Button = _abil_heads.get(key)
		var list: VBoxContainer = _abil_lists.get(key)
		if b == null or not is_instance_valid(b):
			return
		var open := key == _abil_open
		var n := list.get_child_count() if list else 0
		b.text = "%s %s%s" % ["-" if open else "+", String(sec[1]), "  (%d)" % n if n > 0 else ""]
		b.add_theme_color_override("font_color", UiArt.GOLD_HI if open else UiArt.CREAM)
		b.position = Vector2(4, y)
		b.size = Vector2(w - 8, 18)
		y += 21.0
		var sc := list.get_parent() as Control
		sc.visible = open
		if open:
			sc.position = Vector2(4, y)
			sc.size = Vector2(w - 6, list_h)
			y += list_h + 2.0


func build() -> void:
	closable = true
	var crest := Crest.new()
	crest.position = Vector2(6, 2)
	crest.size = Vector2(28, 28)
	add_child(crest)
	# who you are, where it said HERO (owner 2026-11-09: "<First name> <Last name>, the Level <level> <class>")
	_who = UiArt.label("", 13, UiArt.GOLD_HI)
	_who.position = Vector2(40, 7)
	_who.size = Vector2(440, 20)
	_who.clip_text = true
	add_child(_who)
	_title = UiArt.label("", 9, UiArt.CREAM)                # the page's name, right of it
	_title.position = Vector2(SIZE.x - 34 - 330, 10)
	_title.size = Vector2(330, 14)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_title)
	var x := UiArt.button("X", Vector2(16, 14), 8)
	x.position = Vector2(SIZE.x - 24, 7)
	x.pressed.connect(hide_window)
	add_child(x)
	_nav = Nav.new()
	_nav.panel = self
	_nav.position = Vector2(PAD, HEAD_H + 6)
	_nav.size = Vector2(NAV_W - PAD, SIZE.y - HEAD_H - 14)
	add_child(_nav)
	_body = Control.new()
	_body.position = Vector2.ZERO
	_body.size = SIZE
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_body)
	PlayerData.inventory_changed.connect(_inventory_changed)
	PlayerData.changed.connect(_stats_changed)
	Server.style_changed.connect(_style_changed)
	tree_exiting.connect(func(): Server.style_changed.disconnect(_style_changed))
	Server.achievements_changed.connect(_ach_changed)
	tree_exiting.connect(func(): Server.achievements_changed.disconnect(_ach_changed))
	PlayerData.respecs_changed.connect(_show_respec)
	tree_exiting.connect(func(): PlayerData.respecs_changed.disconnect(_show_respec))
	if Server.active:
		Server.book_changed.connect(_book_changed)
		Server.trainer_changed.connect(_trainer_changed)
		Server.skills_changed.connect(_skills_changed)
	tree_exiting.connect(func():
		PlayerData.inventory_changed.disconnect(_inventory_changed)
		PlayerData.changed.disconnect(_stats_changed)
		if Server.active:
			Server.book_changed.disconnect(_book_changed)
			Server.trainer_changed.disconnect(_trainer_changed)
			Server.skills_changed.disconnect(_skills_changed))
	show_page("equipment")


## Open on a page ("equipment", "skills"); the same page again closes it.
func open_page(p: String) -> void:
	if visible and page == p:
		hide_window()
		return
	show_page(p)
	show_window()


func show_page(p: String) -> void:
	if p == "spec" or p == "realm":
		_sub = p
		p = "skills"
	if p == "look" or p == "dye" or p == "scomp" or p == "mount":
		_style_sub = p
		p = "style"
	page = p
	for c in _body.get_children():
		c.queue_free()
	_cells.clear()
	_slots.clear()
	_bars.clear()
	_stats = null
	_book_list = null
	_train_rows = null
	_look_list = null
	_swatches = null
	_dye_info = null
	_comp_info = null
	_take_btn = null
	_mount_list = null
	_mount_info = null
	_ach_list = null
	_ach_cats = null
	_ach_head = null
	_ach_sum = null
	_doll = null
	armed_dye = -1
	_toggles.clear()
	match page:
		"equipment":
			_title.text = "EQUIPMENT   [%s]" % Keybinds.text("show_stats")
			_build_equipment()
		"style":
			_title.text = "STYLE  -  %s" % {"scomp": "COMPANION", "mount": "MOUNTS"}.get(_style_sub, _style_sub.to_upper())
			if _style_sub == "mount":
				_build_mounts()
			else:
				_build_style()
		"ecomp":
			_title.text = "EQUIPMENT  -  COMPANION"
			_build_comp_equipment()
		"skills":
			_title.text = "SKILLS  -  %s   [%s]" % ["SPECIALIZATION" if _sub == "spec" else "REALM SKILLS", Keybinds.text("show_skills")]
			_build_skills()
		"ach":
			_title.text = "ACHIEVEMENTS"
			_build_achievements()
	_nav.queue_redraw()


func show_window() -> void:
	super.show_window()
	_refresh_who()
	if page == "skills":
		_ask_server()
	elif page == "style" and Server.active:
		Server.command("/style")
	elif page == "ach" and Server.active:
		Server.command("/achievements")
	_refresh_all()


# ---------------------------------------------------------------- pieces

static func _panel_style(alpha := 0.55) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.03, 0.03, 0.035, alpha)
	s.border_color = Color(0.45, 0.37, 0.22, 0.8)
	s.set_border_width_all(1)
	return s


## A framed column with its heading; returns the inner area's top.
func _column(x: float, w: float, y: float, h: float, heading: String, right := "") -> Panel:
	var p := Panel.new()
	p.add_theme_stylebox_override("panel", _panel_style())
	p.position = Vector2(x, y)
	p.size = Vector2(w, h)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.add_child(p)
	if heading != "":
		var band := ColorRect.new()
		band.color = Color(0.2, 0.16, 0.09, 0.85)
		band.position = Vector2(1, 1)
		band.size = Vector2(w - 2, 16)
		band.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_child(band)
		var l := UiArt.label(heading, 9, UiArt.GOLD_HI)
		l.position = Vector2(6, 2)
		l.size = Vector2(w - 60, 14)
		p.add_child(l)
		if right != "":
			var r := UiArt.label(right, 8, UiArt.DIM)
			r.position = Vector2(w - 86, 3)
			r.size = Vector2(80, 14)
			r.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			r.name = "Right"
			p.add_child(r)
	return p


func _scroll_list(parent: Control, r: Rect2) -> VBoxContainer:
	var sc := ScrollContainer.new()
	sc.position = r.position
	sc.size = r.size
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UiArt.themed(sc)
	parent.add_child(sc)
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(r.size.x - 10, 0)
	v.add_theme_constant_override("separation", 1)
	sc.add_child(v)
	return v


# ---------------------------------------------------------------- EQUIPMENT

func _build_equipment() -> void:
	var top := HEAD_H + 6
	var h := SIZE.y - top - 10
	# the backpack, filtered by the picked slot
	var bp := _column(COL1.x, COL1.y, top, h, "INVENTORY")
	_filter_label = UiArt.label("", 8, UiArt.CREAM)
	_filter_label.position = Vector2(6, 20)
	_filter_label.size = Vector2(COL1.y - 60, 12)
	_filter_label.clip_text = true
	bp.add_child(_filter_label)
	var all := UiArt.button("ALL", Vector2(40, 13), 7)
	all.position = Vector2(COL1.y - 46, 19)
	all.pressed.connect(func(): pick_slot(-1))
	bp.add_child(all)
	var sc := ScrollContainer.new()
	sc.position = Vector2(4, 36)
	sc.size = Vector2(COL1.y - 6, h - 40)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UiArt.themed(sc)
	bp.add_child(sc)
	_grid = GridContainer.new()
	_grid.columns = 5
	_grid.add_theme_constant_override("h_separation", 6)
	_grid.add_theme_constant_override("v_separation", 6)
	sc.add_child(_grid)
	for i in PlayerData.SACK * 5 + PlayerData.MAX_EXTRA:        # (the bought places too: Backpack.cs)
		var c := HeroCell.new()
		c.panel = self
		c.custom_minimum_size = Vector2(30, 30)
		_grid.add_child(c)
		_cells.append(c)
	# the doll: slots down both sides, the figure between, the weapons under it
	var dp := _column(COL2.x, COL2.y, top, h, "")
	var doll := InventorySheet.DollView.new()
	doll.position = Vector2(50, 10)
	doll.size = Vector2(COL2.y - 100, h - 74)
	dp.add_child(doll)
	doll.build()
	var cell := 34.0
	var gap := (h - 74.0 - DOLL_LEFT.size() * cell) / maxf(1.0, DOLL_LEFT.size() - 1) + cell
	for i in DOLL_LEFT.size():
		_slot(dp, int(DOLL_LEFT[i]), Vector2(8, 10 + i * gap), cell)
	for i in DOLL_RIGHT.size():
		_slot(dp, int(DOLL_RIGHT[i]), Vector2(COL2.y - 8 - cell, 10 + i * gap), cell)
	var wx := (COL2.y - 4 * (cell + 18)) * 0.5
	for i in DOLL_WEAPONS.size():
		_slot(dp, int(DOLL_WEAPONS[i]), Vector2(wx + i * (cell + 18) + 9, h - cell - 18), cell)
		var cap := UiArt.label(["MAIN", "OFF", "TWO-HAND", "RANGED"][i], 7, UiArt.DIM)
		cap.position = Vector2(wx + i * (cell + 18) - 2, h - 16)
		cap.size = Vector2(cell + 22, 10)
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		dp.add_child(cap)
	# the stats, always beside the doll
	var st := _column(COL3.x, COL3.y, top, h, "ATTRIBUTES")
	_stats = RichTextLabel.new()
	_stats.bbcode_enabled = true
	_stats.scroll_active = true
	_stats.position = Vector2(6, 20)
	_stats.size = Vector2(COL3.y - 10, h - 24)
	_stats.add_theme_font_override("normal_font", UiArt.font(true))
	_stats.add_theme_font_size_override("normal_font_size", 9)
	_stats.add_theme_color_override("default_color", UiArt.CREAM)
	_stats.mouse_filter = Control.MOUSE_FILTER_PASS
	UiArt.themed(_stats)
	st.add_child(_stats)
	_refresh_all()


# ---------------------------------------------------------------- EQUIPMENT > COMPANION

## Your companion's gear (owner 2026-11-30: "editing the Companion gear is done through an option menu. I would like a
## submenu for companion under equipment"): its figure and slots, your bags beside it - pick a slot, then something
## from your bags to give it; take back what you gave (its own piece goes on again). CharacterStyle /style c give|take.
func _build_comp_equipment() -> void:
	var top := HEAD_H + 6
	var h := SIZE.y - top - 10
	var bp := _column(COL1.x, COL1.y, top, h, "YOUR BAGS")
	_filter_label = UiArt.label("", 8, UiArt.CREAM)
	_filter_label.position = Vector2(6, 20)
	_filter_label.size = Vector2(COL1.y - 12, 12)
	_filter_label.clip_text = true
	bp.add_child(_filter_label)
	var sc := ScrollContainer.new()
	sc.position = Vector2(4, 36)
	sc.size = Vector2(COL1.y - 6, h - 40)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UiArt.themed(sc)
	bp.add_child(sc)
	_grid = GridContainer.new()
	_grid.columns = 5
	_grid.add_theme_constant_override("h_separation", 6)
	_grid.add_theme_constant_override("v_separation", 6)
	sc.add_child(_grid)
	for i in PlayerData.SACK * 5 + PlayerData.MAX_EXTRA:
		var c := CompCell.new()
		c.panel = self
		c.custom_minimum_size = Vector2(30, 30)
		_grid.add_child(c)
		_cells.append(c)
	var dp := _column(COL2.x, COL2.y, top, h, "")
	var doll := InventorySheet.DollView.new()
	doll.companion = true
	doll.position = Vector2(50, 10)
	doll.size = Vector2(COL2.y - 100, h - 74)
	dp.add_child(doll)
	doll.build()
	_doll = doll
	var cell := 34.0
	var gap := (h - 74.0 - DOLL_LEFT.size() * cell) / maxf(1.0, DOLL_LEFT.size() - 1) + cell
	for i in DOLL_LEFT.size():
		_comp_slot_at(dp, int(DOLL_LEFT[i]), Vector2(8, 10 + i * gap), cell)
	for i in DOLL_RIGHT.size() - 1:                         # (no mythical for a companion)
		_comp_slot_at(dp, int(DOLL_RIGHT[i]), Vector2(COL2.y - 8 - cell, 10 + i * gap), cell)
	var wx := (COL2.y - 4 * (cell + 18)) * 0.5
	for i in DOLL_WEAPONS.size():
		_comp_slot_at(dp, int(DOLL_WEAPONS[i]), Vector2(wx + i * (cell + 18) + 9, h - cell - 18), cell)
		var cap := UiArt.label(["MAIN", "OFF", "TWO-HAND", "RANGED"][i], 7, UiArt.DIM)
		cap.position = Vector2(wx + i * (cell + 18) - 2, h - 16)
		cap.size = Vector2(cell + 22, 10)
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		dp.add_child(cap)
	var ip := _column(COL3.x, COL3.y, top, h, "COMPANION")
	_comp_info = RichTextLabel.new()
	_comp_info.bbcode_enabled = true
	_comp_info.scroll_active = true
	_comp_info.position = Vector2(6, 20)
	_comp_info.size = Vector2(COL3.y - 10, h - 70)
	_comp_info.add_theme_font_override("normal_font", UiArt.font(false))
	_comp_info.add_theme_font_size_override("normal_font_size", 9)
	_comp_info.add_theme_color_override("default_color", UiArt.CREAM)
	UiArt.themed(_comp_info)
	ip.add_child(_comp_info)
	_take_btn = UiArt.button("TAKE BACK", Vector2(COL3.y - 16, 16), 8)
	_take_btn.position = Vector2(8, h - 44)
	_take_btn.pressed.connect(func():
		if comp_slot >= 0:
			Server.command("/style c take %d" % comp_slot))
	ip.add_child(_take_btn)
	var sheet := UiArt.button("CHARACTER SHEET", Vector2(COL3.y - 16, 16), 8)
	sheet.position = Vector2(8, h - 24)
	sheet.pressed.connect(func(): Server.command("/companion sheet"))
	ip.add_child(sheet)
	if Server.active:
		Server.command("/style c")
	_fill_comp_equipment()


func _comp_slot_at(parent: Control, s: int, at: Vector2, cell: float) -> void:
	var back := Panel.new()
	back.add_theme_stylebox_override("panel", ModernBags._box_style())
	back.position = at
	back.size = Vector2(cell, cell)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(back)
	var w := CompSlot.new()
	w.slot = s
	w.panel = self
	w.position = at + Vector2(2, 2)
	w.size = Vector2(cell - 4, cell - 4)
	parent.add_child(w)
	_slots.append(w)


func pick_comp_slot(s: int) -> void:
	comp_slot = -1 if s == comp_slot else s
	_fill_comp_equipment()


## Whether an item from your bags could go in the companion's picked slot (the server has the last word).
func _comp_fits(it: Dictionary) -> bool:
	if comp_slot < 0 or it.is_empty():
		return false
	var where: Array = PlayerData.slots_for(it)
	if comp_slot == 11 and int(it.get("item_type", 0)) == 10:
		return true
	return comp_slot in where


func _fill_comp_equipment() -> void:
	if _comp_info == null:
		return
	for w in _slots:
		w.refresh()
		w.queue_redraw()
	var cs := Server.cstyle
	# the bags: with a slot picked, only what fits it
	var order: Array = ModernBags.sorted_slots()
	var shown: Array = []
	for sl in order:
		var it := PlayerData.item_at(int(sl))
		if comp_slot < 0 or _comp_fits(it):
			shown.append(sl)
	for i in _cells.size():
		var c = _cells[i]
		c.visible = i < shown.size()
		if c.visible:
			c.slot = int(shown[i])
			c.refresh()
	var nm := String(PlayerData.SLOT_NAMES.get(comp_slot, "")).to_upper()
	if _filter_label:
		_filter_label.text = "PICK A SLOT ON YOUR COMPANION" if comp_slot < 0 else (
				"FOR ITS %s: %d" % [nm, shown.size()] if not shown.is_empty() else "NOTHING FOR ITS %s" % nm)
	if bool(cs.get("none", false)):
		_comp_info.text = "You have no companion yet. One comes to you at level 7."
		_take_btn.visible = false
		return
	var t := "[color=#ffd873]%s[/color]\n\n" % String(cs.get("name", "")).to_upper()
	if comp_slot < 0:
		t += "Pick a slot on your companion: your bags show what could go there. Click one to give it.\n\nRight-click a slot (or TAKE BACK) to have back what you gave; its own piece goes on again."
	else:
		var w: Dictionary = Server.companion_item(comp_slot)
		t += "[color=#e0c07a]%s[/color]\n" % nm
		t += ("%s\n%s" % [String(w.get("name", "")), "(you gave it this)" if bool(w.get("given", false)) else "(its own)"]) if not w.is_empty() else "Nothing"
		t += "\n\nClick something in your bags to give it."
	_comp_info.text = t
	var w2: Dictionary = Server.companion_item(comp_slot) if comp_slot >= 0 else {}
	_take_btn.visible = bool(w2.get("given", false))


func give_companion(bag_slot: int) -> void:
	if comp_slot >= 0 and Server.active and not PlayerData.item_at(bag_slot).is_empty():
		Server.command("/style c give %d %d" % [comp_slot, bag_slot])


# ---------------------------------------------------------------- STYLE > MOUNTS

## Your mounts (owner 2026-11-30: "add it as a selectable mount for each type you purchase"): every horse you have
## bought is a look your horse can show; the one picked is what you ride. Its speed stays your horse's own.
func _build_mounts() -> void:
	var top := HEAD_H + 6
	var h := SIZE.y - top - 10
	var lp := _column(COL1.x, COL1.y + COL2.y + 8, top, h, "MOUNTS")
	_mount_list = _scroll_list(lp, Rect2(4, 22, COL1.y + COL2.y, h - 26))
	var ip := _column(COL3.x, COL3.y, top, h, "ABOUT")
	_mount_info = RichTextLabel.new()
	_mount_info.bbcode_enabled = true
	_mount_info.position = Vector2(6, 20)
	_mount_info.size = Vector2(COL3.y - 10, h - 24)
	_mount_info.add_theme_font_override("normal_font", UiArt.font(false))
	_mount_info.add_theme_font_size_override("normal_font_size", 9)
	_mount_info.add_theme_color_override("default_color", UiArt.CREAM)
	_mount_info.text = ("Every horse you buy from a Horse Dealer (beside the stable masters) is yours to ride in its "
			+ "colours here, for good.\n\nPick one and that's the horse that comes when you /summon (or press your "
			+ "Mount key). How fast it goes is still your best horse's.\n\n[color=#e0c07a]Your horse's own[/color] "
			+ "rides the horse you have.")
	UiArt.themed(_mount_info)
	ip.add_child(_mount_info)
	if Server.active:
		Server.command("/style")
	_fill_mounts()


func _fill_mounts() -> void:
	if _mount_list == null:
		return
	for c in _mount_list.get_children():
		c.queue_free()
	var ms: Array = Server.style.get("mounts", [])
	var sel := int(Server.style.get("mount", 0))
	var w := COL1.y + COL2.y - 12
	_mount_list.add_child(LookRow.make(self, "0", 0, "Your horse's own", sel == 0, w, func(): Server.command("/style mount 0")))
	if ms.is_empty():
		var l := UiArt.label("You haven't bought a horse yet.", 8, UiArt.DIM)
		_mount_list.add_child(l)
	for m in ms:
		var look := int(m[0])
		_mount_list.add_child(LookRow.make(self, str(look), int(m[1]), String(m[2]), sel == look, w,
				func(): Server.command("/style mount %d" % look)))


# ---------------------------------------------------------------- STYLE

func _build_style() -> void:
	var top := HEAD_H + 6
	var h := SIZE.y - top - 10
	var dyes := _style_sub == "dye"
	var comp := _style_sub == "scomp"
	if dyes:
		# the swatches: every dye there is, by tier - what you have in colour (with its charges), the rest greyed
		var sp := _column(COL1.x, COL1.y, top, h, "DYES")
		var sc := ScrollContainer.new()
		sc.position = Vector2(4, 20)
		sc.size = Vector2(COL1.y - 6, h - 24)
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		UiArt.themed(sc)
		sp.add_child(sc)
		_swatches = VBoxContainer.new()                     # (a heading and a grid for each tier)
		_swatches.add_theme_constant_override("separation", 3)
		sc.add_child(_swatches)
	else:
		# the looks that fit the picked slot
		var lp := _column(COL1.x, COL1.y, top, h, "LOOKS")
		_look_head = UiArt.label("", 8, UiArt.CREAM)
		_look_head.position = Vector2(6, 20)
		_look_head.size = Vector2(COL1.y - 12, 12)
		_look_head.clip_text = true
		lp.add_child(_look_head)
		_look_list = _scroll_list(lp, Rect2(4, 36, COL1.y - 6, h - 40))
	# the figure and the slots that show, the toggles beside them
	var dp := _column(COL2.x, COL2.y, top, h, "")
	var doll := InventorySheet.DollView.new()
	doll.companion = comp
	doll.position = Vector2(50, 10)
	doll.size = Vector2(COL2.y - 100, h - 74)
	dp.add_child(doll)
	doll.build()
	_doll = doll
	var cell := 34.0
	var gap := (h - 74.0 - STYLE_LEFT.size() * cell) / maxf(1.0, STYLE_LEFT.size() - 1) + cell
	for i in STYLE_LEFT.size():
		_style_slot_at(dp, int(STYLE_LEFT[i]), Vector2(8, 10 + i * gap), cell)
	for i in STYLE_RIGHT.size():
		_style_slot_at(dp, int(STYLE_RIGHT[i]), Vector2(COL2.y - 8 - cell, 10 + i * gap * 2.0), cell)
	_toggle(dp, "helm", "HIDE", "Hide your helm", Vector2(8, 10 + cell + 2), Vector2(cell, 12))
	_toggle(dp, "cloak", "HIDE", "Hide your cloak", Vector2(8, 10 + gap + cell + 2), Vector2(cell, 12))
	_toggle(dp, "hood", "HOOD", "Your cloak's hood up", Vector2(8, 10 + gap + cell + 15), Vector2(cell, 12))
	var wx := (COL2.y - 4 * (cell + 18)) * 0.5
	for i in DOLL_WEAPONS.size():
		var ws := int(DOLL_WEAPONS[i])
		_style_slot_at(dp, ws, Vector2(wx + i * (cell + 18) + 9, h - cell - 18), cell)
		var cap := UiArt.label(["MAIN", "OFF", "TWO-HAND", "RANGED"][i], 7, UiArt.DIM)
		cap.position = Vector2(wx + i * (cell + 18) - 2, h - 16)
		cap.size = Vector2(cell + 22, 10)
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		dp.add_child(cap)
		_toggle(dp, "sheath%d" % ws, "HIDE", "Hide it while it's sheathed (in your hand it always shows)",
				Vector2(wx + i * (cell + 18) + 9, h - cell - 33), Vector2(cell, 12))
	if comp:
		# your companion: its looks on the left, the dyes (your charges, shared) on the right
		var cp := _column(COL3.x, COL3.y, top, h, "DYES (SHARED)")
		var csc := ScrollContainer.new()
		csc.position = Vector2(4, 20)
		csc.size = Vector2(COL3.y - 6, h - 24)
		csc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		UiArt.themed(csc)
		cp.add_child(csc)
		_swatches = VBoxContainer.new()
		_swatches.add_theme_constant_override("separation", 3)
		csc.add_child(_swatches)
		for w in _slots:
			w.refresh()
		if Server.active:
			Server.command("/style c")
			Server.command("/style")
		_fill_style()
		return
	# how it works (the Dye page: the swatch picked)
	var ip := _column(COL3.x, COL3.y, top, h, "DYE" if dyes else "ABOUT")
	var about := RichTextLabel.new()
	about.bbcode_enabled = true
	about.fit_content = false
	about.scroll_active = true
	about.position = Vector2(6, 20)
	about.size = Vector2(COL3.y - 10, h - 24)
	about.add_theme_font_override("normal_font", UiArt.font(false))
	about.add_theme_font_size_override("normal_font_size", 9)
	about.add_theme_color_override("default_color", UiArt.CREAM)
	about.mouse_filter = Control.MOUSE_FILTER_PASS
	about.text = ("Every piece of armour, cloak, weapon and shield that comes into your bags unlocks its look here.\n\n"
			+ "Pick a slot on your figure, then a look: what you wear there shows it, and keeps its own stats. It's "
			+ "free, and the look stays with that item.\n\n"
			+ "Armour takes looks from your own realm that you could wear; a weapon takes looks of its own kind.\n\n"
			+ "A weapon with a proc can wear any glow you've unlocked for its kind of weapon - loot a glowing one to unlock its glow.\n\n"
			+ "[color=#e0c07a]HIDE[/color] and [color=#e0c07a]HOOD[/color] beside the slots hide your helm or cloak, "
			+ "put your hood up, or hide a weapon while it's sheathed.")
	UiArt.themed(about)
	ip.add_child(about)
	for w in _slots:
		w.refresh()                                        # (what is worn, on the slots)
	if dyes:
		_dye_info = about
		for k in _toggles.keys():                          # (the toggles are the Look page's)
			(_toggles[k] as Button).visible = false
	if Server.active:
		Server.command("/style")
	_fill_style()


func _style_slot_at(parent: Control, s: int, at: Vector2, cell: float) -> void:
	var back := Panel.new()
	back.add_theme_stylebox_override("panel", ModernBags._box_style())
	back.position = at
	back.size = Vector2(cell, cell)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(back)
	var w := StyleSlot.new()
	w.slot = s
	w.panel = self
	w.position = at + Vector2(2, 2)
	w.size = Vector2(cell - 4, cell - 4)
	parent.add_child(w)
	_slots.append(w)


func _toggle(parent: Control, key: String, text: String, tip: String, at: Vector2, sz: Vector2) -> void:
	var b := UiArt.button(text, sz, 7)
	b.toggle_mode = true
	b.position = at
	b.tooltip_text = tip
	b.toggled.connect(func(_on: bool):
		var c := "/style c" if is_companion() else "/style"
		if key.begins_with("sheath"):
			Server.command("%s toggle sheath %s" % [c, key.substr(6)])
		else:
			Server.command("%s toggle %s" % [c, key]))
	parent.add_child(b)
	_toggles[key] = b


func pick_style_slot(s: int) -> void:
	style_slot = s
	for w in _slots:
		w.queue_redraw()
	_fill_style()


func _style_changed() -> void:
	if visible and page == "style" and _style_sub == "mount":
		_fill_mounts()
	elif visible and page == "style":
		_fill_style()
	elif visible and page == "ecomp":
		_fill_comp_equipment()


func is_companion() -> bool:
	return (page == "style" and _style_sub == "scomp") or page == "ecomp"


## What is worn in a slot on this page: yours, or your companion's.
func _worn(slot: int) -> Dictionary:
	return Server.companion_item(slot) if is_companion() else PlayerData.item_at(slot)


func _fill_style() -> void:
	if _look_list == null and _swatches == null:
		return
	var st: Dictionary = Server.cstyle if is_companion() else Server.style
	for k in _toggles:
		var on := false
		if k.begins_with("sheath"):
			on = (int(st.get("sheath", 0)) & (1 << (int(k.substr(6)) - 10))) != 0
		else:
			on = bool(st.get(k, false))
		(_toggles[k] as Button).set_pressed_no_signal(on)
	for w in _slots:
		w.refresh()
	if _swatches != null:
		_fill_dyes()
		if _look_list == null:
			return
	for c in _look_list.get_children():
		c.queue_free()
	var nm := String(PlayerData.SLOT_NAMES.get(style_slot, "")).to_upper()
	var worn := _worn(style_slot)
	if is_companion() and bool(Server.cstyle.get("none", false)):
		_look_head.text = "YOU HAVE NO COMPANION YET"
		return
	if not Server.active:
		_look_head.text = "LOOKS NEED THE SERVER"
		return
	if worn.is_empty():
		_look_head.text = "NOTHING WORN: %s" % nm
		return
	var d: Dictionary = (st.get("slots", {}) as Dictionary).get(style_slot, {})
	var looks: Array = d.get("looks", [])
	var cur := String(d.get("current", "0"))
	_look_head.text = "%s: %d LOOK%s" % [nm, looks.size(), "" if looks.size() == 1 else "S"]
	_look_list.add_child(LookRow.make(self, "0", 0, "Its own look", cur == "0" or cur == "", COL1.y - 16))
	for l in looks:
		_look_list.add_child(LookRow.make(self, String(l[0]), int(l[1]), String(l[3]), String(l[0]) == cur, COL1.y - 16))
	# a weapon's glows (CharacterStyle.cs): those unlocked for its family, on a weapon with a proc
	if style_slot >= 10 and style_slot <= 13 and not is_companion():
		var g: Dictionary = d.get("glow", {})
		var gh := UiArt.label("GLOWS", 8, UiArt.GOLD_HI)
		gh.custom_minimum_size = Vector2(COL1.y - 16, 18)
		gh.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		_look_list.add_child(gh)
		if not bool(g.get("can", false)):
			var no := UiArt.label("Only a weapon with a proc glows.", 8, UiArt.DIM)
			no.custom_minimum_size = Vector2(COL1.y - 16, 16)
			_look_list.add_child(no)
		else:
			var gcur := String(g.get("current", "0"))
			_look_list.add_child(LookRow.make(self, "0", 0, "Its own glow", gcur == "0" or gcur == "", COL1.y - 16,
					func(): wear_glow("0")))
			var gl: Array = g.get("glows", [])
			for e in gl:
				var gid := String(e[0])
				_look_list.add_child(LookRow.make(self, gid, 0, String(e[2]), gid == gcur, COL1.y - 16, func(): wear_glow(gid)))
			if gl.is_empty():
				var none := UiArt.label("Loot weapons of this kind with glows to unlock more.", 8, UiArt.DIM)
				none.custom_minimum_size = Vector2(COL1.y - 16, 16)
				none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				_look_list.add_child(none)


const TIER_NAMES := ["COMMON", "UNCOMMON", "RARE", "LEGENDARY"]
const TIER_COLORS := [Color(0.85, 0.83, 0.78), Color(0.45, 0.9, 0.45), Color(0.4, 0.65, 1.0), Color(1.0, 0.6, 0.15)]


func _fill_dyes() -> void:
	for c in _swatches.get_children():
		c.queue_free()
	_swatch_list.clear()
	var dyes: Array = Server.style.get("dyes", [])
	for tier in range(-1, 4):
		var grid := GridContainer.new()
		grid.columns = 6
		grid.add_theme_constant_override("h_separation", 3)
		grid.add_theme_constant_override("v_separation", 3)
		var have := 0
		var all := 0
		if tier < 0:
			grid.add_child(Swatch.make(self, 0, "Undyed", 0, -1))
		else:
			for d in dyes:
				if int(d[2]) == tier:
					grid.add_child(Swatch.make(self, int(d[0]), String(d[1]), tier, int(d[3])))
					all += 1
					if int(d[3]) == -1 or int(d[3]) > 0:
						have += 1
			var head := UiArt.label("%s  %d / %d" % [TIER_NAMES[tier], have, all], 8, TIER_COLORS[tier])
			_swatches.add_child(head)
		_swatches.add_child(grid)
		for w in grid.get_children():
			_swatch_list.append(w)
	_show_dye_info()


func _dye_of(color: int) -> Array:
	if color == 0:
		return [0, "Undyed", 0, -1]
	for d in Server.style.get("dyes", []):
		if int(d[0]) == color:
			return d
	return []


func _show_dye_info() -> void:
	if _dye_info == null:
		return
	var t := ""
	if armed_dye < 0:
		t = ("Pick a dye, hold it over a piece on your figure to see it there, and click the piece to dye it.\n\n"
				+ "Each dye you use from your bags is one charge here. Dyes from achievements are yours for good. "
				+ "[color=#e0c07a]Undyed[/color] is always free.\n\nRight-click (or the pad's B) puts the dye down.")
	else:
		var d := _dye_of(armed_dye)
		var n := int(d[3]) if d.size() > 3 else -2
		var left := "Free" if armed_dye == 0 else ("Yours for good" if n == -1 else ("Not found yet" if n == -2 else
				("No charges left" if n == 0 else "%d charge%s" % [n, "" if n == 1 else "s"])))
		t = "[color=#ffd873]%s[/color]\n%s\n%s\n\nHold it over a piece on your figure to see it there; click the piece to dye it." % [
				String(d[1]).to_upper() if d.size() > 1 else "", TIER_NAMES[int(d[2])] if d.size() > 2 and armed_dye != 0 else "", left]
	_dye_info.text = t


func arm_dye(color: int) -> void:
	armed_dye = -1 if armed_dye == color else color
	for c in _swatch_list:
		if is_instance_valid(c):
			c.queue_redraw()
	if _doll:
		_doll.set_preview({})
	_show_dye_info()


## A slot held over with a dye picked: the doll shows it there (owner: "move the cursor over to the item slot in your
## character doll, and then it will show a preview of that color on the armor/cloak piece").
func preview_dye(slot: int) -> void:
	if _doll == null:
		return
	if armed_dye < 0 or slot < 0 or _worn(slot).is_empty():
		_doll.set_preview({})
	else:
		_doll.set_preview({slot: armed_dye})


func dye_slot(slot: int) -> void:
	if armed_dye < 0 or _worn(slot).is_empty() or not Server.active:
		return
	var d := _dye_of(armed_dye)
	var n := int(d[3]) if d.size() > 3 else -2
	if armed_dye != 0 and n != -1 and n <= 0:
		PlayerData.message.emit("You have no %s left." % (String(d[1]) if d.size() > 1 else "of that dye"), "system")
		return
	Server.command("/style %sdye %d %d" % ["c " if is_companion() else "", slot, armed_dye])


func wear_look(id: String) -> void:
	if Server.active:
		Server.command("/style %slook %d %s" % ["c " if is_companion() else "", style_slot, id])


func wear_glow(id: String) -> void:
	if Server.active:
		Server.command("/style glow %d %s" % [style_slot, id])


func _slot(parent: Control, s: int, at: Vector2, cell: float) -> void:
	var back := Panel.new()
	back.add_theme_stylebox_override("panel", ModernBags._box_style())
	back.position = at
	back.size = Vector2(cell, cell)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(back)
	var w := HeroSlot.new()
	w.slot = s
	w.panel = self
	w.position = at + Vector2(2, 2)
	w.size = Vector2(cell - 4, cell - 4)
	parent.add_child(w)
	_slots.append(w)


## A slot clicked: the backpack shows only what may go there (-1: everything).
func pick_slot(s: int) -> void:
	filter_slot = -1 if s == filter_slot else s
	_refresh_bag()
	for w in _slots:
		w.queue_redraw()


func _fits(it: Dictionary) -> bool:
	if filter_slot < 0:
		return true
	var where: Array = PlayerData.slots_for(it)
	if filter_slot == 11 and Server.active and int(it.get("item_type", 0)) == 10:
		return true                                        # (a one-hander may go in the off hand: the server decides)
	return filter_slot in where


func _refresh_bag() -> void:
	if _cells.is_empty():
		return
	var order: Array = ModernBags.sorted_slots()
	var shown: Array = []
	for s in order:
		var it := PlayerData.item_at(int(s))
		if filter_slot < 0:
			shown.append(s)
		elif not it.is_empty() and _fits(it):
			shown.append(s)
	if filter_slot >= 0:                                   # the ones you can use first
		var ok := shown.filter(func(s): return Server.active or PlayerData.can_use(PlayerData.item_at(int(s))))
		var no := shown.filter(func(s): return not ok.has(s))
		shown = ok + no
	for i in _cells.size():
		var c = _cells[i]
		c.visible = i < shown.size()
		if c.visible:
			c.slot = int(shown[i])
			c.refresh()
			c.modulate = Color.WHITE if Server.active or PlayerData.can_use(PlayerData.item_at(c.slot)) else Color(1.0, 0.45, 0.4, 0.8)
	if _filter_label:
		if filter_slot < 0:
			_filter_label.text = "EVERYTHING, SORTED"
		else:
			var nm := String(PlayerData.SLOT_NAMES.get(filter_slot, "MYTHICAL")).to_upper()
			_filter_label.text = ("FOR %s: %d" % [nm if nm != "" else "MYTHICAL", shown.size()]) if not shown.is_empty() \
					else "NOTHING FOR %s" % (nm if nm != "" else "MYTHICAL")


## "Garrick Ashford, the Level 50 Armsman" (no last name: "Garrick, the Level 50 Armsman").
func _refresh_who() -> void:
	if _who == null:
		return
	var srv: Dictionary = Server.info if Server.active else {}
	var nm := PlayerData.display_name()
	var last := CharacterSheet._word(srv.get("last_name", "")) if not srv.is_empty() else ""
	if last != "" and not nm.ends_with(last):
		nm += " " + last
	var cls := String(PlayerData.character.get("class_name", ""))
	if cls == "":
		cls = String(ClassDb.cls(PlayerData.class_id()).get("name", ""))
	_who.text = "%s, the Level %d %s" % [nm, PlayerData.level, cls] if cls != "" else "%s, the Level %d" % [nm, PlayerData.level]


func _refresh_stats() -> void:
	if _stats == null:
		return
	var c := PlayerData.character
	var srv: Dictionary = Server.info if Server.active else {}
	var gold := "#" + UiArt.GOLD.to_html(false)
	var hi := "#" + UiArt.GOLD_HI.to_html(false)
	var w := func(v) -> String: return CharacterSheet._word(v)
	var lines: Array = []
	var cls := String(w.call(srv.get("profession", ""))) if not srv.is_empty() else String(c.get("class_name", ""))
	if cls == "":
		cls = String(w.call(srv.get("base_class", ""))) if not srv.is_empty() else ""
	var race := String(w.call(srv.get("race_name", ""))) if not srv.is_empty() else String(c.get("race", ""))
	var lvl := "LEVEL %d" % PlayerData.level
	lines.append("[font_size=11][color=%s]%s[/color][/font_size]" % [hi, PlayerData.display_name().to_upper()])
	lines.append("%s  %s %s" % [lvl, race.to_upper(), cls.to_upper()])
	var title := String(w.call(srv.get("title", ""))) if not srv.is_empty() else ""
	if title != "":
		lines.append("[color=#9a9184]%s[/color]" % title.to_upper())
	lines.append("")
	var ws: Dictionary = Server.weapon_stats if Server.active else {}
	var hp := Server.max_hp if Server.active and Server.max_hp > 0 else int(srv.get("max_health", 0))
	var pairs := [["HIT POINTS", str(hp) if hp > 0 else "-"],
			["WEAPON SKILL", str(int(ws.weapon_skill)) if ws.has("weapon_skill") else "-"],
			["WEAPON DAMAGE", "%.1f" % float(ws.weapon_damage) if ws.has("weapon_damage") else "-"],
			["ARMOR FACTOR", str(int(ws.armor_factor)) if ws.has("armor_factor") else "-"]]
	for pr in pairs:
		lines.append("[color=%s]%s[/color]  %s" % [gold, pr[0], pr[1]])
	lines.append("")
	# the eight stats, two to a line (buffed green, lowered red, the class's own gold)
	var names := ["STRENGTH", "CONSTITUTION", "DEXTERITY", "QUICKNESS", "INTELLIGENCE", "PIETY", "EMPATHY", "CHARISMA"]
	if PlayerData.stats.size() == 8:
		var eff: Array = PlayerData.effective_stats()
		var cells: Array = []
		for i in 8:
			var col := "#eee3c7"
			var buff := int(Server.stat_buffs[i]) if Server.active and Server.stat_buffs.size() == 8 else int(eff[i]) - PlayerData.unmodified_stat(i)
			if (i == 1 and Server.active and Server.con_lost > 0) or buff < 0:
				col = "#ff5040"
			elif buff > 0:
				col = "#5aff5a"
			elif i in PlayerData.class_stats:
				col = hi
			cells.append("[color=%s]%s[/color] [color=%s]%d[/color]" % [gold, names[i].substr(0, 3), col, int(eff[i])])
		for i in 4:
			lines.append("%s        %s" % [cells[i], cells[i + 4]])
	lines.append("")
	if Server.active and Server.resists.size() >= 9:
		var rn := ["CRUSH", "SLASH", "THRUST", "HEAT", "COLD", "MATTER", "BODY", "SPIRIT", "ENERGY"]
		lines.append("[color=%s]RESISTS[/color]" % hi)
		for i in range(0, 9, 3):
			lines.append("  ".join(range(i, i + 3).map(func(k): return "[color=%s]%s[/color] %d%%" % [gold, rn[k], int(Server.resists[k])])))
		lines.append("")
	if not srv.is_empty():
		var rl := int(srv.get("realm_level", 0))
		lines.append("[color=%s]REALM RANK[/color]  %dL%d %s" % [gold, rl / 10 + 1, rl % 10, String(w.call(srv.get("realm_title", ""))).to_upper()])
		lines.append("[color=%s]REALM POINTS[/color]  %d" % [gold, PlayerData.realm_points])
		lines.append("[color=%s]REALM SKILL POINTS[/color]  %d" % [gold, int(srv.get("realm_spec_points", 0))])
		if String(w.call(srv.get("guild", ""))) != "":
			lines.append("[color=%s]GUILD[/color]  %s" % [gold, String(w.call(srv.guild)).to_upper()])
		if String(w.call(srv.get("craft_skill", ""))) != "":
			lines.append("[color=%s]CRAFTING[/color]  %s" % [gold, String(w.call(srv.craft_skill)).to_upper()])
	lines.append("[color=%s]ACTIVE WEAPON[/color]  %s" % [gold, {"standard": "STANDARD", "twohand": "TWO HANDED", "ranged": "RANGED"}.get(PlayerData.active_weapon, "-")])
	var places: Array = PlayerData.backpack_slots()
	lines.append("[color=%s]BACKPACK[/color]  %d / %d PLACES" % [gold, places.size() - PlayerData.free_slots(), places.size()])
	lines.append("[color=%s]MONEY[/color]  %s" % [gold, PlayerData.money_text().to_upper()])
	_stats.text = "\n".join(lines)


func _inventory_changed() -> void:
	if visible and page == "equipment":
		_refresh_bag()
		for w in _slots:
			w.refresh()
		_refresh_stats.call_deferred()
	elif visible and page == "ecomp":
		_fill_comp_equipment()
	elif visible and page == "style":
		for w in _slots:
			w.refresh()
		if Server.active and not _style_asked:
			_style_asked = true                            # (what is worn changed: the looks that fit it may have)
			get_tree().create_timer(0.3).timeout.connect(func():
				_style_asked = false
				if visible and page == "style":
					Server.command("/style"))


var _style_asked := false


var _stats_at := 0


func _stats_changed() -> void:
	if not visible:
		return
	_refresh_who()
	var now := Time.get_ticks_msec()
	if now - _stats_at < 250:
		return
	_stats_at = now
	if page == "equipment":
		_refresh_stats()


func _refresh_all() -> void:
	if not visible:
		return
	match page:
		"equipment":
			_refresh_bag()
			for w in _slots:
				w.refresh()
			_refresh_stats()
		"style":
			for w in _slots:
				w.refresh()
			if _style_sub == "mount":
				_fill_mounts()
			else:
				_fill_style()
		"ecomp":
			_fill_comp_equipment()
		"ach":
			_fill_achievements()
		"skills":
			_fill_left()
			_fill_training()
			_fill_book()
			for b in _bars:
				b.refresh()


# ---------------------------------------------------------------- ACHIEVEMENTS

const ACH_CATS := ["All", "Progress", "Story", "Events", "Hunts", "Exploration", "Wonders", "RvR", "Reputation", "Collections", "Hardcore"]


func _build_achievements() -> void:
	var top := HEAD_H + 6
	var h := SIZE.y - top - 10
	var lp := _column(COL1.x, COL1.y, top, h, "CATEGORIES")
	_ach_sum = RichTextLabel.new()
	_ach_sum.bbcode_enabled = true
	_ach_sum.scroll_active = false
	_ach_sum.position = Vector2(6, 20)
	_ach_sum.size = Vector2(COL1.y - 12, 44)
	_ach_sum.add_theme_font_override("normal_font", UiArt.font(false))
	_ach_sum.add_theme_font_override("bold_font", UiArt.font(true))
	_ach_sum.add_theme_font_size_override("normal_font_size", 9)
	_ach_sum.add_theme_font_size_override("bold_font_size", 15)
	_ach_sum.add_theme_color_override("default_color", UiArt.CREAM)
	_ach_sum.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lp.add_child(_ach_sum)
	_ach_cats = _scroll_list(lp, Rect2(4, 66, COL1.y - 8, h - 70))
	var w := COL2.y + COL3.y + 8
	var rp := _column(COL2.x, w, top, h, "", "")
	var band := ColorRect.new()
	band.color = Color(0.2, 0.16, 0.09, 0.85)
	band.position = Vector2(1, 1)
	band.size = Vector2(w - 2, 16)
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rp.add_child(band)
	_ach_head = UiArt.label("", 9, UiArt.GOLD_HI)
	_ach_head.position = Vector2(6, 2)
	_ach_head.size = Vector2(w - 12, 14)
	rp.add_child(_ach_head)
	_ach_list = _scroll_list(rp, Rect2(4, 20, w - 8, h - 24))
	if Server.active:
		Server.command("/achievements")
	_fill_achievements()


func _ach_changed() -> void:
	if visible and page == "ach":
		_fill_achievements()


func pick_ach_cat(c: String) -> void:
	ach_cat = c
	_fill_achievements()


func _fill_achievements() -> void:
	if _ach_list == null:
		return
	var all: Array = Server.achievements.get("list", [])
	_ach_sum.text = "[b][color=#f0d28a]%d[/color][/b]  [color=#c8b68a]POINTS[/color]\n[color=#a09a8a]%d of %d earned[/color]" % [
			int(Server.achievements.get("points", 0)), int(Server.achievements.get("done", 0)), int(Server.achievements.get("total", all.size()))]
	for c in _ach_cats.get_children():
		c.queue_free()
	var cw := COL1.y - 20
	for cat in ACH_CATS:
		var n := 0
		var d := 0
		for a in all:
			if cat == "All" or String(a.cat) == cat:
				n += 1
				if a.done:
					d += 1
		if n == 0 and cat == "Hardcore":
			continue                                        # (the Standard world has none: Achievements.For)
		var cname := String(cat)
		var row := LookRow.make(self, cname, 0, "%s   %d/%d" % [cname, d, n], cname == ach_cat, cw, func(): pick_ach_cat(cname))
		_ach_cats.add_child(row)
	for c in _ach_list.get_children():
		c.queue_free()
	var shown: Array = []
	for a in all:
		if ach_cat == "All" or String(a.cat) == ach_cat:
			shown.append(a)
	# the ones under way first (nearest done first), then those not begun, then those earned
	shown.sort_custom(func(x, y):
		var kx := 2 if x.done else (1 if int(x.progress) == 0 else 0)
		var ky := 2 if y.done else (1 if int(y.progress) == 0 else 0)
		if kx != ky:
			return kx < ky
		if kx == 0:
			return float(x.progress) / maxf(1.0, float(x.goal)) > float(y.progress) / maxf(1.0, float(y.goal))
		return false)
	var done := 0
	for a in shown:
		if a.done:
			done += 1
	_ach_head.text = "%s   -   %d of %d earned" % [ach_cat.to_upper(), done, shown.size()]
	if all.is_empty():
		_ach_list.add_child(UiArt.label("Asking the server..." if Server.active else "Achievements are kept by the server.", 8, UiArt.DIM))
	var w := COL2.y + COL3.y - 12
	for a in shown:
		_ach_list.add_child(AchRow.make(self, a, w))


func wear_ach_title(id: String) -> void:
	if Server.active:
		Server.command("/achievements title %s" % id)


# ---------------------------------------------------------------- SKILLS

func _build_skills() -> void:
	var top := HEAD_H + 6
	var h := SIZE.y - top - 10
	# left: the specializations and the abilities (as the classic skills sheet)
	var lp := _column(COL1.x, COL1.y, top, 150, "SPECIALIZATIONS", "PTS")
	_left_specs = _scroll_list(lp, Rect2(4, 20, COL1.y - 6, 126))
	# the abilities in three sections that open one at a time (owner 2026-12-06: "organize the abilities tab into 3
	# clickable and expandable tabs: Active Abilities, Group Abilities, Passive Abilities ... Make sure it's operable
	# with a controller ... Only one can be open at a time")
	var ap := _column(COL1.x, COL1.y, top + 156, h - 156, "")
	_abil_h = h - 156
	_abil_heads.clear()
	_abil_lists.clear()
	for sec in ABIL_SECTIONS:
		var key := String(sec[0])
		var b := UiArt.button("", Vector2(COL1.y - 8, 18), 9)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.tooltip_text = String(sec[2])
		b.pressed.connect(_open_abil.bind(key))
		ap.add_child(b)
		_abil_heads[key] = b
		_abil_lists[key] = _scroll_list(ap, Rect2(4, 20, COL1.y - 6, 40))
	_left_abil = _abil_lists["active"]
	_abil_layout()
	# centre: your quickbars, then the training list
	var bars := _column(COL2.x, COL2.y, top, 104, "QUICKBARS")
	# Action Combat's style picks, above the bars (owner 2026-11-09: "I'd like the button to be up above the
	# quickbars in the Hero window")
	var acs := UiArt.button("ACTION COMBAT STYLES", Vector2(150, 14), 8)
	acs.position = Vector2(COL2.y - 154, 2)
	acs.tooltip_text = "Pick which style each action-combat move fires"
	acs.pressed.connect(func(): PlayerData.window_toggle.emit("ac_styles"))
	bars.add_child(acs)

	for b in 3:
		var row := MirrorBar.new()
		row.bar = b
		row.panel = self
		row.position = Vector2(4, 20 + b * 27)
		row.size = Vector2(COL2.y - 8, 26)
		bars.add_child(row)
		row.build()
		_bars.append(row)
	var tp := _column(COL2.x, COL2.y, top + 110, h - 110, "SPECIALIZATIONS" if _sub == "spec" else "REALM SKILLS")
	_train_pts = UiArt.label("", 9, UiArt.GOLD_HI)
	_train_pts.position = Vector2(COL2.y - 96, 2)
	_train_pts.size = Vector2(90, 14)
	_train_pts.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tp.add_child(_train_pts)
	_train_rows = _scroll_list(tp, Rect2(4, 20, COL2.y - 6, h - 110 - 50))
	var train := UiArt.button("TRAIN", Vector2(80, 18), 10)
	train.position = Vector2(COL2.y - 88, h - 110 - 26)
	train.pressed.connect(_train)
	tp.add_child(train)
	var hint := UiArt.label("CLICK A LINE, THEN TRAIN" if _sub == "spec" else "CLICK A SKILL, THEN TRAIN", 7, UiArt.DIM)
	hint.position = Vector2(6, h - 110 - 22)
	hint.size = Vector2(160, 12)
	tp.add_child(hint)
	# a banked respec (a respec stone used from the bags - owner 2026-11-30, Bugs & Fixes): RESPEC beside TRAIN
	_respec_btn = UiArt.button("RESPEC", Vector2(72, 18), 10)
	_respec_btn.position = Vector2(COL2.y - 88 - 78, h - 110 - 26)
	_respec_btn.pressed.connect(_respec)
	tp.add_child(_respec_btn)
	_show_respec()
	# right: the spellbook
	var bk := _column(COL3.x, COL3.y, top, h, "")
	# (the line's name under the controller button - owner 2026-12-06: "the 'assign to controller' button overlaps the
	# spec line name. The spec line name needs to move down one space")
	_book_head = UiArt.label("", 10, UiArt.GOLD_HI)
	_book_head.position = Vector2(6, 19)
	_book_head.size = Vector2(COL3.y - 12, 14)
	_book_head.clip_text = true
	bk.add_child(_book_head)
	# the controller (owner 2026-11-10 - PadAssign): press its buttons for a slot, then pick the skill
	var pad := UiArt.button("ASSIGN TO CONTROLLER", Vector2(124, 14), 7)
	pad.position = Vector2(COL3.y - 128, 2)
	pad.tooltip_text = "Press the controller buttons for a slot, then pick the skill to put there"
	pad.pressed.connect(func(): PadAssignScript.start(ui))
	bk.add_child(pad)
	_book_sub = UiArt.label("", 8, UiArt.DIM)
	_book_sub.position = Vector2(6, 33)
	_book_sub.size = Vector2(COL3.y - 12, 12)
	bk.add_child(_book_sub)
	_book_list = _scroll_list(bk, Rect2(4, 48, COL3.y - 6, h - 52))
	if visible:
		_ask_server()
	_refresh_all()


var _respec_btn: Button


## RESPEC shows while a respec of this page's kind is banked (its count on the tooltip).
func _show_respec() -> void:
	if _respec_btn == null or not is_instance_valid(_respec_btn):
		return
	var r: Dictionary = PlayerData.respecs
	var n := int(r.realm) if _sub == "realm" else int(r.full) + int(r.single)
	_respec_btn.visible = n > 0
	_respec_btn.tooltip_text = ("Realm skill respecs: %d" % int(r.realm)) if _sub == "realm" \
			else ("Full respecs: %d\nSingle-line respecs: %d" % [int(r.full), int(r.single)])


## RESPEC: realm skills at once; specializations - all of them, or one line picked from yours (the server asks to confirm).
func _respec() -> void:
	if not Server.active:
		return
	var r: Dictionary = PlayerData.respecs
	if _sub == "realm":
		if int(r.realm) > 0:
			Server.command("/respec realm")
		return
	var menu := PopupMenu.new()
	menu.add_theme_font_size_override("font_size", 11)
	var lines := []
	if int(r.full) > 0:
		menu.add_item("ALL LINES  (%d full respec%s)" % [int(r.full), "" if int(r.full) == 1 else "s"], 0)
	if int(r.single) > 0:
		menu.add_separator("ONE LINE  (%d single-line respec%s)" % [int(r.single), "" if int(r.single) == 1 else "s"])
		for sp in _specs():
			if int(sp.level) >= 2:
				lines.append(String(sp.name))
				menu.add_item("%s  (%d)" % [String(sp.name).to_upper(), int(sp.level)], 100 + lines.size() - 1)
		if lines.is_empty():
			menu.add_item("(no line trained past 1)", 99)
			menu.set_item_disabled(menu.item_count - 1, true)
	menu.id_pressed.connect(func(id: int):
		if id == 0:
			Server.command("/respec all")
		elif id >= 100 and id - 100 < lines.size():
			Server.command("/respec " + String(lines[id - 100]))
		get_tree().create_timer(0.8).timeout.connect(_ask_server))
	menu.close_requested.connect(menu.queue_free)
	menu.popup_hide.connect(func(): menu.queue_free.call_deferred())
	add_child(menu)
	menu.position = Vector2i(_respec_btn.get_screen_position()) + Vector2i(0, -int(menu.get_contents_minimum_size().y) - 4)
	menu.popup()
	menu.grab_focus()                                    # (a controller walks it with the d-pad, A picks)


## The server's lists for this page: the spellbook and the trainer's (specializations to train, realm skills).
func _ask_server() -> void:
	if not Server.active or Server.client == null:
		return
	Server.request_book()
	_quiet_trainer = Time.get_ticks_msec() + 3000
	Server.client.call("TrainWindow")


var _quiet_trainer := 0


## The server's trainer window arrived: ours if we asked (else an NPC trainer was talked to - GameUI opens us).
func asked_trainer() -> bool:
	return Time.get_ticks_msec() < _quiet_trainer


func _fill_left() -> void:
	if _left_specs == null or not is_instance_valid(_left_specs):
		return
	for l in [_left_specs] + _abil_lists.values():
		for c in (l as Node).get_children():
			(l as Node).remove_child(c)
			c.queue_free()
	var active: VBoxContainer = _abil_lists["active"]
	var passive: VBoxContainer = _abil_lists["passive"]
	var spare := VBoxContainer.new()                       # (the old one-list abilities: the specializations' half kept)
	if Server.active:
		PanelSheets._server_skills([_left_specs, spare])
		PanelSheets._server_abilities(active, passive)
	else:
		PanelSheets._skills([_left_specs, spare])
		for c in spare.get_children():                     # (offline: the usable rows active, the text rows passive)
			spare.remove_child(c)
			(active if c is PanelSheets.SkillRow else passive).add_child(c)
	spare.free()
	# the combat-style buttons (a class with styles) after the server's actives
	var styled := not Server.active or Server.skills.any(func(k): return int(k.page) == 2)
	if styled:
		for k in ["auto", "position", "reactive", "chain"]:
			active.add_child(PanelSheets.SkillRow.make_entry(HotLook.ac_entry(k)))
	# the group's orders: the wheel, then each order
	var group: VBoxContainer = _abil_lists["group"]
	group.add_child(PanelSheets.SkillRow.make_entry(HotLook.wheel_entry()))
	for o in HotLook.ORDER_KINDS:
		group.add_child(PanelSheets.SkillRow.make_entry(HotLook.order_entry(String(o[0]))))
	_abil_layout()


func _specs() -> Array:
	return Server.book.specs if Server.active else []


func _fill_training() -> void:
	if _train_rows == null or not is_instance_valid(_train_rows):
		return
	for c in _train_rows.get_children():
		c.queue_free()
	if _sub == "spec":
		_train_pts.text = "POINTS  %d" % (int(Server.book.points) if Server.active else PlayerData.spec_points())
		for sp in _specs():
			var lv := int(sp.level)
			var idx := int(sp.index)
			var row := _pick_row(String(sp.name).to_upper(), str(lv), "NEXT: %d" % (lv + 1),
					lv >= PlayerData.level, idx == _book_spec, func():
						_train_sel = idx
						_book_spec = idx
						_fill_training()
						_fill_book())
			_train_rows.add_child(row)
		if _specs().is_empty():
			_train_rows.add_child(UiArt.label("ASKING THE SERVER..." if Server.active else "TRAINING NEEDS THE SERVER", 8, UiArt.DIM))
		elif not _baseline().is_empty():
			# the spells every one of your class has by level, no training (owner 2026-12-04: "Baseline spells that aren't
			# trainable ... under the specializations part, under a submenu called baseline")
			_train_rows.add_child(_pick_row("BASELINE", "-", "BY YOUR LEVEL", true, _book_spec == BASELINE, func():
				_book_spec = BASELINE
				_fill_training()
				_fill_book()))
	else:
		_train_pts.text = "POINTS  %d" % Server.ra_points
		for ra in Server.realm_abilities:
			var nm := String(ra.name)
			var ok := bool(ra.get("available", not nm.begins_with("[")))
			var idx := int(ra.index)
			var row := _pick_row(nm.trim_prefix("[").trim_suffix("]").to_upper(), str(int(ra.level)), "COST: %d" % int(ra.cost),
					not ok, idx == _train_sel, func():
						_train_sel = idx
						_fill_training())
			_train_rows.add_child(row)
		if Server.realm_abilities.is_empty():
			_train_rows.add_child(UiArt.label("ASKING THE SERVER..." if Server.active else "TRAINING NEEDS THE SERVER", 8, UiArt.DIM))


func _pick_row(name: String, level: String, next: String, dim: bool, picked: bool, on_pick: Callable) -> Control:
	var row := Button.new()
	row.flat = true
	row.focus_mode = Control.FOCUS_NONE
	row.custom_minimum_size = Vector2(COL2.y - 18, 17)
	for k in ["normal", "hover", "pressed", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1.0, 0.8, 0.35, 0.16 if picked else (0.07 if k == "hover" else 0.0))
		row.add_theme_stylebox_override(k, sb)
	row.pressed.connect(on_pick)
	var col := UiArt.GOLD_HI if picked else (UiArt.DIM if dim else UiArt.CREAM)
	for part in [[name, 4.0, 150.0, HORIZONTAL_ALIGNMENT_LEFT], [level, 156.0, 24.0, HORIZONTAL_ALIGNMENT_RIGHT],
			[next, 190.0, 72.0, HORIZONTAL_ALIGNMENT_LEFT]]:
		var l := UiArt.label(String(part[0]), 9, col)
		l.position = Vector2(float(part[1]), 1)
		l.size = Vector2(float(part[2]), 15)
		l.horizontal_alignment = part[3]
		l.clip_text = true
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(l)
	return row


func _train() -> void:
	if not Server.active or Server.client == null or _train_sel < 0:
		return
	if _sub == "spec":
		for sp in _specs():
			if int(sp.index) == _train_sel:
				Server.client.call("TrainSpec", int(sp.index), int(sp.level) + 1)
	else:
		for ra in Server.realm_abilities:
			if int(ra.index) == _train_sel:
				Server.train_realm_ability(_train_sel, int(ra.level) + 1)
	get_tree().create_timer(0.6).timeout.connect(_ask_server)


## Your usable skills by name, as the quickbars take them: name|kind -> the drag data (PanelSheets' ids).
func _usable() -> Dictionary:
	var out := {}
	if not Server.active:
		return out
	var first := PanelSheets._first_skill()
	for i in Server.skills.size():
		var sk: Dictionary = Server.skills[i]
		var pg := int(sk.page)
		if pg == 0:
			continue
		var kind: String = "ability" if pg in [1, 5, 6] else ("style" if pg == 2 else "spell")
		var ic: Array = Server.skill_icon("icon" if kind == "ability" else kind, int(sk.icon))
		out[String(sk.name).to_lower()] = {"kind": kind, "id": "srv:skill:%d" % (i - first), "icon": int(ic[0]),
				"border": int(ic[1]), "name": String(sk.name)}
	for li in Server.spell_lines.size():
		for sp in (Server.spell_lines[li].spells as Array):
			var kind := "style" if String(sp.get("kind", "spell")) == "style" else "spell"
			var ic2: Array = Server.skill_icon(kind, int(sp.icon))
			out[String(sp.name).to_lower()] = {"kind": kind, "id": "srv:spell:%d:%d" % [li, int(sp.level)], "icon": int(ic2[0]),
					"border": int(ic2[1]), "name": String(sp.name)}
	return out


const BASELINE := -2                                    # the book's BASELINE page (not a specialization)


## Every baseline skill in the book (its "(BASE)" groups, under whichever specialization the server put them), once.
func _baseline() -> Array:
	var out: Array = []
	var seen := {}
	for sp in _specs():
		for k in sp.skills:
			if String(k.group).ends_with("(BASE)") and not seen.has(String(k.group) + "|" + String(k.name)):
				seen[String(k.group) + "|" + String(k.name)] = true
				out.append(k)
	out.sort_custom(func(a, b): return String(a.group) < String(b.group) if String(a.group) != String(b.group) else int(a.level) < int(b.level))
	return out


## The spells you know that the book puts under no specialization: [[group name, [[level, entry], ...]], ...] in the
## server's order (its spell lines, then the skill list's spells), lowest level first in each.
func _loose() -> Array:
	if not Server.active:
		return []
	var taught := {}
	for sp in _specs():
		for k in sp.skills:
			taught[String(k.name).to_lower()] = true
	var groups := {}
	var order: Array = []
	var add := func(g: String, lv: int, e: Dictionary):
		if taught.has(String(e.name).to_lower()):
			return
		taught[String(e.name).to_lower()] = true
		if not groups.has(g):
			groups[g] = []
			order.append(g)
		(groups[g] as Array).append([lv, e])
	for li in Server.spell_lines.size():
		var line: Dictionary = Server.spell_lines[li]
		for sp in (line.spells as Array):
			if String(sp.get("kind", "spell")) == "style" or taught.has(String(sp.name).to_lower()):
				continue
			var ic: Array = Server.skill_icon("spell", int(sp.icon))
			add.call(String(line.name), int(sp.level), {"kind": "spell", "id": "srv:spell:%d:%d" % [li, int(sp.level)],
					"icon": int(ic[0]), "border": int(ic[1]), "name": String(sp.name)})
	var first := PanelSheets._first_skill()
	for i in Server.skills.size():
		var sk: Dictionary = Server.skills[i]
		if not int(sk.page) in [3, 4] or taught.has(String(sk.name).to_lower()):
			continue
		var spi := int(sk.get("special", 0xFE))
		var head := "SONGS" if int(sk.page) == 4 or spi == 0xFF else "BASELINE SPELLS"
		if spi >= 0 and spi < Server.skills.size() and int(Server.skills[spi].page) == 0:
			head = String(Server.skills[spi].name)
		var ic2: Array = Server.skill_icon("spell", int(sk.icon))
		add.call(head, int(sk.level), {"kind": "spell", "id": "srv:skill:%d" % (i - first), "icon": int(ic2[0]),
				"border": int(ic2[1]), "name": String(sk.name)})
	var out: Array = []
	for g in order:
		var rows: Array = groups[g]
		rows.sort_custom(func(a, b): return int(a[0]) < int(b[0]))
		out.append([g, rows])
	return out


func _fill_book() -> void:
	if _book_list == null or not is_instance_valid(_book_list):
		return
	for c in _book_list.get_children():
		c.queue_free()
	var specs := _specs()
	if specs.is_empty():
		_book_head.text = "SPELLBOOK"
		_book_sub.text = "ASKING THE SERVER..." if Server.active else "THE SPELLBOOK NEEDS THE SERVER"
		return
	var spec: Dictionary = {}
	if _book_spec == BASELINE:
		var base := _baseline()
		spec = {"index": BASELINE, "name": "Baseline", "level": PlayerData.level, "skills": base}
	for sp in specs:
		if int(sp.index) == _book_spec:
			spec = sp
	if spec.is_empty():                                    # your highest that teaches anything (Stealth teaches nothing)
		for sp in specs:
			if not (sp.skills as Array).is_empty() and (spec.is_empty() or int(sp.level) > int(spec.level)):
				spec = sp
	if spec.is_empty():
		spec = specs[0]
	_book_spec = int(spec.index)
	_book_head.text = String(spec.name).to_upper()
	# a specialization's own skills here; its baseline ones are on the BASELINE page
	var shown: Array = spec.skills if _book_spec == BASELINE else (spec.skills as Array).filter(func(k): return not String(k.group).ends_with("(BASE)"))
	var known := shown.filter(func(k): return bool(k.have)).size()
	_book_sub.text = ("YOUR LEVEL %d  -  %d OF %d KNOWN, NO TRAINING" if _book_spec == BASELINE else "LEVEL %d NOW  -  %d OF %d KNOWN") \
			% [int(spec.level), known, shown.size()]
	var use := _usable()
	# the smart heals (Server.smart_heal_entries) head the book of the specialization whose heals they cast
	var smart: Array = Server.smart_heal_entries()
	var names := {}
	for k in spec.skills:
		names[String(k.name)] = true
	if smart.any(func(s): return names.has(String(s.casts))):
		# two short lines, clipped to the column (owner 2026-11-13: one long line pushed the scroll bar out of the window)
		for t in [["AUTOMATIC HEALS", UiArt.GOLD], ["YOUR BEST OF EACH, ON WHOEVER NEEDS IT MOST", UiArt.DIM]]:
			var sl := UiArt.label(String(t[0]), 8, t[1])
			sl.custom_minimum_size = Vector2(COL3.y - 20, 12)
			sl.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			sl.clip_text = true
			sl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
			_book_list.add_child(sl)
		for s in smart:
			var srow := BookRow.new()
			srow.setup(s, 0, true, true, COL3.y - 20, String(s.smart).to_upper())
			_book_list.add_child(srow)
	# what you know that no specialization teaches (a Nightshade's Nightshade Magic ...), above any line picked (owner
	# 2026-12-06: "Anything that's baseline like that and not contained in a specialization needs to be placed at the
	# top of the spell window regardless of what spec line you've clicked on")
	for b in _loose():
		var bl := UiArt.label(String(b[0]).to_upper(), 8, UiArt.GOLD)
		bl.custom_minimum_size = Vector2(COL3.y - 20, 14)
		bl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		_book_list.add_child(bl)
		for d in (b[1] as Array):
			var brow := BookRow.new()
			brow.setup(d[1], int(d[0]), true, true, COL3.y - 20)
			_book_list.add_child(brow)
	var group := ""
	for k in shown:
		var g := String(k.group).trim_suffix(" (BASE)")
		if g != group:
			group = g
			var gl := UiArt.label(g.to_upper(), 8, UiArt.GOLD)
			gl.custom_minimum_size = Vector2(COL3.y - 20, 14)
			gl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
			_book_list.add_child(gl)
		var data: Dictionary = use.get(String(k.name).to_lower(), {})
		if data.is_empty():
			var ik: String = {"ability": "icon", "style": "style"}.get(String(k.kind), "spell")
			var ic: Array = Server.skill_icon(ik, int(k.icon))
			data = {"kind": String(k.kind) if String(k.kind) != "song" else "spell", "id": "", "icon": int(ic[0]),
					"border": int(ic[1]), "name": String(k.name)}
		var row := BookRow.new()
		row.setup(data, int(k.level), bool(k.have), String(k.group).ends_with("(BASE)"), COL3.y - 20)
		_book_list.add_child(row)
	if specs.size() > 0 and _train_sel < 0 and _sub == "spec":
		_train_sel = _book_spec


func _book_changed() -> void:
	if visible and page == "skills":
		_fill_training()
		_fill_book()
		_fill_left()


func _trainer_changed() -> void:
	if visible and page == "skills" and _sub == "realm":
		_fill_training()


func _skills_changed() -> void:
	if visible and page == "skills" and not _pending_book:
		_pending_book = true                              # (a new skill: the book again, once the lists settle)
		get_tree().create_timer(0.8).timeout.connect(func():
			_pending_book = false
			if visible and page == "skills":
				_fill_left()
				Server.request_book())


# ---------------------------------------------------------------- the inner parts

## The crossed sword and shield in the corner (GW2's Hero crest, in the client's gold).
class Crest extends Control:
	func _draw() -> void:
		var c := size * 0.5
		var g := UiArt.GOLD
		draw_line(c + Vector2(-9, 9), c + Vector2(9, -10), Color(0.75, 0.75, 0.8), 2.5, true)
		draw_line(c + Vector2(-6, 2), c + Vector2(-2, 6), g, 2.0, true)
		var shield := PackedVector2Array([c + Vector2(-2, -8), c + Vector2(9, -8), c + Vector2(9, 1), c + Vector2(3.5, 8),
				c + Vector2(-2, 1)])
		draw_colored_polygon(shield, Color(0.35, 0.3, 0.22))
		draw_polyline(shield + PackedVector2Array([shield[0]]), g, 1.5, true)


## The page list down the left: gold page names, their sub-pages under them; the open one lit.
class Nav extends Control:
	var panel
	const ROW := 22.0
	var _hover := -1

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	# each page a row of its own (owner 2026-11-12: the controller couldn't reach Specialization / Realm Skills - the
	# column was one element to it): the rows take the clicks, the column draws them
	func _ready() -> void:
		for i in PAGES.size():
			var r := NavRow.new()
			r.nav = self
			r.index = i
			r.position = Vector2(0, i * ROW)
			r.size = Vector2(size.x - 2, ROW)
			add_child(r)

	func _rows() -> Array:
		return PAGES

	func pick(i: int) -> void:
		if i >= 0 and i < PAGES.size():
			var id := String(PAGES[i][0])
			panel.show_page(panel._sub if id == "skills" else (panel._style_sub if id == "style" else id))
			if panel.page == "skills":
				panel._ask_server()

	func hover(i: int) -> void:
		if i != _hover:
			_hover = i
			queue_redraw()

	func _draw() -> void:
		var f := UiArt.font(true)
		draw_rect(Rect2(Vector2.ZERO, size), Parch.fill(self, Color(0.03, 0.03, 0.035, 0.45)))
		draw_line(Vector2(size.x - 1, 0), Vector2(size.x - 1, size.y), Color(0.45, 0.37, 0.22, 0.8), 1.0)
		for i in PAGES.size():
			var id := String(PAGES[i][0])
			var sub := int(PAGES[i][2]) == 1
			var on: bool = panel.page == id or (panel.page == "skills" and (id == "skills" or (sub and panel._sub == id))) \
					or (panel.page == "style" and (id == "style" or (sub and panel._style_sub == id))) \
					or (panel.page == "ecomp" and id == "equipment")
			var y := i * ROW
			if on and (sub or (id == "equipment" and panel.page == "equipment") or id == "ach"):
				draw_rect(Rect2(0, y + 2, size.x - 2, ROW - 4), Parch.fill(self, Color(1.0, 0.8, 0.35, 0.13)))
				draw_rect(Rect2(0, y + 2, 3, ROW - 4), Parch.fill(self, UiArt.GOLD_HI))
			elif i == _hover:
				draw_rect(Rect2(0, y + 2, size.x - 2, ROW - 4), Color(1, 1, 1, 0.05))
			var col := UiArt.GOLD_HI if on else (UiArt.CREAM if i == _hover else (UiArt.GOLD if not sub else UiArt.DIM))
			var txt := String(PAGES[i][1])
			var fs := 8 if sub else 10
			draw_string_outline(f, Vector2(22 if sub else 8, y + 15), txt.to_upper() if not sub else txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 2, Parch.shade(self, Color(0, 0, 0, 0.8)))
			draw_string(f, Vector2(22 if sub else 8, y + 15), txt.to_upper() if not sub else txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Parch.pen(self, col))


class NavRow extends Control:
	var nav
	var index := 0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			nav.pick(index)
			accept_event()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_ENTER:
			nav.hover(index)
		elif what == NOTIFICATION_MOUSE_EXIT and nav._hover == index:
			nav.hover(-1)


## A slot on the Hero doll: a click picks it (the backpack shows what fits), a drag or double-click as everywhere.
class HeroSlot extends InventorySheet.EquipSlot:
	var panel

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and not event.double_click:
			panel.pick_slot(slot)
			accept_event()
			return
		super._gui_input(event)

	func _draw() -> void:
		if panel and panel.filter_slot == slot:
			draw_rect(Rect2(Vector2(-2, -2), size + Vector2(4, 4)), UiArt.GOLD_HI, false, 2.0)
		if PlayerData.item_at(slot).is_empty():
			var nm := String(PlayerData.SLOT_NAMES.get(slot, "")).to_upper()
			var f := UiArt.font(true)
			draw_string(f, Vector2(0, size.y * 0.5 + 3), nm.substr(0, 6), HORIZONTAL_ALIGNMENT_CENTER, size.x, 6, Parch.pen(self, Color(0.6, 0.57, 0.52, 0.6)))


## A slot on the Style page's figure: a click picks it for the look list (nothing to drag or take off here).
class StyleSlot extends InventorySheet.EquipSlot:
	var panel

	func _dyeing() -> bool:
		return panel._style_sub == "dye" or (panel._swatches != null and panel.armed_dye >= 0)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if _dyeing():
				panel.dye_slot(slot)
			else:
				panel.pick_style_slot(slot)
			accept_event()
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT and panel.armed_dye >= 0:
			panel.arm_dye(panel.armed_dye)                    # (put the dye down)
			accept_event()

	func refresh() -> void:
		var it: Dictionary = panel._worn(slot) if panel else {}
		_icon.texture = ItemDb.icon(int(it.get("icon", 0))) if not it.is_empty() else null
		_rim.visible = false
		tooltip_text = String(it.get("name", "")).to_upper() if not it.is_empty() else String(PlayerData.SLOT_NAMES.get(slot, "")).to_upper()

	func _make_custom_tooltip(for_text: String) -> Object:
		if panel and panel.is_companion():
			return UiArt.label(for_text, 9, Color(0.30, 0.15, 0.08))   # (ink: the tooltip card is parchment)
		return super._make_custom_tooltip(for_text)

	func _notification(what: int) -> void:
		if panel == null or panel._swatches == null:
			return
		if what == NOTIFICATION_MOUSE_ENTER:
			panel.preview_dye(slot)
		elif what == NOTIFICATION_MOUSE_EXIT:
			panel.preview_dye(-1)

	func _get_drag_data(_p: Vector2) -> Variant:
		return null

	func _can_drop_data(_p: Vector2, _data: Variant) -> bool:
		return false

	func pad_actions() -> Array:
		if _dyeing() or (panel._style_sub == "dye"):
			panel.preview_dye(slot)                          # (the pad's pointer on it: the dye shown there)
			return [["a", "DYE IT", func(): panel.dye_slot(slot)], ["x", "PUT THE DYE DOWN", func(): panel.arm_dye(panel.armed_dye)]] \
					if panel.armed_dye >= 0 else [["a", "PICK A DYE FIRST"]]
		return [["a", "LOOKS FOR THIS SLOT", func(): panel.pick_style_slot(slot)]]

	func _draw() -> void:
		if panel and panel.style_slot == slot:
			draw_rect(Rect2(Vector2(-2, -2), size + Vector2(4, 4)), UiArt.GOLD_HI, false, 2.0)
		if panel and panel._worn(slot).is_empty():
			var nm := String(PlayerData.SLOT_NAMES.get(slot, "")).to_upper()
			var f := UiArt.font(true)
			draw_string(f, Vector2(0, size.y * 0.5 + 3), nm.substr(0, 6), HORIZONTAL_ALIGNMENT_CENTER, size.x, 6, Parch.pen(self, Color(0.6, 0.57, 0.52, 0.6)))


## A slot on your companion's figure (EQUIPMENT > Companion): a click picks it, a right-click takes back what you gave.
class CompSlot extends InventorySheet.EquipSlot:
	var panel

	func refresh() -> void:
		var it: Dictionary = Server.companion_item(slot)
		_icon.texture = ItemDb.icon(int(it.get("icon", 0))) if not it.is_empty() else null
		_rim.visible = false
		tooltip_text = String(it.get("name", "")).to_upper() if not it.is_empty() else String(PlayerData.SLOT_NAMES.get(slot, "")).to_upper()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_LEFT:
				panel.pick_comp_slot(slot)
			elif event.button_index == MOUSE_BUTTON_RIGHT and bool(Server.companion_item(slot).get("given", false)):
				Server.command("/style c take %d" % slot)
			accept_event()

	func _get_drag_data(_p: Vector2) -> Variant:
		return null

	func _can_drop_data(_p: Vector2, data: Variant) -> bool:
		return InventorySheet.is_item(data) and PlayerData.is_backpack(int(data.slot))

	func _drop_data(_p: Vector2, data: Variant) -> void:
		panel.comp_slot = slot
		panel.give_companion(int(data.slot))

	func _make_custom_tooltip(for_text: String) -> Object:
		# the piece's whole hover box, as your own pieces have (owner 2026-12-07, Bugs & Fixes: "I can't see the
		# tooltip for the item they're wearing, so I don't know what stats it has") - the server's delve of the
		# companion's slot (DetailDisplayHandler, type 11), asked when the pointer came onto it
		var it: Dictionary = Server.companion_item(slot)
		if Server.active and not it.is_empty():
			var d := Server.item_lines("c:%d" % slot)
			if not d.is_empty():
				var cap: Color = ItemTooltip.con_color(int(it.level), PlayerData.level) if it.has("level") else Color(0.30, 0.15, 0.08)
				return ItemTooltip.card(String(d.caption), d.lines, cap)
		return UiArt.label(for_text, 9, Color(0.30, 0.15, 0.08))   # (ink: the tooltip card is parchment)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_ENTER and Server.active and not Server.companion_item(slot).is_empty():
			Server.prefetch_detail("c:%d" % slot, 11, slot)

	func pad_actions() -> Array:
		var out := [["a", "WHAT FITS HERE", func(): panel.pick_comp_slot(slot)]]
		if bool(Server.companion_item(slot).get("given", false)):
			out.append(["x", "TAKE BACK", func(): Server.command("/style c take %d" % slot)])
		return out

	func _draw() -> void:
		if panel and panel.comp_slot == slot:
			draw_rect(Rect2(Vector2(-2, -2), size + Vector2(4, 4)), UiArt.GOLD_HI, false, 2.0)
		if Server.companion_item(slot).is_empty():
			var nm := String(PlayerData.SLOT_NAMES.get(slot, "")).to_upper()
			var f := UiArt.font(true)
			draw_string(f, Vector2(0, size.y * 0.5 + 3), nm.substr(0, 6), HORIZONTAL_ALIGNMENT_CENTER, size.x, 6, Parch.pen(self, Color(0.6, 0.57, 0.52, 0.6)))


## A square of your bags on EQUIPMENT > Companion: with its slot picked, a click (or the pad's A) gives the item to it.
class CompCell extends ModernBags.BagCell:
	var panel

	func _gui_input(event: InputEvent) -> void:
		if panel and panel.comp_slot >= 0 and event is InputEventMouseButton and event.pressed \
				and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT] and not PlayerData.entry(slot).is_empty():
			panel.give_companion(slot)
			accept_event()
			return
		super._gui_input(event)

	func pad_actions() -> Array:
		if panel and panel.comp_slot >= 0 and not PlayerData.entry(slot).is_empty():
			return [["a", "GIVE TO YOUR COMPANION", func(): panel.give_companion(slot)]]
		return [["a", "PICK A SLOT ON YOUR COMPANION FIRST"]]


## A dye's swatch: its colour (greyed if you've never had it), its charges (a dot for "for good"), the tier's edge;
## the picked one ringed. A click picks it.
class Swatch extends Button:
	var panel
	var color := 0
	var charges := -2
	var tier := 0

	static func make(p, c: int, name: String, t: int, n: int) -> Swatch:
		var w := Swatch.new()
		w.panel = p
		w.color = c
		w.tier = t
		w.charges = n
		w.custom_minimum_size = Vector2(27, 27)
		w.flat = true
		w.focus_mode = Control.FOCUS_ALL
		var none := StyleBoxEmpty.new()
		for k in ["normal", "pressed", "focus", "hover", "disabled"]:
			w.add_theme_stylebox_override(k, none)
		var have := c == 0 or n == -1 or n > 0
		w.tooltip_text = "%s\n%s\n%s" % [name.to_upper(), "" if c == 0 else String(TIER_NAMES[t]),
				"Always free" if c == 0 else ("Yours for good" if n == -1 else ("%d charge%s" % [n, "" if n == 1 else "s"] if n > 0
				else ("No charges left" if n == 0 else "Not found yet")))]
		if not have:
			w.modulate = Color(0.55, 0.55, 0.55, 0.3)          # (never had it, or none left: greyed)
		w.pressed.connect(func(): p.arm_dye(c))
		return w

	func pad_actions() -> Array:
		return [["a", "PICK THIS DYE", func(): panel.arm_dye(color)]]

	func _draw() -> void:
		var r := Rect2(Vector2(2, 2), size - Vector2(4, 4))
		var col: Color = Fig3Figure.dye(color) if color > 0 else Color(0.9, 0.88, 0.82)
		draw_rect(r, Color(minf(col.r, 1.0), minf(col.g, 1.0), minf(col.b, 1.0)))
		if color == 0:
			draw_line(r.position + Vector2(2, r.size.y - 2), r.position + Vector2(r.size.x - 2, 2), Color(0.6, 0.1, 0.1), 1.5)
		draw_rect(r, TIER_COLORS[tier] if color > 0 else Color(0.5, 0.5, 0.5), false, 1.0)
		if panel and panel.armed_dye == color:
			draw_rect(Rect2(Vector2.ZERO, size), UiArt.GOLD_HI, false, 2.0)
		var f := UiArt.font(true)
		if charges > 0:
			var txt := str(charges)
			draw_string_outline(f, Vector2(0, size.y - 3), txt, HORIZONTAL_ALIGNMENT_RIGHT, size.x - 3, 8, 2, Color(0, 0, 0, 0.9))
			draw_string(f, Vector2(0, size.y - 3), txt, HORIZONTAL_ALIGNMENT_RIGHT, size.x - 3, 8, Color.WHITE)
		elif charges == -1 and color > 0:
			draw_circle(Vector2(size.x - 6, size.y - 6), 2.5, UiArt.GOLD_HI)


## A look in the list: its icon and name; the one worn lit. A click (the pad's A) wears it.
class LookRow extends Button:
	var panel
	var id := ""

	static func make(p, look_id: String, model: int, text: String, worn: bool, w: float, on_pick := Callable()) -> LookRow:
		var r := LookRow.new()
		r.panel = p
		r.id = look_id
		r.custom_minimum_size = Vector2(w, 24)
		r.flat = true
		r.focus_mode = Control.FOCUS_ALL
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1.0, 0.8, 0.35, 0.16) if worn else Color(0, 0, 0, 0)
		sb.border_color = UiArt.GOLD_HI if worn else Color(0, 0, 0, 0)
		sb.border_width_left = 3 if worn else 0
		for k in ["normal", "pressed", "focus"]:
			r.add_theme_stylebox_override(k, sb)
		var hv := sb.duplicate() as StyleBoxFlat
		hv.bg_color = Color(1, 1, 1, 0.07) if not worn else sb.bg_color
		r.add_theme_stylebox_override("hover", hv)
		if model > 0:
			var ic := TextureRect.new()
			ic.texture = ItemDb.icon(Server.item_icon(model))
			ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			ic.stretch_mode = TextureRect.STRETCH_SCALE
			ic.position = Vector2(4, 2)
			ic.size = Vector2(20, 20)
			ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
			r.add_child(ic)
		var l := UiArt.label(text.to_upper(), 8, UiArt.GOLD_HI if worn else (UiArt.CREAM if model > 0 else UiArt.DIM))
		l.position = Vector2(30, 5)
		l.size = Vector2(w - 34, 14)
		l.clip_text = true
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.add_child(l)
		r.tooltip_text = text if not worn else text + " (worn)"
		if on_pick.is_valid():
			r.pressed.connect(on_pick)
		else:
			r.pressed.connect(func(): p.wear_look(look_id))
		return r


## An achievement on the ACHIEVEMENTS page: its name and points, what it asks, a bar while under way, its reward
## (coloured by the dye's tier). One earned with a title: click it to wear the title.
class AchRow extends Button:
	var a: Dictionary

	static func make(p, ach: Dictionary, w: float) -> AchRow:
		var r := AchRow.new()
		r.a = ach
		r.custom_minimum_size = Vector2(w, 48)
		r.flat = true
		r.focus_mode = Control.FOCUS_ALL
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1.0, 0.8, 0.35, 0.07) if ach.done else Color(0, 0, 0, 0.18)
		sb.border_color = Color(0.45, 0.37, 0.22, 0.5)
		sb.border_width_bottom = 1
		for k in ["normal", "pressed"]:
			r.add_theme_stylebox_override(k, sb)
		var hv := sb.duplicate() as StyleBoxFlat
		hv.bg_color = Color(1, 1, 1, 0.07)
		r.add_theme_stylebox_override("hover", hv)
		var fc := hv.duplicate() as StyleBoxFlat
		fc.border_color = UiArt.GOLD_HI
		fc.set_border_width_all(1)
		r.add_theme_stylebox_override("focus", fc)
		var done: bool = ach.done
		var nm := UiArt.label(String(ach.name).to_upper(), 9, UiArt.GOLD_HI if done else UiArt.CREAM)
		nm.position = Vector2(24, 3)
		nm.size = Vector2(w - 110, 14)
		nm.clip_text = true
		r.add_child(nm)
		var pts := UiArt.label("%d PTS" % int(ach.points) if int(ach.points) > 0 else "", 8, UiArt.GOLD if done else UiArt.DIM)
		pts.position = Vector2(w - 84, 4)
		pts.size = Vector2(78, 14)
		pts.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		r.add_child(pts)
		var desc := UiArt.label(String(ach.desc), 8, UiArt.DIM if not done else UiArt.CREAM)
		desc.position = Vector2(24, 17)
		desc.size = Vector2(w - 30, 13)
		desc.clip_text = true
		r.add_child(desc)
		var goal := int(ach.goal)
		var prog := int(ach.progress)
		var state := ""
		if done:
			state = "EARNED"
		elif goal > 1:
			state = "%d / %d" % [prog, goal]
		var st := UiArt.label(state, 8, Color(0.55, 0.85, 0.45) if done else UiArt.CREAM)
		st.position = Vector2(24 + (0 if done or goal <= 1 else 156), 31)
		st.size = Vector2(90, 13)
		r.add_child(st)
		var reward := String(ach.reward)
		if reward != "":
			var tier := int(ach.tier)
			var rl := UiArt.label(reward, 8, TIER_COLORS[clampi(tier, 0, 3)] if tier >= 0 else UiArt.GOLD)
			rl.position = Vector2(w - 300, 31)
			rl.size = Vector2(294, 13)
			rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			rl.clip_text = true
			r.add_child(rl)
		for c in r.get_children():
			(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		var tip := "%s - %s" % [ach.name, ach.desc]
		if reward != "":
			tip += "\nReward: " + reward
		if done and String(ach.title) != "":
			tip += "\nClick to wear the title \"%s\"." % ach.title
			r.pressed.connect(func(): p.wear_ach_title(String(ach.id)))
		r.tooltip_text = tip
		return r

	func _draw() -> void:
		# a diamond: filled gold once earned, an outline before
		var c := Vector2(12, 12)
		var pts := PackedVector2Array([c + Vector2(0, -6), c + Vector2(6, 0), c + Vector2(0, 6), c + Vector2(-6, 0)])
		if a.done:
			draw_colored_polygon(pts, UiArt.GOLD_HI)
		draw_polyline(pts + PackedVector2Array([pts[0]]), UiArt.GOLD, 1.2, true)
		var goal := int(a.goal)
		if not a.done and goal > 1:
			var f := clampf(float(a.progress) / float(goal), 0.0, 1.0)
			var bar := Rect2(24, 35, 150, 6)
			draw_rect(bar, Color(0, 0, 0, 0.55))
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * f, bar.size.y)), Color(0.85, 0.66, 0.28, 0.9))
			draw_rect(bar, Color(0.45, 0.37, 0.22, 0.8), false, 1.0)


## A backpack square on the Hero page: with a slot picked, one click (or a right-click) wears the item there; with
## none, a right-click wears it where it goes (the bags' own rule).
class HeroCell extends ModernBags.BagCell:
	var panel

	func _gui_input(event: InputEvent) -> void:
		if panel and panel.filter_slot >= 0 and event is InputEventMouseButton and event.pressed \
				and (event.button_index == MOUSE_BUTTON_RIGHT or (event.button_index == MOUSE_BUTTON_LEFT and not event.double_click)) \
				and not PlayerData.entry(slot).is_empty():
			PlayerData.move(slot, panel.filter_slot)
			accept_event()
			return
		super._gui_input(event)


## A copy of one quickbar: its ten slots (the same slots - drop a skill here and it's on the bar) and its page.
class MirrorBar extends Control:
	var bar := 0
	var panel
	var _slots: Array = []
	var _page: Label

	func build() -> void:
		var tag := UiArt.label("%d" % (bar + 1), 9, UiArt.GOLD_HI)
		tag.position = Vector2(0, 5)
		tag.size = Vector2(12, 14)
		add_child(tag)
		var prev := UiArt.button("<", Vector2(12, 22), 8)
		prev.position = Vector2(12, 2)
		prev.pressed.connect(func(): _bank(-1))
		add_child(prev)
		_page = UiArt.label("", 7, UiArt.CREAM)
		_page.position = Vector2(24, 7)
		_page.size = Vector2(12, 12)
		_page.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		add_child(_page)
		var nxt := UiArt.button(">", Vector2(12, 22), 8)
		nxt.position = Vector2(36, 2)
		nxt.pressed.connect(func(): _bank(1))
		add_child(nxt)
		for i in 10:
			var back := Panel.new()
			back.add_theme_stylebox_override("panel", ModernBags._box_style())
			back.position = Vector2(52 + i * 22.5, 1)
			back.size = Vector2(22, 22)
			back.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(back)
			var s := Quickbar.QuickSlot.new()
			s.bar = bar
			s.slot = i
			s.position = back.position + Vector2(1, 1)
			s.size = Vector2(20, 20)
			add_child(s)
			s._key.visible = false                          # (the key names don't fit; the bars on screen show them)
			_slots.append(s)
		PlayerData.changed.connect(refresh)
		tree_exiting.connect(func(): PlayerData.changed.disconnect(refresh))
		refresh()

	func bar_tooltip() -> String:
		return "QUICKBAR %d" % (bar + 1)

	func _bank(d: int) -> void:
		var ui: GameUI = panel.ui
		if ui and bar < ui.quickbars.size():
			ui.quickbars[bar].set_bank(PlayerData.quickbar_bank[bar] + d)
		refresh()

	func refresh() -> void:
		if _page:
			_page.text = str(PlayerData.quickbar_bank[bar] + 1)
		for s in _slots:
			s.refresh()


## One spellbook line: the icon, the name, the level that teaches it. Known: full colour, drag onto a bar,
## double-click to use, right-click for its information; not yet: greyed.
class BookRow extends Control:
	var data := {}
	var have := false

	func setup(d: Dictionary, level: int, known: bool, base: bool, w: float, right := "") -> void:
		data = d
		have = known
		custom_minimum_size = Vector2(w, 20)
		mouse_filter = Control.MOUSE_FILTER_STOP
		var ic := TextureRect.new()
		ic.texture = ItemDb.icon(int(d.get("icon", 0)))
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_SCALE
		ic.position = Vector2(2, 1)
		ic.size = Vector2(18, 18)
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(ic)
		if int(d.get("border", -1)) >= 0:
			var b := TextureRect.new()
			b.texture = ItemDb.border(int(d.border))
			b.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			b.stretch_mode = TextureRect.STRETCH_SCALE
			b.position = ic.position
			b.size = ic.size
			b.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(b)
		var l := UiArt.label(String(d.get("name", "")).to_upper(), 8, UiArt.CREAM if known else UiArt.DIM)
		l.position = Vector2(26, 3)
		l.size = Vector2(w - 56, 14)
		l.clip_text = true
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(l)
		var lv := UiArt.label(right if right != "" else ("L%d" if base else "%d") % level, 8, UiArt.GOLD if known else UiArt.DIM)
		lv.position = Vector2(w - 30, 3)
		lv.size = Vector2(26, 14)
		lv.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		lv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(lv)
		if not known:
			ic.modulate = Color(0.35, 0.35, 0.35, 0.9)          # greyed until learned (the owner: the reverse of the old window)
		if right != "":
			lv.position.x -= 14
			lv.size.x += 14
		tooltip_text = String(d.get("name", "")).to_upper() + ("" if known else
				("\nLEARNED AT LEVEL %d" if base else "\nLEARNED AT %d IN THIS SPECIALIZATION") % level)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_ENTER and Server.active and have and String(data.get("id", "")) != "":
			Server.prefetch_skill(data)

	func _make_custom_tooltip(for_text: String) -> Object:
		if have and String(data.get("id", "")) != "":
			return ItemTooltip.skill(data)
		var l := UiArt.label(for_text, 9, Color(0.30, 0.15, 0.08))   # (ink: the tooltip card is parchment)
		return l

	## The pad's buttons on a spellbook line (Pad): A uses it, X tells what it is, Y puts it on a controller button.
	func pad_actions() -> Array:
		if not have or String(data.get("id", "")) == "":
			return []
		var hero = get_parent()
		while hero and not (hero is ClassicWindow):
			hero = hero.get_parent()
		return [["a", "USE", func(): PlayerData.use_skill.emit(data)], ["x", "INFO", func(): PlayerData.skill_info.emit(data)],
				["y", "ASSIGN", func(): PadAssignScript.start(hero.get("ui") if hero else null, data)]]

	func _get_drag_data(_pos: Vector2) -> Variant:
		if not have or String(data.get("id", "")) == "":
			return null
		var prev := TextureRect.new()
		prev.texture = ItemDb.icon(int(data.icon))
		prev.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		prev.size = Vector2(32, 32) * get_global_transform().get_scale()
		set_drag_preview(prev)
		return data.duplicate()

	func _gui_input(event: InputEvent) -> void:
		if not have or String(data.get("id", "")) == "":
			return
		if event is InputEventMouseButton and event.pressed and event.double_click and event.button_index == MOUSE_BUTTON_LEFT:
			PlayerData.use_skill.emit(data)
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
			PlayerData.skill_info.emit(data)
			accept_event()
