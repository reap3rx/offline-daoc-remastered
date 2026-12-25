// A Veilblade's echo: your own figure, whole, with mist drawn over it - thin and drifting upward, gathering toward the
// silhouette and thickest at the feet - so you can tell it from yourself and it still reads as you.
shader_type spatial;
render_mode blend_mix, unshaded, depth_draw_never, cull_back, shadows_disabled;

uniform vec3 mist : source_color = vec3(0.74, 0.9, 0.86);
uniform float body = 0.07;
uniform float rim = 0.55;
varying vec3 wp;
varying float up;

float h(vec3 p) { p = fract(p * 0.3183 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float n3(vec3 x) {
	vec3 i = floor(x); vec3 f = fract(x); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h(i), h(i + vec3(1,0,0)), f.x), mix(h(i + vec3(0,1,0)), h(i + vec3(1,1,0)), f.x), f.y),
			mix(mix(h(i + vec3(0,0,1)), h(i + vec3(1,0,1)), f.x), mix(h(i + vec3(0,1,1)), h(i + vec3(1,1,1)), f.x), f.y), f.z);
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = VERTEX.y;
}

void fragment() {
	float edge = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.6);
	vec3 q = wp * 3.2 - vec3(0.0, TIME * 0.9, 0.0);
	float m = n3(q) * 0.65 + n3(q * 2.3 + 7.1) * 0.35;
	ALBEDO = mist;
	ALPHA = clamp(body * (0.4 + 1.2 * m) + edge * rim * (0.35 + 0.9 * m), 0.0, 0.85);
}
