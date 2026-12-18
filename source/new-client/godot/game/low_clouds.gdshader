shader_type spatial;
// Low clouds and valley fog (owner 2026-12-17: "real, volumetric clouds ... out of the sky layer, so sometimes you get
// low clouds that obscure the mountain tops, low fogs in valleys"; on with Remastered Lighting, its own toggle; "more
// occasional ... come with the weather that makes sense"). One full-screen pass (LowClouds, low_clouds.gd): each pixel
// marches through the air between you and what it shows - stopping at the ground the depth buffer holds - through
//   - the cloud deck: a layer from deck.x to deck.y metres up, broken by drifting noise (deck.z: how much of it is
//     there), hiding the hills that reach into it; above it, a sea of cloud with the peaks standing out
//   - the valley fog: filling the low ground up to its level (the map's g channel, LowClouds._build_map: the hollows'
//     floor, smoothed) plus valley.x metres, thinning at its top
// Lit by the sky's own cloud light (SkySystem: cloud_sun, cloud_amb): bright tops, grey undersides.
render_mode unshaded, depth_draw_never, depth_test_disabled, cull_disabled, blend_mix, fog_disabled, shadows_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler3D noise_tex : filter_linear_mipmap, repeat_enable;
// r: the surface (m: the ground, or the water over it), g: the valley fog's floor level (m), b: how far the ground stands
// above its surroundings (m: the ridges and tops), a: the water's nearness (0..1: the sea fog's reach inland)
uniform sampler2D map_tex : filter_linear, repeat_disable;
uniform vec4 map_rect = vec4(0.0, 0.0, 3072.0, 0.0);        // the map's corner (x, z, world metres) and its size
uniform vec4 deck = vec4(400.0, 460.0, 0.0, 0.03);          // base, top, cover 0..1, density per metre
uniform vec4 valley = vec4(0.0, 0.0, 0.0, 0.0);              // depth above the floor level (m), amount, sea fog, its depth
uniform vec4 cap = vec4(0.0, 60.0, 0.0, 0.0);                // the cloud caps on the tops: amount, how high (m)
// the mist lying on the land (owner 2026-12-18: patchy, not one even veil): x how much (the weather's: a warm front's,
// a grey day's), y how high it reaches (m); z the themed fog patches' thickness near you, w their height (m) - inside
// their outlines (patch_tex r, over the same map), whatever the weather
uniform vec4 ground = vec4(0.0, 22.0, 0.0, 14.0);
uniform sampler2D patch_tex : filter_linear, repeat_disable;
uniform vec3 wind_off = vec3(0.0);                           // the noise drifting with the wind (m)
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 sun_col = vec3(1.0);
uniform vec3 amb_col = vec3(0.6, 0.65, 0.7);
uniform vec3 fog_col = vec3(0.7, 0.75, 0.8);
uniform vec2 fog_range = vec2(200.0, 1500.0);                // the distance fog's begin and end (m)
uniform float max_dist = 2600.0;
uniform float steps = 40.0;
uniform float lo_y = 0.0;                                    // the slab the march is clipped to
uniform float hi_y = 600.0;

varying vec3 cam_w;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);                    // (the quad fills the screen)
}

float n3(vec3 p) {
	return texture(noise_tex, p).r;
}

vec4 map_at(vec2 xz) {
	vec2 uv = (xz - map_rect.xy) / map_rect.z;
	if (uv.x <= 0.0 || uv.y <= 0.0 || uv.x >= 1.0 || uv.y >= 1.0) {
		return vec4(-1e5, -1e5, 0.0, 0.0);
	}
	return texture(map_tex, uv);
}

// how much cloud at p (per metre), and how high in its own layer (0 bottom .. 1 top) for the light
vec2 density(vec3 p, float dt) {
	float d = 0.0;
	float hf = 1.0;
	if (deck.z > 0.0 && p.y > deck.x - 40.0 && p.y < deck.y + 40.0) {
		vec3 q = (p + wind_off) * vec3(1.0 / 900.0, 1.0 / 260.0, 1.0 / 900.0);
		float big = n3(q);
		// (the fine detail only where the steps are short enough to see it: sampled sparsely far off it streaked)
		float fine = mix(n3(q * 4.1 + vec3(0.37, 0.11, 0.73)), 0.5, smoothstep(25.0, 90.0, dt));
		float cov = big * 0.75 + fine * 0.25;
		float thick = deck.y - deck.x;
		float h = (p.y - deck.x) / max(thick, 1.0);
		// the layer's shape: a ragged base and a rounder top, the top lifting where the cloud is thickest
		float base_edge = smoothstep(0.0, 0.25, h + (fine - 0.5) * 0.5);
		float top_edge = 1.0 - smoothstep(0.55 + 0.35 * big, 1.0 + 0.2 * big, h);
		float c = clamp((cov - (1.0 - deck.z)) * 3.0, 0.0, 1.0) * base_edge * top_edge;
		d += c * deck.w;
		hf = clamp(h, 0.0, 1.0);
	}
	if (valley.y > 0.0 || valley.z > 0.0 || cap.x > 0.0 || ground.x > 0.0 || ground.z > 0.0) {
		vec4 m = map_at(p.xz);
		// the mist on the land: patches drifting with the wind, thinning upward, thicker in the dips
		if ((ground.x > 0.0 || ground.z > 0.0) && m.r > -1e4) {
			vec2 puv = (p.xz - map_rect.xy) / map_rect.z;
			float pm = ground.z > 0.0 ? texture(patch_tex, clamp(puv, vec2(0.0), vec2(1.0))).r : 0.0;
			float above = p.y - m.r;
			float gh = max(ground.y, pm * ground.w);
			if (above > -4.0 && above < gh + 10.0) {
				vec3 q = (p + wind_off * 0.35) * vec3(1.0 / 320.0, 1.0 / 45.0, 1.0 / 320.0);
				float wisp = mix(n3(q), 0.5, smoothstep(30.0, 110.0, dt));
				float amt_w = ground.x * clamp((wisp - (1.0 - min(ground.x, 1.0)) * 0.55) * 2.4, 0.0, 1.0);
				float amt_p = pm * ground.z * (0.65 + 0.7 * wisp);
				float dip = clamp((m.g + 6.0 - m.r) / 12.0, 0.0, 1.0);              // (thicker where the ground dips)
				float hh_w = ground.y * (0.7 + 0.6 * dip);
				float fw = (1.0 - smoothstep(hh_w * 0.35, hh_w, above + 6.0 * (wisp - 0.5))) * amt_w;
				float fp = (1.0 - smoothstep(ground.w * 0.3, ground.w, above + 5.0 * (wisp - 0.5))) * amt_p;
				float gd = max(fw * 0.016, fp * 0.03);
				if (gd > 0.0) {
					hf = mix(hf, 0.75, gd / max(gd + d, 1e-4));
				}
				d += gd;
			}
		}
		float amt = valley.y + valley.z * m.a;               // (the valleys', and the sea fog's near the water)
		float dep = valley.x + valley.w * valley.z * m.a;
		float top = m.g + dep;
		if (amt > 0.0 && p.y < top + 8.0 && p.y > m.r - 4.0) {
			vec3 q = (p + wind_off * 0.25) * vec3(1.0 / 140.0, 1.0 / 30.0, 1.0 / 140.0);
			float wisp = mix(n3(q), 0.5, smoothstep(20.0, 80.0, dt));
			float fill = 1.0 - smoothstep(top - dep * 0.45 - 2.0, top + 6.0 * wisp, p.y);
			float vd = fill * min(amt, 1.0) * 0.022 * (0.55 + 0.9 * wisp);
			if (vd > d) {
				hf = mix(hf, 0.8, vd / max(vd + d, 1e-4));
			}
			d += vd;
		}
		// the caps: cloud clinging to what stands above its surroundings, a shell over the summit thinning upward
		if (cap.x > 0.0 && m.b > 20.0) {
			float above = p.y - m.r;
			if (above > -5.0 && above < cap.y) {
				vec3 q = (p + wind_off * 0.6) * vec3(1.0 / 220.0, 1.0 / 60.0, 1.0 / 220.0);
				float wisp = mix(n3(q), 0.5, smoothstep(25.0, 90.0, dt));
				float c = cap.x * smoothstep(20.0, 60.0, m.b) * (1.0 - smoothstep(cap.y * 0.35, cap.y, above + 25.0 * (wisp - 0.5)));
				float cd = clamp((wisp - 0.35) * 2.5, 0.0, 1.0) * c * 0.025;
				if (cd > 0.0) {
					hf = mix(hf, clamp(above / cap.y, 0.0, 1.0), cd / max(cd + d, 1e-4));
				}
				d += cd;
			}
		}
	}
	return vec2(d, hf);
}

float ign(vec2 px) {                                         // (interleaved gradient noise: the steps' jitter)
	return fract(52.9829189 * fract(dot(px, vec2(0.06711056, 0.00583715))));
}

void fragment() {
	float z = texture(depth_tex, SCREEN_UV).r;
	vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, z, 1.0);
	vec4 vp = INV_PROJECTION_MATRIX * ndc;
	vp.xyz /= vp.w;
	vec3 cam = CAMERA_POSITION_WORLD;
	vec3 hit = (INV_VIEW_MATRIX * vec4(vp.xyz, 1.0)).xyz;
	vec3 dir = normalize(hit - cam);
	float dist = (z <= 0.00001) ? max_dist : min(length(hit - cam), max_dist);
	// clip the ray to the slab of air the clouds can be in
	float t0 = 0.0;
	float t1 = dist;
	if (abs(dir.y) > 1e-4) {
		float ta = (lo_y - cam.y) / dir.y;
		float tb = (hi_y - cam.y) / dir.y;
		t0 = max(t0, min(ta, tb));
		t1 = min(t1, max(ta, tb));
	} else if (cam.y < lo_y || cam.y > hi_y) {
		discard;
	}
	if (t1 <= t0) {
		discard;
	}
	float span = t1 - t0;
	float n = steps;
	float jit = ign(FRAGCOORD.xy);
	float trans = 1.0;
	vec3 col = vec3(0.0);
	float wdist = 0.0;
	float wsum = 0.0;
	float mu = dot(dir, sun_dir);
	float phase = 0.55 + 0.45 * pow(max(mu, 0.0), 6.0) * 2.2;  // (a bright rim toward the sun)
	float prev = 0.0;
	for (float i = 0.0; i < 64.0; i += 1.0) {
		if (i >= n) {
			break;
		}
		// steps short near you, longer far off
		float a = (i + jit) / n;
		float b = (i + 1.0 + jit) / n;
		float ta = t0 + span * a * a;
		float tb = t0 + span * min(b * b, 1.0);
		float dt = tb - ta;
		if (dt <= 0.0) {
			continue;
		}
		vec3 p = cam + dir * (ta + dt * 0.5);
		vec2 dh = density(p, dt);
		if (dh.x > 1e-5) {
			float ext = exp(-dh.x * dt);
			vec3 lit = amb_col * (0.55 + 0.45 * dh.y) + sun_col * (0.2 + 0.8 * dh.y) * phase;
			col += trans * (1.0 - ext) * lit;
			wdist += trans * (1.0 - ext) * (ta + dt * 0.5);
			wsum += trans * (1.0 - ext);
			trans *= ext;
			if (trans < 0.02) {
				break;
			}
		}
	}
	float alpha = 1.0 - trans;
	if (alpha < 0.003) {
		discard;
	}
	col /= max(alpha, 1e-4);
	// the distance haze over far cloud, as over the land behind it
	float cd = wdist / max(wsum, 1e-4);
	float f = smoothstep(fog_range.x, fog_range.y, cd);
	col = mix(col, fog_col, f * 0.85);
	ALBEDO = col;
	ALPHA = alpha * (1.0 - 0.6 * f);
}
