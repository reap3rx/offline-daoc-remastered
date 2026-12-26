// The ground a Warlock sings on (hex_fx.gd): three rings turning against each other, runes cut in the middle one, a ship's
// web of lines within. t: 0 .. 1 over its life.
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(0.62, 0.45, 1.0, 1.0);
uniform float t = 0.0;
uniform float full = 1.0;       // 0 the outer ring alone .. 1 all of it

float line(float d, float w) { return exp(-pow(d / w, 2.0)) + 0.15 * exp(-pow(d / (w * 4.0), 2.0)); }
float seg(vec2 p, vec2 a, vec2 b) { vec2 q = p - a, d = b - a; return length(q - d * clamp(dot(q, d) / dot(d, d), 0.0, 1.0)); }

// sixteen of the elder futhark, a stave and its twigs each: in a box one wide, one high
float rune(vec2 p, int k) {
	float d = seg(p, vec2(-0.18, -0.45), vec2(-0.18, 0.45));
	if (k == 0) d = min(d, min(seg(p, vec2(-0.18, -0.15), vec2(0.22, -0.42)), seg(p, vec2(-0.18, 0.12), vec2(0.22, -0.15))));
	else if (k == 1) d = min(d, min(seg(p, vec2(-0.18, -0.45), vec2(0.2, -0.2)), seg(p, vec2(0.2, -0.2), vec2(0.2, 0.45))));
	else if (k == 2) d = min(d, min(seg(p, vec2(-0.18, -0.2), vec2(0.18, 0.0)), seg(p, vec2(0.18, 0.0), vec2(-0.18, 0.2))));
	else if (k == 3) d = min(d, min(seg(p, vec2(-0.18, -0.45), vec2(0.2, -0.2)), seg(p, vec2(-0.18, -0.15), vec2(0.2, 0.1))));
	else if (k == 4) d = min(min(d, seg(p, vec2(-0.18, -0.45), vec2(0.18, -0.25))), min(seg(p, vec2(0.18, -0.25), vec2(-0.18, 0.0)), seg(p, vec2(-0.18, 0.0), vec2(0.2, 0.45))));
	else if (k == 5) d = min(seg(p, vec2(0.18, -0.35), vec2(-0.18, 0.0)), seg(p, vec2(-0.18, 0.0), vec2(0.18, 0.35)));
	else if (k == 6) d = min(seg(p, vec2(-0.22, -0.4), vec2(0.22, 0.4)), seg(p, vec2(0.22, -0.4), vec2(-0.22, 0.4)));
	else if (k == 7) d = min(min(d, seg(p, vec2(0.2, -0.45), vec2(0.2, 0.45))), seg(p, vec2(-0.18, -0.12), vec2(0.2, 0.12)));
	else if (k == 8) d = min(d, seg(p, vec2(-0.36, 0.14), vec2(0.0, -0.14)));
	else if (k == 9) d = min(min(seg(p, vec2(0.0, -0.45), vec2(0.0, 0.45)), seg(p, vec2(0.0, -0.45), vec2(-0.24, -0.18))), seg(p, vec2(0.0, -0.45), vec2(0.24, -0.18)));
	else if (k == 10) d = min(min(seg(p, vec2(0.0, -0.45), vec2(0.0, 0.45)), seg(p, vec2(0.0, -0.05), vec2(-0.25, -0.42))), seg(p, vec2(0.0, -0.05), vec2(0.25, -0.42)));
	else d = min(min(seg(p, vec2(-0.22, 0.42), vec2(0.0, 0.05)), seg(p, vec2(0.22, 0.42), vec2(0.0, 0.05))), min(seg(p, vec2(0.0, -0.45), vec2(0.24, -0.18)), min(seg(p, vec2(0.0, -0.45), vec2(-0.24, -0.18)), min(seg(p, vec2(-0.24, -0.18), vec2(0.0, 0.05)), seg(p, vec2(0.24, -0.18), vec2(0.0, 0.05))))));
	return d;
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv), a = atan(uv.x, -uv.y) / TAU;
	float drawn = smoothstep(0.0, 0.28, t);
	float g = line(r - 0.93, 0.008) * step(fract(a + 1.0), drawn);
	g += line(r - 0.70, 0.006) * step(fract(1.0 - a), drawn) * full;
	float cell = fract(a + t * 0.10 + 1.0) * 16.0;
	int k = int(mod(floor(cell) * 5.0 + 3.0, 12.0));
	vec2 b = vec2((fract(cell) - 0.5) * r * TAU / 16.0 / 0.2, (0.815 - r) / 0.17);
	float lit = smoothstep(floor(cell) / 16.0 * 0.4, floor(cell) / 16.0 * 0.4 + 0.12, t);
	g += line(rune(b, k), 0.075) * lit * step(abs(b.y), 0.62) * 0.95;
	// nine lines between nine points, as the worlds are nine
	float web = 9.0;
	for (int i = 0; i < 9; i++) {
		float p0 = (float(i) / 9.0 - t * 0.06) * TAU, p1 = (float(i + 4) / 9.0 - t * 0.06) * TAU;
		web = min(web, seg(uv, vec2(sin(p0), cos(p0)) * 0.68, vec2(sin(p1), cos(p1)) * 0.68));
	}
	g += line(web, 0.005) * 0.55 * full * smoothstep(0.12, 0.4, t);
	float fade = smoothstep(0.0, 0.05, t) * (1.0 - smoothstep(0.6, 1.0, t));
	ALBEDO = tint.rgb * g * 1.7 * fade * smoothstep(1.0, 0.96, r);
}
