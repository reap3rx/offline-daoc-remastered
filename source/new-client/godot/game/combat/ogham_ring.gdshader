// A vow cut in light on the ground (class_fx.gd): a ring drawn round once, ogham strokes notched across it as it goes, and it
// burns out. t: 0 .. 1 over its life.
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.8, 0.36, 1.0);
uniform float t = 0.0;
uniform int strokes = 5;

float line(float d, float w) { return exp(-pow(d / w, 2.0)) + 0.16 * exp(-pow(d / (w * 3.5), 2.0)); }

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float a = fract(atan(uv.x, -uv.y) / TAU + 1.0);                            // 0 at the front, round to 1
	float drawn = smoothstep(0.0, 0.3, t) * 1.05;
	float lit = smoothstep(drawn, drawn - 0.02, a);
	float glow = lit * line(r - 0.74, 0.006) + lit * 0.45 * line(r - 0.92, 0.0035);
	// sixteen places round the ring: groups of one to five strokes, as ogham letters are, some leaning, some one side only
	float cell = a * 16.0;
	float id = floor(cell);
	float n = 1.0 + mod(id * 7.0 + 3.0, 5.0);
	float side = mod(id, 3.0);                                                 // 0 across, 1 outward, 2 inward
	float f = fract(cell);
	float in_r = side == 1.0 ? step(0.74, r) * step(r, 0.86) : (side == 2.0 ? step(0.62, r) * step(r, 0.74) : step(0.64, r) * step(r, 0.84));
	float lean = (r - 0.74) * (side == 0.0 ? 1.6 : 0.0);
	for (int i = 0; i < 5; i++) {
		if (float(i) < n) {
			float at = 0.5 + (float(i) - (n - 1.0) * 0.5) * 0.155 + lean;
			glow += lit * in_r * line((f - at) * 0.29, 0.0042);
		}
	}
	float head = exp(-pow((a - drawn) * 18.0, 2.0)) * exp(-pow((r - 0.76) * 9.0, 2.0)) * (1.0 - smoothstep(0.25, 0.4, t));
	float fade = 1.0 - smoothstep(0.55, 1.0, t);
	float pulse = 1.0 + 1.4 * exp(-pow((t - 0.34) * 14.0, 2.0));
	ALBEDO = tint.rgb * (glow * fade * pulse * 1.5 + head * 1.1) * smoothstep(1.0, 0.95, r);
}
