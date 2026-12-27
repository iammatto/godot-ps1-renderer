shader_type canvas_item;
render_mode unshaded, blend_disabled;
// CRT pass 5 of 7: light that lands somewhere it was not sent.

#include "crt_common.gdshaderinc"

uniform sampler2D light : filter_linear, repeat_disable;
const int TAPS = 128;
// xy: light reflected inside the glass.  zw: electrons that bounced off the mask.
// Fractions of the picture's width and height, all of equal weight.
uniform vec4 taps[TAPS];
uniform float glass_part = 0.02;
uniform float electron_part = 0.03;

vec3 fetch(vec2 uv) {
	vec2 inside = step(vec2(0.0), uv) * step(uv, vec2(1.0)); // nothing shines from outside
	return textureLod(light, uv, 0.0).rgb * inside.x * inside.y;
}

void fragment() {
	vec3 glass = vec3(0.0);
	vec3 electrons = vec3(0.0);
	for (int i = 0; i < TAPS; i++) {
		glass += fetch(UV + taps[i].xy);
		electrons += fetch(UV + taps[i].zw);
	}
	// Glass keeps the light's colour.  Stray electrons hit all three phosphors alike, so
	// they lose it, and the hardest driven gun (red) sends out the most of them.
	float current = dot(electrons, GUN_CURRENT) / 3.0;
	COLOR = vec4((glass * glass_part + current / GUN_CURRENT * electron_part) / float(TAPS), 1.0);
}
