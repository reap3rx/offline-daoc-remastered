extends RefCounted
## The magics a Caliburn lays on the blade (the server's Brands.cs): each its colour, running up the steel, and a small
## light. Two magics: two colours, winding about each other.

## stone, flame, frost, gale, blood, dreams (1 .. 6)
const COLORS := [Color(0, 0, 0), Color(0.86, 0.66, 0.34), Color(1.0, 0.42, 0.1), Color(0.45, 0.8, 1.0), Color(0.8, 1.0, 0.85), Color(1.0, 0.16, 0.24), Color(0.78, 0.5, 1.0)]
const NAMES := ["", "STONE", "FLAME", "FROST", "GALE", "BLOOD", "DREAMS"]
static var _mats := {}


static func light(held: Array, lit: Array) -> void:
	for at in held:
		if not is_instance_valid(at) or not (at is BoneAttachment3D) or not String((at as BoneAttachment3D).bone_name).ends_with("Held"):
			continue
		var old := (at as Node).get_node_or_null("BladeLight")
		if old:
			old.name = "BladeLightOut"
			old.queue_free()
		var a := int(lit[0])
		var b := int(lit[1])
		var mat: ShaderMaterial = _mat(a, b if b > 0 else a) if a > 0 else null
		var box := AABB()
		var any := false
		for mi in (at as Node).find_children("*", "MeshInstance3D", true, false):
			var m := mi as MeshInstance3D
			m.material_overlay = mat
			if m.mesh:
				var bb: AABB = (at as Node3D).global_transform.affine_inverse() * m.global_transform * m.mesh.get_aabb()
				box = box.merge(bb) if any else bb
				any = true
		if a > 0 and any:
			var l := OmniLight3D.new()
			l.name = "BladeLight"
			l.light_color = (COLORS[a] as Color).lerp(COLORS[b], 0.5) if b > 0 else COLORS[a]
			l.light_energy = 0.8
			l.omni_range = 3.0
			l.shadow_enabled = false
			l.position = box.get_center()
			(at as Node).add_child(l)


static func _mat(a: int, b: int) -> ShaderMaterial:
	var key := a * 10 + b
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = load("res://game/combat/blade_light.gdshader")
		m.set_shader_parameter("one", COLORS[a])
		m.set_shader_parameter("two", COLORS[b])
		_mats[key] = m
	return _mats[key]
