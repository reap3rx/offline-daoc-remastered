// A wave running out over the ground from one blow (hammer_fx.gd): a bright crest, dust of light behind it, broken as it goes.
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.8, 0.45, 1.0);
uniform float t = 0.0;
float h(float x) { return fract(sin(x * 91.7) * 43758.5); }
void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv), a = atan(uv.x, uv.y) / TAU + 0.5;
	float go = 1.0 - pow(1.0 - t, 2.2);
	float c = a * 40.0, k = floor(c);
	float rough = mix(h(k), h(mod(k + 1.0, 40.0)), smoothstep(0.0, 1.0, fract(c))) - 0.5;
	float edge = go * 0.95 + rough * 0.05 * go;
	float crest = exp(-pow((r - edge) / 0.022, 2.0)) * 1.5 + exp(-pow((r - edge) / 0.07, 2.0)) * 0.5;
	float wake = smoothstep(edge - 0.42, edge, r) * step(r, edge) * (0.18 + 0.35 * h(k + 3.0));
	ALBEDO = tint.rgb * (crest + wake) * (1.0 - smoothstep(0.35, 1.0, t)) * 1.8 * smoothstep(1.0, 0.94, r) * step(0.001, t);
}
