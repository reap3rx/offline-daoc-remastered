extends SceneTree
## One-time data fix (owner 2026-11-30, "blocky spell effects"): in the spell / monster effects, the textures drawn
## only with an alpha blend or as cut-outs get the colour next to their visible part spread into their see-through
## part (alpha unchanged). Far away the engine draws smaller, blurred copies; the see-through part was black, so the
## blurred edges turned into dark squares (the vine wrap root). Textures any additive / screen / multiply / invdest
## layer uses, or used as a dark / detail / glow map, are left alone (their black colour counts there).
## Run: Godot --headless --path new-client/godot --script res://tests/fx_bleed.gd -- [--dry] [--backup=<dir>]

const SAFE := ["mask", "blend", "mix", "", "opaque"]
var dry := false
var backup := ""
var log_lines := []


func _uses(j: Dictionary) -> Dictionary:
	var u := {}                                    # texture -> Array of modes
	var ex: Dictionary = j.get("extras", {}) if j.get("extras") is Dictionary else {}
	for s in ex.get("nif_materials", []):
		if not s is Dictionary:
			continue
		var alpha := str(s.get("alpha", "opaque"))
		if bool(s.get("src_invdest", false)) or str(s.get("dest_keep", "")) != "":
			alpha = "invdest"
		var slots: Dictionary = s.get("slots", {}) if s.get("slots") is Dictionary else {}
		for slot in slots:
			var t := str((slots[slot] as Dictionary).get("tex", ""))
			if t == "":
				continue
			if not u.has(t):
				u[t] = []
			u[t].append(alpha if slot == "base" else "slot:" + str(slot))
	for p in ex.get("nif_particles", []):
		if not p is Dictionary:
			continue
		var t := str(p.get("texture", ""))
		if t == "":
			continue
		if not u.has(t):
			u[t] = []
		u[t].append(str(p.get("blend", "")))
	return u


func _bleed(path: String) -> String:
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	if img == null:
		return "unreadable"
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var d := img.get_data()
	var n := w * h
	var filled := PackedByteArray()
	filled.resize(n)
	var queue := PackedInt32Array()
	var clear := 0
	for i in n:
		if d[i * 4 + 3] >= 8:
			filled[i] = 1
			queue.append(i)
		else:
			clear += 1
	if clear == 0 or queue.is_empty():
		return "nothing to fill"
	var head := 0
	while head < queue.size():
		var i := queue[head]
		head += 1
		var x := i % w
		var y := i / w
		for o in [[-1, 0], [1, 0], [0, -1], [0, 1]]:
			var nx: int = x + o[0]
			var ny: int = y + o[1]
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				continue
			var k := ny * w + nx
			if filled[k]:
				continue
			filled[k] = 1
			d[k * 4] = d[i * 4]
			d[k * 4 + 1] = d[i * 4 + 1]
			d[k * 4 + 2] = d[i * 4 + 2]
			queue.append(k)
	if dry:
		return "would fill %d px" % clear
	if backup != "":
		var rel := path.trim_prefix("res://")
		var dst := backup.path_join(rel)
		DirAccess.make_dir_recursive_absolute(dst.get_base_dir())
		if not FileAccess.file_exists(dst):
			DirAccess.copy_absolute(ProjectSettings.globalize_path(path), dst)
	var out := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, d)
	if out.save_png(ProjectSettings.globalize_path(path)) != OK:
		return "SAVE FAILED"
	return "filled %d px" % clear


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--dry":
			dry = true
		elif a.begins_with("--backup="):
			backup = a.trim_prefix("--backup=")
	var root := "res://content/monsters/effects"
	var dirs := DirAccess.open(root)
	var done := 0
	for name in dirs.get_directories():
		var g := root.path_join(name).path_join("model.gltf")
		if not FileAccess.file_exists(g):
			continue
		var j = JSON.parse_string(FileAccess.get_file_as_string(g))
		if not j is Dictionary:
			continue
		var u := _uses(j)
		for t in u:
			var modes: Array = u[t]
			var ok := true
			for m in modes:
				if not str(m) in SAFE:
					ok = false
			if not ok or not ("mask" in modes or "blend" in modes or "mix" in modes or "" in modes):
				continue
			for set_name in ["original", "x4plus"]:
				var p := root.path_join(name).path_join("textures").path_join(set_name).path_join(str(t) + ".png")
				if FileAccess.file_exists(p):
					log_lines.append("%s/%s/%s: %s %s" % [name, set_name, t, _bleed(p), str(modes)])
					done += 1
	var fo := FileAccess.open("user://fx_bleed.txt", FileAccess.WRITE)
	fo.store_string("\n".join(log_lines))
	fo.close()
	print("textures ", done, " dry=", dry)
	quit()
