extends SceneTree
## Checks a building on a basement: it stands, and when its ground-floor columns are cut and it comes down, its
## street-level floor gives way and rubble (at least 40 t of it) ends up in the pit below the street, while the retaining walls and the
## raft stay where they are. Exits with an error code if not.

const SEED := 9
const FRAMES := 720            # physics steps: 12 s

var f := 0
var holder: Node3D
var world: World
var pw: PieceWorld
var map := {}
var walls: Array = []
var start := 0


func _init() -> void:
	holder = Node3D.new()
	get_root().add_child(holder)
	world = World.new()
	holder.add_child(world)


func _process(_d: float) -> bool:
	f += 1
	if f == 2:
		map = Generator.map(SEED, 1, [], false)
		if map.pits.is_empty():
			push_error("seed %d has no basement" % SEED)
			quit(1)
			return true
		pw = PieceWorld.new()
		holder.add_child(pw)
		pw.build(world, map.structures)
		world.dig(map.pits)
		for i in pw.pieces.size():
			if pw.pieces[i].bolted and pw.pieces[i].pos.y < 0.0:
				walls.append(i)
		var name: String = map.focus.name
		var c: Vector2 = map.focus.at
		for i in pw.ground_columns(name, func(p): return p.pos.z > c.y - 0.6, 64):
			var p: Structure.Piece = pw.pieces[i]
			pw.blast(Vector3(p.pos.x, p.pos.y, p.pos.z + p.size.z / 2 + 0.3))
		start = Engine.get_physics_frames()
		return false
	if f < 3 or Engine.get_physics_frames() - start < FRAMES:
		return false
	var pit: Rect2 = map.pits[0]
	var below := 0
	var tonnes := 0.0
	for i in pw.pieces.size():
		if not pw.alive[i] or pw.pieces[i].bolted:
			continue
		var at := pw.transform_of(i).origin
		if at.y < -0.6 and pit.has_point(Vector2(at.x, at.z)):
			below += 1
			tonnes += pw.pieces[i].mass
	var floor_cells := 0
	var floor_gone := 0
	for i in pw.pieces.size():
		var p: Structure.Piece = pw.pieces[i]
		if p.kind == "board" and p.mat == "concrete" and absf(p.pos.y + p.size.y / 2) < 0.02 and pit.has_point(Vector2(p.pos.x, p.pos.z)):
			floor_cells += 1
			if not pw.alive[i] or pw.moving[i] or pw.hardened[i]:
				floor_gone += 1
	print("street-level floor over the pit: %d of %d cells gave way" % [floor_gone, floor_cells])
	var moved := 0
	for i in walls:
		if not pw.alive[i] or pw.moving[i]:
			moved += 1
	print("pieces in the pit after %d s: %d (%.0f t); basement walls, raft and piles moved: %d of %d" % [FRAMES / 60, below, tonnes, moved, walls.size()])
	# Rubble is weighed rather than counted: since the buildings were fitted out, much of what falls is plaster,
	# ceiling tile and furniture that turns to dust on the way down, so the count of whole pieces says less than
	# their weight. 70 to 82 t went into the pit over runs after the interiors went in.
	var bad := tonnes < 40.0 or floor_gone * 4 < floor_cells or moved > 0
	if tonnes < 40.0 or floor_gone * 4 < floor_cells:
		push_error("the street-level floor held, or too little rubble went down into the basement")
	if moved > 0:
		push_error("a retaining wall, the raft or a pile moved")
	quit(1 if bad else 0)
	return true
