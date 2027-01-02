// The Compatibility renderer hands out colour textures undecoded and converts ALBEDO and EMISSION from sRGB itself.
// These shaders work in linear light everywhere: decode() on texture reads, encode() on results.
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
vec3 decode(vec3 c) { return c * (c * (c * 0.305306011 + 0.682171111) + 0.012522878); }
vec3 encode(vec3 c) { c = max(c, vec3(0.0)); return mix(1.055 * pow(c + 0.000001, vec3(0.416667)) - 0.055, c * 12.92, lessThan(c, vec3(0.0031308))); }
#else
vec3 decode(vec3 c) { return c; }
vec3 encode(vec3 c) { return c; }
#endif
