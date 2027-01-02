class_name Overlays
extends Node3D
## Overlays that show what the structural check sees, over the block as it stands and as it comes down: how hard each
## piece is working (stress), the weight it carries (load), the way that weight goes down to the ground (load paths),
## whether each piece is held, at risk, giving or falling (supports), and shear and bending on their own.
##
## Every standing piece of the structure gets a slightly larger see-through box over it, coloured for the mode, drawn
## from one multimesh with a colour per instance; the normal materials underneath are left alone. Load paths are thin
## beams from each piece to the piece that takes most of its weight (thicker for more weight), drawn through walls so
## the whole path shows. The insides (partitions, furniture, ceilings, lights), glass and trim are left out: they hold
## up nothing of the structure. The drawing is rebuilt whenever the structural check finishes a run (StructureSolver.
## shown()), at most ten times a second, and falling pieces are followed every frame in the supports mode. Off, it
## draws nothing and does no work at all.

const MODES := ["off", "stress", "load", "paths", "joints", "shear", "bending", "members", "sag"]
const NAMES := {"off": "Off", "stress": "Stress", "load": "Load carried", "paths": "Load paths", "joints": "Supports",
	"shear": "Shear", "bending": "Bending", "members": "Members", "sag": "Sag"}
## One line for the legend: what the colours mean.
const HELP := {
	"stress": "How hard each piece works: the worst of crushing, bending and shear, against what it holds",
	"load": "The weight each piece holds up, its own included",
	"paths": "Where each piece's weight goes, down to the ground; thicker carries more",
	"joints": "Whether each piece is still held up, and the connections that have torn",
	"shear": "Weight passed sideways through a joint, against what the joint holds",
	"bending": "Bending at a piece's worst joint, against what that joint holds",
	"members": "What each piece is in the building's frame: columns, beams, braces, walls, floors and foundations",
	"sag": "How far each piece bows down between what holds it (frame check only; plastic hinges and cracks in their own colours)",
}
## Members: the colour of each kind of member (Members.ROLES), grouped as the legend names them.
const MEMBER_GROUPS := [
	["Columns", Color(0.2, 0.45, 0.95), ["column", "stud", "pile"]],
	["Beams and girders", Color(0.15, 0.8, 0.85), ["girder", "beam", "joist", "rafter", "purlin", "ridge"]],
	["Transfer girders, lintels", Color(0.95, 0.3, 0.85), ["transfer", "lintel"]],
	["Braces", Color(1.0, 0.55, 0.1), ["brace"]],
	["Shear and core walls", Color(0.6, 0.35, 0.95), ["shear_wall", "retaining_wall"]],
	["Bearing walls", Color(0.85, 0.3, 0.2), ["bearing_wall"]],
	["Infill", Color(0.6, 0.6, 0.6), ["infill", "sheathing"]],
	["Floors", Color(0.95, 0.9, 0.55), ["deck"]],
	["Foundations", Color(0.25, 0.7, 0.3), ["footing", "pile_cap", "grade_beam", "raft"]],
]
const MEMBER_NONE := Color(0.35, 0.35, 0.4)
## Sag: the ramp runs from none to this much bow (m), the frame check's own figure (FrameSolver.sag), not the drawn one.
const SAG_FULL := 0.05
const HINGE_COLOR := Color(0.2, 0.75, 1.0)
const CRACK_COLOR := Color(0.85, 0.85, 0.85)
## The load ramp runs on a log scale between these (tonnes).
const LOAD_MIN := 0.1
const LOAD_MAX := 1000.0
## Boxes are drawn this much larger than their piece (a fraction, and metres), so they sit just outside its faces.
const INFLATE := 1.02
const INFLATE_ADD := 0.03
## The most falling pieces followed in the supports mode.
const MAX_FALLING := 800
## Falling pieces are followed at most this often (seconds): a thirtieth of a second looks smooth enough for a guide.
const FOLLOW_EVERY := 1.0 / 30.0
const REBUILD_EVERY := 0.1

## Supports: held (working under AT_RISK of its capacity), at risk, giving (over its capacity, about to fail), falling.
const AT_RISK := 0.6
const JOINT_COLORS := {"held": Color(0.25, 0.85, 0.35), "risk": Color(1.0, 0.72, 0.15), "giving": Color(0.95, 0.15, 0.12),
	"falling": Color(0.6, 0.3, 0.9)}
## Supports: a torn connection (PieceWorld.torn) is marked by a small cube at the middle of the joint face, drawn
## through walls, for as long as one of its two pieces still stands.
const TORN_COLOR := Color(1.0, 0.25, 0.95)
const TORN_SIZE := 0.32
const MAX_TORN := 2000
## How many torn joints were drawn last (for the tests).
var torn_drawn := 0

var pw: PieceWorld
var mode := "off"
var boxes: MultiMeshInstance3D
var lines: MultiMeshInstance3D
var box_mat: StandardMaterial3D
var line_mat: StandardMaterial3D
var _runs := -1
var _since := 0.0
var _follow_wait := 0.0
var _falling: PackedInt32Array = PackedInt32Array()   # pieces drawn as falling, with their slots after the standing ones
var _fall_from := 0
## Time spent on the last rebuild, and on the last frame's following of falling pieces (milliseconds).
var last_build_ms := 0.0
var last_follow_ms := 0.0
## What was drawn last: [piece, slot] lists for the tests.
var drawn: PackedInt32Array = PackedInt32Array()
var buf := PackedFloat32Array()     # the boxes' multimesh buffer, as last written
var _cands := PackedInt32Array()    # the pieces of the structure that can get a box (see _shown_piece)
var _cands_of: PieceWorld
var path_from: PackedInt32Array = PackedInt32Array()
var path_to: PackedInt32Array = PackedInt32Array()


func _init() -> void:
	name = "Overlays"
	box_mat = _material(false)
	line_mat = _material(true)
	boxes = _layer(box_mat)
	lines = _layer(line_mat)


func _material(through: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_BACK
	m.no_depth_test = through
	m.render_priority = 2 if through else 1
	return m


func _layer(m: StandardMaterial3D) -> MultiMeshInstance3D:
	var mi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	box.material = m
	mm.mesh = box
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# On the standing pieces' layer, which the particles' landing map leaves out (pieces.gd), so chips don't land on it.
	mi.layers = PieceWorld.STANDING_LAYER
	mi.visible = false
	add_child(mi)
	return mi


## The block to show (a new one after every rebuild or map).
func set_world(p: PieceWorld) -> void:
	pw = p
	_runs = -1
	if mode != "off":
		_rebuild()


func set_mode(m: String) -> void:
	if not MODES.has(m):
		return
	mode = m
	_runs = -1
	if m == "off":
		_clear()
	else:
		_rebuild()


## The next mode (or the one before, with back), off included.
func cycle(back := false) -> String:
	var k := MODES.find(mode)
	set_mode(MODES[posmod(k + (-1 if back else 1), MODES.size())])
	return mode


func _clear() -> void:
	for mi in [boxes, lines]:
		mi.multimesh.instance_count = 0
		mi.visible = false
	drawn = PackedInt32Array()
	buf = PackedFloat32Array()
	path_from = PackedInt32Array()
	path_to = PackedInt32Array()
	_falling = PackedInt32Array()


func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_frame_draw(dt)
	Perf.add("overlays.draw", Time.get_ticks_usec() - t0)


func _frame_draw(dt: float) -> void:
	if mode == "off" or pw == null or not is_instance_valid(pw) or pw.solver == null:
		return
	_since += dt
	var r: int = pw.solver.runs
	if r != _runs and _since >= REBUILD_EVERY:
		_rebuild()
	elif not _falling.is_empty():
		_follow_wait -= dt
		if _follow_wait <= 0.0:
			_follow_wait = FOLLOW_EVERY
			_follow()


## Everything drawn again from the last run of the structural check. The multimeshes are filled through their buffers
## in one go (12 floats of transform and 4 of colour per box), which is several times quicker than a call per box.
func _rebuild() -> void:
	_since = 0.0
	if pw == null or not is_instance_valid(pw) or pw.solver == null:
		_clear()
		return
	var t0 := Time.get_ticks_usec()
	var sv: StructureSolver = pw.solver
	var s := sv.shown()
	_runs = sv.runs
	var n := pw.pieces.size()
	if _cands_of != pw:
		_cands_of = pw
		_cands = PackedInt32Array()
		for i in n:
			if _shown_piece(i):
				_cands.append(i)
	var util: PackedFloat32Array = s.get("util", sv.util)
	var load: PackedFloat32Array = s.get("load", PackedFloat32Array())
	var crush: PackedFloat32Array = s.get("crush", PackedFloat32Array())
	var bend: PackedFloat32Array = s.get("bend", PackedFloat32Array())
	var shear: PackedFloat32Array = s.get("shear", PackedFloat32Array())
	var held: PackedInt32Array = s.get("holder", PackedInt32Array())
	var over: Dictionary = s.get("over", {})
	var sagged: PackedFloat32Array = s.get("sag", PackedFloat32Array())
	var fl: PackedByteArray = s.get("flags", PackedByteArray())
	if sagged.size() != n:
		sagged = PackedFloat32Array(); sagged.resize(n)
	if fl.size() != n:
		fl = PackedByteArray(); fl.resize(n)
	if load.size() != n:
		load = PackedFloat32Array(); load.resize(n)
		crush = load; bend = load; shear = load
		held = PackedInt32Array(); held.resize(n); held.fill(-1)
	if util.size() != n:
		util = PackedFloat32Array(); util.resize(n)
	var alive := pw.alive
	var moving := pw.moving
	var hardened := pw.hardened
	var ppos := sv.pos
	var psize := sv.size
	# Which pieces get a box: the structure still standing (and, for supports, what is falling, up to a limit).
	var list := PackedInt32Array()
	_falling = PackedInt32Array()
	for i in _cands:
		if not alive[i]:
			continue
		if not moving[i] and not hardened[i]:
			list.append(i)
		elif mode == "joints" and moving[i] and not hardened[i] and _falling.size() < MAX_FALLING:
			_falling.append(i)
	_fall_from = list.size()
	var total := list.size() + _falling.size()
	buf = PackedFloat32Array()
	buf.resize(total * 16)
	var a := 0.12 if mode == "paths" else 0.55
	var o := 0
	for i in list:
		var at := ppos[i]
		var sz := psize[i] * INFLATE + Vector3.ONE * INFLATE_ADD
		var c: Color
		match mode:
			"stress": c = ratio_color(util[i])
			"load", "paths": c = load_color(load[i])
			"shear": c = ratio_color(shear[i])
			"bending": c = ratio_color(bend[i])
			"members": c = member_color(pw.pieces[i].role)
			"sag":
				# A yielded steel joint and a cracked face show as such; the rest by how far it bows.
				if fl[i] & 1:
					c = HINGE_COLOR
				elif sagged[i] < 0.002 and fl[i] & 2:
					c = CRACK_COLOR
				else:
					c = ratio_color(sagged[i] / SAG_FULL)
			_:
				var u := util[i]
				c = JOINT_COLORS.giving if (u > 1.0 or over.has(i)) else (JOINT_COLORS.risk if u > AT_RISK else JOINT_COLORS.held)
		buf[o] = sz.x; buf[o + 3] = at.x
		buf[o + 5] = sz.y; buf[o + 7] = at.y
		buf[o + 10] = sz.z; buf[o + 11] = at.z
		buf[o + 12] = c.r; buf[o + 13] = c.g; buf[o + 14] = c.b; buf[o + 15] = a
		o += 16
	var fc: Color = JOINT_COLORS.falling
	for k in _falling.size():
		var q := (_fall_from + k) * 16
		buf[q + 12] = fc.r; buf[q + 13] = fc.g; buf[q + 14] = fc.b; buf[q + 15] = 0.6
	drawn = list
	_follow(false)
	var mm := boxes.multimesh
	mm.instance_count = total
	if total > 0:
		mm.buffer = buf
	boxes.visible = total > 0
	# Load paths: one beam per piece to what holds it, or straight down to the ground under it.
	var lm := lines.multimesh
	path_from = PackedInt32Array()
	path_to = PackedInt32Array()
	var lb := PackedFloat32Array()
	o = 0
	if mode == "paths":
		var heavy := 1.0
		for i in list:
			heavy = maxf(heavy, load[i])
		lb.resize(list.size() * 16)
		for i in list:
			var j: int = held[i]
			var from := ppos[i]
			var to: Vector3
			var up := j >= 0 and alive[j] and not moving[j] and not hardened[j]
			if up:
				to = ppos[j]
			elif sv.grounded[i]:
				to = Vector3(from.x, from.y - psize[i].y / 2, from.z)
			else:
				continue
			if from.distance_squared_to(to) < 0.0004:
				continue
			path_from.append(i)
			path_to.append(j if up else -1)
			var t := _beam(from, to, 0.03 + 0.3 * sqrt(load[i] / heavy))
			var c := load_color(load[i])
			lb[o] = t.basis.x.x; lb[o + 1] = t.basis.y.x; lb[o + 2] = t.basis.z.x; lb[o + 3] = t.origin.x
			lb[o + 4] = t.basis.x.y; lb[o + 5] = t.basis.y.y; lb[o + 6] = t.basis.z.y; lb[o + 7] = t.origin.y
			lb[o + 8] = t.basis.x.z; lb[o + 9] = t.basis.y.z; lb[o + 10] = t.basis.z.z; lb[o + 11] = t.origin.z
			lb[o + 12] = c.r; lb[o + 13] = c.g; lb[o + 14] = c.b; lb[o + 15] = 0.9
			o += 16
		lb.resize(o)
	torn_drawn = 0
	if mode == "joints" and not pw.torn.is_empty():
		lb.resize(mini(pw.torn.size(), MAX_TORN) * 16)
		for key in pw.torn:
			if torn_drawn >= MAX_TORN:
				break
			var i: int = key / 1000003
			var j: int = key % 1000003
			if i >= n or j >= n:
				continue
			var up_i := alive[i] and not moving[i] and not hardened[i]
			var up_j := alive[j] and not moving[j] and not hardened[j]
			if not (up_i or up_j):
				continue
			var lo := (ppos[i] - psize[i] / 2).max(ppos[j] - psize[j] / 2)
			var hi := (ppos[i] + psize[i] / 2).min(ppos[j] + psize[j] / 2)
			var at := (lo + hi) / 2
			lb[o] = TORN_SIZE; lb[o + 1] = 0.0; lb[o + 2] = 0.0; lb[o + 3] = at.x
			lb[o + 4] = 0.0; lb[o + 5] = TORN_SIZE; lb[o + 6] = 0.0; lb[o + 7] = at.y
			lb[o + 8] = 0.0; lb[o + 9] = 0.0; lb[o + 10] = TORN_SIZE; lb[o + 11] = at.z
			lb[o + 12] = TORN_COLOR.r; lb[o + 13] = TORN_COLOR.g; lb[o + 14] = TORN_COLOR.b; lb[o + 15] = 0.95
			o += 16
			torn_drawn += 1
		lb.resize(o)
	lm.instance_count = o / 16
	if o > 0:
		lm.buffer = lb
	lines.visible = o > 0
	last_build_ms = (Time.get_ticks_usec() - t0) / 1000.0


## Falling pieces follow their bodies (written into the box buffer, and sent to the multimesh unless upload is off).
func _follow(upload := true) -> void:
	if _falling.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	for k in _falling.size():
		var i := _falling[k]
		var q := (_fall_from + k) * 16
		var t := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO)
		if pw.alive[i]:
			t = pw.transform_of(i)
			t.basis = t.basis * Basis.from_scale(pw.pieces[i].size * INFLATE + Vector3.ONE * INFLATE_ADD)
		buf[q] = t.basis.x.x; buf[q + 1] = t.basis.y.x; buf[q + 2] = t.basis.z.x; buf[q + 3] = t.origin.x
		buf[q + 4] = t.basis.x.y; buf[q + 5] = t.basis.y.y; buf[q + 6] = t.basis.z.y; buf[q + 7] = t.origin.y
		buf[q + 8] = t.basis.x.z; buf[q + 9] = t.basis.y.z; buf[q + 10] = t.basis.z.z; buf[q + 11] = t.origin.z
	if upload:
		boxes.multimesh.buffer = buf
	last_follow_ms = (Time.get_ticks_usec() - t0) / 1000.0


## The colour drawn for the k-th box (the same order as drawn), from the buffer: the renderer may not keep it.
func colour_at(k: int) -> Color:
	var q := k * 16
	return Color(buf[q + 12], buf[q + 13], buf[q + 14], buf[q + 15])


## The structure only: not the insides, glass, trim or lights, which hold nothing up.
func _shown_piece(i: int) -> bool:
	var sv: StructureSolver = pw.solver
	return not pw.interior[i] and sv.holds[i] and not sv.hangs[i]


## A thin box from a to b.
static func _beam(a: Vector3, b: Vector3, th: float) -> Transform3D:
	var d := b - a
	var y := d.normalized()
	var x := y.cross(Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.FORWARD).normalized()
	var z := x.cross(y)
	return Transform3D(Basis(x * th, d, z * th), (a + b) / 2)


## The colour of a member of this role in the members overlay.
static func member_color(role: String) -> Color:
	for g in MEMBER_GROUPS:
		if role in g[2]:
			return g[1]
	return MEMBER_NONE


## Green when idle, through yellow and orange, to red at its limit (1) and a deep red past it.
static func ratio_color(r: float) -> Color:
	if r >= 1.0:
		return Color(0.95, 0.1, 0.1).lerp(Color(0.55, 0.0, 0.25), clampf(r - 1.0, 0.0, 1.0))
	if r < 0.5:
		return Color(0.2, 0.8, 0.3).lerp(Color(1.0, 0.9, 0.15), r / 0.5)
	return Color(1.0, 0.9, 0.15).lerp(Color(0.95, 0.1, 0.1), (r - 0.5) / 0.5)


## Where a weight falls on the load ramp, 0 to 1 (log scale between LOAD_MIN and LOAD_MAX).
static func load_fraction(t: float) -> float:
	return clampf(log(maxf(t, LOAD_MIN) / LOAD_MIN) / log(LOAD_MAX / LOAD_MIN), 0.0, 1.0)


## Blue for light, through cyan and yellow, to red for the heaviest.
static func load_color(t: float) -> Color:
	var f := load_fraction(t)
	var stops := [Color(0.2, 0.3, 0.9), Color(0.15, 0.8, 0.85), Color(0.95, 0.9, 0.2), Color(0.95, 0.2, 0.1)]
	var x := f * (stops.size() - 1)
	var k := mini(int(x), stops.size() - 2)
	return (stops[k] as Color).lerp(stops[k + 1], x - k)


## The legend for a mode: [[label, colour], ...] stops for a colour bar, or swatches for the supports.
static func legend(m: String) -> Array:
	match m:
		"stress", "shear", "bending":
			return [["0%", ratio_color(0.0)], ["50%", ratio_color(0.5)], ["100% of capacity", ratio_color(1.0)], ["over", ratio_color(1.6)]]
		"load", "paths":
			return [["0.1 t", load_color(0.1)], ["10 t", load_color(10.0)], ["1000 t", load_color(1000.0)]]
		"joints":
			return [["Held", JOINT_COLORS.held], ["At risk", JOINT_COLORS.risk], ["Giving", JOINT_COLORS.giving], ["Falling", JOINT_COLORS.falling], ["Torn joint", TORN_COLOR]]
		"members":
			return MEMBER_GROUPS.map(func(g): return [g[0], g[1]]) + [["Not a member", MEMBER_NONE]]
		"sag":
			return [["0 cm", ratio_color(0.0)], ["2.5 cm", ratio_color(0.5)], ["5 cm and more", ratio_color(1.0)], ["Plastic hinge", HINGE_COLOR], ["Cracked", CRACK_COLOR]]
	return []
