class_name PS1Crt
extends Node
## Shows the game on a simulated 1990s television.
##
## Add one anywhere in the scene.  It takes the finished low-resolution picture, menus
## included, and redraws it at the window's full size.  Nothing in the scene moves, and
## it works with or without a PS1Stage.  Needs Stretch Mode `viewport`, or `canvas_items`
## to draw the scene at the window's resolution; the television gets 240 lines either way.
##
## What each setting stands for, and where the numbers come from: docs/CRT.md.

enum Model { HOME, PROFESSIONAL }
enum Cable { RGB, S_VIDEO, COMPOSITE }
enum Mask { NONE, APERTURE_GRILLE, SLOT }
enum White { D65, D93 }

@export var enabled := true:
	set(v):
		enabled = v
		_refresh()
## HOME is a living-room set, adjusted by the settings below.  PROFESSIONAL is a studio
## monitor after Sony's PVM-20M4U: a beam so fine that dark gaps show between the lines.
## It is fixed, so the Beam and Tube groups and `curvature` do nothing.
@export var model := Model.HOME:
	set(v):
		model = v
		_refresh()
## How the console is plugged in.  Composite was the cable in the box: it smears color
## and blends the dither.  RGB is the sharpest.
@export var cable := Cable.COMPOSITE:
	set(v):
		cable = v
		_refresh()

@export_group("Beam")
## Width of the beam in dark areas, as a fraction of the line spacing.  At the default
## the lines merge.  Below about 0.35 dark gaps appear, as on a studio monitor.
@export_range(0.2, 0.7, 0.01) var spot_size := 0.45:
	set(v):
		spot_size = v
		_refresh()
## How much wider the beam gets at full brightness.  Each gun widens by its own current,
## red the most.
@export_range(0.0, 0.7, 0.01) var spot_growth := 0.45:
	set(v):
		spot_growth = v
		_refresh()
## Blue phosphor falls behind at high brightness: greys lean blue next to white.
@export_range(0.0, 1.0, 0.01) var blue_saturation := 0.15:
	set(v):
		blue_saturation = v
		_refresh()
## The picture grows by up to this much when the whole frame is bright.
@export_range(0.0, 0.05, 0.001) var breathing := 0.01:
	set(v):
		breathing = v
		_refresh()

@export_group("Glass")
## Light and electrons that stray inside the tube.  1 is the measured amount.
@export_range(0.0, 2.0, 0.05) var glare := 1.0:
	set(v):
		glare = v
		_refresh()
## Bulge of the screen.  0 is flat.
@export_range(0.0, 0.15, 0.005) var curvature := 0.03:
	set(v):
		curvature = v
		_refresh()
## Radius of the corners, as a fraction of the screen's height.
@export_range(0.0, 0.15, 0.005) var corner := 0.03:
	set(v):
		corner = v
		_refresh()

@export_group("Tube")
## Diagonal in inches, for a 4:3 picture.  Sets the scale of the mask and the glow.  A
## wider picture gets a wider tube of the same height.
@export_range(9, 36) var tube_inches := 20.0:
	set(v):
		tube_inches = v
		_refresh()
## The colored stripes.  They need about 3 window pixels for each group of three, and
## fade away in smaller windows instead of making moire.
@export var mask := Mask.APERTURE_GRILLE:
	set(v):
		mask = v
		_refresh()
## Distance between groups of three stripes, in millimetres.
@export_range(0.25, 1.5, 0.01) var mask_pitch := 0.7:
	set(v):
		mask_pitch = v
		_refresh()
@export_range(0.0, 1.0, 0.05) var mask_strength := 1.0:
	set(v):
		mask_strength = v
		_refresh()
## D65 keeps white neutral.  D93 is the bluer white that Japanese sets used.
@export var white := White.D65:
	set(v):
		white = v
		_refresh()

const PASSES: Array[Shader] = [
	preload("shaders/crt_picture.gdshader"),
	preload("shaders/crt_signal.gdshader"),
	preload("shaders/crt_decode.gdshader"),
	preload("shaders/crt_light.gdshader"),
	preload("shaders/crt_glow.gdshader"),
	preload("shaders/crt_beam.gdshader"),
	preload("shaders/crt_screen.gdshader"),
]
enum { PICTURE, SIGNAL, DECODE, LIGHT, GLOW, BEAM, SCREEN }
# Which pass reads which: [reader, name in its shader, pass it reads].
const LINKS := [
	[SIGNAL, "samples", PICTURE],
	[DECODE, "cable_signal", SIGNAL],
	[LIGHT, "current", DECODE],
	[GLOW, "light", LIGHT],
	[BEAM, "current", DECODE],
	[BEAM, "light", LIGHT],
	[SCREEN, "beam", BEAM],
	[SCREEN, "light", LIGHT],
	[SCREEN, "glow", GLOW],
]

const TAPS := 128
const DECODER_TAPS := 32
const SUBCARRIER := 15.0          # clocks of the console per cycle
const MHZ := 53.693175            # clocks per microsecond
const GLASS_MM := 12.0            # thickness of the faceplate
const GLASS_INDEX := 1.52
const GLASS_TINT := 0.55          # light that survives one straight crossing
# Light found in the middle of a 1 cm black spot on a white screen, measured on a
# monochrome and on a color monitor.  The difference is put down to the shadow mask.
const GLARE_MONO := 1.0 / 89.0
const GLARE_COLOR := 1.0 / 25.0
const ELECTRON_REACH := 0.15      # of the screen's height; an estimate

static var _owner: PS1Crt         # there is only one window to draw on

var _window: Window
var _viewports: Array[RID] = []
var _canvases: Array[RID] = []
var _items: Array[RID] = []
var _materials: Array[RID] = []
var _sizes: Array[Vector2i] = []
var _columns := 320               # width of the picture in pixels of 1/240 of its height
var _oversample := 2              # samples of the beam for each of those
var _field_time := 0.0
var _field := 0
var _field_rate := 60.0
var _rate_age := 1.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1001
	_refresh()


func _exit_tree() -> void:
	_stop()


func _enter_tree() -> void:
	if is_node_ready():
		_refresh.call_deferred()


func _process(delta: float) -> void:
	if _viewports.is_empty():
		return
	# The colour subcarrier turns over once per picture sent, about 60 times a second.  It
	# keeps step with the screen and not with the framerate, or the two halves would not
	# cancel to the eye when the game runs faster than the screen.
	_rate_age += delta
	if _rate_age >= 1.0: # the window may have moved to another screen
		_rate_age = 0.0
		_field_rate = _find_field_rate()
	_field_time += delta * _field_rate
	if _field_time >= 0.75:
		_field_time = clampf(_field_time - 1.0, -0.25, 0.25)
		_field = 1 - _field
		for i in [SIGNAL, DECODE]:
			RenderingServer.material_set_param(_materials[i], "field_phase", _field * 0.5)


# The screen's refresh rate, or the part of it nearest to 60: 72 on a 144 Hz screen.
func _find_field_rate() -> float:
	var refresh := DisplayServer.screen_get_refresh_rate(_window.current_screen)
	if not is_finite(refresh) or refresh < 30.0: # some systems do not know
		return 60.0
	return refresh / roundf(refresh / 60.0) if refresh > 60.0 else refresh


## The picture as it appears in the window.  get_viewport().get_texture() still gives
## the console's own picture.
func get_image() -> Image:
	if _viewports.is_empty():
		return null
	return RenderingServer.texture_2d_get(RenderingServer.viewport_get_texture(_viewports[SCREEN]))


func _refresh() -> void:
	if not is_node_ready() or not is_inside_tree():
		return
	if not enabled:
		_stop()
		return
	if _viewports.is_empty():
		_start()
	if not _viewports.is_empty():
		_send_settings()


# The passes are bare RenderingServer viewports, each the parent of the one before it
# because the server draws children first.  The game's own viewport is the innermost.
func _start() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if is_instance_valid(_owner) and _owner != self:
		push_warning("PS1: only one PS1Crt can be on at a time; %s stays off." % get_path())
		return
	_window = get_tree().root
	if _window.content_scale_mode == Window.CONTENT_SCALE_MODE_DISABLED:
		push_warning("PS1: PS1Crt needs Stretch Mode `viewport` or `canvas_items` in Project Settings > Display > Window (see README).")
	_owner = self
	var rs := RenderingServer
	for i in PASSES.size():
		var viewport := rs.viewport_create()
		var canvas := rs.canvas_create()
		var item := rs.canvas_item_create()
		var material := rs.material_create()
		rs.viewport_set_disable_3d(viewport, true)
		rs.viewport_set_use_hdr_2d(viewport, i != SCREEN) # the others need fractions and negatives
		rs.viewport_set_clear_mode(viewport, RenderingServer.VIEWPORT_CLEAR_NEVER)
		rs.viewport_attach_canvas(viewport, canvas)
		rs.canvas_item_set_parent(item, canvas)
		rs.material_set_shader(material, PASSES[i].get_rid())
		rs.canvas_item_set_material(item, material)
		_viewports.append(viewport)
		_canvases.append(canvas)
		_items.append(item)
		_materials.append(material)
		_sizes.append(Vector2i.ZERO)
	for i in PASSES.size():
		if i > 0:
			rs.viewport_set_parent_viewport(_viewports[i - 1], _viewports[i])
		rs.viewport_set_update_mode(_viewports[i], RenderingServer.VIEWPORT_UPDATE_ALWAYS)
		rs.viewport_set_active(_viewports[i], true)
	rs.viewport_set_parent_viewport(_window.get_viewport_rid(), _viewports[PICTURE])
	rs.frame_pre_draw.connect(_before_draw)


func _stop() -> void:
	if _viewports.is_empty():
		return
	var rs := RenderingServer
	rs.frame_pre_draw.disconnect(_before_draw)
	for i in _viewports.size():
		rs.free_rid(_items[i])
		rs.free_rid(_materials[i])
		rs.free_rid(_canvases[i])
	if is_instance_valid(_window):
		var root := _window.get_viewport_rid()
		rs.viewport_set_parent_viewport(root, RID())
		rs.viewport_set_update_mode(root, RenderingServer.VIEWPORT_UPDATE_WHEN_VISIBLE)
		# Ask the window to put its own picture back on the screen.
		_window.content_scale_factor = _window.content_scale_factor
	for v in _viewports:
		rs.free_rid(v)
	for list: Array in [_viewports, _canvases, _items, _materials, _sizes]:
		list.clear()
	_owner = null


func _send_settings() -> void:
	var professional := model == Model.PROFESSIONAL
	var spot := 0.20 if professional else spot_size
	var growth := 0.22 if professional else spot_growth
	var height_mm := (20.0 if professional else tube_inches) * 25.4 * 0.6
	var width_mm := height_mm * _columns / 240.0
	# Beam samples must be closer together than a fine spot is wide.
	_oversample = 4 if spot < 0.3 else 2
	var widest := sqrt(spot * spot + growth * growth * pow(1.5, 0.75)) # red at full current
	var glass := _glass_radii()
	var outside := 0 # taps that land beyond the edge of a 1 cm spot
	for r in glass:
		outside += int(r > 5.0)
	var glass_part := GLARE_MONO * TAPS / outside * glare
	var electron_part := (GLARE_COLOR - GLARE_MONO) * glare
	var taps := PackedVector4Array()
	for i in TAPS:
		# Evenly spread angles; the two sets are turned against each other.
		var turn := Vector2.from_angle(i * 2.39996323) * Vector2(240.0 / _columns, 1.0)
		var g := turn * glass[i] / height_mm
		var e := turn * _electron_radius((i + 0.5) / TAPS) * ELECTRON_REACH
		taps.append(Vector4(g.x, g.y, -e.x, -e.y))

	var decoder := _decoder_weights()

	var settings := {
		"cable": cable, "field_phase": _field * 0.5,
		"picture_is_linear": _window.use_hdr_2d,
		"decoder": decoder[0], "carrier_gain": decoder[1],
		"taps": taps, "glass_part": glass_part, "electron_part": electron_part,
		"line_clocks": _columns * 8.0, "cell_width": _oversample * 2,
		"spot": spot, "spot_growth": growth, "reach": ceili(2.6 * widest * _oversample),
		"saturation": blue_saturation, "breathing": 0.0 if professional else breathing,
		"curvature": 0.015 if professional else curvature, "corner": corner,
		"mask_type": Mask.APERTURE_GRILLE if professional else mask,
		"mask_strength": 1.0 if professional else mask_strength,
		"triads": width_mm / (0.31 if professional else mask_pitch),
		"to_srgb": _phosphor_matrix(),
	}
	for m in _materials:
		for key: String in settings:
			RenderingServer.material_set_param(m, key, settings[key])


# Runs just before drawing, after the window has settled its size.
func _before_draw() -> void:
	var rs := RenderingServer
	var root := _window.get_viewport_rid()
	var picture := _window.get_visible_rect().size # in the console's pixels, however finely drawn
	var window := _window.size
	if picture.x < 2 or picture.y < 2 or window.x < 2 or window.y < 2:
		return
	var lines := roundi(picture.y)
	var columns := roundi(picture.x / picture.y * 120.0) * 2
	if columns != _columns:
		_columns = columns
		_send_settings()
	var sizes: Array[Vector2i] = [
		Vector2i(columns * 4, lines),
		Vector2i(columns * 4, lines),
		Vector2i(columns * _oversample, lines),
		Vector2i(columns / 2, maxi(lines / 2, 2)),
		Vector2i(maxi(columns / 4, 2), maxi(lines / 4, 2)), # smooth, so it can be small
		Vector2i(window.x, lines * 2),
		window,
	]
	for i in sizes.size():
		if _sizes[i] != sizes[i]:
			_sizes[i] = sizes[i]
			rs.viewport_set_size(_viewports[i], sizes[i].x, sizes[i].y)
			rs.canvas_item_clear(_items[i])
			rs.canvas_item_add_rect(_items[i], Rect2(Vector2.ZERO, sizes[i]), Color.WHITE)
	# Again on each frame: resizing gives these textures new contents, and makes the
	# window claim the screen back.
	rs.material_set_param(_materials[PICTURE], "lines", lines)
	rs.material_set_param(_materials[PICTURE], "picture", rs.viewport_get_texture(root))
	for link: Array in LINKS:
		rs.material_set_param(_materials[link[0]], link[1], rs.viewport_get_texture(_viewports[link[2]]))

	var shown := picture * minf(float(window.x) / picture.x, float(window.y) / picture.y)
	var corner_at := ((Vector2(window) - shown) / 2.0).floor()
	for i in [BEAM, SCREEN]:
		rs.material_set_param(_materials[i], "picture_rect", Vector4(corner_at.x, corner_at.y, shown.x, shown.y))
		rs.material_set_param(_materials[i], "window_size", Vector2(window))

	rs.viewport_set_update_mode(root, RenderingServer.VIEWPORT_UPDATE_ALWAYS)
	rs.viewport_attach_to_screen(root, Rect2(), DisplayServer.INVALID_WINDOW_ID)
	rs.viewport_attach_to_screen(_viewports[SCREEN], Rect2(Vector2.ZERO, window), _window.get_window_id())


# The television's filters, as weights for the 32 cable samples around each output sample.
# Outputs always fall at the same place between cable samples, so one set does for all.
# Returns the weights, and how much of the subcarrier the brightness filter lets by.
func _decoder_weights() -> Array:
	var here := 4.0 / _oversample # clocks from the start of the line to the first output
	var first := floorf(here / 2.0 + 0.75) - DECODER_TAPS / 2.0
	var luma_width := _filter_width([6.0, 5.0, 4.2][cable])
	var chroma_width := _filter_width(0.6)
	var luma := PackedFloat64Array()
	var chroma := PackedFloat64Array()
	var luma_sum := 0.0
	var chroma_sum := 0.0
	for i in DECODER_TAPS:
		var t := (first + i + 0.5) * 2.0 - here
		luma.append(exp(-0.5 * t * t / (luma_width * luma_width)))
		chroma.append(exp(-0.5 * t * t / (chroma_width * chroma_width)))
		luma_sum += luma[i]
		chroma_sum += chroma[i]
	var weights := PackedVector4Array()
	var carrier_gain := 0.0
	for i in DECODER_TAPS:
		var turn := TAU * ((first + i + 0.5) * 2.0 - here) / SUBCARRIER
		var c := 2.0 * chroma[i] / chroma_sum
		weights.append(Vector4(luma[i] / luma_sum, c * sin(turn), c * cos(turn), 0.0))
		carrier_gain += luma[i] / luma_sum * cos(turn)
	return [weights, carrier_gain]


# Gaussian low-pass that is 3 dB down at `mhz`; returns its width in clocks.
func _filter_width(mhz: float) -> float:
	return 0.1325 / mhz * MHZ


# How far light travels sideways, in mm, when it leaves the phosphor, reflects off the
# front of the glass and comes back.  Past 41 degrees all of it reflects, which makes the
# ring seen around bright things, 3.5 times as wide as the glass is thick.
# Returns TAPS distances that each carry the same amount of light.
func _glass_radii() -> PackedFloat64Array:
	const STEPS := 2000
	var total := 0.0
	var sums := PackedFloat64Array()
	for i in STEPS:
		var a := (i + 0.5) / STEPS * PI / 2.0
		total += _fresnel(a) * sin(a) * cos(a) * pow(GLASS_TINT, 2.0 / cos(a))
		sums.append(total)
	var radii := PackedFloat64Array()
	for i in TAPS:
		var at := sums.bsearch((i + 0.5) / TAPS * total)
		radii.append(2.0 * GLASS_MM * tan((at + 0.5) / STEPS * PI / 2.0))
	return radii


# Part of the light reflected at the front of the glass, for an angle inside it.
func _fresnel(angle: float) -> float:
	var s := GLASS_INDEX * sin(angle)
	if s >= 1.0:
		return 1.0
	var inner := cos(angle)
	var outer := sqrt(1.0 - s * s)
	var a := (GLASS_INDEX * inner - outer) / (GLASS_INDEX * inner + outer)
	var b := (inner - GLASS_INDEX * outer) / (inner + GLASS_INDEX * outer)
	return (a * a + b * b) / 2.0


# Radius that holds `part` of a disc whose brightness falls off as exp(-r).
func _electron_radius(part: float) -> float:
	var low := 0.0
	var high := 20.0
	for i in 30:
		var mid := (low + high) / 2.0
		if 1.0 - exp(-mid) * (1.0 + mid) < part:
			low = mid
		else:
			high = mid
	return low


# From the light of the tube's phosphors to the sRGB of a modern display.
func _phosphor_matrix() -> Basis:
	var white_at := Vector2(0.3127, 0.3290) if white == White.D65 else Vector2(0.283, 0.298)
	var tube := _to_xyz(Vector2(0.630, 0.340), Vector2(0.310, 0.595), Vector2(0.155, 0.070), white_at)
	var srgb := _to_xyz(Vector2(0.64, 0.33), Vector2(0.30, 0.60), Vector2(0.15, 0.06), Vector2(0.3127, 0.3290))
	var m := srgb.inverse() * tube
	var brightest := m * Vector3.ONE
	return m.scaled(Vector3.ONE / maxf(brightest.x, maxf(brightest.y, brightest.z)))


func _to_xyz(r: Vector2, g: Vector2, b: Vector2, w: Vector2) -> Basis:
	var m := Basis(_xyz(r), _xyz(g), _xyz(b))
	var amounts := m.inverse() * _xyz(w)
	return Basis(m.x * amounts.x, m.y * amounts.y, m.z * amounts.z)


func _xyz(c: Vector2) -> Vector3:
	return Vector3(c.x, c.y, 1.0 - c.x - c.y) / c.y
