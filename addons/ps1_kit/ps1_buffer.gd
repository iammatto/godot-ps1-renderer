class_name PS1Buffer
extends RefCounted
## The display list: every polygon in the scene, stored as data the shader can
## fetch whole.  Meshes made by PS1Batch contain only (primitive id, slot).

const UNITS := 256.0       # GTE units per metre
const PER_ROW := 256
const TEXELS := 6

# Primitive flags
const FLAT := 1            # vertex colours only, no texture
const NOFOG := 2
const TWO_SIDED := 4

# Sorting layers.  A higher layer is always drawn behind a lower one.
const LAYER_OBJECT := 0
const LAYER_GROUND_UPPER := 1  # raised ground: pavements, platforms
const LAYER_GROUND := 2
const LAYER_SKY := 3

var vram: PS1Vram
var data := PackedFloat32Array()
var count := 0
var dirty := true
var opaque := ShaderMaterial.new()
var additive := ShaderMaterial.new()


func _init(video_memory: PS1Vram) -> void:
	vram = video_memory
	opaque.shader = preload("shaders/ps1_opaque.gdshader")
	additive.shader = preload("shaders/ps1_add.gdshader")


func set_param(param: String, value: Variant) -> void:
	opaque.set_shader_parameter(param, value)
	additive.set_shader_parameter(param, value)


## Depth cueing as libgte's SetFogNearFar() programs it: linear in 1/z.
## No fog if `far_m` is not beyond `near_m`.
func set_fog(near_m: float, far_m: float, h: int, color: Vector3i) -> void:
	var dqa := 0
	var dqb := 0
	if far_m > near_m:
		var n_near := h * 65536.0 / (maxf(near_m, 1.0) * UNITS)
		var n_far := h * 65536.0 / (maxf(far_m, 1.1) * UNITS)
		dqa = maxi(int(-16777216.0 / (n_near - n_far)), -32768) # a 16-bit register
		dqb = int(16777216.0 - n_far * dqa)
	set_param("gte_dqa", dqa)
	set_param("gte_dqb", dqb)
	set_param("gte_far_color", color)


## Sends new polygons and textures to the shader.  PS1Stage calls this for you.
func commit() -> void:
	if vram.dirty:
		vram.commit()
		set_param("vram", vram.texture)
	if dirty:
		var rows := maxi(1, ceili(count / float(PER_ROW)))
		var padded := data.duplicate()
		padded.resize(rows * PER_ROW * TEXELS * 4)
		set_param("prims", ImageTexture.create_from_image(
				Image.create_from_data(PER_ROW * TEXELS, rows, false, Image.FORMAT_RGBAF, padded.to_byte_array())))
		dirty = false
