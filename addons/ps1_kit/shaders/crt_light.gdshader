shader_type canvas_item;
render_mode unshaded, blend_disabled;
// CRT pass 3 of 5: the light of each small patch of screen, for the glow.

#include "crt_common.gdshaderinc"

uniform sampler2D volts : filter_nearest, repeat_disable;
uniform int cell_width = 4;

void fragment() {
	ivec2 size = textureSize(volts, 0);
	ivec2 cell = ivec2(cell_width, 2);
	ivec2 at = ivec2(UV * vec2(size / cell)) * cell;
	vec3 sum = vec3(0.0);
	for (int y = 0; y < cell.y; y++) {
		for (int x = 0; x < cell.x; x++) {
			sum += gun(texelFetch(volts, min(at + ivec2(x, y), size - 1), 0).rgb);
		}
	}
	COLOR = vec4(sum / float(cell.x * cell.y), 1.0);
}
