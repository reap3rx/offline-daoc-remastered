extends RefCounted
## UI styles (claude 2026-12-06; owner: "The Style dropdown can now be like Classic Stone, Parchment ... and then we can
## make other styles, like 'simple' which could be a semi transparent, modern looking one" ... "the 'Style' button could
## just be at the top, and it would change everything to parchment, DAoC Stone, etc... and then underneath you could
## choose a dropdown under, for example, Group, and change that to the stone style, and a certain transparency, while
## leaving the quest tracker parchment"). (No class_name: preloaded where used.)
## Every window and panel with a UI SETTINGS row (UiOpacity.WINDOWS: its "ui_id") is drawn in one of:
##   parchment - the storybook sheet, its writing re-inked dark (parchment_skin.gd)
##   stone     - carved grey stone in the old DAoC way, bevelled, with a gold rule - new art, not the 1.65 bitmaps; its
##               writing keeps the game's own light colours
##   simple    - a dark, see-through glass pane with a thin light edge; light writing
## Kept in settings.cfg [ui_style] all = <style>, and <id> = <style> for one that differs ("" or missing: as all).
## A piece already drawn keeps its look until the interface is built again (the next time you log in): its writing was
## re-inked for its sheet when it was made.

const SECTION := "ui_style"
const STYLES := ["parchment", "stone", "simple"]
const NAMES := ["Parchment", "Classic Stone", "Simple"]

static var _cache := {}
static var _loaded := false
static var _shaders := {}


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg: ConfigFile = UiArt.load_settings()
	if cfg.has_section(SECTION):
		for k in cfg.get_section_keys(SECTION):
			_cache[k] = String(cfg.get_value(SECTION, k, ""))
	for arg in OS.get_cmdline_user_args():                 # (a test run: --ui-style=stone, not kept)
		if String(arg).begins_with("--ui-style="):
			_cache.clear()
			_cache["all"] = String(arg).substr(11)


## The style everything follows.
static func global() -> String:
	_load()
	var s := String(_cache.get("all", "parchment"))
	return s if s in STYLES else "parchment"


## A piece's own choice ("": it follows the global one).
static func own(id: String) -> String:
	_load()
	var s := String(_cache.get(id, ""))
	return s if s in STYLES else ""


## What a piece is drawn in.
static func style_of(id: String) -> String:
	var s := own(id)
	return s if s != "" else global()


static func set_global(style: String) -> void:
	_put("all", style)


static func set_own(id: String, style: String) -> void:
	_put(id, style)


static func _put(k: String, v: String) -> void:
	_load()
	_cache[k] = v
	var cfg: ConfigFile = UiArt.load_settings()
	if v == "":
		if cfg.has_section_key(SECTION, k):
			cfg.erase_section_key(SECTION, k)
	else:
		cfg.set_value(SECTION, k, v)
	UiArt.save_settings(cfg)


## The sheet a piece stands on, for a style other than parchment (ParchmentSkin.paper draws that one): a ColorRect
## named "Paper" (so fitting, transparency and the windows' own checks treat it alike) with the style's shader.
static func sheet(style: String, size: Vector2) -> ColorRect:
	if not _shaders.has(style):
		var sh := Shader.new()
		sh.code = STONE_SHADER if style == "stone" else GLASS_SHADER
		_shaders[style] = sh
	var r := ColorRect.new()
	r.name = "Paper"
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = _shaders[style]
	m.set_shader_parameter("edge", 8.0)
	m.set_shader_parameter("seed", randf() * 50.0)
	r.material = m
	r.set_meta("ui_style", style)
	r.position = Vector2(-3, -3)
	r.size = size + Vector2(6, 6)
	m.set_shader_parameter("px_size", r.size)
	return r


## Carved stone: a granite face with fine grain and a few darker veins, a bevel catching the light top-left and falling
## into shadow bottom-right, a groove a little inside the edge with a thin gold inlay, and a rivet at each corner.
const STONE_SHADER := """shader_type canvas_item;
uniform vec2 px_size = vec2(300.0, 200.0);
uniform float edge = 8.0;
uniform float seed = 0.0;
uniform float fade = 1.0;
uniform vec3 stone : source_color = vec3(0.22, 0.22, 0.23);
uniform vec3 gold : source_color = vec3(0.78, 0.62, 0.30);

float h21(vec2 p) {
	uvec2 q = uvec2(ivec2(floor(p)) + ivec2(8192));
	uint h = (q.x * 1597334677u) ^ (q.y * 3812015801u);
	h = (h ^ (h >> 15u)) * 2246822519u;
	h ^= h >> 13u;
	return float(h) * (1.0 / 4294967295.0);
}
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { float v = 0.0; float a = 0.5; for (int k = 0; k < 5; k++) { v += a * vn(p); p *= 2.07; a *= 0.5; } return v; }

void fragment() {
	vec2 p = UV * px_size;
	vec2 half_size = px_size * 0.5;
	vec2 q = abs(p - half_size) - (half_size - 3.0);
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 3.0;      // < 0 inside a corner-rounded slab
	if (d > 0.0) { COLOR = vec4(0.0); }
	else {
		// the face: grain, mottling, veins
		float g = fbm(p * 0.09 + seed) * 0.55 + fbm(p * 0.6 + seed * 3.0) * 0.25 + h21(floor(p)) * 0.2;
		float vein = smoothstep(0.035, 0.0, abs(fbm(p * 0.018 + seed * 1.7) - 0.5)) * 0.35;
		vec3 c = stone * (0.78 + 0.42 * g) - vein * 0.12;
		// the bevel: light from the top left
		float in_edge = -d;
		float bevel = smoothstep(7.0, 0.0, in_edge);
		vec2 n = normalize((p - half_size) / max(half_size, vec2(1.0)) + 1e-4);
		float lit = dot(n, normalize(vec2(-1.0, -1.0)));
		c += bevel * lit * 0.22;
		c *= 1.0 - smoothstep(1.2, 0.0, in_edge) * 0.45;                // a dark lip at the very edge
		// the groove and its gold inlay
		float groove = abs(in_edge - 9.0);
		c *= 1.0 - smoothstep(2.2, 0.6, groove) * 0.45;
		float inlay = smoothstep(0.9, 0.2, abs(in_edge - 9.6));
		c = mix(c, gold * (0.85 + 0.3 * vn(p * 0.4)), inlay * 0.85);
		// rivets in the corners
		vec2 rc = min(p, px_size - p);
		float rv = length(rc - vec2(5.0));
		float rivet = smoothstep(2.6, 1.6, rv);
		vec3 rcol = gold * (0.75 + 0.6 * clamp(dot(normalize(rc - vec2(5.0) + 1e-4), vec2(0.7, 0.7)) * -1.0 + 0.4, 0.0, 1.0));
		c = mix(c, rcol, rivet);
		COLOR = vec4(c, smoothstep(0.0, -1.2, d) * fade);
	}
}
"""

## Simple: dark smoked glass, a soft light along the top, a thin pale edge.
const GLASS_SHADER := """shader_type canvas_item;
uniform vec2 px_size = vec2(300.0, 200.0);
uniform float edge = 8.0;
uniform float seed = 0.0;
uniform float fade = 1.0;

void fragment() {
	vec2 p = UV * px_size;
	vec2 half_size = px_size * 0.5;
	float rad = 6.0;
	vec2 q = abs(p - half_size) - (half_size - 3.0 - rad);
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - rad;
	if (d > 0.0) { COLOR = vec4(0.0); }
	else {
		vec3 c = mix(vec3(0.10, 0.11, 0.14), vec3(0.04, 0.045, 0.06), UV.y);
		float a = 0.78;
		float rim = smoothstep(1.4, 0.0, -d);
		c = mix(c, vec3(0.85, 0.88, 0.95), rim * 0.55);
		a = mix(a, 0.9, rim);
		float top = smoothstep(18.0, 0.0, p.y) * 0.07;
		c += top;
		COLOR = vec4(c, a * smoothstep(0.0, -1.0, d) * fade);
	}
}
"""
