// The light an arrow of the court's draws after it (court_fx.gd).
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(1.0);
void fragment() {
	float x = abs(UV.x * 2.0 - 1.0);
	float along = max(UV.y, 1.0 - UV.y);
	ALBEDO = tint.rgb * exp(-x * x * 7.0) * smoothstep(0.0, 0.5, UV.y) * smoothstep(1.0, 0.9, UV.y) * 0.75 * along;
}
