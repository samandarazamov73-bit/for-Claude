// Direct light: Lambert + GGX, masked by the baked sun visibility.
void light() {
	float nl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	float s = LIGHT_IS_DIRECTIONAL ? v_sun : 1.0;
	vec3 c = LIGHT_COLOR * ATTENUATION * s * nl;
	DIFFUSE_LIGHT += c / PI * (1.0 - METALLIC);
	vec3 h = normalize(LIGHT + VIEW);
	float nh = clamp(dot(NORMAL, h), 0.0, 1.0), vh = clamp(dot(VIEW, h), 0.0, 1.0), nv = max(dot(NORMAL, VIEW), 0.05);
	float al = max(ROUGHNESS * ROUGHNESS, 0.004), a2 = al * al;
	float d = nh * nh * (a2 - 1.0) + 1.0;
	float D = a2 / (PI * d * d);
	float V = 0.5 / (nl * sqrt(nv * nv * (1.0 - a2) + a2) + nv * sqrt(nl * nl * (1.0 - a2) + a2) + 0.0001);
	vec3 f0 = mix(vec3(0.04), ALBEDO, METALLIC);
	vec3 F = f0 + (1.0 - f0) * pow(1.0 - vh, 5.0);
	SPECULAR_LIGHT += min(c * D * V * F, vec3(24.0)) * SPECULAR_AMOUNT;
}
