shader_type canvas_item;
render_mode unshaded, blend_disabled;
// CRT pass 6 of 7: the spots of light along each line, added up at each column of the
// window.  The last pass then only has to add up the lines.
//
// Spots differ in height, so each column of a line needs two numbers.  Top half of the
// texture: light at the middle of the line.  Bottom half: how fast it falls off above and
// below, as if by a single Gaussian.

#include "crt_common.gdshaderinc"
#include "crt_tube.gdshaderinc"

uniform sampler2D current : filter_nearest, repeat_disable;

uniform float spot = 0.45;          // width (sigma) of a faint spot, in lines
uniform float spot_growth = 0.45;   // added at full current, in lines
uniform int reach = 4;              // samples to add up on each side

void vertex() {
	load = mean_load();
}

void fragment() {
	ivec2 size = textureSize(current, 0);
	int row = int(UV.y * float(size.y * 2));
	int line = row % size.y;
	float across = (UV.x * window_size.x - picture_rect.x) / picture_rect.z * 2.0 - 1.0;
	float x_at = (across * line_stretch(across, line_height(line, size.y)) / swelling()) * 0.5 + 0.5;

	float pitch = picture_rect.z / float(size.x) / picture_rect.w * float(size.y); // of samples, in lines
	float at = x_at * float(size.x) - 0.5;
	int first = int(floor(at)) - (reach - 1);
	// The spots are widened by one screen pixel, so nothing aliases.
	float lines_per_pixel = float(size.y) / picture_rect.w;
	float base = spot * spot + lines_per_pixel * lines_per_pixel / 12.0;
	// With under about 3 pixels to a line, gaps between fine lines would beat against the
	// pixels, so the lines are made to merge instead.
	float merged = 0.2 * smoothstep(0.2, 0.45, lines_per_pixel);
	vec3 growth = spot_growth * pow(GUN_CURRENT, vec3(0.375));
	growth *= growth;
	vec3 middle = vec3(1e-6); // in the dark, the falloff of a faint spot
	vec3 beside = vec3(1e-6 * exp(-0.5 * FALLOFF_AT * FALLOFF_AT / max(base, merged)));
	for (int i = 0; i < reach * 2; i++) {
		int x = first + i;
		if (x < 0 || x >= size.x) {
			continue;
		}
		float dx = (float(x) - at) * pitch;
		vec3 amount = texelFetch(current, ivec2(x, line), 0).rgb;
		// Spot diameter goes as current^(3/8), for each gun on its own.
		vec3 variance = base + growth * sqrt(amount * sqrt(amount));
		vec3 tall = max(variance, vec3(merged));
		// Dividing by the area keeps the energy: a wider spot is not a brighter one.
		vec3 light_here = amount * exp(-0.5 * dx * dx / variance) / sqrt(variance * tall);
		middle += light_here;
		beside += light_here * exp(-0.5 * FALLOFF_AT * FALLOFF_AT / tall);
	}
	COLOR = vec4(row < size.y ? middle * pitch / TAU : log(middle / beside) / (FALLOFF_AT * FALLOFF_AT), 1.0);
}
