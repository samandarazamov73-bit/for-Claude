shader_type sky;
uniform sampler2D pano : source_color, filter_linear, repeat_enable, hint_default_black;
uniform float yaw = 0.0;
uniform float night = 0.0;
uniform float energy = 1.0;
void sky() {
	vec3 d = EYEDIR; d.y = max(d.y, 0.002);
	vec2 u = vec2(atan(d.x, -d.z) / TAU + 0.5 + yaw, acos(clamp(d.y, -1.0, 1.0)) / PI);
	vec3 c = min(textureLod(pano, u, 0.0).rgb, vec3(7.0)) * energy;
	float l = dot(c, vec3(0.25, 0.6, 0.15)); c = mix(vec3(l), c, 0.86);
	vec3 haze = vec3(0.66, 0.66, 0.66) * energy; c = mix(c, haze, exp(-max(EYEDIR.y, 0.0) * 14.0) * 0.55);
	if (EYEDIR.y < 0.0) c = mix(c, vec3(0.16, 0.17, 0.18), smoothstep(0.0, -0.25, EYEDIR.y) * 0.85);      // city below, seen by downward reflections
	COLOR = mix(c, vec3(0.010, 0.014, 0.028) + vec3(0.06, 0.035, 0.018) * exp(-abs(EYEDIR.y) * 7.0), night);
}
