// A branded blade: magic running along the steel, brightest at its edges (blade_light.gd).
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_back, shadows_disabled;

uniform vec3 one : source_color = vec3(1.0, 0.4, 0.1);
uniform vec3 two : source_color = vec3(1.0, 0.4, 0.1);
varying vec3 wp;

float h(vec3 p) { p = fract(p * 0.3183 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float n3(vec3 x) {
	vec3 i = floor(x); vec3 f = fract(x); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h(i), h(i + vec3(1,0,0)), f.x), mix(h(i + vec3(0,1,0)), h(i + vec3(1,1,0)), f.x), f.y),
			mix(mix(h(i + vec3(0,0,1)), h(i + vec3(1,0,1)), f.x), mix(h(i + vec3(0,1,1)), h(i + vec3(1,1,1)), f.x), f.y), f.z);
}

void vertex() {
	VERTEX += NORMAL * 0.004;
	wp = VERTEX;
}

void fragment() {
	float edge = pow(1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 1.6);
	float run = n3(wp * 9.0 - vec3(0.0, 0.0, 1.0) * TIME * 2.4 + vec3(0.0, TIME * 1.1, 0.0));
	float wind = smoothstep(0.35, 0.65, n3(wp * 4.0 + vec3(TIME * 0.7)));
	vec3 col = mix(one, two, wind);
	ALBEDO = col * (0.25 + 1.1 * run * run + 1.3 * edge);
	ALPHA = clamp(0.35 + 0.5 * run + 0.5 * edge, 0.0, 1.0);
}
