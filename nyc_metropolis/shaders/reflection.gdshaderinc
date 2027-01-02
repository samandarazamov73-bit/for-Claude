// What a window sees: the real sky panorama above, the neighbouring blocks below the (approximate) skyline.
uniform sampler2D pano : source_color, filter_linear, repeat_enable, hint_default_black;
uniform float yaw = 0.0;
uniform vec3 to_sun = vec3(-0.77, 0.41, 0.48);

vec3 sky_seen(vec3 d) {
	d.y = max(d.y, 0.004);
	vec3 c = min(textureLod(pano, vec2(atan(d.x, -d.z) / TAU + 0.5 + yaw, acos(clamp(d.y, -1.0, 1.0)) / PI), 0.0).rgb, vec3(4.0));
	c = mix(vec3(dot(c, vec3(0.25, 0.6, 0.15))), c, 0.9);
	c = mix(c, vec3(0.60, 0.61, 0.62), exp(-d.y * 11.0) * 0.6);
	return mix(c, vec3(0.03, 0.042, 0.075), city_night);
}
// p = point on the glass, r = mirrored ray, px = footprint in metres
vec3 city_seen(vec3 p, vec3 r, float px) {
	vec3 sky = sky_seen(r);
	float hit = 0.0, hd = 0.0;
	for (int i = 1; i <= 4; i++) {
		float t = float(i * i) * 16.0 + 6.0; vec3 q = p + r * t;
		vec2 uv = (q.xz - far_rect.xy) * far_rect.zw;
		float h = textureLod(sun_far, clamp(uv, 0.0, 1.0), 0.0).g - 2.6;
		h *= 0.55 + 1.7 * hash21(floor(q.xz / 41.0));                          // single towers stand out of the averaged height
		float k = smoothstep(-5.0, 5.0, h + 2.6 - q.y); if (k > hit) { hit = k; hd = t; }
	}
	hit = max(hit, smoothstep(0.02, -0.06, r.y));
	if (hit < 0.01) return sky;
	hd = r.y < -0.01 ? min(max(hd, 30.0), (p.y - 2.6) / -r.y) : max(hd, 20.0);
	vec3 q = p + r * hd; vec2 side = normalize(vec2(-r.z, r.x) + 0.0001); vec2 w = vec2(dot(q.xz, side) / 3.4, q.y / 3.8);
	float blk = hash21(floor(vec2(w.x / 9.0, hd * 0.02)) + 3.0);
	vec2 g = smoothstep(vec2(0.18), vec2(0.34), abs(fract(w) - 0.5)); float wall = mix(max(g.x, g.y), 0.55, smoothstep(0.4, 2.2, px));
	float lit = smoothstep(-0.25, 0.55, dot(normalize(-r.xz + 0.0001), normalize(to_sun.xz))) * smoothstep(0.0, 60.0, q.y + 12.0 * blk);
	vec3 c = mix(vec3(0.035, 0.042, 0.052), mix(vec3(0.13, 0.145, 0.17), vec3(0.46, 0.35, 0.24), lit) * mix(0.45, 1.25, blk), mix(0.55, wall, 0.5));
	return mix(sky, mix(c, vec3(0.05, 0.035, 0.02), city_night), hit);
}
