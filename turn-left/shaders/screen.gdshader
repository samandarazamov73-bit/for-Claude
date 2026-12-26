shader_type canvas_item;
// Дешёвая «оптика» поверх кадра: зерно, виньетка, пульс страха. Экран не читает, поэтому почти бесплатна.
uniform float vignette = 0.55;
uniform float grain = 0.055;
uniform vec4 pulse : source_color = vec4(0.25, 0.0, 0.0, 0.0);
uniform float eyelids = 0.0; // 0 открыты, 1 закрыты

float h(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }

void fragment() {
	vec2 c = UV - 0.5;
	float v = smoothstep(0.28, 0.86, length(c * vec2(1.0, 0.92)));
	float g = h(floor(FRAGCOORD.xy * 0.66) + fract(TIME * 7.13) * 91.7) - 0.5;
	// сначала затемнение по краям, зерно — поверх, со своей малой прозрачностью
	float av = clamp(v * (vignette + pulse.a), 0.0, 1.0);
	vec3 cv = pulse.rgb * clamp(pulse.a * 2.0, 0.0, 1.0);
	float ag = abs(g) * grain;
	float a = av + ag * (1.0 - av);
	vec3 col = (cv * av + vec3(step(0.0, g)) * ag * (1.0 - av)) / max(a, 0.0001);
	float lid = smoothstep(0.0, 0.06, abs(c.y) * (1.0 + 0.35 * cos(c.x * 3.14)) - (0.56 - eyelids * 0.62));
	COLOR = vec4(mix(col, vec3(0.0), lid), max(a, lid * step(0.001, eyelids)));
}
