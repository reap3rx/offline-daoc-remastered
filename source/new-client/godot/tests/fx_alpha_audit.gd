extends SceneTree
## Audit (not a game file): effect textures drawn with an alpha blend whose picture has no see-through parts
## (a black / dark background meant for an additive blend), or whose upscaled copy lost the original's alpha.

var out := []


func _walk(v, found: Array) -> void:
	if v is Dictionary:
		if v.has("texture") and v.has("blend"):
			found.append({"kind": "particles", "tex": str(v["texture"]), "blend": str(v["blend"])})
		if v.has("alpha") and v.has("slots") and v["slots"] is Dictionary and (v["slots"] as Dictionary).has("base"):
			found.append({"kind": "mesh", "tex": str((v["slots"]["base"] as Dictionary).get("tex", "")), "blend": str(v["alpha"])})
		for k in v:
			_walk(v[k], found)
	elif v is Array:
		for x in v:
			_walk(x, found)


func _stats(path: String) -> Vector3:
	if not FileAccess.file_exists(path):
		return Vector3(-1, -1, -1)
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	if img == null:
		return Vector3(-1, -1, -1)
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var step := maxi(1, int(maxi(w, h) / 64))
	var n := 0
	var clear := 0
	var dark_edge := 0
	var edge_n := 0
	var edge_a := 0.0
	for y in range(0, h, step):
		for x in range(0, w, step):
			var c := img.get_pixel(x, y)
			n += 1
			if c.a < 0.5:
				clear += 1
			if x < step or y < step or x >= w - step or y >= h - step:
				edge_n += 1
				edge_a += c.a
				if c.a > 0.5 and c.get_luminance() < 0.15:
					dark_edge += 1
	return Vector3(float(clear) / n, float(dark_edge) / maxf(edge_n, 1), edge_a / maxf(edge_n, 1))


var seen := {}


func _scan(root: String, name: String) -> void:
	var g := root.path_join(name).path_join("model.gltf")
	if not FileAccess.file_exists(g):
		return
	var j = JSON.parse_string(FileAccess.get_file_as_string(g))
	var found := []
	_walk(j, found)
	for f in found:
		var blend: String = f["blend"]
		var tex: String = f["tex"]
		if tex == "" or blend in ["add", "screen", "multiply", "invdest_add", "invdest", "destcolor"]:
			continue
		if f["kind"] == "mesh" and not root.ends_with("effects"):
			continue
		var key: String = name + "/" + tex + "/" + blend
		if seen.has(key):
			continue
		seen[key] = true
		var o := _stats(root.path_join(name).path_join("textures/original").path_join(tex + ".png"))
		var x := _stats(root.path_join(name).path_join("textures/x4plus").path_join(tex + ".png"))
		var flag := "ok"
		if o.x > 0.1 and x.x >= 0.0 and x.x < 0.02:
			flag = "UPSCALE_LOST_ALPHA"
		elif o.x >= 0.0 and o.x < 0.02 and o.y > 0.5:
			flag = "DARK_OPAQUE_BG"
		elif o.x >= 0.0 and o.z > 0.05 and o.z < 0.6:
			flag = "SEMI_EDGE"
		elif o.x < 0.0:
			flag = "MISSING"
		out.append("%s\t%s\t%s\t%s\torig_clear=%.2f darkedge=%.2f edge_a=%.2f x4_clear=%.2f x4_edge_a=%.2f\t%s" % [flag, root.get_file() + "/" + name, f["kind"], blend, o.x, o.y, o.z, x.x, x.z, tex])


func _init() -> void:
	for root in ["res://content/monsters/effects", "res://content/monsters", "res://content/world"]:
		var d := DirAccess.open(root)
		if d == null:
			continue
		for name in d.get_directories():
			_scan(root, name)
	out.sort()
	var fo := FileAccess.open("user://fx_alpha_audit.txt", FileAccess.WRITE)
	fo.store_string("\n".join(out))
	fo.close()
	print("rows ", out.size())
	quit()
