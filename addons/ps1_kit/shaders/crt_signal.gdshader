shader_type canvas_item;
render_mode unshaded, blend_disabled;
// CRT pass 1 of 5: what the console puts on the cable, one sample every 2 clocks.

#include "crt_common.gdshaderinc"

uniform sampler2D picture : filter_nearest, repeat_disable;
uniform int cable = 2;
uniform float field_phase = 0.0;
uniform bool picture_is_linear = false; // the project uses HDR 2D

vec3 pixel_at(int x, int line, int width) {
	vec3 c = texelFetch(picture, ivec2(clamp(x, 0, width - 1), line), 0).rgb;
	if (picture_is_linear) {
		c = mix(c * 12.92, 1.055 * pow(max(c, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
	}
	return clamp(c, 0.0, 1.0);
}

void fragment() {
	ivec2 size = textureSize(picture, 0);
	int line = int(UV.y * float(size.y));
	int x = int(UV.x * float(size.x));
	vec3 rgb = pixel_at(x, line, size.x); // the DAC holds each pixel until the next
	if (cable == CABLE_RGB) {
		COLOR = vec4(rgb, 1.0);
	} else {
		const vec3 LUMA = vec3(0.299, 0.587, 0.114);
		// The encoder's own chroma filter, a little over 1 MHz.
		vec2 chroma = vec2(0.0);
		float sum = 0.0;
		float clocks_per_pixel = LINE_CLOCKS / float(size.x);
		for (int i = -3; i <= 3; i++) {
			float t = float(i) * clocks_per_pixel / 6.0;
			float w = exp(-0.5 * t * t);
			vec3 c = pixel_at(x + i, line, size.x);
			float y = dot(c, LUMA);
			chroma += w * vec2(0.492 * (c.b - y), 0.877 * (c.r - y));
			sum += w;
		}
		chroma /= sum;
		float phase = TAU * subcarrier(UV.x * LINE_CLOCKS, line, field_phase);
		float luma = dot(rgb, LUMA);
		float carrier = chroma.x * sin(phase) + chroma.y * cos(phase);
		// Composite has one wire for both, which is where all its faults come from.
		COLOR = cable == CABLE_COMPOSITE ? vec4(luma + carrier, 0.0, 0.0, 1.0) : vec4(luma, carrier, 0.0, 1.0);
	}
}
