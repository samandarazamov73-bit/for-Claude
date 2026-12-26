shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
// Мокрая кора. LOD переключается по экземпляру целиком (без discard — ранний тест глубины остаётся рабочим).
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arm_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(0.8, 0.78, 0.76);
uniform float near_cut = -1.0;
uniform float far_cut = 40.0;
uniform float wet = 0.55;
uniform vec2 uv_scale = vec2(1.0);
global uniform vec3 viewer_pos;
varying float v_ao;
varying float v_t;

void vertex() {
	float d = distance(MODEL_MATRIX[3].xz, viewer_pos.xz);
	if (d > far_cut || d <= near_cut) { VERTEX = vec3(0.0); }
	v_ao = COLOR.g;
	v_t = mix(0.72, 1.15, INSTANCE_CUSTOM.y);
	UV = UV * uv_scale;
}

void fragment() {
	vec3 arm = texture(arm_tex, UV).rgb;
	ALBEDO = texture(albedo_tex, UV).rgb * tint * v_t * mix(1.0, 0.68, wet);
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = 1.25;
	ROUGHNESS = clamp(arm.g - wet * 0.38, 0.22, 1.0);
	SPECULAR = 0.5;
	AO = arm.r * mix(0.5, 1.0, v_ao);
}
