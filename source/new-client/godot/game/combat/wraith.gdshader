// A spirit a Warlock holds (hex_fx.gd): a hollow face in a rag of smoke, its jaw opening as it cries. It always looks at you.
shader_type spatial;
render_mode blend_mix, unshaded, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(0.6, 0.85, 1.0, 1.0);
uniform float cry = 0.0;        // 0 its mouth shut .. 1 wide open
uniform float fade = 1.0;
uniform float energy = 1.6;
uniform float seed = 0.0;
uniform vec2 drift = vec2(0.0, 1.0);   // which way its rags stream

void vertex() { MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * length(MODEL_MATRIX[0].xyz), INV_VIEW_MATRIX[1] * length(MODEL_MATRIX[1].xyz), INV_VIEW_MATRIX[2], MODEL_MATRIX[3]); }

float h(vec2 p) { return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5); }
float n(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f); return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y); }
float fb(vec2 p) { return n(p) * 0.55 + n(p * 2.1 + 3.0) * 0.3 + n(p * 4.3 + 7.0) * 0.15; }
float el(vec2 p, vec2 c, vec2 r) { return length((p - c) / r); }

void fragment() {
	vec2 p = (UV * 2.0 - 1.0) * 1.25;                       // y down
	float t = TIME + seed * 7.0;
	vec2 d = normalize(drift + vec2(0.0001));
	float along = dot(p, d), across = dot(p, vec2(-d.y, d.x));
	// the rags: smoke torn off behind the skull
	vec2 q = vec2(across * 2.2 + sin(along * 4.0 - t * 5.0) * 0.16 * max(along, 0.0), along * 1.6 - t * 1.9);
	float w = 0.62 * (1.0 - smoothstep(0.2, 1.25, along));
	float rag = smoothstep(w, w * 0.25, abs(across)) * smoothstep(-0.55, 0.0, along) * smoothstep(1.2, 0.35, along) * smoothstep(0.22, 0.75, fb(q * 1.6 + seed));
	// the skull: the brain-case run into the cheekbones, a jaw that narrows and drops as it cries, sockets under a frown
	vec2 s = p * vec2(0.92, 0.92) + vec2(0.0, 0.24);
	float ex = abs(s.x), y = s.y;
	float drop = 0.05 + 0.24 * cry;
	float bot = 0.36 + drop;
	float half_w = (y < 0.12 ? mix(0.30, 0.285, smoothstep(-0.05, 0.12, y)) : mix(0.285, 0.12, pow(smoothstep(0.10, bot, y), 1.15))) + 0.025 * exp(-pow((y - 0.10) / 0.05, 2.0));
	float cran = el(s, vec2(0.0, -0.17), vec2(0.365, 0.37));
	float lower = (y > -0.1 && y < bot) ? ex / half_w : 9.0;
	float shape = min(min(cran, lower), el(s, vec2(0.0, bot - 0.03), vec2(0.13, 0.07)));
	float face = smoothstep(1.03, 0.92, shape);
	vec2 q2 = vec2(ex - 0.148, y - 0.015);
	q2 = vec2(0.929 * q2.x + 0.371 * q2.y, -0.371 * q2.x + 0.929 * q2.y);
	float eye = smoothstep(1.06, 0.80, length(q2 / vec2(0.114, 0.088 + 0.022 * cry)));
	float nose = smoothstep(1.1, 0.75, el(vec2(ex, y), vec2(0.0, 0.165), vec2(0.045, 0.062))) * smoothstep(0.0, 0.012, ex + (y - 0.13) * 0.12);
	float mt = 0.262, mb = 0.285 + drop * 0.92, mw = 0.128 - 0.018 * cry;
	vec2 mq = vec2(ex / mw, abs(y - (mt + mb) * 0.5) / ((mb - mt) * 0.5 + 0.02));
	float mouth = smoothstep(1.06, 0.9, pow(pow(mq.x, 3.2) + pow(mq.y, 3.2), 0.3125));
	float tx = abs(fract(s.x / mw * 3.0) - 0.5) * 2.0;
	float arch = tx * tx * 0.018 + ex * ex * 1.4;
	float teeth = max(smoothstep(mt + 0.078, mt + 0.056, y - arch * 0.6 + tx * tx * 0.018), smoothstep(mb - 0.074, mb - 0.052, y + arch * 0.6 - tx * tx * 0.018)) * smoothstep(0.98, 0.80, tx) * step(ex, mw);
	float hollow = smoothstep(1.2, 0.2, el(vec2(ex, y), vec2(0.205, 0.235 + drop * 0.3), vec2(0.055, 0.12)));
	float temple = smoothstep(1.1, 0.2, el(vec2(ex, y), vec2(0.33, -0.07), vec2(0.07, 0.13)));
	float split = exp(-pow((s.x + 0.10 + 0.05 * sin(y * 23.0 + seed * 6.0) + 0.02 * sin(y * 61.0)) / 0.008, 2.0)) * smoothstep(-0.52, -0.45, y) * smoothstep(-0.12, -0.2, y);
	float dome = el(s, vec2(-0.07, -0.24), vec2(0.5, 0.55));
	float lit = 0.35 + 0.55 * sqrt(max(0.0, 1.0 - dome * dome)) + 0.25 * exp(-pow((y - 0.09) / 0.03, 2.0)) * smoothstep(0.12, 0.2, ex);
	lit += 0.24 * exp(-pow((q2.y + 0.105) / 0.022, 2.0)) * smoothstep(0.14, 0.05, abs(q2.x));      // (the brow's edge)
	lit *= 0.65 + 0.6 * fb(s * 7.0 + vec2(9.0 + seed * 5.0, 20.0));
	lit *= (1.0 - 0.6 * hollow) * (1.0 - 0.45 * temple) * (1.0 - 0.6 * split);
	float rim = smoothstep(0.80, 1.0, shape) * 0.35;
	float holes = clamp(eye + nose + mouth * (1.0 - teeth), 0.0, 1.0);
	float d2 = dot(q2 - vec2(-0.015, 0.01), q2 - vec2(-0.015, 0.01));
	float ember = exp(-d2 * 2600.0) * (1.0 + cry) + exp(-d2 * 260.0) * 0.4;
	face *= smoothstep(0.0, 0.3, bot - y + (fb(s * 8.0 + vec2(seed, -t * 1.2)) - 0.5) * 0.4 + 0.07);        // (its chin goes off in smoke)
	float halo = exp(-dot(p, p) * 2.4);
	vec3 c = mix(tint.rgb * (lit + rim) * 1.2 + 0.05 * lit, tint.rgb * 0.02, holes) * energy * 0.52 + (tint.rgb * 0.4 + 0.6) * ember * energy * 0.95;
	vec3 smoke = tint.rgb * (0.5 + 0.6 * rag) * energy * 0.72;
	ALBEDO = mix(smoke, c, clamp(face * 1.5, 0.0, 1.0));
	ALPHA = clamp(max(face * 0.95, rag * 0.52 + halo * 0.18), 0.0, 1.0) * fade * smoothstep(1.25, 0.95, length(p));
}
