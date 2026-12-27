shader_type canvas_item;
render_mode unshaded, blend_disabled;
// CRT pass 7 of 7: lines, phosphor, mask and glass, at the window's resolution.
//
// There is no scanline pattern here.  Each sample of each line is a round spot of
// light, and the lines are only visible if the spots are too small to meet.

#include "crt_common.gdshaderinc"
#include "crt_tube.gdshaderinc"

uniform sampler2D beam : filter_linear, repeat_disable;
uniform sampler2D glow : filter_linear, repeat_disable;

uniform float spot = 0.45;          // width (sigma) of a faint spot, in lines
uniform float spot_growth = 0.45;   // added at full current, in lines
uniform float saturation = 0.15;    // how early blue phosphor tires
uniform float glass_part = 0.02;
uniform float electron_part = 0.03;
uniform float corner = 0.03;
uniform int mask_type = 1;          // 0 none, 1 aperture grille, 2 slot mask
uniform float mask_strength = 1.0;
uniform float triads = 580.0;
uniform mat3 to_srgb = mat3(1.0);

varying flat vec3 white_peak;       // light in the middle of a full white line
varying flat vec4 stripes;          // see bar_strengths()
varying flat vec4 slots;

// A row of bars `duty` wide and 1 apart, averaging 1, as a Fourier series.  Detail finer
// than the window's pixels is left out, so it fades to an even grey instead of moire.
// xyz = strength of each harmonic, w = highest value.
vec4 bar_strengths(float duty, float per_pixel) {
	vec3 k = vec3(1.0, 2.0, 3.0);
	vec3 a = 2.0 * sin(PI * k * duty) / (PI * k * duty) * (1.0 - smoothstep(vec3(0.25), vec3(0.5), k * per_pixel));
	a /= max(a.x - a.y + a.z, 1.0); // never below zero, or clipping would add light
	return vec4(a, 1.0 + abs(a.x) + abs(a.y) + abs(a.z));
}

void vertex() {
	load = mean_load();
	float lines_per_pixel = float(textureSize(beam, 0).y / 2) / picture_rect.w;
	vec3 growth = spot_growth * pow(GUN_CURRENT, vec3(0.375));
	white_peak = 0.399 / sqrt(spot * spot + lines_per_pixel * lines_per_pixel / 12.0 + growth * growth);
	stripes = bar_strengths(0.26, triads / picture_rect.z);
	slots = bar_strengths(0.85, triads / picture_rect.z);
}

// Phosphor light at a point of the glass, by adding up the lines around it.
// `screen_x` is the same point across the window, -1 to 1 over the picture.
vec3 phosphor(vec2 p, float screen_x) {
	int lines = textureSize(beam, 0).y / 2;
	float at = (p.y / swelling() * 0.5 + 0.5) * float(lines) - 0.5;
	int first = int(floor(at)) - 1;
	// Blue tires first; red and green stay close to proportional.
	vec3 tire = saturation * vec3(0.1, 0.2, 1.0);
	vec3 total = vec3(0.0);
	for (int j = 0; j < 4; j++) {
		int line = first + j;
		if (line < 0 || line >= lines) {
			continue;
		}
		// The column where this line passes through the same place on the glass.  Only a
		// bulging screen makes it differ from our own, by a fraction of a pixel.
		float column = p.x / line_stretch(screen_x, line_height(line, lines));
		vec2 uv = vec2((picture_rect.x + (column * 0.5 + 0.5) * picture_rect.z) / window_size.x,
				(float(line) + 0.5) / float(lines) * 0.5);
		float dy = float(line) - at;
		vec3 sum = textureLod(beam, uv, 0.0).rgb * exp(-dy * dy * textureLod(beam, uv + vec2(0.0, 0.5), 0.0).rgb);
		total += sum * (1.0 + tire * white_peak) / (1.0 + tire * sum);
	}
	return total;
}

vec3 bars(vec3 at, vec3 strength) {
	vec3 c = cos(TAU * at); // the harmonics follow from the first
	return max(1.0 + c * (strength.x - 3.0 * strength.z + c * (2.0 * strength.y + c * 4.0 * strength.z)) - strength.y, vec3(0.0));
}

vec3 mask(vec2 uv, vec3 rgb) {
	float at = uv.x * triads;
	vec3 m = bars(at - vec3(1.0, 3.0, 5.0) / 6.0, stripes.xyz);
	float peak = stripes.w;
	if (mask_type == 2) {
		float down = uv.y * triads * picture_rect.w / picture_rect.z;
		m *= bars(vec3(down + 0.5 * mod(floor(at), 2.0)), slots.xyz).x;
		peak *= slots.w;
	}
	// The mask must not dim the picture, but this display cannot go above white.  So it
	// is only as deep as the room left above each color allows.
	vec3 room = max(1.0 / max(rgb, vec3(0.001)) - 1.0, vec3(0.0)) / max(peak - 1.0, 0.001);
	return rgb * (1.0 + (m - 1.0) * mask_strength * min(room, vec3(1.0)));
}

void fragment() {
	vec2 p = ((UV * window_size - picture_rect.xy) / picture_rect.zw) * 2.0 - 1.0;
	float screen_x = p.x;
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
		vec2 uv = (p / swelling()) * 0.5 + 0.5;
		vec3 rgb = phosphor(p, screen_x);
		vec3 stray = textureLod(glow, uv, 0.0).rgb;
		rgb = rgb * (1.0 - electron_part) + stray;
		// The set is adjusted so that a white screen is white.
		rgb /= 1.0 - electron_part + glass_part + electron_part * dot(GUN_CURRENT, vec3(1.0)) / 3.0 / GUN_CURRENT;
		if (mask_type != 0 && stripes.x > 0.0) {
			rgb = mask(glass_uv, rgb);
		}
		rgb = clamp(to_srgb * rgb, 0.0, 1.0) * edge;
		rgb = mix(rgb * 12.92, 1.055 * pow(rgb, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), rgb));
		// The glow is a very gentle slope; break up its 8-bit steps.
		float noise = fract(52.9829189 * fract(dot(floor(UV * window_size), vec2(0.06711056, 0.00583715))));
		COLOR = vec4(rgb + (noise - 0.5) / 255.0, 1.0);
	}
}
