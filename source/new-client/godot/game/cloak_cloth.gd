extends RefCounted
## (claude 2026-12-14, cloak cloth) A real cloth for the cloak of the player's own figure and their companion's (owner
## 2026-12-14: "more realistic cloak physics and collisions ... collide with everything on the back - weapons, shields,
## bows, quivers"). Everyone else keeps figure_cloth.gd's limit-based swing.
## - A sheet of COLS x ROWS particles (position-based dynamics, world space) hung from the cloak's top joints: the top
##   row is pinned to the bone the cloak's control bones hang from, so a run trails it by its own inertia. Structural,
##   shear and bend links, and a tether from every particle to its column's pin (heavy wool hardly stretches); the hem
##   rows lighter than the top (a kicking heel moves the hem, it doesn't pass through it).
## - Damped toward the body's own (smoothed) motion and only a little by the air: it lifts behind a run, it does not
##   stream like a flag. A small breeze from the weather (Fig3Figure.wind / wind_dir).
## - Collides with capsules on the body's bones (torso, hips, legs, feet with their heels, arms, neck, head: radii from
##   the figure's own meshes and armour; the torso and thighs shrunk where they would reach the cloak as it hangs, the
##   calves and feet never - owner 2026-12-14 round 2: "the feet need some sort of collision"), the ground (not
##   mounted), a plane it can't come forward of (never through to the front), and the gear on the BACK bones as a
##   one-sided lid: the cloak stays on the body side of a shield, a slung weapon, a bow or a quiver (owner: the gear
##   sits outside the cloak). Hip / belt weapons are never colliders.
## - Steady at any angle (round 2: "vibrates when strafing"): the body's speed is the figure's own, low-passed (not the
##   shoulders' bob); the front plane faces the figure's smoothed back (not the hips, which twist in the strafe clips);
##   the legs only ever push the cloak behind them back; a contact takes out the speed into the collider instead of
##   bouncing off it.
## - Drawn (round 2, owner: "add more bones or places the cloak can bend"): one bone per particle is added to this
##   figure's own skeleton ("Cloak Cloth NN", after all its bones) and the cloak meshes are re-skinned to them once
##   (bilinear weights from the cloak's bind shape projected on the sheet; what the cloak meshes bind to other bones -
##   the hood on the head - kept), each bone posed from its particle and the sheet's surface there, so it folds between
##   and across the columns and its shading follows. Same materials (only the skinning arrays change); the original
##   mesh comes back whenever the cloth is off (out of range, dead, remaster off). If that can't be done for a cloak,
##   the cloak's own 15 bones follow the sheet's L / C / R columns as in round 1 (they are fitted every frame anyway:
##   the hair lies over them).
## FigureCloth.tick runs it (from Fig3Figure.Sway's pass) when fig.cloth_sim is set and the cloak shows; false back:
## FigureCloth's own swing this frame.

const SPC := 3                               # columns from one chain to the next (folds across the back)
const HALF := SPC + 1                        # the centre chain's column
const COLS := 2 * SPC + 3                    # particles across: the L, C, R chains on HALF - SPC, HALF, HALF + SPC
const ROWS := 9                              # particles down (row 0 pinned at the top joints)
const STEP_H := 1.0 / 60.0                   # s: the longest sub-step (one at 60 fps and above, more below)
const MAX_STEPS := 6                         # sub-steps a frame at most (a hitch: the rest is dropped)
const MAX_DT := 0.1                          # s: a longer frame is taken as this
const ITERS := 2                             # constraint passes a sub-step
const GRAVITY := 9.81
const DAMP_BODY := 5.0                       # /s: pull of each particle's speed toward the body's (the wool's weight)
const DRAG_AIR := 0.55                       # /s: pull toward the air's speed (a run lifts it ~20 deg, not a flag)
const STRUCT_K := 1.0                        # stiffness of the links to neighbours (1 inextensible)
const SHEAR_K := 0.6                         # ... of the diagonals
const BEND_K := 0.22                         # ... of the links two apart (how stiffly it folds)
const TETHER_SLACK := 1.03                   # a particle never further from its pin than its column's length x this
const HEM_LIGHT := 2.0                       # the hem row's inverse mass is 1 + this (the top's 1): lighter below
const CLOTH_R := 0.015                       # m: the cloth's thickness round a particle (body colliders)
const GEAR_R := 0.008                        # m: ... against the gear (it sits GAP past the cloak at rest)
const TORSO_PAD := 0.012                     # m: the torso and legs a little fuller than their meshes ...
const REST_CLEAR := 0.008                    # m: ... but the torso and thighs always this clear of it as it hangs
const FRICTION := 0.12                       # 0..1: sliding along a body collider kept back this share
const HEM_FLOW := 1.0                       # how much lighter the hem is in the air than the top (0 the same)
const CALF_SOFT := 1.0                      # ... a calf's (round 4: firm - round 3's soft calves let the legs through)
const FOOT_SOFT := 0.3                       # share of a foot's push taken each step (round 3: the stride's shake)
const CONTACT_BOUNCE := 0.08                 # share of the speed out of a collider kept after a push (0 dead stop)
const FRONT_SLACK := 0.04                    # m: how far forward of where it hangs (to the torso) it may come
const GEAR_BEHIND := 0.12                    # m: behind a piece's outer face the lid still holds (one-sided)
const WIND_MPS := 1.4                        # m/s of air per unit of Fig3Figure.wind (1 calm day, ~2.5 a storm)
const WIND_GUST := 0.45                      # the gusts' share of it
const MAX_REL_SPEED := 9.0                   # m/s: no particle faster than this relative to the body
const VB_TAU := 0.08                         # s: the body's speed low-passed over this (the bob and sway left out)
const BACK_TAU := 0.12                       # s: the figure's back (front plane, legs' push) smoothed over this
const TELEPORT_M := 2.5                      # m: the pins jumping further in a frame: hung afresh
const FAR_M := 4.0                           # m: a particle further from its pin: hung afresh (counted as bad)
const SETTLE_STEPS := 10                     # steps run on a fresh hang (it settles before it is seen)
const BONE_NAME := "Cloak Cloth %02d"        # the grid's bones (added to the figure's own skeleton)

# the body's capsules: bone a, bone b ("" a sphere ahead of a), its default radius as a share of the torso's length
# (pelvis to head), its kind - 1 torso (back reach, shrunk), 2 thighs (shrunk), 3 arms (not shrunk: they move far
# from rest), 4 head, 5 calves, 6 feet (5 and 6 never shrunk: the heels kick up into the hem) - and how far a is moved back
# from b by a share of their distance (a foot's heel behind the ankle)
const SEGS := [
	["Bip01 Pelvis", "Bip01 Spine", 0.2, 1, 0.0], ["Bip01 Spine", "Bip01 Spine1", 0.2, 1, 0.0],
	["Bip01 Spine1", "Bip01 Spine2", 0.21, 1, 0.0], ["Bip01 Spine2", "Bip01 Neck", 0.21, 1, 0.0],
	["Bip01 Neck", "Bip01 Head", 0.1, 1, 0.0],
	["Bip01 L Thigh", "Bip01 R Thigh", 0.14, 2, 0.0],
	["Bip01 L Thigh", "Bip01 L Calf", 0.13, 2, 0.0], ["Bip01 R Thigh", "Bip01 R Calf", 0.13, 2, 0.0],
	["Bip01 L Calf", "Bip01 L Foot", 0.09, 5, 0.0], ["Bip01 R Calf", "Bip01 R Foot", 0.09, 5, 0.0],
	["Bip01 L Foot", "Bip01 L Toe0", 0.075, 6, 0.45], ["Bip01 R Foot", "Bip01 R Toe0", 0.075, 6, 0.45],
	["Bip01 L Clavicle", "Bip01 L UpperArm", 0.09, 3, 0.0], ["Bip01 R Clavicle", "Bip01 R UpperArm", 0.09, 3, 0.0],
	["Bip01 L UpperArm", "Bip01 L Forearm", 0.08, 3, 0.0], ["Bip01 R UpperArm", "Bip01 R Forearm", 0.08, 3, 0.0],
	["Bip01 L Forearm", "Bip01 L Hand", 0.065, 3, 0.0], ["Bip01 R Forearm", "Bip01 R Hand", 0.065, 3, 0.0],
	["Bip01 Head", "", 0.16, 4, 0.0]]
const ANCHORS := ["Bip01 Pelvis", "Bip01 Spine", "Bip01 Spine1", "Bip01 Spine2", "Bip01 Neck"]

var fc                                       # the FigureCloth (its chains, idle turns, gear, frame, meshes' points)
var sk: Skeleton3D
var ok := false                              # built (three chains, a body frame)
var _dirty := true                           # build again next tick (a cloak put on / changed)
var _reset := true                           # hang afresh next tick
var _n := 0
var _rest := PackedVector3Array()            # the sheet as the cloak hangs standing (skeleton space)
var _bind := PackedVector3Array()            # ... as the cloak's bones rest (its meshes' bind shape: the re-skin)
var _x := PackedVector3Array()               # now (world)
var _v := PackedVector3Array()
var _p0 := PackedVector3Array()
var _w := PackedFloat32Array()               # inverse mass: 0 pinned
var _cn := PackedVector3Array()              # this step's contact normal per particle (zero: none)
var _ci := PackedInt32Array()                # the links: ends, rest length (skeleton units), stiffness
var _cj := PackedInt32Array()
var _cl := PackedFloat32Array()
var _ck := PackedFloat32Array()
var _clw := PackedFloat32Array()             # ... rest length in metres at the figure's scale now
var _tl := PackedFloat32Array()              # per particle: its column's length down to it (skeleton units)
var _pin_bone := PackedInt32Array()          # per column: the bone its top hangs from, and where (that bone's space)
var _pin_local := PackedVector3Array()
var _pin_prev := PackedVector3Array()        # last frame's pins (world)
var _c_prev := Vector3.INF                   # ... their middle
var _root_prev := Vector3.INF                # the figure's own place last frame (its speed: _vb)
var _vb := Vector3.ZERO                      # the body's speed, low-passed (world)
var _back_w := Vector3.ZERO                  # the figure's back, smoothed (world, level)
var _anc_bone := PackedInt32Array()          # per anchor slot: the spine bone
var _pa := PackedInt32Array()                # per particle: its anchor slot, how far behind it it hangs (skel units),
var _pd := PackedFloat32Array()              # and where it hangs in that bone's space (a fresh hang)
var _pl := PackedVector3Array()
var _caps: Array = []                        # [bone a, bone b (-1: a sphere ahead of a), radius (skel units), kind, heel]
var _chain_f := PackedFloat32Array()         # per FigureCloth chain: its column
var _chain_a: Array = []                     # per chain: PackedFloat32Array the joints' and tip's share down its length
var _tip_local: Array = []                   # per chain: the hem below its last joint, in that bone's space
var _neck := -1
var _scale := 1.0                            # world metres per skeleton unit
var _phase := 0.0
# this frame's shapes (world)
var _ca := PackedVector3Array()
var _cb := PackedVector3Array()
var _cr := PackedFloat32Array()
var _ck5 := PackedInt32Array()               # (the capsule's kind)
var _bo := PackedVector3Array()              # the gear: middle, axes (z out, behind the figure), half sizes
var _bx := PackedVector3Array()
var _by := PackedVector3Array()
var _bz := PackedVector3Array()
var _bh := PackedVector3Array()
var _ao := PackedVector3Array()              # the anchors' origins
var _air := Vector3.ZERO
var _ground := -INF
# the grid's bones and the re-skinned cloak meshes
var _grid_base := -1                         # the first grid bone (-1: none - the 15 bones draw it)
var _reskin_tried := false
var _skinned: Array = []                     # [MeshInstance3D, its own mesh, its own skin, the grid's mesh, skin]
var _want_grid := false
var _grid_on := false                        # the grid's meshes are on the instances
var _swap_pending := false
static var _reskin_cache := {}               # mesh | skin | first grid bone | bind sheet -> [mesh, skin] ([] failed)
# tests (probe/cloak_probe.gd): measured after every tick while `measure` is on
static var measure := false
var pen_body := 0.0                          # m: deepest a particle sat inside a body capsule this frame
var pen_gear := 0.0                          # m: ... past a gear piece's inner face
var pen_front := 0.0
var pen_legs := 0.0                          # m: deepest a leg sat in the cloth between two points (round 4)
var clip_n := 0                              # links a leg sat over 1 cm into                         # m: ... forward of its front limit
var bad := 0                                 # NaN or flown off (hung afresh)
var resets := 0
var _pf_prev := -1
var _yaw_prev := 0.0
const TURN_CARRY := 0.75                     # (claude 2026-12-15) share of a turn the cloth is carried round with
var _rf := PackedFloat32Array()               # per particle: (its row down the sheet, 0..1) squared
var _held_dt := 0.0                          # s: frames held over (the body didn't move in them)
static var dbg_skip: Array = []               # (the probe's experiments: capsule kinds left out, no front plane, no gear)
static var dbg_no_front := false
static var dbg_no_gear := false
static var dbg_leg_reflect := false          # (true: the legs push straight back only - tried round 3, no better)
static var dbg_damp := -1.0
static var dbg_foot_soft := -1.0
static var dbg_calf_soft := -1.0             # (round 4 tests: the calves' share)
var calf_soft := 1.0
static var dbg_no_edges := false
static var dbg_hem_flow := -1.0
static var dbg_drag := -1.0
static var prof_us := 0                      # (the probe's measure: time spent in tick, and how many ticks)
static var prof_n := 0


func rebuild() -> void:
	_dirty = true
	_reset = true


func reset_next() -> void:
	_reset = true


## The cloth is off this frame (out of range, dead, its swing instead): the cloak's own meshes back.
func grid_off() -> void:
	_want_grid = false
	_queue_swap()


func grid_live() -> bool:
	return _grid_on


# ---------------------------------------------------------------- building

func _build() -> void:
	_dirty = false
	_reset = true
	_reskin_tried = false
	ok = false
	if fc == null or sk == null or int(fc._cloak_n) < 3:
		return
	var frame: Dictionary = fc._frame()
	if frame.is_empty():
		return
	var up: Vector3 = frame.up
	var right: Vector3 = frame.right
	var back: Vector3 = frame.back
	var tl: float = float(frame.L)                       # (the torso's length: the default radii's measure)
	var hem := INF
	for q in (fc._cloak_surface() as PackedVector3Array):
		hem = minf(hem, q.dot(up))
	_tip_local.clear()
	var idle := _chain_joints(true, up, hem)             # (as it hangs standing: the sheet's rest)
	if idle.is_empty():
		return
	var side: Array[float] = []
	for js in idle:
		var s := 0.0
		for p in (js as Array):
			s += (p as Vector3).dot(right)
		side.append(s / (js as Array).size())
	# left, centre, right by where they hang across the back
	var order: Array = range(int(fc._cloak_n))
	order.sort_custom(func(a, b): return side[a] < side[b])
	var il: int = order[0]
	var ic: int = order[1]
	var ir: int = order[order.size() - 1]
	_chain_a.clear()
	var cums: Array = []
	for js in idle:
		var a := _cum(js)
		_chain_a.append(a)
		cums.append(a)
	_chain_f.resize(int(fc._cloak_n))
	for i in int(fc._cloak_n):
		_chain_f[i] = float(HALF)                              # (any chain beyond three: the centre's column)
	_chain_f[il] = float(HALF - SPC)
	_chain_f[ic] = float(HALF)
	_chain_f[ir] = float(HALF + SPC)
	_n = COLS * ROWS
	_rest = _sheet(idle, cums, il, ic, ir)
	# the same sheet as the cloak's bones rest: the shape its meshes are bound in (the re-skin's)
	var bound := _chain_joints(false, up, hem)
	if bound.is_empty():
		return
	var bcums: Array = []
	for js in bound:
		bcums.append(_cum(js))
	_bind = _sheet(bound, bcums, il, ic, ir)
	# the pins: each column's top on the bone its nearest chain's control bone hangs from
	_pin_bone.resize(COLS)
	_pin_local.resize(COLS)
	for c in COLS:
		var chi: int = il if c < HALF - SPC / 2 else (ir if c > HALF + SPC / 2 else ic)
		var top := sk.get_bone_parent(int((fc._chains[chi] as Array)[0]))
		var pin := top
		if top >= 0 and (fc._controls as Array).has(top):
			pin = sk.get_bone_parent(top)
		if pin < 0:
			return
		_pin_bone[c] = pin
		_pin_local[c] = sk.get_bone_global_rest(pin).affine_inverse() * _rest[c]
	# the links
	_ci.clear()
	_cj.clear()
	_cl.clear()
	_ck.clear()
	for r in ROWS:
		for c in COLS:
			var i := r * COLS + c
			if c + 1 < COLS:
				_link(i, i + 1, STRUCT_K)
			if r + 1 < ROWS:
				_link(i, i + COLS, STRUCT_K)
			if r + 1 < ROWS and c + 1 < COLS:
				_link(i, i + COLS + 1, SHEAR_K)
				_link(i + 1, i + COLS, SHEAR_K)
			if c + 2 < COLS:
				_link(i, i + 2, BEND_K)
			if r + 2 < ROWS:
				_link(i, i + 2 * COLS, BEND_K)
	_clw.resize(_cl.size())
	_clw.fill(0.0)
	_scale = -1.0                                            # (the links' metres worked out at the first tick)
	_tl.resize(_n)
	for c in COLS:
		_tl[c] = 0.0
		for r in range(1, ROWS):
			var i := r * COLS + c
			_tl[i] = _tl[i - COLS] + _rest[i].distance_to(_rest[i - COLS])
	_w.resize(_n)
	for i in _n:
		var rf := float(i / COLS) / float(ROWS - 1)
		_w[i] = 0.0 if i < COLS else 1.0 + HEM_LIGHT * rf * rf
	_rf.resize(_n)
	for i in _n:
		var rf2 := float(i / COLS) / float(ROWS - 1)
		_rf[i] = rf2 * rf2
	# the anchors (the torso's bones): each particle's nearest by height, how far behind it it hangs
	_anc_bone.clear()
	var heights: Array[float] = []
	for nm in ANCHORS:
		var b := sk.find_bone(nm)
		if b < 0:
			continue
		_anc_bone.append(b)
		heights.append(sk.get_bone_global_rest(b).origin.dot(up))
	if _anc_bone.is_empty():
		return
	_pa.resize(_n)
	_pd.resize(_n)
	_pl.resize(_n)
	for i in _n:
		var h := _rest[i].dot(up)
		var best := 0
		for k in heights.size():
			if absf(heights[k] - h) < absf(heights[best] - h):
				best = k
		var g := sk.get_bone_global_rest(_anc_bone[best])
		_pa[i] = best
		_pd[i] = (_rest[i] - g.origin).dot(back)
		_pl[i] = g.affine_inverse() * _rest[i]
	# the body's capsules, from the figure's own meshes (its armour too)
	var m: float = fc._m()
	var pts: Dictionary = fc._body_points()
	_caps.clear()
	_neck = sk.find_bone("Bip01 Neck")
	for sg in SEGS:
		var a := sk.find_bone(String(sg[0]))
		var b := sk.find_bone(String(sg[1])) if String(sg[1]) != "" else -1
		if a < 0 or (String(sg[1]) != "" and b < 0):
			continue
		var kind := int(sg[3])
		var def := float(sg[2]) * tl
		var r := def
		var hips := String(sg[1]) == "Bip01 R Thigh"          # (across the hips: no one bone's points to measure)
		if kind != 4 and not hips:
			var ga := sk.get_bone_global_rest(a)
			var e := ga.affine_inverse() * sk.get_bone_global_rest(b).origin
			var pp: Array = pts.get(a, [])
			if pp.size() >= 12 and e.length() > 1e-4:
				# (the torso: how far it reaches behind - the cloak's side; a limb: all round)
				var toward := (ga.basis.inverse() * back).normalized() if kind == 1 else Vector3.ZERO
				var got: float = fc._spread(pp, Vector3.ZERO, e, toward)
				if got > 0.0:
					r = clampf(got, def * 0.5, def * 1.6)
		if kind == 1 or kind == 2:
			r += TORSO_PAD * m
			# never reaching the cloak as it hangs: it would start pushed off the back
			var ra := sk.get_bone_global_rest(a).origin
			var rb := sk.get_bone_global_rest(b).origin
			var lim := r
			for i in range(COLS, _n):
				lim = minf(lim, _seg_dist(_rest[i], ra, rb) - (CLOTH_R + REST_CLEAR) * m)
			r = maxf(lim, r * 0.35)
		elif kind == 5 or kind == 6:
			r += TORSO_PAD * m * 1.2                        # (round 3: the soles still came through - fuller)
		_caps.append([a, b, r, kind, float(sg[4])])
	_x.resize(_n)
	_v.resize(_n)
	_p0.resize(_n)
	_cn.resize(_n)
	_phase = float(fc.get_instance_id() % 997) * 0.53
	ok = true


## Each chain's joints and its hem (skeleton space): idle - as it hangs standing (FigureCloth's idle turns; the hem
## measured from the cloak's lowest point, kept per chain in _tip_local), else as its bones rest. [] when it can't be.
func _chain_joints(idle: bool, up: Vector3, hem: float) -> Array:
	var out := []
	for i in int(fc._cloak_n):
		var ch: Array = fc._chains[i]
		var top := sk.get_bone_parent(int(ch[0]))
		var g := sk.get_bone_global_rest(top) if top >= 0 else Transform3D.IDENTITY
		if idle and top >= 0 and fc._held.has(top):
			var pp := sk.get_bone_parent(top)
			g = (sk.get_bone_global_rest(pp) if pp >= 0 else Transform3D.IDENTITY) \
					* Transform3D(Basis(fc._held[top] as Quaternion), sk.get_bone_rest(top).origin)
		var js: Array[Vector3] = []
		for b in ch:
			if idle:
				g = g * Transform3D(Basis(fc._held[int(b)] as Quaternion), sk.get_bone_rest(int(b)).origin)
			else:
				g = sk.get_bone_global_rest(int(b))
			js.append(g.origin)
		var n := js.size()
		if idle:
			var seg := js[n - 1] - js[n - 2]
			var sl := seg.length()
			if sl < 1e-5:
				return []
			var dir := seg / sl
			var ln := sl
			if hem < INF:
				ln = clampf((js[n - 1].dot(up) - hem) / maxf(-dir.dot(up), 0.3), sl * 0.3, sl * 2.5)
			var tip := js[n - 1] + dir * ln
			_tip_local.append(g.basis.inverse() * (tip - g.origin))
			js.append(tip)
		else:
			if i >= _tip_local.size():
				return []
			js.append(g * (_tip_local[i] as Vector3))
		out.append(js)
	return out


## A polyline's points' shares of its length.
static func _cum(js: Array) -> PackedFloat32Array:
	var cum := PackedFloat32Array([0.0])
	for k in range(1, js.size()):
		cum.append(cum[k - 1] + (js[k] as Vector3).distance_to(js[k - 1]))
	var total := maxf(cum[cum.size() - 1], 1e-6)
	for k in cum.size():
		cum[k] = cum[k] / total
	return cum


## The sheet: each row at the same share down the three chains, across them on a curve through the three (beyond the
## outer two straight on along it, a column's spacing: the cloak's edges).
func _sheet(joints: Array, cums: Array, il: int, ic: int, ir: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(COLS * ROWS)
	for r in ROWS:
		var a := float(r) / float(ROWS - 1)
		var pl := _along(joints[il], cums[il], a)
		var pc := _along(joints[ic], cums[ic], a)
		var pr := _along(joints[ir], cums[ir], a)
		var d := (pr - pl) * 0.5
		var kq := (pr + pl) * 0.5 - pc
		for c in COLS:
			var u := float(c - HALF) / float(SPC)
			var p: Vector3
			if absf(u) <= 1.0:
				p = pc + d * u + kq * u * u
			else:
				var s := signf(u)
				p = pc + d * s + kq + (d + kq * (2.0 * s)) * (u - s)
			out[r * COLS + c] = p
	return out


func _link(i: int, j: int, k: float) -> void:
	if i < COLS and j < COLS:
		return                                              # (two pins)
	_ci.append(i)
	_cj.append(j)
	_cl.append(_rest[i].distance_to(_rest[j]))
	_ck.append(k)


## A point a share down a polyline (by its points' shares).
static func _along(js: Array, cum: PackedFloat32Array, a: float) -> Vector3:
	for k in range(1, cum.size()):
		if a <= cum[k] or k == cum.size() - 1:
			var span := cum[k] - cum[k - 1]
			var f := clampf((a - cum[k - 1]) / span, 0.0, 1.0) if span > 1e-6 else 0.0
			return (js[k - 1] as Vector3).lerp(js[k], f)
	return js[0]


static func _seg_dist(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0) if l2 > 1e-10 else 0.0
	return p.distance_to(a + ab * t)


# ---------------------------------------------------------------- every frame

## FigureCloth.tick: dt, fresh (the first frame in range), riding (no ground under the cloak). false: not built - its
## own swing this frame.
func tick(dt: float, fresh: bool, riding: bool) -> bool:
	var t0 := Time.get_ticks_usec()
	var r := _tick(dt, fresh, riding)
	prof_us += Time.get_ticks_usec() - t0
	prof_n += 1
	return r


func _tick(dt: float, fresh: bool, riding: bool) -> bool:
	if _dirty:
		_build()
	if not ok:
		grid_off()
		return false
	var skx := sk.global_transform
	var sc := skx.basis.get_scale()
	var s := (absf(sc.x) + absf(sc.y) + absf(sc.z)) / 3.0
	if absf(s - _scale) > absf(_scale) * 0.005 or _clw.size() != _cl.size():
		_scale = s
		_clw.resize(_cl.size())
		for k in _cl.size():
			_clw[k] = _cl[k] * s
	var pins := PackedVector3Array()
	pins.resize(COLS)
	var cnow := Vector3.ZERO
	for c in COLS:
		pins[c] = skx * (sk.get_bone_global_pose(_pin_bone[c]) * _pin_local[c])
		cnow += pins[c]
	cnow /= float(COLS)
	dt = clampf(dt, 0.001, MAX_DT)
	# the body's speed and back, smoothed: from the figure's own place and facing (not the shoulders' bob, not the hips'
	# twist in a strafe clip - round 2, the vibration)
	var fig3 := fc.fig as Node3D
	var root := fig3.global_position if fig3 else cnow
	var bw := -(fig3.global_basis.z) if fig3 else Vector3.BACK
	bw.y = 0.0
	bw = bw.normalized() if bw.length_squared() > 1e-8 else Vector3.BACK
	var fresh_hang := _reset or fresh or _pin_prev.size() != COLS or _c_prev == Vector3.INF \
			or cnow.distance_to(_c_prev) > TELEPORT_M or _root_prev == Vector3.INF
	# (claude 2026-12-14, round 2 test: the vibration) the player moves in physics ticks (60 a second) while frames come
	# faster: a frame the body hasn't moved in while it is on the move is held over, its time added to the next - the
	# cloth otherwise saw the body stop, then jump double, every other frame (the buzz in strafes and runs; the colliders
	# were ruled out one by one)
	# (round 3, owner: "when the cloak is resetting it gets to be low FPS") held only for a figure moved in physics ticks
	# (the player's own) and only while no tick has come since the last step - never on its speed (a stop held it at
	# ~20 fps until that decayed; a companion, moved by the network, was held every frame it hadn't moved)
	var pf := Engine.get_physics_frames()
	var ticked := fc.fig != null and bool(fc.fig.get_meta("cloth_ticked", false))
	if not fresh_hang and ticked and pf == _pf_prev and _held_dt < 0.034:
		_held_dt += dt
		_fit()
		if _grid_base >= 0:
			_pose_grid()
		return true
	dt = minf(dt + _held_dt, MAX_DT)
	_held_dt = 0.0
	_pf_prev = pf
	if fresh_hang:
		_vb = Vector3.ZERO
		_back_w = bw
	else:
		var raw := (root - _root_prev) / dt
		if raw.length() > 30.0:
			raw = raw.normalized() * 30.0
		_vb = _vb.lerp(raw, 1.0 - exp(-dt / VB_TAU))
		_back_w = _back_w.lerp(bw, 1.0 - exp(-dt / BACK_TAU))
		_back_w = _back_w.normalized() if _back_w.length_squared() > 1e-8 else bw
	_root_prev = root
	var yaw_now := fig3.global_rotation.y if fig3 else 0.0
	var dy := 0.0 if fresh_hang else wrapf(yaw_now - _yaw_prev, -PI, PI)
	_yaw_prev = yaw_now
	_shapes(skx, riding)
	if fresh_hang:
		_hang(skx, pins)
	else:
		var t := Time.get_ticks_msec() / 1000.0
		var gust := 1.0 + WIND_GUST * (0.6 * sin(t * 1.3 + _phase) + 0.4 * sin(t * 3.7 + _phase * 2.0))
		var wd: Vector2 = Fig3Figure.wind_dir
		_air = Vector3(wd.x, 0.0, wd.y) * (Fig3Figure.wind * WIND_MPS * gust)
		# (claude 2026-12-15, owner: "the hairs and cloaks whip very fast ... the instantaneous nature of how the
		# momentum can change") the figure turns on the spot in a frame: the cloth is carried most of the way round
		# with it, not flung - it still swings a little, and trails and settles as before
		if absf(dy) > 1e-5:
			var q := Basis(Vector3.UP, dy * TURN_CARRY)
			for i in _n:
				if _w[i] > 0.0:
					_x[i] = root + q * (_x[i] - root)
					_v[i] = q * _v[i]
		var n := clampi(ceili(dt / STEP_H - 1e-4), 1, MAX_STEPS)
		var h := dt / float(n)
		for k in n:
			_step(h, float(k + 1) / float(n), pins, _vb)
	_pin_prev = pins
	_c_prev = cnow
	# flown off, or not a number: hung afresh (never seen exploding)
	var far2 := FAR_M * FAR_M
	for i in _n:
		var p := _x[i]
		if not p.is_finite() or p.distance_squared_to(cnow) > far2:
			bad += 1
			_hang(skx, pins)
			break
	_fit()
	# the grid's bones: made (and the meshes re-skinned) outside the skeleton's pass, then posed every frame
	if _grid_base < 0 and not _reskin_tried:
		_reskin_tried = true
		_reskin.call_deferred()
	if _grid_base >= 0:
		_pose_grid()
		_want_grid = true
		_queue_swap()
	if measure:
		_measure()
	return true


## This frame's colliders (world): the body's capsules, the gear's boxes, the anchors, the ground.
func _shapes(skx: Transform3D, riding: bool) -> void:
	_ca.resize(_caps.size())
	_cb.resize(_caps.size())
	_cr.resize(_caps.size())
	_ck5.resize(_caps.size())
	for k in _caps.size():
		var cp: Array = _caps[k]
		var a := skx * sk.get_bone_global_pose(int(cp[0])).origin
		var r := float(cp[2]) * _scale
		var b := a
		if int(cp[1]) >= 0:
			b = skx * sk.get_bone_global_pose(int(cp[1])).origin
			if float(cp[4]) > 0.0:
				a -= (b - a) * float(cp[4])                   # (a foot: back over its heel)
				a.y -= r * 0.55                               # (round 3: down to the sole - the bone runs at the ankle)
				b.y -= r * 0.55
		elif _neck >= 0:                                     # (the head: a sphere over the head bone)
			var nk := skx * sk.get_bone_global_pose(_neck).origin
			var d := (a - nk).normalized() if a.distance_to(nk) > 1e-5 else Vector3.UP
			a += d * r * 0.6
			b = a
		_ca[k] = a
		_cb[k] = b
		_cr[k] = r + CLOTH_R
		_ck5[k] = int(cp[3])
	# the gear on the back where its bone is now (not the attachment's node: that is a frame behind - at a run, a hand's
	# breadth); only what hangs on the back bones (round 2: never a weapon at the hip)
	_bo.clear()
	_bx.clear()
	_by.clear()
	_bz.clear()
	_bh.clear()
	for g in fc._gear:
		var w = g.node
		if not is_instance_valid(w) or not (w as Node3D).is_visible_in_tree():
			continue
		var at := (w as Node).get_parent()
		var bn := String((at as BoneAttachment3D).bone_name) if at is BoneAttachment3D else ""
		if not (bn in ["Bip01 L Back", "Bip01 R Back"] or (at != null and at.has_meta("back_gear"))):
			continue
		var box: AABB = g.box
		if box.size == Vector3.ZERO:
			continue
		var gx := skx * sk.get_bone_global_pose(int(g.bone)) * (w as Node3D).transform
		var dirs: Array[Vector3] = []
		var halfs: Array[float] = []
		for i in 3:
			var unit := Vector3.ZERO
			unit[i] = box.size[i] * 0.5
			var e := gx.basis * unit
			halfs.append(e.length())
			dirs.append(e.normalized() if e.length() > 1e-6 else Vector3.ZERO)
		var zi := 0
		for i in 3:
			if absf(dirs[i].dot(_back_w)) > absf(dirs[zi].dot(_back_w)):
				zi = i
		var z := dirs[zi] if dirs[zi].dot(_back_w) >= 0.0 else -dirs[zi]
		var xi := (zi + 1) % 3
		var yi := (zi + 2) % 3
		if absf(dirs[xi].y) > absf(dirs[yi].y):              # (y the more upright of the two: entering from below)
			var sw := xi
			xi = yi
			yi = sw
		_bo.append(gx * box.get_center())
		_bx.append(dirs[xi])
		_by.append(dirs[yi])
		_bz.append(z)
		_bh.append(Vector3(halfs[xi], halfs[yi], halfs[zi]))
	_ao.resize(_anc_bone.size())
	for k in _anc_bone.size():
		_ao[k] = skx * sk.get_bone_global_pose(_anc_bone[k]).origin
	_ground = -INF if riding or fc.fig == null else (fc.fig as Node3D).global_position.y + 0.01


## Hung afresh: every particle where the cloak hangs on the torso now, then let settle.
func _hang(skx: Transform3D, pins: PackedVector3Array) -> void:
	_reset = false
	resets += 1
	for i in _n:
		_x[i] = skx * (sk.get_bone_global_pose(_anc_bone[_pa[i]]) * _pl[i])
		_v[i] = Vector3.ZERO
	for c in COLS:
		_x[c] = pins[c]
	_pin_prev = pins
	_air = Vector3.ZERO
	for _k in SETTLE_STEPS:
		_step(STEP_H, 1.0, pins, Vector3.ZERO)
	for i in _n:
		_v[i] = Vector3.ZERO


func _step(h: float, f: float, pins: PackedVector3Array, vb: Vector3) -> void:
	var x := _x
	var v := _v
	var p0 := _p0
	var w := _w
	var g := Vector3(0.0, -GRAVITY, 0.0)
	var air := _air
	var maxr2 := MAX_REL_SPEED * MAX_REL_SPEED
	var dmp := DAMP_BODY if dbg_damp < 0.0 else dbg_damp
	var dra := DRAG_AIR if dbg_drag < 0.0 else dbg_drag
	var hf := HEM_FLOW if dbg_hem_flow < 0.0 else dbg_hem_flow
	for i in _n:
		p0[i] = x[i]
		if i < COLS:
			x[i] = _pin_prev[i].lerp(pins[i], f)
			continue
		var vi := v[i]
		# (round 4, owner: "the bottom of the cloak ... a little bit less weighty, so it flaps back further than the
		# top half when running") the lower rows feel the air more and the body's pull less
		var lf := _rf[i] * hf
		vi += (g + (air - vi) * (dra * (1.0 + 2.0 * lf)) - (vi - vb) * (dmp * (1.0 - 0.35 * lf))) * h
		var rel := vi - vb
		if rel.length_squared() > maxr2:
			vi = vb + rel.normalized() * MAX_REL_SPEED
		x[i] += vi * h
	# the links (Gauss-Seidel), then the tethers to the pins
	var ci := _ci
	var cj := _cj
	var cl := _clw
	var ck := _ck
	var nc := ci.size()
	for _it in ITERS:
		for k in nc:
			var a := ci[k]
			var b := cj[k]
			var wa := w[a]
			var wb := w[b]
			var d := x[b] - x[a]
			var l := d.length()
			if l < 1e-7:
				continue
			var corr := d * ((l - cl[k]) / (l * (wa + wb)) * ck[k])
			x[a] += corr * wa
			x[b] -= corr * wb
	var sl := TETHER_SLACK * _scale
	for i in range(COLS, _n):
		var top := x[i % COLS]
		var d := x[i] - top
		var lim := _tl[i] * sl
		if d.length_squared() > lim * lim:
			x[i] = top + d.normalized() * lim
	_cn.fill(Vector3.ZERO)
	x = _collide(x, p0, h, vb)
	var cn := _cn
	# the speeds from the moves; a contact keeps only a little of its speed out of the collider (no bounce, no buzz)
	for i in range(COLS, _n):
		var vi := (x[i] - p0[i]) / h
		var nrm := cn[i]
		if nrm != Vector3.ZERO:
			nrm = nrm.normalized()
			var rel := vi - vb
			var out := rel.dot(nrm)
			if out > 0.0:
				vi -= nrm * (out * (1.0 - CONTACT_BOUNCE))
		v[i] = vi
	_x = x
	_v = v
	_p0 = p0


## Pushed out of what it may not be in: forward of the torso, the body, the gear (from the body side only), the ground.
## _cn: each particle's contact normals added up.
func _collide(x: PackedVector3Array, p0: PackedVector3Array, h: float, vb: Vector3) -> PackedVector3Array:
	var an := _back_w
	for i in (range(COLS, _n) if not dbg_no_front else []):
		var s := _pa[i]
		var lim := _pd[i] * _scale - FRONT_SLACK
		var d := (x[i] - _ao[s]).dot(an)
		if d < lim:
			x[i] += an * (lim - d)
			_cn[i] += an
	# the body: the sheet's box first (a capsule nowhere near it is skipped)
	var lo := x[0]
	var hi := x[0]
	for i in _n:
		lo = lo.min(x[i])
		hi = hi.max(x[i])
	var step := vb * h
	var foot_soft := FOOT_SOFT if dbg_foot_soft < 0.0 else dbg_foot_soft
	calf_soft = CALF_SOFT if dbg_calf_soft < 0.0 else dbg_calf_soft
	for k in _ca.size():
		var a := _ca[k]
		var b := _cb[k]
		var rr := _cr[k]
		var clo := a.min(b) - Vector3(rr, rr, rr)
		var chi := a.max(b) + Vector3(rr, rr, rr)
		if clo.x > hi.x or clo.y > hi.y or clo.z > hi.z or chi.x < lo.x or chi.y < lo.y or chi.z < lo.z:
			continue
		if not dbg_skip.is_empty() and dbg_skip.has(_ck5[k]):
			continue
		var legs := _ck5[k] == 2 or _ck5[k] == 5 or _ck5[k] == 6
		var soft := foot_soft if _ck5[k] == 6 else (calf_soft if _ck5[k] == 5 else 1.0)
		var ab := b - a
		var l2 := ab.length_squared()
		var r2 := rr * rr
		for i in range(COLS, _n):
			var p := x[i]
			var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0) if l2 > 1e-10 else 0.0
			var q := a + ab * t
			var d := p - q
			var dd := d.length_squared()
			if dd >= r2:
				continue
			var nrm: Vector3
			if dd > 1e-12:
				nrm = d / sqrt(dd)
			else:
				nrm = an
			# a leg only ever pushes the cloak hanging behind it further back (a heel that came past the middle of a
			# particle in one step would otherwise throw it out in front, against the front plane: the buzz and the
			# clipping in a run)
			if legs and _pd[i] > 0.0 and not dbg_leg_reflect:
				var nb0 := nrm.dot(an)
				if nb0 < 0.0:
					nrm = (nrm - an * (2.0 * nb0)).normalized()
			elif legs and _pd[i] > 0.0:
				# (round 3, the shake on diagonals: the legs run 45 degrees off the torso there, and their sideways
				# push threw the hem left and right each stride) straight back along the back only, as far as it
				# takes to clear the leg
				var nb := maxf(nrm.dot(an), 0.35)
				var dep := rr - sqrt(dd)
				x[i] = p + an * (dep / nb)
				_cn[i] += an
				continue
			var np := q + nrm * rr                           # (reflected: out on the back side, whatever it was)
			var mv := np - p0[i] - step
			np -= (mv - nrm * mv.dot(nrm)) * FRICTION
			# (round 3: the shake on strafes and diagonals was the calves and feet - measured, gone with them left
			# out) a foot only eases the cloth aside, a share of the way each step: a stride's kick no longer snaps
			# the hem back and forth, while the sole still can't come through
			x[i] = p.lerp(np, soft) if soft < 1.0 else np
			_cn[i] += nrm
	# (round 4, owner: the clipping starts at the ankles and the backs of the calves) the cloth between the points:
	# each link down the lower sheet against the legs, both its ends pushed off so the point nearest the leg clears it
	if not dbg_no_edges:
		x = _edges(x, lo, hi, an, foot_soft)
	# the gear on the back: a lid - the cloak stays on its inner side (owner 2026-12-14: the gear sits outside the
	# cloak); what comes up from below its lower end (the hem swinging back under a slung weapon's tip) goes round it
	var gr := GEAR_R * _scale
	for k in (_bo.size() if not dbg_no_gear else 0):
		var o := _bo[k]
		var ax := _bx[k]
		var ay := _by[k]
		var az := _bz[k]
		var hh := _bh[k]
		var inner := -hh.z - gr
		var outer := hh.z + GEAR_BEHIND
		for i in range(COLS, _n):
			var lp := x[i] - o
			var lz := lp.dot(az)
			if lz <= inner or lz >= outer:
				continue
			if absf(lp.dot(ax)) > hh.x + gr or absf(lp.dot(ay)) > hh.y + gr:
				continue
			if absf((p0[i] - o).dot(ay)) > hh.y + gr and (p0[i] - o).dot(az) > inner:
				continue
			x[i] += az * (inner - lz)
			_cn[i] -= az
	if _ground > -INF:
		for i in range(COLS, _n):
			var p := x[i]
			if p.y < _ground:
				p.y = _ground
				x[i] = p
				_cn[i] += Vector3.UP
	return x


func _edges(x: PackedVector3Array, lo: Vector3, hi: Vector3, an: Vector3, foot_soft: float) -> PackedVector3Array:
	var r0 := int(ROWS / 3.0)
	for k in _ca.size():
		var kd := _ck5[k]
		if kd != 2 and kd != 5 and kd != 6:
			continue
		if not dbg_skip.is_empty() and dbg_skip.has(kd):
			continue
		var a := _ca[k]
		var b := _cb[k]
		var rr := _cr[k]
		var clo := a.min(b) - Vector3(rr, rr, rr)
		var chi := a.max(b) + Vector3(rr, rr, rr)
		if clo.x > hi.x or clo.y > hi.y or clo.z > hi.z or chi.x < lo.x or chi.y < lo.y or chi.z < lo.z:
			continue
		var soft := foot_soft if kd == 6 else (calf_soft if kd == 5 else 1.0)
		var d2 := b - a
		var bb := d2.dot(d2)
		for r in range(r0, ROWS - 1):
			for c in COLS:
				var i := r * COLS + c
				var j := i + COLS
				var p := x[i]
				var q := x[j]
				# the closest points of the link p-q (s) and the leg's axis a-b (t)
				var d1 := q - p
				var rv := p - a
				var aa := d1.dot(d1)
				var e := d2.dot(rv)
				var cc := d1.dot(rv)
				var bc := d1.dot(d2)
				var den := aa * bb - bc * bc
				var sp := clampf((bc * e - cc * bb) / den, 0.0, 1.0) if den > 1e-12 else 0.0
				var t := (bc * sp + e) / bb if bb > 1e-12 else 0.0
				if t < 0.0:
					t = 0.0
					sp = clampf(-cc / aa, 0.0, 1.0) if aa > 1e-12 else 0.0
				elif t > 1.0:
					t = 1.0
					sp = clampf((bc - cc) / aa, 0.0, 1.0) if aa > 1e-12 else 0.0
				if sp < 0.1 or sp > 0.9:
					continue                                 # (at an end: the point's own test has it)
				var cp := p + d1 * sp
				var ca := a + d2 * t
				var dv := cp - ca
				var dd := dv.length_squared()
				if dd >= rr * rr:
					continue
				var dist := sqrt(dd)
				var nrm := dv / dist if dist > 1e-6 else an
				if _pd[i] > 0.0:
					var nb := nrm.dot(an)
					if nb < 0.0:
						nrm = (nrm - an * (2.0 * nb)).normalized()
						dist = -dist                         # (came past the axis: out the back side)
				var dep := (rr - dist) * soft
				var f := dep / (sp * sp + (1.0 - sp) * (1.0 - sp))
				x[i] = p + nrm * (f * (1.0 - sp))
				x[j] = q + nrm * (f * sp)
				_cn[i] += nrm
				_cn[j] += nrm
	return x


## The cloak's 15 bones to the sheet (the hair lies over them; they draw it when the re-skin couldn't be made): the
## control bones as they hang standing, each chain's joints turned in order so the next joint (the hem, after the
## last) lies toward the sheet's column through them.
func _fit() -> void:
	var inv := sk.global_transform.affine_inverse()
	for b in fc._controls:
		fc._hold(int(b), 0.0)
	for i in int(fc._cloak_n):
		var ch: Array = fc._chains[i]
		for b in ch:
			sk.set_bone_pose_rotation(int(b), fc._held[int(b)] as Quaternion)
		var f: float = _chain_f[i]
		var arcs: PackedFloat32Array = _chain_a[i]
		for j in ch.size():
			var b := int(ch[j])
			var g := sk.get_bone_global_pose(b)
			var child: Vector3 = sk.get_bone_pose_position(int(ch[j + 1])) if j + 1 < ch.size() else (_tip_local[i] as Vector3)
			var cur := g.basis * child
			var want := inv * _sample(f, arcs[j + 1]) - g.origin
			if cur.length_squared() < 1e-12 or want.length_squared() < 1e-12:
				continue
			var cn := cur.normalized()
			var wn := want.normalized()
			var dot := cn.dot(wn)
			if dot > 0.999999 or dot < -0.995:
				continue
			var p := sk.get_bone_parent(b)
			var pg := sk.get_bone_global_pose(p) if p >= 0 else Transform3D.IDENTITY
			var ng := Transform3D(Basis(Quaternion(cn, wn)) * g.basis, g.origin)
			sk.set_bone_pose_rotation(b, (pg.affine_inverse() * ng).basis.get_rotation_quaternion())


## The sheet (world) at a column (fractional) and a share down it.
func _sample(f: float, a: float) -> Vector3:
	var c0 := clampi(floori(f), 0, COLS - 2)
	var fu := clampf(f - c0, 0.0, 1.0)
	var rr := clampf(a, 0.0, 1.0) * float(ROWS - 1)
	var r0 := clampi(floori(rr), 0, ROWS - 2)
	var fv := clampf(rr - r0, 0.0, 1.0)
	var i := r0 * COLS + c0
	var top := _x[i].lerp(_x[i + 1], fu)
	var bot := _x[i + COLS].lerp(_x[i + COLS + 1], fu)
	return top.lerp(bot, fv)


# ---------------------------------------------------------------- the grid's bones (round 2)

## A particle's frame on a sheet: x along its row (to the right neighbour), y up its column, z out of the sheet.
static func _frame_at(pts: PackedVector3Array, r: int, c: int) -> Basis:
	var xr := pts[r * COLS + mini(c + 1, COLS - 1)] - pts[r * COLS + maxi(c - 1, 0)]
	var yu := pts[maxi(r - 1, 0) * COLS + c] - pts[mini(r + 1, ROWS - 1) * COLS + c]
	var zz := xr.cross(yu)
	if xr.length_squared() < 1e-12 or zz.length_squared() < 1e-12:
		return Basis.IDENTITY
	var bx := xr.normalized()
	var bz := zz.normalized()
	return Basis(bx, bz.cross(bx), bz)


## Each grid bone to its particle (skeleton space; the grid's bones have no parent).
func _pose_grid() -> void:
	var inv := sk.global_transform.affine_inverse()
	var ps := PackedVector3Array()
	ps.resize(_n)
	for i in _n:
		ps[i] = inv * _x[i]
	var base := _grid_base
	for r in ROWS:
		for c in COLS:
			var i := r * COLS + c
			sk.set_bone_pose_position(base + i, ps[i])
			sk.set_bone_pose_rotation(base + i, _frame_at(ps, r, c).get_rotation_quaternion())


func _queue_swap() -> void:
	if (_want_grid and _grid_base >= 0) != _grid_on and not _swap_pending:
		_swap_pending = true
		_swap.call_deferred()


## The cloak's instances onto the grid's meshes or back onto their own (outside the skeleton's pass), their morphs
## (the body sliders) kept.
func _swap() -> void:
	_swap_pending = false
	var on := _want_grid and _grid_base >= 0 and not _skinned.is_empty()
	if on == _grid_on:
		return
	for e in _skinned:
		_put(e, on)
	_grid_on = on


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


## The grid's bones on this figure's skeleton (once), and every cloak mesh it wears re-skinned to them. Deferred: never
## inside the skeleton's own pass. Any failure leaves the 15 bones drawing it.
func _reskin() -> void:
	if not ok or not is_instance_valid(sk) or fc == null or fc.fig == null:
		return
	# (the instances back on their own meshes first: a rebuild after a cloak change)
	for e in _skinned:
		_put(e, false)
	_grid_on = false
	_skinned.clear()
	_grid_base = -1
	var base := int(sk.get_meta("cloak_cloth_base", -1))
	if base < 0 or base + _n > sk.get_bone_count() or sk.get_bone_name(base) != BONE_NAME % 0 \
			or sk.find_bone(BONE_NAME % (_n - 1)) != base + _n - 1:
		if sk.find_bone(BONE_NAME % 0) >= 0:
			push_warning("cloak cloth: grid bones of another size on this skeleton - the 15 bones draw it")
			return
		base = sk.get_bone_count()
		for k in _n:
			var b := sk.add_bone(BONE_NAME % k)
			if b != base + k:
				push_warning("cloak cloth: the grid's bones didn't add in order - the 15 bones draw it")
				return
		sk.set_meta("cloak_cloth_base", base)
	var binds: Array[Transform3D] = []
	for r in ROWS:
		for c in COLS:
			binds.append(Transform3D(_frame_at(_bind, r, c), _bind[r * COLS + c]))
	for k in _n:
		sk.set_bone_rest(base + k, binds[k])
		sk.reset_bone_pose(base + k)
	var key_sheet := hash(_bind)
	var parts: Dictionary = fc.fig.get("_meshes")
	var made := []
	for key in parts:
		if not String(key).begins_with("cloak"):
			continue
		for x in parts[key]:
			var mi := x as MeshInstance3D
			if mi == null or mi.mesh == null or mi.skin == null:
				continue
			var orig: Array = mi.get_meta("cloak_cloth_orig", [])
			if orig.is_empty() or (mi.mesh != orig[0] and not _is_grid_mesh(mi.mesh)):
				orig = [mi.mesh, mi.skin]                     # (its own: kept for when the cloth is off)
				mi.set_meta("cloak_cloth_orig", orig)
			var om := orig[0] as Mesh
			var os := orig[1] as Skin
			var ck := "%d|%d|%d|%d" % [om.get_rid().get_id(), os.get_rid().get_id(), base, key_sheet]
			if not _reskin_cache.has(ck):
				_reskin_cache[ck] = _reskin_mesh(om, os, base, binds)
			var got: Array = _reskin_cache[ck]
			if got.is_empty():
				push_warning("cloak cloth: %s couldn't be re-skinned - the 15 bones draw it" % String(key))
				return
			made.append([mi, om, os, got[0], got[1]])
	if made.is_empty():
		return
	_skinned = made
	_grid_base = base
	_queue_swap()


static func _is_grid_mesh(m: Mesh) -> bool:
	return m != null and m.has_meta("cloak_cloth")


## A cloak mesh bound to the grid: each vertex's share on the cloak's bones (and their " def" copies, and the control
## bones) moved to the four grid bones round where it lies on the sheet (bilinear); its share on any other bone (the
## hood on the head) kept. [new mesh, new skin], or [] when its binds aren't one consistent bind shape.
func _reskin_mesh(om: Mesh, os: Skin, base: int, binds: Array[Transform3D]) -> Array:
	var mesh := om as ArrayMesh
	if mesh == null:
		return []
	var nb := os.get_bind_count()
	var is_cloak := PackedByteArray()
	is_cloak.resize(nb)
	var have_t := false
	var tm := Transform3D.IDENTITY                      # the mesh's space -> the skeleton's, as its cloak bones rest
	var probe: Array[Vector3] = []
	var aabb := mesh.get_aabb()
	for i in 8:
		probe.append(aabb.get_endpoint(i))
	var tol := 0.02 * float(fc._m())
	for i in nb:
		var nm := String(os.get_bind_name(i))
		var b := sk.find_bone(nm) if nm != "" else os.get_bind_bone(i)
		var cl := b >= 0 and b < base and sk.get_bone_name(b).contains("Cloak")
		is_cloak[i] = 1 if cl else 0
		if not cl:
			continue
		var ti := sk.get_bone_global_rest(b) * os.get_bind_pose(i)
		if not have_t:
			tm = ti
			have_t = true
		else:
			for q in probe:
				if (ti * q).distance_to(tm * q) > tol:
					return []                                  # (not one bind shape: can't place it on the sheet)
	if not have_t:
		return []
	var skin := Skin.new()
	for i in nb:
		var nm := String(os.get_bind_name(i))
		if nm != "":
			skin.add_named_bind(nm, os.get_bind_pose(i))
		else:
			skin.add_bind(os.get_bind_bone(i), os.get_bind_pose(i))
	for k in _n:
		skin.add_named_bind(BONE_NAME % k, binds[k].affine_inverse() * tm)
	var out := ArrayMesh.new()
	out.set_meta("cloak_cloth", true)
	for i in mesh.get_blend_shape_count():
		out.add_blend_shape(mesh.get_blend_shape_name(i))
	out.blend_shape_mode = mesh.blend_shape_mode
	var custom_mask := 0
	for c in 4:
		custom_mask |= Mesh.ARRAY_FORMAT_CUSTOM_MASK << (Mesh.ARRAY_FORMAT_CUSTOM_BASE + c * Mesh.ARRAY_FORMAT_CUSTOM_BITS)
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var vs = arr[Mesh.ARRAY_VERTEX]
		var bs = arr[Mesh.ARRAY_BONES]
		var ws = arr[Mesh.ARRAY_WEIGHTS]
		if vs == null or bs == null or ws == null or (vs as PackedVector3Array).is_empty():
			return []
		var nv := (vs as PackedVector3Array).size()
		var per: int = (bs as PackedInt32Array).size() / nv
		var nbs := PackedInt32Array()
		nbs.resize(nv * 8)
		nbs.fill(0)
		var nws := PackedFloat32Array()
		nws.resize(nv * 8)
		nws.fill(0.0)
		for v in nv:
			var share := 0.0
			var keep: Array = []
			for k in per:
				var wt: float = ws[v * per + k]
				var bi: int = bs[v * per + k]
				if wt <= 0.0 or bi < 0 or bi >= nb:
					continue
				if is_cloak[bi] == 1:
					share += wt
				else:
					keep.append([bi, wt])
			keep.sort_custom(func(a, b): return float(a[1]) > float(b[1]))
			var slot := 0
			var total := 0.0
			for kp in keep:
				if slot >= 4:
					break
				nbs[v * 8 + slot] = int(kp[0])
				nws[v * 8 + slot] = float(kp[1])
				total += float(kp[1])
				slot += 1
			if share > 1e-4:
				var at := _project(tm * (vs[v] as Vector3))
				var cell := int(at.x)
				var su := at.y
				var tv := at.z
				var cw := [(1.0 - su) * (1.0 - tv), su * (1.0 - tv), (1.0 - su) * tv, su * tv]
				var ci := [cell, cell + 1, cell + COLS, cell + COLS + 1]
				for k in 4:
					nbs[v * 8 + slot] = nb + int(ci[k])
					nws[v * 8 + slot] = float(cw[k]) * share
					total += float(cw[k]) * share
					slot += 1
			if total > 1e-6:
				for k in slot:
					nws[v * 8 + k] /= total
			else:
				nws[v * 8] = 1.0                              # (no weight at all: as its first bind)
		arr[Mesh.ARRAY_BONES] = nbs
		arr[Mesh.ARRAY_WEIGHTS] = nws
		var flags := (mesh.surface_get_format(s) & custom_mask) | Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		out.add_surface_from_arrays(mesh.surface_get_primitive_type(s), arr, mesh.surface_get_blend_shape_arrays(s), {}, flags)
		out.surface_set_material(s, mesh.surface_get_material(s))
		out.surface_set_name(s, mesh.surface_get_name(s))
	return [out, skin]


## Where a point (skeleton space) lies on the bind sheet: Vector3(its cell's first particle, across, down) - the
## nearest particle's four cells tried, each by inverse bilinear (a few Gauss-Newton steps), the closest kept.
func _project(q: Vector3) -> Vector3:
	var near := 0
	var nd := INF
	for i in _n:
		var d := _bind[i].distance_squared_to(q)
		if d < nd:
			nd = d
			near = i
	var nr := near / COLS
	var nc := near % COLS
	var best := Vector3(float(clampi(nr, 0, ROWS - 2) * COLS + clampi(nc, 0, COLS - 2)), 0.5, 0.5)
	var bd := INF
	for dr in [-1, 0]:
		for dc in [-1, 0]:
			var r := nr + int(dr)
			var c := nc + int(dc)
			if r < 0 or c < 0 or r > ROWS - 2 or c > COLS - 2:
				continue
			var i := r * COLS + c
			var a := _bind[i]
			var b := _bind[i + 1]
			var cc := _bind[i + COLS]
			var d := _bind[i + COLS + 1]
			var s := 0.5
			var t := 0.5
			for _it in 6:
				var p := a.lerp(b, s).lerp(cc.lerp(d, s), t)
				var ps := (b - a) * (1.0 - t) + (d - cc) * t
				var pt := (cc - a) * (1.0 - s) + (d - b) * s
				var res := p - q
				var a11 := ps.dot(ps)
				var a12 := ps.dot(pt)
				var a22 := pt.dot(pt)
				var det := a11 * a22 - a12 * a12
				if absf(det) < 1e-12:
					break
				var b1 := ps.dot(res)
				var b2 := pt.dot(res)
				s = clampf(s - (a22 * b1 - a12 * b2) / det, -0.5, 1.5)
				t = clampf(t - (a11 * b2 - a12 * b1) / det, -0.5, 1.5)
			s = clampf(s, 0.0, 1.0)
			t = clampf(t, 0.0, 1.0)
			var dist := a.lerp(b, s).lerp(cc.lerp(d, s), t).distance_squared_to(q)
			if dist < bd:
				bd = dist
				best = Vector3(float(i), s, t)
	return best


# ---------------------------------------------------------------- tests

## Tests: how deep anything is in what it may not be in, now (the colliders' own size, not the cloth's thickness).
func _measure() -> void:
	pen_body = 0.0
	pen_gear = 0.0
	pen_front = 0.0
	for i in range(COLS, _n):
		var p := _x[i]
		for k in _ca.size():
			var ab := _cb[k] - _ca[k]
			var l2 := ab.length_squared()
			var t := clampf((p - _ca[k]).dot(ab) / l2, 0.0, 1.0) if l2 > 1e-10 else 0.0
			pen_body = maxf(pen_body, (_cr[k] - CLOTH_R) - p.distance_to(_ca[k] + ab * t))
		for k in _bo.size():
			var lp := p - _bo[k]
			var hh := _bh[k]
			var lz := lp.dot(_bz[k])
			if absf(lp.dot(_bx[k])) < hh.x and absf(lp.dot(_by[k])) < hh.y and lz > -hh.z and lz < hh.z + GEAR_BEHIND:
				pen_gear = maxf(pen_gear, lz + hh.z)
		var s := _pa[i]
		pen_front = maxf(pen_front, (_pd[i] * _scale - FRONT_SLACK) - (p - _ao[s]).dot(_back_w))
	# (round 4) the legs through the cloth between the points: links down the lower sheet, sampled along
	pen_legs = 0.0
	clip_n = 0
	for k in _ca.size():
		var kd := _ck5[k]
		if kd != 2 and kd != 5 and kd != 6:
			continue
		var ab := _cb[k] - _ca[k]
		var l2 := ab.length_squared()
		var rin := _cr[k] - CLOTH_R
		for i in range(int(ROWS / 3.0) * COLS, _n - COLS):
			var deep := 0.0
			for f in [0.25, 0.5, 0.75]:
				var p := _x[i].lerp(_x[i + COLS], f)
				var t := clampf((p - _ca[k]).dot(ab) / l2, 0.0, 1.0) if l2 > 1e-10 else 0.0
				deep = maxf(deep, rin - p.distance_to(_ca[k] + ab * t))
			pen_legs = maxf(pen_legs, deep)
			if deep > 0.01:
				clip_n += 1


## Tests: the sheet now (world).
func positions() -> PackedVector3Array:
	return _x


## Tests: the gear pieces the lid holds this frame.
func lid_count() -> int:
	return _bo.size()
