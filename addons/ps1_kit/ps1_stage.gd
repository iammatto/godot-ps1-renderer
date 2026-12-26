class_name PS1Stage
extends Node3D
## Everything under this node is drawn the way a PlayStation would draw it.
##
## In the editor your models look normal.  When the scene starts, every
## MeshInstance3D below is converted and every light below is baked into vertex
## colours.  Put a node in one of these groups to change how it (and everything
## under it) is treated:
##
##   ps1_ground        floor: always drawn behind objects
##   ps1_ground_upper  raised floor: behind objects, in front of ps1_ground
##   ps1_sky           behind everything, and follows the camera
##   ps1_decal         drawn as if 2 m nearer, so it beats the surface it lies on
##   ps1_unlit         ignores lights;  ps1_nofog ignores fog
##   ps1_skip          left alone (drawn by Godot as usual)

## Images here can be used by name from code.  Not needed for textures in materials.
@export_dir var texture_folder := ""
## The console's picture in pixels.  Must match the viewport size in Project Settings >
## Display > Window.  A wider one shows more at the sides: 426x240 is 16:9.
@export var screen := Vector2i(320, 240):
	set(v):
		screen = v
		_apply()
## Distance to the projection plane in pixels.  Larger is more zoomed in.
## This sets the camera's field of view, so change it here and not on the camera.
@export_range(80, 1000) var focal_length := 208:
	set(v):
		focal_length = v
		_apply()
## Polygons longer than this many metres are cut up when converted.
@export_range(0.5, 16.0) var max_polygon := 4.0
## Images larger than this are shrunk.  64 is typical, 256 is the hardware's limit.
@export_enum("32:32", "64:64", "128:128", "256:256") var max_texture_size := 128

@export_group("Light and fog")
## Light everywhere.  White leaves textures as painted; darken it to let lamps show.
@export var ambient := Color.WHITE
@export var fog_color := Color.BLACK:
	set(v):
		fog_color = v
		_apply()
## Where fog begins, in metres.  At least 1.
@export var fog_start := 0.0:
	set(v):
		fog_start = v
		_apply()
## Where fog is solid, in metres.  0 turns fog off.
@export var fog_end := 0.0:
	set(v):
		fog_end = v
		_apply()

@export_group("Near polygons")
## Cut polygons finer when they are close, as PS1 games did to limit warping.
@export var split_near := true:
	set(v):
		split_near = v
		_apply()
## Closer than this many metres: cells of about half a metre.
@export var split_full := 3.0:
	set(v):
		split_full = v
		_apply()
## Closer than this many metres: half as many cells each way.
@export var split_half := 7.0:
	set(v):
		split_half = v
		_apply()

@export_group("Hardware quirks")
@export var affine_textures := true:
	set(v):
		affine_textures = v
		_apply()
@export var integer_vertices := true:
	set(v):
		integer_vertices = v
		_apply()
@export var dither := true:
	set(v):
		dither = v
		_apply()
@export var polygon_sorting := true:
	set(v):
		polygon_sorting = v
		_apply()

var buffer: PS1Buffer

var _lights: Array[Light3D] = []
var _sky: Array[Node3D] = []


func _enter_tree() -> void: # before the children's _ready(), so they can use us
	if buffer:
		return
	var vram := PS1Vram.new()
	vram.max_size = max_texture_size
	if texture_folder:
		vram.add_folder(texture_folder)
	buffer = PS1Buffer.new(vram)
	_find_lights()
	_apply()
	process_priority = 1000 # after everything that moves the camera


func _ready() -> void:
	convert_tree(self)
	buffer.commit()
	var actual := Vector2i(get_viewport().get_visible_rect().size)
	if actual != screen:
		push_warning("PS1: the viewport is %s but PS1Stage.screen is %s. Set the viewport size and stretch mode in Project Settings > Display > Window (see README)." % [actual, screen])


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam:
		cam.keep_aspect = Camera3D.KEEP_HEIGHT
		cam.fov = rad_to_deg(2.0 * atan(screen.y / 2.0 / focal_length)) # for culling only
		for s in _sky:
			if is_instance_valid(s):
				s.global_position = cam.global_position
	if buffer.dirty or buffer.vram.dirty:
		buffer.commit()


## Starts a new mesh to be built from code.
func batch() -> PS1Batch:
	return PS1Batch.new(buffer)


## Converts a node and everything under it.  Call this for things added after the
## scene has started, once they are in the tree.  To spawn many copies, convert
## one and duplicate() it: copies share the polygons.
func convert_tree(node: Node) -> void:
	_find_lights()
	if node is Node3D and node != self and node.is_in_group(&"ps1_sky") and node not in _sky:
		_sky.append(node)
	for n: Node3D in node.find_children("*", "Node3D", true, false):
		if n.is_in_group(&"ps1_sky") and n not in _sky:
			_sky.append(n)
	var meshes := node.find_children("*", "MeshInstance3D", true, false)
	if node is MeshInstance3D:
		meshes.append(node)
	for m: MeshInstance3D in meshes:
		if not tagged(m, &"ps1_skip"):
			PS1Converter.convert(self, m)


## Is this node, or anything between it and the stage, in `group`?
func tagged(node: Node, group: StringName) -> bool:
	while node and node != self:
		if node.is_in_group(group):
			return true
		node = node.get_parent()
	return false


## The light arriving at a point, from `ambient` and the lights under this node.
## 128 is "texture as painted".  There are no shadows.
func light_at(at: Vector3, normal: Vector3) -> Vector3i:
	var sum := Vector3(ambient.r, ambient.g, ambient.b)
	for l in _lights:
		if not l.is_visible_in_tree():
			continue
		var strength := 0.0
		if l is DirectionalLight3D:
			strength = maxf(0.0, normal.dot(l.global_basis.z.normalized()))
		else:
			var to := l.global_position - at
			var reach: float = l.omni_range if l is OmniLight3D else l.spot_range
			var near := 1.0 - to.length_squared() / (reach * reach)
			if near > 0.0:
				var dir := to.normalized()
				strength = near * near * maxf(0.0, 0.25 + 0.75 * normal.dot(dir))
				if l is SpotLight3D:
					var edge := cos(deg_to_rad(l.spot_angle))
					strength *= smoothstep(edge, lerpf(edge, 1.0, 0.3), dir.dot(l.global_basis.z.normalized()))
		sum += Vector3(l.light_color.r, l.light_color.g, l.light_color.b) * l.light_energy * strength
	return Vector3i((sum * 128.0).clamp(Vector3.ZERO, Vector3(255, 255, 255)))


func _find_lights() -> void:
	_lights.assign(find_children("*", "Light3D", true, false))


func _apply() -> void:
	if buffer == null:
		return
	buffer.set_param("screen_size", screen)
	buffer.set_param("gte_h", focal_length)
	buffer.set_fog(fog_start, fog_end, focal_length, Vector3i(fog_color.r8, fog_color.g8, fog_color.b8))
	buffer.set_param("split_near_polys", split_near)
	buffer.set_param("split_full", int(split_full * PS1Buffer.UNITS))
	buffer.set_param("split_half", int(split_half * PS1Buffer.UNITS))
	buffer.set_param("hw_affine", affine_textures)
	buffer.set_param("hw_snap", integer_vertices)
	buffer.set_param("hw_dither", dither)
	buffer.set_param("hw_sort", polygon_sorting)
