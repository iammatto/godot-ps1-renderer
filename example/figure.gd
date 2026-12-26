extends Node3D
## A person made the PS1 way: rigid tapered parts on a tree of nodes.  There is
## no skinning; to animate, turn the joints.  Faces -Z.

var _torso: Node3D
var _head: Node3D
var _arms: Array[Node3D] = []
var _forearms: Array[Node3D] = []
var _clock := 0.0

@onready var stage: PS1Stage = get_parent()


func _ready() -> void:
	var tint := Vector3(stage.light_at(global_position + Vector3(0, 1, 0), Vector3.BACK)) * 1.25
	var hips := _part(self, Vector3(0, 0.9, 0), func(b: PS1Batch) -> void:
		b.tube([[0.09, 0.158, 0.106, 0], [-0.08, 0.13, 0.09, 0]], 6, "npc_legs0", "", tint))
	_torso = _part(hips, Vector3.ZERO, func(b: PS1Batch) -> void:
		b.tube([[0.49, 0.15, 0.074, 0.005], [0.35, 0.188, 0.114, -0.004], [0.06, 0.16, 0.11, 0.002]], 6, "npc_top1", "npc_back1", tint, true)
		b.tube([[0.6, 0.058, 0.052, 0.014], [0.47, 0.068, 0.062, 0.01]], 3, "npc_skin1", "", tint * 0.86))
	# Five sides put an edge down the face; the last number pushes it out as a nose.
	_head = _part(_torso, Vector3(0, 0.5, 0), func(b: PS1Batch) -> void:
		b.tube([[0.31, 0.066, 0.076, 0.012], [0.215, 0.1, 0.112, 0.004], [0.14, 0.092, 0.104, 0, 0.016], [0.05, 0.05, 0.07, -0.018]],
				5, "npc_head1", "npc_hair1", tint, true, true, "npc_skin1"))
	for s: float in [1.0, -1.0]:
		var thigh := _part(hips, Vector3(0.082 * s, -0.02, 0), func(b: PS1Batch) -> void:
			b.tube([[0, 0.076, 0.08, 0.002], [-0.45, 0.056, 0.062, 0]], 4, "npc_legs0", "", tint))
		_part(thigh, Vector3(0, -0.43, 0), func(b: PS1Batch) -> void:
			b.tube([[0.03, 0.057, 0.064, 0.002], [-0.38, 0.046, 0.052, 0.004]], 4, "npc_legs0", "", tint * 0.94)
			b.box(Vector3(0.1, 0.09, 0.23), Vector3(0, -0.405, -0.06), "npc_shoe", Vector3i(tint)))
		var arm := _part(_torso, Vector3(0.19 * s, 0.44, 0), func(b: PS1Batch) -> void:
			b.tube([[0.04, 0.05, 0.056, 0], [-0.285, 0.042, 0.047, 0]], 4, "npc_back1", "", tint, true))
		_arms.append(arm)
		_forearms.append(_part(arm, Vector3(0, -0.27, 0), func(b: PS1Batch) -> void:
			b.tube([[0.015, 0.043, 0.048, 0], [-0.225, 0.031, 0.036, 0]], 4, "npc_back1", "", tint * 0.95)
			b.tube([[-0.215, 0.024, 0.042, 0], [-0.35, 0.01, 0.03, -0.01]], 4, "npc_skin1", "", tint)))


## One joint, with one rigid mesh hanging from it.
func _part(parent: Node3D, at: Vector3, make: Callable) -> Node3D:
	var b := stage.batch()
	make.call(b)
	var part := b.build()
	part.position = at
	parent.add_child(part)
	return part


func _process(delta: float) -> void:
	_clock += delta
	var breath := sin(_clock * 1.7)
	_torso.rotation = Vector3(0.012 * breath, 0.04 * sin(_clock * 0.5), 0)
	_head.rotation.y = 0.35 * sin(_clock * 0.6)
	_arms[1].rotation.z = -0.1 - 0.01 * breath
	_forearms[1].rotation.x = 0.2
	# Wave now and then.
	var up := smoothstep(0.2, 0.7, sin(_clock * 0.9))
	_arms[0].rotation = Vector3(0.1, 0, lerpf(0.1, 2.3, up))
	_forearms[0].rotation = Vector3(0.2 * (1.0 - up), 0, up * (0.5 + 0.35 * sin(_clock * 9.0)))
