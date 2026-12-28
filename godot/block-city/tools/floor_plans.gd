extends SceneTree
## Writes the room plans of a few buildings to JSON for tools/floor_plans.py to draw: the hotel's ground floor and an
## upper floor, a floor of the office tower, and from the seeded maps a floor of flats, a street level with shops and a
## floor of a seeded office. For each: the rooms (type, rects, area), the doors (where, how wide, which way the leaf
## swings) and the pieces standing on that storey between knee and head height (outer walls and columns, partitions,
## door leaves, furniture), all in the building's own coordinates (x, z). Seeds are searched in order for the flats,
## shops and office. Run: ~/godot/godot --headless --path . -s tools/floor_plans.gd [-- out.json]

const OUT := "/tmp/block_city_floor_plans.json"


func _init() -> void:
	var out := OUT
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out = args[0]
	var plans := []
	var block := Buildings.layout(1)
	for s in block:
		if s.rooms.is_empty():
			continue
		var types := _types(s)
		if types.has("guest_room"):
			plans.append(_plan(s, 0, "hotel-ground", "Hotel, street level (classic block)"))
			plans.append(_plan(s, _upper(s, "guest_room"), "hotel-upper", "Hotel, guest floor (classic block)"))
		elif types.has("open_plan") and not plans.any(func(p): return p.key == "office-tower"):
			plans.append(_plan(s, _upper(s, "open_plan"), "office-tower", "Office tower, typical floor (classic block)"))
	var want := {"flats": true, "shops": true, "seeded-office": true}
	for seed in range(1, 200):
		if want.is_empty():
			break
		var m := Generator.map(seed, 1)
		for s in m.structures:
			if s.rooms.is_empty() or block.any(func(q): return q.name == s.name):
				continue
			var types := _types(s)
			if want.has("shops") and _on(s, 0, "shop") >= 2:
				plans.append(_plan(s, 0, "shops", "Shops at street level (seed %d, %s)" % [seed, s.label]))
				want.erase("shops")
			elif want.has("flats") and types.has("living") and _on(s, _upper(s, "living"), "living") >= 2:
				plans.append(_plan(s, _upper(s, "living"), "flats", "Flats, upper floor (seed %d, %s)" % [seed, s.label]))
				want.erase("flats")
			elif want.has("seeded-office") and types.has("open_plan") and seed > 1:
				plans.append(_plan(s, _upper(s, "open_plan"), "seeded-office", "Office, typical floor (seed %d, %s)" % [seed, s.label]))
				want.erase("seeded-office")
	var f := FileAccess.open(out, FileAccess.WRITE)
	f.store_string(JSON.stringify({"plans": plans}))
	f.close()
	print("floor plans: %d written to %s (missing: %s)" % [plans.size(), out, want.keys()])
	quit(0 if want.is_empty() else 1)


func _types(s: Structure) -> Dictionary:
	var t := {}
	for r in s.rooms:
		t[r.type] = true
	return t


## How many rooms of a type are on a storey.
func _on(s: Structure, k: int, type: String) -> int:
	var n := 0
	for r in s.rooms:
		if r.storey == k and r.type == type:
			n += 1
	return n


## A storey above the street with rooms of a type: the second such, or the first where there is only one.
func _upper(s: Structure, type: String) -> int:
	var ks := []
	for r in s.rooms:
		if r.type == type and r.storey > 0 and not r.storey in ks:
			ks.append(r.storey)
	ks.sort()
	if ks.is_empty():
		return 0
	return ks[mini(1, ks.size() - 1)]


func _plan(s: Structure, k: int, key: String, title: String) -> Dictionary:
	var o := s.origin
	var y0 := 0.0
	var rooms := []
	var leaves := {}
	for r in s.rooms:
		if r.storey != k:
			continue
		y0 = r.y0
		var rects := []
		var area := 0.0
		for q: Rect2 in r.rects:
			rects.append([q.position.x, q.position.y, q.end.x, q.end.y])
			area += q.get_area()
		rooms.append({"id": r.id, "type": r.type, "unit": r.unit, "rects": rects, "area": area,
			"items": r.items.map(func(it): return it.kind)})
	var doors := []
	for d in s.doors:
		if d.storey != k:
			continue
		for id in d.leaves:
			leaves[id] = true
		var into := Vector2.ZERO
		for r in s.rooms:
			if r.id == d.into:
				into = r.rect.get_center()
		doors.append({"kind": d.kind, "ax": d.ax, "p": d.p, "t": d.t, "o0": d.o0, "o1": d.o1,
			"into": [into.x, into.y], "swing": d.get("swing", [])})
	var pieces := []
	var lo := y0 + 0.25
	var hi := y0 + 1.6
	for p in s.pieces:
		var b0 := p.pos.y - p.size.y / 2
		var b1 := p.pos.y + p.size.y / 2
		if b1 < lo or b0 > hi or p.hangs:
			continue
		var cls := "wall"
		if leaves.has(p.id):
			cls = "leaf"
		elif p.part == "furniture":
			cls = "furniture"
		elif p.mat == "plaster" or p.kind == "partition":
			cls = "partition"
		elif p.mat == "glass":
			cls = "glass"
		elif p.trim:
			continue
		elif p.bearing and p.size.x < 1.2 and p.size.z < 1.2:
			cls = "column"
		pieces.append({"c": cls, "x0": p.pos.x - p.size.x / 2 - o.x, "z0": p.pos.z - p.size.z / 2 - o.z,
			"x1": p.pos.x + p.size.x / 2 - o.x, "z1": p.pos.z + p.size.z / 2 - o.z, "mat": p.mat, "kind": p.kind})
	return {"key": key, "title": title, "building": s.name, "storey": k, "rooms": rooms, "doors": doors, "pieces": pieces}
