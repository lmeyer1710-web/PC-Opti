class_name Charges
extends Node3D
## The charges you place in the sandbox: each one has a kind and belongs to a group. A group goes off a set time after
## you fire, and its charges one after another, a set time apart, in the order you placed them. So you can bring a
## building down in stages: the core first, the front a moment later, the corners last.
##
## Charge kinds are game pieces defined only by what they do here: how far their push reaches, how hard it throws,
## and which materials they break best.

signal fired(at: Vector3, kind: String, group: int)
signal changed

const MAX_CHARGES := 160
const GROUPS := 6
const GROUP_COLORS := [Color(0.95, 0.25, 0.2), Color(1.0, 0.7, 0.15), Color(0.3, 0.8, 0.35), Color(0.25, 0.6, 1.0),
	Color(0.75, 0.4, 1.0), Color(0.95, 0.95, 0.95)]

## power: how far the push reaches, as a multiple of a standard charge. throw: how hard it throws what it frees.
## best: materials it breaks more easily (reach multiplier per material). about: what it does, in a line, for the
## charge panel and the inventory. icon: the symbol the inventory draws for it (see PlaceableIcon). A new kind added
## here shows up in the charge panel and the inventory by itself.
const KINDS := {
	"standard": {"label": "Standard", "power": 1.0, "throw": 1.0, "best": {}, "size": Vector3(0.35, 0.25, 0.2),
		"about": "An even push that breaks every material alike.", "icon": "burst"},
	"cutter": {"label": "Cutter (small, cuts steel and concrete)", "power": 0.7, "throw": 0.6,
		"best": {"steel": 2.2, "concrete": 1.4}, "size": Vector3(0.18, 0.4, 0.12),
		"about": "Small and tight: best at cutting steel and concrete columns.", "icon": "cut"},
	"breaker": {"label": "Breaker (brick and stone walls)", "power": 1.1, "throw": 0.8,
		"best": {"brick": 1.6, "stone": 1.6}, "size": Vector3(0.4, 0.3, 0.3),
		"about": "Best against brick and stone walls.", "icon": "brick"},
	"shove": {"label": "Shove (wide, throws more than it breaks)", "power": 1.6, "throw": 1.8,
		"best": {"concrete": 0.6, "steel": 0.5}, "size": Vector3(0.5, 0.35, 0.35),
		"about": "Reaches wide and throws more than it breaks.", "icon": "push"},
}

class Charge:
	var at: Vector3
	var kind := "standard"
	var group := 0
	var marker: MeshInstance3D
	var lit := false             # brightened in the world (picked or being previewed in the sequence view)

var list: Array[Charge] = []
## Per group: seconds after firing before its first charge, and seconds between its charges.
var delay := PackedFloat32Array([0.0, 0.5, 1.0, 1.5, 2.0, 2.5])
var stagger := PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
var group := 0                   # the group new charges go in
var kind := "standard"           # the kind new charges are
var clock := -1.0                # seconds since firing, or -1 when nothing is counting down
var queue: Array = []            # [time, Charge], soonest first
var history: Array = []           # [time, group, kind] of every charge set off since the last firing (for tests)
var fired_list: Array = []        # the charges set off since the last firing, in the order they went off (for tests)
var _mats := {}
var _lit_mats := {}


func add(at: Vector3) -> Charge:
	if list.size() >= MAX_CHARGES or clock >= 0.0:
		return null
	var c := Charge.new()
	c.at = at
	c.kind = kind
	c.group = group
	c.marker = _make_marker(c)
	add_child(c.marker)
	list.append(c)
	changed.emit()
	return c


## Takes away the charge nearest a point (within a metre), for placing by hand.
func remove_near(at: Vector3) -> bool:
	var best := -1
	var d := 1.0
	for i in list.size():
		var e := list[i].at.distance_to(at)
		if e < d:
			d = e
			best = i
	if best < 0:
		return false
	list[best].marker.queue_free()
	list.remove_at(best)
	changed.emit()
	return true


## Takes away one placed charge (the sequence view's Remove).
func remove(c: Charge) -> bool:
	if c == null or not list.has(c) or clock >= 0.0:
		return false
	c.marker.queue_free()
	list.erase(c)
	changed.emit()
	return true


## The kind new charges are, and the group they go in: set through these so every view showing them follows along.
func select_kind(k: String) -> void:
	if KINDS.has(k) and k != kind:
		kind = k
		changed.emit()


func select_group(g: int) -> void:
	if g >= 0 and g < GROUPS and g != group:
		group = g
		changed.emit()


## Sets a group's delay (seconds after Fire before its first charge) and spacing (seconds between its charges), for
## the charge panel and the sequence view alike.
func set_timing(g: int, d: float, s: float) -> void:
	d = clampf(d, 0.0, 30.0)
	s = clampf(s, 0.0, 5.0)
	if is_equal_approx(delay[g], d) and is_equal_approx(stagger[g], s):
		return
	delay[g] = d
	stagger[g] = s
	changed.emit()


## A group's charges in the order they go off (the order they sit in the list).
func members(g: int) -> Array[Charge]:
	var out: Array[Charge] = []
	for c in list:
		if c.group == g:
			out.append(c)
	return out


## Where a charge comes in its group's order, from 0.
func index_in_group(c: Charge) -> int:
	return members(c.group).find(c)


## When a charge goes off, in seconds after Fire.
func time_of(c: Charge) -> float:
	return delay[c.group] + stagger[c.group] * index_in_group(c)


## Moves a charge into a group (its own or another) at a place in that group's order (0 is first; past the end puts
## it last). The rest of the list keeps its order.
func place_in_group(c: Charge, g: int, at: int) -> void:
	if not list.has(c) or g < 0 or g >= GROUPS or clock >= 0.0:
		return
	list.erase(c)
	var others := members(g)
	if at < others.size():
		list.insert(list.find(others[maxi(at, 0)]), c)
	elif not others.is_empty():
		list.insert(list.find(others[others.size() - 1]) + 1, c)
	else:
		list.append(c)
	if c.group != g:
		c.group = g
		_restyle(c)
	changed.emit()


## Puts several charges in one group, after the ones already there, keeping their order among themselves.
func regroup(cs: Array, g: int) -> void:
	if g < 0 or g >= GROUPS or clock >= 0.0:
		return
	var moving: Array = list.filter(func(c): return cs.has(c) and c.group != g)
	for c in moving:
		list.erase(c)
		var others := members(g)
		if others.is_empty():
			list.append(c)
		else:
			list.insert(list.find(others[others.size() - 1]) + 1, c)
		c.group = g
		_restyle(c)
	if not moving.is_empty():
		changed.emit()


## Moves a charge one place sooner (-1) or later (+1) in its group's order.
func move_in_group(c: Charge, step: int) -> void:
	var i := index_in_group(c)
	if i < 0:
		return
	var to := clampi(i + step, 0, members(c.group).size() - 1)
	if to != i:
		place_in_group(c, c.group, to)


## The groups that have charges, in the order they go off (by delay, then by number).
func group_order() -> Array[int]:
	var out: Array[int] = []
	for g in GROUPS:
		if count(g) > 0:
			out.append(g)
	out.sort_custom(func(a, b): return delay[a] < delay[b] or (delay[a] == delay[b] and a < b))
	return out


## Moves a group one place sooner (-1) or later (+1) in the firing order, by trading delays with the group next to
## it. Two groups with the same delay go off together, so one of them is moved a quarter of a second to part them.
func shift_group(g: int, step: int) -> void:
	var order := group_order()
	var i := order.find(g)
	var j := i + step
	if i < 0 or j < 0 or j >= order.size() or clock >= 0.0:
		return
	var other := order[j]
	if is_equal_approx(delay[g], delay[other]):
		var later := other if step < 0 else g
		delay[later] = minf(delay[later] + 0.25, 30.0)
	else:
		var d := delay[g]
		delay[g] = delay[other]
		delay[other] = d
	changed.emit()


## Brightens these charges' markers in the world and dims every other one back to its group colour.
func highlight(cs: Array) -> void:
	for c in list:
		var on := cs.has(c)
		if on == c.lit:
			continue
		c.lit = on
		c.marker.material_override = _lit_material(c.group) if on else null
		c.marker.scale = Vector3.ONE * (1.6 if on else 1.0)


func clear(only_group := -1) -> void:
	if only_group < 0:
		for e in queue:
			e[1].marker.queue_free()
		queue.clear()
		clock = -1.0
	for c in list.duplicate():
		if only_group < 0 or c.group == only_group:
			c.marker.queue_free()
			list.erase(c)
	changed.emit()


func count(in_group := -1) -> int:
	if in_group < 0:
		return list.size()
	var n := 0
	for c in list:
		if c.group == in_group:
			n += 1
	return n


## When each charge goes off, from the moment of firing: its group's delay, plus its group's stagger for every charge
## of that group placed before it. Charges due at the same moment keep their order in the list, so the order shown in
## the sequence view, its preview and the firing itself always agree.
func timeline() -> Array:
	var out: Array = []
	var seen := PackedInt32Array()
	seen.resize(GROUPS)
	for i in list.size():
		var c := list[i]
		out.append([delay[c.group] + stagger[c.group] * seen[c.group], c, i])
		seen[c.group] += 1
	out.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[2] < b[2]))
	return out.map(func(e): return [e[0], e[1]])


## How long from firing until the last charge goes off.
func length() -> float:
	var t := timeline()
	return 0.0 if t.is_empty() else t[t.size() - 1][0]


func fire() -> void:
	if list.is_empty() or clock >= 0.0:
		return
	highlight([])
	queue = timeline()
	list.clear()
	history.clear()
	fired_list.clear()
	clock = 0.0
	changed.emit()


## Moves the countdown on and sets off every charge whose time has come. Charges due in the same step go off together
## (pieces.gd and fx.gd treat a batch as one blast for their checks and effects).
func step(dt: float) -> Array:
	if clock < 0.0:
		return []
	clock += dt
	var due: Array = []
	while not queue.is_empty() and queue[0][0] <= clock + 1e-6:
		var c: Charge = queue.pop_front()[1]
		c.marker.queue_free()
		due.append(c)
		history.append([clock, c.group, c.kind])
		fired_list.append(c)
	if queue.is_empty():
		clock = -1.0
		changed.emit()
	return due


func counting() -> bool:
	return clock >= 0.0


## How much further a kind's push reaches through a material.
static func reach_for(k: String, mat: String) -> float:
	var info: Dictionary = KINDS.get(k, KINDS.standard)
	return info.power * info.best.get(Structure.family(mat), 1.0)


func _group_material(g: int) -> StandardMaterial3D:
	if not _mats.has(g):
		var mat := StandardMaterial3D.new()
		var col: Color = GROUP_COLORS[g]
		mat.albedo_color = col.darkened(0.3)
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = 1.6
		_mats[g] = mat
	return _mats[g]


## The bright version of a group's colour, for a marker picked or being previewed: it glows much harder and draws on
## top of what is in front of it, so it can be found inside a building.
func _lit_material(g: int) -> StandardMaterial3D:
	if not _lit_mats.has(g):
		var mat := StandardMaterial3D.new()
		var col: Color = GROUP_COLORS[g]
		mat.albedo_color = col.lightened(0.5)
		mat.emission_enabled = true
		mat.emission = col.lightened(0.4)
		mat.emission_energy_multiplier = 6.0
		mat.no_depth_test = true
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.render_priority = 1
		_lit_mats[g] = mat
	return _lit_mats[g]


## A charge's marker takes its group's colour again after it moves to another group.
func _restyle(c: Charge) -> void:
	(c.marker.mesh as BoxMesh).material = _group_material(c.group)
	if c.lit:
		c.marker.material_override = _lit_material(c.group)


## A charge's marker, a game item that reads at a glance: a dark casing with bevelled edges, a band of its group's
## colour round the middle (the marker's own mesh, so a picked marker's glow and a regrouped marker's colour go on
## the band), a pale top plate and a status light on it that blinks.
func _make_marker(c: Charge) -> MeshInstance3D:
	var size: Vector3 = KINDS[c.kind].size
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(size.x + 0.025, size.y * 0.28, size.z + 0.025)
	b.material = _group_material(c.group)
	m.mesh = b
	m.position = c.at
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var body := MeshInstance3D.new()
	body.mesh = _casing(size)
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.add_child(body)
	var plate := MeshInstance3D.new()
	var pb := BoxMesh.new()
	pb.size = Vector3(size.x * 0.6, 0.012, size.z * 0.6)
	pb.material = _marker_part("plate")
	plate.mesh = pb
	plate.position = Vector3(0, size.y / 2, 0)
	plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.add_child(plate)
	var lamp := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.028
	sm.height = 0.04
	sm.radial_segments = 10
	sm.rings = 5
	sm.material = _marker_part("lamp")
	lamp.mesh = sm
	lamp.position = Vector3(size.x * 0.2, size.y / 2 + 0.01, 0)
	lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.add_child(lamp)
	return m


static var _casings := {}
static var _parts := {}

## A marker's casing: a box of the kind's size with its edges and corners cut back at 45 degrees, in dark graphite.
## One mesh per size, shared by every marker of that kind.
static func _casing(size: Vector3) -> ArrayMesh:
	if _casings.has(size):
		return _casings[size]
	var h := size / 2
	var bv := minf(minf(size.x, size.y), size.z) * 0.18
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# A point on the casing for the corner (sx, sy, sz), pulled in from it by the bevel on every axis but `face`.
	var pt := func(sx: float, sy: float, sz: float, face: int) -> Vector3:
		var v := Vector3(sx * (h.x - bv), sy * (h.y - bv), sz * (h.z - bv))
		v[face] = [sx, sy, sz][face] * h[face]
		return v
	var tri := func(p: Array) -> void:
		var n: Vector3 = (p[1] - p[0]).cross(p[2] - p[0]).normalized()
		var mid: Vector3 = (p[0] + p[1] + p[2]) / 3.0
		if n.dot(mid) < 0:
			p = [p[0], p[2], p[1]]
			n = -n
		# Godot's front faces wind clockwise: add them the other way round.
		for k in [0, 2, 1]:
			st.set_normal(n)
			st.add_vertex(p[k])
	var quad := func(p: Array) -> void:
		tri.call([p[0], p[1], p[2]])
		tri.call([p[0], p[2], p[3]])
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				# The corner's small triangle.
				tri.call([pt.call(sx, sy, sz, 0), pt.call(sx, sy, sz, 1), pt.call(sx, sy, sz, 2)])
	for f in 3:
		for s in [-1.0, 1.0]:
			# The flat face, inset by the bevel.
			var a := (f + 1) % 3
			var c := (f + 2) % 3
			var corners := []
			for e in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
				var sg := Vector3.ZERO
				sg[f] = s
				sg[a] = e[0]
				sg[c] = e[1]
				corners.append(pt.call(sg.x, sg.y, sg.z, f))
			quad.call(corners)
	# The bevels along the twelve edges, each between two faces.
	for f in 3:
		var a := (f + 1) % 3
		var c := (f + 2) % 3
		for sa in [-1.0, 1.0]:
			for sc in [-1.0, 1.0]:
				# The edge runs along axis f, where faces a (side sa) and c (side sc) meet.
				var p := []
				for e in [[-1.0, a], [1.0, a], [1.0, c], [-1.0, c]]:
					var sg := Vector3.ZERO
					sg[f] = e[0]
					sg[a] = sa
					sg[c] = sc
					p.append(pt.call(sg.x, sg.y, sg.z, e[1]))
				quad.call(p)
	var mesh := st.commit()
	mesh.surface_set_material(0, _marker_part("casing"))
	_casings[size] = mesh
	return mesh


## The materials a marker is made of besides its band: the casing, the top plate and the blinking status light.
static func _marker_part(name: String) -> Material:
	if _parts.has(name):
		return _parts[name]
	var mat: Material
	if name == "casing":
		var sm := StandardMaterial3D.new()
		sm.albedo_color = Color(0.13, 0.14, 0.15)
		sm.roughness = 0.45
		sm.metallic = 0.3
		mat = sm
	elif name == "plate":
		var sm := StandardMaterial3D.new()
		sm.albedo_color = Color(0.62, 0.64, 0.62)
		sm.roughness = 0.5
		mat = sm
	else:
		var sh := Shader.new()
		sh.code = """shader_type spatial;
render_mode unshaded;
// A charge marker's status light: blinks about once a second, each marker in its own time.
void fragment() {
	vec3 p = NODE_POSITION_WORLD;
	float t = fract(TIME * 1.1 + fract(sin(dot(p, vec3(12.9, 78.2, 37.7))) * 43758.5));
	float on = 1.0 - smoothstep(0.12, 0.2, t);
	ALBEDO = mix(vec3(0.05, 0.12, 0.05), vec3(0.6, 1.0, 0.45) * 4.0, on);
}
"""
		var shm := ShaderMaterial.new()
		shm.shader = sh
		mat = shm
	_parts[name] = mat
	return mat
