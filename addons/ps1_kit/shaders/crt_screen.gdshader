shader_type canvas_item;
render_mode unshaded, blend_disabled;
// CRT pass 5 of 5: beam, phosphor, mask and glass, at the window's resolution.
//
// There is no scanline pattern here.  Each sample of each line is a round spot of
// light, and the lines are only visible if the spots are too small to meet.

#include "crt_common.gdshaderinc"

uniform sampler2D volts : filter_nearest, repeat_disable;
uniform sampler2D light : filter_nearest, repeat_disable;
uniform sampler2D glow : filter_linear, repeat_disable;

uniform vec4 picture_rect = vec4(0.0, 0.0, 1280.0, 960.0); // in window pixels
uniform vec2 window_size = vec2(1280.0, 960.0);
uniform float spot = 0.45;          // width (sigma) of a faint spot, in lines
uniform float spot_growth = 0.45;   // added at full current, in lines
uniform int reach = 4;              // samples to add up on each side
uniform float saturation = 0.15;    // how early blue phosphor tires
uniform float glass_part = 0.02;
uniform float electron_part = 0.03;
uniform float breathing = 0.01;
uniform float curvature = 0.03;
uniform float corner = 0.03;
uniform int mask_type = 1;          // 0 none, 1 aperture grille, 2 slot mask
uniform float mask_strength = 1.0;
uniform float triads = 580.0;
uniform mat3 to_srgb = mat3(1.0);

varying flat float load;            // mean beam current of the frame, 0 to 1

void vertex() {
	ivec2 size = textureSize(light, 0);
	float sum = 0.0;
	for (int y = 0; y < 12; y++) {
		for (int x = 0; x < 16; x++) {
			sum += dot(texelFetch(light, ivec2((vec2(ivec2(x, y)) + 0.5) / vec2(16.0, 12.0) * vec2(size)), 0).rgb, GUN_CURRENT);
		}
	}
	load = sum / 192.0 / dot(GUN_CURRENT, vec3(1.0));
}

// Phosphor light at a point, by adding up the spots around it.
// `lines_per_pixel` widens them by one screen pixel, so nothing aliases.
vec3 beam(vec2 uv, float lines_per_pixel) {
	ivec2 size = textureSize(volts, 0);
	float pitch = picture_rect.z / float(size.x) / picture_rect.w * float(size.y); // of samples, in lines
	vec2 at = uv * vec2(size) - 0.5;
	ivec2 first = ivec2(floor(at)) - ivec2(reach - 1, 1);
	float base = spot * spot + lines_per_pixel * lines_per_pixel / 12.0;
	// With under about 3 pixels to a line, gaps between fine lines would beat against the
	// pixels, so the lines are made to merge instead.
	float merged = 0.2 * smoothstep(0.2, 0.45, lines_per_pixel);
	vec3 growth = spot_growth * pow(GUN_CURRENT, vec3(0.375));
	growth *= growth;
	// Blue tires first; red and green stay close to proportional.
	vec3 tire = saturation * vec3(0.1, 0.2, 1.0);
	vec3 white_peak = 0.399 / sqrt(base + growth);
	vec3 total = vec3(0.0);
	for (int j = 0; j < 4; j++) {
		int line = first.y + j;
		if (line < 0 || line >= size.y) {
			continue;
		}
		float dy = float(line) - at.y;
		vec3 sum = vec3(0.0);
		for (int i = 0; i < reach * 2; i++) {
			int x = first.x + i;
			if (x < 0 || x >= size.x) {
				continue;
			}
			float dx = (float(x) - at.x) * pitch;
			vec3 amount = gun(texelFetch(volts, ivec2(x, line), 0).rgb);
			// Spot diameter goes as current^(3/8), for each gun on its own.
			vec3 variance = base + growth * pow(amount, vec3(0.75));
			// Dividing by the area keeps the energy: a wider spot is not a brighter one.
			vec3 tall = max(variance, vec3(merged));
			sum += amount * exp(-0.5 * (dx * dx / variance + dy * dy / tall)) / sqrt(variance * tall);
		}
		sum *= pitch / TAU;
		total += sum * (1.0 + tire * white_peak) / (1.0 + tire * sum);
	}
	return total;
}

// A row of bars `duty` wide and 1 apart, averaging 1, as a Fourier series.  Detail finer
// than the window's pixels is left out, so it fades to an even grey instead of moire.
// x = value, y = highest value.
vec2 bars(float at, float duty, float per_pixel) {
	vec3 a; // strength of each harmonic
	for (int i = 0; i < 3; i++) {
		float k = float(i + 1);
		a[i] = 2.0 * sin(PI * k * duty) / (PI * k * duty) * (1.0 - smoothstep(0.25, 0.5, k * per_pixel));
	}
	a /= max(a.x - a.y + a.z, 1.0); // never below zero, or clipping would add light
	float sum = 1.0;
	for (int i = 0; i < 3; i++) {
		sum += a[i] * cos(TAU * float(i + 1) * at);
	}
	return vec2(max(sum, 0.0), 1.0 + abs(a.x) + abs(a.y) + abs(a.z));
}

vec3 mask(vec2 uv, vec3 rgb) {
	float at = uv.x * triads;
	float per_pixel = triads / picture_rect.z;
	vec2 r = bars(at - 1.0 / 6.0, 0.26, per_pixel);
	vec2 g = bars(at - 3.0 / 6.0, 0.26, per_pixel);
	vec2 b = bars(at - 5.0 / 6.0, 0.26, per_pixel);
	vec3 m = vec3(r.x, g.x, b.x);
	float peak = r.y;
	if (mask_type == 2) {
		float down = uv.y * triads * picture_rect.w / picture_rect.z;
		vec2 slot = bars(down + 0.5 * mod(floor(at), 2.0), 0.85, per_pixel);
		m *= slot.x;
		peak *= slot.y;
	}
	// The mask must not dim the picture, but this display cannot go above white.  So it
	// is only as deep as the room left above each color allows.
	vec3 room = max(1.0 / max(rgb, vec3(0.001)) - 1.0, vec3(0.0)) / max(peak - 1.0, 0.001);
	return rgb * (1.0 + (m - 1.0) * mask_strength * min(room, vec3(1.0)));
}

void fragment() {
	vec2 p = ((UV * window_size - picture_rect.xy) / picture_rect.zw) * 2.0 - 1.0;
	p *= 1.0 + curvature * p.yx * p.yx;
	vec2 glass_uv = p * 0.5 + 0.5;

	// Edge of the tube.
	vec2 aspect = vec2(picture_rect.z / picture_rect.w, 1.0);
	vec2 q = abs(p) * aspect - aspect + corner * 2.0;
	float outside = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - corner * 2.0;
	float edge = clamp(0.5 - outside * 0.5 * picture_rect.w, 0.0, 1.0);

	if (edge <= 0.0) {
		COLOR = vec4(0.0, 0.0, 0.0, 1.0);
	} else {
		// A bright frame pulls the high voltage down, and slower electrons bend further.
		vec2 uv = (p / (1.0 + breathing * load)) * 0.5 + 0.5;
		vec3 rgb = beam(uv, float(textureSize(volts, 0).y) / picture_rect.w);
		vec3 stray = textureLod(glow, uv, 0.0).rgb;
		rgb = rgb * (1.0 - electron_part) + stray;
		// The set is adjusted so that a white screen is white.
		rgb /= 1.0 - electron_part + glass_part + electron_part * dot(GUN_CURRENT, vec3(1.0)) / 3.0 / GUN_CURRENT;
		if (mask_type != 0) {
			rgb = mask(glass_uv, rgb);
		}
		rgb = clamp(to_srgb * rgb, 0.0, 1.0) * edge;
		rgb = mix(rgb * 12.92, 1.055 * pow(rgb, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), rgb));
		// The glow is a very gentle slope; break up its 8-bit steps.
		float noise = fract(52.9829189 * fract(dot(floor(UV * window_size), vec2(0.06711056, 0.00583715))));
		COLOR = vec4(rgb + (noise - 0.5) / 255.0, 1.0);
	}
}
