// The light before a wall of shields (court_fx.gd): kite shields of it side by side, edged in gold, hardly there
// until it is struck by its own passing gleam. t: seconds gone of `life`.
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(0.72, 0.85, 1.0, 1.0);
uniform vec4 edge : source_color = vec4(1.0, 0.8, 0.36, 1.0);
uniform float t = 0.0;
uniform float life = 7.0;

float kite(vec2 p) {                                       // <0 within: flat topped, drawn to a point below
	float half_w = p.y < 0.35 ? 0.46 : 0.46 * sqrt(max(0.0, 1.0 - pow((p.y - 0.35) / 0.62, 2.0)));
	return max(abs(p.x) - half_w, max(0.03 - p.y, p.y - 0.97));
}

void fragment() {
	vec2 g = vec2(UV.x * 6.0, clamp(UV.y * 1.04, 0.0, 0.999));
	vec2 c = vec2(fract(g.x) - 0.5, fract(g.y));
	float d = kite(c);
	float rim = exp(-pow(d / 0.03, 2.0)) + 0.25 * exp(-pow(d / 0.09, 2.0));
	float cell = floor(g.x);
	float up = smoothstep(cell * 0.03, cell * 0.03 + 0.16, t);                 // (one after another, as they lock)
	float slam = exp(-max(0.0, t - cell * 0.03) * 5.0);
	float gleam = exp(-pow((UV.x + UV.y * 0.25 - fract(t * 0.42) * 1.7 + 0.2) * 7.0, 2.0));
	float fill = step(d, 0.0) * (0.05 + 0.05 * (1.0 - c.y) + 0.22 * gleam + 0.55 * slam);
	float cross_ = step(d, -0.03) * max(exp(-pow(c.x / 0.03, 2.0)), exp(-pow((c.y - 0.34) / 0.018, 2.0)) * smoothstep(0.32, 0.24, abs(c.x))) * (0.10 + 0.3 * gleam + slam * 0.6);
	float ends = smoothstep(0.0, 0.10, UV.x) * smoothstep(1.0, 0.90, UV.x);
	float fade = up * (1.0 - smoothstep(life - 0.6, life, t)) * ends;
	ALBEDO = (tint.rgb * fill + edge.rgb * (rim * (0.30 + 0.5 * gleam + slam) + cross_)) * fade;
}
