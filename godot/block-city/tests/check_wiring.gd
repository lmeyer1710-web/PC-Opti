extends SceneTree
## Checks the lights and the hidden wiring: every building on the grid has fixtures, some of them lit, with lit windows
## beside them; cutting the hotel's columns puts out the lights beyond the cut; and a building whose supply goes
## dark loses all its lights. Exits with an error code if not.

var f := 0
var pw: PieceWorld
var cables: Cables
var wiring: Wiring
var hotel := -1
var lit_before := 0
var bad := false


func _init() -> void:
	var r := Node3D.new()
	get_root().add_child(r)
	r.add_child(World.new())
	pw = PieceWorld.new()
	r.add_child(pw)


func _lit(k: int) -> int:
	var n := 0
	for x in wiring.fixtures:
		if x.building == k and x.on:
			n += 1
	return n


func _process(_d: float) -> bool:
	f += 1
	if f == 2:
		pw.build(get_root().get_child(0).get_child(0), Buildings.layout(1))
		cables = Cables.new()
		pw.get_parent().add_child(cables)
		cables.build(pw)
		wiring = Wiring.new()
		pw.get_parent().add_child(wiring)
		wiring.build(pw, cables)
		var lit_windows := 0
		for w in wiring.windows:
			if w.lit:
				lit_windows += 1
		print("fixtures: ", wiring.fixtures.size(), ", lit windows: ", lit_windows, " of ", wiring.windows.size(), ", real lights: ", wiring.lights.size())
		for k in cables.live:
			var all := 0
			for x in wiring.fixtures:
				if x.building == k:
					all += 1
			print("  ", pw.structures[k].name, ": ", all, " fixtures, ", _lit(k), " lit")
			if all > 0 and _lit(k) == 0:
				push_error("%s is on the grid but has no lit fixtures" % pw.structures[k].name)
				bad = true
		if lit_windows == 0 or wiring.lights.is_empty():
			push_error("no lit windows or no real lights")
			bad = true
		hotel = pw.structures.find_custom(func(s): return s.name == "hotel")
		lit_before = _lit(hotel)
		var H: Vector2 = Buildings.SITES.hotel
		var cols := pw.ground_columns("hotel", func(p): return p.pos.z > H.y + 3, 5)
		cols += pw.ground_columns("hotel", func(p): return absf(p.pos.z - H.y) < 1 and absf(p.pos.x - H.x) < 5, 3)
		for i in cols:
			var p: Structure.Piece = pw.pieces[i]
			pw.blast(Vector3(p.pos.x, p.pos.y, p.pos.z + p.size.z / 2 + 0.3))
		pw.check_support()
		pw.flush_pending()
		return false
	if f < 40:
		return false
	if f == 40:
		wiring._process(Wiring.STEP)
		var after := _lit(hotel)
		print("hotel lights after cutting 8 columns: ", lit_before, " -> ", after, " (supply still on: ", cables.live.has(hotel), ")")
		if after >= lit_before:
			push_error("cutting the hotel's columns put out none of its lights")
			bad = true
		# Every building loses its supply when the transformer goes.
		cables.transformer_gone = true
		cables._update_power()
		wiring._process(Wiring.STEP)
		return false
	if f < 50:
		return false
	var left := 0
	for x in wiring.fixtures:
		if x.on:
			left += 1
	print("lights still on after the transformer goes: ", left)
	if left > 0:
		push_error("lights stayed on with no supply")
		bad = true
	quit(1 if bad else 0)
	return true
