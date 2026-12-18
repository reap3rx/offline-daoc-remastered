// Cloud shadows (owner 2026-11-30, stage 3a: "patches of sunlight and shadow sliding across the land with the wind").
// SkySystem draws a map of how much of the sun gets through the clouds round the camera (the sky's own cloud map,
// fixed to the world and moved by the wind) and hands it to every lit shader: the sun's (or moon's) light on a
// surface is scaled by the map at the surface's place. In a shader's fragment():
//     cloud_k = cloud_shade(<world position>); cloud_spec = SPECULAR;
// and in its light() the directional light times CLOUD (LIGHT_IS_DIRECTIONAL ? cloud_k : 1.0). A shader without a
// light() of its own defines CLOUD_LIGHT before the include for Godot's own lighting (Burley diffuse, GGX specular)
// written out here with that factor - CLOUD_NO_SPECULAR for the ones drawn with specular_disabled.
global uniform vec4 cloud_shadow_map;      // xy the map's middle (world x, z), z its size in metres, w its strength
global uniform sampler2D cloud_shadow_tex;  // r: the share of the sun that gets through the clouds there
varying float cloud_k;
varying float cloud_spec;

// Snow on the ground by place (owner 2026-12-02: "snow wouldn't just fall neatly into one zone ... can we make it so that
// you can see it from the distance too even if it's in a different zone?"): SkySystem works out the snow lying at points
// a couple of hundred metres apart over the loaded zones round you and hands it over as a small map; a surface reads its
// own place on it, the map's points blended into each other and its edges wavered, so a snowfall thins out over a
// border instead of stopping at it. Off (dungeons, no map yet): the one amount everywhere (`fallback`, snow_cover).
global uniform vec4 snow_map;              // xy the map's middle (world x, z), z its size in metres, w 1 while in use
global uniform sampler2D snow_map_tex;     // r: the snow lying there at the zone's middle height (0..1); g how much more per
                                           // metre above it, b how much less per metre below it, a that height (m)
                                           // (owner 2026-12-18: snow lines - the tops white, the valleys bare)

float snow_map_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec2 m = mod(i, 289.0);
	float a = fract(sin(dot(m, vec2(127.1, 311.7))) * 43758.5453);
	float b = fract(sin(dot(mod(i + vec2(1.0, 0.0), 289.0), vec2(127.1, 311.7))) * 43758.5453);
	float c = fract(sin(dot(mod(i + vec2(0.0, 1.0), 289.0), vec2(127.1, 311.7))) * 43758.5453);
	float e = fract(sin(dot(mod(i + vec2(1.0, 1.0), 289.0), vec2(127.1, 311.7))) * 43758.5453);
	return mix(mix(a, b, f.x), mix(c, e, f.x), f.y);
}

// SHELTER (owner 2026-12-18: "rain and weather does not go through buildings/roofs"): world/shelter.gd maps the roofs
// round you - for each metre the height of the first thing over the ground (the ground's own where it's open) - and a
// spot well under one is out of the weather: no snow lying there, no rain-wet floor.
global uniform vec4 shelter_map;           // xy the map's middle (world x, z), z its size in metres, w 1 while in use
global uniform sampler2D shelter_tex;      // r: the top of whatever is over each spot (m)

float shelter_at(vec3 wp) {
	if (shelter_map.w <= 0.0) {
		return 0.0;
	}
	vec2 uv = (wp.xz - shelter_map.xy) / shelter_map.z + 0.5;
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) {
		return 0.0;
	}
	float edge = smoothstep(0.0, 0.06, min(min(uv.x, uv.y), min(1.0 - uv.x, 1.0 - uv.y)));   // (fades out at its rim)
	return smoothstep(0.35, 0.9, texture(shelter_tex, uv).r - wp.y) * edge;
}

float snow_at_open(vec3 wp, float fallback) {
	if (snow_map.w <= 0.0) {
		return fallback;
	}
	vec2 uv = (wp.xz - snow_map.xy) / snow_map.z + 0.5;
	uv += (vec2(snow_map_noise(wp.xz * 0.004), snow_map_noise(wp.xz * 0.004 + vec2(41.0, 17.0))) - 0.5) * 0.05;
	vec4 sm = texture(snow_map_tex, clamp(uv, vec2(0.0), vec2(1.0)));
	float dh = wp.y + (snow_map_noise(wp.xz * 0.02) - 0.5) * 14.0 - sm.a;   // (a ragged snow line)
	return clamp(sm.r + (dh > 0.0 ? sm.g * dh : sm.b * dh), 0.0, 1.0);
}

float snow_at(vec3 wp, float fallback) {
	return snow_at_open(wp, fallback) * (1.0 - shelter_at(wp));
}

float cloud_shade(vec3 wp) {
	if (cloud_shadow_map.w <= 0.0) {
		return 1.0;
	}
	vec2 uv = (wp.xz - cloud_shadow_map.xy) / cloud_shadow_map.z + 0.5;
	float edge = 1.0 - smoothstep(0.42, 0.5, max(abs(uv.x - 0.5), abs(uv.y - 0.5)));   // (fades out at the map's edge)
	float t = texture(cloud_shadow_tex, clamp(uv, vec2(0.0), vec2(1.0))).r;
	return mix(1.0, t, cloud_shadow_map.w * edge);
}

#ifdef CLOUD_LIGHT
void light() {
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	vec3 lc = LIGHT_COLOR * ATTENUATION * (LIGHT_IS_DIRECTIONAL ? cloud_k : 1.0);
	float ndv = clamp(dot(NORMAL, VIEW), 1e-4, 1.0);
	vec3 hv = normalize(VIEW + LIGHT);
	float ldh = clamp(dot(LIGHT, hv), 0.0, 1.0);
	float fd90m1 = 2.0 * ldh * ldh * ROUGHNESS - 0.5;
	float fdl = 1.0 + fd90m1 * pow(1.0 - ndl, 5.0);
	float fdv = 1.0 + fd90m1 * pow(1.0 - ndv, 5.0);
	DIFFUSE_LIGHT += ndl * fdl * fdv * lc / PI;
#ifndef CLOUD_NO_SPECULAR
	if (ndl > 0.0) {
		float a = max(ROUGHNESS * ROUGHNESS, 0.002);
		float a2 = a * a;
		float ndh = clamp(dot(NORMAL, hv), 0.0, 1.0);
		float dd = ndh * ndh * (a2 - 1.0) + 1.0;
		float d = a2 / (PI * dd * dd);
		float vis = 0.5 / max(ndl * sqrt(ndv * ndv * (1.0 - a2) + a2) + ndv * sqrt(ndl * ndl * (1.0 - a2) + a2), 1e-5);
		vec3 f0 = mix(vec3(0.16 * cloud_spec * cloud_spec), ALBEDO, METALLIC);
		vec3 f = f0 + (vec3(1.0) - f0) * pow(1.0 - ldh, 5.0);
		SPECULAR_LIGHT += ndl * d * vis * f * lc * SPECULAR_AMOUNT;
	}
#endif
}
#endif
