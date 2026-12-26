extends Camera3D
## Fly about, and switch each PS1 quirk off and on with keys 1 to 5.
## 6 switches the television off and on, and 7 changes how the console is plugged in.

const SWITCHES: Array[StringName] = [&"affine_textures", &"integer_vertices", &"dither", &"polygon_sorting", &"split_near"]
const NAMES: Array[String] = ["WARPING", "WOBBLE", "DITHER", "SORTING", "SPLITTING"]
const CABLES: Array[String] = ["RGB", "S-VIDEO", "COMPOSITE"] # in the order of PS1Crt.Cable

@onready var stage: PS1Stage = $"../PS1Stage"
@onready var crt: PS1Crt = $"../PS1Crt"
@onready var help: Label = $"../Help"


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
			crt.enabled = not crt.enabled
		elif event.keycode == KEY_7:
			crt.cable = (crt.cable + 1) % PS1Crt.Cable.size() as PS1Crt.Cable
		_show_state()


func _show_state() -> void:
	var lines: Array[String] = ["WASD + MOUSE, Q/E DOWN/UP, ESC"]
	for i in SWITCHES.size():
		lines.append("%d %s: %s" % [i + 1, NAMES[i], _on_off(stage.get(SWITCHES[i]))])
	lines.append("6 TELEVISION: " + _on_off(crt.enabled))
	lines.append("7 CABLE: " + CABLES[crt.cable])
	help.text = "\n".join(lines)


func _on_off(on: bool) -> String:
	return "ON" if on else "OFF"


func _process(delta: float) -> void:
	var move := Vector3(_axis(KEY_A, KEY_D), _axis(KEY_Q, KEY_E), _axis(KEY_W, KEY_S))
	position += global_basis * move * 3.0 * delta


func _axis(minus: Key, plus: Key) -> float:
	return float(Input.is_physical_key_pressed(plus)) - float(Input.is_physical_key_pressed(minus))
