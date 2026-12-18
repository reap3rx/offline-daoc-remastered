extends Node3D
## SHELTER FROM THE WEATHER (owner 2026-12-18: "make it so that rain and weather does not go through buildings/roofs,
## so you could get some shelter from it"). Two halves:
##   - the falling rain and snow (SkySystem's particles) stop on whatever is over them: a heightfield of everything
##     round you, seen from above, that the drops collide with and vanish on (roofs, awnings, bridges, thick crowns);
##   - a map of the roofs round you (ROOFS_M square), found by casting down through the world's collision a little at a
##     time: for each spot the height of the first thing over the ground (or the ground's own height where it's open).
##     It goes to the shaders (shelter_map / shelter_tex: cloud_shade.gdshaderinc shelter_at - no wet floor, no snow
##     lying under a roof), to the splashes (none under cover), and answers `sheltered`: is there a roof over your head
##     (the rain's sound muffled, no snow gathering on you, and the server told - WeatherEffects: no downpour under cover).
## Made by SkySystem with the remastered look.

const N := 64                        # the roof map's cells a side
const ROOFS_M := 64.0                # its size in metres (1 m cells, 32 m about you)
const RAYS_PER_FRAME := 256          # (a full map in 16 frames)
const RESCAN_M := 6.0                # a new map when you've moved this far from the last one's middle
const RESCAN_S := 5.0                # ... or this long (doors, tents put up)
const COVER_M := 1.6                 # something this far above the ground is a roof, not a step
const MASK := 1 | 2 | 4              # walls, floors, scenery (ZoneLoader LAYER_*)

var sky: Node
var sheltered := false               # a roof over your head now
var _hf: GPUParticlesCollisionHeightField3D
var _img: Image
var _tex: ImageTexture
var _work := PackedFloat32Array()
var _centre := Vector2(INF, INF)     # the map being made
var _shown := Vector2(INF, INF)      # the map the shaders have
var _next := 0                       # the next cell to cast
var _age := 0.0
var _up_left := 0.0
var _told := -1                      # what the server was last told


func setup(s: Node) -> void:
	sky = s


func _ready() -> void:
	top_level = true
	_img = Image.create(N, N, false, Image.FORMAT_RF)
	_work.resize(N * N)
	_hf = GPUParticlesCollisionHeightField3D.new()
	_hf.size = Vector3(48.0, 60.0, 48.0)
	_hf.resolution = GPUParticlesCollisionHeightField3D.RESOLUTION_256
	_hf.update_mode = GPUParticlesCollisionHeightField3D.UPDATE_MODE_WHEN_MOVED
	# (it follows you itself - follow_camera_enabled moves it only across, never up: the land is far above y 0, where
	# a heightfield left at the world's origin height caught nothing; owner 2026-12-18 "still getting some rain under
	# this barn roof")
	_hf.follow_camera_enabled = false
	add_child(_hf)


func _feet() -> Vector3:
	var f: Node3D = sky.get("_follow") if sky else null
	if f and is_instance_valid(f):
		return f.global_position
	var cam := get_viewport().get_camera_3d()
	return cam.global_position if cam else Vector3.ZERO


func _off() -> bool:
	return sky == null or not bool(sky.get("remastered")) or bool(sky.get("dungeon"))


func _process(delta: float) -> void:
	if _off():
		if _shown.x != INF:
			_shown = Vector2(INF, INF)
			RenderingServer.global_shader_parameter_set("shelter_map", Vector4(0, 0, ROOFS_M, 0))
		_set_sheltered(false)
		_hf.visible = false
		return
	_hf.visible = true
	var p := _feet()
	var at := Vector3(snappedf(p.x, 4.0), snappedf(p.y, 4.0), snappedf(p.z, 4.0))   # (in steps: it's drawn again as it moves)
	if not _hf.global_position.is_equal_approx(at):
		_hf.global_position = at
	_age += delta
	if _centre.x == INF or (_next >= N * N and (Vector2(p.x, p.z).distance_to(_centre) > RESCAN_M or _age > RESCAN_S)):
		_centre = Vector2(snappedf(p.x, 1.0), snappedf(p.z, 1.0))
		_next = 0
		_age = 0.0
	if _next < N * N:
		_cast(p.y)
	# a roof over your head: straight up from about your head, a few times a second
	_up_left -= delta
	if _up_left <= 0.0:
		_up_left = 0.25
		_set_sheltered(_roof_over(p + Vector3(0, 1.7, 0)))


func _cast(feet_y: float) -> void:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = MASK
	q.hit_back_faces = false
	var cell := ROOFS_M / N
	var x0 := _centre.x - ROOFS_M * 0.5 + cell * 0.5
	var z0 := _centre.y - ROOFS_M * 0.5 + cell * 0.5
	var stop := mini(_next + RAYS_PER_FRAME, N * N)
	while _next < stop:
		var ix := _next % N
		var iz := _next / N
		var x := x0 + ix * cell
		var z := z0 + iz * cell
		var ground := float(sky._ground_y(x, z))
		if is_nan(ground):
			ground = feet_y
		var h := ground
		q.from = Vector3(x, maxf(ground, feet_y) + 45.0, z)
		q.to = Vector3(x, ground + COVER_M, z)
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			h = (hit.position as Vector3).y
		_work[_next] = h
		_next += 1
	if _next >= N * N:
		for i in N * N:
			_img.set_pixel(i % N, i / N, Color(_work[i], 0, 0))
		if _tex == null:
			_tex = ImageTexture.create_from_image(_img)
			RenderingServer.global_shader_parameter_set("shelter_tex", _tex)
		else:
			_tex.update(_img)
		_shown = _centre
		RenderingServer.global_shader_parameter_set("shelter_map", Vector4(_centre.x, _centre.y, ROOFS_M, 1.0))


func _roof_over(head: Vector3) -> bool:
	# (cast DOWN onto it from high over you: the world's shapes are one-sided, their tops facing up)
	var q := PhysicsRayQueryParameters3D.create(head + Vector3(0, 40.0, 0), head + Vector3(0, 0.3, 0), MASK)
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## Is this spot under cover (the roof map: something over it within the map)? For the splashes.
func covered(x: float, z: float, y: float) -> bool:
	if _shown.x == INF:
		return false
	var ix := int(floor((x - _shown.x) / (ROOFS_M / N) + N * 0.5))
	var iz := int(floor((z - _shown.y) / (ROOFS_M / N) + N * 0.5))
	if ix < 0 or iz < 0 or ix >= N or iz >= N:
		return false
	return _img.get_pixel(ix, iz).r > y + 0.6


## The top of whatever the rain lands on at a spot (a roof, or `ground` where it's open / off the map). For the splashes.
func top_at(x: float, z: float, ground: float) -> float:
	if _shown.x == INF:
		return ground
	var ix := int(floor((x - _shown.x) / (ROOFS_M / N) + N * 0.5))
	var iz := int(floor((z - _shown.y) / (ROOFS_M / N) + N * 0.5))
	if ix < 0 or iz < 0 or ix >= N or iz >= N:
		return ground
	return maxf(ground, _img.get_pixel(ix, iz).r)


func _set_sheltered(on: bool) -> void:
	sheltered = on
	if int(on) == _told:
		return
	var srv := get_node_or_null("/root/Server")
	if srv == null or srv.get("client") == null or not bool(srv.get("logged")):
		return                                           # (not in the world yet: told once you are)
	_told = int(on)
	srv.call("command", "/shelter %d" % _told)           # (WeatherEffects: no downpour under a roof)
