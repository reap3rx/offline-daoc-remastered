shader_type spatial;
// The new trees' leaf cards (TreeSwap): the original trees' own leaf pictures, cut out, lit as a rounded canopy (the
// cards' normals point out from the crown's centre), a little light through them, swaying with the wind.
render_mode cull_disabled, specular_disabled, depth_draw_opaque;
#include "res://game/cloud_shade.gdshaderinc"
#include "res://game/tree_wind.gdshaderinc"
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 tint = vec3(1.0);
uniform float height = 25.0;
uniform float brightness = 1.75;
uniform float alpha_cut = 0.45;
uniform float translucency = 0.3;
uniform float sat = 1.0;
global uniform vec3 tree_eye;          // (the camera, set by Foliage each frame: the same in the shadow pass)
uniform float fade_start = 0.0;
uniform float fade_end = 0.0;
// the seasons (SkySystem, owner 2026-11-29): a broadleaf's leaves turn red and gold in autumn and fall in winter;
// snow settles on the top of every crown
global uniform vec4 season_leaf;
global uniform float season_bare;
global uniform float snow_cover;
uniform float deciduous = 0.0;
// (owner 2026-12-18) a pine with a frosted twin (TreeSwap.SNOW_TWIN) wears the twin's leaf picture as snow lies on it:
// each tree by itself (its own threshold), the same as its far card
uniform sampler2D snow_leaf_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool has_snow_leaf = false;
varying float snow_k;
varying float fade_t;
varying vec3 leaf_w;
void vertex() {
	vec3 at = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	// trees: their hand-over (TreeSwap.Driver, per instance); bushes (Foliage): by distance, dissolving out at its reach
	fade_t = fade_end > 0.0 ? smoothstep(fade_start, fade_end, distance(at, tree_eye)) : INSTANCE_CUSTOM.y;
	leaf_w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	snow_k = 0.0;
	if (has_snow_leaf && snow_cover > 0.0) {
		float th = 0.18 + 0.34 * fract(sin(dot(floor(at.xz * 0.5), vec2(12.9898, 78.233))) * 43758.5453);
		snow_k = smoothstep(th - 0.06, th + 0.06, snow_at(at, snow_cover));
	}
	VERTEX += tree_sway(VERTEX, at, height, TIME);
	if (fade_t > 0.999) {
		VERTEX = vec3(0.0);       // (wholly the far card: nothing to draw)
	}
	VERTEX += NORMAL * 0.04 * sin(TIME * 3.7 + VERTEX.x * 1.3 + VERTEX.z * 1.7) * (0.3 + wind_strength);   // (flutter)
}
void fragment() {
	if (tree_dither(FRAGCOORD.xy) < fade_t) {
		discard;
	}
	// (clumps of the crown, half a metre or so: which leaves fall first, which turn red and which gold)
	// (owner 2026-12-02: the leaves left in winter "appear too square/blocky ... Perhaps they should be bare?": the clumps
	// are smaller with wavy edges, so the last ones read as bunches of leaves, and deep winter takes them all)
	vec3 q = leaf_w * 1.8;
	q += 0.45 * sin(q.yzx * 2.3 + q.zxy * 1.7);
	float clump = fract(sin(dot(floor(q), vec3(12.9898, 78.233, 37.719))) * 43758.5453);
	if (deciduous > 0.5 && clump < season_bare * 1.06) {
		discard;
	}
	vec4 c = texture(albedo_tex, UV);
	if (snow_k > 0.001) {
		c = mix(c, texture(snow_leaf_tex, UV), snow_k);
	}
	ALBEDO = c.rgb * tint * brightness * COLOR.rgb;    // (COLOR: the crown's own shade, deep leaves darker)
	ALBEDO = mix(vec3(dot(ALBEDO, vec3(0.299, 0.587, 0.114))), ALBEDO, sat);
	if (deciduous > 0.5 && season_leaf.a > 0.0) {
		float l = dot(ALBEDO, vec3(0.299, 0.587, 0.114));
		float v = fract(clump * 7.31);
		vec3 hue = season_leaf.rgb * mix(vec3(1.08, 0.72, 0.7), vec3(0.9, 1.25, 1.1), v);   // redder or more golden
		ALBEDO = mix(ALBEDO, l * hue * 2.1, season_leaf.a * (0.55 + 0.45 * fract(clump * 3.7)));
	}
	if (snow_cover > 0.0) {
		float up = dot(FRONT_FACING ? NORMAL : -NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
		ALBEDO = mix(ALBEDO, vec3(0.88, 0.9, 0.95), snow_at(leaf_w, snow_cover) * (has_snow_leaf ? 0.3 : 0.75) * smoothstep(0.25, 0.75, up));
	}
	ALPHA = cutout(c.a, textureQueryLod(albedo_tex, UV).x, alpha_cut);
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	cloud_k = cloud_shade((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	ROUGHNESS = 1.0;
	BACKLIGHT = ALBEDO * translucency;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;          // (both sides of a card take the crown's light, not a flipped one)
	}
}
void light() {
	float sh = LIGHT_IS_DIRECTIONAL ? mix(0.75, 1.0, ATTENUATION) * cloud_k : ATTENUATION;
	DIFFUSE_LIGHT += sh * LIGHT_COLOR / PI * canopy_shade(NORMAL, LIGHT);
}
