shader_type spatial;
#define CLOUD_LIGHT
#include "res://game/cloud_shade.gdshaderinc"
// Zone ground, two modes:
//  blend (use_splat): the Catacombs-era ground the current client draws. One terrain chunk = one 8192-unit patch:
//    a base texture, then up to 8 layers laid over it in order by their weight maps (pipeline/terrain_splat.py);
//    tiling layers repeat `tiles` times across the whole zone (256 = every 6.4 m, matching the client's pebble and
//    grass scale), the zone colour map spans the whole zone once. Far away it fades to
//    the client's own baked ground (far_tex), as the original's LOD did.
//  painted: one whole-zone colour image (1.65 painted ground or the baked ground) with a tiling grain shaded in.

uniform bool use_splat = false;
uniform sampler2D tile_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;   // painted / far ground
uniform sampler2D detail_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_repeat_m = 3.0;
uniform float detail_strength = 0.45;
uniform float detail_mean = 0.4;
uniform float detail_fade_m = 90.0;

uniform sampler2D base_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float base_tiles = 256.0;
uniform sampler2D layer_tex[8] : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float layer_tiles[8];
uniform float layer_tileable[8];
uniform int layer_count = 0;
uniform sampler2D weights0 : filter_linear, repeat_disable;
uniform sampler2D weights1 : filter_linear, repeat_disable;
uniform vec2 patch_index;              // which patch of the zone this chunk is (column, row)
uniform float patches = 8.0;
uniform float far_fade_m = 260.0;      // blend gives way to the baked ground beyond this distance
global uniform float wetness;          // the remastered rain: darker, glossy ground (sky_system.gd)
// the weather and seasons (WeatherModel, SkySystem, owner 2026-11-29): snow lying on the ground, the grass's colour
global uniform float snow_cover;
global uniform vec4 season_grass;
// SEASONAL BAKED SNOW (owner 2026-12-18: Midgard "following Scandinavian weather ... the snow should be gone and melt
// when the climate says it should"): in the zones of content/weather/seasonal_snow.json the snow painted into the
// ground itself - the splat layers named *snow* and the white of the zone colour map and the far ground - goes with the
// snow lying (snow_at, the same amount the snow overlay below uses): as it melts, the snow layers give way to the
// summer ground (snow_alt_ground, and snow_alt_rock on the steep), the colour map and the far ground to their summer
// versions (<name>_summer.png). Off (seasonal false: other zones, the classic look, SEASONS off): the ground as painted.
uniform bool seasonal = false;
uniform float layer_snow[8];           // 1: a baked snow layer, 2: the zone colour map with a summer version
uniform sampler2D snow_alt_ground : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D snow_alt_rock : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 snow_alt_tiles = vec2(256.0, 64.0);   // (ground, rock) repeats across the zone
uniform vec3 snow_alt_tint = vec3(1.0);
uniform vec3 snow_alt_rock_tint = vec3(0.82, 0.78, 0.72);   // (bare rock darker and warmer: lit grey read as old snow)
uniform sampler2D macro_summer : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tile_summer : source_color, filter_linear_mipmap_anisotropic, repeat_disable;   // the far ground's
uniform bool has_tile_summer = false;
uniform vec2 melt_range = vec2(0.12, 0.7);         // snow lying at which the baked snow is all gone .. all there

// (owner 2026-12-02: the snow came out "too blocky and unnatural looking" - squares on the ground: the hash of a big
// world position lost its precision on the GPU and the noise ran on the grid's axes. Now the cell number is kept small,
// the grid is turned off the world's axes, and the drifts are warped by a broad noise of their own)
float snow_hash(vec2 i) {
	i = mod(i, 289.0);
	return fract(sin(dot(i, vec2(127.1, 311.7))) * 43758.5453);
}

float snow_noise(vec2 p) {
	p = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * p;
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float a = snow_hash(i);
	float b = snow_hash(i + vec2(1.0, 0.0));
	float c = snow_hash(i + vec2(0.0, 1.0));
	float d = snow_hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

varying vec3 world_pos;

// DEEP SNOW (owner 2026-12-18: snow with some volume, "limit how high it builds up so a simple footprint system would
// suffice"): where snow lies deep the ground itself rises a little - at most SNOW_DEPTH_M, less on slopes, unevenly -
// so feet, the bottoms of rocks and the grass sink into it. (The ground's own height, its collision, is unchanged.)
const float SNOW_DEPTH_M = 0.16;
void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (snow_cover > 0.0) {
		float deep = smoothstep(0.35, 0.95, snow_at(world_pos, snow_cover));
		float drift = 0.65 + 0.35 * snow_noise(world_pos.xz * 0.15);
		VERTEX.y += SNOW_DEPTH_M * deep * drift * smoothstep(0.75, 0.95, NORMAL.y);
	}
}

float layer_weight(int i, vec2 puv) {
	vec4 w = i < 4 ? texture(weights0, puv) : texture(weights1, puv);
	int k = i % 4;
	return k == 0 ? w.r : (k == 1 ? w.g : (k == 2 ? w.b : w.a));
}

void fragment() {
	float dist = length(world_pos - CAMERA_POSITION_WORLD);
	vec3 painted = texture(tile_tex, UV).rgb;
	float up = dot(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	float sc = snow_cover > 0.0 ? snow_at(world_pos, snow_cover) : 0.0;   // (the snow lying here: SkySystem's map)
	// the baked snow: 1 all there (winter, as painted) .. 0 gone; melting in patches, the steep sunny slopes first
	float baked = 1.0;
	float rocky = 0.0;
	if (seasonal) {
		float mn = snow_noise(world_pos.xz * 0.025) * 0.65 + snow_noise(world_pos.xz * 0.11 + 7.3) * 0.35;
		baked = smoothstep(melt_range.x, melt_range.y, sc * mix(0.8, 1.0, smoothstep(0.6, 0.9, up)) + (mn - 0.5) * 0.3);
		float rn = snow_noise(world_pos.xz * 0.04 + 23.1);
		rocky = clamp(smoothstep(0.9, 0.65, up) + (rn - 0.55) * 0.9, 0.0, 1.0);
		if (has_tile_summer && baked < 0.999) {
			painted = mix(texture(tile_summer, UV).rgb, painted, baked);
		}
	}
	if (use_splat) {
		vec2 puv = UV * patches - patch_index;         // 0..1 across this patch
		// screen-space UV rates taken once, outside the loop: sampling inside the per-layer branches with implicit
		// derivatives picked wrong mip levels, and the fine pebble textures sparkled as grain (owner, 2026-10-09)
		vec2 dx = dFdx(UV);
		vec2 dy = dFdy(UV);
		vec3 c = textureGrad(base_tex, UV * base_tiles, dx * base_tiles, dy * base_tiles).rgb;
		for (int i = 0; i < 8; i++) {
			if (i >= layer_count) break;
			float w = layer_weight(i, puv);
			if (w <= 0.002) continue;
			float tiles = layer_tileable[i] > 0.5 ? layer_tiles[i] : 1.0;
			vec2 luv = UV * tiles;
			if (layer_tileable[i] <= 0.5) {
				// a whole-zone colour map is sampled once across the zone: kept off its far edge (the samplers
				// repeat, so the zone's border blended in the opposite side - owner 2026-11-05: a white line between
				// Black Mtns. North and South, the top of bmnorth.png being the snow line), at every mip it reads
				vec2 ts = vec2(textureSize(layer_tex[i], 0));
				float lod = max(0.0, log2(max(length(dx * ts), length(dy * ts))));
				vec2 m = exp2(lod + 1.0) / ts;
				luv = clamp(luv, m, 1.0 - m);
			}
			vec3 lc = textureGrad(layer_tex[i], luv, dx * tiles, dy * tiles).rgb;
			if (seasonal && layer_snow[i] > 0.5 && baked < 0.999) {
				vec3 alt;
				if (layer_snow[i] < 1.5) {
					vec3 g = textureGrad(snow_alt_ground, UV * snow_alt_tiles.x, dx * snow_alt_tiles.x, dy * snow_alt_tiles.x).rgb;
					vec3 r = textureGrad(snow_alt_rock, UV * snow_alt_tiles.y, dx * snow_alt_tiles.y, dy * snow_alt_tiles.y).rgb;
					alt = mix(g * snow_alt_tint, r * snow_alt_rock_tint, rocky);
				} else {
					alt = textureGrad(macro_summer, luv, dx, dy).rgb;
				}
				lc = mix(alt, lc, baked);
			}
			c = mix(c, lc, w);
		}
		float far = smoothstep(far_fade_m * 0.6, far_fade_m, dist);
		ALBEDO = mix(c, painted, far);
	} else {
		vec3 d = texture(detail_tex, world_pos.xz / detail_repeat_m).rgb;
		float lum = dot(d, vec3(0.299, 0.587, 0.114)) / max(detail_mean, 0.01);
		float fade = 1.0 - smoothstep(detail_fade_m * 0.4, detail_fade_m, dist);
		ALBEDO = painted * mix(1.0, lum, detail_strength * fade);
	}
	ROUGHNESS = 0.95;
	SPECULAR = 0.25;
	// the season on the grass: green parts drawn toward the season's colour (autumn's straw, winter's dull brown)
	if (season_grass.a > 0.0) {
		float green = smoothstep(1.05, 1.4, ALBEDO.g / max(max(ALBEDO.r, ALBEDO.b), 0.003));   // (a ratio: dark greens count too)
		float l = dot(ALBEDO, vec3(0.299, 0.587, 0.114));
		ALBEDO = mix(ALBEDO, l * season_grass.rgb * 1.5, season_grass.a * green);
	}
	float snowy = 0.0;
	if (sc > 0.001) {
		// snow on the flat and gentle ground first, in drifts, the steep slopes last
		vec2 sp = world_pos.xz + 4.0 * vec2(snow_noise(world_pos.xz * 0.05), snow_noise(world_pos.xz * 0.05 + 31.7));
		float n = snow_noise(sp * 0.35) * 0.6 + snow_noise(sp * 1.7) * 0.4;
		float lie = smoothstep(0.55, 0.85, up) * (0.55 + 0.45 * n);
		snowy = smoothstep(1.0 - sc, 1.0 - sc + 0.3, lie * (0.5 + 0.5 * sc) + sc * 0.35);
		ALBEDO = mix(ALBEDO, vec3(0.86, 0.89, 0.94) * (0.92 + 0.08 * n), snowy);
		ROUGHNESS = mix(ROUGHNESS, 0.75, snowy);
		SPECULAR = mix(SPECULAR, 0.35, snowy);
	}
	float wet = wetness > 0.0 ? wetness * (1.0 - shelter_at(world_pos)) : 0.0;   // (dry under a roof: shelter)
	if (wet > 0.0 && snowy < 0.99) {
		// darker and a little glossy - not a mirror: the bright storm sky in every grazing patch read as snow
		ALBEDO *= 1.0 - 0.35 * wet;
		ROUGHNESS = mix(0.95, 0.55, wet);
		SPECULAR = mix(0.25, 0.32, wet);
	}
	cloud_k = cloud_shade(world_pos);
	cloud_spec = SPECULAR;
}
