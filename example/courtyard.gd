extends Node3D
## An environment built from code: walls out of 2 m tiles lit by the scene's
## lights, a poster, a tree, and an additive glow.

@onready var stage: PS1Stage = get_parent()


func _ready() -> void:
	var b := stage.batch()
	var light := stage.light_at
	# Back wall, two floors: concrete below, brick above.
	b.tiles(Vector3(-12, 6, -6), Vector3(24, 0, 0), Vector3(0, -4, 0), Vector2i(12, 2), "brick_wall", light)
	b.tiles(Vector3(-12, 2, -6), Vector3(24, 0, 0), Vector3(0, -2, 0), Vector2i(12, 1), "conc_wall", light)
	# Side wall, facing left.
	b.tiles(Vector3(7, 4, -6), Vector3(0, 0, 12), Vector3(0, -4, 0), Vector2i(6, 2), "brick_wall", light)
	# A door and a poster lie on the wall: `bias` sorts them in front of it.
	b.tiles(Vector3(1.6, 2.1, -5.98), Vector3(1.1, 0, 0), Vector3(0, -2.1, 0), Vector2i.ONE, "door", light, 0, 32)
	b.tiles(Vector3(4, 1.9, -5.98), Vector3(0.9, 0, 0), Vector3(0, -1.2, 0), Vector2i.ONE, "poster", light, 0, 32)
	# Tree: a five-sided trunk and crossed cards with cut-out leaves.
	var at := Vector3(4.6, 0, -3.2)
	var t := stage.batch()
	t.tube([[2.2, 0.12, 0.12, 0], [0, 0.2, 0.2, 0]], 5, "bark", "bark", Vector3(light.call(at, Vector3.BACK)))
	for i in 3:
		var side := Vector3(1.4, 0, 0).rotated(Vector3.UP, PI / 3 * i)
		var up := Vector3(0, 2.4, 0)
		var base := Vector3(0, 1.7, 0)
		t.quad([base - side + up, base + side + up, base - side, base + side], "leaves", Rect2i(),
				[light.call(at + up * 1.5, Vector3.BACK)], Vector2i(4, 4), PS1Buffer.TWO_SIDED)
	var tree := t.build()
	tree.position = at
	add_child(tree)
	add_child(b.build())
	# Halo round the lamp: added to what is behind it.
	var g := stage.batch()
	g.quad([Vector3(-0.9, 0.9, 0), Vector3(0.9, 0.9, 0), Vector3(-0.9, -0.9, 0), Vector3(0.9, -0.9, 0)], "glow",
			Rect2i(0, 0, 63, 63), [Vector3i(110, 90, 60)], Vector2i.ONE, PS1Buffer.TWO_SIDED | PS1Buffer.NOFOG, 0, 30)
	var glow := g.build(true)
	glow.position = Vector3(0.9, 3.5, -0.4)
	add_child(glow)
	# Sky: an eight-sided bowl of plain vertex colours.  The group makes it follow
	# the camera, the layer draws it behind everything.  The 4x4 grid matters: the
	# GPU drops polygons over 1023x511 pixels, so big ones must be able to split.
	var s := stage.batch()
	var flags := PS1Buffer.FLAT | PS1Buffer.NOFOG | PS1Buffer.TWO_SIDED
	var low := Vector3i(96, 44, 84)
	var high := Vector3i(14, 14, 44)
	for i in 8:
		var a := Vector3(60, -25, 0).rotated(Vector3.UP, TAU * i / 8)
		var c := Vector3(60, -25, 0).rotated(Vector3.UP, TAU * (i + 1) / 8)
		var top := Vector3(0, 40, 0)
		s.quad([a * 0.6 + top, c * 0.6 + top, a, c], "", Rect2i(), [high, high, low, low], Vector2i(4, 4), flags, PS1Buffer.LAYER_SKY)
		s.quad([top, top, a * 0.6 + top, c * 0.6 + top], "", Rect2i(), [high], Vector2i(4, 4), flags, PS1Buffer.LAYER_SKY)
	var sky := s.build()
	sky.add_to_group("ps1_sky")
	add_child(sky)
