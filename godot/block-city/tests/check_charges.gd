extends SceneTree
## Checks the charge plan: groups go off at their delay, the charges in a group one after another at their spacing, in
## the order they were placed, and charges due together go off in the same step. Exits with an error code if not.

func _init() -> void:
	var rig := Charges.new()
	get_root().add_child(rig)
	rig.delay[0] = 0.0
	rig.stagger[0] = 0.25
	rig.delay[2] = 1.0
	rig.stagger[2] = 0.0
	rig.group = 2
	rig.add(Vector3(0, 0, 3))
	rig.add(Vector3(0, 0, 4))
	rig.group = 0
	rig.kind = "cutter"
	rig.add(Vector3(0, 0, 0))
	rig.add(Vector3(0, 0, 1))
	rig.add(Vector3(0, 0, 2))
	var length := rig.length()
	rig.fire()
	var batches: Array = []
	for n in 120:
		var due := rig.step(1.0 / 60.0)
		if not due.is_empty():
			batches.append([snappedf(rig.clock if rig.counting() else n / 60.0 + 1.0 / 60.0, 0.01), due.map(func(c): return [c.group, c.at.z, c.kind])])
	print("charge plan: ", batches)
	var ok := batches.size() == 4 and is_equal_approx(length, 1.0)
	ok = ok and batches[0][1] == [[0, 0.0, "cutter"]] and batches[1][1] == [[0, 1.0, "cutter"]] and batches[2][1] == [[0, 2.0, "cutter"]]
	ok = ok and batches[3][1].size() == 2 and batches[3][1][0][0] == 2
	ok = ok and not rig.counting() and rig.count() == 0
	ok = ok and Charges.reach_for("cutter", "steel") > Charges.reach_for("cutter", "brick")
	if not ok:
		push_error("charge plan check failed")
	quit(0 if ok else 1)
