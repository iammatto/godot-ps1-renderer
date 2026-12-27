extends Camera3D
## Fly about, and switch each PS1 quirk off and on with keys 1 to 5.
## 6 changes the television and 7 its cable.  8 makes the picture wider, and 9 draws it at
## the window's resolution instead of the console's.  0 shows the framerate.

const SWITCHES: Array[StringName] = [&"affine_textures", &"integer_vertices", &"dither", &"polygon_sorting", &"split_near"]
const NAMES: Array[String] = ["WARPING", "WOBBLE", "DITHER", "SORTING", "SPLITTING"]
const MODELS: Array[String] = ["HOME", "PROFESSIONAL"] # in the order of PS1Crt.Model
const CABLES: Array[String] = ["RGB", "S-VIDEO", "COMPOSITE"] # in the order of PS1Crt.Cable

const NARROW := Vector2i(320, 240)
const WIDE := Vector2i(426, 240) # 16:9 with the same square pixels

@onready var stage: PS1Stage = $"../PS1Stage"
@onready var crt: PS1Crt = $"../PS1Crt"
@onready var help: Label = $"../Help"

var _show_fps := false
var _pixel := 0.0                # wanted size of a console pixel, in window pixels
var _last_size := Vector2i.ZERO  # what _set_picture() made of the window


func _ready() -> void:
	_show_state()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotation.y -= event.screen_relative.x * 0.003
		rotation.x = clampf(rotation.x - event.screen_relative.y * 0.003, -1.5, 1.5)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif event.keycode >= KEY_1 and event.keycode <= KEY_5:
			var quirk := SWITCHES[event.keycode - KEY_1]
			stage.set(quirk, not stage.get(quirk))
		elif event.keycode == KEY_6:
			_next_television()
		elif event.keycode == KEY_7:
			crt.cable = (crt.cable + 1) % PS1Crt.Cable.size() as PS1Crt.Cable
		elif event.keycode == KEY_8:
			_set_picture(NARROW if stage.screen == WIDE else WIDE)
		elif event.keycode == KEY_9:
			var window := get_window()
			window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT if _is_native() else Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		elif event.keycode == KEY_0:
			_show_fps = not _show_fps
		_show_state()


func _next_television() -> void: # home, professional, off
	if not crt.enabled:
		crt.model = PS1Crt.Model.HOME
		crt.enabled = true
	elif crt.model == PS1Crt.Model.HOME:
		crt.model = PS1Crt.Model.PROFESSIONAL
	else:
		crt.enabled = false


# Changes the console's picture, and the window with it so that pixels keep their size.
# They only shrink if the screen is too narrow, and the window keeps the picture's shape.
func _set_picture(size: Vector2i) -> void:
	var window := get_window()
	var old := Vector2(window.content_scale_size)
	stage.screen = size
	window.content_scale_size = size
	if Engine.is_embedded_in_editor():
		push_warning("The editor's Game tab cannot be resized, so there will be black bars. Turn off \"Embed Game on Next Play\" there.")
		return
	if window.mode != Window.MODE_WINDOWED:
		return
	if window.size != _last_size: # first time, or resized by hand since
		_pixel = minf(window.size.x / old.x, window.size.y / old.y)
	var room := DisplayServer.screen_get_usable_rect(window.current_screen)
	var middle := window.position + window.size / 2
	_last_size = Vector2i((Vector2(size) * minf(_pixel, float(room.size.x) / size.x)).round())
	window.size = _last_size
	window.position.x = clampi(middle.x - _last_size.x / 2, room.position.x, room.end.x - _last_size.x)


func _is_native() -> bool:
	return get_window().content_scale_mode == Window.CONTENT_SCALE_MODE_CANVAS_ITEMS


func _show_state() -> void:
	var lines: Array[String] = ["WASD + MOUSE, Q/E DOWN/UP, ESC"]
	for i in SWITCHES.size():
		lines.append("%d %s: %s" % [i + 1, NAMES[i], _on_off(stage.get(SWITCHES[i]))])
	lines.append("6 TELEVISION: " + (MODELS[crt.model] if crt.enabled else "OFF"))
	lines.append("7 CABLE: " + CABLES[crt.cable])
	lines.append("8 ASPECT: " + ("16:9" if stage.screen == WIDE else "4:3"))
	lines.append("9 RESOLUTION: " + ("NATIVE" if _is_native() else "LOW"))
	lines.append("0 FPS: " + (str(roundi(Engine.get_frames_per_second())) if _show_fps else "OFF"))
	help.text = "\n".join(lines)


func _on_off(on: bool) -> String:
	return "ON" if on else "OFF"


func _process(delta: float) -> void:
	if _show_fps:
		_show_state()
	var move := Vector3(_axis(KEY_A, KEY_D), _axis(KEY_Q, KEY_E), _axis(KEY_W, KEY_S))
	position += global_basis * move * 3.0 * delta


func _axis(minus: Key, plus: Key) -> float:
	return float(Input.is_physical_key_pressed(plus)) - float(Input.is_physical_key_pressed(minus))
