shader_type canvas_item;
render_mode unshaded, blend_disabled;
// CRT pass 2 of 5: the television turns the cable back into three gun voltages.

#include "crt_common.gdshaderinc"

uniform sampler2D cable_signal : filter_nearest, repeat_disable;
uniform int cable = 2;
uniform float field_phase = 0.0;

const int REACH = 16;

// Gaussian low-pass that is 3 dB down at `mhz`; returns its width in clocks.
float filter_width(float mhz) {
	return 0.1325 / mhz * MHZ;
}

void fragment() {
	ivec2 size = textureSize(cable_signal, 0);
	int line = int(UV.y * float(size.y));
	float here = UV.x * LINE_CLOCKS;
	float step_clocks = LINE_CLOCKS / float(size.x);
	int first = int(floor(here / step_clocks + 0.5)) - REACH;

	float luma_width = filter_width(cable == CABLE_RGB ? 6.0 : (cable == CABLE_SVIDEO ? 5.0 : 4.2));
	float chroma_width = filter_width(0.6);

	vec3 sharp = vec3(0.0);
	float sharp_sum = 0.0;
	float carrier_gain = 0.0; // how much of the subcarrier the luma filter lets by
	vec2 chroma = vec2(0.0);
	float chroma_sum = 0.0;
	for (int i = 0; i < REACH * 2; i++) {
		int x = first + i;
		float clock = (float(x) + 0.5) * step_clocks;
		float t = clock - here;
		vec3 s = texelFetch(cable_signal, ivec2(clamp(x, 0, size.x - 1), line), 0).rgb;
		float w = exp(-0.5 * t * t / (luma_width * luma_width));
		sharp += w * s;
		sharp_sum += w;
		carrier_gain += w * cos(TAU * t / SUBCARRIER);
		float phase = TAU * subcarrier(clock, line, field_phase);
		w = exp(-0.5 * t * t / (chroma_width * chroma_width));
		chroma += w * 2.0 * (cable == CABLE_COMPOSITE ? s.r : s.g) * vec2(sin(phase), cos(phase));
		chroma_sum += w;
	}
	sharp /= sharp_sum;
	chroma /= chroma_sum;

	if (cable == CABLE_RGB) {
		COLOR = vec4(sharp, 1.0);
	} else {
		float y = sharp.r;
		if (cable == CABLE_COMPOSITE) {
			// A notch: whatever was taken for colour is removed from the brightness.
			// The console's 1-pixel dither is 3.36 MHz, right beside the 3.58 MHz
			// subcarrier, so it goes too.
			float phase = TAU * subcarrier(here, line, field_phase);
			y -= carrier_gain / sharp_sum * dot(chroma, vec2(sin(phase), cos(phase)));
		}
		float r = y + chroma.y / 0.877;
		float b = y + chroma.x / 0.492;
		COLOR = vec4(r, (y - 0.299 * r - 0.114 * b) / 0.587, b, 1.0);
	}
}
