class_name PS1Converter
extends RefCounted
## Turns an ordinary MeshInstance3D (Godot primitive, Blender import...) into PS1
## polygons, in place.  PS1Stage calls this for everything underneath it.
##
##  - triangle pairs that came from one flat quad become a quad again
##  - polygons bigger than the stage's max_polygon are cut up
##  - UVs become whole texels, lights and vertex colours become baked colours

static func convert(stage: PS1Stage, node: MeshInstance3D) -> void:
	if node.mesh == null or node.mesh.get_surface_count() == 0 or is_converted(stage, node):
		return
	if node.skin or (node.mesh is ArrayMesh and node.mesh.get_blend_shape_count() > 0):
		push_warning("PS1: %s is skinned or has shape keys. It will keep its rest pose: animate separate rigid parts instead." % node.name)
	var scale := node.global_basis.get_scale().abs()
	if minf(scale.x, minf(scale.y, scale.z)) < 0.25 or maxf(scale.x, maxf(scale.y, scale.z)) > 4.0:
		push_warning("PS1: %s is scaled by %s. The PS1's matrices are too coarse for that: apply the scale in your 3D program." % [node.name, scale])

	var solid := PS1Batch.new(stage.buffer)
	var glow := PS1Batch.new(stage.buffer)
	for s in node.mesh.get_surface_count():
		var mat := node.get_active_material(s) as BaseMaterial3D
		var add := mat != null and mat.blend_mode == BaseMaterial3D.BLEND_MODE_ADD
		_surface(stage, node, s, mat, glow if add else solid)
	node.mesh = solid.build_mesh()
	node.material_override = null
	node.material_overlay = null
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var extra := glow.build_mesh(true)
	if node.mesh == null:
		node.mesh = extra
	elif extra:
		var child := MeshInstance3D.new()
		child.mesh = extra
		child.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(child)


static func is_converted(stage: PS1Stage, node: MeshInstance3D) -> bool:
	var m := node.mesh.surface_get_material(0)
	return m != null and (m == stage.buffer.opaque or m == stage.buffer.additive)


static func _surface(stage: PS1Stage, node: MeshInstance3D, surface: int, mat: BaseMaterial3D, out: PS1Batch) -> void:
	if node.mesh is ArrayMesh and node.mesh.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
		push_warning("PS1: %s has a surface that is not made of triangles; skipped" % node.name)
		return
	var arrays := node.mesh.surface_get_arrays(surface)
	var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var index := PackedInt32Array()
	if arrays[Mesh.ARRAY_INDEX] != null:
		index = arrays[Mesh.ARRAY_INDEX]
	if index.is_empty():
		index = PackedInt32Array(range(pos.size()))
	var has_uv: bool = arrays[Mesh.ARRAY_TEX_UV] != null
	var has_normal: bool = arrays[Mesh.ARRAY_NORMAL] != null
	var has_color: bool = arrays[Mesh.ARRAY_COLOR] != null

	var tex := ""
	var albedo := Color.WHITE
	var flags := 0
	var uv_scale := Vector2.ONE
	var uv_offset := Vector2.ZERO
	if mat:
		albedo = mat.albedo_color
		uv_scale = Vector2(mat.uv1_scale.x, mat.uv1_scale.y)
		uv_offset = Vector2(mat.uv1_offset.x, mat.uv1_offset.y)
		if mat.albedo_texture and has_uv:
			tex = stage.buffer.vram.add_texture(mat.albedo_texture)
		if mat.cull_mode == BaseMaterial3D.CULL_DISABLED:
			flags |= PS1Buffer.TWO_SIDED
	if stage.tagged(node, &"ps1_nofog"):
		flags |= PS1Buffer.NOFOG
	var layer := PS1Buffer.LAYER_OBJECT
	if stage.tagged(node, &"ps1_sky"):
		layer = PS1Buffer.LAYER_SKY
	elif stage.tagged(node, &"ps1_ground"):
		layer = PS1Buffer.LAYER_GROUND
	elif stage.tagged(node, &"ps1_ground_upper"):
		layer = PS1Buffer.LAYER_GROUND_UPPER
	var bias := 32 if stage.tagged(node, &"ps1_decal") else 0
	var lit := not stage.tagged(node, &"ps1_unlit") and not (mat and mat.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED)
	var size := Vector2(stage.buffer.vram.size(tex)) if tex else Vector2.ONE

	var xf := node.global_transform
	var normals := xf.basis.inverse().transposed()
	var mirrored := xf.basis.determinant() < 0.0

	var corner := func(i: int) -> Dictionary:
		var c := albedo
		if has_color:
			var painted: Color = arrays[Mesh.ARRAY_COLOR][i]
			c *= painted if mat and mat.vertex_color_is_srgb else painted.linear_to_srgb()
		return {
			p = pos[i], c = Vector3(c.r, c.g, c.b),
			n = arrays[Mesh.ARRAY_NORMAL][i] if has_normal else Vector3.UP,
			uv = (arrays[Mesh.ARRAY_TEX_UV][i] * uv_scale + uv_offset) * size if tex else Vector2.ZERO,
		}

	for q: PackedInt32Array in _pair(pos, arrays[Mesh.ARRAY_TEX_UV] if has_uv else null, index):
		var v: Array[Dictionary] = []
		for i: int in ([1, 0, 3, 2] if mirrored else [0, 1, 2, 3]): # keep it facing out
			v.append(corner.call(q[i]))
		_cut(stage, xf, normals, v, tex, size, flags, layer, bias, lit, out)


## Cuts one polygon to size, lights the corners and emits the pieces.
static func _cut(stage: PS1Stage, xf: Transform3D, normals: Basis, v: Array[Dictionary], tex: String, size: Vector2,
		flags: int, layer: int, bias: int, lit: bool, out: PS1Batch) -> void:
	var w: float = maxf((v[1].p - v[0].p).length(), (v[3].p - v[2].p).length())
	var h: float = maxf((v[2].p - v[0].p).length(), (v[3].p - v[1].p).length())
	var scale := xf.basis.get_scale().abs()
	var big := maxf(scale.x, maxf(scale.y, scale.z))
	# UVs are 8 bits: a piece may span 256 texels, less the slack for tiling.
	var room := Vector2(256.0 - size.x if size.x < 256.0 else 256.0, 256.0 - size.y if size.y < 256.0 else 256.0)
	var du: Vector2 = ((v[1].uv - v[0].uv).abs().max((v[3].uv - v[2].uv).abs())) / room
	var dv: Vector2 = ((v[2].uv - v[0].uv).abs().max((v[3].uv - v[1].uv).abs())) / room
	var nx := maxi(ceili(w * big / stage.max_polygon - 0.01), ceili(maxf(du.x, du.y) - 0.01))
	var ny := maxi(ceili(h * big / stage.max_polygon - 0.01), ceili(maxf(dv.x, dv.y) - 0.01))
	nx = clampi(nx, 1, 64)
	ny = clampi(ny, 1, 64)
	var grid := PS1Batch.cells(w * big / nx, h * big / ny)
	var points := []
	for y in ny + 1:
		for x in nx + 1:
			var fx := x / float(nx)
			var fy := y / float(ny)
			var k := [(1.0 - fx) * (1.0 - fy), fx * (1.0 - fy), (1.0 - fx) * fy, fx * fy]
			var p := Vector3.ZERO
			var n := Vector3.ZERO
			var c := Vector3.ZERO
			var uv := Vector2.ZERO
			for i in 4:
				p += v[i].p * k[i]
				n += v[i].n * k[i]
				c += v[i].c * k[i]
				uv += v[i].uv * k[i]
			var light := Vector3(stage.light_at(xf * p, (normals * n).normalized())) if lit else Vector3(PS1Batch.WHITE)
			points.append([p, uv, Vector3i(light * c)])
	for y in ny:
		for x in nx:
			var o := y * (nx + 1) + x
			var q := [points[o], points[o + 1], points[o + nx + 1], points[o + nx + 2]]
			var low: Vector2 = q[0][1].min(q[1][1]).min(q[2][1]).min(q[3][1])
			var shift := ((low + Vector2(0.01, 0.01)) / size).floor() * size
			out.quad_uv(q.map(func(a: Array) -> Vector3: return a[0]), tex,
					q.map(func(a: Array) -> Vector2i: return Vector2i((a[1] - shift).round())),
					q.map(func(a: Array) -> Vector3i: return a[2]), grid, flags, layer, bias)


## Finds pairs of triangles that form one flat, convex four-sided polygon.
## Returns [top-left, top-right, bottom-left, bottom-right] indices; a lone
## triangle repeats its last corner.
static func _pair(pos: PackedVector3Array, uvs: Variant, index: PackedInt32Array) -> Array[PackedInt32Array]:
	var ids := {} # corners at the same place with the same UV count as shared
	var key := PackedInt32Array()
	for i in pos.size():
		var k := [pos[i].snappedf(0.0005), uvs[i].snappedf(0.0005) if uvs != null else Vector2.ZERO]
		if not ids.has(k):
			ids[k] = ids.size()
		key.append(ids[k])
	@warning_ignore("integer_division")
	var tris := index.size() / 3
	var edges := {}
	var facing := PackedVector3Array()
	for t in tris:
		var a := pos[index[t * 3]]
		facing.append((pos[index[t * 3 + 2]] - a).cross(pos[index[t * 3 + 1]] - a).normalized())
		for e in 3:
			var edge := Vector2i(key[index[t * 3 + e]], key[index[t * 3 + (e + 1) % 3]])
			if not edges.has(edge):
				edges[edge] = [t, e]
	var done := {}
	var out: Array[PackedInt32Array] = []
	for t in tris:
		if done.has(t):
			continue
		done[t] = true
		var found := false
		# Longest edge first: that is the diagonal the modeller's quad was cut along.
		var order := [0, 1, 2]
		var length := func(e: int) -> float: return pos[index[t * 3 + e]].distance_squared_to(pos[index[t * 3 + (e + 1) % 3]])
		order.sort_custom(func(a: int, b: int) -> bool: return length.call(a) > length.call(b))
		for e: int in order:
			var b := index[t * 3 + e]
			var c := index[t * 3 + (e + 1) % 3]
			var other: Variant = edges.get(Vector2i(key[c], key[b]))
			if other == null or done.has(other[0]) or facing[t].dot(facing[other[0]]) < 0.9995:
				continue
			var a := index[t * 3 + (e + 2) % 3]
			var d := index[other[0] * 3 + (other[1] + 2) % 3]
			# Both ends of the shared edge must bulge outwards, or it is not convex.
			var at_b := (pos[b] - pos[a]).cross(pos[d] - pos[b]).dot(facing[t])
			var at_c := (pos[c] - pos[d]).cross(pos[a] - pos[c]).dot(facing[t])
			if at_b < -1e-7 and at_c < -1e-7:
				done[other[0]] = true
				out.append(PackedInt32Array([a, b, c, d]))
				found = true
				break
		if not found:
			out.append(PackedInt32Array([index[t * 3], index[t * 3 + 1], index[t * 3 + 2], index[t * 3 + 2]]))
	return out
