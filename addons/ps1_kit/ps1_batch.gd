class_name PS1Batch
extends RefCounted
## Builds one mesh out of PS1 polygons.  Get one from PS1Stage.batch(), add
## shapes, then add_child(batch.build()).
##
## Colours are Vector3i RGB, 0 to 255, and MULTIPLY the texture: 128 leaves it
## unchanged, 255 doubles it.  Positions are in metres.

const WHITE := Vector3i(128, 128, 128)

var _buf: PS1Buffer
var _verts := PackedVector3Array()
var _ids := PackedVector2Array()


func _init(buffer: PS1Buffer) -> void:
	_buf = buffer


## One four-sided polygon.  Corners in PS1 order, seen from the front:
## top-left, top-right, bottom-left, bottom-right.
## `uv` is in texels (max 255); leave it empty for the whole texture.
## `colors` holds 1 or 4 values.  `grid` is how finely to cut the polygon when it
## is close to the camera, see cells().  `bias` draws it in front of polygons at
## the same depth (posters, stains), in steps of 1/16 m; 32 suits most.
func quad(p: Array, tex: String, uv := Rect2i(), colors: Array = [WHITE],
		grid := Vector2i.ONE, flags := 0, layer := 0, bias := 0) -> void:
	if not uv.has_area():
		uv = Rect2i(Vector2i.ZERO, _buf.vram.size(tex))
	var o := uv.position
	var e := uv.end.min(Vector2i(255, 255))
	quad_uv(p, tex, [o, Vector2i(e.x, o.y), Vector2i(o.x, e.y), e], colors, grid, flags, layer, bias)


## The same with one UV per corner.  For a triangle, repeat the last corner.
func quad_uv(p: Array, tex: String, uvs: Array, colors: Array = [WHITE],
		grid := Vector2i.ONE, flags := 0, layer := 0, bias := 0) -> void:
	var id := _buf.count
	_buf.count += 1
	_buf.dirty = true
	if tex == "":
		flags |= PS1Buffer.FLAT
	var d := _buf.data
	for i in 4:
		var c: Vector3i = colors[i if colors.size() == 4 else 0]
		d.append(roundf(p[i].x * PS1Buffer.UNITS))
		d.append(roundf(p[i].y * PS1Buffer.UNITS))
		d.append(roundf(p[i].z * PS1Buffer.UNITS))
		d.append(clampi(c.x, 0, 255) | clampi(c.y, 0, 255) << 8 | clampi(c.z, 0, 255) << 16)
	for i in 4:
		d.append(clampi(uvs[i].x, 0, 255) + clampi(uvs[i].y, 0, 255) * 256)
	var slot: Array = [0, 0] if flags & PS1Buffer.FLAT else _buf.vram.slot(tex)
	d.append(slot[0])
	d.append(slot[1])
	d.append(grid.x | grid.y << 4)
	d.append(flags | layer << 4 | bias << 6)
	# Real positions go in VERTEX only so the engine can frustum-cull.
	for s in grid.x * grid.y * 12:
		_ids.append(Vector2(id, s))
		_verts.append(p[s & 3])


## A good `grid` for a polygon of this many metres: half-metre cells, up to 4 a side.
static func cells(w: float, h: float) -> Vector2i:
	return Vector2i(clampi(ceili(w * 2.0 - 0.1), 1, 4), clampi(ceili(h * 2.0 - 0.1), 1, 4))


## A floor or wall made of `count` polygons, each showing the whole texture once.
## `corner` is the top-left seen from the front; `across` and `down` span the
## whole surface.  `light` takes (position, normal) and returns a colour: pass
## `stage.light_at`, or leave it out for plain textures.
func tiles(corner: Vector3, across: Vector3, down: Vector3, count: Vector2i, tex: String,
		light := Callable(), layer := 0, bias := 0) -> void:
	var a := across / count.x
	var b := down / count.y
	var n := b.cross(a).normalized()
	for y in count.y:
		for x in count.x:
			var o := corner + a * x + b * y
			var p := [o, o + a, o + b, o + a + b]
			var c := [WHITE]
			if light.is_valid():
				c = p.map(func(v: Vector3) -> Vector3i: return light.call(v, n))
			quad(p, tex, Rect2i(), c, cells(a.length(), b.length()), 0, layer, bias)


## An upright box with the whole texture on every face, sides a little darker.
func box(size: Vector3, at: Vector3, tex: String, color := WHITE, bottom := false) -> void:
	var a := at - size / 2.0
	var b := at + size / 2.0
	var hi := [color]
	var lo := [Vector3i(Vector3(color) * 0.72)]
	var full := Rect2i()
	var front := cells(size.x, size.y)
	var side := cells(size.z, size.y)
	var top := cells(size.x, size.z)
	quad([Vector3(a.x, b.y, b.z), b, Vector3(a.x, a.y, b.z), Vector3(b.x, a.y, b.z)], tex, full, hi, front)
	quad([Vector3(b.x, b.y, a.z), Vector3(a.x, b.y, a.z), Vector3(b.x, a.y, a.z), a], tex, full, hi, front)
	quad([b, Vector3(b.x, b.y, a.z), Vector3(b.x, a.y, b.z), Vector3(b.x, a.y, a.z)], tex, full, lo, side)
	quad([Vector3(a.x, b.y, a.z), Vector3(a.x, b.y, b.z), a, Vector3(a.x, a.y, b.z)], tex, full, lo, side)
	quad([Vector3(a.x, b.y, a.z), Vector3(b.x, b.y, a.z), Vector3(a.x, b.y, b.z), b], tex, full, hi, top)
	if bottom:
		quad([Vector3(a.x, a.y, b.z), Vector3(b.x, a.y, b.z), a, Vector3(b.x, a.y, a.z)], tex, full, lo, top)


## A rigid body part: a tapered tube through `rings`, listed top to bottom, each
## [y, half width, half depth, z, nose?].  The optional fifth number pushes the
## front edge forward.  Faces -Z.  `front` is projected straight through the
## half facing forward, `back` through the other half.  Shading is baked in.
## Six sides give a flat front; any other number gives an edge down the middle.
func tube(rings: Array, sides: int, front: String, back := "", tint := Vector3(WHITE),
		cap_top := false, cap_bottom := false, under := "") -> void:
	if back == "":
		back = front
	var turn := PI / sides if sides == 6 else 0.0
	var widest := 0.0
	for r: Array in rings:
		widest = maxf(widest, r[1])
	var y0: float = rings[0][0]
	var y1: float = rings[-1][0]
	var pts := []
	var cols := []
	for r: Array in rings:
		var ring := []
		var shades := []
		for i in sides:
			var a := TAU * i / sides + turn
			var p := Vector3(sin(a) * r[1], r[0], -cos(a) * r[2] + r[3])
			if i == 0 and r.size() > 4:
				p.z -= r[4]
			ring.append(p)
			# Baked gouraud: light from above and in front.
			var n := Vector3(sin(a), 0.35 if r[0] > (y0 + y1) / 2.0 else -0.15, -cos(a)).normalized()
			shades.append(Vector3i(tint * (0.80 + 0.30 * n.dot(Vector3(0.35, 0.65, -0.67)))))
		pts.append(ring)
		cols.append(shades)
	for j in rings.size() - 1:
		for i in sides:
			var k := (i + 1) % sides
			var facing := cos(TAU * (i + 0.5) / sides + turn) > -0.01
			var tex := front if facing else back
			var s := Vector2(_buf.vram.size(tex))
			var p := [pts[j][k], pts[j][i], pts[j + 1][k], pts[j + 1][i]]
			var uv := []
			for v: Vector3 in p:
				var u := v.x / widest * (-1.0 if facing else 1.0)
				uv.append(Vector2i(roundi((s.x - 1.0) / 2.0 + (s.x - 2.0) / 2.0 * u), roundi((y0 - v.y) / (y0 - y1) * (s.y - 1.0))))
			quad_uv(p, tex, uv, [cols[j][k], cols[j][i], cols[j + 1][k], cols[j + 1][i]])
	if cap_top:
		_cap(pts[0], cols[0], back)
	if cap_bottom:
		pts[-1].reverse()
		cols[-1].reverse()
		_cap(pts[-1], cols[-1], under if under else back)


func _cap(p: Array, c: Array, tex: String) -> void:
	var s := _buf.vram.size(tex)
	var a := s / 4
	var b := s / 2
	var i := 1
	while i < p.size() - 1:
		var last := mini(i + 2, p.size() - 1) # the final piece may be a triangle
		quad_uv([p[0], p[i], p[last], p[i + 1]], tex, [a, Vector2i(b.x, a.y), Vector2i(a.x, b.y), b],
				[c[0], c[i], c[last], c[i + 1]])
		i += 2


## The finished mesh.  `additive` adds it to what is behind (glows, light beams).
func build(additive := false) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = build_mesh(additive)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


func build_mesh(additive := false) -> ArrayMesh:
	if _verts.is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_TEX_UV] = _ids
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _buf.additive if additive else _buf.opaque)
	return mesh
