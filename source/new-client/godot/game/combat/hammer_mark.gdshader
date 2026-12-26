// Where your hammer lies (hammer_fx.gd): a small hammer's sign over it, seen through whoever stands in the way.
shader_type spatial;
render_mode blend_mix, unshaded, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(1.0);
void vertex() {
	float d = max(1.0, length((MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz) / 9.0);       // (never too small to find)
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * d, INV_VIEW_MATRIX[1] * d, INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}
float box(vec2 p, vec2 c, vec2 h) { vec2 q = abs(p - c) - h; return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0); }
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	p.y += sin(TIME * 3.0) * 0.05;
	float d = min(box(p, vec2(0.0, -0.34), vec2(0.46, 0.2)), box(p, vec2(0.0, 0.22), vec2(0.075, 0.44)));
	float a = smoothstep(0.04, 0.0, d), rim = smoothstep(0.16, 0.05, d);
	ALBEDO = mix(vec3(0.03, 0.02, 0.02), tint.rgb * 1.25, a);
	ALPHA = max(a * 0.95, rim * 0.6);
}
