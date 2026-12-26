class_name PS1Vram
extends RefCounted
## Emulated 1 MB PlayStation video memory: 1024x512 16-bit words.
##
## Every image becomes a 4-bit texture plus a 16-colour palette (CLUT).  Images
## can be 8 to 256 texels a side, powers of two; others are resized.  Images with
## more than 15 colours are reduced.  Room for 352 textures of 64x64.

const SIZE := Vector2i(1024, 512)
const FIRST_PAGE := 5      # x < 320 is where the two frame buffers would live...
const CLUT_ROW := 480      # ...and the strip underneath them holds the palettes
const CLUTS := 20 * 32
const CELLS := 32 * 32     # 8x8-texel cells in a 256x256 texture page

var bytes := PackedByteArray()
var texture: ImageTexture
var dirty := true
var max_size := 128        # larger images are shrunk to this

var _slots := {}           # name -> [texture window word, texpage | clut << 5]
var _sizes := {}           # name -> Vector2i
var _names := {}           # resource path -> name
var _cursor := 0           # next free 8x8 cell
var _cluts := 0


func _init() -> void:
	bytes.resize(SIZE.x * SIZE.y * 2)


## Adds every image in a folder.  Each is called by its file name, no extension.
func add_folder(dir: String) -> void:
	var files := Array(ResourceLoader.list_directory(dir))
	files.sort()
	for f: String in files:
		if f.get_extension().to_lower() in ["png", "webp", "jpg", "jpeg", "tga", "bmp"]:
			var path := dir.path_join(f)
			var tex := load(path) as Texture2D
			if tex:
				add(f.get_basename(), tex.get_image())
				_names[path] = f.get_basename()


## Adds a texture used by a material, once, and returns the name it goes by.
func add_texture(tex: Texture2D) -> String:
	var key := tex.resource_path if tex.resource_path else str(tex.get_instance_id())
	if not _names.has(key):
		var img := tex.get_image()
		if img == null:
			push_error("PS1: cannot read the pixels of " + key)
			return ""
		add(key, img)
		_names[key] = key
	return _names[key]


func has(tex_name: String) -> bool:
	return _slots.has(tex_name)


func slot(tex_name: String) -> Array:
	if not _slots.has(tex_name):
		push_error("PS1: no texture called '%s'" % tex_name)
		return [0, 0]
	return _slots[tex_name]


func size(tex_name: String) -> Vector2i:
	return _sizes.get(tex_name, Vector2i(64, 64))


## Share of texture memory in use, 0 to 1.
func used() -> float:
	return _cursor / float((32 - 2 * FIRST_PAGE) * CELLS)


func commit() -> void:
	texture = ImageTexture.create_from_image(
			Image.create_from_data(SIZE.x, SIZE.y, false, Image.FORMAT_RG8, bytes))
	dirty = false


func add(tex_name: String, source: Image) -> void:
	if _slots.has(tex_name):
		push_warning("PS1: texture '%s' was already added; keeping the first" % tex_name)
		return
	var img: Image = source.duplicate()
	if img.is_compressed():
		img.decompress()
	img.clear_mipmaps()
	img.convert(Image.FORMAT_RGBA8)
	var want := Vector2i(_power(img.get_width()), _power(img.get_height()))
	if img.get_size() != want:
		var shrink := img.get_width() > want.x or img.get_height() > want.y
		img.resize(want.x, want.y, Image.INTERPOLATE_TRILINEAR if shrink else Image.INTERPOLATE_NEAREST)

	# Pages fill in Z order, so any power-of-two square lands on its own multiple.
	@warning_ignore("integer_division")
	var side := maxi(want.x, want.y) / 8
	_cursor = ceili(_cursor / float(side * side)) * side * side
	@warning_ignore("integer_division")
	var page := FIRST_PAGE + _cursor / CELLS
	if page >= 16:
		page += FIRST_PAGE # lower row of pages
	if page >= 32 or _cluts >= CLUTS:
		push_error("PS1: out of texture memory, no room for '%s'" % tex_name)
		return
	var cell := Vector2i.ZERO
	for bit in 5:
		cell.x |= ((_cursor >> (bit * 2)) & 1) << bit
		cell.y |= ((_cursor >> (bit * 2 + 1)) & 1) << bit
	_cursor += side * side
	@warning_ignore("integer_division")
	var clut := Vector2i(_cluts % 20, CLUT_ROW + _cluts / 20)
	_cluts += 1

	var data := img.get_data()
	var texels := PackedInt32Array()
	texels.resize(want.x * want.y)
	var counts := {}
	for i in texels.size():
		var o := i * 4
		var c := 0 # 0000h, which the GPU treats as transparent
		if data[o + 3] >= 128:
			c = (data[o] >> 3) | (data[o + 1] >> 3) << 5 | (data[o + 2] >> 3) << 10
			if c == 0:
				c = 0x8000 # opaque black needs the STP bit
			counts[c] = counts.get(c, 0) + 1
		texels[i] = c
	var palette := _palette(counts)
	var index := { 0: 0 }
	for c: int in counts:
		index[c] = 1 + _nearest(palette, c)

	var at := Vector2i((page & 15) * 64 + cell.x * 2, (page >> 4) * 256 + cell.y * 8)
	for y in want.y:
		for x in range(0, want.x, 4):
			var word := 0
			for k in 4:
				word |= int(index[texels[y * want.x + x + k]]) << (k * 4)
			_write(at.x + (x >> 2), at.y + y, word)
	for k in palette.size():
		_write(clut.x * 16 + 1 + k, clut.y, palette[k])

	# GP0(E2h) texture window: mask/offset in units of 8 texels.
	var window := ((256 - want.x) >> 3) | ((256 - want.y) >> 3) << 5 | cell.x << 10 | cell.y << 15
	_slots[tex_name] = [window, page | (clut.x | clut.y << 6) << 5]
	_sizes[tex_name] = want
	dirty = true


func _power(n: int) -> int:
	var p := 8
	while p * 1.5 <= n and p < mini(max_size, 256):
		p *= 2
	return p


func _write(x: int, y: int, half_word: int) -> void:
	bytes.encode_u16((y * SIZE.x + x) * 2, half_word)


## At most 15 colours.  Median cut, but only when there are too many.
func _palette(counts: Dictionary) -> Array:
	if counts.size() <= 15:
		return counts.keys()
	var boxes := [counts.keys()]
	while boxes.size() < 15:
		var pick := -1
		var shift := 0
		var best := 0.0
		for b in boxes.size():
			var weight := 0
			for c: int in boxes[b]:
				weight += counts[c]
			for s: int in [0, 5, 10]:
				var lo := 31
				var hi := 0
				for c: int in boxes[b]:
					lo = mini(lo, (c >> s) & 31)
					hi = maxi(hi, (c >> s) & 31)
				var score := (hi - lo) * sqrt(weight)
				if score > best:
					best = score
					pick = b
					shift = s
		if pick < 0:
			break
		var box: Array = boxes[pick]
		box.sort_custom(func(a: int, b: int) -> bool: return ((a >> shift) & 31) < ((b >> shift) & 31))
		var total := 0
		for c: int in box:
			total += counts[c]
		var sum := 0
		var cut := 0
		while cut < box.size() - 1 and (cut == 0 or sum * 2 < total):
			sum += counts[box[cut]]
			cut += 1
		boxes[pick] = box.slice(0, cut)
		boxes.append(box.slice(cut))
	var out := []
	for box: Array in boxes:
		var sum := Vector3.ZERO
		var total := 0
		for c: int in box:
			sum += Vector3(c & 31, (c >> 5) & 31, (c >> 10) & 31) * counts[c]
			total += counts[c]
		var m := Vector3i((sum / total).round())
		var rgb := m.x | m.y << 5 | m.z << 10
		out.append(rgb if rgb else 0x8000)
	return out


func _nearest(palette: Array, rgb: int) -> int:
	var best := 0
	var best_d := 1 << 30
	for k in palette.size():
		var d := 0
		for s: int in [0, 5, 10]:
			var e := ((int(palette[k]) >> s) & 31) - ((rgb >> s) & 31)
			d += e * e
		if d < best_d:
			best_d = d
			best = k
	return best
