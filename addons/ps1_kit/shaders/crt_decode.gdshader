shader_type canvas_item;
render_mode unshaded, blend_disabled;
// CRT pass 3 of 7: the television turns the cable back into three gun voltages, and the
// guns turn those into beam current.

#include "crt_common.gdshaderinc"

uniform sampler2D cable_signal : filter_nearest, repeat_disable;
uniform int cable = 2;
uniform float field_phase = 0.0;

const int TAPS = 32;
// Weights of the samples around each output, the same for all of them.  x: brightness.
// yz: colour, times the sine and cosine of the subcarrier's turn since the output's moment.
uniform vec4 decoder[TAPS];
uniform float carrier_gain = 0.0; // how much of the subcarrier the brightness filter lets by

void fragment() {
	ivec2 size = textureSize(cable_signal, 0);
	int line = int(UV.y * float(size.y));
	int first = int(floor(UV.x * float(size.x) + 0.75)) - TAPS / 2; // as in _decoder_weights()

	vec3 volts = vec3(0.0);
	vec2 carrier = vec2(0.0);
	for (int i = 0; i < TAPS; i++) {
		vec3 s = texelFetch(cable_signal, ivec2(clamp(first + i, 0, size.x - 1), line), 0).rgb;
		volts += decoder[i].x * s;
		carrier += decoder[i].yz * (cable == CABLE_COMPOSITE ? s.r : s.g);
	}

	if (cable != CABLE_RGB) {
		float phase = TAU * subcarrier(UV.x * line_clocks, line, field_phase);
		vec2 turn = vec2(sin(phase), cos(phase));
		vec2 chroma = vec2(turn.x * carrier.y + turn.y * carrier.x, turn.y * carrier.y - turn.x * carrier.x);
		float y = volts.r;
		if (cable == CABLE_COMPOSITE) {
			// A notch: whatever was taken for colour is removed from the brightness.
			// The console's 1-pixel dither is 3.36 MHz, right beside the 3.58 MHz
			// subcarrier, so it goes too.
			y -= carrier_gain * carrier.y;
		}
		float r = y + chroma.y / 0.877;
		float b = y + chroma.x / 0.492;
		volts = vec3(r, (y - 0.299 * r - 0.114 * b) / 0.587, b);
	}
	COLOR = vec4(gun(volts), 1.0);
}
