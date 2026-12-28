class_name Furniture
extends RefCounted
## Furniture and fittings for what each building is used for, on every storey where they fit: beds, wardrobes, desks
## and bedside tables in the hotel's rooms with a reception desk and sofas at street level; rows of desks with screens
## and chairs, meeting tables and filing cabinets in offices; counters with a till and stocked shelving in shops;
## sofas, dining tables, kitchens with stone or granite worktops, wardrobes and beds in flats; parked cars and a
## ticket barrier in the car park; pallet racking loaded with crates in the warehouse; pews, an altar and a lectern in
## the church. See interiors.gd for the plan each builder hands over.
##
## Each item is a few boxes (a desk is a top on two side panels, a car a body on four wheels with a cabin on top) in
## ordinary materials, with fabric for mattresses and upholstery. It stands on its floor and holds nothing up: it
## falls with the floor under it and breaks or scatters like any other piece. Items are placed by trying positions
## and skipping any that are blocked, so they never overlap the structure, the partition walls or the ceilings built
## before them, and every item keeps a few centimetres clear of everything round it, so it touches nothing but the
## floor it stands on. Colours, which parking spaces are taken and what stands on each shelf come from a generator
## seeded by the building's id, so a building is furnished the same way every time it is built.

## How far every item stays from anything already built (m): more than the 3 cm at which two pieces count as touching.
const GAP := 0.06
## How far from a room's edge an item standing against it is put (m): just over GAP, so it clears a wall on that line.
const EDGE := 0.07
## The most pieces of furniture in one building, shared out evenly between its storeys.
const LIMIT := 440
## The tallest an item may be (m); on a low storey less, leaving the top of the storey clear for the ceiling lights.
const TALL := 1.95

const WOODS := [0x8a6038, 0xb08a5a, 0x5a3d28, 0xc8a878, 0x6e4a30]
const CABINETS := [0xe8e6e0, 0x55606b, 0x8a6038, 0x2f3a33, 0xc9c2b4, 0x6b4f3a]
const FABRICS := [0x6b7a8f, 0x8c5a4a, 0x5f7356, 0xb8a98f, 0x4a4a52, 0x7a6a8a, 0xc4b59a, 0x3f5a6e]
const LINEN := [0xe8e4dc, 0xdcd6c8, 0xf0ece4, 0xd8dde2, 0xc9d3c4]
const CARS := [0xb02a22, 0x2a4a8a, 0xd8d8d4, 0x2b2b2e, 0x8a8f94, 0x3d6b4a, 0xc9a43a, 0x6b2e3a, 0xe2e0da]
const GOODS := [0xc23b2e, 0x2f6db3, 0xe0b23a, 0x3f8a4f, 0xe8e2d4, 0x8a4fa0, 0xd8722a, 0x4f9fb0]
const CRATES := [-1, -1, 0xa8845a, 0x8a6a48, 0x6f7f5a, 0x9a7a52]
const SCREEN := 0x1d1f22
const FRAME := 0x3a3d42


static func add(b: Structure.Builder, plan: Dictionary) -> void:
	var f := Fitter.new(b, plan)
	var floors: Array = plan.floors
	for k in floors.size():
		var fl: Dictionary = floors[k]
		f.storey(fl, floors.size() - k)
		match plan.kind:
			"hotel":
				if fl.ground:
					_lobby(f)
				else:
					_hotel_rooms(f)
			"office":
				if fl.ground:
					_lobby(f)
				else:
					_office_floor(f, k)
			"car_park":
				_car_park(f, fl.ground)
			"warehouse":
				_warehouse(f)
			"church":
				_church(f)
			"apartments", "shops":
				if fl.ground and f.shopfront():
					_shop(f)
				else:
					_flats(f)


# ------------------------------------------------------------------ layouts by building

## The hotel's rooms: a corridor along the middle line of the column grid and a room in every bay either side of it,
## each with a bed against one side wall, a bedside table between the bed and the window, a wardrobe near the door
## and a desk under the window. Every other room is the mirror of the one beside it.
static func _hotel_rooms(f: Fitter) -> void:
	var xs: Array = f.plan.xs
	var zs: Array = f.plan.zs
	var mid: float = zs[zs.size() / 2] if zs.size() >= 3 else 0.0
	var rooms: Array = []
	for i in xs.size() - 1:
		for s in [-1, 1]:
			var x0 := maxf(float(xs[i]) + 0.1, f.inner.position.x)
			var x1 := minf(float(xs[i + 1]) - 0.1, f.inner.end.x)
			var z0 := mid + 1.0 if s > 0 else f.inner.position.y
			var z1 := f.inner.end.y if s > 0 else mid - 1.0
			rooms.append({"r": Rect2(x0, z0, x1 - x0, z1 - z0), "s": s, "m": (i + (1 if s > 0 else 0)) % 2 == 0})
	var double: int = f.pick(LINEN)
	var single: int = f.pick(FABRICS)
	for step in 4:
		for room in rooms:
			f.room = room.r
			var s: int = room.s
			var m: bool = room.m
			var bed_edge := "x0" if m else "x1"
			var other := "x1" if m else "x0"
			var outer := "z1" if s > 0 else "z0"
			# Fractions along a side wall counted from the corridor end, and along the window wall from the bed's side.
			var tz := func(g: float) -> float: return g if s > 0 else 1.0 - g
			var tx := func(g: float) -> float: return g if m else 1.0 - g
			match step:
				0:
					var w := 1.5 if f.room.size.x >= 3.0 else 1.0
					f.against(_bed(f, w, double if w > 1.2 else single), bed_edge, [tz.call(0.4), tz.call(0.55), tz.call(0.7)], 0.3)
				1:
					f.against(_box_item("wood", 1.0, f.cap, 0.6, f.pick(WOODS), 0.15), other, [tz.call(0.12), tz.call(0.3)], 0.5, 0.6)
				2:
					f.against(_desk(f, 1.0, 0.55), outer, [tx.call(1.0), tx.call(0.8)], 0.45)
				3:
					f.against(_box_item("wood", 0.45, 0.55, 0.4, f.pick(WOODS), 0.25), bed_edge, [tz.call(1.0), tz.call(0.1)])


## A lobby at street level (the hotel's, an office's): a reception desk with room behind it for the staff, and sofas
## facing each other across low tables and a few armchairs, clear of the columns.
static func _lobby(f: Fitter) -> void:
	f.room = f.inner
	f.against(_reception(f, 2.6), "z0", [0.5, 0.3, 0.7, 0.15, 0.85], 1.0, 0.0, [1.2, 1.0, 1.5])
	var front := Rect2(f.inner.position.x, f.inner.get_center().y, f.inner.size.x, f.inner.size.y / 2)
	var colour: int = f.pick(FABRICS)
	f.scatter(func(): return _lounge(f, 2.0, colour), [1, 0], 3.0, 2, front)
	f.scatter(func(): return _sofa(f, 0.85, false, colour), [0, 2, 1, 3], 2.0, 3, f.inner, 0.3)


## An office floor: rows of desks set out in pairs facing each other, each place with a screen and a chair and a
## divider down the middle; a meeting table with chairs; filing cabinets along the outside walls. Floors take turns
## at whether the meeting table or more desks come first.
static func _office_floor(f: Fitter, k: int) -> void:
	f.room = f.inner
	var seat: int = f.pick(FABRICS)
	var top: int = f.pick([0xd8d2c4, 0xe8e6e0, 0xb08a5a, 0x8a6038])
	var pods := func(n: int): f.scatter(func(): return _pod(2.4, top, seat), [0, 1], 3.0, n, f.inner)
	var meeting := func(): f.scatter(func(): return _table_set(2.0, top, [0.5, 1.5], "fabric", seat), [0, 1], 2.6, 1, f.inner)
	if k % 2 == 0:
		pods.call(1)
		meeting.call()
		pods.call(3)
	else:
		pods.call(4)
		meeting.call()
	var grey: int = f.pick([0x8a8f94, 0x5a6068, 0xcfcfc9])
	var placed := 0
	for e in ["z0", "x0", "x1", "z1"]:
		for t in [0.08, 0.92, 0.5]:
			if placed < 3 and f.against(_box_item("steel", 0.47, minf(1.32, f.cap), 0.62, grey, 0.3), e, [t], 0.6):
				placed += 1


## A car park deck: a row of parked cars down each side of the aisle, one in each bay between the column lines, about
## three spaces in four taken; at street level a ticket barrier across the lane at the open end, and a ticket machine
## beside it.
static func _car_park(f: Fitter, ground: bool) -> void:
	f.room = f.inner
	var c := f.inner.get_center()
	if ground:
		for dx in [0.25, 1.0, 1.6]:
			if f.put(_barrier(), f.inner.end.x - dx, c.y, 0):
				break
		f.put(_box_item("steel", 0.4, f.cap - 0.15, 0.35, 0x50565e, 0.3), f.inner.end.x - 0.25, c.y - 1.75, 1)
	var xs: Array = f.plan.xs
	var row := f.inner.size.y / 2 - 2.3
	for side in [-1, 1]:
		for i in xs.size() - 1:
			if f.rng.randf() > 0.75:
				continue
			var car := _car(f)
			for dz in [0.0, -0.2 * side, 0.3 * side]:
				if f.put(car, (float(xs[i]) + float(xs[i + 1])) / 2, c.y + side * row + dz, 0 if side > 0 else 2):
					break


## The warehouse: a run of steel pallet racking along each long wall and a pair back to back down the middle, with
## two broad aisles between and the far end left clear; pallets of crates on the racking and a few more on the floor
## at that end.
static func _warehouse(f: Fitter) -> void:
	f.room = f.inner
	f.cap = minf(4.6, f.storey_h - 1.25)
	var bays := clampi(int((f.inner.size.x - 2.8) / 2.8), 1, 4)
	var depth := 0.75
	var frame: int = f.pick([0x2d5fa8, 0x3a6b4a, 0x2d5fa8])
	var deck := 0xd9692b
	f.against(_rack(f, bays, depth, frame, deck), "z0", [0.0, 0.1])
	f.against(_rack(f, bays, depth, frame, deck), "z1", [0.0, 0.1])
	var c := f.inner.get_center().y
	f.room = Rect2(f.inner.position.x, c - depth - 0.2, f.inner.size.x, depth + 0.2)
	f.against(_rack(f, bays, depth, frame, deck), "z1", [0.0, 0.1])
	f.room = Rect2(f.inner.position.x, c, f.inner.size.x, depth + 0.2)
	f.against(_rack(f, bays, depth, frame, deck), "z0", [0.0, 0.1])
	f.room = f.inner
	var loading := Rect2(f.inner.end.x - 2.6, f.inner.position.y, 2.6, f.inner.size.y)
	f.scatter(func(): return _pallet(f, f.rng.randf_range(0.4, 0.9)), [0, 1], 1.4, 5, loading)


## The church: a raised timber floor across the far end of the nave with the altar on it and a lectern at its front
## corner; rows of pews either side of a central aisle running from the door, facing the altar; a stone font just
## inside the door.
static func _church(f: Fitter) -> void:
	f.room = f.inner
	f.cap = 2.0
	var toward := 1.0 if f.plan.front == "-z" else -1.0
	var far := "z1" if toward > 0 else "z0"
	var near := "z0" if toward > 0 else "z1"
	var dark: int = f.pick([0x5a3d28, 0x6e4a30, 0x4a3426])
	f.against(_chancel(minf(6.0, f.inner.size.x - 1.0), dark), far, [0.5])
	var z_far: float = (f.inner.end.y - 3.8) if toward > 0 else (f.inner.position.y + 3.8)
	var z_near: float = (f.inner.position.y + 1.8) if toward > 0 else (f.inner.end.y - 1.8)
	var aisle := 0.8
	var length := minf(3.6, f.inner.size.x / 2 - aisle - 0.15)
	var cx := f.inner.get_center().x
	var z := z_far
	while (z - z_near) * toward > 0.0:
		for side in [-1, 1]:
			f.put(_pew(length, dark), cx + side * (aisle + length / 2), z - toward * 0.275, 0 if toward > 0 else 2)
		z -= toward * 0.95
	f.against(_box_item("stone", 0.7, 0.95, 0.7, -1, -1.0), near, [0.2, 0.8], 0.0, 0.0, [1.0, 1.3, 1.6])


## A shop on a street-level floor: in each bay a counter with a till near the window, stocked shelving along the back
## and one side wall, and a free-standing shelf unit in the middle where there is room.
static func _shop(f: Fitter) -> void:
	var bays := _bays(f)
	for step in 4:
		for k in bays.size():
			f.room = bays[k]
			var side := "x0" if k % 2 == 0 else "x1"
			var other := "x1" if k % 2 == 0 else "x0"
			match step:
				0:
					f.against(_counter(f, 1.6), side, [0.8, 0.65, 0.9], 0.8)
				1:
					f.against(_shelving(f, minf(2.2, f.room.size.x - 0.6)), "z0", [0.5, 0.3, 0.7], 0.0, 0.8)
				2:
					f.against(_shelving(f, 1.8), other, [0.4, 0.25, 0.6], 0.0, 0.8)
				3:
					var mid := Rect2(f.room.position.x + 0.8, f.room.position.y + 1.6, f.room.size.x - 1.6, f.room.size.y - 3.4)
					if mid.size.x > 1.0 and mid.size.y > 1.0:
						f.scatter(func(): return _gondola(f, minf(1.8, mid.size.x - 0.2)), [1, 0], 1.6, 1, mid)


## Flats: a studio in every bay between the column lines, from the window at the front to the back wall: a bed with
## a bedside table and a wardrobe against the back wall, a sofa with a low table and a dining table with chairs
## toward the front, and a fridge and a run of kitchen units with a stone or granite worktop along one side. Items go
## into every bay in turn, most needed first, so when the building runs short of pieces every flat still has its bed.
static func _flats(f: Fitter) -> void:
	var bays := _bays(f)
	var worktop: String = f.pick(["granite", "granite", "stone"])
	for step in 6:
		for k in bays.size():
			f.room = bays[k]
			var m := k % 2 == 0
			var side := "x0" if m else "x1"
			var other := "x1" if m else "x0"
			# Fractions along the back and front walls, counted from the bed's side of the bay.
			var tx := func(g: float) -> float: return g if m else 1.0 - g
			match step:
				0:
					var w := 1.4 if f.room.size.x >= 3.3 else 1.2
					f.against(_bed(f, w, f.pick(LINEN)), "z0", [tx.call(0.0), tx.call(0.3), tx.call(0.6)], 0.3)
				1:
					f.against(_sofa(f, minf(2.0, f.room.size.y / 2 - 0.4), true, f.pick(FABRICS)), side, [0.65, 0.78, 0.5, 0.9])
				2:
					if not f.against(_kitchen(f, 2.4, worktop), other, [0.45, 0.6, 0.3, 0.75, 0.2, 0.9], 0.0, 0.9):
						f.against(_kitchen(f, 1.4, worktop), other, [0.45, 0.6, 0.3, 0.75, 0.2, 0.9], 0.0, 0.9)
				3:
					var table := _table_set(1.2 if f.room.size.x >= 3.6 else 0.8, f.pick(WOODS), [0.6] if f.room.size.x >= 3.6 else [0.4], "wood", -1)
					f.against(table, "z1", [0.5, tx.call(1.0), tx.call(0.0)], 0.0, 0.0, [0.12, 0.3, 0.5, 0.8])
				4:
					f.against(_box_item("wood", 0.9, f.cap, 0.6, f.pick(CABINETS), 0.15), "z0", [tx.call(1.0), tx.call(0.85), tx.call(0.75), tx.call(0.65)], 0.0, 0.6)
				5:
					f.against(_box_item("wood", 0.45, 0.55, 0.4, f.pick(WOODS), 0.25), "z0", [tx.call(0.5), tx.call(0.45), tx.call(0.55)])


## The bays between the column lines along x, the full depth of the building.
static func _bays(f: Fitter) -> Array:
	var xs: Array = f.plan.xs
	var out: Array = []
	for i in xs.size() - 1:
		var x0 := maxf(float(xs[i]) + 0.12, f.inner.position.x)
		var x1 := minf(float(xs[i + 1]) - 0.12, f.inner.end.x)
		if x1 - x0 > 1.5:
			out.append(Rect2(x0, f.inner.position.y, x1 - x0, f.inner.size.y))
	if out.is_empty():
		out.append(f.inner)
	return out


# ------------------------------------------------------------------ the items
# Each item is drawn facing +z: its back along z = 0, its front along z = d, its width along x from 0 to w. Every
# part that touches another shares a face more than 5 cm across both ways, so the two are joined and one holds the
# other up; separate parts of one item (the chairs at a table) stand a few centimetres apart.

## Any single box standing on the floor: a wardrobe, a bedside table, a filing cabinet, a ticket machine, a font.
## Cupboards are hollow, so they are given a low density for their size.
static func _box_item(m: String, w: float, h: float, d: float, paint: int, density: float) -> Item:
	var it := Item.new(w, d)
	it.add(m, "block", 0, 0, 0, w, h, d, paint, density)
	return it


## A bed: a headboard, a base and a mattress with its cover.
static func _bed(f: Fitter, w: float, cover: int) -> Item:
	var frame: int = f.pick(WOODS)
	var it := Item.new(w, 2.08)
	it.add("wood", "board", 0, 0, 0, w, 1.0, 0.08, frame)
	it.add("wood", "block", 0, 0, 0.08, w, 0.32, 2.0, frame, 0.15)
	it.add("fabric", "block", 0.03, 0.32, 0.1, w - 0.06, 0.22, 1.96, cover)
	return it


## A desk: a top on two side panels.
static func _desk(f: Fitter, w: float, d: float) -> Item:
	var wood: int = f.pick(WOODS)
	var it := Item.new(w, d)
	it.add("wood", "board", 0, 0, 0.04, 0.07, 0.71, d - 0.08, wood)
	it.add("wood", "board", w - 0.07, 0, 0.04, 0.07, 0.71, d - 0.08, wood)
	it.add("wood", "board", 0, 0.71, 0, w, 0.04, d, wood)
	return it


## A chair with its lowest corner at (x, z), the sitter facing +z (`forward`) or -z: a seat, and a back standing on
## the seat's rear edge.
static func _chair(it: Item, x: float, z: float, forward: bool, m: String, paint: int) -> void:
	it.add(m, "block", x, 0, z, 0.48, 0.46, 0.48, paint, 0.12)
	it.add(m, "board", x, 0.46, z if forward else z + 0.4, 0.48, 0.46, 0.08, paint, 0.3)


## A sofa: a seat with a back cushion along its rear edge, and with `table` a low table in front of it.
static func _sofa(f: Fitter, w: float, table: bool, colour: int) -> Item:
	var it := Item.new(w, 1.83 if table else 0.88)
	it.add("fabric", "block", 0, 0, 0, w, 0.42, 0.88, colour)
	it.add("fabric", "block", 0, 0.42, 0, w, 0.4, 0.22, colour)
	if table:
		var wood: int = f.pick(WOODS)
		var tw := minf(1.1, w - 0.2)
		it.add("wood", "block", w / 2 - tw / 3, 0, 1.33, tw * 2 / 3, 0.36, 0.4, wood, 0.25)
		it.add("wood", "board", w / 2 - tw / 2, 0.36, 1.28, tw, 0.05, 0.55, wood)
	return it


## Two sofas facing each other across a low table.
static func _lounge(f: Fitter, w: float, colour: int) -> Item:
	var wood: int = f.pick(WOODS)
	var it := Item.new(w, 3.26)
	it.add("fabric", "block", 0, 0, 0, w, 0.42, 0.88, colour)
	it.add("fabric", "block", 0, 0.42, 0, w, 0.4, 0.22, colour)
	it.add("wood", "block", w / 2 - 0.4, 0, 1.43, 0.8, 0.36, 0.4, wood, 0.25)
	it.add("wood", "board", w / 2 - 0.6, 0.36, 1.33, 1.2, 0.05, 0.6, wood)
	it.add("fabric", "block", 0, 0, 2.38, w, 0.42, 0.88, colour)
	it.add("fabric", "block", 0, 0.42, 3.04, w, 0.4, 0.22, colour)
	return it


## A reception desk: a high panelled counter with a granite top and a screen on it.
static func _reception(f: Fitter, w: float) -> Item:
	var it := Item.new(w, 0.7)
	it.add("wood", "block", 0.05, 0, 0, w - 0.1, 1.05, 0.65, f.pick(CABINETS), 0.15)
	it.add("granite", "board", 0, 1.05, 0, w, 0.05, 0.7)
	it.add("aluminium", "board", w * 0.3, 1.1, 0.1, 0.5, 0.34, 0.08, SCREEN, 0.5)
	return it


## Two pairs of desks facing each other: one long top on two end panels, a divider along its middle, and a screen
## and a chair at each of the four places.
static func _pod(w: float, top: int, seat: int) -> Item:
	var it := Item.new(w, 2.6)
	it.add("steel", "board", 0.1, 0, 0.65, 0.07, 0.71, 1.3, FRAME, 0.5)
	it.add("steel", "board", w - 0.17, 0, 0.65, 0.07, 0.71, 1.3, FRAME, 0.5)
	it.add("wood", "board", 0, 0.71, 0.6, w, 0.04, 1.4, top)
	it.add("fabric", "board", 0.05, 0.75, 1.26, w - 0.1, 0.4, 0.08, seat)
	for x in [w / 4, w * 3 / 4]:
		it.add("aluminium", "board", x - 0.275, 0.75, 1.1, 0.55, 0.36, 0.08, SCREEN, 0.5)
		it.add("aluminium", "board", x - 0.275, 0.75, 1.42, 0.55, 0.36, 0.08, SCREEN, 0.5)
		_chair(it, x - 0.24, 0.05, true, "fabric", seat)
		_chair(it, x - 0.24, 2.07, false, "fabric", seat)
	return it


## A table on two panels with a chair either side at each of the places along it (x): a meeting table with fabric
## chairs on steel panels, or a wooden dining table and chairs.
static func _table_set(w: float, top: int, places: Array, m: String, seat: int) -> Item:
	var it := Item.new(w, 2.16)
	var legs := "steel" if m == "fabric" else "wood"
	var legs_paint := FRAME if m == "fabric" else top
	it.add(legs, "board", 0.15, 0, 0.68, 0.07, 0.72, 0.8, legs_paint, 0.5)
	it.add(legs, "board", w - 0.22, 0, 0.68, 0.07, 0.72, 0.8, legs_paint, 0.5)
	it.add("wood", "board", 0, 0.72, 0.58, w, 0.04, 1.0, top)
	for x in places:
		_chair(it, x - 0.24, 0.0, true, m, seat if m == "fabric" else top)
		_chair(it, x - 0.24, 1.68, false, m, seat if m == "fabric" else top)
	return it


## A shop counter: a panelled body, a top and a till on it.
static func _counter(f: Fitter, w: float) -> Item:
	var it := Item.new(w, 0.62)
	var top: String = f.pick(["wood", "granite"])
	it.add("wood", "block", 0, 0, 0, w, 0.92, 0.6, f.pick(CABINETS), 0.15)
	it.add(top, "board", 0, 0.92, 0, w, 0.04, 0.62, f.pick(WOODS) if top == "wood" else -1)
	it.add("steel", "block", w - 0.55, 0.96, 0.15, 0.36, 0.22, 0.32, 0x2a2d31, 0.4)
	return it


## A shelving unit against a wall: a back panel, a plinth and two shelves fixed to the panel, and a row of goods on
## each.
static func _shelving(f: Fitter, w: float) -> Item:
	var h := minf(1.8, f.cap)
	var it := Item.new(w, 0.45)
	var frame: int = f.pick([0xdedcd6, FRAME, 0xdedcd6])
	it.add("steel", "board", 0, 0, 0, w, h, 0.06, frame, 0.8)
	it.add("steel", "block", 0, 0, 0.06, w, 0.12, 0.39, frame, 0.5)
	it.add("steel", "board", 0, 0.7, 0.06, w, 0.06, 0.36, frame, 0.8)
	it.add("steel", "board", 0, 1.3, 0.06, w, 0.06, 0.36, frame, 0.8)
	it.add("wood", "block", 0.05, 0.12, 0.1, w - 0.1, f.rng.randf_range(0.3, 0.5), 0.3, f.pick(GOODS), 0.2)
	it.add("wood", "block", 0.05, 0.76, 0.1, w - 0.1, f.rng.randf_range(0.25, 0.45), 0.3, f.pick(GOODS), 0.2)
	it.add("wood", "block", 0.05, 1.36, 0.1, w - 0.1, f.rng.randf_range(0.15, maxf(0.16, h - 1.42)), 0.3, f.pick(GOODS), 0.2)
	return it


## A free-standing shelf unit stocked on both sides: a plinth, a central panel standing on it, a shelf either side of
## the panel, and goods on the plinth and on each shelf.
static func _gondola(f: Fitter, w: float) -> Item:
	var it := Item.new(w, 0.9)
	var frame: int = f.pick([0xdedcd6, FRAME])
	it.add("steel", "block", 0, 0, 0, w, 0.12, 0.9, frame, 0.5)
	it.add("steel", "board", 0, 0.12, 0.42, w, 1.3, 0.06, frame, 0.8)
	it.add("steel", "board", 0, 0.75, 0.0, w, 0.06, 0.42, frame, 0.8)
	it.add("steel", "board", 0, 0.75, 0.48, w, 0.06, 0.42, frame, 0.8)
	for z in [0.04, 0.52]:
		it.add("wood", "block", 0.05, 0.12, z, w - 0.1, f.rng.randf_range(0.3, 0.5), 0.34, f.pick(GOODS), 0.2)
		it.add("wood", "block", 0.05, 0.81, z, w - 0.1, f.rng.randf_range(0.25, 0.5), 0.34, f.pick(GOODS), 0.2)
	return it


## A kitchen: a fridge, and beside it a run of cupboards as one box with a stone or granite worktop on it.
static func _kitchen(f: Fitter, w: float, top: String) -> Item:
	var it := Item.new(0.66 + w, 0.63)
	it.add("steel", "block", 0, 0, 0, 0.6, minf(1.75, f.cap), 0.62, 0xe4e4e0, 0.15)
	it.add("wood", "block", 0.66, 0, 0, w, 0.86, 0.6, f.pick(CABINETS), 0.15)
	it.add(top, "board", 0.66, 0.86, 0, w, 0.04, 0.63)
	return it


## A parked car: four wheels, the body on them and the cabin on the body, all plain boxes.
static func _car(f: Fitter) -> Item:
	var it := Item.new(1.76, 4.3)
	for z in [0.55, 3.15]:
		for x in [0.06, 1.46]:
			it.add("steel", "block", x, 0, z, 0.24, 0.32, 0.6, 0x1c1c1e, 0.3)
	it.add("steel", "block", 0, 0.32, 0, 1.76, 0.66, 4.3, f.pick(CARS), 0.22)
	it.add("steel", "block", 0.1, 0.98, 1.15, 1.56, minf(0.44, f.cap - 1.0), 2.1, 0x2a3036, 0.15)
	return it


## A ticket barrier: a post with the arm resting on top of it, reaching out across the lane.
static func _barrier() -> Item:
	var it := Item.new(0.3, 2.6)
	it.add("steel", "block", 0, 0, 0, 0.3, 1.0, 0.3, 0xd8b12a, 0.5)
	it.add("aluminium", "board", 0.11, 1.0, 0.1, 0.08, 0.08, 2.5, 0xe8e6e0)
	return it


## A run of steel pallet racking `bays` bays long: an upright frame at each end and between the bays, two decks in
## each bay fixed between its frames, and a pallet with a crate on it in a little over half the places on the floor
## and on each deck.
static func _rack(f: Fitter, bays: int, depth: float, frame: int, deck: int) -> Item:
	const BAY := 2.7
	const T := 0.1
	const H := 3.5
	var levels := [0.0, 1.1, 2.3]
	var it := Item.new(bays * (BAY + T) + T, depth)
	for k in bays + 1:
		it.add("steel", "board", k * (BAY + T), 0, 0, T, H, depth, frame, 0.6)
	for k in bays:
		var x0: float = k * (BAY + T) + T
		for l in levels.size():
			var y: float = levels[l]
			if l > 0:
				it.add("steel", "board", x0, y, 0, BAY, T, depth, deck, 0.8)
				y += T
			var above: float = levels[l + 1] if l + 1 < levels.size() else H
			for s in 2:
				if f.rng.randf() < 0.45:
					continue
				var px := x0 + 0.075 + s * 1.35
				it.add("wood", "board", px, y, 0.025, 1.2, 0.14, depth - 0.05, -1, 0.35)
				var ch := minf(f.rng.randf_range(0.45, 0.8), above - y - 0.14 - 0.08)
				if ch > 0.2:
					it.add("wood", "block", px + 0.05, y + 0.14, 0.05, 1.1, ch, depth - 0.1, f.pick(CRATES), 0.25)
	return it


## A pallet on the floor with a crate on it.
static func _pallet(f: Fitter, h: float) -> Item:
	var it := Item.new(1.2, 0.8)
	it.add("wood", "board", 0, 0, 0, 1.2, 0.14, 0.8, -1, 0.35)
	it.add("wood", "block", 0.05, 0.14, 0.05, 1.1, h, 0.7, f.pick(CRATES), 0.25)
	return it


## A pew: two end panels, a seat fixed between them and a back standing on the seat's rear edge.
static func _pew(w: float, wood: int) -> Item:
	var it := Item.new(w, 0.55)
	it.add("wood", "board", 0, 0, 0, 0.07, 0.95, 0.55, wood)
	it.add("wood", "board", w - 0.07, 0, 0, 0.07, 0.95, 0.55, wood)
	it.add("wood", "board", 0.07, 0.41, 0, w - 0.14, 0.07, 0.5, wood)
	it.add("wood", "board", 0.07, 0.48, 0, w - 0.14, 0.47, 0.07, wood)
	return it


## The far end of the nave: a raised timber floor with a stone altar and its granite top on it, and at its front
## corner a lectern (a post with a reading desk on top).
static func _chancel(w: float, wood: int) -> Item:
	var it := Item.new(w, 2.4)
	it.add("wood", "board", 0, 0, 0, w, 0.2, 2.4, wood, 0.3)
	it.add("stone", "block", w / 2 - 0.9, 0.2, 0.7, 1.8, 0.9, 0.8)
	it.add("granite", "board", w / 2 - 1.0, 1.1, 0.65, 2.0, 0.06, 0.9)
	it.add("wood", "post", w - 1.0, 0.2, 1.9, 0.3, 1.0, 0.3, wood)
	it.add("wood", "board", w - 1.15, 1.2, 1.82, 0.6, 0.08, 0.46, wood)
	return it


# ------------------------------------------------------------------ placing

## One item: its footprint (w along x, d along z, facing +z) and its parts, each
## [material, kind, x, y, z, sx, sy, sz, paint, density] with (x, y, z) its lowest corner.
class Item:
	var w: float
	var d: float
	var parts: Array = []

	func _init(width: float, depth: float) -> void:
		w = width
		d = depth

	func add(m: String, kind: String, x: float, y: float, z: float, sx: float, sy: float, sz: float, paint := -1, density := -1.0) -> void:
		parts.append([m, kind, x, y, z, sx, sy, sz, paint, density])

	func height() -> float:
		var h := 0.0
		for p in parts:
			h = maxf(h, p[3] + p[6])
		return h


## Places items in one building: knows what is built (in a grid of cells, so a check looks only at what is near),
## the storey being furnished, the room items are being put in, and how many pieces that storey may still take.
class Fitter:
	const CELL := 2.0
	var b: Structure.Builder
	var plan: Dictionary
	var rng := RandomNumberGenerator.new()
	var inner: Rect2            ## inside the outer walls (x, z)
	var core: Rect2             ## a core to keep out of, or empty
	var room: Rect2             ## where the next items must stand
	var y0 := 0.0               ## the storey's floor
	var storey_h := 0.0
	var cap := Furniture.TALL   ## the tallest an item may be on this storey
	var made := 0
	var share_end := 0          ## the piece count this storey may take the building to
	var lo := PackedVector3Array()
	var hi := PackedVector3Array()
	var floorish := PackedByteArray()   ## 1 for what furniture may stand on: not glass, trim, a light or furniture
	var grid := {}
	var reserved: Array = []    ## [lo, hi] of space kept clear in front of wardrobes, kitchens and shelves

	func _init(builder: Structure.Builder, p: Dictionary) -> void:
		b = builder
		plan = p
		rng.seed = hash([b.id_base, str(p.kind), "furniture"])
		var wall: float = p.wall
		inner = Rect2(-p.W / 2 + wall, -p.D / 2 + wall, p.W - 2 * wall, p.D - 2 * wall)
		core = p.core
		room = inner
		for i in b.pieces.size():
			_index(i)

	func pick(list: Array):
		return list[rng.randi_range(0, list.size() - 1)]

	## Starts on a storey: its floor, the tallest an item may be, and its share of the pieces left.
	func storey(fl: Dictionary, left: int) -> void:
		y0 = fl.y0
		storey_h = fl.h
		cap = minf(Furniture.TALL, storey_h - 1.25)
		share_end = made + (Furniture.LIMIT - made) / maxi(left, 1)
		reserved.clear()
		room = inner

	## Whether the storey has shop windows: tall glass standing on its floor along the front.
	func shopfront() -> bool:
		for i in b.pieces.size():
			if b.pieces[i].mat == "glass" and absf(lo[i].y - y0) < 0.05 and hi[i].y - lo[i].y > 2.5 and hi[i].z > inner.end.y - 0.3:
				return true
		return false

	func _index(i: int) -> void:
		var p := b.pieces[i]
		var a := p.pos - b.origin - p.size / 2
		var e := p.pos - b.origin + p.size / 2
		lo.append(a)
		hi.append(e)
		floorish.append(0 if (p.mat == "glass" or p.mat == "fixture" or p.trim or p.hangs or p.part == "furniture") else 1)
		var c0 := (a / CELL).floor()
		var c1 := (e / CELL).floor()
		for x in range(int(c0.x), int(c1.x) + 1):
			for y in range(int(c0.y), int(c1.y) + 1):
				for z in range(int(c0.z), int(c1.z) + 1):
					var k := Vector3i(x, y, z)
					if not grid.has(k):
						grid[k] = []
					grid[k].append(i)

	func _cells(a: Vector3, e: Vector3) -> Array:
		var out: Array = []
		var c0 := (a / CELL).floor()
		var c1 := (e / CELL).floor()
		for x in range(int(c0.x), int(c1.x) + 1):
			for y in range(int(c0.y), int(c1.y) + 1):
				for z in range(int(c0.z), int(c1.z) + 1):
					var k := Vector3i(x, y, z)
					if grid.has(k):
						out.append(grid[k])
		return out

	## True when nothing built, and no space kept clear, overlaps the box from a to e.
	func clear_of(a: Vector3, e: Vector3) -> bool:
		for cell in _cells(a, e):
			for i in cell:
				if a.x < hi[i].x - 0.01 and e.x > lo[i].x + 0.01 and a.y < hi[i].y - 0.01 and e.y > lo[i].y + 0.01 and a.z < hi[i].z - 0.01 and e.z > lo[i].z + 0.01:
					return false
		for r in reserved:
			var ra: Vector3 = r[0]
			var re: Vector3 = r[1]
			if a.x < re.x and e.x > ra.x and a.y < re.y and e.y > ra.y and a.z < re.z and e.z > ra.z:
				return false
		return true

	## The height of the floor under a footprint: the highest top, near the storey's floor, of anything furniture may
	## stand on (a slab cell, a floor finish), or the ground itself; NAN where there is nothing.
	func _base(r: Rect2) -> float:
		var best := -INF
		for cell in _cells(Vector3(r.position.x, y0 - 0.1, r.position.y), Vector3(r.end.x, y0 + 0.2, r.end.y)):
			for i in cell:
				if not floorish[i] or hi[i].y < y0 - 0.05 or hi[i].y > y0 + 0.15:
					continue
				if r.position.x < hi[i].x - 0.01 and r.end.x > lo[i].x + 0.01 and r.position.y < hi[i].z - 0.01 and r.end.y > lo[i].z + 0.01:
					best = maxf(best, hi[i].y)
		if best > -INF:
			return best
		return y0 if y0 <= b.ground + 0.001 else NAN

	## Whether a part's footprint stands on something at height y squarely enough to be joined to it (more than 6 cm
	## of shared face both ways), or on the ground.
	func _held(r: Rect2, y: float) -> bool:
		if y <= b.ground + 0.001:
			return true
		for cell in _cells(Vector3(r.position.x, y - 0.1, r.position.y), Vector3(r.end.x, y + 0.05, r.end.y)):
			for i in cell:
				if not floorish[i] or absf(hi[i].y - y) > 0.02:
					continue
				if minf(r.end.x, hi[i].x) - maxf(r.position.x, lo[i].x) > 0.06 and minf(r.end.y, hi[i].z) - maxf(r.position.y, lo[i].z) > 0.06:
					return true
		return false

	## A part's footprint turned a number of quarter turns about the item's centre (0: facing +z, 1: +x, 2: -z, 3: -x),
	## from its lowest corner (ax, az) and size, all relative to that centre.
	static func _turned(ax: float, az: float, sx: float, sz: float, turn: int) -> Rect2:
		match turn:
			0: return Rect2(ax, az, sx, sz)
			1: return Rect2(az, -ax - sx, sz, sx)
			2: return Rect2(-ax - sx, -az - sz, sx, sz)
			_: return Rect2(-az - sz, ax, sz, sx)

	## The strip `depth` deep in front of a footprint facing turn.
	static func _ahead(r: Rect2, turn: int, depth: float) -> Rect2:
		match turn:
			0: return Rect2(r.position.x, r.end.y, r.size.x, depth)
			1: return Rect2(r.end.x, r.position.y, depth, r.size.y)
			2: return Rect2(r.position.x, r.position.y - depth, r.size.x, depth)
			_: return Rect2(r.position.x - depth, r.position.y, depth, r.size.y)

	## Puts the item with its centre at (cx, cz), facing turn, if it fits: inside the room and out of the core, on a
	## floor that holds every part standing on it, clear of everything by GAP, with `front` metres clear in front of
	## it (room to sit or pass), and within the storey's share of pieces. `keep` keeps that much in front of it clear of
	## the items placed after it (the doors of a wardrobe, the front of a kitchen). Returns whether it was placed.
	func put(it: Item, cx: float, cz: float, turn: int, front := 0.0, keep := 0.0) -> bool:
		var n := it.parts.size()
		if made + n > share_end:
			return false
		var rects: Array = []
		var a := Vector2(INF, INF)
		var e := Vector2(-INF, -INF)
		for p in it.parts:
			var r := _turned(p[2] - it.w / 2, p[4] - it.d / 2, p[5], p[7], turn)
			r.position += Vector2(cx, cz)
			rects.append(r)
			a = a.min(r.position)
			e = e.max(r.end)
		var top := it.height()
		if top > cap + 0.001:
			return false
		var foot := Rect2(a, e - a)
		if not room.grow(0.001).encloses(foot) or not inner.grow(0.001).encloses(foot):
			return false
		if core.has_area() and core.grow(Furniture.GAP).intersects(foot):
			return false
		var base := _base(foot)
		if is_nan(base):
			return false
		var g := Furniture.GAP
		if not clear_of(Vector3(a.x - g, base + 0.01, a.y - g), Vector3(e.x + g, base + top + g, e.y + g)):
			return false
		if front > 0.0:
			var fr := _ahead(foot, turn, front)
			if not inner.grow(0.001).encloses(fr):
				return false
			if not clear_of(Vector3(fr.position.x, base + 0.05, fr.position.y), Vector3(fr.end.x, base + 1.0, fr.end.y)):
				return false
		for k in n:
			if it.parts[k][3] < 0.001 and not _held(rects[k], base):
				return false
		var old_mat := b.mat
		var old_part := b.part
		b.part = "furniture"
		for k in n:
			var p: Array = it.parts[k]
			var r: Rect2 = rects[k]
			b.mat = p[0]
			var q := b.box(p[1], r.position.x, base + p[3], r.position.y, r.size.x, p[6], r.size.y, p[9])
			if p[8] >= 0:
				q.paint = p[8]
			_index(b.pieces.size() - 1)
		b.mat = old_mat
		b.part = old_part
		made += n
		if keep > 0.0:
			var kr := _ahead(foot, turn, keep)
			reserved.append([Vector3(kr.position.x, base, kr.position.y), Vector3(kr.end.x, base + 2.0, kr.end.y)])
		return true

	## Puts the item with its back to one edge of the room ("x0", "x1", "z0" or "z1": the low or high side along x or
	## z), its centre at fraction t along that edge; where that is blocked, a little further out from the edge (offs),
	## then at the next fraction in ts. Returns whether it was placed.
	func against(it: Item, edge: String, ts: Array, front := 0.0, keep := 0.0, offs: Array = [0.0, 0.12, 0.25]) -> bool:
		var inset := Furniture.EDGE
		for t in ts:
			for off in offs:
				var cx := 0.0
				var cz := 0.0
				var turn := 0
				match edge:
					"z0":
						turn = 0
						cz = room.position.y + inset + off + it.d / 2
						cx = _along(room.position.x, room.end.x, it.w, t)
					"z1":
						turn = 2
						cz = room.end.y - inset - off - it.d / 2
						cx = _along(room.position.x, room.end.x, it.w, t)
					"x0":
						turn = 1
						cx = room.position.x + inset + off + it.d / 2
						cz = _along(room.position.y, room.end.y, it.w, t)
					_:
						turn = 3
						cx = room.end.x - inset - off - it.d / 2
						cz = _along(room.position.y, room.end.y, it.w, t)
				if is_nan(cx) or is_nan(cz):
					return false
				if put(it, cx, cz, turn, front, keep):
					return true
		return false

	## Where along an edge from a to e an item w wide stands at fraction t, keeping EDGE from either end; NAN if it
	## doesn't fit.
	static func _along(a: float, e: float, w: float, t: float) -> float:
		var l := a + Furniture.EDGE + w / 2
		var h := e - Furniture.EDGE - w / 2
		if h < l - 0.001:
			return NAN
		return lerpf(l, maxf(l, h), clampf(t, 0.0, 1.0))

	## Puts up to `most` items made by `make` at spots about `step` apart across the area, taken in an order shuffled
	## by the building's generator, trying each spot as it is and a little to either side, at each of the turns.
	## Returns how many it put.
	func scatter(make: Callable, turns: Array, step: float, most: int, area: Rect2, front := 0.0, keep := 0.0) -> int:
		var nx := maxi(1, int(area.size.x / step))
		var nz := maxi(1, int(area.size.y / step))
		var spots: Array = []
		for i in nx:
			for j in nz:
				spots.append(area.position + Vector2((i + 0.5) * area.size.x / nx, (j + 0.5) * area.size.y / nz))
		for i in range(spots.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var t: Vector2 = spots[i]
			spots[i] = spots[j]
			spots[j] = t
		var placed := 0
		var shifts := [Vector2.ZERO, Vector2(0.4, 0), Vector2(-0.4, 0), Vector2(0, 0.4), Vector2(0, -0.4)]
		for s in spots:
			if placed >= most:
				break
			var it: Item = make.call()
			var done := false
			for d in shifts:
				for t in turns:
					if put(it, s.x + d.x, s.y + d.y, t, front, keep):
						done = true
						break
				if done:
					break
			if done:
				placed += 1
		return placed
