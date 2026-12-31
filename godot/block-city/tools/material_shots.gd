extends "res://tools/fracture_shots.gd"
## Close-ups of surfaces, for checking materials by eye: what cracks look like on concrete and brick, what a broken
## end and the chunks of a break look like inside (piece.gdshader's break_style), and the street's asphalt up close.
## The same yard of test members as tools/fracture_shots.gd, with the camera a metre or so away. Needs a window
## (xvfb-run on a machine without a screen) and a fixed frame rate:
##
##   xvfb-run -s "-screen 0 1920x1080x24" godot --path godot/block-city --resolution 1280x720 --fixed-fps 60 \
##       --script res://tools/material_shots.gd -- <folder> [--only cracks,brick,end,rubble,timber]


func _setup() -> void:
	super._setup()
	# The yard's own pictures are queued by the base; these replace them.
	queue.clear()
	# Cracks on a concrete column a metre away, well damaged.
	_still("cracks", "column", 0.75, Vector3(0, 0.3, 0), Vector3(0.45, 1.7, 1.15), Vector3(0.0, 1.55, 0.0))
	# Brick cracking along its mortar.
	_still("brick", "brick", 0.8, Vector3(0, 0.1, 0), Vector3(14.6, 1.4, 1.2), Vector3(14.37, 1.3, 0.0))
	# The column's broken end and the chunks round its foot, three seconds after it broke.
	_broken("end", "column", Vector3(0, -0.85, 0), Vector3(0, -1.0, -1.5), Vector3(0.55, 1.25, 1.05), Vector3(0.0, 0.55, 0.1))
	# The slab punched through: chunks and slabs of concrete lying on the asphalt.
	_broken("rubble", "slab", Vector3(0.2, 0, 0.1), Vector3(0, -6.0, 0), Vector3(19.2, 1.25, 1.9), Vector3(19.85, 0.0, 0.0))
	# The timber beam broken in two, lying under the posts: its splintered ends.
	_broken("timber", "timber", Vector3(0.1, 0, 0), Vector3(0, -2.0, 0), Vector3(9.0, 1.3, 1.5), Vector3(9.6, 0.15, 0.0))
	queue.append(["do", func(): quit(0)])


func _wanted(name: String) -> bool:
	return only.is_empty() or only.has(name)


## A still of the named member damaged `dmg`, its cracks gathered at `gave` (from its centre).
func _still(name: String, member: String, dmg: float, gave: Vector3, eye: Vector3, look: Vector3) -> void:
	if not _wanted(name):
		return
	var i: int = named[member]
	queue.append(["do", func():
		cam.global_transform = Transform3D(Basis.looking_at(look - eye, Vector3.UP), AT + eye)
		pw.damage[i] = dmg
		pw._set_hot(i, gave)
		pw._show_damage(i)])
	queue.append(["steps", 20])
	queue.append(["shot", name])
	queue.append(["do", func():
		pw.damage[i] = 0.0
		pw._show_damage(i)])


## The named member broken at `gave`, thrown with `vel`, pictured three seconds on.
func _broken(name: String, member: String, gave: Vector3, vel: Vector3, eye: Vector3, look: Vector3) -> void:
	if not _wanted(name):
		return
	var i: int = named[member]
	queue.append(["do", func():
		cam.global_transform = Transform3D(Basis.looking_at(look - eye, Vector3.UP), AT + eye)
		pw.damage[i] = 0.45
		pw._set_hot(i, gave)
		pw.hot_at[i] = gave
		pw.destroy(i, vel, 1.0)])
	queue.append(["steps", 180])
	queue.append(["do", _clear_air])
	queue.append(["shot", name])
