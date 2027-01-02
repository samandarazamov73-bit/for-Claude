// Shared lighting for every surface in the city.
// The sun is fixed at golden hour, so its shadows are baked as a height field: a point is lit when it is
// above the shadow height stored for its map position. One texture read gives crisp shadows at any distance.
#include "colorspace.gdshaderinc"
global uniform float city_time;    // seconds, wraps at 3840 (a multiple of the 64 s signal cycle), stops on pause
global uniform float city_night;   // 0 day .. 1 night
global uniform float city_baked;   // 1 while the sun matches the bake
uniform sampler2D sun_near : filter_linear, repeat_disable;
uniform sampler2D sun_far : filter_linear, repeat_disable;
uniform vec4 near_rect = vec4(0.0, 0.0, 1.0, 1.0);   // x0, z0, 1/size
uniform vec4 far_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

varying float v_sun;
varying float v_rough;

// per-vertex surface data: four bytes baked into two floats
vec4 custom_bytes(vec4 c) { vec2 h = floor(c.xy / 256.0); return vec4(c.x - h.x * 256.0, h.x, c.y - h.y * 256.0, h.y) / 255.0; }
float hash21(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
vec3 hash23(vec2 p) { vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973)); q += dot(q, q.yxz + 33.33); return fract((q.xxy + q.yzz) * q.zyx); }

// After dark: lamps and shop windows light the streets from below, the glow of the city fills in the rest.
vec3 night_glow(vec3 p) { float pool = 0.65 + 0.7 * texture(noise_tex, p.xz * 0.011).g; return city_night * (vec3(1.0, 0.74, 0.45) * 0.85 * pool * exp(-max(0.0, p.y - 2.6) / 11.0) + vec3(0.13, 0.14, 0.20)); }

// Ground level is 2.6 m; anything lower (water, hulls, seawalls) is lit like the street above it.
// x = direct sun, y = sky occlusion, z = blurred city height
vec3 city_light(vec3 wp, vec3 wn) {
	vec2 n = length(wn.xz) > 0.01 ? normalize(wn.xz) * (1.0 - smoothstep(0.6, 0.95, abs(wn.y))) : vec2(0.0);
	vec2 a = (wp.xz + n * 2.1 - near_rect.xy) * near_rect.zw;
	vec2 b = (wp.xz + n * 9.0 - far_rect.xy) * far_rect.zw;
	vec2 e = min(a, 1.0 - a);
	float w = step(0.002, min(e.x, e.y));
	float ly = max(wp.y, 3.0);
	vec2 f = textureLod(sun_far, clamp(b, 0.0, 1.0), 0.0).rg;
	float lf = smoothstep(-2.5, 3.0, ly + 2.6 - f.r);
	vec2 o = min(b, 1.0 - b); float inside = smoothstep(0.0, 0.02, min(o.x, o.y));      // beyond the mapped region: open sky
	lf = mix(1.0, lf, inside); f.g = mix(wp.y, f.g, inside);
	float lit = lf; float blur = f.g;
	if (w > 0.0) { lit = smoothstep(-0.55, 0.75, ly + 0.45 - textureLod(sun_near, a, 0.0).r); }
	float cloud = texture(noise_tex, wp.xz * 0.00022 + vec2(city_time * 0.0011, city_time * 0.0004)).g;
	lit *= mix(1.0, 0.72, smoothstep(0.54, 0.74, cloud));
	float h = max(0.0, blur - wp.y);
	float occ = 1.0 / (1.0 + h * 0.040);
	return vec3(mix(1.0, lit, city_baked), mix(0.40, 1.0, occ), blur);
}
