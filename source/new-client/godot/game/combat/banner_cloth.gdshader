// A Banneret's banner (court_fx.gd): crimson and ivory quartered, a gold border, a sword upright between two stars, and a
// swallow's tail. The wind is in it. device: 1 the archers' (a bow's arc behind the sword), 2 the chaplain's, 3 the shields'.
shader_type spatial;
render_mode cull_disabled, diffuse_burley;
uniform int device = 0;
uniform float seed = 0.0;
varying float fold;

void vertex() {
	float down = UV.y;
	float w = sin(TIME * 4.2 + seed + down * 5.0 + UV.x * 2.4) * 0.5 + sin(TIME * 6.7 + seed * 2.0 + down * 9.0 - UV.x * 3.0) * 0.25;
	VERTEX.z += w * 0.17 * down + 0.12 * down * down;
	VERTEX.x += sin(TIME * 3.1 + seed + down * 4.0) * 0.04 * down;
	fold = w;
}

float box(vec2 p, vec2 c, vec2 h) { vec2 d = abs(p - c) - h; return max(d.x, d.y); }

void fragment() {
	float near = smoothstep(1.6, 3.6, length(VERTEX));              // (against the lens it thins away)
	if (fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715)))) > near) discard;
	vec2 p = vec2(UV.x * 2.0 - 1.0, UV.y);                        // x -1..1, y 0 (top) .. 1
	float tail = 0.80 + 0.20 * abs(p.x);
	if (p.y > tail) discard;
	vec3 crimson = vec3(0.50, 0.025, 0.035), ivory = vec3(0.86, 0.80, 0.66), gold = vec3(0.95, 0.62, 0.16);
	bool q = (p.x < 0.0) != (p.y < 0.42);
	vec3 c = q ? crimson : ivory;
	float g = 0.0;
	float edge = min(min(1.0 - abs(p.x), p.y * 1.55), (tail - p.y) * 1.4);
	g = max(g, step(edge, 0.09) * step(0.03, edge));
	vec2 s = vec2(p.x, p.y);
	// the sword, point up
	float blade = step(abs(s.x), 0.085 * smoothstep(0.1, 0.16, s.y)) * step(0.1, s.y) * step(s.y, 0.56);
	float guard = step(box(s, vec2(0.0, 0.575), vec2(0.32, 0.020)), 0.0);
	float grip = step(box(s, vec2(0.0, 0.63), vec2(0.05, 0.045)), 0.0);
	float pommel = step(length((s - vec2(0.0, 0.695)) * vec2(1.0, 3.1)), 0.10);
	g = max(g, max(max(blade, guard), max(grip, pommel)));
	for (int i = 0; i < 2; i++) {                                  // the stars
		vec2 d = (s - vec2(i == 0 ? -0.55 : 0.56, 0.32)) * vec2(1.0, 3.1);
		float a = atan(d.x, -d.y);
		float rr = 0.24 * mix(0.45, 1.0, pow(abs(fract(a / TAU * 5.0) - 0.5) * 2.0, 1.4));
		if (device != 1) g = max(g, step(length(d), device == 3 ? 0.0 : rr));
	}
	if (device == 3) {                                             // two small shields
		vec2 d = vec2(abs(s.x) - 0.56, s.y - 0.22);
		float hw = 0.19 * (d.y < 0.06 ? 1.0 : sqrt(max(0.0, 1.0 - pow((d.y - 0.06) / 0.13, 2.0))));
		g = max(g, step(abs(d.x), hw) * step(0.0, d.y) * step(d.y, 0.19));
	}
	if (device == 1) {                                             // a bow drawn behind it
		float arc = abs(length((s - vec2(0.0, 0.60)) * vec2(1.0, 2.0)) - 0.66);
		g = max(g, step(arc, 0.05) * step(s.y, 0.5));
	}
	vec3 dark = g > 0.5 ? gold : c;
	if (g > 0.5 && !q) dark = mix(gold, vec3(0.62, 0.34, 0.05), 0.35);
	ALBEDO = dark * (0.82 + 0.3 * fold) * (0.94 + 0.06 * sin(UV.x * 380.0) * sin(UV.y * 580.0));
	ROUGHNESS = g > 0.5 ? 0.45 : 0.85;
	METALLIC = g > 0.5 ? 0.4 : 0.0;
	EMISSION = g > 0.5 ? gold * 0.12 : c * 0.04;
}
