// A mark of command on the ground (court_fx.gd): two rings, a sunburst of points between them, four swords with their points
// together. It strikes, holds, and burns out. t: 0 .. 1 over its life.
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.8, 0.36, 1.0);
uniform float t = 0.0;

float line(float d, float w) { return exp(-pow(d / w, 2.0)) + 0.14 * exp(-pow(d / (w * 4.0), 2.0)); }
// a sword along +y, its pommel at the origin and its point at 1
float sword(vec2 p) {
	float x = abs(p.x);
	float blade = smoothstep(0.012, 0.0, x - 0.062 * min(1.0, (1.0 - p.y) * 5.0)) * step(0.27, p.y) * step(p.y, 1.0);
	float fuller = smoothstep(0.018, 0.0, x - 0.008) * step(0.27, p.y) * step(p.y, 0.8);
	float guard = smoothstep(0.012, 0.0, max(x - 0.19 + 0.0, abs(p.y - 0.25 - x * x * 0.8) - 0.026));
	float grip = smoothstep(0.012, 0.0, max(x - 0.024, abs(p.y - 0.15) - 0.09));
	float pommel = smoothstep(0.015, 0.0, length(p - vec2(0.0, 0.045)) - 0.048);
	return clamp(max(max(blade - fuller * 0.55, guard), max(grip, pommel)), 0.0, 1.0);
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float open = 1.0 - pow(1.0 - clamp(t / 0.2, 0.0, 1.0), 3.0);
	uv /= mix(0.35, 1.0, open);
	float r = length(uv);
	float a = atan(uv.x, uv.y);
	float g = line(r - 0.9, 0.012) + 0.7 * line(r - 0.68, 0.008);
	float pts = abs(fract(a / TAU * 24.0) - 0.5) * 2.0;
	g += step(0.7, r) * step(r, 0.88) * smoothstep(0.1, 0.0, (r - 0.7) / 0.17 - (1.0 - pts)) * 0.32;
	float turn = a + t * 0.25;
	float k = floor(turn / (TAU / 4.0) + 0.5) * TAU / 4.0;
	float b = turn - k;
	vec2 p = vec2(sin(b), cos(b)) * r;                  // (this quarter's own upright)
	g += sword(vec2(p.x, 0.63 - p.y) / 0.5) * 0.75;
	float fade = smoothstep(0.0, 0.06, t) * (1.0 - smoothstep(0.45, 1.0, t));
	float hit = 1.0 + 1.8 * exp(-pow((t - 0.12) * 12.0, 2.0));
	ALBEDO = tint.rgb * g * fade * hit * 1.3 * smoothstep(1.0, 0.96, r);
}
