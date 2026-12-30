class_name Structure
extends RefCounted
## The things to knock down: buildings made of pieces (blocks, posts, boards, beams) that touch each other.
## Ported from src/stress/structure.ts of the web version: the same materials, the same piece layout, the same joints.

## What each material weighs and how it behaves. span: how far (m) it can reach out sideways from something holding it up.
## density in tonnes per cubic metre. reach: how far a blast carries through it. safe_impact: a knock (m/s) it takes unhurt.
## The figures for every material, old and new, are kept in one registry (MaterialLib, scripts/materials.gd, written
## from real engineering data by tools/gen_materials.py); each entry carries these four along with its strength,
## stiffness, fire data and look.
const MATERIALS := MaterialLib.LIB

## How each material breaks, burns, sparks and throws dust: as its family does (yellow and engineering brick break as
## brick, sandstone and granite as stone, precast as concrete, aluminium and corrugated sheet as steel, clay tiles as
## brick and asphalt shingles as wood: they burn). Plaster is a family of its own: it
## breaks into flat, pale lumps and white dust, and neither burns nor sparks.
const FAMILY := MaterialLib.FAMILY

static func family(m: String) -> String:
	return FAMILY.get(m, m)


## Weight per cubic metre of a piece that no builder gave a material (the old timber-and-stone buildings), by kind.
const DENSITY := {"post": 0.7, "board": 0.55, "beam": 0.7, "block": 2.4}


class Piece:
	var id: int
	var kind: String
	var mat: String
	var pos: Vector3        ## centre, before anything moves
	var size: Vector3
	var anchored := false   ## standing on the ground (or bolted into it)
	var bolted := false     ## bolted into the ground: never moves, whatever happens to what stands on it (the web version's anchored)
	var bearing := false    ## carries the floors above it
	var paint := -1         ## a painted colour (0xRRGGBB) in place of the material's own, or -1
	var mass := 0.0         ## size times density
	var part := ""          ## the part of the building it belongs to (a bell tower against a church, "furniture"), or ""
	var trim := false       ## dressing on a face (a band, sill, frame, fascia): held up by what it touches, holds nothing
	var hangs := false      ## fixed under the piece above it (a light fixture, its rod): held up from above
	var neighbours: PackedInt32Array = PackedInt32Array()  ## indices of pieces it touches face to face
	## The structural member it is part of, as Members builds them: its role ("column", "girder", "beam", "joist",
	## "deck", "brace", "shear_wall", "infill", "bearing_wall", "stud", "sheathing", "footing", "pile_cap"), or ""
	## for what is not a member (glass, trim, the insides, the old timber buildings).
	var role := ""
	var member := -1        ## which member (its pieces share the number), or -1
	var joint := ""         ## how this member is fixed to the next ("bolted", "welded"...), or "" for its role's usual
	## The connection at each joint, one per neighbour in the same order (an index into Members.JOINT_NAMES): how the
	## two pieces are fixed together, which sets what that joint holds before it lets go (StructureSolver).
	var joints: PackedByteArray = PackedByteArray()
	## Reinforcing steel in concrete, as the share of its cross-section that is bar (0.02 is a well-reinforced column, a
	## floor slab under 0.01): -1 where nobody set it (what is not concrete, or concrete from before members had bars),
	## which the solver treats as it always did. Reinforced concrete cracks under load or a blast but hangs on by its
	## bars until they yield; plain concrete (0) is weaker in bending and lets go once it cracks (StructureSolver).
	var rebar := -1.0
	## How well the building is tied together where this piece meets the next (Structure.redundancy): 1 for an ordinary
	## design, more where floors and connections are tied through so the load can find another way round a lost column,
	## less for a building put up with only simple connections. Scales what its connections hold and how far its floors
	## and beams can reach out to bridge a gap (StructureSolver).
	var tie := 1.0
	## A member drawn along a slope (a brace): the unit direction of its axis, or zero for an ordinary box. Its physics
	## and the solvers' joints still use the box (pos, size: one step of the stair the member is built of), but it is
	## drawn, and collides once it falls, as a bar of section bar.y (across, in its plane) by bar.z (out of its plane)
	## and bar.x long, centred on pos along axis (see look()).
	var axis := Vector3.ZERO
	var bar := Vector3.ZERO
	## A truss member (Members.brace): carries its load along its axis, a straight line between the gusset plates at
	## its two ends, not by reaching out piece to piece. ax_comp and ax_tens: what the whole member holds pushed
	## (buckling, EN 1993-1-1 6.3.1) and pulled (yield, or tearing at the bolt holes), in tonnes along its axis;
	## section: its real cross-section, for the overlays and the tests (Members.BRACE_SECTIONS).
	var truss := false
	var ax_comp := 0.0
	var ax_tens := 0.0
	var section := ""

	## How the piece is drawn: the unit cube scaled to its box, or turned and scaled to its bar.
	func look() -> Basis:
		if axis == Vector3.ZERO:
			return Basis.from_scale(size)
		var r := bar_frame()
		return Basis(r.x * bar.x, r.y * bar.y, r.z * bar.z)

	## The bar's own frame: x along its axis, y across it in its plane, z out of its plane.
	func bar_frame() -> Basis:
		var n2 := Vector3(0, 0, 1) if absf(axis.z) < 1e-4 else Vector3(1, 0, 0)
		var n1 := n2.cross(axis).normalized()
		return Basis(axis, n1, n2)


var name: String
var label: String
var pieces: Array[Piece] = []
## The rooms and doors inside it, as InteriorWalls planned them (empty for what has no interior), in the building's
## own coordinates: origin is where its 0, 0, 0 is in the world.
var rooms: Array = []
var doors: Array = []
var origin := Vector3.ZERO
## How the building stands up (Members.SYSTEMS): the frame that carries its floors down and the one that keeps it
## square against a sideways push, such as "rc_frame_masonry" or "steel_core". "" for what is not a building.
var system := ""
## How well it is tied together, as Structure.Piece.tie (Members.REDUNDANCY): "robust", "normal" or "minimal".
var redundancy := "normal"
## Where it stands on the ground: "pads" (a spread footing under each column), "strips" (under bearing walls),
## "piles" (pile caps under columns), "raft" (a basement's raft on piles) or "".
var foundation := ""


class Builder:
	var origin: Vector3
	var id_base: int
	var detail := 1
	var mat := ""           ## "" keeps the old defaults: stone for blocks, wood for everything else
	var bearing := false
	var part := ""          ## the part new pieces belong to, while set
	var ground := 0.0       ## the height the building stands on: 0, or the floor of its basement pit
	var role := ""          ## the role new pieces take, while Members builds a member
	var member := -1        ## the member new pieces belong to, while set
	var joint := ""         ## the connection new pieces are fixed with, while set
	var members := 0        ## members made so far
	var tie := 1.0          ## Structure.Piece.tie for new pieces (Members.design sets it for the whole building)
	var rebar := -1.0       ## reinforcing for new concrete pieces, -1: by their role (Members.REBAR) when finished
	var system := ""        ## see Structure.system
	var redundancy := "normal"
	var foundation := ""
	var pieces: Array[Piece] = []
	var rooms: Array = []   ## set by InteriorWalls
	var doors: Array = []

	func _init(at: Vector2, base: int, d := 1) -> void:
		origin = Vector3(at.x, 0, at.y)
		id_base = base
		detail = d

	## A box with its lowest corner at (x, y, z) relative to the building's origin. density < 0 takes the material's own;
	## bolted fixes it to the ground for good.
	func box(kind: String, x: float, y: float, z: float, sx: float, sy: float, sz: float, density := -1.0, bolted := false) -> Piece:
		var p := Piece.new()
		p.id = id_base + pieces.size()
		p.kind = kind
		p.mat = mat if mat != "" else ("stone" if kind == "block" else "wood")
		var dens: float = density
		if dens < 0:
			dens = MATERIALS[mat]["density"] if mat != "" else DENSITY[kind]
		p.mass = sx * sy * sz * dens
		p.size = Vector3(sx, sy, sz)
		p.pos = origin + Vector3(x + sx / 2, y + sy / 2, z + sz / 2)
		p.bolted = bolted
		p.anchored = y < ground + 0.001 or bolted
		p.bearing = bearing
		p.part = part
		p.role = role
		p.member = member
		p.joint = joint
		p.tie = tie
		p.rebar = rebar
		pieces.append(p)
		return p

	## A run of boards along x or z, cut into detail parts along its length.
	func run(kind: String, x: float, y: float, z: float, length: float, sy: float, sz: float, along_x: bool) -> void:
		var parts := detail
		var l := length / parts
		for i in parts:
			if along_x:
				box(kind, x + i * l, y, z, l, sy, sz)
			else:
				box(kind, x, y, z + i * l, sz, sy, l)

	## Runs f with new pieces made of m (and load-bearing if b).
	func with_mat(m: String, f: Callable, b := false) -> void:
		var old_m := mat
		var old_b := bearing
		mat = m
		bearing = b
		f.call()
		mat = old_m
		bearing = old_b

	func finish(n: String, l := "") -> Structure:
		var s := Structure.new()
		s.name = n
		s.label = l
		s.pieces = pieces
		s.rooms = rooms
		s.doors = doors
		s.origin = origin
		s.system = system
		s.redundancy = redundancy
		s.foundation = foundation
		Members.reinforce(pieces)
		Structure.connect_pieces(pieces)
		Members.connect_joints(pieces)
		return s


## A joint wherever two pieces touch face to face. A grid of 2 m cells keeps it to near neighbours.
static func connect_pieces(pieces: Array[Piece]) -> void:
	var grid := {}
	for i in pieces.size():
		var p := pieces[i]
		var lo := ((p.pos - p.size / 2 - Vector3.ONE * 0.03) / 2.0).floor()
		var hi := ((p.pos + p.size / 2 + Vector3.ONE * 0.03) / 2.0).floor()
		for x in range(int(lo.x), int(hi.x) + 1):
			for y in range(int(lo.y), int(hi.y) + 1):
				for z in range(int(lo.z), int(hi.z) + 1):
					var k := Vector3i(x, y, z)
					if not grid.has(k):
						grid[k] = PackedInt32Array()
					grid[k].append(i)
	var seen := {}
	for cell in grid.values():
		for a in cell.size():
			for b in range(a + 1, cell.size()):
				var i: int = cell[a]
				var j: int = cell[b]
				var key := mini(i, j) * 1000003 + maxi(i, j)
				if seen.has(key):
					continue
				seen[key] = true
				if touching(pieces[i], pieces[j]):
					pieces[i].neighbours.append(j)
					pieces[j].neighbours.append(i)


static func touching(a: Piece, b: Piece) -> bool:
	const EPS := 0.03
	var d := (a.pos - b.pos).abs()
	var s := (a.size + b.size) / 2
	var gap := s - d          # > 0 where they overlap along that axis
	var flat := 0             # axes where the faces meet
	var overlap := 0          # axes where they share some width
	for k in 3:
		if absf(gap[k]) < EPS:
			flat += 1
		elif gap[k] > 0.05:
			overlap += 1
	return flat == 1 and overlap == 2
