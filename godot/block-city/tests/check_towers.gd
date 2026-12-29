extends SceneTree
## Checks the towers (towers.gd) each come down their own way, beyond what check_kinds.gd checks of every building
## kind (standing on every lot and seed, coming down when the whole ground storey or its left half is cut):
##   leaning   cut only the left tower's legs: the right tower, which leans on it through the bridge, comes down too
##   diagrid   take out one diagonal's foot on the front face: the lattice passes its load round and it stands
##   petal     the balconies are cantilevers (nothing under them but the street); cut the ring of columns at the
##             street, core left standing, and the floors come down off the core
##   bays      the bays are cantilevers out of the slab edge; cut the front row of columns and the front comes down
##   tapered   cut the columns on its left side and the left half of its core: the core can't carry the floors
##             alone, and it comes down
## Prints what came down, and how long until nothing moved. Exits with an error code if any fails.
##
##   godot --headless --path godot/block-city --script res://tests/check_towers.gd [-- --kind leaning]

const RUN_FOR := 30.0
const LOT := 0
const SEED := 7

var holder: Node3D
var world: World
var bad := 0
var f := 0
var jobs: Array = ["leaning", "diagrid", "petal", "bays", "tapered"]
var pw: PieceWorld
var job := ""
var t := 0.0
var watch: PackedInt32Array
var still_for := 0.0
var settled_at := -1.0
var origin := Vector3.ZERO
var com0 := Vector3.ZERO


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var k := args.find("--kind")
	if k >= 0 and k + 1 < args.size():
		jobs = [args[k + 1]]
	holder = Node3D.new()
	get_root().add_child(holder)
	world = World.new()
	holder.add_child(world)


func _check(ok: bool, what: String) -> void:
	print(("  ok: " if ok else "  FAILED: ") + what)
	if not ok:
		bad += 1


func _process(_d: float) -> bool:
	f += 1
	if f < 2 or pw != null:
		return false
	if jobs.is_empty():
		print("towers failing checks: ", bad)
		quit(1 if bad > 0 else 0)
		return true
	_start(jobs.pop_front())
	return false


func _start(kind: String) -> void:
	job = kind
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([SEED, kind, LOT])
	var m := Generator.build(kind, Generator.LOTS[LOT], Generator.LOT_SIZE[LOT], 1, 20000, rng, kind)
	var s: Structure = m.structure
	origin = s.origin
	pw = PieceWorld.new()
	pw.threaded = false
	holder.add_child(pw)
	pw.build(world, [s])
	print("%s: %s, %d pieces, %d storeys" % [kind, s.label, s.pieces.size(), m.storeys])
	_check(pw.stats.freed == 0 and pw.solver.over.is_empty(), "%s stands untouched" % kind)
	watch = PackedInt32Array()
	var cut := 0
	var structural := func(i: int) -> bool:
		var p: Structure.Piece = pw.pieces[i]
		return not pw.interior[i] and p.mat != "glass" and not p.trim
	match kind:
		"leaning":
			# The right tower above its legs is watched; only the left tower's legs are cut.
			for i in pw.pieces.size():
				var r := pw.pieces[i].pos - origin
				if structural.call(i) and r.x > 1.0 and r.y > 6.0:
					watch.append(i)
				if r.x < -0.5 and r.y > 0.0 and r.y < 2.6 and pw.pieces[i].bearing and pw._still(i):
					pw.destroy(i)
					cut += 1
		"diagrid":
			# One ground node in the middle of the front face of the first tower, and the diagonals on it.
			var best := -1
			for i in pw.pieces.size():
				var p: Structure.Piece = pw.pieces[i]
				var r := p.pos - origin
				if p.role == "column" and p.mat == "steel" and r.y < 0.5 and r.z > 0.0 and r.x < 0.0:
					if best < 0 or absf(r.x - (pw.pieces[best].pos - origin).x) < 0.01 or r.x > (pw.pieces[best].pos - origin).x:
						best = i
			for i in pw.pieces.size():
				var r := pw.pieces[i].pos - origin
				if structural.call(i) and r.y > 6.0:
					watch.append(i)
			if best >= 0:
				var b0: Vector3 = pw.pieces[best].pos
				for i in pw.pieces.size():
					var p: Structure.Piece = pw.pieces[i]
					if p.role in ["column", "brace"] and p.pos.y < 2.0 and p.pos.distance_to(b0) < 1.4 and pw._still(i):
						pw.destroy(i)
						cut += 1
		"petal":
			# The cantilevers have nothing under them: no piece of a balcony rests on anything but the floor's edge.
			var under := 0
			var strips := 0
			for i in pw.pieces.size():
				var p: Structure.Piece = pw.pieces[i]
				if p.role == "deck" and p.paint == 0xeeebe4 and not p.trim:
					strips += 1
					for j in p.neighbours:
						var q: Structure.Piece = pw.pieces[j]
						if absf(q.pos.y + q.size.y / 2 - (p.pos.y - p.size.y / 2)) < 0.03:
							under += 1
			_check(strips > 100 and under == 0, "the %d balcony strips are cantilevers with nothing under them (%d supports found)" % [strips, under])
			for i in pw.pieces.size():
				var p: Structure.Piece = pw.pieces[i]
				var r := p.pos - origin
				if structural.call(i) and r.y > 6.0 and p.role != "shear_wall":
					watch.append(i)
				if p.role == "column" and r.y > 0.0 and r.y < 2.6 and pw._still(i):
					pw.destroy(i)
					cut += 1
		"bays":
			var bays := 0
			for i in pw.pieces.size():
				var p: Structure.Piece = pw.pieces[i]
				var r := p.pos - origin
				if p.role == "deck" and p.paint >= 0 and not p.trim and p.size.y < 0.4:
					bays += 1
				if structural.call(i) and r.y > 6.0 and r.z > 1.5:
					watch.append(i)
				if p.role == "column" and r.y > 0.0 and r.y < 2.6 and r.z > 1.5 and pw._still(i):
					pw.destroy(i)
					cut += 1
			_check(bays > 60, "%d bay window cantilevers" % bays)
		"tapered":
			for i in pw.pieces.size():
				var p: Structure.Piece = pw.pieces[i]
				var r := p.pos - origin
				if structural.call(i) and r.y > 6.0:
					watch.append(i)
				if p.role in ["column", "shear_wall"] and r.y - p.size.y / 2 > -0.05 and r.y < 2.7 and r.x < -0.5 and pw._still(i):
					pw.destroy(i)
					cut += 1
	com0 = _com()
	pw.check_support()
	print("  %d pieces taken out at the street, %d watched" % [cut, watch.size()])
	t = 0.0
	still_for = 0.0
	settled_at = -1.0


func _com() -> Vector3:
	var c := Vector3.ZERO
	var m := 0.0
	for i in watch:
		if pw.alive[i]:
			c += pw.transform_of(i).origin * pw.pieces[i].mass
			m += pw.pieces[i].mass
	return c / maxf(m, 1e-6)


func _physics_process(dt: float) -> bool:
	if pw == null:
		return false
	t += dt
	var moving := 0
	for i in pw.pieces.size():
		if pw.alive[i] and pw.moving[i]:
			moving += 1
	if moving == 0:
		still_for += dt
		if still_for > 0.5 and settled_at < 0.0:
			settled_at = t - still_for
	else:
		still_for = 0.0
	if t < RUN_FOR and settled_at < 0.0:
		return false
	var fell := 0
	for i in watch:
		if not pw.alive[i] or not pw._still(i) or pw.transform_of(i).origin.y < pw.pieces[i].pos.y - 1.5:
			fell += 1
	var share := fell / maxf(1.0, watch.size())
	var moved := _com() - com0
	print("  %.0f%% of what was watched came down; %s; its middle moved %.1f m along x" % [share * 100.0,
		"still after %.1f s" % settled_at if settled_at >= 0.0 else "still moving at %.0f s" % RUN_FOR, moved.x])
	match job:
		"leaning":
			_check(share > 0.5, "the right tower came down with the left one's legs cut (%.0f%%)" % (share * 100))
		"diagrid":
			_check(share < 0.05, "the lattice carried round one lost foot (%.0f%% came down)" % (share * 100))
		"petal":
			_check(share > 0.5, "the floors came down off the core once the ring was cut (%.0f%%)" % (share * 100))
		"bays":
			_check(share > 0.5, "the front came down when its columns were cut (%.0f%%)" % (share * 100))
		"tapered":
			_check(share > 0.5, "it came down with its left side cut (%.0f%%)" % (share * 100))
	pw.queue_free()
	pw = null
	return false
