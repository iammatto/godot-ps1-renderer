// Where the beam lands on the screen.  Shared by the last two CRT passes, which must agree.

uniform sampler2D light : filter_nearest, repeat_disable;
uniform vec4 picture_rect = vec4(0.0, 0.0, 1280.0, 960.0); // in window pixels
uniform vec2 window_size = vec2(1280.0, 960.0);
uniform float breathing = 0.01;
uniform float curvature = 0.03;

const float FALLOFF_AT = 1.0;       // distance from a line, in lines, where its falloff is measured

varying flat float load;            // mean beam current of the frame, 0 to 1

float mean_load() {
	ivec2 size = textureSize(light, 0);
	float sum = 0.0;
	for (int y = 0; y < 12; y++) {
		for (int x = 0; x < 16; x++) {
			sum += dot(texelFetch(light, ivec2((vec2(ivec2(x, y)) + 0.5) / vec2(16.0, 12.0) * vec2(size)), 0).rgb, GUN_CURRENT);
		}
	}
	return sum / 192.0 / dot(GUN_CURRENT, vec3(1.0));
}

// A bright frame pulls the high voltage down, and slower electrons bend further.
float swelling() {
	return 1.0 + breathing * load;
}

// Height of a line on the glass, -1 to 1.
float line_height(int line, int lines) {
	return ((float(line) + 0.5) / float(lines) * 2.0 - 1.0) * swelling();
}

// How much the bulge stretches a line sideways, `across` (-1 to 1) from the middle.
float line_stretch(float across, float height) {
	float flat_height = height / (1.0 + curvature * across * across);
	return 1.0 + curvature * flat_height * flat_height;
}
