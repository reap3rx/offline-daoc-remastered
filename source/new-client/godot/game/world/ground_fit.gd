extends RefCounted
## GROUND FIT (owner 2026-12-18: "the objects we placed via the scripts quit floating ... auto rotation for some
## objects like bedrolls"; the survey: half the zone builds' props hung 10 cm or more over the ground somewhere - set by
## the server's height, or by the ground under their middle on a slope). An object is fitted to the ground under its
## whole base, sampled every half metre:
##   FLAT    (sacks, bedrolls, hides, crates, chests, kegs, barrels, loot): laid along the ground, up to 25 degrees
##   LONG    (fences, logs, carts): tilted along the slope so both ends touch, up to 20 degrees
##   UPRIGHT (torches, standing stones, tents, haystacks, fires, pots, bushes, buildings): upright, or leaning a few
##           degrees with the slope (canvas, straw)
##   TREE    (the scenes' trees): upright, on the ground under its trunk only
## and then lowered until no part of its base hangs over the ground (the uphill side goes into the earth a little, as
## a stone or a tent pegged on a slope does), `sink` metres further in.
## Used by ServerWorld (the server's objects) and ZoneLoader (zone_additions.json); the fit survey checks the result
## (claude-work/qa/fit: every object, every half metre).

enum { FLAT, LONG, UPRIGHT, TREE }

const SAMPLE_M := 0.5
const MAX_SAMPLES := 12              # a side (a big piece: coarser)
const TILT_FLAT := 25.0
const TILT_LONG := 20.0
const TILT_UPRIGHT := 6.0            # (a tent or a haystack leans a little with the slope, as pegged canvas does)
const TRUNK_M := 1.2                 # a tree stands on its trunk, not its crown's shadow

## Models whose kind the box would guess wrong (the zone builds' own pieces, ZoneProps).
const KIND := {
	1561: UPRIGHT, 1468: UPRIGHT, 1469: UPRIGHT, 1470: UPRIGHT, 1471: UPRIGHT,     # torch, standing stones
	3401: UPRIGHT, 3402: UPRIGHT, 3403: UPRIGHT, 3404: UPRIGHT, 3408: UPRIGHT,     # tents
	3480: UPRIGHT, 4210: TREE, 479: UPRIGHT,                                        # haystack, blackthorn, stretched hide
	32011: FLAT, 32012: FLAT, 32013: FLAT, 32014: FLAT, 32015: FLAT, 32016: FLAT, 32017: FLAT,   # campfire rings
	3405: LONG, 3406: LONG, 32033: LONG, 32034: LONG, 4222: LONG,                   # carts, a broken fence
	3470: FLAT, 1563: FLAT, 1565: FLAT, 3473: FLAT, 3474: FLAT, 1542: FLAT, 1560: FLAT,   # sack, bedroll, hides, crate, chest, barrel, keg
}


## The kind of a piece by its model number, or (unknown) by its box: low and wide lies flat, long and low tilts along
## its length, the rest stands upright.
static func kind_of(model: int, box: AABB) -> int:
	if KIND.has(model):
		return int(KIND[model])
	var w := maxf(box.size.x, box.size.z)
	var n := minf(box.size.x, box.size.z)
	if box.size.y <= 0.6 * n or box.size.y < 0.45:
		return FLAT
	if w >= 2.2 * n and box.size.y <= 0.6 * w:
		return LONG
	return UPRIGHT


## The box of a node's meshes in its own frame (collision pieces left out); empty when it has none.
static func box_of(n: Node3D) -> AABB:
	var out := AABB()
	var first := true
	var inv := n.global_transform.affine_inverse() if n.is_inside_tree() else Transform3D.IDENTITY
	for m in n.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi.mesh == null or String(mi.name).begins_with("collision"):
			continue
		var xf: Transform3D = (inv * mi.global_transform) if n.is_inside_tree() else _rel(n, mi)
		var b: AABB = xf * mi.mesh.get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out


static func _rel(root: Node3D, n: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var c: Node = n
	while c != null and c != root:
		if c is Node3D:
			xf = (c as Node3D).transform * xf
		c = c.get_parent()
	return xf


## Where a piece stands: its transform (yaw turned, tilted for its kind, lowered onto the ground). `box` is its box in
## its own frame (unscaled - `scale` applies), `at` where it stands (x, z; y unused), `ground` a Callable(x, z) -> the
## ground's height there.
static func fit(box: AABB, at: Vector3, yaw: float, kind: int, ground: Callable, sink := 0.03, scale := 1.0) -> Transform3D:
	var b := AABB(box.position * scale, box.size * scale)
	if kind == TREE:
		var c := b.get_center()
		b = AABB(Vector3(c.x - TRUNK_M * 0.5, b.position.y, c.z - TRUNK_M * 0.5), Vector3(TRUNK_M, b.size.y, TRUNK_M))
	var yb := Basis(Vector3.UP, yaw)
	var nx := clampi(ceili(b.size.x / SAMPLE_M), 1, MAX_SAMPLES)
	var nz := clampi(ceili(b.size.z / SAMPLE_M), 1, MAX_SAMPLES)
	var pts: Array[Vector3] = []          # the base's points in the piece's (yaw-turned) frame, with the ground there
	for ix in nx + 1:
		for iz in nz + 1:
			var l := Vector3(b.position.x + b.size.x * ix / nx, b.position.y, b.position.z + b.size.z * iz / nz)
			var w := at + yb * Vector3(l.x, 0.0, l.z)
			pts.append(Vector3(l.x, float(ground.call(w.x, w.z)), l.z))
	# the tilt: a plane through the ground under the base (least squares: g = a x + c z + d), as far as the kind allows
	var tilt := Basis.IDENTITY
	if kind != TREE and pts.size() >= 3:
		var sx := 0.0
		var sz := 0.0
		var sg := 0.0
		for p in pts:
			sx += p.x
			sz += p.z
			sg += p.y
		var n := float(pts.size())
		var mx := sx / n
		var mz := sz / n
		var mg := sg / n
		var xx := 0.0
		var zz := 0.0
		var xz := 0.0
		var xg := 0.0
		var zg := 0.0
		for p in pts:
			var dx := p.x - mx
			var dz := p.z - mz
			var dg := p.y - mg
			xx += dx * dx
			zz += dz * dz
			xz += dx * dz
			xg += dx * dg
			zg += dz * dg
		var det := xx * zz - xz * xz
		var a := 0.0
		var c := 0.0
		if absf(det) > 1e-6:
			a = (xg * zz - zg * xz) / det
			c = (zg * xx - xg * xz) / det
		elif xx > 1e-6:
			a = xg / xx
		elif zz > 1e-6:
			c = zg / zz
		var lim := deg_to_rad(TILT_FLAT if kind == FLAT else (TILT_LONG if kind == LONG else TILT_UPRIGHT))
		if kind == LONG:
			# (along its length only: a cart or a fence stays level across)
			if b.size.x >= b.size.z:
				c = 0.0
			else:
				a = 0.0
		var up := Vector3(-a, 1.0, -c).normalized()
		var ang := up.angle_to(Vector3.UP)
		if ang > lim:
			up = Vector3.UP.slerp(up, lim / ang)
		if ang > 0.001:
			var axis := Vector3.UP.cross(up).normalized()
			tilt = Basis(axis, Vector3.UP.angle_to(up))
	var basis := yb * tilt
	# lowered until no point of the base hangs over the ground
	var y := INF
	for p in pts:
		var lp := basis * Vector3(p.x, b.position.y, p.z)
		y = minf(y, p.y - lp.y)
	return Transform3D(basis.scaled(Vector3.ONE * scale), Vector3(at.x, y - sink, at.z))
