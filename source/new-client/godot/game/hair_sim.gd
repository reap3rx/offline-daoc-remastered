## Long hair as a few strands of cloth (claude 2026-12-14, owner: "hair that has a lot of movement, but no bounce so
## it looks like it flows along the back and shoulders"). The player's own figure and their companion's only
## (Fig3Figure.cloth_sim); everyone else keeps the shader's sway (Fig3Figure.Sway).
##
## Built from the worn style itself when it is put on, nothing placed by hand: the part of the hair hanging below the
## head bone is split by the pieces it is made of (joined again where their lower parts touch: two braids stay two) into
## sheets, each a few columns across and a few rows down (one column: a chain - a ponytail, a braid). Each sheet's top
## row hangs from the head; the rest is a light, heavily damped cloth (FigureCloth's cloak's solver, smaller) lying
## over the head, neck, shoulders, back, cloak and the gear on the back. The hair's own mesh is re-skinned onto the
## sheet's bones (added to the figure's skeleton once, a fixed pool), blended into the head bone just below where it
## starts to hang. Ticked by FigureCloth after the cloak (it lies over it).
extends RefCounted

const CC := preload("res://game/cloak_cloth.gd")
const BONE_NAME := "Hair Sim %02d"
const POOL := 128                            # bones added to a skeleton for this (the sheets share them)
const MIN_HANG_M := 0.09                     # m: hair hanging less than this below where it starts: no sim (short)
const ROOT_UP_M := 0.035                     # m: above the head bone the hanging part starts
const BLEND_M := 0.025                       # m: past its root, over this, the head's hold on a lock eases off
const ROW_M := 0.055                         # m: about this between rows
const MAX_ROWS := 6                          # rows below the hanging top (which is pinned)
const COL_M := 0.14                          # m across: about this between columns
const MAX_COLS := 4
const FREE_M := 0.022                        # m: hair further than this off the scalp (or below the hairline) is free
const MIN_LEN_M := 0.05                      # m: a free part shorter than this stays with the head
const SHORT_M := 0.12                        # m: ... shorter than this keeps its shape and only sways (a fringe)
const TIE_M := 0.07                          # m: parts rooted this close together are one lock (a ponytail's cards)
const GAP_M := 0.012                         # m: a lock's lower parts further apart than this are two (twin braids)
const TIED_M := 0.11                         # m: a lock narrower than this halfway down is tied: one heavier strand
const RIDER_M := 0.03                        # m: a loose piece (a band, a bead) rides the hair this near it
const KEEP_TIED := 0.5                       # per step: a tied lock's pull back to its shape, less down to the tip
const BEND_TIED := 0.45                      # a tied lock's links two rows apart (it bends as one)
const KEEP_SHORT := 0.45                     # per step: a short lock's pull back to its shape
const TIED_DAMP := 1.35                      # a tied lock's damping and air, against a loose one's (heavier)
const TIED_AIR := 0.6
const LOCK_GAP := 0.035                      # m: two locks' points keep this far apart
const STEP_H := 1.0 / 60.0
const MAX_STEPS := 6
const MAX_DT := 0.1
const ITERS := 3
const GRAVITY := 9.81
const DAMP_BODY := 10.0                      # /s: toward the head's own speed (a swing dies out: no bounce)
const DRAG_AIR := 0.5                        # /s: toward the air's (a run lays it back ~30 deg)
const DAMP_ABS := 0.0                        # /s: plain damping on top
const STRUCT_K := 1.0
const ACROSS_K := 0.8                        # the links across a sheet (locks part a little)
const BEND_K := 0.12                         # the links two rows apart (low: it bends with the back)
const TETHER_SLACK := 1.02
const KEEP_ROOT := 0.3                       # per step, the row below the top drawn this share back to its rest shape on
                                             # the head (less each row down, none at the tips): no kink where it hangs
const HAIR_R := 0.02                         # m: the hair's thickness round a point
const MAX_REL_SPEED := 5.0
const VB_TAU := 0.1
const TELEPORT_M := 2.0
const SETTLE_STEPS := 12
const WIND_MPS := 1.2

var fc                                       # FigureCloth
var fig: Node3D
var sk: Skeleton3D
var ok := false
var _key := 0                                # the style it was built for (0: none)
var _head := -1
var _neck := -1
var _ua := PackedInt32Array()                # the upper arms (the shoulders' capsule)
var _scale := 1.0                            # m per skeleton unit
var _n := 0
var _cols := PackedInt32Array()              # per sheet: columns, rows (with the pinned top), first particle
var _rows := PackedInt32Array()
var _first := PackedInt32Array()
var _rest := PackedVector3Array()            # skeleton space, as the hair rests
var _pin_local := PackedVector3Array()       # per particle (top row only used): in the head bone's space
var _bind_basis: Array[Basis] = []           # per particle: its bone's rest turn, its rest run down (skeleton space)
var _rest_down := PackedVector3Array()
var _across_local := PackedVector3Array()    # per particle: the way across the hair, in the head bone's space
var _x := PackedVector3Array()
var _v := PackedVector3Array()
var _p0 := PackedVector3Array()
var _w := PackedFloat32Array()
var _tl := PackedFloat32Array()              # per particle: its column's length down to it (m)
var _keep := PackedFloat32Array()            # per particle: its pull back to its rest shape a step
var _ci := PackedInt32Array()
var _cj := PackedInt32Array()
var _cl := PackedFloat32Array()              # rest length (skeleton units)
var _ck := PackedFloat32Array()
var _wid := PackedInt32Array()               # per vertex of the style (as built): its welded point
var _vlock := PackedInt32Array()             # per welded point: its lock (-1: fixed), column (0..), length along (m)
var _vcol := PackedFloat32Array()
var _varc := PackedFloat32Array()
var _arc := PackedFloat32Array()             # (building)
var _src := PackedInt32Array()
var _hk := PackedFloat32Array()
var _hv := PackedInt32Array()
var _lk_tied := PackedInt32Array()           # per lock: tied, short, its columns' lengths (m)
var _lk_short := PackedInt32Array()
var _slide := false                           # hand-made HD styles (owner 2026-12-16): clumps slide through each other, no lock gap
var _lk_mass := PackedFloat32Array()         # per lock: how much hair is in it (the HD styles: a thick ponytail ~3, a wisp ~0.5)
var _lk_len: Array = []
var _plock := PackedInt32Array()             # per particle: its lock
var _dmul := PackedFloat32Array()            # per particle: damping and air against a loose lock's
var _amul := PackedFloat32Array()
var _place_r := 0.0                          # skel units: a point further than this from every particle stays on the head
var _par := PackedInt32Array()               # (building: the pieces' union-find)
var _skull_local := Vector3.ZERO             # the skull's middle in the head bone's space, its radius (skel units)
var _skull_r := 0.0
var _neck_r := 0.0
var _sh_r := 0.0
var _reset := true
var _vb := Vector3.ZERO
var _c_prev := Vector3.INF
var _pf_prev := -1
var _held_dt := 0.0
var _hp_prev := Transform3D.IDENTITY
var _hp_ok := false
# (claude 2026-12-16, owner: hand-made hair "never flips around violently, even when turning quickly" - as Dragon's
# Dogma 2): for the hand-made styles the hair is carried most of the way round with the body's turns, feels the body's
# speed smoothed, and no joint bends further than a limit from the sculpted pose (round 2: carrying it with the body's
# moves too, on top of its own speed, pushed it ahead of the body - flung up and forward on every run)
# (claude 2026-12-16 round 2, owner: it "crimped" - the joints pulled toward fixed places squeezed the strands; "the
# default shape what it returns to (gravity doesn't push it down from it), only momentum takes it lower", weighty, left
# and right movement, no bounce): the hand-made styles as spring bones - every joint only turns (its length never
# changes), springs back toward the sculpted pose carried down from the joint above (bend the root and the rest of the
# strand comes with it in its shape), no gravity, damped near critically (no bounce)
# (round 3: in the world, a body running at 5 m/s moved 8 cm a frame past where the springs pulled - the hair flung to its
# limits. Now each strand is carried with its root, and feels only the body's speeding up, slowing and turning, smoothed
# and capped, and a head wind as it runs)
const H_OMEGA_ROOT := 21.0                   # rad/s: how quickly a joint swings back to the pose, at the root ... tip
const H_OMEGA_TIP := 14.0                    # (owner round 3: "lighter at the tips, about where it is at the root")
const H_OMEGA_SHORT := 24.0                  # a bang: quicker back to its shape
const H_ACC_MAX := 17.0                      # m/s2: the most of the body's speeding up / slowing the hair feels
const H_HEADWIND := 0.37                     # /s: running lays it back a little
const H_FOLLOW := 0.5                        # how much a joint's pose follows the joint above's bend (0: its own place on the head)
var _ab := Vector3.ZERO
var _turn_pending := Quaternion.IDENTITY     # the share of the head's turn each strand is carried round its root with
const H_ZETA := 1.0                          # damping (1: no overshoot at all), at the root ... the tip
const H_ZETA_TIP := 0.95                     # (owner round 4: "too floaty ... fall back into place faster": springs 1.5x quicker, the pushes on it 2.25x, so it swings as far; round 5: "still a bit floaty" - 1.3x again, pushes 1.7x)
const H_TURN_CARRY := 0.85
const H_VB_TAU := 0.14                       # s: the body's speed as the hair feels it, smoothed over this
const H_LIM_ROOT := 45.0                     # degrees from the sculpted pose a joint may bend, at the root ... at the tip
const H_LIM_TIP := 85.0
const H_DAMP := 1.25                         # heavier: slower to swing, the air moves it less
const H_AIR := 0.55
const H_MAX_REL := 5.0                       # m/s
const H_CLOAK_GAP := 0.015                   # m: a strand's middle kept this far out of the cloak at most
const H_HAIR_R := 0.006                      # m: a clump's middle from the body (its own thickness is in the mesh)
var _up := PackedInt32Array()                # per particle: the one above it in its column (-1: the pinned top)
var _lim := PackedFloat32Array()             # per particle: cos of how far it may bend from the pose
var _om := PackedFloat32Array()              # per particle: its spring (rad/s), its damping
var _zeta := PackedFloat32Array()
var _srcap := PackedFloat32Array()           # per particle: the skull's radius it keeps out of (skel units; its own rest)
var flip_mean := 0.0                         # degrees: the joints' mean from the pose (tests)
var stretch := 0.0                           # share: furthest a joint's length strayed from its own (tests)
var builds := 0                               # (tests: how often the sim was built)
var flip := 0.0                              # degrees: furthest a joint sat from its sculpted pose (tests)
const TURN_CARRY := 0.75                     # share of the head's turn the hair is carried round with (no whip)
var _base := -1
var _skinned: Array = []                     # [MeshInstance3D, its own mesh, own skin, sim mesh, sim skin]
var _grid_on := false
var _want := false
var _swap_pending := false
static var _cache := {}
static var prof_us := 0
static var prof_n := 0
static var measure := false
static var dbg_no_body := false
static var dbg_freeze := false
static var dbg_lock := -1
static var dbg_drag := -1.0
static var dbg_no_hand := false                # (tests: the hand-made styles on the old settings, to compare)
var pen := 0.0                               # m: deepest a point sat in the head, neck, shoulders or back (tests)


func live() -> bool:
	return ok and _grid_on


## Off (no long hair, a helm, the sim not wanted): the hair's own meshes back.
func off() -> void:
	_want = false
	_reset = true
	_queue_swap()


func tick(dt: float, fresh: bool) -> void:
	var t0 := Time.get_ticks_usec()
	_tick(dt, fresh)
	prof_us += Time.get_ticks_usec() - t0
	prof_n += 1


func _tick(dt: float, fresh: bool) -> void:
	var hm: ShaderMaterial = fig.get("_hair_mat")
	var key := 0
	if hm != null:
		# (owner 2026-12-16: drawing or sheathing a weapon "hangs up briefly" and the hair "disappears for a frame or
		# two" - the figure redoes its hair then, with a new material each time: keyed on the material, the whole sim
		# was rebuilt. Keyed on the hair meshes themselves and the look, the material may change freely.)
		var ids := []
		for mi in _hair_meshes(hm):
			ids.append(mi.get_instance_id())
		if not ids.is_empty():
			key = hash([ids, fig.look.get("hair", 0), fig.look.get("hair_fit", {}), fig.look.get("hd", false),
					fig.get("_helm_hair") if fig.get("_helm") != null else 0])
	if key != _key:
		_key = key
		ok = false
		_want = false
		_queue_swap()
		if key != 0:
			_build(hm)
			if ok:
				_reskin.call_deferred()
		_reset = true
	if not ok:
		return
	_want = true
	_queue_swap()
	if fresh:
		_reset = true
	var skx := sk.global_transform
	var hp := skx * sk.get_bone_global_pose(_head)
	var pins := PackedVector3Array()
	pins.resize(_n)
	var c := Vector3.ZERO
	var np := 0
	for s in _cols.size():
		for k in _cols[s]:
			var i := _first[s] + k
			pins[i] = hp * _pin_local[i]
			c += pins[i]
			np += 1
	c /= maxf(np, 1)
	_scale = skx.basis.get_scale().y
	if _reset or _c_prev == Vector3.INF or c.distance_to(_c_prev) > TELEPORT_M:
		_hang(hp)
		_hp_prev = hp
		_hp_ok = true
		_c_prev = c
		_vb = Vector3.ZERO
		_reset = false
		_pose()
		return
	if dbg_freeze:                                # (tests: the hair held exactly at rest on the head - the skinning alone)
		var rel := hp * sk.get_bone_global_rest(_head).affine_inverse()
		for i in _n:
			_x[i] = rel * _rest[i]
		_pose()
		return
	# (as the cloak: the player's figure moves in physics ticks - wait for the next)
	var pf := Engine.get_physics_frames()
	if bool(fig.get_meta("cloth_ticked", false)) and pf == _pf_prev and _held_dt < 0.034:
		_held_dt += dt
		_pose()
		return
	_pf_prev = pf
	dt = minf(dt + _held_dt, MAX_DT)
	_held_dt = 0.0
	if dt <= 0.0:
		return
	var vb_now := (c - _c_prev) / dt
	var vb_old := _vb
	_vb = _vb.lerp(vb_now, 1.0 - exp(-dt / (H_VB_TAU if _slide else VB_TAU)))
	_ab = ((_vb - vb_old) / dt).limit_length(H_ACC_MAX)
	var steps := clampi(ceili(dt / STEP_H - 0.001), 1, MAX_STEPS)
	var h := dt / steps
	var prev_pins := PackedVector3Array()
	prev_pins.resize(_n)
	var cp := _c_prev
	for s in _cols.size():
		for k in _cols[s]:
			var i := _first[s] + k
			prev_pins[i] = pins[i] - (c - cp)
	# (claude 2026-12-15, owner: the hair whips with the game's instant turns) the head's turn since the last step: the
	# hair carried most of the way round with it, not flung
	if _hp_ok:
		var rq := (hp.basis.orthonormalized() * _hp_prev.basis.orthonormalized().inverse()).orthonormalized()
		var piv := _hp_prev.origin
		if _slide:
			_turn_pending = Quaternion.IDENTITY.slerp(rq.get_rotation_quaternion(), H_TURN_CARRY)
		for i in (0 if _slide else _n):
			if _w[i] > 0.0:
				var tc := H_TURN_CARRY if _slide else TURN_CARRY
				_x[i] = _x[i].lerp(piv + rq * (_x[i] - piv), tc)
				_v[i] = _v[i].lerp(rq * _v[i], tc)
	_hp_prev = hp
	_hp_ok = true
	_colliders(hp)
	for st in steps:
		var f := float(st + 1) / steps
		_step(h, f, prev_pins, pins, hp)
	_c_prev = c
	if dbg_lock >= 0:                             # (tests: one lock moves, the rest held at rest)
		var rel := hp * sk.get_bone_global_rest(_head).affine_inverse()
		for i in _n:
			if _plock[i] != dbg_lock:
				_x[i] = rel * _rest[i]
	_pose()
	if measure:
		_measure(hp)


# ---------------------------------------------------------------- building

func _hair_meshes(hm: ShaderMaterial) -> Array:
	var out := []
	var parts: Dictionary = fig.get("_meshes")
	for k in parts:
		var ks := String(k)
		if not (ks.begins_with("hair") or ks.begins_with("new_hair")):
			continue
		for x in parts[k]:
			var g := x as MeshInstance3D
			if g and g.visible and g.mesh and g.skin and g.material_override == hm:
				out.append(g)
	return out


## The mesh's own (not a sim copy) and its own skin.
static func _own(mi: MeshInstance3D) -> Array:
	var orig: Array = mi.get_meta("hair_sim_orig", [])
	if orig.is_empty() or (mi.mesh != orig[0] and not (mi.mesh and mi.mesh.has_meta("hair_sim"))):
		orig = [mi.mesh, mi.skin]
		mi.set_meta("hair_sim_orig", orig)
	return orig


## The mesh's space -> the skeleton's as it rests (through the head's bind).
func _mesh_to_skel(os: Skin) -> Variant:
	for i in os.get_bind_count():
		var nm := String(os.get_bind_name(i))
		var b := sk.find_bone(nm) if nm != "" else os.get_bind_bone(i)
		if b == _head:
			return sk.get_bone_global_rest(b) * os.get_bind_pose(i)
	return null


func _build(hm: ShaderMaterial) -> void:
	builds += 1
	ok = false
	_head = sk.find_bone("Bip01 Head")
	_neck = sk.find_bone("Bip01 Neck")
	var pel := sk.find_bone("Bip01 Pelvis")
	var toe := sk.find_bone("Bip01 L Toe0")
	var foot := sk.find_bone("Bip01 L Foot")
	_ua = PackedInt32Array([sk.find_bone("Bip01 L UpperArm"), sk.find_bone("Bip01 R UpperArm")])
	if _head < 0 or _neck < 0 or pel < 0 or toe < 0 or foot < 0:
		return
	var m := 1.0 / maxf(sk.global_transform.basis.get_scale().y, 1e-6)       # skeleton units per metre
	var H := sk.get_bone_global_rest(_head).origin
	var U := (H - sk.get_bone_global_rest(pel).origin).normalized()
	var F := sk.get_bone_global_rest(toe).origin - sk.get_bone_global_rest(foot).origin
	F = (F - U * F.dot(U)).normalized()
	var R := U.cross(F).normalized()
	var body_k := H.distance_to(sk.get_bone_global_rest(pel).origin) / (0.62 * m)     # (1: a human's)
	var y0 := H.dot(U) + ROOT_UP_M * m * body_k
	# every vertex of the style, skeleton space
	var pts := PackedVector3Array()
	var tris := PackedInt32Array()
	var meshes := _hair_meshes(hm)
	# (the HD styles, claude 2026-12-15: their locks written by the builder - per vertex in UV2 its lock * 16 + column
	# (-1 held by the head) and how far along it from where it leaves the scalp; the locks in hd_hair.json)
	var authored := false
	_slide = false
	var lmeta: Array = []
	var uv2s := PackedVector2Array()
	for mi in meshes:
		if String(mi.name).begins_with("hair_hd") and fig.has_method("hd_style_of"):
			var hst: Dictionary = fig.hd_style_of(String(mi.name))
			if not hst.is_empty():
				authored = true
				lmeta = hst.get("locks", [])
				_slide = bool(hst.get("slide", false)) and not dbg_no_hand
	for mi in meshes:
		var own := _own(mi)
		var om := own[0] as ArrayMesh
		var tm = _mesh_to_skel(own[1] as Skin)
		if om == null or tm == null:
			continue
		for s in om.get_surface_count():
			var arr := om.surface_get_arrays(s)
			var vs = arr[Mesh.ARRAY_VERTEX]
			var base := pts.size()
			var u2 = arr[Mesh.ARRAY_TEX_UV2] if authored and String(mi.name).begins_with("hair_hd") else null
			# (owner 2026-12-16: the Length and Volume sliders "bug the hair ... how it bends" - the hair as shaped by
			# its sliders, not as built: the joints along the strand as it is drawn)
			var pv := (vs as PackedVector3Array).duplicate()
			if om.get_blend_shape_count() > 0 and mi.get_blend_shape_count() == om.get_blend_shape_count():
				var bsa := om.surface_get_blend_shape_arrays(s)
				for k in mini(bsa.size(), mi.get_blend_shape_count()):
					var wk: float = mi.get_blend_shape_value(k)
					if absf(wk) < 1e-4:
						continue
					var sv = (bsa[k] as Array)[Mesh.ARRAY_VERTEX]
					if sv == null or (sv as PackedVector3Array).size() != pv.size():
						continue
					var relative := om.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_RELATIVE and _looks_relative(sv, vs)
					for q in pv.size():
						pv[q] += ((sv[q] as Vector3) if relative else (sv[q] as Vector3) - (vs[q] as Vector3)) * wk
			for p in pv:
				pts.append((tm as Transform3D) * p)
			if u2 != null and (u2 as PackedVector2Array).size() == (vs as PackedVector3Array).size():
				uv2s.append_array(u2)
			else:
				for p in vs:
					uv2s.append(Vector2(-1.0, 0.0))
			var ix = arr[Mesh.ARRAY_INDEX]
			if ix != null:
				for q in ix:
					tris.append(base + int(q))
	if pts.is_empty():
		return
	# the skull: its middle 0.1 m above the head bone (as the shader's), its radius under the hair resting on it
	var sc := H + U * 0.1 * m * body_k
	var ds0: Array[float] = []
	for p in pts:
		if p.dot(U) > y0:
			ds0.append(p.distance_to(sc))
	ds0.sort()
	_skull_r = (ds0[ds0.size() / 4] if ds0.size() > 8 else 0.09 * m * body_k) * 0.92
	_skull_local = sk.get_bone_global_rest(_head).affine_inverse() * sc
	_neck_r = 0.048 * m * body_k
	_sh_r = 0.06 * m * body_k
	# (round 3, owner: "is this part of the hair long enough to have movement? And if so, where is the point of it that
	# is connected to the head, so movement starts slightly after that point?") welded, then which points lie on the
	# scalp (fixed) and which have left it - lifted off it (a ponytail past its tie, a fringe, a lock) or below the
	# hairline at the back (free)
	var weld := {}
	var wid := PackedInt32Array()
	wid.resize(pts.size())
	var wp := PackedVector3Array()
	var wc := PackedInt32Array()
	var tol := 0.0006 * m
	for vi in pts.size():
		var key := Vector3i((pts[vi] / tol).round())
		if not weld.has(key):
			weld[key] = wp.size()
			wp.append(Vector3.ZERO)
			wc.append(0)
		var w: int = weld[key]
		wid[vi] = w
		wp[w] += pts[vi]
		wc[w] += 1
	var nw := wp.size()
	for w in nw:
		wp[w] /= float(wc[w])
	var adj: Array = []
	adj.resize(nw)
	for w in nw:
		adj[w] = []
	for t in range(0, tris.size() - 2, 3):
		var a := wid[tris[t]]
		var b := wid[tris[t + 1]]
		var c := wid[tris[t + 2]]
		for e in [[a, b], [b, c], [c, a]]:
			if e[0] != e[1] and not (adj[e[0]] as Array).has(e[1]):
				(adj[e[0]] as Array).append(e[1])
				(adj[e[1]] as Array).append(e[0])
	var locks := []                               # [points, roots, L, columns, tied, short]
	if authored:
		_authored(lmeta, uv2s, wid, nw, m, locks)
	else:
		# the scalp: per direction from the skull's middle, how far the innermost hair lies (its 15th percentile)
		var bins := []
		bins.resize(24 * 12)
		for k in bins.size():
			bins[k] = []
		var bin_of := PackedInt32Array()
		bin_of.resize(nw)
		var dist := PackedFloat32Array()
		dist.resize(nw)
		for w in nw:
			var rl := wp[w] - sc
			var d := rl.length()
			dist[w] = d
			var az := atan2(rl.dot(R), -rl.dot(F))
			var el := asin(clampf(rl.dot(U) / maxf(d, 1e-9), -1.0, 1.0))
			var b := clampi(int((az + PI) / TAU * 24.0), 0, 23) * 12 + clampi(int((el + PI * 0.5) / PI * 12.0), 0, 11)
			bin_of[w] = b
			(bins[b] as Array).append(d)
		var med := 0.0
		var alld := Array(dist)
		alld.sort()
		med = float(alld[alld.size() / 2]) if not alld.is_empty() else 0.1 * m
		var rs := PackedFloat32Array()
		rs.resize(bins.size())
		for k in bins.size():
			var arr: Array = bins[k]
			if arr.is_empty():
				rs[k] = med
			else:
				arr.sort()
				rs[k] = float(arr[int(arr.size() * 0.15)])
		var loose := PackedByteArray()
		loose.resize(nw)
		var free_t := FREE_M * m * body_k
		for w in nw:
			loose[w] = 1 if wp[w].dot(U) < y0 or dist[w] - rs[bin_of[w]] > free_t else 0
		# the free parts, each where it meets the fixed hair rooted there
		_par = PackedInt32Array()
		_par.resize(nw)
		for k in nw:
			_par[k] = k
		var root := PackedByteArray()
		root.resize(nw)
		for w in nw:
			if loose[w] == 0:
				continue
			for u in adj[w]:
				if loose[u] == 1:
					var ra := _uf(w)
					var rb := _uf(u)
					if ra != rb:
						_par[rb] = ra
				else:
					root[w] = 1
		var comp := {}
		for w in nw:
			if loose[w] == 1:
				var r0 := _uf(w)
				if not comp.has(r0):
					comp[r0] = []
				(comp[r0] as Array).append(w)
		var rooted := []                              # [points, roots]
		var riders := []
		for k in comp:
			var vs: Array = comp[k]
			var rv := []
			for w in vs:
				if root[w] == 1:
					rv.append(w)
			if rv.is_empty():                         # (a piece of its own: rooted where it sits on the scalp, or it rides)
				for w in vs:
					if dist[w] - rs[bin_of[w]] < free_t * 2.0 and wp[w].dot(U) > y0 - 0.02 * m * body_k:
						rv.append(w)
						root[w] = 1
			if rv.is_empty():
				riders.append(vs)
			else:
				rooted.append([vs, rv])
		# pieces rooted at one spot (the cards of a ponytail at its tie) are one lock
		var nrt := rooted.size()
		_par = PackedInt32Array()
		_par.resize(nrt)
		for k in nrt:
			_par[k] = k
		var cents := PackedVector3Array()
		for e in rooted:
			var cs := Vector3.ZERO
			for w in (e[1] as Array):
				cs += wp[w]
			cents.append(cs / float((e[1] as Array).size()))
		for a in nrt:
			for b in range(a + 1, nrt):
				if cents[a].distance_to(cents[b]) < TIE_M * m * body_k:
					var ra := _uf(a)
					var rb := _uf(b)
					if ra != rb:
						_par[rb] = ra
		var mg := {}
		for a in nrt:
			var r0 := _uf(a)
			if not mg.has(r0):
				mg[r0] = [[], []]
			(mg[r0][0] as Array).append_array(rooted[a][0])
			(mg[r0][1] as Array).append_array(rooted[a][1])
		rooted = mg.values()
		_arc.resize(nw)
		_src.resize(nw)
		var arc := _arc
		var src := _src
		# one lock whose lower part comes apart with a gap between (two braids rooted along one line): split there
		var split := []
		for e in rooted:
			var vs: Array = e[0]
			var rv: Array = e[1]
			_dijkstra(vs, rv, wp, adj, m)
			arc = _arc
			src = _src
			var L := 0.0
			for w in vs:
				if arc[w] < INF:
					L = maxf(L, arc[w])
			var deep := {}
			for w in vs:
				if arc[w] < INF and arc[w] > 0.45 * L:
					deep[w] = -1
			var groups := []
			for w in deep:
				if int(deep[w]) >= 0:
					continue
				var gi := groups.size()
				var g := [w]
				deep[w] = gi
				var stack := [w]
				while not stack.is_empty():
					var a: int = stack.pop_back()
					for u in adj[a]:
						if deep.has(u) and int(deep[u]) < 0:
							deep[u] = gi
							g.append(u)
							stack.append(u)
				groups.append(g)
			var big := []
			for g in groups:
				if (g as Array).size() >= maxi(8, deep.size() / 8):
					big.append(g)
			if big.size() >= 2:                       # (touching or overlapping - a ponytail's cards - stays one)
				var bp := range(big.size())
				for a in big.size():
					for b in range(a + 1, big.size()):
						if _bp_root(bp, b) != _bp_root(bp, a) and _near(big[a], big[b], wp, GAP_M * m * body_k):
							bp[_bp_root(bp, b)] = _bp_root(bp, a)
				var mm := {}
				for a in big.size():
					var r0 := _bp_root(bp, a)
					if not mm.has(r0):
						mm[r0] = []
					(mm[r0] as Array).append_array(big[a])
				big = mm.values()
			if big.size() < 2:
				split.append([vs, rv])
				continue
			var gth := PackedFloat32Array()
			for g in big:
				var t := 0.0
				for w in (g as Array):
					t += _theta(wp[src[w]], H, R, F)
				gth.append(t / float((g as Array).size()))
			var owner := {}
			for gi in big.size():
				for w in (big[gi] as Array):
					owner[w] = gi
			var parts := []
			for g in big:
				parts.append([[], []])
			for w in vs:
				if arc[w] == INF:
					continue
				var gi: int = owner.get(w, -1)
				if gi < 0:
					var t := _theta(wp[src[w]], H, R, F)
					var bd := INF
					for k in gth.size():
						if absf(t - gth[k]) < bd:
							bd = absf(t - gth[k])
							gi = k
				(parts[gi][0] as Array).append(w)
				if root[w] == 1:
					(parts[gi][1] as Array).append(w)
			for pt in parts:
				if not (pt[1] as Array).is_empty():
					split.append(pt)
		# the locks: each its length, its columns (by where it grows from round the head), tied or loose, short or long
		_vlock = PackedInt32Array()
		_vlock.resize(nw)
		_vlock.fill(-1)
		_vcol = PackedFloat32Array()
		_vcol.resize(nw)
		_varc = PackedFloat32Array()
		_varc.resize(nw)
		_wid = wid
		locks = []
		for e in split:
			var vs: Array = e[0]
			var rv: Array = e[1]
			_dijkstra(vs, rv, wp, adj, m)
			arc = _arc
			src = _src
			var L := 0.0
			for w in vs:
				if arc[w] < INF:
					L = maxf(L, arc[w])
			if L < MIN_LEN_M * body_k:
				continue
			var tmin := INF
			var tmax := -INF
			var ths := PackedFloat32Array()
			for w in rv:
				ths.append(_theta(wp[w], H, R, F))
			var wrap := false
			for t in ths:
				tmin = minf(tmin, t)
				tmax = maxf(tmax, t)
			if tmax - tmin > PI:                      # (round the front: unwrapped)
				wrap = true
				tmin = INF
				tmax = -INF
				for k in ths.size():
					if ths[k] < 0.0:
						ths[k] += TAU
					tmin = minf(tmin, ths[k])
					tmax = maxf(tmax, ths[k])
			var rr := 0.0
			for w in rv:
				var q := wp[w] - H
				rr += (q - U * q.dot(U)).length()
			rr /= float(rv.size())
			var width := (tmax - tmin) * rr / m
			var nc := mini(int(width / COL_M) + 1, MAX_COLS)
			# tied (a braid, a ponytail, the back hair gathered at the bottom): narrow along it - one strand, heavier
			var tied := false
			var tip := Vector3.ZERO
			var tn := 0
			var rc := Vector3.ZERO
			for w in rv:
				rc += wp[w]
			rc /= float(rv.size())
			for w in vs:
				if arc[w] < INF and arc[w] >= 0.9 * L:
					tip += wp[w]
					tn += 1
			var dmain := (tip / float(maxi(tn, 1)) - rc).normalized()
			var wmid := _band_width(vs, arc, wp, dmain, 0.4 * L, 0.75 * L, 6) / m
			var wtip := _band_width(vs, arc, wp, dmain, 0.7 * L, 0.9 * L, maxi(6, vs.size() / 10)) / m
			if (wmid >= 0.0 and wmid < TIED_M * body_k) or (wtip >= 0.0 and wtip < TIED_M * 0.8 * body_k and L > 0.2 * body_k):
				nc = 1
				tied = true
			var lid := locks.size()
			for w in vs:
				if arc[w] == INF:
					continue
				var ts := _theta(wp[src[w]], H, R, F)
				if wrap and ts < 0.0:
					ts += TAU
				_vlock[w] = lid
				_varc[w] = arc[w]
				_vcol[w] = 0.0 if nc == 1 else clampf((ts - tmin) / maxf(tmax - tmin, 1e-6) * (nc - 1), 0.0, nc - 1)
			locks.append([vs, rv, L, nc, tied, L < SHORT_M * body_k])
		# (the column a point grows from jumps where two roots' reach meets: smoothed over its neighbours, so no triangle
		# spans two columns apart)
		for it in 6:
			var nxt := _vcol.duplicate()
			for w in nw:
				var lk := _vlock[w]
				if lk < 0:
					continue
				var sum := _vcol[w]
				var cnt := 1.0
				for u in adj[w]:
					if _vlock[u] == lk:
						sum += _vcol[u]
						cnt += 1.0
				nxt[w] = sum / cnt
			_vcol = nxt
		# riders (a band, a tie, a bead): on the locked point nearest them
		var locked := PackedInt32Array()
		for w in nw:
			if _vlock[w] >= 0:
				locked.append(w)
		if not locked.is_empty():
			# (a whole piece rides one spot - each of its points on its own nearest tore it apart between two locks)
			for vs in riders:
				var best := -1
				var bd := INF
				for w in (vs as Array):
					for j in range(0, locked.size(), maxi(1, locked.size() / 400)):
						var d := wp[w].distance_squared_to(wp[locked[j]])
						if d < bd:
							bd = d
							best = locked[j]
				if best >= 0 and sqrt(bd) < RIDER_M * m * body_k:
					for w in (vs as Array):
						_vlock[w] = _vlock[best]
						_varc[w] = _varc[best]
						_vcol[w] = _vcol[best]
	if locks.is_empty():
		return
	# rows (fewer on the longest when over the pool) and the particles: the hair's middle in each band
	var nrs := PackedInt32Array()
	for lk in locks:
		nrs.append(clampi(int(ceil(float(lk[2]) / (ROW_M * body_k))), 2, MAX_ROWS))
	var total := 0
	for k in locks.size():
		total += int(locks[k][3]) * (nrs[k] + 1)
	while total > POOL:
		var big := 0
		for k in locks.size():
			if nrs[k] * int(locks[k][3]) > nrs[big] * int(locks[big][3]):
				big = k
		if nrs[big] <= 2:
			break
		nrs[big] -= 1
		total = 0
		for k in locks.size():
			total += int(locks[k][3]) * (nrs[k] + 1)
	if total > POOL:
		return
	if measure:
		var desc := []
		for k in locks.size():
			desc.append("%.0fcm x%d%s%s" % [float(locks[k][2]) * 100.0, int(locks[k][3]), " tied" if locks[k][4] else "", " short" if locks[k][5] else ""])
		print("[cloak] hair build: %d points, %d free, locks %s" % [nw, (locks.reduce(func(a, lk): return a + (lk[0] as Array).size(), 0)), ", ".join(PackedStringArray(desc))])
	_cols.clear(); _rows.clear(); _first.clear()
	_rest.clear(); _pin_local.clear(); _across_local.clear()
	_lk_tied.clear(); _lk_short.clear(); _lk_len.clear(); _lk_mass.clear()
	var hinv := sk.get_bone_global_rest(_head).affine_inverse()
	for k in locks.size():
		var vs: Array = locks[k][0]
		var nc: int = locks[k][3]
		var nr: int = nrs[k]
		# each column's own length (a short front lock beside a long back one)
		var lc := PackedFloat32Array()
		lc.resize(nc)
		for w in vs:
			if _vlock[w] == k:
				var c := clampi(int(round(_vcol[w])), 0, nc - 1)
				lc[c] = maxf(lc[c], _varc[w])
		for c in nc:
			if lc[c] <= 0.0:
				lc[c] = float(locks[k][2])
		_lk_len.append(lc)
		_first.append(_rest.size())
		_cols.append(nc)
		_rows.append(nr + 1)
		_lk_tied.append(1 if locks[k][4] else 0)
		_lk_mass.append(float(locks[k][6]) if (locks[k] as Array).size() > 6 else 1.0)
		_lk_short.append(1 if locks[k][5] else 0)
		var sums := PackedVector3Array()
		sums.resize((nr + 1) * nc)
		var cnts := PackedInt32Array()
		cnts.resize((nr + 1) * nc)
		for w in vs:
			if _vlock[w] != k:
				continue
			var c := clampi(int(round(_vcol[w])), 0, nc - 1)
			var r := clampi(int(round(_varc[w] / lc[c] * nr)), 0, nr)
			sums[r * nc + c] += wp[w]
			cnts[r * nc + c] += 1
		for r in nr + 1:
			for c in nc:
				var i := r * nc + c
				var p: Vector3
				if cnts[i] > 0:
					p = sums[i] / float(cnts[i])
				elif r > 0:
					p = _rest[_rest.size() - nc] - U * (lc[c] / nr * m)    # (none there: below the one above)
				else:
					var cs := Vector3.ZERO
					var cn := 0
					for w in (locks[k][1] as Array):
						cs += wp[w]
						cn += 1
					p = cs / float(maxi(cn, 1))
				_rest.append(p)
		# the way across each particle: round the head where it grows from, in the head's space
		for r in nr + 1:
			for c in nc:
				var i := _rest.size() - (nr + 1) * nc + r * nc + c
				var q := _rest[i] - H
				var ang := atan2(q.dot(R), -q.dot(F))
				var ac := (R * cos(ang) + F * sin(ang)).normalized()
				_across_local.append((hinv.basis * ac).normalized())
	_n = _rest.size()
	for i in _n:
		_pin_local.append(hinv * _rest[i])
	# links: down (stiff), across (soft: loose locks part), two rows down (bend); per particle its weight and hold
	_ci.clear(); _cj.clear(); _cl.clear(); _ck.clear()
	_w.resize(_n)
	_tl.resize(_n)
	_keep.resize(_n)
	_dmul.resize(_n)
	_amul.resize(_n)
	_plock.resize(_n)
	_up.resize(_n)
	_lim.resize(_n)
	_srcap.resize(_n)
	_om.resize(_n)
	_zeta.resize(_n)
	for s in _cols.size():
		var nc := _cols[s]
		var nr := _rows[s]
		var f0 := _first[s]
		var tied := _lk_tied[s] == 1
		var short := _lk_short[s] == 1
		for r in nr:
			for c in nc:
				var i := f0 + r * nc + c
				_w[i] = 0.0 if r == 0 else (1.0 if tied else 1.0 + 0.6 * float(r) / (nr - 1))
				var fr := 1.0 - float(r) / float(nr - 1)
				# (a short lock - a fringe, a side lock - keeps its shape and only sways; the first row past the root of
				# any holds a little, so the movement starts just after it)
				# (a tied lock - a ponytail standing up off its tie - holds its arc further down: it bends, not drops)
				_keep[i] = 0.0 if r == 0 else (KEEP_SHORT if short else (KEEP_TIED * sqrt(fr) if tied else KEEP_ROOT * fr * fr))
				_up[i] = i - nc if r > 0 else -1
				var tq := float(r) / float(maxi(nr - 1, 1))
				_lim[i] = cos(deg_to_rad(lerpf(H_LIM_ROOT, H_LIM_TIP, tq)))
				_srcap[i] = (_pin_local[i] - _skull_local).length()
				_zeta[i] = H_ZETA if short else lerpf(H_ZETA, H_ZETA_TIP, tq)
				_om[i] = H_OMEGA_SHORT if short else lerpf(H_OMEGA_ROOT, H_OMEGA_TIP, tq) / pow(clampf(_lk_mass[s] if s < _lk_mass.size() else 1.0, 0.5, 2.0), 0.25)
				# (heavier hair: slower to swing, and the air moves it less; a wisp: quick and light)
				var mass := _lk_mass[s] if s < _lk_mass.size() else 1.0
				_dmul[i] = (TIED_DAMP if tied else 1.0) * (0.85 + 0.15 * mass) * (H_DAMP if _slide else 1.0)
				_plock[i] = s
				_amul[i] = (TIED_AIR if tied else 1.0) / sqrt(maxf(mass, 0.3)) * (H_AIR if _slide else 1.0)
				_tl[i] = 0.0 if r == 0 else _tl[i - nc] + _rest[i].distance_to(_rest[i - nc]) / m
				if r + 1 < nr:
					_link(i, i + nc, STRUCT_K)
				if c + 1 < nc and r > 0:
					_link(i, i + 1, ACROSS_K)
				if r + 2 < nr:
					_link(i, i + 2 * nc, BEND_TIED if tied else BEND_K)
	_x.resize(_n); _v.resize(_n); _p0.resize(_n)
	ok = true



## The HD styles' locks, as built (no guessing from the mesh): per welded point its lock, column, length along.
func _authored(lmeta: Array, uv2s: PackedVector2Array, wid: PackedInt32Array, nw: int, m: float, locks: Array) -> void:
	_vlock = PackedInt32Array()
	_vlock.resize(nw)
	_vlock.fill(-1)
	_vcol = PackedFloat32Array()
	_vcol.resize(nw)
	_varc = PackedFloat32Array()
	_varc.resize(nw)
	_wid = wid
	var nl := lmeta.size()
	var pts_of := []
	var len_of := PackedFloat32Array()
	pts_of.resize(nl)
	len_of.resize(nl)
	for k in nl:
		pts_of[k] = []
	for vi in mini(uv2s.size(), wid.size()):
		var c := uv2s[vi]
		if c.x < -0.5:
			continue
		var lk := int(floor((c.x + 0.25) / 16.0))
		if lk < 0 or lk >= nl:
			continue
		var w := wid[vi]
		if _vlock[w] >= 0:
			continue
		_vlock[w] = lk
		_vcol[w] = clampf(c.x - lk * 16.0, 0.0, float(maxi(int(lmeta[lk][0]) - 1, 0)))
		_varc[w] = c.y / m
		(pts_of[lk] as Array).append(w)
		len_of[lk] = maxf(len_of[lk], _varc[w])
	# (a lock with nothing in it - the style grown shorter - dropped, the others renumbered)
	var remap := PackedInt32Array()
	remap.resize(nl)
	for k in nl:
		remap[k] = -1
		var vs: Array = pts_of[k]
		if vs.size() < 4 or len_of[k] < 0.02:
			continue
		var rv := []
		var best: int = vs[0]
		for w in vs:
			if _varc[w] < 0.012:
				rv.append(w)
			if _varc[w] < _varc[best]:
				best = w
		if rv.is_empty():
			rv.append(best)
		remap[k] = locks.size()
		locks.append([vs, rv, len_of[k], maxi(int(lmeta[k][0]), 1), int(lmeta[k][1]) == 1, int(lmeta[k][2]) == 1,
				float(lmeta[k][3]) if (lmeta[k] as Array).size() > 3 else 1.0])
	for w in nw:
		if _vlock[w] >= 0:
			_vlock[w] = remap[_vlock[w]]

static func _theta(p: Vector3, H: Vector3, R: Vector3, F: Vector3) -> float:
	var q := p - H
	return atan2(q.dot(R), -q.dot(F))


static func _bp_root(bp: Array, a: int) -> int:
	while int(bp[a]) != a:
		a = int(bp[a])
	return a


static func _near(a: Array, b: Array, wp: PackedVector3Array, lim: float) -> bool:
	var sa := maxi(1, a.size() / 250)
	var sb := maxi(1, b.size() / 250)
	var l2 := lim * lim
	for i in range(0, a.size(), sa):
		for j in range(0, b.size(), sb):
			if wp[a[i]].distance_squared_to(wp[b[j]]) < l2:
				return true
	return false


## Across a band of a lock (arc a0..a1, m), how wide it is (skeleton units), -1 too few points.
static func _band_width(vs: Array, arc: PackedFloat32Array, wp: PackedVector3Array, dmain: Vector3, a0: float, a1: float, need: int) -> float:
	var pts := PackedVector3Array()
	for w in vs:
		if arc[w] >= a0 and arc[w] <= a1:
			pts.append(wp[w])
	if pts.size() < need:
		return -1.0
	var c := Vector3.ZERO
	for p in pts:
		c += p
	c /= float(pts.size())
	# the largest spread across the lock's run (a few power steps on its covariance)
	var cov := Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)
	for p in pts:
		var x := p - c
		x -= dmain * x.dot(dmain)
		cov.x += x * x.x
		cov.y += x * x.y
		cov.z += x * x.z
	var v := Vector3(1, 0.7, 0.3)
	for k in 12:
		v = cov * v
		var l := v.length()
		if l < 1e-20:
			return 0.0
		v /= l
	var lam := (cov * v).length() / float(pts.size())
	return 2.0 * sqrt(maxf(lam, 0.0)) * 1.7


## Lengths along the hair from its roots (m), and which root each point grows from.
func _dijkstra(vs: Array, rv: Array, wp: PackedVector3Array, adj: Array, m: float) -> void:
	var inset := {}
	for w in vs:
		inset[w] = true
		_arc[w] = INF
		_src[w] = -1
	_hk.clear()
	_hv.clear()
	for w in rv:
		_arc[w] = 0.0
		_src[w] = w
		_hpush(0.0, w)
	while not _hk.is_empty():
		var d0 := _hk[0]
		var w := _hv[0]
		_hpop()
		if d0 > _arc[w]:
			continue
		for u in adj[w]:
			if inset.has(u):
				var nd := d0 + wp[w].distance_to(wp[u]) / m
				if nd < _arc[u]:
					_arc[u] = nd
					_src[u] = _src[w]
					_hpush(nd, u)


func _hpush(k: float, v: int) -> void:
	_hk.append(k)
	_hv.append(v)
	var i := _hk.size() - 1
	while i > 0:
		var p := (i - 1) / 2
		if _hk[p] <= _hk[i]:
			break
		var tk := _hk[p]; _hk[p] = _hk[i]; _hk[i] = tk
		var tv := _hv[p]; _hv[p] = _hv[i]; _hv[i] = tv
		i = p


func _hpop() -> void:
	var last := _hk.size() - 1
	_hk[0] = _hk[last]
	_hv[0] = _hv[last]
	_hk.resize(last)
	_hv.resize(last)
	var i := 0
	while true:
		var l := 2 * i + 1
		var r := l + 1
		var s := i
		if l < last and _hk[l] < _hk[s]:
			s = l
		if r < last and _hk[r] < _hk[s]:
			s = r
		if s == i:
			break
		var tk := _hk[s]; _hk[s] = _hk[i]; _hk[i] = tk
		var tv := _hv[s]; _hv[s] = _hv[i]; _hv[i] = tv
		i = s


func _uf(a: int) -> int:
	while _par[a] != a:
		_par[a] = _par[_par[a]]
		a = _par[a]
	return a


## A blend shape's points stored as moves from the mesh (small) rather than where the points go (Godot's storage).
static func _looks_relative(sv: PackedVector3Array, vs: PackedVector3Array) -> bool:
	var a := 0.0
	var b := 0.0
	var n := mini(sv.size(), 64)
	for q in n:
		a += sv[q].length()
		b += vs[q].length()
	return a < b * 0.25


func _link(i: int, j: int, k: float) -> void:
	_ci.append(i)
	_cj.append(j)
	_cl.append(_rest[i].distance_to(_rest[j]))
	_ck.append(k)


# ---------------------------------------------------------------- the simulation

func _hang(hp: Transform3D) -> void:
	var skx := sk.global_transform
	var hr := sk.get_bone_global_rest(_head)
	var rel := sk.get_bone_global_pose(_head) * hr.affine_inverse()     # (the head's turn now: the hair rests with it)
	for i in _n:
		_x[i] = skx * (rel * _rest[i])
		_v[i] = Vector3.ZERO
	var pins := PackedVector3Array()
	pins.resize(_n)
	for i in _n:
		pins[i] = hp * _pin_local[i]
	_colliders(hp)
	for k in SETTLE_STEPS:
		_step(STEP_H, 1.0, pins, pins, hp)
	for i in _n:
		_v[i] = Vector3.ZERO


func _step(h: float, f: float, pins0: PackedVector3Array, pins1: PackedVector3Array, hp: Transform3D) -> void:
	if _slide:
		_step_spring(h, f, pins0, pins1, hp)
		return
	var g := Vector3(0, -GRAVITY, 0)
	var wd: Vector2 = Fig3Figure.wind_dir
	var t := Time.get_ticks_msec() / 1000.0
	var air := Vector3(wd.x, 0.0, wd.y) * Fig3Figure.wind * WIND_MPS * (0.7 + 0.3 * sin(t * 1.1 + float(get_instance_id() % 97)))
	var vb := _vb
	for i in _n:
		_p0[i] = _x[i]
		if _w[i] == 0.0:
			_x[i] = pins0[i].lerp(pins1[i], f)
			continue
		var vi := _v[i]
		vi += (g + (air - vi) * (DRAG_AIR if dbg_drag < 0.0 else dbg_drag) * _amul[i] + (vb - vi) * DAMP_BODY * _dmul[i] - vi * DAMP_ABS) * h
		var rv := vi - vb
		var mrs := H_MAX_REL if _slide else MAX_REL_SPEED
		if rv.length_squared() > mrs * mrs:
			vi = vb + rv.normalized() * mrs
		_v[i] = vi
		_x[i] += vi * h
	var sc := _sc
	var sr := _sr
	var ca := _ca
	var cb := _cb
	var cr := _cr
	var boxes: Array = _boxes
	var relb := (hp * sk.get_bone_global_rest(_head).affine_inverse()).basis
	for it in ITERS:
		for k in _ci.size():
			var i := _ci[k]
			var j := _cj[k]
			var wi := _w[i]
			var wj := _w[j]
			var ws := wi + wj
			if ws <= 0.0:
				continue
			var d := _x[j] - _x[i]
			var l := d.length()
			if l < 1e-7:
				continue
			var rest := _cl[k] * _scale
			var corr := d * ((l - rest) / l * _ck[k] / ws)
			_x[i] += corr * wi
			_x[j] -= corr * wj
		# tethers: never further from its pin than its column's length
		for s in _cols.size():
			var nc := _cols[s]
			for r in range(1, _rows[s]):
				for c in nc:
					var i := _first[s] + r * nc + c
					var pin := _x[_first[s] + c]
					var lim := _tl[i] * TETHER_SLACK
					var d := _x[i] - pin
					var l := d.length()
					if l > lim and l > 1e-6:
						_x[i] = pin + d * (lim / l)
		# the shape kept near the head (the volume of a ponytail's tie, a sheet's fall off the crown) - once a step
		if it == 0:
			var rel := hp * sk.get_bone_global_rest(_head).affine_inverse()
			for i in _n:
				var kp := _keep[i]
				if kp > 0.0:
					_x[i] = _x[i].lerp(rel * _rest[i], kp)
		for i in _n:
			if _w[i] == 0.0:
				continue
			var p := _x[i]
			var dv := p - sc
			var dl := dv.length()
			var sri := minf(sr, _srcap[i] * _scale + H_HAIR_R) if _slide else sr
			if dl < sri and dl > 1e-6:
				p = sc + dv * (sri / dl)
			for kc in ca.size():
				var a := ca[kc]
				var b := cb[kc]
				var rr := cr[kc]
				var ab := b - a
				var l2 := ab.length_squared()
				var tt := clampf((p - a).dot(ab) / l2, 0.0, 1.0) if l2 > 1e-10 else 0.0
				var q := a + ab * tt
				var dq := p - q
				var dd := dq.length()
				if dd < rr and dd > 1e-6:
					p = q + dq * (rr / dd)
			var bq := -1
			var bqd := CLOAK_NEAR * CLOAK_NEAR
			for kq in _cq.size():
				var dd2 := p.distance_squared_to(_cq[kq])
				if dd2 < bqd:
					bqd = dd2
					bq = kq
			if bq >= 0:
				var dn := (p - _cq[bq]).dot(_cnm[bq])
				if dn < CLOAK_GAP:
					p += _cnm[bq] * (CLOAK_GAP - dn)
			for bx in boxes:
				var lp: Vector3 = p - (bx[0] as Vector3)
				var hh: Vector3 = bx[4]
				var lz := lp.dot(bx[3] as Vector3)
				if absf(lp.dot(bx[1] as Vector3)) < hh.x and absf(lp.dot(bx[2] as Vector3)) < hh.y and lz < hh.z + HAIR_R and lz > -hh.z:
					p += (bx[3] as Vector3) * (hh.z + HAIR_R - lz)
			_x[i] = p
		if _slide:
			for i in _n:
				var u := _up[i]
				if u < 0 or _w[i] == 0.0:
					continue
				var d := _x[i] - _x[u]
				var rd := relb * (_rest[i] - _rest[u])
				var dl := d.length()
				if dl < 1e-7 or rd.length_squared() < 1e-12:
					continue
				var dn := d / dl
				var rn := rd.normalized()
				var cs := dn.dot(rn)
				if cs < _lim[i]:
					var ang := acos(clampf(cs, -1.0, 1.0))
					var la := acos(_lim[i])
					var ax := rn.cross(dn)
					if ax.length_squared() < 1e-10:
						ax = rn.cross(Vector3.UP if absf(rn.y) < 0.9 else Vector3.RIGHT)
					_x[i] = _x[u] + rn.rotated(ax.normalized(), la) * dl
	# (locks don't pass through each other: a ponytail falling onto the back hair lies on it, its cards no longer
	# cutting through it)
	var nl := _cols.size()
	if nl > 1 and not _slide:
		var rr2 := LOCK_GAP * LOCK_GAP
		var los := PackedVector3Array()
		var his := PackedVector3Array()
		for s in nl:
			var f0 := _first[s]
			var cnt := _cols[s] * _rows[s]
			var lo := _x[f0]
			var hi := _x[f0]
			for i in range(f0, f0 + cnt):
				lo = lo.min(_x[i])
				hi = hi.max(_x[i])
			los.append(lo - Vector3.ONE * LOCK_GAP)
			his.append(hi + Vector3.ONE * LOCK_GAP)
		for sa in nl:
			for sb in range(sa + 1, nl):
				if los[sa].x > his[sb].x or los[sa].y > his[sb].y or los[sa].z > his[sb].z \
						or his[sa].x < los[sb].x or his[sa].y < los[sb].y or his[sa].z < los[sb].z:
					continue
				for i in range(_first[sa], _first[sa] + _cols[sa] * _rows[sa]):
					for j in range(_first[sb], _first[sb] + _cols[sb] * _rows[sb]):
						var wi := _w[i]
						var wj := _w[j]
						var ws := wi + wj
						if ws <= 0.0:
							continue
						var d := _x[i] - _x[j]
						var l2 := d.length_squared()
						if l2 < rr2 and l2 > 1e-10:
							var l := sqrt(l2)
							var push := d * ((LOCK_GAP - l) / l)
							_x[i] += push * (wi / ws)
							_x[j] -= push * (wj / ws)
	for i in _n:
		if _w[i] == 0.0:
			_v[i] = Vector3.ZERO
			continue
		var nv := (_x[i] - _p0[i]) / h
		if not nv.is_finite() or not _x[i].is_finite():
			_reset = true
			nv = Vector3.ZERO
		_v[i] = nv


var _sc := Vector3.ZERO
var _sr := 0.0
var _ca := PackedVector3Array()
var _cb := PackedVector3Array()
var _cr := PackedFloat32Array()
var _boxes: Array = []
var _cq := PackedVector3Array()              # the cloak's points near the hair, and their outward normals
var _cnm := PackedVector3Array()
const CLOAK_GAP := 0.035                     # m: the hair this far out from the cloak's points (its thickness and more)
const CLOAK_NEAR := 0.14                     # m: ... within this of one


func _step_spring(h: float, f: float, pins0: PackedVector3Array, pins1: PackedVector3Array, hp: Transform3D) -> void:
	var relb := (hp * sk.get_bone_global_rest(_head).affine_inverse()).basis
	var wd: Vector2 = Fig3Figure.wind_dir
	var t := Time.get_ticks_msec() / 1000.0
	var air := Vector3(wd.x, 0.0, wd.y) * Fig3Figure.wind * WIND_MPS * (0.7 + 0.3 * sin(t * 1.1 + float(get_instance_id() % 97)))
	# (the force each joint feels, beside its spring: the body speeding up or slowing (it lags), the head wind, the wind)
	var ext := -_ab - _vb * H_HEADWIND
	for s in _cols.size():
		var f0 := _first[s]
		var nr := _rows[s]
		var nc := _cols[s]
		for c in nc:
			var i0 := f0 + c
			var np := pins0[i0].lerp(pins1[i0], f)
			var dpin := np - _x[i0]
			_x[i0] = np
			_v[i0] = Vector3.ZERO
			var turn := Quaternion.IDENTITY             # the joint above's turn from its pose: carried down the strand
			for r in range(1, nr):
				var i := f0 + r * nc + c
				var u := i - nc
				_x[i] = np + _turn_pending * (_x[i] + dpin - np)    # (carried with its root: _v is its speed against it)
				_v[i] = _turn_pending * _v[i]
				var rd := relb * (_rest[i] - _rest[u])
				var L := rd.length()
				if L < 1e-7:
					_x[i] = _x[u]
					continue
				var rn := rd / L
				var tdir := (rn.lerp(turn * rn, H_FOLLOW)).normalized()
				var target := _x[u] + tdir * L
				var x0 := _x[i]
				var om := _om[i]
				var vi := _v[i]
				var acc := (target - x0) * (om * om) - vi * (2.0 * _zeta[i] * om) + ext + (air - _vb - vi) * DRAG_AIR * _amul[i] * 0.2
				vi = (vi + acc * h).limit_length(H_MAX_REL)
				var p := x0 + vi * h
				# (its length kept exactly: it turns about the joint above, never squeezes or stretches)
				var d := p - _x[u]
				var dl := d.length()
				var dn := d / dl if dl > 1e-7 else tdir
				var cs := dn.dot(tdir)
				if cs < _lim[i]:
					var ax := tdir.cross(dn)
					if ax.length_squared() < 1e-10:
						ax = tdir.cross(Vector3.UP if absf(tdir.y) < 0.9 else Vector3.RIGHT)
					dn = tdir.rotated(ax.normalized(), acos(_lim[i]))
				p = _x[u] + dn * L
				p = _push(p, target)
				d = p - _x[u]
				dl = d.length()
				dn = d / dl if dl > 1e-7 else tdir
				p = _x[u] + dn * L
				_x[i] = p
				_v[i] = (p - x0) / h
				if not p.is_finite():
					_reset = true
					return
				# (this joint's turn from its pose, for the one below)
				if rn.dot(dn) > -0.999:
					turn = Quaternion(rn, dn)
	_turn_pending = Quaternion.IDENTITY


## One point out of the skull, the neck, the shoulders, the gear and the cloak. (Hand-made hair: never further in than
## the sculpted pose itself sits - a strand laid close to the neck stays there - and never held on the far side of a
## collider from where it belongs: there it slips back through, not sticks behind the shoulder.)
func _push(p: Vector3, target: Vector3) -> Vector3:
	var dv := p - _sc
	var dl := dv.length()
	var sri := minf(_sr, (target - _sc).length())
	if dl < sri and dl > 1e-6:
		p = _sc + dv * (sri / dl)
	for kc in _ca.size():
		var a := _ca[kc]
		var ab := _cb[kc] - a
		var l2 := ab.length_squared()
		var tt := clampf((p - a).dot(ab) / l2, 0.0, 1.0) if l2 > 1e-10 else 0.0
		var q := a + ab * tt
		var dq := p - q
		var dd := dq.length()
		if dd >= _cr[kc] or dd < 1e-6:
			continue
		var t2 := clampf((target - a).dot(ab) / l2, 0.0, 1.0) if l2 > 1e-10 else 0.0
		var qt := target - (a + ab * t2)
		if qt.dot(dq) < 0.0:
			continue
		var ri := minf(_cr[kc], qt.length())
		if dd < ri:
			p = q + dq * (ri / dd)
	# (the cloak, owner 2026-12-16: "when it touches the cloak, it has bugged physics" - the strands, laid close over
	# the back, were held 3.5 cm off the nearest of the cloak's points, a different one each step: jumping. Now the
	# cloak's surface near it, smoothed over its nearest three points; no further out than the sculpted pose itself
	# sits; a strand that belongs in front of it left alone; and never more than a centimetre a step)
	var q3 := [-1, -1, -1]
	var d3 := [CLOAK_NEAR * CLOAK_NEAR, CLOAK_NEAR * CLOAK_NEAR, CLOAK_NEAR * CLOAK_NEAR]
	for kq in _cq.size():
		var dd2 := p.distance_squared_to(_cq[kq])
		if dd2 < d3[2]:
			if dd2 < d3[0]:
				q3 = [kq, q3[0], q3[1]]; d3 = [dd2, d3[0], d3[1]]
			elif dd2 < d3[1]:
				q3 = [q3[0], kq, q3[1]]; d3 = [d3[0], dd2, d3[1]]
			else:
				q3[2] = kq; d3[2] = dd2
	if q3[0] >= 0:
		var qs := Vector3.ZERO
		var ns := Vector3.ZERO
		var ws := 0.0
		for k in 3:
			if q3[k] < 0:
				continue
			var w := 1.0 / (sqrt(d3[k]) + 0.01)
			qs += _cq[q3[k]] * w
			ns += _cnm[q3[k]] * w
			ws += w
		var cq := qs / ws
		var cn := ns.normalized() if ns.length_squared() > 1e-10 else _cnm[q3[0]]
		var dt_ := (target - cq).dot(cn)
		if dt_ > -0.01:
			var gap := clampf(dt_, 0.0, H_CLOAK_GAP)
			var dn := (p - cq).dot(cn)
			if dn < gap:
				p += cn * minf(gap - dn, 0.01)
	for bx in _boxes:
		var lp: Vector3 = p - (bx[0] as Vector3)
		var hh: Vector3 = bx[4]
		var lz := lp.dot(bx[3] as Vector3)
		if absf(lp.dot(bx[1] as Vector3)) < hh.x and absf(lp.dot(bx[2] as Vector3)) < hh.y and lz < hh.z + H_HAIR_R and lz > -hh.z:
			p += (bx[3] as Vector3) * (hh.z + H_HAIR_R - lz)
	return p


## The colliders this frame: the skull, the neck, the shoulders, and FigureCloth's back, cloak and gear - those near
## the hair only.
func _colliders(hp: Transform3D) -> void:
	var skx := sk.global_transform
	_sc = hp * _skull_local
	_sr = _skull_r * _scale + HAIR_R
	_ca.clear(); _cb.clear(); _cr.clear()
	var lo := _x[0]
	var hi := _x[0]
	for i in _n:
		lo = lo.min(_x[i])
		hi = hi.max(_x[i])
	var pad := Vector3.ONE * 0.15
	lo -= pad
	hi += pad
	var add := func(a: Vector3, b: Vector3, r: float) -> void:
		var clo := a.min(b) - Vector3.ONE * r
		var chi := a.max(b) + Vector3.ONE * r
		if clo.x > hi.x or clo.y > hi.y or clo.z > hi.z or chi.x < lo.x or chi.y < lo.y or chi.z < lo.z:
			return
		_ca.append(a)
		_cb.append(b)
		_cr.append(r)
	var hr_ := H_HAIR_R if _slide else HAIR_R
	add.call(skx * sk.get_bone_global_pose(_neck).origin, hp.origin, _neck_r * _scale + hr_)
	if _ua[0] >= 0 and _ua[1] >= 0:
		add.call(skx * sk.get_bone_global_pose(_ua[0]).origin, skx * sk.get_bone_global_pose(_ua[1]).origin, _sh_r * _scale + hr_)
	if not dbg_no_body:
		for cp in fc.hair_capsules():
			add.call(cp[0], cp[1], float(cp[2]) + hr_)
	_boxes = fc.hair_boxes()
	# the cloak as it is now (its cloth): the hair stays on its outer side
	_cq.clear()
	_cnm.clear()
	var cs = fc.get("_sim")
	if cs != null and bool(fc.get("_sim_on")) and cs.ok:
		var xs: PackedVector3Array = cs.positions()
		var cc: int = CC.COLS
		var rr: int = CC.ROWS
		var back: Vector3 = cs._back_w
		if xs.size() == cc * rr and back.length_squared() > 0.5:
			for r in range(1, rr):
				for c in cc:
					var i := r * cc + c
					var q := xs[i]
					if q.x < lo.x or q.y < lo.y or q.z < lo.z or q.x > hi.x or q.y > hi.y or q.z > hi.z:
						continue
					var a := xs[i - 1] if c > 0 else q
					var b := xs[i + 1] if c + 1 < cc else q
					var u := xs[i - cc]
					var d := xs[i + cc] if r + 1 < rr else q
					var n := (b - a).cross(d - u)
					if n.length_squared() < 1e-10:
						n = back
					n = n.normalized()
					if n.dot(back) < 0.0:
						n = -n
					_cq.append(q)
					_cnm.append(n)


## The bones onto the particles (skeleton space), each turned to run down its column.
func _pose() -> void:
	if _base < 0 or not _grid_on or _rest_down.size() != _n or _bind_basis.size() != _n:
		return                                    # (a new style built, its bones not set up yet)
	var inv := sk.global_transform.affine_inverse()
	# (each bone turned from its rest by the head's turn, then by the least turn that takes its rest run down onto the
	# run now: never flipping about when a lock swings out sideways)
	var rh := (sk.get_bone_global_pose(_head).basis * sk.get_bone_global_rest(_head).basis.inverse()).orthonormalized()
	# (a row turns as one - its columns each their own way twisted the hair between them into streaks)
	for s in _cols.size():
		var nc := _cols[s]
		var nr := _rows[s]
		for r in nr:
			var dsum := Vector3.ZERO
			var d0sum := Vector3.ZERO
			for c in nc:
				var i := _first[s] + r * nc + c
				var p := inv * _x[i]
				var dn: Vector3
				if r + 1 < nr:
					dn = inv * _x[i + nc] - p
				else:
					dn = p - inv * _x[i - nc]
				sk.set_bone_pose_position(_base + i, p)
				dsum += dn.normalized() if dn.length_squared() > 1e-12 else Vector3.ZERO
				d0sum += (rh * _rest_down[i]).normalized()
			var turn := Quaternion.IDENTITY
			if dsum.length_squared() > 1e-8 and d0sum.length_squared() > 1e-8 and d0sum.normalized().dot(dsum.normalized()) > -0.999:
				turn = Quaternion(d0sum.normalized(), dsum.normalized())
			for c in nc:
				var i := _first[s] + r * nc + c
				var b := Basis(turn) * (rh * _bind_basis[i])
				sk.set_bone_pose_rotation(_base + i, b.orthonormalized().get_rotation_quaternion())


static func _frame(down: Vector3, across: Vector3) -> Basis:
	var y := -down.normalized() if down.length_squared() > 1e-12 else Vector3.UP
	var x := (across - y * across.dot(y))
	x = x.normalized() if x.length_squared() > 1e-12 else y.cross(Vector3.FORWARD).normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)


func _measure(hp: Transform3D) -> void:
	pen = 0.0
	var sc := hp * _skull_local
	var sr := _skull_r * _scale
	for i in _n:
		if _w[i] > 0.0:
			pen = maxf(pen, sr - _x[i].distance_to(sc))
	flip = 0.0
	stretch = 0.0
	var fs := 0.0
	var fn := 0
	var rel := hp * sk.get_bone_global_rest(_head).affine_inverse()
	for i in _n:
		var u := _up[i] if i < _up.size() else -1
		if u < 0:
			continue
		var d := _x[i] - _x[u]
		var rd := rel.basis * (_rest[i] - _rest[u])
		if d.length_squared() > 1e-12 and rd.length_squared() > 1e-12:
			stretch = maxf(stretch, absf(d.length() / rd.length() - 1.0))
			var fa := rad_to_deg(d.angle_to(rd))
			flip = maxf(flip, fa)
			fs += fa
			fn += 1
	flip_mean = fs / maxf(fn, 1)


## Tests: the particles now (world).
func positions() -> PackedVector3Array:
	return _x


# ---------------------------------------------------------------- the re-skin

func _queue_swap() -> void:
	if (_want and ok and not _skinned.is_empty()) != _grid_on and not _swap_pending:
		_swap_pending = true
		_swap.call_deferred()


func _swap() -> void:
	_swap_pending = false
	var on := _want and ok and not _skinned.is_empty()
	if on == _grid_on:
		return
	for e in _skinned:
		_put(e, on)
	_grid_on = on
	if on:
		_reset = true


static func _put(e: Array, on: bool) -> void:
	var mi := e[0] as MeshInstance3D
	if not is_instance_valid(mi):
		return
	var want: Mesh = e[3] if on else e[1]
	if mi.mesh == want:
		return
	var vals: Array[float] = []
	for i in mi.get_blend_shape_count():
		vals.append(mi.get_blend_shape_value(i))
	mi.mesh = want
	mi.skin = (e[4] if on else e[2]) as Skin
	for i in mini(vals.size(), mi.get_blend_shape_count()):
		mi.set_blend_shape_value(i, vals[i])


func _reskin() -> void:
	if not ok or not is_instance_valid(sk):
		return
	for e in _skinned:
		_put(e, false)
	_grid_on = false
	_skinned.clear()
	var base := int(sk.get_meta("hair_sim_base", -1))
	if base < 0 or sk.find_bone(BONE_NAME % 0) != base:
		if sk.find_bone(BONE_NAME % 0) >= 0:
			return
		base = sk.get_bone_count()
		for k in POOL:
			if sk.add_bone(BONE_NAME % k) != base + k:
				push_warning("hair sim: its bones didn't add in order")
				return
		sk.set_meta("hair_sim_base", base)
	_base = base
	_bind_basis.resize(_n)
	_rest_down.resize(_n)
	var binds: Array[Transform3D] = []
	for s in _cols.size():
		var nc := _cols[s]
		var nr := _rows[s]
		for r in nr:
			for c in nc:
				var i := _first[s] + r * nc + c
				var dn := (_rest[i + nc] - _rest[i]) if r + 1 < nr else (_rest[i] - _rest[i - nc])
				var hb := sk.get_bone_global_rest(_head).basis
				binds.append(Transform3D(_frame(dn, hb * _across_local[i]), _rest[i]))
				_bind_basis[i] = binds[binds.size() - 1].basis
				_rest_down[i] = dn
	for k in POOL:
		sk.set_bone_rest(base + k, binds[k] if k < _n else Transform3D.IDENTITY)
		sk.reset_bone_pose(base + k)
	var hm: ShaderMaterial = fig.get("_hair_mat")
	var made := []
	var off := 0
	for mi in _hair_meshes(hm):
		var own := _own(mi)
		var om := own[0] as ArrayMesh
		if om == null or _mesh_to_skel(own[1] as Skin) == null:
			continue
		var ck := "%d|%d|%d|%d" % [om.get_rid().get_id(), (own[1] as Skin).get_rid().get_id(), hash(_rest), off]
		if not _cache.has(ck):
			_cache[ck] = _reskin_mesh(om, own[1] as Skin, binds, off)
		for sf in om.get_surface_count():
			off += (om.surface_get_arrays(sf)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var got: Array = _cache[ck]
		if got.is_empty():
			continue
		made.append([mi, own[0], own[1], got[0], got[1]])
	if made.is_empty():
		ok = false
		return
	_skinned = made
	_queue_swap()


## Where a hanging point lies on a sheet: [sheet, across (columns), down (rows)], or [] above where it hangs.
func _place(p: Vector3, only := -1) -> Array:
	var best := []
	var bd := INF
	for s in _cols.size():
		if only >= 0 and s != only:
			continue
		var nc := _cols[s]
		var nr := _rows[s]
		var f0 := _first[s]
		# the nearest particle, then its four cells' bilinear spot (nearest corner kept: the sheet is coarse)
		for r in nr:
			for c in nc:
				var d := p.distance_squared_to(_rest[f0 + r * nc + c])
				if d < bd:
					bd = d
					best = [s, r, c]
	if best.is_empty() or bd > _place_r * _place_r:
		return []                                 # (nowhere near a sheet: a fringe, a side lock left on the head)
	var s: int = best[0]
	var nc := _cols[s]
	var nr := _rows[s]
	var f0 := _first[s]
	var r: int = best[1]
	var c: int = best[2]
	# down: between this row and the next / the one above, by how far along the column the point is
	var fr := float(r)
	var a := _rest[f0 + r * nc + c]
	if r + 1 < nr:
		var b := _rest[f0 + (r + 1) * nc + c]
		var t := clampf((p - a).dot(b - a) / maxf((b - a).length_squared(), 1e-9), 0.0, 1.0)
		if t > 0.0:
			fr = r + t
	if fr == float(r) and r > 0:
		var b := _rest[f0 + (r - 1) * nc + c]
		var t := clampf((p - a).dot(b - a) / maxf((b - a).length_squared(), 1e-9), 0.0, 1.0)
		fr = r - t
	var fcol := float(c)
	if nc > 1:
		var ar := _rest[f0 + r * nc + c]
		var nb := c + 1 if c + 1 < nc else c - 1
		var b := _rest[f0 + r * nc + nb]
		var t := clampf((p - ar).dot(b - ar) / maxf((b - ar).length_squared(), 1e-9), 0.0, 1.0)
		fcol = c + t * (nb - c)
	return [s, fcol, fr]


func _reskin_mesh(om: ArrayMesh, os: Skin, binds: Array[Transform3D], off: int) -> Array:
	if om == null:
		return []
	var tm = _mesh_to_skel(os)
	if tm == null:
		return []
	var m := 1.0 / maxf(sk.global_transform.basis.get_scale().y, 1e-6)
	var H := sk.get_bone_global_rest(_head).origin
	var pel := sk.find_bone("Bip01 Pelvis")
	var U := (H - sk.get_bone_global_rest(pel).origin).normalized()
	var body_k := H.distance_to(sk.get_bone_global_rest(pel).origin) / (0.62 * m)
	var y0 := H.dot(U) + ROOT_UP_M * m * body_k
	var blend := BLEND_M * m * body_k
	var nb := os.get_bind_count()
	var skin := Skin.new()
	for i in nb:
		var nm := String(os.get_bind_name(i))
		if nm != "":
			skin.add_named_bind(nm, os.get_bind_pose(i))
		else:
			skin.add_bind(os.get_bind_bone(i), os.get_bind_pose(i))
	for k in _n:
		skin.add_named_bind(BONE_NAME % k, binds[k].affine_inverse() * (tm as Transform3D))
	var out := ArrayMesh.new()
	out.set_meta("hair_sim", true)
	for i in om.get_blend_shape_count():
		out.add_blend_shape(om.get_blend_shape_name(i))
	out.blend_shape_mode = om.blend_shape_mode
	var custom_mask := 0
	for c in 4:
		custom_mask |= Mesh.ARRAY_FORMAT_CUSTOM_MASK << (Mesh.ARRAY_FORMAT_CUSTOM_BASE + c * Mesh.ARRAY_FORMAT_CUSTOM_BITS)
	for s in om.get_surface_count():
		var arr := om.surface_get_arrays(s)
		var vs = arr[Mesh.ARRAY_VERTEX]
		var bs = arr[Mesh.ARRAY_BONES]
		var ws = arr[Mesh.ARRAY_WEIGHTS]
		if vs == null or bs == null or ws == null:
			return []
		var nv := (vs as PackedVector3Array).size()
		var sbase := off
		off += nv
		var per: int = (bs as PackedInt32Array).size() / maxi(nv, 1)
		var nbs := PackedInt32Array()
		nbs.resize(nv * 8)
		nbs.fill(0)
		var nws := PackedFloat32Array()
		nws.resize(nv * 8)
		nws.fill(0.0)
		for v in nv:
			# (round 3) its lock, column and length along it from the root: the hold eases off just past the root
			var gv := sbase + v
			var w := _wid[gv] if gv < _wid.size() else -1
			var lk := _vlock[w] if w >= 0 else -1
			var share := smoothstep(0.0, BLEND_M * body_k, _varc[w]) if lk >= 0 else 0.0
			var slot := 0
			var keep: Array = []
			for k in per:
				var wt: float = ws[v * per + k]
				if wt > 0.0:
					keep.append([int(bs[v * per + k]), wt])
			keep.sort_custom(func(a, b): return float(a[1]) > float(b[1]))
			for kp in keep:
				if slot >= 4:
					break
				nbs[v * 8 + slot] = int(kp[0])
				nws[v * 8 + slot] = float(kp[1]) * (1.0 - share)
				slot += 1
			if share > 1e-3:
				var sh: int = lk
				var nc := _cols[sh]
				var nr := _rows[sh]
				var cf := clampf(_vcol[w], 0.0, nc - 1)
				var lcs: PackedFloat32Array = _lk_len[sh]
				var rf := clampf(_varc[w] / maxf(lcs[clampi(int(round(cf)), 0, nc - 1)], 1e-4) * (nr - 1), 0.0, nr - 1)
				var c0 := clampi(int(floor(cf)), 0, nc - 1)
				var r0 := clampi(int(floor(rf)), 0, nr - 1)
				var c1 := mini(c0 + 1, nc - 1)
				var r1 := mini(r0 + 1, nr - 1)
				var su := clampf(cf - c0, 0.0, 1.0)
				var tv := clampf(rf - r0, 0.0, 1.0)
				var f0 := _first[sh]
				var cs := [[r0, c0, (1.0 - su) * (1.0 - tv)], [r0, c1, su * (1.0 - tv)], [r1, c0, (1.0 - su) * tv], [r1, c1, su * tv]]
				for e in cs:
					if float(e[2]) <= 0.0:
						continue
					nbs[v * 8 + slot] = nb + f0 + int(e[0]) * nc + int(e[1])
					nws[v * 8 + slot] = float(e[2]) * share
					slot += 1
			var total := 0.0
			for k in 8:
				total += nws[v * 8 + k]
			if total > 1e-6:
				for k in 8:
					nws[v * 8 + k] /= total
			else:
				nws[v * 8] = 1.0
		arr[Mesh.ARRAY_BONES] = nbs
		arr[Mesh.ARRAY_WEIGHTS] = nws
		var flags := (om.surface_get_format(s) & custom_mask) | Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		out.add_surface_from_arrays(om.surface_get_primitive_type(s), arr, om.surface_get_blend_shape_arrays(s), {}, flags)
		out.surface_set_material(s, om.surface_get_material(s))
		out.surface_set_name(s, om.surface_get_name(s))
	return [out, skin]
