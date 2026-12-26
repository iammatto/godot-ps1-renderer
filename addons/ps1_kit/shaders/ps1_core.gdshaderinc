// ============================================================================
//  PlayStation geometry + rasteriser arithmetic
//
//  This is not a "look-alike".  It carries out the integer operations the real
//  machine performed, in the same order, so the distortion falls out by itself:
//
//   GTE (geometry coprocessor)
//     - vertices are 16-bit integers, matrices 1.3.12 fixed point
//     - H/SZ comes from a table-driven Newton-Raphson divider, 1.16 fixed point
//     - the result is an INTEGER pixel.  No sub-pixel bits survive -> wobble
//   GPU (rasteriser)
//     - receives only X,Y,U,V,R,G,B.  Depth is never sent, so it cannot divide
//       by it: U and V are stepped by constant amounts per pixel -> warping
//     - quads are cut into triangles (0,1,2) and (1,2,3), each with its own
//       gradients -> the crease along the diagonal
//     - gradients have 12 fractional bits, truncated -> texels crawl
//     - no Z-buffer: polygons are sorted whole, by average depth -> popping
//     - 15-bit colour, 4x4 ordered dither
//
//  The GPU works on whole primitives, but a vertex shader sees one vertex.  So
//  the mesh holds only (primitive id, slot) and each vertex fetches its entire
//  primitive from `prims` - our stand-in for the GP0 command list.
// ============================================================================

uniform sampler2D prims : filter_nearest, repeat_disable; // RGBA32F, 6 texels per primitive
uniform sampler2D vram : filter_nearest, repeat_disable;  // 1024x512 halfwords, RG8 = low/high byte

// The console's picture.  The viewport is normally this size.  If it is larger, vertices
// still land on this grid but the polygons are filled in at the finer resolution.
uniform ivec2 screen_size = ivec2(320, 240);
uniform int gte_h = 208;            // projection plane distance, in pixels
uniform int gte_dqa = 0;            // depth cue slope   (1.7.8)
uniform int gte_dqb = 0;            // depth cue offset  (1.7.24)
uniform ivec3 gte_far_color = ivec3(0);

// Comparison switches.  All true = the hardware.
uniform bool hw_affine = true;
uniform bool hw_snap = true;
uniform bool hw_dither = true;
uniform bool hw_sort = true;

// Not hardware: how the *game* cuts polygons up before sending them, by depth of
// the nearest corner.  Real games did this precisely to rein the warping in.
uniform bool split_near_polys = true;
uniform int split_full = 768;       // closer than 3 m: every cell of the grid
uniform int split_half = 1792;      // closer than 7 m: half as many each way

const int PRIMS_PER_ROW = 256;
const float UNITS = 256.0;          // GTE units per metre

const int F_FLAT = 1;               // untextured, gouraud only
const int F_NOFOG = 2;
const int F_TWO_SIDED = 4;

// Rasteriser set-up results: x = accumulator at pixel (0,0), y = d/dx, z = d/dy
varying flat ivec3 dda_u;
varying flat ivec3 dda_v;
varying flat ivec3 dda_r;
varying flat ivec3 dda_g;
varying flat ivec3 dda_b;
varying flat ivec4 tex_attr;        // window word, texpage, clut, flags
varying vec2 pixel;
// Only for the comparison switches and finer viewports:
varying vec4 soft_uv;               // affine uv, u/z, v/z
varying vec4 soft_col;              // rgb, 1/z
varying flat ivec4 uv_range;        // lowest and highest texel of the triangle

// ---------------------------------------------------------------- GTE

// Entry i of the divider's reciprocal table (the hardware holds it in ROM).
int unr_table(int i) {
	return max(0, (0x40000 / (i + 0x100) + 1) / 2 - 0x101);
}

// H / SZ as 1.16 fixed point, including the divider's small errors.
int gte_divide(int h, int sz) {
	if (h >= sz * 2) {
		return 0x1FFFF; // divide overflow flag
	}
	int z = 0;
	for (int i = 0; i < 16; i++) {
		if (((sz << z) & 0x8000) != 0) {
			break;
		}
		z++;
	}
	int n = h << z;
	int d = sz << z;
	int u = unr_table((d - 0x7FC0) >> 7) + 0x101;
	d = (0x2000080 - d * u) >> 8;
	d = (0x0000080 + d * u) >> 8;
	// (n * d + 0x8000) >> 16 needs 33+ bits: split n*d into high and low parts.
	int hi = n * (d >> 16);
	int lo_d = d & 0xFFFF;
	uint low = uint(n) * uint(lo_d); // n < 2^16 here or the overflow test hit
	if (n >= 0x10000) {
		low = uint(n - 0x10000) * uint(lo_d);
		hi += lo_d;
	}
	uint sum = low + 0x8000u;
	hi += int(sum >> 16u) + (sum < low ? 0x10000 : 0);
	return min(0x1FFFF, hi);
}

// (n * ir) >> 16 without 64-bit integers.  n is 17 bits, ir is s16.
int mul_n_ir(int n, int ir) {
	return (n >> 16) * ir + (((n & 0xFFFF) * ir) >> 16);
}

// RTPS, first half: rotate + translate into view space (X right, Y down, Z in).
ivec3 gte_rotate(ivec3 v, ivec3 r1, ivec3 r2, ivec3 r3, ivec3 tr) {
	ivec3 mac = ivec3(
			tr.x * 4096 + r1.x * v.x + r1.y * v.y + r1.z * v.z,
			tr.y * 4096 + r2.x * v.x + r2.y * v.y + r2.z * v.z,
			tr.z * 4096 + r3.x * v.x + r3.y * v.y + r3.z * v.z);
	return mac >> ivec3(12);
}

// RTPS, second half: perspective divide.  Returns integer SX, SY and quotient n.
ivec3 gte_project(ivec3 p) {
	int sz = clamp(p.z, 0, 0xFFFF);
	int n = gte_divide(gte_h, sz);
	ivec2 ir = clamp(p.xy, ivec2(-0x8000), ivec2(0x7FFF));
	ivec2 s = ivec2(mul_n_ir(n, ir.x), mul_n_ir(n, ir.y)) + screen_size / 2;
	return ivec3(clamp(s, ivec2(-0x400), ivec2(0x3FF)), n);
}

// Depth cueing (DPCS): colour + (far - colour) * IR0
ivec3 gte_fog(ivec3 col, int n) {
	// The hardware sums in 44 bits.  The min() keeps this inside 32 and changes
	// nothing as long as fog starts more than about a metre away.
	int ir0 = clamp((min(n, 0xFFFF) * gte_dqa + gte_dqb) >> 12, 0, 0x1000);
	return clamp(col + (((gte_far_color - col) * ir0) >> ivec3(12)), ivec3(0), ivec3(255));
}

// ---------------------------------------------------------------- GPU set-up

int div_trunc(int a, int b) { // round toward zero for every sign combination
	int q = abs(a) / abs(b);
	return ((a < 0) != (b < 0)) ? -q : q;
}

// Plane equation for one attribute, 12 fractional bits.
// Starts half a unit up, at the "core" vertex c.
ivec3 dda_setup(ivec3 a, ivec3 x, ivec3 y, int det, int c) {
	int dx = div_trunc(((a.y - a.x) * (y.z - y.y) - (a.z - a.y) * (y.y - y.x)) * 4096, det);
	int dy = div_trunc(((x.y - x.x) * (a.z - a.y) - (x.z - x.y) * (a.y - a.x)) * 4096, det);
	return ivec3((a[c] << 12) + 0x800 - dx * x[c] - dy * y[c], dx, dy);
}

int dda_eval(ivec3 p, ivec2 at) {
	return ((p.x + p.y * at.x + p.z * at.y) >> 12) & 0xFF; // 8-bit registers wrap
}

ivec3 unpack_rgb(float f) {
	int c = int(f);
	return ivec3(c & 255, (c >> 8) & 255, (c >> 16) & 255);
}

ivec2 unpack_uv(float f) {
	int c = int(f);
	return ivec2(c & 255, c >> 8);
}

bool oversize(ivec2 a, ivec2 b) { // the GPU silently skips these
	return abs(a.x - b.x) >= 1024 || abs(a.y - b.y) >= 512;
}

// ---------------------------------------------------------------- VRAM

int vram_read(ivec2 at) {
	vec2 t = texelFetch(vram, at, 0).rg;
	return int(t.r * 255.0 + 0.5) | (int(t.g * 255.0 + 0.5) << 8);
}

// 4-bit CLUT texture fetch through the texture window.
int gpu_texel(ivec2 uv, int window, int page, int clut) {
	ivec2 mask = ivec2(window & 31, (window >> 5) & 31);
	ivec2 off = ivec2((window >> 10) & 31, (window >> 15) & 31);
	uv = (uv & ~(mask * 8)) | ((off & mask) * 8);
	int half_word = vram_read(ivec2((page & 15) * 64 + (uv.x >> 2), (page >> 4) * 256 + uv.y));
	int index = (half_word >> ((uv.x & 3) * 4)) & 15;
	return vram_read(ivec2((clut & 63) * 16 + index, clut >> 6));
}

int dither_offset(ivec2 at) {
	const ivec4 m[4] = { ivec4(-4, 0, -3, 1), ivec4(2, -2, 3, -1), ivec4(-3, 1, -4, 0), ivec4(3, -1, 2, -2) };
	return m[at.y & 3][at.x & 3];
}

vec3 to_linear(vec3 c) { // for renderers that sRGB-encode afterwards
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

// The Compatibility renderer sends even unshaded colours through a cheap cubic
// sRGB->linear fit and then an exact linear->sRGB, which darkens shadows by up
// to 6/255.  Solve the cubic backwards so what we ask for is what is displayed.
vec3 cancel_engine_curve(vec3 want) {
	vec3 lin = to_linear(want);
	vec3 x = want;
	for (int i = 0; i < 4; i++) {
		vec3 f = x * (x * (x * 0.305306011 + 0.682171111) + 0.012522878) - lin;
		x -= f / (x * (x * 0.915918033 + 1.364342222) + 0.012522878);
	}
	return x;
}

// ============================================================================

void vertex() {
	int prim = int(UV.x + 0.5);
	int slot = int(UV.y + 0.5);
	ivec2 base = ivec2((prim % PRIMS_PER_ROW) * 6, prim / PRIMS_PER_ROW);

	vec4 t[6];
	for (int i = 0; i < 6; i++) {
		t[i] = texelFetch(prims, base + ivec2(i, 0), 0);
	}
	ivec2 grid = ivec2(int(t[5].z) & 15, int(t[5].z) >> 4);
	int attr = int(t[5].w);
	int flags = attr & 15;
	int layer = (attr >> 4) & 3;
	int bias = attr >> 6;
	int texpage_clut = int(t[5].y);
	tex_attr = ivec4(int(t[5].x), texpage_clut & 31, texpage_clut >> 5, flags);

	// Load the GTE: quantise the matrix.  Godot is Y-up/-Z-forward, the GTE is
	// Y-down/+Z-forward, hence the flipped rows.
	mat4 mv = MODELVIEW_MATRIX;
	ivec3 r1 = ivec3(round(vec3(mv[0].x, mv[1].x, mv[2].x) * 4096.0));
	ivec3 r2 = ivec3(round(vec3(mv[0].y, mv[1].y, mv[2].y) * -4096.0));
	ivec3 r3 = ivec3(round(vec3(mv[0].z, mv[1].z, mv[2].z) * -4096.0));
	ivec3 tr = ivec3(round(mv[3].xyz * vec3(UNITS, -UNITS, -UNITS)));

	int near = gte_h / 2 + 1; // anything closer overflows the divider

	// --- Game-side work: choose how finely to cut this quad.
	bool fits = true; // could the GPU draw it in one piece at all?
	int nearest = 0x7FFFFFFF;
	{
		ivec2 lo = ivec2(0x7FFF);
		ivec2 hi = ivec2(-0x7FFF);
		for (int i = 0; i < 4; i++) {
			ivec3 p = gte_rotate(ivec3(t[i].xyz), r1, r2, r3, tr);
			nearest = min(nearest, p.z);
			ivec2 s = gte_project(p).xy;
			fits = fits && s.x > -0x400 && s.x < 0x3FF && s.y > -0x400 && s.y < 0x3FF;
			lo = min(lo, s);
			hi = max(hi, s);
		}
		fits = fits && nearest >= near && !oversize(lo, hi);
	}
	ivec2 div = ivec2(1);
	if (!fits || (split_near_polys && nearest < split_full)) {
		div = grid;
	} else if (split_near_polys && nearest < split_half) {
		div = (grid + 1) / 2;
	}

	// --- Which cell, which half, which output vertex.  Spare cells vanish.
	int ci = slot / 12;
	ivec2 cell = ivec2(ci % div.x, ci / div.x);
	int tri = (slot / 6) % 2;
	int corner = slot % 6;
	bool alive = ci < div.x * div.y;

	ivec3 q_pos[4];
	ivec2 q_uv[4];
	ivec3 q_col[4];
	int sz_sum = 0;
	for (int i = 0; i < 4; i++) {
		ivec2 g = cell + ivec2(i & 1, i >> 1);
		ivec4 w = ivec4((div.x - g.x) * (div.y - g.y), g.x * (div.y - g.y), (div.x - g.x) * g.y, g.x * g.y);
		float k = 1.0 / float(div.x * div.y);
		vec4 wf = vec4(w) * k;
		ivec3 v = ivec3(round(t[0].xyz * wf.x + t[1].xyz * wf.y + t[2].xyz * wf.z + t[3].xyz * wf.w));
		q_pos[i] = gte_rotate(v, r1, r2, r3, tr);
		q_uv[i] = ivec2(round(vec2(unpack_uv(t[4].x)) * wf.x + vec2(unpack_uv(t[4].y)) * wf.y
				+ vec2(unpack_uv(t[4].z)) * wf.z + vec2(unpack_uv(t[4].w)) * wf.w));
		q_col[i] = ivec3(round(vec3(unpack_rgb(t[0].w)) * wf.x + vec3(unpack_rgb(t[1].w)) * wf.y
				+ vec3(unpack_rgb(t[2].w)) * wf.z + vec3(unpack_rgb(t[3].w)) * wf.w));
		sz_sum += clamp(q_pos[i].z, 0, 0xFFFF);
	}

	// The GPU's fixed quad split: (0,1,2) then (1,2,3).
	ivec3 in_pos[3];
	ivec2 in_uv[3];
	ivec3 in_col[3];
	for (int i = 0; i < 3; i++) {
		in_pos[i] = q_pos[i + tri];
		in_uv[i] = q_uv[i + tri];
		in_col[i] = q_col[i + tri];
	}

	// --- Game-side work: software near clip.  (The hardware has none.)
	ivec3 c_pos[5];
	ivec2 c_uv[5];
	ivec3 c_col[5];
	int count = 0;
	for (int i = 0; i < 3; i++) {
		int j = (i + 1) % 3;
		bool a_in = in_pos[i].z >= near;
		bool b_in = in_pos[j].z >= near;
		if (a_in) {
			c_pos[count] = in_pos[i];
			c_uv[count] = in_uv[i];
			c_col[count] = in_col[i];
			count++;
		}
		if (a_in != b_in) {
			// Always cut from the inside vertex, so shared edges cut identically.
			int a = a_in ? i : j;
			int b = a_in ? j : i;
			int f = ((in_pos[a].z - near) << 12) / (in_pos[a].z - in_pos[b].z);
			c_pos[count] = in_pos[a] + (((in_pos[b] - in_pos[a]) * f) >> ivec3(12));
			c_pos[count].z = near;
			c_uv[count] = in_uv[a] + (((in_uv[b] - in_uv[a]) * f + 0x800) >> ivec2(12));
			c_col[count] = in_col[a] + (((in_col[b] - in_col[a]) * f) >> ivec3(12));
			count++;
		}
	}
	// Fan the 3- or 4-gon: slots 0-2 -> (0,1,2), slots 3-5 -> (0,2,3).
	int fan = corner / 3;
	corner = corner % 3;
	alive = alive && count >= 3 + fan;

	ivec3 x = ivec3(0);
	ivec3 y = ivec3(0);
	ivec3 u = ivec3(0);
	ivec3 v = ivec3(0);
	ivec3 cr = ivec3(0);
	ivec3 cg = ivec3(0);
	ivec3 cb = ivec3(0);
	ivec3 me = ivec3(0, 0, near);
	if (alive) {
		for (int i = 0; i < 3; i++) {
			int k = i == 0 ? 0 : i + fan;
			ivec3 s = gte_project(c_pos[k]);
			ivec3 col = (flags & F_NOFOG) != 0 ? c_col[k] : gte_fog(c_col[k], s.z);
			x[i] = s.x;
			y[i] = s.y;
			u[i] = c_uv[k].x;
			v[i] = c_uv[k].y;
			cr[i] = col.r;
			cg[i] = col.g;
			cb[i] = col.b;
			if (i == corner) {
				me = c_pos[k];
			}
		}
	}

	// NCLIP: signed area.  Zero = nothing to draw, sign = facing.
	int det = (x.y - x.x) * (y.z - y.y) - (x.z - x.y) * (y.y - y.x);
	alive = alive && det != 0;
	alive = alive && ((flags & F_TWO_SIDED) != 0 || ((det > 0) == (tri == 0)));
	alive = alive && !oversize(ivec2(x.x, y.x), ivec2(x.y, y.y))
			&& !oversize(ivec2(x.y, y.y), ivec2(x.z, y.z))
			&& !oversize(ivec2(x.z, y.z), ivec2(x.x, y.x));

	if (!alive) {
		POSITION = vec4(2.0, 2.0, 0.0, 1.0); // whole triangle collapses to a point
		pixel = vec2(0.0);
		uv_range = ivec4(0);
		dda_u = ivec3(0);
		dda_v = ivec3(0);
		dda_r = ivec3(0);
		dda_g = ivec3(0);
		dda_b = ivec3(0);
		soft_uv = vec4(0.0);
		soft_col = vec4(1.0);
	} else {
		// Interpolation starts at the leftmost vertex (later one wins ties).
		int core = 0;
		if (x.y <= x.x) {
			core = x.z <= x.y ? 2 : 1;
		} else if (x.z < x.x) {
			core = 2;
		}
		dda_u = dda_setup(u, x, y, det, core);
		dda_v = dda_setup(v, x, y, det, core);
		dda_r = dda_setup(cr, x, y, det, core);
		dda_g = dda_setup(cg, x, y, det, core);
		dda_b = dda_setup(cb, x, y, det, core);

		ivec2 low = ivec2(min(u.x, min(u.y, u.z)), min(v.x, min(v.y, v.z)));
		ivec2 high = ivec2(max(u.x, max(u.y, u.z)), max(v.x, max(v.y, v.z)));
		uv_range = ivec4(low, max(low, high - 1));

		float inv_z = 1.0 / float(me.z);
		vec2 s = vec2(ivec2(x[corner], y[corner]));
		if (!hw_snap) {
			s = vec2(screen_size / 2) + vec2(me.xy) * float(gte_h) * inv_z;
		}
		pixel = s;
		vec2 uvf = vec2(float(u[corner]), float(v[corner]));
		soft_uv = vec4(uvf, uvf * inv_z);
		soft_col = vec4(float(cr[corner]), float(cg[corner]), float(cb[corner]), inv_z);

		// Ordering table: one depth for the whole quad (AVSZ4, ZSF4 = 1/64),
		// 4096 entries, with the layers drawn as separate tables.
		int otz = clamp((sz_sum * 64) >> 12, 0, 4095);
		float depth = (float(layer * 4096 + max(otz - bias, 0)) + 0.5) / 16384.0;
		if (!hw_sort) { // a per-pixel Z-buffer; 1/z is linear on screen
			depth = layer == 3 ? 0.99999 : 0.999 - float(near) * inv_z * 0.998 - float(bias) * 0.00002;
		}

		// w = 1: the host GPU must not know about depth either.  The half pixel
		// puts its sample points on the PS1's integer grid.
		vec2 ndc = (s + 0.5) / vec2(screen_size) * 2.0 - 1.0;
		float y_down = -sign(PROJECTION_MATRIX[1][1]); // some renderers draw upside down
		POSITION = vec4(ndc.x, ndc.y * y_down, mix(1.0, CLIP_SPACE_FAR, depth), 1.0);
	}
}

// Returns 5-bit colour.  `fine`: the viewport has more pixels than the console did.
ivec3 gpu_shade(bool fine, ivec2 frag) {
	ivec2 at = ivec2(floor(pixel + 0.5));
	ivec2 uv;
	ivec3 col;
	if (hw_affine && hw_snap && !fine) {
		uv = ivec2(dda_eval(dda_u, at), dda_eval(dda_v, at));
		col = ivec3(dda_eval(dda_r, at), dda_eval(dda_g, at), dda_eval(dda_b, at));
	} else {
		uv = ivec2(floor(hw_affine ? soft_uv.xy : soft_uv.zw / soft_col.w)) & ivec2(255);
		col = ivec3(clamp(soft_col.rgb, vec3(0.0), vec3(255.0)));
		if (fine) { // pixels right on an edge must not read the texel beyond it
			uv = clamp(ivec2(floor(hw_affine ? soft_uv.xy : soft_uv.zw / soft_col.w)), uv_range.xy, uv_range.zw);
			at = frag;
		}
	}
	if ((tex_attr.w & F_FLAT) == 0) {
		int texel = gpu_texel(uv, tex_attr.x, tex_attr.y, tex_attr.z);
		if (texel == 0) {
			discard; // colour 0000h is transparent
		}
		ivec3 t5 = ivec3(texel & 31, (texel >> 5) & 31, (texel >> 10) & 31);
		col = (t5 * col) >> ivec3(4); // 80h = unchanged, up to 2x brighter
	}
	if (hw_dither) {
		col += ivec3(dither_offset(at));
	}
	return clamp(col, ivec3(0), ivec3(255)) >> ivec3(3);
}

void fragment() {
	bool fine = abs(VIEWPORT_SIZE.y - float(screen_size.y)) > 0.5;
	ivec3 c = gpu_shade(fine, ivec2(FRAGCOORD.xy));
	vec3 rgb = (vec3((c << ivec3(3)) | (c >> ivec3(2))) ) / 255.0;
	ALBEDO = OUTPUT_IS_SRGB ? cancel_engine_curve(rgb) : to_linear(rgb);
}
