shader_type canvas_item;
render_mode unshaded, blend_disabled;
// CRT pass 2 of 7: what the console puts on the cable, one sample every 2 clocks.

#include "crt_common.gdshaderinc"

uniform sampler2D samples : filter_nearest, repeat_disable;
uniform int cable = 2;
uniform float field_phase = 0.0;

// The encoder's own chroma filter, a little over 1 MHz: exp(-t * t / 72) every 4 clocks,
// adding up to 1.
const float CHROMA[6] = { 0.266012, 0.213006, 0.109361, 0.036001, 0.007599, 0.001028 };

void fragment() {
	ivec2 size = textureSize(samples, 0);
	ivec2 at = ivec2(UV * vec2(size));
	vec3 rgb = texelFetch(samples, at, 0).rgb;
	if (cable == CABLE_RGB) {
		COLOR = vec4(rgb, 1.0);
	} else {
		const vec3 LUMA = vec3(0.299, 0.587, 0.114);
		vec3 soft = rgb * CHROMA[0];
		for (int i = 1; i <= 5; i++) {
			soft += CHROMA[i] * (texelFetch(samples, ivec2(max(at.x - i * 2, 0), at.y), 0).rgb
					+ texelFetch(samples, ivec2(min(at.x + i * 2, size.x - 1), at.y), 0).rgb);
		}
		vec2 chroma = vec2(0.492, 0.877) * (soft.br - dot(soft, LUMA));
		float phase = TAU * subcarrier(UV.x * line_clocks, at.y, field_phase);
		float luma = dot(rgb, LUMA);
		float carrier = chroma.x * sin(phase) + chroma.y * cos(phase);
		// Composite has one wire for both, which is where all its faults come from.
		COLOR = cable == CABLE_COMPOSITE ? vec4(luma + carrier, 0.0, 0.0, 1.0) : vec4(luma, carrier, 0.0, 1.0);
	}
}
