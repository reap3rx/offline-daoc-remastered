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

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float layer_weight(int i, vec2 puv) {
	vec4 w = i < 4 ? texture(weights0, puv) : texture(weights1, puv);
	int k = i % 4;
	return k == 0 ? w.r : (k == 1 ? w.g : (k == 2 ? w.b : w.a));
}

void fragment() {
	float dist = length(world_pos - CAMERA_POSITION_WORLD);
	vec3 painted = texture(tile_tex, UV).rgb;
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
			c = mix(c, textureGrad(layer_tex[i], luv, dx * tiles, dy * tiles).rgb, w);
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
	float sc = snow_cover > 0.0 ? snow_at(world_pos, snow_cover) : 0.0;   // (the snow lying here: SkySystem's map)
	if (sc > 0.001) {
		// snow on the flat and gentle ground first, in drifts, the steep slopes last
		float up = dot(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
		vec2 sp = world_pos.xz + 4.0 * vec2(snow_noise(world_pos.xz * 0.05), snow_noise(world_pos.xz * 0.05 + 31.7));
		float n = snow_noise(sp * 0.35) * 0.6 + snow_noise(sp * 1.7) * 0.4;
		float lie = smoothstep(0.55, 0.85, up) * (0.55 + 0.45 * n);
		snowy = smoothstep(1.0 - sc, 1.0 - sc + 0.3, lie * (0.5 + 0.5 * sc) + sc * 0.35);
		ALBEDO = mix(ALBEDO, vec3(0.86, 0.89, 0.94) * (0.92 + 0.08 * n), snowy);
		ROUGHNESS = mix(ROUGHNESS, 0.75, snowy);
		SPECULAR = mix(SPECULAR, 0.35, snowy);
	}
	if (wetness > 0.0 && snowy < 0.99) {
		// darker and a little glossy - not a mirror: the bright storm sky in every grazing patch read as snow
		ALBEDO *= 1.0 - 0.35 * wetness;
		ROUGHNESS = mix(0.95, 0.55, wetness);
		SPECULAR = mix(0.25, 0.32, wetness);
	}
	cloud_k = cloud_shade(world_pos);
	cloud_spec = SPECULAR;
}
