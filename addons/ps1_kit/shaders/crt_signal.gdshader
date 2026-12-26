shader_type canvas_item;
render_mode unshaded, blend_disabled;
// CRT pass 1 of 5: what the console puts on the cable, one sample every 2 clocks.

#include "crt_common.gdshaderinc"

uniform sampler2D picture : filter_nearest, repeat_disable;
uniform int cable = 2;
uniform float field_phase = 0.0;
uniform bool picture_is_linear = false; // the project uses HDR 2D

uniform int lines = 240;

// The picture at a moment of a line.  Each pixel is held until the next.  A picture
// drawn finer than the console's is averaged, because a television takes 240 lines.
vec3 picture_at(float clock, int line) {
	ivec2 size = textureSize(picture, 0);
	vec2 scale = vec2(size) / vec2(line_clocks, float(lines));
	int rows = clamp(int(ceil(scale.y - 0.01)), 1, 12);
	int columns = clamp(int(ceil(scale.x * 2.0 - 0.01)), 1, 4); // a sample is 2 clocks
	vec3 sum = vec3(0.0);
	for (int j = 0; j < rows; j++) {
		for (int i = 0; i < columns; i++) {
			vec2 at = vec2(clock - 1.0 + (float(i) + 0.5) / float(columns) * 2.0,
					float(line) + (float(j) + 0.5) / float(rows));
			sum += texelFetch(picture, clamp(ivec2(floor(at * scale)), ivec2(0), size - 1), 0).rgb;
		}
	}
	vec3 c = sum / float(rows * columns);
	if (picture_is_linear) {
		c = mix(c * 12.92, 1.055 * pow(max(c, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
	}
	return clamp(c, 0.0, 1.0);
}

void fragment() {
	int line = int(UV.y * float(lines));
	float clock = UV.x * line_clocks;
	vec3 rgb = picture_at(clock, line);
	if (cable == CABLE_RGB) {
		COLOR = vec4(rgb, 1.0);
	} else {
		const vec3 LUMA = vec3(0.299, 0.587, 0.114);
		// The encoder's own chroma filter, a little over 1 MHz.
		vec2 chroma = vec2(0.0);
		float sum = 0.0;
		for (int i = -5; i <= 5; i++) {
			float t = float(i) * 4.0;
			float w = exp(-0.5 * t * t / 36.0);
			vec3 c = picture_at(clock + t, line);
			float y = dot(c, LUMA);
			chroma += w * vec2(0.492 * (c.b - y), 0.877 * (c.r - y));
			sum += w;
		}
		chroma /= sum;
		float phase = TAU * subcarrier(clock, line, field_phase);
		float luma = dot(rgb, LUMA);
		float carrier = chroma.x * sin(phase) + chroma.y * cos(phase);
		// Composite has one wire for both, which is where all its faults come from.
		COLOR = cable == CABLE_COMPOSITE ? vec4(luma + carrier, 0.0, 0.0, 1.0) : vec4(luma, carrier, 0.0, 1.0);
	}
}
