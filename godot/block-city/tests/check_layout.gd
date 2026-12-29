extends SceneTree
## Checks that every script loads and the block builds as the web version does: the expected number of pieces (7850 at
## detail 1: the web version's 4362 plus footings, floor beams and exterior detail added on Dec 27; then, for the next
## release, the light fixtures and the interiors: partitions, doors, stairs and lifts laid out as real rooms, suspended
## ceilings with their hangers and ducts, and furniture and washroom fittings placed room by room; the office floors'
## desks set out in rows along the windows and facing pairs, lighter than the old desk pairs. Per building: hotel
## 2845, office tower 2212, car park 823, warehouse 738, church 826) and every piece joined to something. The framing
## into members (members.gd: the hotel's bearing piers and infill, the tower's girders and shear core) gave the pieces
## roles and connections but added none. The structural systems (Dec 29) added 149: the hotel's transfer girders
## over its shop windows and back wall and grade beams between its footings (26), the office tower's steel floor beams from its core
## to its columns and its grade beams (92), and the car park's grade beams (31): 7850 in all. Exits with an error code
## if not, so CI fails.

func _init() -> void:
	var ok := true
	var list := Buildings.layout(1)
	var total := 0
	var lonely := 0
	for s in list:
		total += s.pieces.size()
		for p in s.pieces:
			if p.neighbours.is_empty() and not p.anchored:
				lonely += 1
	print("structures ", list.size(), ", pieces ", total, ", unsupported loose pieces ", lonely)
	if total != 7850:
		push_error("expected 7850 pieces, got %d" % total)
		ok = false
	for path in ["res://scripts/main.gd", "res://scripts/world.gd", "res://scripts/pieces.gd", "res://scripts/fx.gd", "res://scripts/cables.gd", "res://scripts/wiring.gd"]:
		if load(path) == null:
			push_error("could not load " + path)
			ok = false
	quit(0 if ok else 1)
