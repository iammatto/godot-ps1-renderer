shader_type canvas_item;
render_mode unshaded, blend_disabled;
// CRT pass 1 of 7: the console's picture, one sample every 2 clocks of each line.

#include "crt_common.gdshaderinc"

uniform sampler2D picture : filter_nearest, repeat_disable;
uniform bool picture_is_linear = false; // the project uses HDR 2D
uniform int lines = 240;

// Each pixel is held until the next.  A picture drawn finer than the console's is
// averaged, because a television takes 240 lines.
void fragment() {
	ivec2 size = textureSize(picture, 0);
	vec2 scale = vec2(size) / vec2(line_clocks, float(lines));
	int rows = clamp(int(ceil(scale.y - 0.01)), 1, 12);
	int columns = clamp(int(ceil(scale.x * 2.0 - 0.01)), 1, 4); // a sample is 2 clocks
	vec2 corner = vec2(UV.x * line_clocks - 1.0, floor(UV.y * float(lines)));
	vec3 sum = vec3(0.0);
	for (int j = 0; j < rows; j++) {
		for (int i = 0; i < columns; i++) {
			vec2 at = corner + (vec2(ivec2(i, j)) + 0.5) / vec2(ivec2(columns, rows)) * vec2(2.0, 1.0);
			sum += texelFetch(picture, clamp(ivec2(floor(at * scale)), ivec2(0), size - 1), 0).rgb;
		}
	}
	vec3 c = sum / float(rows * columns);
	if (picture_is_linear) {
		c = mix(c * 12.92, 1.055 * pow(max(c, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
	}
	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
