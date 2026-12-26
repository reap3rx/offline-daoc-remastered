// Light folded over itself (echo_mist.gd; a cousin of the Eldritch's black hole in spell_remaster.gd): the picture behind this
// card is wound up, drawn in toward the middle and split in its colours, and eases back to what it was as t goes 0 .. 1.
shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, blend_mix, fog_disabled, shadows_disabled;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform vec4 tint : source_color = vec4(0.8, 0.93, 0.9, 1.0);
uniform float t = 0.0;
uniform float turn = 2.6;                    // how far it is wound (radians at the middle, about)

void vertex() {
	// to face you, and a little nearer than what it stands on
	mat4 b = mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	b[3].xyz += normalize(INV_VIEW_MATRIX[3].xyz - MODEL_MATRIX[3].xyz) * 0.7;
	MODELVIEW_MATRIX = VIEW_MATRIX * b;
}

vec2 wound(vec2 uv, float r, float k, float more) {
	float inside = pow(max(1.0 - r, 0.0), 1.5);
	float a = turn * inside * k * more;
	float s = sin(a); float c = cos(a);
	vec2 p = mat2(vec2(c, s), vec2(-s, c)) * uv;
	return p * (1.0 + 0.9 * inside * k * more);      // (seen from further out: drawn in)
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float open = smoothstep(0.0, 0.12, t);
	float k = open * pow(1.0 - t, 1.6);
	vec2 per = vec2(1.0 / (VIEWPORT_SIZE.x * dFdx(uv.x)), 1.0 / (VIEWPORT_SIZE.y * dFdy(uv.y)));   // this card to the screen
	vec3 c;
	c.r = textureLod(screen_tex, SCREEN_UV + (wound(uv, r, k, 0.88) - uv) * per, 0.0).r;
	c.g = textureLod(screen_tex, SCREEN_UV + (wound(uv, r, k, 1.0) - uv) * per, 0.0).g;
	c.b = textureLod(screen_tex, SCREEN_UV + (wound(uv, r, k, 1.12) - uv) * per, 0.0).b;
	// (hair writes its depth before the picture is taken and its colour after: where it is the picture is a black hole. The card
	// is clear there and the hair itself shows - the echoes' hair flashed black as they gathered, now that they are solid)
	float hole = 1.0 - smoothstep(0.0, 0.006, min(c.r + c.g, min(c.g + c.b, c.r + c.b)));
	float here = 1.0 - smoothstep(0.0, 0.006, dot(textureLod(screen_tex, SCREEN_UV, 0.0).rgb, vec3(1.0)));
	hole = max(hole, here);
	// a thread of light on the fold's edge, running outward as it opens, and its arms
	float R = mix(0.12, 0.92, sqrt(t));
	// (torn into three soft wisps that turn with the fold: a whole, sharp ring looked like a soap bubble)
	float wisp = 0.5 + 0.5 * sin(atan(uv.y, uv.x) * 3.0 - t * 7.0 * sign(turn) + 1.3 * sin(atan(uv.y, uv.x) * 2.0 + 0.7));
	float rim = exp(-pow((r - R) / 0.075, 2.0)) * pow(1.0 - t, 1.4) * wisp * wisp;
	float arms = pow(0.5 + 0.5 * sin(atan(uv.y, uv.x) * 3.0 + r * 9.0 * sign(turn) - t * 10.0), 6.0) * smoothstep(1.0, 0.2, r) * k;
	c += tint.rgb * (rim * 0.38 + arms * 0.45 + 0.35 * k * exp(-r * r * 9.0));
	ALBEDO = c;
	ALPHA = smoothstep(1.0, 0.72, r) * smoothstep(0.0, 0.03, k + rim * 0.2) * (1.0 - hole);
}
