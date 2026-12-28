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
## mode: what the push does (see pieces.gd blast()):
##   push     breaks what is close and throws what is near outwards (the usual)
##   ram      throws everything on the far side of what it sits against one way, away from where it sits
##   pull     breaks what it touches and draws the loose pieces round it in towards it
##   crack    cracks everything in reach and knocks nothing loose (glass still shatters)
##   weaken   no blast: eats away at the pieces right by it for WEAKEN_TIME seconds until they give way
##   repeat   a small push, then ECHOES more at the same spot, ECHO_GAP seconds apart
## color: the kind's own colour (the group colour stays on the marker; this is the band round it and the badge tint).
## badge: the shape its number is drawn in, so two kinds in one group still read apart: circle, square, diamond, hex,
## triangle, ring, bar, star or split. note: replaces the "breaks more than it throws" line in the inventory facts
## for kinds where that comparison says nothing.
const KINDS := {
	"standard": {"label": "Standard", "power": 1.0, "throw": 1.0, "best": {}, "size": Vector3(0.35, 0.25, 0.2),
		"about": "An even push that breaks every material alike.", "icon": "burst",
		"mode": "push", "color": Color(0.92, 0.9, 0.85), "badge": "circle"},
	"cutter": {"label": "Cutter (small, cuts steel and concrete)", "power": 0.7, "throw": 0.6,
		"best": {"steel": 2.2, "concrete": 1.4}, "size": Vector3(0.18, 0.4, 0.12),
		"about": "Small and tight: best at cutting steel and concrete columns.", "icon": "cut",
		"mode": "push", "color": Color(0.35, 0.85, 0.95), "badge": "split"},
	"breaker": {"label": "Breaker (brick and stone walls)", "power": 1.1, "throw": 0.8,
		"best": {"brick": 1.6, "stone": 1.6}, "size": Vector3(0.4, 0.3, 0.3),
		"about": "Best against brick and stone walls.", "icon": "brick",
		"mode": "push", "color": Color(0.85, 0.45, 0.3), "badge": "square"},
	"shove": {"label": "Shove (wide, throws more than it breaks)", "power": 1.6, "throw": 1.8,
		"best": {"concrete": 0.6, "steel": 0.5}, "size": Vector3(0.5, 0.35, 0.35),
		"about": "Reaches wide and throws more than it breaks.", "icon": "push",
		"mode": "push", "color": Color(0.95, 0.8, 0.3), "badge": "star"},
	"ram": {"label": "Ram (pushes one way)", "power": 1.0, "throw": 2.2, "best": {}, "size": Vector3(0.45, 0.3, 0.3),
		"about": "Shoves everything past what it sits against one way, away from the charge: knocks a column or wall out sideways.",
		"icon": "ram", "mode": "ram", "color": Color(1.0, 0.55, 0.15), "badge": "triangle",
		"note": "throws one way only"},
	"pull": {"label": "Pull (draws pieces inward)", "power": 1.1, "throw": 1.3, "best": {},
		"size": Vector3(0.38, 0.38, 0.38),
		"about": "Breaks what it touches and draws the loose pieces round it inward, so a collapse folds in on itself.",
		"icon": "pull", "mode": "pull", "color": Color(0.6, 0.45, 1.0), "badge": "ring",
		"note": "draws pieces in instead of throwing them out"},
	"crack": {"label": "Crack field (cracks wide, breaks little)", "power": 1.8, "throw": 0.0, "best": {},
		"size": Vector3(0.6, 0.12, 0.4),
		"about": "Cracks everything in a wide area without knocking it loose. Cracked pieces keep less strength, so the building may give way under its own weight.",
		"icon": "crack", "mode": "crack", "color": Color(0.55, 0.9, 0.5), "badge": "diamond",
		"note": "cracks without breaking (glass still shatters)"},
	"weaken": {"label": "Weakener (slow, fails what it sits on)", "power": 0.8, "throw": 0.0, "best": {},
		"size": Vector3(0.25, 0.25, 0.25),
		"about": "No blast: quietly eats away at the pieces right next to it for about six seconds until they give way.",
		"icon": "weaken", "mode": "weaken", "color": Color(0.95, 0.4, 0.75), "badge": "hex",
		"note": "works slowly, no flash and no throw"},
	"repeater": {"label": "Repeater (three pops in a row)", "power": 0.6, "throw": 0.7, "best": {},
		"size": Vector3(0.3, 0.3, 0.2),
		"about": "Goes off three times at the same spot, a third of a second apart: each pop breaks what the last one loosened.",
		"icon": "repeat", "mode": "repeat", "color": Color(0.3, 0.65, 1.0), "badge": "bar",
		"note": "three small pops in a row"},
}

## A repeater's follow-up pops: how many after the first, and the seconds between them.
const ECHOES := 2
const ECHO_GAP := 0.35
## How long a weakener eats away at what it sits on (pieces.gd reads this).
const WEAKEN_TIME := 6.0

class Charge:
	var at: Vector3
	var kind := "standard"
	var group := 0
	var marker: MeshInstance3D
	var lit := false             # brightened in the world (picked or being previewed in the sequence view)
	var echo := false            # a repeater's follow-up pop: no marker, and left out of history and fired_list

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
			if e[1].marker:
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
		var e: Array = queue.pop_front()
		var c: Charge = e[1]
		due.append(c)
		if c.echo:
			continue
		c.marker.queue_free()
		c.marker = null
		history.append([clock, c.group, c.kind])
		fired_list.append(c)
		if mode_of(c.kind) == "repeat":
			for k in ECHOES:
				_add_echo(c, e[0] + ECHO_GAP * (k + 1))
	if queue.is_empty():
		clock = -1.0
		changed.emit()
	return due


func counting() -> bool:
	return clock >= 0.0


## A repeater's follow-up pop, put into the queue in time order (after anything due at the same moment).
func _add_echo(c: Charge, t: float) -> void:
	var e := Charge.new()
	e.at = c.at
	e.kind = c.kind
	e.group = c.group
	e.echo = true
	var i := 0
	while i < queue.size() and queue[i][0] <= t:
		i += 1
	queue.insert(i, [t, e])


## What a kind's push does (see KINDS: push, ram, pull, crack, weaken or repeat).
static func mode_of(k: String) -> String:
	return str(KINDS.get(k, KINDS.standard).get("mode", "push"))


## A kind's own colour, for the band round its marker and the badge its number is drawn in.
static func kind_color(k: String) -> Color:
	return KINDS.get(k, KINDS.standard).get("color", Color.WHITE)


## The shape a kind's number is drawn in (circle, square, diamond, hex, triangle, ring, bar, star or split).
static func badge_for(k: String) -> String:
	return str(KINDS.get(k, KINDS.standard).get("badge", "circle"))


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


func _make_marker(c: Charge) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = KINDS[c.kind].size
	b.material = _group_material(c.group)
	m.mesh = b
	m.position = c.at
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# A thin band of the kind's own colour round the middle, so kinds read apart in the world as well as groups.
	var band := MeshInstance3D.new()
	var bb := BoxMesh.new()
	bb.size = Vector3(b.size.x + 0.04, minf(b.size.y * 0.3, 0.08), b.size.z + 0.04)
	bb.material = _kind_material(c.kind)
	band.mesh = bb
	band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.add_child(band)
	return m


func _kind_material(k: String) -> StandardMaterial3D:
	var key := "kind:" + k
	if not _mats.has(key):
		var mat := StandardMaterial3D.new()
		var col := kind_color(k)
		mat.albedo_color = col.darkened(0.2)
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = 2.2
		_mats[key] = mat
	return _mats[key]
