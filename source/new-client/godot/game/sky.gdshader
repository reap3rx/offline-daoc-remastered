shader_type sky;
render_mode use_half_res_pass;
// DAoC sky dome, drawn from the client's sky_*.dat values (zones/sky/sky.mpk, exported by pipeline/build_sky.py).
// Colours arrive already blended for the time of day and storm level (game/sky_system.gd):
//   canopy rings: zenith, east1..4 / west1..4 from overhead down to the horizon, nadir below; east/west blend by
//   which side of the sky the sun's path is on. Two cloud layers (top, bottom) scroll at the file's tile and speed
//   and are tinted by the cloud colour rings (alpha = cloud cover per ring). Sun disk + glow + flare, moon over its
//   dark backing disk, and stars, using the client's textures.

uniform vec4 canopy_zenith : source_color;
uniform vec4 canopy_east[4];
uniform vec4 canopy_west[4];
uniform vec4 canopy_nadir : source_color;
uniform vec4 cloud_zenith : source_color;
uniform vec4 cloud_east[4];
uniform vec4 cloud_west[4];

uniform sampler2D cloud_top : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D cloud_bot : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D cloud_top2 : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D cloud_bot2 : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 cloud_tiles = vec4(4.0, 5.0, 4.0, 3.0);      // top, bot, top2, bot2
uniform vec4 cloud_speeds = vec4(4.0, 6.0, 5.0, 9.0);     // client values; the client multiplies by 0.001
uniform float storm = 0.0;                                // 0 clear .. 1 full storm: blends to the *2 cloud layers
uniform float cloud_time = 0.0;

uniform sampler2D sun_disk_tex : source_color, filter_linear, repeat_disable;
uniform sampler2D sun_glow_tex : source_color, filter_linear, repeat_disable;
uniform sampler2D sun_flare_tex : source_color, filter_linear, repeat_disable;
uniform sampler2D moon_tex : source_color, filter_linear, repeat_disable;
uniform sampler2D moonback_tex : source_color, filter_linear, repeat_disable;
uniform sampler2D star_tex : source_color, filter_linear, repeat_disable;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 moon_dir = vec3(0.0, -1.0, 0.0);
uniform vec4 sun_disk_color : source_color;
uniform vec4 sun_glow_color : source_color;
uniform vec4 sun_flare_color : source_color;
uniform vec4 moon_color : source_color;
uniform vec4 moonback_color : source_color;
uniform vec3 sizes = vec3(15.0, 175.0, 175.0);           // sun disk, glow, flare scale (at distance 1000)
uniform float moon_size = 15.0;
uniform float star_scale = 2.5;
uniform float star_density = 700.0;
uniform float star_visibility = 0.0;

// Remastered clouds (claude 2026-10-30): a slab of cloud 1.2-2.6 km up, ray-marched at half resolution, sunlit from
// above (light marched toward the sun or moon), thicker, lower-lying and darker as a storm builds; lightning lights
// it from inside. The classic two layers stay for reflections and the classic look.
uniform float remaster_clouds = 0.0;
uniform float cloud_cover = 0.4;          // 0 clear .. 1 overcast
uniform float cloud_storm = 0.0;          // darker, denser bellies
uniform vec3 cloud_sun = vec3(1.0);        // the sun's (or moon's) light on the cloud tops
uniform vec3 cloud_light_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 cloud_amb = vec3(0.6, 0.65, 0.75);   // the sky's light on their shaded sides
uniform vec2 cloud_wind = vec2(1.0, 0.35);
uniform float cloud_clock = 0.0;
uniform vec2 cloud_origin = vec2(0.0);      // the camera in the region (metres): the clouds stay put as you move (cloud shadows)
uniform float flash = 0.0;                 // lightning
uniform float cloud_full = 0.0;            // tests: the clouds in the full resolution pass instead
uniform float cloud_jitter = 1.0;          // tests: 0 = no per-pixel start offset
// the weather's fronts (WeatherModel, owner 2026-11-29): the systems drift east, so across the sky the clouds are the
// next system's to the west and the last one's to the east - x: this system's cover, y: the next's, z: the last's,
// w: how far through this one you are; front_storm the same for the storm
uniform float front_on = 0.0;
uniform vec4 front = vec4(0.4, 0.4, 0.4, 0.5);
uniform vec3 front_storm = vec3(0.0);
const float FRONT_SKY_M = 26000.0;         // one system's length laid across the sky
// a rainbow (opposite the sun), a far lightning bolt (x, y: its direction across the ground, z: its shape, w: bright)
uniform float rainbow = 0.0;
uniform vec4 bolt = vec4(-1.0, 0.0, 0.0, 0.0);
// the real night sky (remastered): the star map (content/sky/starfield.png - build_starfield.py), turned for where
// and when you stand: lat the latitude, lst the sidereal time (radians)
uniform sampler2D star_map : source_color, filter_linear, repeat_enable;
uniform float star_map_on = 0.0;
uniform float star_lat = 0.94;
uniform float star_lst = 0.0;
uniform float star_gain = 2.2;
uniform float milky_gain = 1.6;
uniform float star_sat = 1.35;
uniform float twinkle = 0.5;
uniform float moon_wash = 0.0;              // a bright moon hides the faint stars and dims the Milky Way
uniform vec3 meteor_a = vec3(0.0, 1.0, 0.0);
uniform vec3 meteor_b = vec3(0.0, 1.0, 0.0);
uniform float meteor_t = -1.0;
// storm cells (WeatherModel.cells_near, owner 2026-11-29: "isolated storms that move through"): up to four, each its
// place from you (x east, y south, metres), its radius and how strong it is now; severe weather's darker, greener sky
uniform vec4 storm_cells[4];
uniform int cells_n = 0;
uniform float severe = 0.0;

// per-pixel start offset for the march (interleaved gradient noise): hides the steps' banding
float ign(vec2 uv) {
	vec2 px = floor(uv * vec2(1920.0, 1080.0));
	return mix(0.5, fract(52.9829189 * fract(dot(px, vec2(0.06711056, 0.00583715)) + fract(TIME * 7.13))), cloud_jitter);
}

vec4 ring_color(vec4 zenith, vec4 east[4], vec4 west[4], vec3 dir) {
	// elevation 90 -> 0 degrees spans zenith, ring1 .. ring4; east/west by the side of the sky
	float elev = degrees(asin(clamp(dir.y, -1.0, 1.0)));
	float t = clamp((90.0 - elev) / 22.5, 0.0, 4.0);     // 0 zenith, 1..4 rings
	float side = clamp(dir.x * 0.5 + 0.5, 0.0, 1.0);     // +x is east
	vec4 e = zenith;
	vec4 w = zenith;
	int i = int(floor(t));
	float f = fract(t);
	vec4 e0 = i == 0 ? zenith : east[max(i - 1, 0)];
	vec4 w0 = i == 0 ? zenith : west[max(i - 1, 0)];
	vec4 e1 = east[min(i, 3)];
	vec4 w1 = west[min(i, 3)];
	if (t >= 4.0) {
		e0 = east[3]; e1 = east[3]; w0 = west[3]; w1 = west[3];
	}
	e = mix(e0, e1, f);
	w = mix(w0, w1, f);
	return mix(w, e, side);
}

vec4 sprite(sampler2D tex, vec3 dir, vec3 center, float size) {
	// a camera-facing billboard on the sky sphere, size in the client's units at distance 1000
	vec3 c = normalize(center);
	float d = dot(dir, c);
	if (d <= 0.0) return vec4(0.0);
	vec3 up = abs(c.y) > 0.99 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0);
	vec3 right = normalize(cross(up, c));
	vec3 up2 = cross(c, right);
	vec3 p = dir / d - c;                                // point on the plane tangent to the sky at the centre
	vec2 uv = vec2(dot(p, right), dot(p, up2)) * (1000.0 / size) * 0.5 + 0.5;
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) return vec4(0.0);
	return texture(tex, uv);
}

// the sprite's own coordinates (0..1 across it) for a direction (sprite() above)
vec2 sprite_uv(vec3 dir, vec3 center, float size) {
	vec3 c = normalize(center);
	float d = max(dot(dir, c), 1e-4);
	vec3 up = abs(c.y) > 0.99 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0);
	vec3 right = normalize(cross(up, c));
	vec3 up2 = cross(c, right);
	vec3 p = dir / d - c;
	return vec2(dot(p, right), dot(p, up2)) * (1000.0 / size) * 0.5 + 0.5;
}

float hash(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

float h21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vn1(float x) {
	float i = floor(x);
	float f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(h21(vec2(i, 3.7)), h21(vec2(i + 1.0, 3.7)), f);
}

// The northern lights (remastered, Midgard's clear nights): curtains along a wavy line low across the northern sky
// (-z), green at their foot fading up into violet, with fine rays down them, drifting slowly. Each of the layers is a
// height up the curtain; a ray meets a layer at the point under it on the ground plane scaled by the height.
uniform float aurora = 0.0;
uniform float aurora_time = 0.0;
vec3 aurora_glow(vec3 dir) {
	vec3 acc = vec3(0.0);
	if (dir.y < 0.02) return acc;
	for (int i = 0; i < 24; i++) {
		float fi = float(i) / 24.0;
		float h = 1.0 + fi * 1.8;
		vec2 q = dir.xz / dir.y * h;
		float line = -2.2 - 0.55 * sin(q.x * 0.45 + aurora_time * 0.025) - 0.7 * vn1(q.x * 0.7 + aurora_time * 0.018);
		float d = q.y - line;
		float band = exp(-d * d * 6.0);
		float rays = 0.45 + 0.55 * vn1(q.x * 9.0 + aurora_time * 0.12 + fi * 1.5);
		vec3 c = mix(vec3(0.12, 1.0, 0.42), vec3(0.6, 0.18, 0.85), smoothstep(0.3, 1.0, fi));
		float patch = smoothstep(0.15, 0.85, vn1(q.x * 0.22 + aurora_time * 0.01 + 7.0));   // brighter and fainter stretches
		acc += c * band * rays * patch * exp(-fi * 2.0);
	}
	return acc / 24.0 * 4.0 * smoothstep(0.02, 0.15, dir.y);
}

// an eclipse of the sun (RealmPhenomena / world_clock.gd): how much of it the moon covers, 0 .. 1
uniform float eclipse = 0.0;

uniform float moon_phase = 0.5;           // 0 new .. 0.5 full .. 1 new again
uniform float moon_phase_on = 0.0;        // remastered: the moon waxes and wanes

// The clouds' lattice values, from whole numbers with whole-number arithmetic (2026-11-15, owner: a straight seam
// across the sky, different clouds on either side of it). The float hash above took fract() of a cell's coordinate
// times a few hundred: with the clouds' offsets that product runs to hundreds of thousands, where a float keeps a
// few sixty-fourths - and a cell's corner worked out as "this cell + 1" and as "the next cell" could round apart
// (Direct3D's compiler may reorder such sums), giving two neighbouring cells different values for the corner they
// share: a step in the weather map along a cell's edge, a straight line through the sky. Whole numbers cannot.
float hc2(ivec2 i) {
	uint n = uint(i.x) * 1597334677u ^ uint(i.y) * 3812015801u;
	n = (n ^ (n >> 16u)) * 2246822519u;
	n ^= n >> 13u;
	n *= 3266489917u;
	n ^= n >> 16u;
	return float(n & 16777215u) / 16777216.0;
}

float hc3(ivec3 i) {
	uint n = uint(i.x) * 1597334677u ^ uint(i.y) * 3812015801u ^ uint(i.z) * 2654435761u;
	n = (n ^ (n >> 16u)) * 2246822519u;
	n ^= n >> 13u;
	n *= 3266489917u;
	n ^= n >> 16u;
	return float(n & 16777215u) / 16777216.0;
}

float vn2(vec2 p) {
	ivec2 i = ivec2(floor(p));
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hc2(i), hc2(i + ivec2(1, 0)), f.x), mix(hc2(i + ivec2(0, 1)), hc2(i + ivec2(1, 1)), f.x), f.y);
}

float fbm2(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		s += a * vn2(p);
		p = p * 2.03 + vec2(17.1, 9.2);
		a *= 0.5;
	}
	return s / 0.97;
}

float h31(vec3 p) {
	p = fract(p * 0.3183099 + 0.1) * 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float vn3(vec3 p) {
	ivec3 i = ivec3(floor(p));
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(hc3(i), hc3(i + ivec3(1, 0, 0)), f.x), mix(hc3(i + ivec3(0, 1, 0)), hc3(i + ivec3(1, 1, 0)), f.x), f.y);
	float b = mix(mix(hc3(i + ivec3(0, 0, 1)), hc3(i + ivec3(1, 0, 1)), f.x), mix(hc3(i + ivec3(0, 1, 1)), hc3(i + ivec3(1, 1, 1)), f.x), f.y);
	return mix(a, b, f.z);
}

// a storm cell's tower at a point (metres from you, x east, z south): 0 outside, 1 at its heart
float cell_at(vec2 xz) {
	float cd = 0.0;
	for (int i = 0; i < 4; i++) {
		if (i >= cells_n) break;
		float d = length(xz - storm_cells[i].xy);
		cd = max(cd, smoothstep(storm_cells[i].z, storm_cells[i].z * 0.35, d) * storm_cells[i].w);
	}
	return cd;
}

// the cover and storm of the weather at a point x metres east of you (x < 0: west, where the weather comes from)
vec2 front_at(float x) {
	float s = front.w - x / FRONT_SKY_M;
	vec2 here = vec2(front.x, front_storm.x);
	vec2 nxt = vec2(front.y, front_storm.y);
	vec2 prv = vec2(front.z, front_storm.z);
	if (s >= 0.8) return mix(here, nxt, smoothstep(0.8, 1.0, s));
	if (s < 0.0) return mix(here, prv, smoothstep(0.0, -0.2, s));
	return here;
}

const float CLOUD_LO = 1200.0;
const float CLOUD_HI = 2600.0;

// cloud density at a point (metres from the eye): a weather map of billows (2D) shaped by height, eroded by 3D detail
float cloud_density(vec3 p, bool detail) {
	float ht = (p.y - CLOUD_LO) / (CLOUD_HI - CLOUD_LO);
	if (ht < 0.0 || ht > 1.0) return 0.0;
	// (leaning a little with height, so their sides aren't straight up and down)
	vec2 q = (p.xz + cloud_origin) * 0.00032 + cloud_wind * cloud_clock * 0.004 + vec2(37.37, 91.71) + vec2(0.11, -0.07) * ht;
	float base = fbm2(q);
	float cover = cloud_cover;
	float cstorm = cloud_storm;
	if (front_on > 0.5) {
		vec2 cs = front_at(p.x);
		cover = clamp(cloud_cover + cs.x - front_at(0.0).x, 0.0, 1.0);
		cstorm = clamp(cloud_storm + cs.y - front_at(0.0).y, 0.0, 1.0);
	}
	float cd = cell_at(p.xz);
	cover = max(cover, cd);
	cstorm = max(cstorm, cd * 0.95);
	float thr = mix(0.6, 0.26, cover);         // (a little lower than before the softer edges: the same cover)
	float shape = smoothstep(thr, thr + 0.3, base);
	// flat bellies, rounded tops; storm clouds reach higher
	float top = mix(mix(0.55, 0.95, cstorm), 1.0, cd);           // (a storm cell towers to the layer's top)
	// (a soft belly: a thin hard base, seen from below at a slant, broke into dots from step to step)
	float profile = smoothstep(0.0, 0.3, ht) * (1.0 - smoothstep(top * shape, top * shape + 0.25, ht));
	float d = shape * profile;
	if (d <= 0.0 || !detail) return d;
	// 3D detail eroding the billows (the weather map alone is the same all the way up: straight-sided columns, which
	// far off read as vertical streaks and hard edges - owner 2026-11-01: "still some lines or sharp edges in
	// clouds"). Near: 285 m and 130 m noise; far off, where the march steps are longer than those, coarser noise
	// (830 m) in their place - fine detail sampled that sparsely broke into dotted edges.
	vec3 drift = vec3(cloud_wind.x, 0.1, cloud_wind.y) * cloud_clock * 0.02;
	vec3 pw = p + vec3(cloud_origin.x, 0.0, cloud_origin.y);
	float far_k = 1.0 - smoothstep(4000.0, 12000.0, length(p));
	float mid = vn3(pw * 0.0035 + drift + vec3(13.7, 5.3, 29.1));
	float det = mid;
	if (far_k > 0.001) {
		det = mix(det, mid * 0.65 + vn3(pw * 0.0075 + vec3(71.3, 3.9, 47.7)) * 0.35, far_k);
	}
	if (far_k < 0.999) {
		det = mix(vn3(pw * 0.0012 + drift * 0.3 + vec3(5.1, 17.3, 2.9)) * 0.6 + mid * 0.4, det, far_k);
	}
	return clamp(d - (1.0 - det) * 0.5 * (1.0 - d * 0.6), 0.0, 1.0);
}

// the cloud layer seen along dir: premultiplied colour and coverage
vec4 clouds(vec3 dir, float jitter) {
	if (dir.y < 0.01) return vec4(0.0);
	float t0 = CLOUD_LO / dir.y;
	// (no cap on the path through the slab: cutting it short sliced the clouds low in the sky with straight, boxy
	// edges - owner 2026-10-30; far off they thin away instead)
	float t1 = min(CLOUD_HI / dir.y, 45000.0);
	if (t0 >= t1) return vec4(0.0);
	// more steps the longer the path through the slab (low in the sky): about one every 100 m, 32 to 80 - the
	// banding (slices) and the jitter's grain both come from steps too far apart
	int steps = int(clamp((t1 - t0) / 100.0, 32.0, 80.0));
	float dt = (t1 - t0) / float(steps);
	vec3 L = normalize(cloud_light_dir);
	float mu = dot(dir, L);
	float phase = 0.6 + 0.9 * pow(max(mu, 0.0), 6.0);         // brighter toward the sun (forward scattering)
	float sigma = mix(0.010, 0.022, cloud_storm);
	float tr = 1.0;
	vec3 acc = vec3(0.0);
	bool outside = true;
	for (int i = 0; i < steps; i++) {
		vec3 p = dir * (t0 + (float(i) + jitter) * dt);
		float fade = 1.0 - smoothstep(18000.0, 42000.0, length(p.xz));
		float d = cloud_density(p, true) * fade;
		if (d < 0.01) {
			outside = true;
			continue;
		}
		if (outside) {
			// the step that enters a cloud: the edge lies somewhere in it - three more samples back along the step,
			// so one long step's sample doesn't make a hard dot (low in the sky a step is hundreds of metres, and
			// the cloud edges broke into rows of bright dots - owner 2026-11-01)
			d = (d + (cloud_density(p - dir * dt * 0.25, true) + cloud_density(p - dir * dt * 0.5, true)
					+ cloud_density(p - dir * dt * 0.75, true)) * fade) * 0.25;
			outside = false;
		}
		// light reaching this point: two samples toward the light
		float ld = cloud_density(p + L * 180.0, false) + cloud_density(p + L * 520.0, false) * 1.4;
		// (the storm where this cloud is: a front's storm clouds dark all the way through, coming in from the west)
		float ls = front_on > 0.5 ? clamp(cloud_storm + front_at(p.x).y - front_at(0.0).y, 0.0, 1.0) : cloud_storm;
		float sun_t = exp(-ld * mix(2.2, 3.5, ls));
		float ht = (p.y - CLOUD_LO) / (CLOUD_HI - CLOUD_LO);
		// the "powder" darkening: thin wisps at a cloud's edge catch less light than their sun term says (and seen
		// against the sun they glow anyway) - without it the rims lit up as rows of bright dots
		float powder = mix(1.0 - exp(-d * 6.0), 1.0, smoothstep(0.4, 1.0, mu));
		vec3 lit = cloud_sun * sun_t * phase * powder + cloud_amb * (0.45 + 0.55 * ht);
		lit *= 1.0 - 0.55 * ls * (1.0 - ht);                       // dark storm bellies
		lit += vec3(0.75, 0.8, 1.0) * flash * (0.4 + d);
		float a = 1.0 - exp(-sigma * d * dt);
		acc += tr * a * lit;
		tr *= 1.0 - a;
		if (tr < 0.02) break;
	}
	float fade = smoothstep(0.01, 0.09, dir.y);                  // into the haze at the horizon
	return vec4(acc * fade, (1.0 - tr) * fade);
}

vec3 hsv_rgb(float h) {
	return clamp(abs(fract(h + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0) - 1.0, 0.0, 1.0);
}

// a direction in the sky -> the star map's place (right ascension, declination) for the latitude and sidereal time
vec2 star_uv(vec3 d) {
	vec3 P = vec3(0.0, sin(star_lat), -cos(star_lat));      // the celestial pole (north is -Z)
	vec3 M = vec3(0.0, cos(star_lat), sin(star_lat));       // the equator's highest point, due south
	float dec = asin(clamp(dot(d, P), -1.0, 1.0));
	float ha = atan(-d.x, dot(d, M));                        // hour angle, westward (west is -X)
	float ra = star_lst - ha;
	return vec2(fract(ra / 6.2831853), (1.5707963 - dec) / 3.1415927);
}

vec3 night_stars(vec3 dir) {
	vec2 uv = star_uv(dir);
	vec4 s = textureLod(star_map, uv, 0.0);
	// the Milky Way (the soft part) and the stars (alpha): each its own strength, the colours lifted
	vec3 c = s.rgb * mix(milky_gain, star_gain, s.a);
	float l = dot(c, vec3(0.3, 0.59, 0.11));
	c = max(mix(vec3(l), c, star_sat), 0.0);
	c = max(c - vec3(moon_wash), 0.0);
	if (s.a > 0.2 && twinkle > 0.0) {
		vec2 cell = floor(uv * vec2(4096.0, 2048.0));
		float ph = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453) * 40.0;
		float tw = vn1(aurora_time * 6.0 + ph) - 0.5;
		c *= 1.0 + twinkle * tw * (1.3 - clamp(dir.y, 0.0, 1.0));    // more near the horizon
	}
	return c * smoothstep(-0.02, 0.2, dir.y);                         // (the thicker air low down)
}

vec3 meteor(vec3 dir) {
	if (meteor_t < 0.0) return vec3(0.0);
	vec3 n = normalize(cross(meteor_a, meteor_b));
	float dist = abs(dot(dir, n));
	vec3 bp = normalize(cross(n, meteor_a));
	float total = atan(dot(meteor_b, bp), dot(meteor_b, meteor_a));
	float s = atan(dot(dir, bp), dot(dir, meteor_a)) / max(total, 0.001);
	float tail = meteor_t - s;
	if (tail < 0.0 || tail > 0.3 || s < 0.0) return vec3(0.0);
	float w = 1.0 - smoothstep(0.0, 0.3, tail);
	float fade = sin(clamp(meteor_t, 0.0, 1.0) * 3.1415927);
	return vec3(0.9, 0.95, 1.0) * smoothstep(0.0012, 0.0, dist) * w * w * fade * 2.5;
}

vec3 rainbow_col(vec3 dir) {
	float ang = degrees(acos(clamp(dot(dir, -sun_dir), -1.0, 1.0)));
	// the primary bow: violet inside (40.4 deg) to red outside (42.5); the faint secondary reversed, 50.5 to 53.8
	float t1 = (ang - 40.4) / 2.1;
	float w1 = smoothstep(0.0, 0.18, t1) * (1.0 - smoothstep(0.82, 1.0, t1));
	float t2 = (53.8 - ang) / 3.3;
	float w2 = smoothstep(0.0, 0.18, t2) * (1.0 - smoothstep(0.82, 1.0, t2));
	vec3 c = hsv_rgb((1.0 - clamp(t1, 0.0, 1.0)) * 0.78) * w1 + hsv_rgb((1.0 - clamp(t2, 0.0, 1.0)) * 0.78) * w2 * 0.35;
	c += vec3(0.06) * (1.0 - smoothstep(30.0, 40.5, ang));                // (the sky a little brighter inside the bow)
	return c * smoothstep(-0.03, 0.04, dir.y);
}

// the grey curtains of rain under the storm cells that are not overhead
vec3 rain_shafts(vec3 dir, vec3 col) {
	vec2 hz = normalize(dir.xz + vec2(1e-6));
	for (int i = 0; i < 4; i++) {
		if (i >= cells_n) break;
		vec2 c = storm_cells[i].xy;
		float dist = length(c);
		if (dist < storm_cells[i].z * 0.8 || storm_cells[i].w <= 0.05) continue;
		float half_w = atan(storm_cells[i].z * 0.45 / dist);
		float da = acos(clamp(dot(hz, c / dist), -1.0, 1.0));
		float top = CLOUD_LO / dist;
		if (da < half_w && dir.y < top && dir.y > -0.03) {
			float k = (1.0 - da / half_w);
			k = k * k * (3.0 - 2.0 * k) * smoothstep(top, top * 0.6, dir.y) * storm_cells[i].w;
			float streak = 0.85 + 0.15 * sin(atan(hz.y, hz.x) * 900.0 + dir.y * 40.0);
			col = mix(col, vec3(0.3, 0.32, 0.36) * dot(col, vec3(0.3, 0.59, 0.11)) * 2.2 * streak, k * 0.6);
		}
	}
	return col;
}

vec3 far_bolt(vec3 dir) {
	if (bolt.w <= 0.001 || dir.y > 0.42 || dir.y < -0.03) return vec3(0.0);
	vec2 hz = normalize(dir.xz + vec2(1e-6));
	float az = atan(hz.y, hz.x) - atan(bolt.y, bolt.x);
	az = mod(az + 3.1415927, 6.2831853) - 3.1415927;
	float y = dir.y;
	float off = (vn1(y * 55.0 + bolt.z) * 2.0 - 1.0) * 0.014 + (vn1(y * 240.0 + bolt.z * 3.1) * 2.0 - 1.0) * 0.004;
	float d = abs(az - off);
	float core = smoothstep(0.0035, 0.0, d) * smoothstep(0.42, 0.34, y);
	float halo = smoothstep(0.02, 0.0, d) * smoothstep(0.42, 0.3, y) * 0.5;
	float glow = exp(-az * az / 0.03) * smoothstep(0.5, 0.05, y) * 0.6;    // (the clouds round it lit up)
	return vec3(0.85, 0.9, 1.0) * (core * 9.0 + halo + glow) * bolt.w;
}

void sky() {
	vec3 dir = EYEDIR;
	if (AT_HALF_RES_PASS) {
		if (remaster_clouds > 0.5 && cloud_full < 0.5) {
			vec4 c = clouds(dir, ign(SCREEN_UV));
			COLOR = c.rgb;
			ALPHA = c.a;
		} else {
			COLOR = vec3(0.0);
			ALPHA = 0.0;
		}
	} else {                                             // (the full pass: no 'return' in a sky shader)
	vec3 col;
	if (dir.y >= 0.0) {
		col = ring_color(canopy_zenith, canopy_east, canopy_west, dir).rgb;
	} else {
		col = mix(canopy_east[3].rgb * 0.5 + canopy_west[3].rgb * 0.5, canopy_nadir.rgb, clamp(-dir.y * 3.0, 0.0, 1.0));
	}

	// an eclipse dims the day's sky toward dusk at totality
	col *= 1.0 - 0.78 * smoothstep(0.6, 1.0, eclipse);

	// stars, faded in at night under clear skies
	if (star_map_on > 0.5 && star_visibility > 0.001 && dir.y > -0.02) {
		col += night_stars(dir) * star_visibility;
		col += meteor(dir) * star_visibility;
	} else if (star_visibility > 0.001 && dir.y > 0.0) {
		// grid sized so the expected star count matches the file's max_stars: a unit sphere through a grid of
		// `cells` per unit crosses about 2*pi*1.5*cells^2 cells on the visible half, and half of them hold a star
		// (the first version used sqrt(max_stars)*2 and showed ~12x too many, owner 2026-10-09)
		float cells = sqrt(star_density / 4.7);
		vec3 g = floor(dir * cells);
		float h = hash(g);
		if (h > 0.5) {
			vec3 star = normalize((g + vec3(hash(g + 1.3), hash(g + 2.7), hash(g + 5.1))) / cells);
			vec4 s = sprite(star_tex, dir, star, star_scale);
			col += s.rgb * s.a * star_visibility * (0.5 + h * 0.5);
		}
	}

	if (aurora > 0.001 && dir.y > 0.0) {
		col += aurora_glow(dir) * aurora;
	}
	if (rainbow > 0.001 && !AT_CUBEMAP_PASS) {
		col += rainbow_col(dir) * rainbow * 0.6 * (0.3 + 0.7 * dot(col, vec3(0.3, 0.59, 0.11)) / (dot(col, vec3(0.3, 0.59, 0.11)) + 0.15));
	}

	// moon over its dark backing disk
	vec4 mb = sprite(moonback_tex, dir, moon_dir, moon_size);
	col = mix(col, moonback_color.rgb * mb.rgb, mb.a * moonback_color.a * star_visibility);
	vec4 mn = sprite(moon_tex, dir, moon_dir, moon_size);
	float mlit = 1.0;
	if (moon_phase_on > 0.5 && mn.a > 0.0) {
		// the lit part of the moon's ball for the phase (the dark part keeps a faint earthshine over the backing)
		vec2 m = (sprite_uv(dir, moon_dir, moon_size) * 2.0 - 1.0) / 0.9;
		float z = sqrt(max(1.0 - dot(m, m), 0.0));
		float ph = moon_phase * 6.2831853;
		mlit = max(smoothstep(-0.05, 0.12, dot(vec3(m.x, m.y, z), vec3(sin(ph), 0.0, -cos(ph)))), 0.05);
	}
	col += mn.rgb * moon_color.rgb * mn.a * moon_color.a * max(star_visibility, 0.15) * mlit;

	// sun glow, flare and disk (additive, alpha = strength from the file)
	float sun_left = 1.0 - 0.92 * smoothstep(0.5, 1.0, eclipse);
	vec4 gl = sprite(sun_glow_tex, dir, sun_dir, sizes.y);
	col += gl.rgb * sun_glow_color.rgb * gl.a * sun_glow_color.a * sun_left;
	vec4 fl = sprite(sun_flare_tex, dir, sun_dir, sizes.z);
	col += fl.rgb * sun_flare_color.rgb * fl.a * sun_flare_color.a * sun_left;
	vec4 sd = sprite(sun_disk_tex, dir, sun_dir, sizes.x);
	col += sd.rgb * sun_disk_color.rgb * sd.a * sun_disk_color.a;
	if (eclipse > 0.001) {
		// the moon's dark disc sliding across the sun (from the west, a little low), and at totality the corona
		vec3 c = normalize(sun_dir);
		float dd = dot(dir, c);
		if (dd > 0.0) {
			vec3 upv = abs(c.y) > 0.99 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0);
			vec3 rgt = normalize(cross(upv, c));
			vec3 up2 = cross(c, rgt);
			vec3 pp = dir / dd - c;
			vec2 q = vec2(dot(pp, rgt), dot(pp, up2));
			float R = sizes.x / 1000.0 * 0.42;
			vec2 mc = vec2(-(1.0 - eclipse) * 2.3 * R, -(1.0 - eclipse) * 0.5 * R);
			float disc = 1.0 - smoothstep(R * 1.0, R * 1.06, length(q - mc));
			float tot = smoothstep(0.88, 1.0, eclipse);
			float rs = length(q);
			col = mix(col, vec3(0.006, 0.006, 0.01), disc * smoothstep(0.0, 0.04, eclipse));
			float rays = 0.75 + 0.25 * sin(atan(q.y, q.x) * 9.0);
			col += vec3(1.0, 0.96, 0.88) * tot * (1.0 - disc) * exp(-max(rs - R, 0.0) / (R * 0.55 * rays)) * 1.5;
		}
	}

	// clouds: two layers projected on a flat ceiling, tinted and faded by the cloud colour rings (remastered: the
	// ray-marched clouds from the half resolution pass, over everything but the reflections' cube map)
	bool new_clouds = remaster_clouds > 0.5 && !AT_CUBEMAP_PASS;
	if (new_clouds) {
		vec4 hc = HALF_RES_COLOR;
		if (cloud_full > 0.5) {
			hc = clouds(dir, ign(SCREEN_UV));
		}
		col = col * (1.0 - hc.a) + hc.rgb;
		col += vec3(0.45, 0.5, 0.65) * flash * 0.25 * max(dir.y, 0.0);
	}
	if (!AT_CUBEMAP_PASS) {
		col = rain_shafts(dir, col);
		col += far_bolt(dir);
		if (severe > 0.0 && dir.y > -0.05) {
			col = mix(col, col * vec3(0.72, 0.86, 0.78), severe * 0.65);     // (severe: the sky goes dark and green)
		}
	}
	if (dir.y > 0.0 && !new_clouds) {
		vec2 base = dir.xz / (dir.y + 0.12);
		vec4 cc = ring_color(cloud_zenith, cloud_east, cloud_west, dir);
		float t = cloud_time * 0.001;
		vec4 top = mix(texture(cloud_top, base / cloud_tiles.x * 0.5 + vec2(t * cloud_speeds.x, 0.0)),
				texture(cloud_top2, base / cloud_tiles.z * 0.5 + vec2(t * cloud_speeds.z, 0.0)), storm);
		vec4 bot = mix(texture(cloud_bot, base / cloud_tiles.y * 0.5 + vec2(t * cloud_speeds.y, t * cloud_speeds.y * 0.3)),
				texture(cloud_bot2, base / cloud_tiles.w * 0.5 + vec2(t * cloud_speeds.w, t * cloud_speeds.w * 0.3)), storm);
		float a_top = dot(top.rgb, vec3(0.333)) * top.a * cc.a;
		float a_bot = dot(bot.rgb, vec3(0.333)) * bot.a * cc.a;
		col = mix(col, cc.rgb * top.rgb * 1.2, clamp(a_top, 0.0, 1.0));
		col = mix(col, cc.rgb * bot.rgb * 1.2, clamp(a_bot, 0.0, 1.0));
	}
	COLOR = col;
}
}
