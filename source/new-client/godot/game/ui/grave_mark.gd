extends RefCounted
## Your own gravestone on the map and the minimap (owner 2026-12-07, Bugs & Fixes: "Graves on standard server: When you
## die, have a grave marker placed on your map/minimap to show where it is"). The server says where it stands
## ("#GRAVE|zone|x|y", zone metres - GraveMarks.cs) when it is raised and when you come into the world with one standing,
## and "#GRAVE|" once you have prayed at it. The Hardcore graveyards' marks are hc_ui.gd's.

static var mark := {}                        # {zone, x, z (zone metres)} or {}


static func receive(text: String) -> void:
	var f := text.split("|")
	if f.size() >= 3 and String(f[0]) != "":
		mark = {"zone": int(f[0]), "x": float(f[1]), "z": float(f[2])}
	else:
		mark = {}


## Its place in zone units (map_window's frac functions take units: metres / 0.025), or Vector2.INF if not in zone z.
static func units_in(z: int) -> Vector2:
	if mark.is_empty() or int(mark.zone) != z:
		return Vector2.INF
	return Vector2(float(mark.x), float(mark.z)) / 0.025


## An arched headstone with a dark rim and a red band (yours), its foot at `at`; k scales it.
static func draw_stone(ci: CanvasItem, at: Vector2, k := 1.0) -> void:
	var pts := PackedVector2Array()
	for i in 9:
		var a := PI + PI * float(i) / 8.0
		pts.append(at + Vector2(cos(a) * 4.0, -6.0 + sin(a) * 4.0) * k)
	pts.append(at + Vector2(4.0, 4.0) * k)
	pts.append(at + Vector2(-4.0, 4.0) * k)
	var rim := PackedVector2Array()
	var c := at + Vector2(0, -2.0) * k
	for q in pts:
		rim.append(c + (q - c) * 1.32)
	ci.draw_colored_polygon(rim, Color(0.05, 0.03, 0.02))
	ci.draw_colored_polygon(pts, Color(0.88, 0.87, 0.82))
	ci.draw_rect(Rect2(at + Vector2(-4.0, 1.0) * k, Vector2(8.0, 2.2) * k), Color(0.72, 0.1, 0.08))
	ci.draw_line(at + Vector2(0, -8.0) * k, at + Vector2(0, -1.5) * k, Color(0.25, 0.22, 0.2), maxf(1.0, k))
	ci.draw_line(at + Vector2(-2.2, -5.6) * k, at + Vector2(2.2, -5.6) * k, Color(0.25, 0.22, 0.2), maxf(1.0, k))


## The map window's drawing: the stone where your grave stands in the zone shown.
static func draw_on_map(ci: CanvasItem, zone_id: int, frac: Callable, area: Vector2) -> void:
	var u := units_in(zone_id)
	if u == Vector2.INF:
		return
	var f: Vector2 = frac.call(u)
	if f.x < 0.0 or f.y < 0.0 or f.x > 1.0 or f.y > 1.0:
		return
	draw_stone(ci, f * area, 1.25)
