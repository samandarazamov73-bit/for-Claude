// Detailed pedestrians. Same instance data as person.gdshader, plus the walk phase in the instance colour; the poses come from baked frames.
// rows of anim_tex: positions (walk, run, standing), then normals in the same order
shader_type spatial;
render_mode cull_back;
#include "city_common.gdshaderinc"
#include "city_sunlight.gdshaderinc"
#include "palette.gdshaderinc"
uniform sampler2D colour_tex : source_color, filter_linear_mipmap;
uniform sampler2D mask_tex : filter_linear_mipmap;      // top, trousers, cloth shade / 3
uniform sampler2D anim_tex : filter_nearest, repeat_disable;
uniform vec2 stride = vec2(1.5, 3.3);                   // metres per cycle, walking and running
uniform vec2 frames = vec2(16.0, 10.0);
uniform float suit = 0.0;
varying vec3 wpos; varying vec3 wnrm; varying flat vec3 top; varying flat vec3 legs; varying flat vec2 tint;
void vertex() {
	vec4 ic = INSTANCE_CUSTOM; float age = mod(city_time - ic.x + 64.0, 64.0), t = min(age, ic.w); int look = int(ic.z + 0.5), id = int(UV2.x + 0.5);
	bool run = ic.y > 2.3; float n = run ? frames.y : frames.x, f = fract(COLOR.r + ic.y * t / (run ? stride.y : stride.x)) * n; int a = int(f) % int(n), b = (a + 1) % int(n), o = run ? int(frames.x) : 0, rows = int(frames.x + frames.y) + 1; f = fract(f);
	if (ic.y < 0.05 || age > ic.w + 0.35) { a = rows - 1; b = a; o = 0; }
	VERTEX = mix(texelFetch(anim_tex, ivec2(id, o + a), 0).xyz, texelFetch(anim_tex, ivec2(id, o + b), 0).xyz, f);
	NORMAL = normalize(mix(texelFetch(anim_tex, ivec2(id, rows + o + a), 0).xyz, texelFetch(anim_tex, ivec2(id, rows + o + b), 0).xyz, f));
	if (a == b) VERTEX.x += sin(city_time * 0.5 + float(look)) * 0.010 * VERTEX.y;
	VERTEX.z -= ic.y * t / length(MODEL_MATRIX[2].xyz);
	int h = (look * 7) % 32; top = suit > 0.5 ? CLOTH[(look >> 5) & 7] : PAINT[12 + h % 12]; legs = suit > 0.5 ? top : CLOTH[(look >> 5) & 7];
	tint = vec2(h < 9 ? 0.0 : 1.0, h < 9 || (h & 1) == 1 ? 0.0 : 1.0); if (suit > 0.5) tint = vec2(tint.x);
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wnrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
}
void fragment() {
	vec3 n = normalize(wnrm); vec3 L = city_light(wpos, n); vec3 c = decode(texture(colour_tex, UV).rgb), m = texture(mask_tex, UV).rgb; float s = m.b * 3.0;
	c = mix(c, top * s, m.r * tint.x); c = mix(c, legs * s, m.g * tint.y);
	ALBEDO = encode(c); ROUGHNESS = 0.85; SPECULAR = 0.25; EMISSION = encode(c * night_glow(wpos)); AO = L.y; AO_LIGHT_AFFECT = 0.0; v_sun = L.x;
}
