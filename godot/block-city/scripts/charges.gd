class_name Charges
extends Node3D
## The charges you place in the sandbox: each one has a kind and belongs to a group. A group goes off a set time after
## you fire, and its charges one after another, a set time apart, in the order you placed them. So you can bring a
## building down in stages: the core first, the front a moment later, the corners last.
##
## Charge kinds are game pieces defined only by what they do here: how far their push reaches, how hard it throws,
## and which materials they break best.
##
## Every charge wears its group's colour and a number: its place in the whole firing order (1 goes off first). The
## number floats over the charge in the world on a round badge that shows through walls, and the sequence view, the HUD
## and the tooltips use the same number, so "charge 7" means one charge everywhere. Numbers follow the plan: change a
## group's delay or move a charge and they update at once.

signal fired(at: Vector3, kind: String, group: int)
signal changed
signal labels_changed     # the badge, number or colour switches changed (see set_labels)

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
## color: the kind's own colour (the group colour stays on the marker's band, lamp and badge; this tints its straps).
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

## A charge's payload: the settings you choose for each charge on top of its kind. They are game settings in game
## units only, not a model of any real device. The kind says what a charge is for; the payload says how much of it
## there is and how it spends itself. Realism comes from how the building answers (load paths, cracked pieces carrying
## less, storeys hinging and tearing), not from the charge.
##   size    1 to 10, 5 is the standard. Each step up reaches about 15% further and hits that much harder (power of
##           SIZE_STEP per step), so 1 is a little over half a standard charge and 10 about twice one.
##   shape   how the reach is spread round the charge (see SHAPES): all round, a narrow cut straight into what it
##           sits on, a flat wide band, or an upward heave.
##   mix     -1 to 1: how it splits its work between breaking and shoving. -1 (shatter) breaks more right by it, cracks
##           what is further out harder and throws little; 1 (shove) breaks less and throws much more, further.
##   pulses  1 to MAX_PULSES: how many times it goes off at its spot, ECHO_GAP apart. 0 means its kind's own number
##           (three for a repeater, one for the rest).
## The default payload (size 5, round, mix 0, kind's pulses) leaves every charge exactly as it was before payloads.
const SIZE_STANDARD := 5
const SIZE_MIN := 1
const SIZE_MAX := 10
const SIZE_STEP := 1.15
const MAX_PULSES := 4
## Each shape: label, about (a line for the panel), and how it spreads the charge's reach (pieces.gd blast() reads
## these through shape_reach()):
##   ahead   reach multiplier straight into what the charge sits on (along its facing)
##   side    reach multiplier at right angles to that
##   behind  reach multiplier back the way it was placed from
##   up, down  extra multiplier for pieces above or below (flat band: thin; heave: favours above)
##   lift    how much of what it throws goes upward (0 = the kind's own throw)
##   core    how far its breaking zone reaches, as a share of the usual (a cut breaks in a tight core, a band wide)
const SHAPES := {
	"round": {"label": "Round", "about": "Spreads evenly all round, as the kind does by itself.",
		"ahead": 1.0, "side": 1.0, "behind": 1.0, "up": 1.0, "down": 1.0, "lift": 0.0, "core": 1.0},
	"cut": {"label": "Cut", "about": "A narrow line straight into what it sits on: goes deep through one column or wall, hardly touches its neighbours.",
		"ahead": 1.9, "side": 0.5, "behind": 0.3, "up": 0.7, "down": 0.7, "lift": 0.0, "core": 1.15},
	"band": {"label": "Band", "about": "A flat, wide sheet: takes out a strip of a storey sideways, leaves the floors above and below.",
		"ahead": 1.0, "side": 1.6, "behind": 0.8, "up": 0.4, "down": 0.4, "lift": 0.0, "core": 0.9},
	"heave": {"label": "Heave", "about": "Lifts upward: throws what it frees up and over, reaches further above it than below.",
		"ahead": 1.0, "side": 1.0, "behind": 0.9, "up": 1.5, "down": 0.55, "lift": 0.9, "core": 0.85},
}
const PAYLOAD_DEFAULT := {"size": SIZE_STANDARD, "shape": "round", "mix": 0.0, "pulses": 0}
## How long a weakener eats away at what it sits on (pieces.gd reads this).
const WEAKEN_TIME := 6.0

class Charge:
	var at: Vector3
	var kind := "standard"
	var group := 0
	var marker: MeshInstance3D
	var badge: Sprite3D          # the round badge over the charge: its group's colour, with its number on it
	var tag: Label3D             # the number on the badge
	var number := 0              # its place in the whole firing order, from 1 (see renumber)
	var lit := false             # brightened in the world (picked or being previewed in the sequence view)
	var echo := false            # a follow-up pulse: no marker, and left out of history and fired_list
	var payload := PAYLOAD_DEFAULT.duplicate()   # see PAYLOAD_DEFAULT: size, shape, mix, pulses

var list: Array[Charge] = []
## Per group: seconds after firing before its first charge, and seconds between its charges.
var delay := PackedFloat32Array([0.0, 0.5, 1.0, 1.5, 2.0, 2.5])
var stagger := PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
var group := 0                   # the group new charges go in
var kind := "standard"           # the kind new charges are
var payload := PAYLOAD_DEFAULT.duplicate()   # the payload new charges get (see PAYLOAD_DEFAULT)
var clock := -1.0                # seconds since firing, or -1 when nothing is counting down
var queue: Array = []            # [time, Charge], soonest first
var history: Array = []           # [time, group, kind] of every charge set off since the last firing (for tests)
var fired_list: Array = []        # the charges set off since the last firing, in the order they went off (for tests)
var _mats := {}
var _lit_mats := {}
var _disc: ImageTexture
var _badge_mats := {}            # [group, lit] -> the badge material (unshaded, no fog, drawn over everything)

## What the player sees on each charge (the View and Charges menus, and the charge panel, switch these): the floating
## badge, the firing number on it, and the group colours (off: every badge, band and lamp is a plain grey).
var show_badges := true
var show_numbers := true
var show_colors := true
const PLAIN := Color(0.78, 0.79, 0.8)   # the badge, band and lamp colour with group colours off

const BADGE_PIXELS := 0.0011     # the badge's size on screen (it keeps one size however far away the charge is)
const BADGE_LIFT := 0.45         # how far above the charge the badge floats, in metres


func _init() -> void:
	# Connected before anything else listens, so every view that redraws on changed already sees the new numbers.
	changed.connect(renumber)


## Gives every placed charge its place in the whole firing order, from 1, and writes it on its badge. Charges due at
## the same moment keep their order in the list, as they do when fired, so the numbers are always the firing order.
func renumber() -> void:
	if clock >= 0.0:
		return
	var n := 0
	for e in timeline():
		n += 1
		var c: Charge = e[1]
		c.number = n
		if c.tag:
			c.tag.text = str(n)


## The charge with this number, or null.
func numbered(n: int) -> Charge:
	for c in list:
		if c.number == n:
			return c
	return null


## The charges that go off at the same moment as this one (not counting it).
func together_with(c: Charge) -> Array[Charge]:
	var out: Array[Charge] = []
	var t := time_of(c)
	for o in list:
		if o != c and is_equal_approx(time_of(o), t):
			out.append(o)
	return out


func add(at: Vector3) -> Charge:
	if list.size() >= MAX_CHARGES or clock >= 0.0:
		return null
	var c := Charge.new()
	c.at = at
	c.kind = kind
	c.group = group
	c.payload = payload.duplicate()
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


## Sets one part of the payload new charges get (size, shape, mix or pulses), kept inside its range. With charges
## given, it sets theirs too (the sequence view's picked charges), before they are fired.
func set_payload(key: String, value, cs: Array = []) -> void:
	if not PAYLOAD_DEFAULT.has(key) or (key == "shape" and not SHAPES.has(str(value))):
		return
	var v = clean_payload({key: value})[key]
	var moved := false
	if payload[key] != v:
		payload[key] = v
		moved = true
	if clock < 0.0:
		for c in cs:
			if list.has(c) and c.payload[key] != v:
				c.payload[key] = v
				_resize_marker(c)
				moved = true
	if moved:
		changed.emit()


## Gives these charges (before they are fired) the payload new charges get: every part of it.
func apply_payload(cs: Array) -> void:
	if clock >= 0.0:
		return
	var moved := false
	for c in cs:
		if list.has(c) and c.payload != payload:
			c.payload = payload.duplicate()
			_resize_marker(c)
			moved = true
	if moved:
		changed.emit()


## Puts the payload new charges get back to the default.
func reset_payload() -> void:
	if payload != PAYLOAD_DEFAULT:
		payload = PAYLOAD_DEFAULT.duplicate()
		changed.emit()


## A payload with every part present and inside its range (missing parts take the default).
static func clean_payload(p: Dictionary) -> Dictionary:
	var out := PAYLOAD_DEFAULT.duplicate()
	if p.has("size"):
		out.size = clampi(int(p.size), SIZE_MIN, SIZE_MAX)
	if p.has("shape") and SHAPES.has(str(p.shape)):
		out.shape = str(p.shape)
	if p.has("mix"):
		out.mix = clampf(float(p.mix), -1.0, 1.0)
	if p.has("pulses"):
		out.pulses = clampi(int(p.pulses), 0, MAX_PULSES)
	return out


## How much harder and further a payload's size makes a charge reach: 1 for the standard size.
static func power_of(p: Dictionary) -> float:
	return pow(SIZE_STEP, int(p.get("size", SIZE_STANDARD)) - SIZE_STANDARD)


## How many times a charge goes off at its spot: its payload's pulses, or its kind's own number (three for a
## repeater, one for the rest). A weakener works once, however many are set.
static func pulses_of(k: String, p: Dictionary) -> int:
	if mode_of(k) == "weaken":
		return 1
	var n := int(p.get("pulses", 0))
	if n <= 0:
		return ECHOES + 1 if mode_of(k) == "repeat" else 1
	return mini(n, MAX_PULSES)


## How the payload splits its work between breaking and shoving: [core, throw, crack], multipliers on how far the
## breaking zone reaches, how hard what it frees is thrown, and how hard what is further out is cracked.
## mix -1 (shatter): core 1.35, throw 0.45, crack 1.4. mix 1 (shove): core 0.65, throw 1.8, crack 0.7.
static func mix_factors(p: Dictionary) -> Vector3:
	var m := clampf(float(p.get("mix", 0.0)), -1.0, 1.0)
	if m < 0.0:
		return Vector3(1.0 - 0.35 * m, 1.0 + 0.55 * m, 1.0 - 0.4 * m)
	return Vector3(1.0 - 0.35 * m, 1.0 + 0.8 * m, 1.0 - 0.3 * m)


## How far a payload's shape lets the charge reach a piece in direction dir (from the charge, unit length), given
## the way the charge faces (into what it sits on, flat, unit length; zero when it sits on nothing): a multiplier on
## the usual reach, 1 for a round shape. Between the straight-ahead, side and behind values it blends smoothly, then
## the up or down factor scales it by how steeply the piece sits above or below.
static func shape_reach(p: Dictionary, dir: Vector3, facing: Vector3) -> float:
	var s: Dictionary = SHAPES.get(str(p.get("shape", "round")), SHAPES.round)
	if str(p.get("shape", "round")) == "round":
		return 1.0
	var r: float = s.side
	if facing.length_squared() > 0.5:
		var flat := Vector3(dir.x, 0.0, dir.z)
		var a := flat.normalized().dot(facing) if flat.length_squared() > 1e-6 else 0.0
		# A cut narrows hard: full reach only within about 25 degrees of straight ahead.
		var sharp := 4.0 if str(p.get("shape")) == "cut" else 1.0
		if a >= 0.0:
			r = lerpf(s.side, s.ahead, pow(a, sharp))
		else:
			r = lerpf(s.side, s.behind, -a)
	var v := absf(dir.y)
	return r * lerpf(1.0, float(s.up if dir.y > 0.0 else s.down), v * v)


## The furthest a payload's shape stretches the reach in any direction (for how far a blast has to look).
static func shape_most(p: Dictionary) -> float:
	var s: Dictionary = SHAPES.get(str(p.get("shape", "round")), SHAPES.round)
	return maxf(maxf(s.ahead, s.side), s.behind) * maxf(1.0, maxf(s.up, s.down))


## A payload in a few words, for tooltips, the sequence view and the HUD: "size 7, cut, shove 50%, 2 pulses".
static func describe_payload(k: String, p: Dictionary) -> String:
	var parts: Array[String] = ["size %d" % int(p.get("size", SIZE_STANDARD))]
	var sh := str(p.get("shape", "round"))
	if sh != "round":
		parts.append(str(SHAPES[sh].label).to_lower())
	var m := float(p.get("mix", 0.0))
	if absf(m) > 0.01:
		parts.append(("shove %d%%" if m > 0.0 else "shatter %d%%") % roundi(absf(m) * 100.0))
	var n := pulses_of(k, p)
	if n > 1:
		parts.append("%d pulses" % n)
	return ", ".join(parts)


## A payload written as "size=7,shape=cut,mix=-0.5,pulses=2" (for the command line); parts left out keep the default.
static func parse_payload(text: String) -> Dictionary:
	var p := {}
	for part in text.split(",", false):
		var kv := part.split("=")
		if kv.size() == 2:
			var key := kv[0].strip_edges()
			p[key] = kv[1].strip_edges() if key == "shape" else kv[1].to_float()
	return clean_payload(p)


## The name of a size step: Tiny, Small, Standard, Large, Heavy or Huge.
static func size_name(n: int) -> String:
	if n <= 2:
		return "Tiny"
	if n <= 4:
		return "Small"
	if n == SIZE_STANDARD:
		return "Standard"
	if n <= 7:
		return "Large"
	if n <= 9:
		return "Heavy"
	return "Huge"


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
		c.marker.scale = Vector3.ONE * marker_scale(c) * (1.6 if on else 1.0)
		_style_badge(c)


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
		for k in pulses_of(c.kind, c.payload) - 1:
			_add_echo(c, e[0] + ECHO_GAP * (k + 1))
	if queue.is_empty():
		clock = -1.0
		changed.emit()
	return due


func counting() -> bool:
	return clock >= 0.0


## A follow-up pulse (a repeater's, or any charge whose payload has more than one), put into the queue in time order
## (after anything due at the same moment).
func _add_echo(c: Charge, t: float) -> void:
	var e := Charge.new()
	e.at = c.at
	e.kind = c.kind
	e.group = c.group
	e.payload = c.payload.duplicate()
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


## The band and lamp material a charge shows: its group's colour, or plain grey with group colours switched off.
func _shown_material(g: int) -> StandardMaterial3D:
	if show_colors:
		return _group_material(g)
	if not _mats.has(-1):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = PLAIN.darkened(0.3)
		mat.emission_enabled = true
		mat.emission = PLAIN * 0.5
		_mats[-1] = mat
	return _mats[-1]


## Switches what each charge shows (see show_badges): the badge over it, the number on the badge, the group colours.
## Every charge already placed changes at once, and new ones follow.
func set_labels(badges: bool, numbers: bool, colors: bool) -> void:
	show_badges = badges
	show_numbers = numbers
	show_colors = colors
	for c in list:
		if c.marker:
			_restyle(c)
	labels_changed.emit()


## A charge's marker takes its group's colour again after it moves to another group.
func _restyle(c: Charge) -> void:
	c.marker.set_surface_override_material(BAND, _shown_material(c.group))
	c.marker.set_surface_override_material(LAMP, _shown_material(c.group))
	if c.lit:
		c.marker.material_override = _lit_material(c.group)
	_style_badge(c)


## The badge takes its group's colour; a lit charge's badge is a little bigger and brighter, with a white rim.
func _style_badge(c: Charge) -> void:
	if c.badge == null:
		return
	c.badge.material_override = _badge_material(c.group if show_colors else -1, c.lit)
	c.badge.visible = show_badges
	c.tag.visible = show_numbers
	# The marker grows when lit; the badge is its child, so undo that and size the badge here instead.
	var grown := (c.badge.get_parent() as Node3D).scale.x
	c.badge.scale = Vector3.ONE * (1.3 if c.lit else 1.0) / grown
	c.badge.position = Vector3(0, BADGE_LIFT, 0) / grown
	c.tag.outline_modulate = Color(1, 1, 1, 0.9) if c.lit else Color(0, 0, 0, 0)


## A white disc with a soft dark rim, drawn once and shared by every badge (each tints it its group's colour).
func disc() -> ImageTexture:
	if _disc == null:
		var n := 64
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		var r := n / 2.0
		for y in n:
			for x in n:
				var d := Vector2(x + 0.5 - r, y + 0.5 - r).length()
				var a := clampf(r - d, 0.0, 1.0)
				var rim := clampf((d - (r - 5.0)) / 3.0, 0.0, 1.0)
				img.set_pixel(x, y, Color(1, 1, 1).lerp(Color(0.12, 0.12, 0.13), rim * 0.85) * Color(1, 1, 1, a))
		_disc = ImageTexture.create_from_image(img)
	return _disc


## The badge's look: its group's colour (lighter when lit), unshaded and out of the haze so it reads at any distance,
## facing the camera at one size on screen, drawn over the walls in front of it.
func _badge_material(g: int, lit: bool) -> StandardMaterial3D:
	var key := g * 2 + int(lit)
	if not _badge_mats.has(key):
		var col: Color = GROUP_COLORS[g] if g >= 0 else PLAIN
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = disc()
		mat.albedo_color = col.lightened(0.35) if lit else col
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.disable_fog = true
		mat.no_depth_test = true
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat.fixed_size = true
		mat.render_priority = 2
		_badge_mats[key] = mat
	return _badge_mats[key]


func _make_badge(c: Charge, m: MeshInstance3D) -> void:
	var s := Sprite3D.new()
	s.texture = disc()
	s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	s.fixed_size = true
	s.pixel_size = BADGE_PIXELS * 0.75
	s.no_depth_test = true
	s.shaded = false
	s.render_priority = 2
	s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.add_child(s)
	var t := Label3D.new()
	t.text = str(c.number) if c.number > 0 else "?"
	t.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	t.fixed_size = true
	t.pixel_size = BADGE_PIXELS
	t.font_size = 30
	t.outline_size = 6
	t.modulate = Color(0.05, 0.05, 0.06)
	t.no_depth_test = true
	t.shaded = false
	t.render_priority = 3
	t.outline_render_priority = 2
	t.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	s.add_child(t)
	c.badge = s
	c.tag = t
	_style_badge(c)


## How big a charge's marker is drawn: a bigger payload sits on the building as a bigger casing (0.8 for size 1,
## 1 for the standard, about 1.35 for size 10), so the size of each charge can be read from across the street.
static func marker_scale(c: Charge) -> float:
	return pow(power_of(c.payload), 0.45)


func _resize_marker(c: Charge) -> void:
	if c.marker:
		c.marker.scale = Vector3.ONE * marker_scale(c) * (1.6 if c.lit else 1.0)
		_style_badge(c)


## The material that shows a charge's group on its marker (the band round it and its lamp).
func band_material(c: Charge) -> Material:
	return c.marker.get_surface_override_material(BAND)


## The surfaces of a marker's mesh: its casing, the band in its group's colour, the clamp that holds it to what it
## is on, and the small lamp on top.
const CASING := 0
const BAND := 1
const CLAMP := 2
const LAMP := 3
var _shapes := {}         # kind -> ArrayMesh
var _casing_mat: StandardMaterial3D
var _clamp_mat: StandardMaterial3D


## A charge as it sits on the building: a game piece, not a real device. A squat casing of the kind's size (dark,
## matte, its edges chamfered so it reads as a made thing), a band round its middle in its group's colour, a pair of
## steel straps over it and a small lamp on top in the group's colour, so a charge can be told by its group from
## across the street without glowing like a light.
func _make_marker(c: Charge) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = _marker_mesh(c.kind)
	m.position = c.at
	m.scale = Vector3.ONE * marker_scale(c)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if _casing_mat == null:
		_casing_mat = StandardMaterial3D.new()
		_casing_mat.albedo_color = Color8(0x3a, 0x3d, 0x36)
		_casing_mat.roughness = 0.8
		_clamp_mat = StandardMaterial3D.new()
		_clamp_mat.albedo_color = Color8(0x8f, 0x92, 0x93)
		_clamp_mat.metallic = 0.8
		_clamp_mat.roughness = 0.4
	m.set_surface_override_material(CASING, _casing_mat)
	# The straps are in the kind's own colour, so kinds read apart in the world as well as groups.
	m.set_surface_override_material(CLAMP, _kind_material(c.kind))
	m.set_surface_override_material(BAND, _shown_material(c.group))
	m.set_surface_override_material(LAMP, _shown_material(c.group))
	_make_badge(c, m)
	return m


## Steel straps tinted the kind's own colour (see KINDS color), with a little glow so the colour reads in shade.
func _kind_material(k: String) -> StandardMaterial3D:
	var key := "kind:" + k
	if not _mats.has(key):
		var mat := StandardMaterial3D.new()
		var col := kind_color(k)
		mat.albedo_color = col
		mat.metallic = 0.6
		mat.roughness = 0.45
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = 0.6
		_mats[key] = mat
	return _mats[key]


func _marker_mesh(k: String) -> ArrayMesh:
	if _shapes.has(k):
		return _shapes[k]
	var size: Vector3 = KINDS[k].size
	var mesh := ArrayMesh.new()
	var h := size * 0.5
	# The casing: a box with its vertical edges chamfered (an octagon in plan).
	var ch := minf(h.x, h.z) * 0.3
	var ring := [Vector2(h.x - ch, h.z), Vector2(h.x, h.z - ch), Vector2(h.x, -h.z + ch), Vector2(h.x - ch, -h.z),
		Vector2(-h.x + ch, -h.z), Vector2(-h.x, -h.z + ch), Vector2(-h.x, h.z - ch), Vector2(-h.x + ch, h.z)]
	_add_prism(mesh, ring, -h.y, h.y, 1.0)
	# The band: a slightly larger ring round the middle fifth.
	_add_prism(mesh, ring, -h.y * 0.2, h.y * 0.2, 1.06)
	# Two straps over the top and down the sides.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for x in [-h.x * 0.55, h.x * 0.55]:
		_box_into(st, Vector3(x, 0, 0), Vector3(0.025, size.y + 0.02, size.z + 0.02))
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())
	# The lamp on top.
	var lamp := SurfaceTool.new()
	lamp.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box_into(lamp, Vector3(0, h.y + 0.015, 0), Vector3(0.035, 0.03, 0.035))
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, lamp.commit_to_arrays())
	_shapes[k] = mesh
	return mesh


## A prism from a ring of points in plan (x, z), between y0 and y1, the ring scaled by grow; sides, top and bottom.
func _add_prism(mesh: ArrayMesh, ring: Array, y0: float, y1: float, grow: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := ring.size()
	for i in n:
		var a: Vector2 = ring[i] * grow
		var b: Vector2 = ring[(i + 1) % n] * grow
		var mid := (a + b) * 0.5
		var side := Vector3(mid.x, 0, mid.y).normalized()
		MeshUtil.tri(st, [Vector3(a.x, y0, a.y), Vector3(a.x, y1, a.y), Vector3(b.x, y1, b.y)], [side, side, side])
		MeshUtil.tri(st, [Vector3(a.x, y0, a.y), Vector3(b.x, y1, b.y), Vector3(b.x, y0, b.y)], [side, side, side])
		for e in [[y1, Vector3.UP], [y0, Vector3.DOWN]]:
			var nn: Vector3 = e[1]
			MeshUtil.tri(st, [Vector3(0, e[0], 0), Vector3(b.x, e[0], b.y), Vector3(a.x, e[0], a.y)], [nn, nn, nn])
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())


func _box_into(st: SurfaceTool, c: Vector3, size: Vector3) -> void:
	var b := BoxMesh.new()
	b.size = size
	var arr := b.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	for i in idx:
		st.set_normal(norms[i])
		st.add_vertex(verts[i] + c)
