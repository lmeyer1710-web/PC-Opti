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
## best: materials it breaks more easily (reach multiplier per material).
const KINDS := {
	"standard": {"label": "Standard", "power": 1.0, "throw": 1.0, "best": {}, "size": Vector3(0.35, 0.25, 0.2)},
	"cutter": {"label": "Cutter (small, cuts steel and concrete)", "power": 0.7, "throw": 0.6,
		"best": {"steel": 2.2, "concrete": 1.4}, "size": Vector3(0.18, 0.4, 0.12)},
	"breaker": {"label": "Breaker (brick and stone walls)", "power": 1.1, "throw": 0.8,
		"best": {"brick": 1.6, "stone": 1.6}, "size": Vector3(0.4, 0.3, 0.3)},
	"shove": {"label": "Shove (wide, throws more than it breaks)", "power": 1.6, "throw": 1.8,
		"best": {"concrete": 0.6, "steel": 0.5}, "size": Vector3(0.5, 0.35, 0.35)},
}

class Charge:
	var at: Vector3
	var kind := "standard"
	var group := 0
	var marker: MeshInstance3D

var list: Array[Charge] = []
## Per group: seconds after firing before its first charge, and seconds between its charges.
var delay := PackedFloat32Array([0.0, 0.5, 1.0, 1.5, 2.0, 2.5])
var stagger := PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
var group := 0                   # the group new charges go in
var kind := "standard"           # the kind new charges are
var clock := -1.0                # seconds since firing, or -1 when nothing is counting down
var queue: Array = []            # [time, Charge], soonest first
var history: Array = []           # [time, group, kind] of every charge set off since the last firing (for tests)
var _mats := {}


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
## of that group placed before it.
func timeline() -> Array:
	var out: Array = []
	var seen := PackedInt32Array()
	seen.resize(GROUPS)
	for c in list:
		out.append([delay[c.group] + stagger[c.group] * seen[c.group], c])
		seen[c.group] += 1
	out.sort_custom(func(a, b): return a[0] < b[0])
	return out


## How long from firing until the last charge goes off.
func length() -> float:
	var t := timeline()
	return 0.0 if t.is_empty() else t[t.size() - 1][0]


func fire() -> void:
	if list.is_empty() or clock >= 0.0:
		return
	queue = timeline()
	list.clear()
	history.clear()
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


func _make_marker(c: Charge) -> MeshInstance3D:
	var key := "%s:%d" % [c.kind, c.group]
	if not _mats.has(key):
		var mat := StandardMaterial3D.new()
		var col: Color = GROUP_COLORS[c.group]
		mat.albedo_color = col.darkened(0.3)
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = 1.6
		_mats[key] = mat
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = KINDS[c.kind].size
	b.material = _mats[key]
	m.mesh = b
	m.position = c.at
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return m
