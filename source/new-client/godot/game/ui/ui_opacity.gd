extends RefCounted
## UI TRANSPARENCY (owner 2026-12-04: "the option to adjust the transparency on the UI in the options menu. Perhaps
## under the Interface tab, there will be a submenu for UI transparency, and when you click on it, it brings up sliders
## to adjust the transparency on every window"): each parchment window and panel its own slider, from a sheet you
## can't see through (100%) down to a faint one (15%). The sheet fades, not the writing on it, so text stays
## readable. Kept in settings.cfg [ui_opacity] <id> = 0.15 .. 1.0. A window or panel says which slider is its own
## with the "ui_id" meta (ParchmentSkin sets it: a ClassicWindow's window_id, a panel's id).

const SECTION := "ui_opacity"
const LOWEST := 0.15

## [id, the name on its slider] - in the order the sliders show.
const WINDOWS := [
	["orb", "HEALTH ORB"], ["nameplate_own", "NAME PLATE AND EXPERIENCE"], ["target_win", "TARGET WINDOW"], ["hotbars", "HOTBARS"], ["compass", "COMPASS"],
	["channel", "SPELL CHARGE"], ["loot", "LOOT FEED"], ["wheel", "ORDERS AND MENU WHEEL"],
	["chat", "CHAT"], ["quests", "QUEST TRACKER"], ["events", "EVENT TRACKER"], ["party", "GROUP"],
	["calendar", "WEATHER AND CALENDAR"], ["menu", "MENU BUTTONS"], ["social_menu", "ITEM AND INTERACT MENUS"],
	["hero", "HERO"], ["bags", "INVENTORY"], ["journal", "JOURNAL"], ["info", "INFO"], ["trainer", "TRAINER"],
	["merchant", "MERCHANT"], ["companion_sell", "COMPANION SELLING"], ["vault", "VAULT"], ["exchange", "REALM EXCHANGE"],
	["options", "OPTIONS"], ["quiver", "QUIVER"], ["poisons", "POISONS"], ["potions", "POTIONS"], ["raid", "RAID"],
	["benefits", "BENEFITS"], ["siege", "SIEGE"], ["emblem", "EMBLEM"], ["guild", "GUILD"], ["ac_styles", "STYLES"],
	["guide", "GUIDE"], ["companion_sheet", "COMPANION"], ["map", "MAP"], ["combat_bits", "CAST AND COMBAT BARS"],
	["tooltips", "TOOLTIPS AND SMALL MENUS"], ["hardcore", "HARDCORE"], ["release", "DEATH (RELEASE)"],
	["reputation", "REPUTATION"], ["warmap", "WAR MAP"],
	["tiertune", "TIER TUNING"], ["zonemark", "ZONE MARKS"], ["conc", "CONCENTRATION"]]

static var _cache := {}
static var _loaded := false


static func value(id: String) -> float:
	if not _loaded:
		_loaded = true
		var cfg: ConfigFile = UiArt.load_settings()
		if cfg.has_section(SECTION):
			for k in cfg.get_section_keys(SECTION):
				_cache[k] = clampf(float(cfg.get_value(SECTION, k, 1.0)), LOWEST, 1.0)
	return float(_cache.get(id, 1.0))


## A slider moved: kept, and every window or panel with that id shown at once.
static func set_value(id: String, v: float, tree: SceneTree) -> void:
	v = clampf(v, LOWEST, 1.0)
	value(id)
	_cache[id] = v
	var cfg: ConfigFile = UiArt.load_settings()
	cfg.set_value(SECTION, id, v)
	UiArt.save_settings(cfg)
	if tree:
		for n in tree.root.find_children("*", "Control", true, false):
			if n.get_meta("ui_id", "") == id:
				apply(n)


## The sheet under a window or panel at its slider's value.
static func apply(c: Control) -> void:
	if c == null or not c.has_meta("ui_id"):
		return
	var a := value(String(c.get_meta("ui_id")))
	var sheet: Control = null
	if c is ClassicWindow and c.get("frame") is Control:
		sheet = c.get("frame")
	else:
		sheet = c.get_node_or_null("Paper")
	if sheet:
		if sheet.material is ShaderMaterial:
			(sheet.material as ShaderMaterial).set_shader_parameter("fade", a)
		else:
			sheet.modulate.a = a
	for rod in ["Rod0", "Rod1"]:                       # (the Hero scroll's wooden rods fade with it)
		var r := c.get_node_or_null(rod) as Control
		if r:
			r.modulate.a = a
