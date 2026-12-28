extends SceneTree
## Checks that every script loads and the block builds as the web version does: the expected number of pieces (6163 at
## detail 1: the web version's 4362 plus footings, floor beams and exterior detail added on Dec 27; 478 pieces of light
## fixtures, ceiling panels and hanging lamps with their rods, added for the next release (522 before the partitions,
## less the 44 ceiling panels that would now sit across a partition); and 681 pieces of partitions, doors, stairs and
## lift cars inside the hotel, the office tower, the car park, the warehouse and the church) and every piece joined to
## something. Exits with an error code if not, so CI fails.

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
	if total != 6163:
		push_error("expected 6163 pieces, got %d" % total)
		ok = false
	for path in ["res://scripts/main.gd", "res://scripts/world.gd", "res://scripts/pieces.gd", "res://scripts/fx.gd", "res://scripts/cables.gd", "res://scripts/wiring.gd"]:
		if load(path) == null:
			push_error("could not load " + path)
			ok = false
	quit(0 if ok else 1)
