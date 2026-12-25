// A column of light that falls out of the sky onto a point and is gone; or (streak) a cut of light, running from one end to
// the other (class_fx.gd). t: 0 .. 1 over its life.
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(1.0);
uniform float t = 0.0;
uniform float streak = 0.0;

void vertex() {
	if (streak < 0.5) {                      // it stands upright and turns to you
		vec3 to = INV_VIEW_MATRIX[3].xyz - MODEL_MATRIX[3].xyz;
		vec3 z = normalize(vec3(to.x, 0.0, to.z));
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(z.z, 0.0, -z.x, 0.0), vec4(0.0, 1.0, 0.0, 0.0), vec4(z, 0.0), MODEL_MATRIX[3]);
	}
}

void fragment() {
	float x = abs(UV.x * 2.0 - 1.0);
	float a;
	if (streak < 0.5) {
		float fall = smoothstep(0.0, 0.3, t);                                   // (its foot comes down)
		float body = smoothstep(fall + 0.02, fall - 0.35, UV.y);
		float thin = mix(1.0, 0.25, smoothstep(0.3, 1.0, t));
		float core = exp(-pow(x / (0.16 * thin), 2.0)) * 1.6 + exp(-pow(x / (0.5 * thin), 2.0)) * 0.45;
		float runs = 0.75 + 0.25 * sin(UV.y * 40.0 - TIME * 60.0);
		a = body * core * runs * smoothstep(0.0, 0.45, UV.y) * (1.0 - smoothstep(0.45, 1.0, t)) * smoothstep(1.0, 0.75, x);
	} else {
		float head = t * 1.7;
		float along = smoothstep(head, head - 0.15, UV.y) * smoothstep(head - 1.1, head - 0.5, UV.y);
		a = along * (exp(-pow(x / 0.3, 2.0)) * 1.8 + 0.5 * (1.0 - x)) * (1.0 - t * 0.6);
	}
	ALBEDO = mix(tint.rgb, vec3(1.0), clamp(a - 1.0, 0.0, 0.6)) * a * 2.6;
}
