// A ribbon wound about a blade (blade_light.gd: a gale's wind, a dream's thread): it turns about the blade, and streaks of light
// run along it.
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(1.0);
uniform float speed = 6.0;
uniform vec3 axis = vec3(0.0, 1.0, 0.0);

void vertex() {
	float a = TIME * speed;
	float c = cos(a); float s = sin(a);
	VERTEX = VERTEX * c + cross(axis, VERTEX) * s + axis * dot(axis, VERTEX) * (1.0 - c);
}

void fragment() {
	float x = fract(UV.y);
	float ends = smoothstep(0.0, 0.15, x) * smoothstep(1.0, 0.8, x);
	float run = 0.35 + 0.65 * pow(0.5 + 0.5 * sin(x * 14.0 - TIME * speed * 1.7 + floor(UV.y) * 2.0), 2.0);
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	ALBEDO = tint.rgb * ends * run * across * 1.9;
}
