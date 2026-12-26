// Shared by the CRT passes.  Every number that came from a source, and every one that
// is only an estimate, is listed in docs/CRT.md.

// The console's video clock is 15 times the NTSC colour subcarrier.  A 4:3 picture is 2560
// clocks across (320 pixels x 8 clocks); a wider one has more pixels of the same length.
uniform float line_clocks = 2560.0;
const float SUBCARRIER = 15.0;      // clocks per cycle
const float MHZ = 53.693175;        // clocks per microsecond

const int CABLE_RGB = 0;
const int CABLE_SVIDEO = 1;
const int CABLE_COMPOSITE = 2;

const float GAMMA = 2.4;            // electron gun: current against drive voltage

// Beam current each gun needs for the same white.  Red phosphor is the least efficient.
const vec3 GUN_CURRENT = vec3(1.5, 1.0, 0.94);

// Light asked for by a drive voltage; 1 = full white.
vec3 gun(vec3 volts) {
	return pow(clamp(volts, 0.0, 1.15), vec3(GAMMA));
}

// Subcarrier phase, in cycles.  A line is 227.5 cycles long, so it flips on each line.
float subcarrier(float clock, int line, float field_phase) {
	return fract(clock / SUBCARRIER + 0.5 * float(line & 1) + field_phase);
}
