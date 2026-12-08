extends RefCounted
## Quest pins (claude 2026-12-06; owner: "I'd like quests to be labeled in your tracker, 1, 2, 3, etc. Depending on
## what order they are in your tracker. Then, on your minimap, the quest location dot would be bigger with a 1, 2, or 3
## in it ... I would like multiple tracked quests to appear on the map and minimap"). (No class_name: preloaded where
## used - new scripts are not in the class cache.)
## The server sends every story quest's current goal at once - "#QMK|[{q, goal, region, x, y, z, r}]" (region units;
## StoryQuestManager.PushPins) - and the quest log (modern_hud QuestLog) records the order it lists the tracked ones
## in; a pin's number is its quest's place there. A goal in the region you're in can be placed from anywhere in it
## (across zone borders); one in another region can't be pointed at - its zone's name is said instead.

static var raw: Array = []                  # the server's list, as sent
static var order: Array = []                # the tracker's quest names, top to bottom (QuestLog._lay)
static var received_ms := 0

const COLOURS := [Color(1.0, 0.82, 0.25), Color(0.35, 0.85, 1.0), Color(1.0, 0.45, 0.55), Color(0.55, 1.0, 0.45),
		Color(0.78, 0.55, 1.0), Color(1.0, 0.6, 0.2)]


static func receive(text: String) -> void:
	var d = JSON.parse_string(text)
	raw = d if d is Array else []
	received_ms = Time.get_ticks_msec()


static func key(title: String) -> String:
	return JournalWindow.track_name(title).to_lower()


static func colour(n: int) -> Color:
	return COLOURS[(n - 1) % COLOURS.size()] if n >= 1 else Color(0.95, 0.2, 0.15)


## The tracked goals, numbered: [{n, title, goal, region, x, y, z, r}] - the tracker's order (only those it shows);
## before it has drawn, every tracked quest the server sent, in its order.
static func numbered() -> Array:
	var by := {}
	for p in raw:
		if p is Dictionary and JournalWindow.is_tracked(String(p.get("q", ""))):
			by[key(String(p.get("q", "")))] = p
	var out := []
	if not order.is_empty():
		for i in order.size():
			var p = by.get(String(order[i]).to_lower())
			if p != null:
				out.append(_pin(i + 1, p))
	else:
		var i := 0
		for k in by:
			i += 1
			out.append(_pin(i, by[k]))
	return out


static func _pin(n: int, p: Dictionary) -> Dictionary:
	return {"n": n, "title": String(p.get("q", "")), "goal": String(p.get("goal", "")), "region": int(p.get("region", 0)),
			"x": float(p.get("x", 0)), "y": float(p.get("y", 0)), "z": float(p.get("z", 0)), "r": float(p.get("r", 0))}


## The number the tracker shows a quest with (0: none).
static func number_of(title: String) -> int:
	var k := key(title)
	for i in order.size():
		if String(order[i]).to_lower() == k:
			return i + 1
	return 0


## A pin in a zone's metres (that zone's corner the origin) when it lies in the zone's region; else INF.
static func local(pin: Dictionary, zid: int) -> Vector3:
	var z: Dictionary = Server.zone_info(zid)
	if z.is_empty() or int(z.get("region", -1)) != int(pin.region):
		return Vector3.INF
	return Server.to_local(zid, float(pin.x), float(pin.y), float(pin.z))


## Where a pin is, in words, when it can't be pointed at from here ("in Lough Derg"); "" when it can.
static func elsewhere(pin: Dictionary, zid: int) -> String:
	if local(pin, zid) != Vector3.INF:
		return ""
	var zz: int = Server.zone_at(int(pin.region), float(pin.x), float(pin.y))
	var name := String(Server.zone_info(zz).get("name", "")) if zz >= 0 else ""
	return "in " + name if name != "" else "elsewhere"


## A numbered pin: a dark rim, its colour, its number. s scales it (1: a 9 px radius), a its opacity.
static func draw_pin(ci: CanvasItem, at: Vector2, n: int, s := 1.0, a := 1.0) -> void:
	var col := colour(n)
	var r := 9.0 * s
	ci.draw_circle(at, r + 2.0 * s, Color(0.05, 0.03, 0.0, 0.85 * a))
	ci.draw_circle(at, r, Color(col.r, col.g, col.b, a))
	ci.draw_arc(at, r, 0.0, TAU, 24, Color(1, 1, 1, 0.55 * a), 1.0)
	var f := UiArt.font(true)
	var fs := maxi(6, int(round(12.0 * s)))
	var t := str(n)
	var w := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	ci.draw_string(f, at + Vector2(-w.x * 0.5, fs * 0.36), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.08, 0.05, 0.02, a))
