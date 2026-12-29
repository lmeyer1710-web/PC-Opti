class_name Buildings
extends RefCounted
## The buildings on the block, ported from src/stress/buildings.ts of the web version: same sizes, same pieces.

## Where each building stands (x, z), as in src/stress/layout.ts.
const SITES := {
	"hotel": Vector2(-20, -14),
	"glass": Vector2(8, -24),
	"garage": Vector2(27, -2),
	"warehouse": Vector2(-27, 13),
	"tower": Vector2(11, 11),
	"crane": Vector2(21, -23),
	"church": Vector2(2, 36),
}

## Where the power poles stand round the square (see src/stress/cables.ts), and the one that carries a transformer.
const POLES: Array[Vector2] = [Vector2(-12, -5), Vector2(4, -6), Vector2(17, -6), Vector2(-12, 18), Vector2(7, 19)]
const TRANSFORMER_POLE := 1


static func slab(b: Structure.Builder, x0: float, z0: float, w: float, d: float, y: float, t: float, nx: int, nz: int) -> void:
	Members.deck(b, x0, z0, w, d, y, t, nx, nz)


## A column in segs stacked pieces, so a charge at its foot can take out the bottom without the whole column.
static func column(b: Structure.Builder, x: float, y: float, z: float, sx: float, h: float, sz: float, segs: int) -> void:
	Members.column(b, x, y, z, sx, h, sz, segs)


## Light fixtures under the ceiling of each storey: flat panels under the floor slabs ("panel"), or lamps hanging on a
## rod ("pendant", the rod `drop` metres long), about `spacing` apart. Each is a small piece of its own: it holds nothing
## up, hangs off the slab it is fixed to, falls with it, and glows while its circuit has power (wiring.gd: the wiring
## inside the building is not drawn, only followed). Only where there is a clear ceiling with room under it, so none
## sits in a wall or across a beam, and only under the structure: never under a bed or a shelf of the furniture.
## Where the storey has a suspended ceiling (interior_ceilings.gd) the panels go in it instead: flush light panels
## fixed under the ceiling tiles, a little closer together (offices are lit more evenly than a bare soffit), hanging
## from the ceiling panel and wired through it and its rods. These come first, so the cap never leaves a ceiling dark;
## a slab over a ceiling gets none, as the ceiling under it leaves it no clear room.
static func fixtures(b: Structure.Builder, style: String, spacing := 3.2, drop := 0.55, cap := 160) -> void:
	var mounts: Array[Structure.Piece] = []
	var ceilings: Array[Structure.Piece] = []
	for p in b.pieces:
		if p.mat == "glass" or p.mat == "fixture" or p.trim or p.part == "furniture" or p.size.y > 0.6 or minf(p.size.x, p.size.z) < 0.8:
			continue
		if p.pos.y - p.size.y / 2 < 2.4:
			continue
		if p.mat == "ceiling_tile":
			ceilings.append(p)
		else:
			mounts.append(p)
	ceilings.append_array(mounts)
	var made := 0
	for p in ceilings:
		var in_ceiling := p.mat == "ceiling_tile"
		var gap := spacing * (0.75 if in_ceiling else 1.0)
		var nx := maxi(1, roundi(p.size.x / gap))
		var nz := maxi(1, roundi(p.size.z / gap))
		var under := p.pos.y - p.size.y / 2
		for i in nx:
			for j in nz:
				if made >= cap:
					return
				var cx := p.pos.x - p.size.x / 2 + (i + 0.5) * p.size.x / nx
				var cz := p.pos.z - p.size.z / 2 + (j + 0.5) * p.size.z / nz
				if style == "panel" or in_ceiling:
					var thick := 0.03 if in_ceiling else 0.05
					var sz := Vector3(1.2, thick, 0.6) if p.size.x >= p.size.z else Vector3(0.6, thick, 1.2)
					var at := Vector3(cx, under - sz.y / 2, cz)
					if not _clear(b, at - Vector3(0, 0.6, 0), sz + Vector3(0.2, 1.2, 0.2)):
						continue
					_fixture(b, at, sz)
				else:
					var rod := Vector3(0.04, drop, 0.04)
					var shade := Vector3(0.44, 0.16, 0.44)
					var low := under - drop - shade.y
					if not _clear(b, Vector3(cx, low - 0.4 + (under - low + 0.4) / 2, cz), Vector3(0.8, under - low + 0.4, 0.8)):
						continue
					b.with_mat("steel", func():
						var r := b.box("post", cx - rod.x / 2 - b.origin.x, under - drop, cz - rod.z / 2 - b.origin.z, rod.x, rod.y, rod.z)
						r.paint = 0x2a2a2a
						r.hangs = true)
					_fixture(b, Vector3(cx, low + shade.y / 2, cz), shade)
				made += 1


static func _fixture(b: Structure.Builder, at: Vector3, sz: Vector3) -> void:
	b.with_mat("fixture", func():
		var f := b.box("board", at.x - sz.x / 2 - b.origin.x, at.y - sz.y / 2, at.z - sz.z / 2 - b.origin.z, sz.x, sz.y, sz.z)
		f.trim = true
		f.hangs = true)


## True when nothing already built overlaps the box (centre, size); touching is fine.
static func _clear(b: Structure.Builder, at: Vector3, sz: Vector3) -> bool:
	for q in b.pieces:
		var gap := (sz + q.size) / 2 - (at - q.pos).abs()
		if gap.x > 0.01 and gap.y > 0.01 and gap.z > 0.01:
			return false
	return true


## A concrete footing under a column or along a wall, below the street (bolted: the ground holds it). Columns and walls
## stand on it, so it is the bottom of every load path, as in a real building; it is never blown out or moved.
static func footing(b: Structure.Builder, x: float, z: float, sx: float, sz: float, depth := 0.8) -> void:
	Members.footing(b, x, z, sx, sz, depth)


## A concrete beam under a floor between two supports, along x (from x0 to x1, centred on z) or along z.
static func beam_x(b: Structure.Builder, x0: float, x1: float, z: float, top: float, depth: float, width := 0.4) -> void:
	Members.beam(b, true, x0, x1, z, top, depth, width)


static func beam_z(b: Structure.Builder, z0: float, z1: float, x: float, top: float, depth: float, width := 0.4) -> void:
	Members.beam(b, false, z0, z1, x, top, depth, width)


## A strip of trim standing proud of a building face: a sill, a string course, a cornice. face is "+z", "-z", "+x" or
## "-x"; along is where it runs on that face (from a0 to a1), y0 and h its height, out how far it stands proud. It
## touches the face, so the wall holds it up, and it falls with the wall.
## Trim never carries anything (the solver treats it as it does glass): a band round a floor must not let the walls
## above hang off it once the columns below are gone.
static func trim(b: Structure.Builder, face: String, plane: float, a0: float, a1: float, y0: float, h: float, out: float) -> Structure.Piece:
	var p: Structure.Piece
	match face:
		"+z": p = b.box("board", a0, y0, plane, a1 - a0, h, out)
		"-z": p = b.box("board", a0, y0, plane - out, a1 - a0, h, out)
		"+x": p = b.box("board", plane, y0, a0, out, h, a1 - a0)
		_: p = b.box("board", plane - out, y0, a0, out, h, a1 - a0)
	p.trim = true
	return p


## Chunks per bay along one side: more, smaller chunks at higher detail levels.
static func chunks(detail: int) -> int:
	return mini(4, 1 + ceili(detail / 2.0))


## A seven-storey hotel from the 1920s: a ground floor of concrete columns with glass shop fronts, six storeys of brick
## walls with tall windows, concrete floors on a column grid, a stone parapet and a sign on a steel frame on the roof.
## The front (with the shop windows) faces +z.
static func hotel(at: Vector2, detail: int, id_base := 20000) -> Structure:
	var b := Structure.Builder.new(at, id_base)
	Members.design(b, "rc_frame_masonry", "normal", "pads")
	const W := 14.4
	const D := 10.0
	const G := 4.2
	const H := 3.2
	const T := 0.4
	const N := 6
	const WALL := 0.5
	var xs := [-7.2, -3.6, 0.0, 3.6, 7.2]
	var zs := [-5.0, 0.0, 5.0]
	var n := chunks(detail)
	var col_at := func(c: float, size: float) -> float: return minf(W / 2 - size, maxf(-W / 2, c - size / 2))
	var col_at_z := func(c: float, size: float) -> float: return minf(D / 2 - size, maxf(-D / 2, c - size / 2))

	# Ground floor: a 5 by 3 grid of columns. These hold up everything.
	b.with_mat("concrete", func():
		for x in xs:
			for z in zs:
				column(b, col_at.call(x, 0.8), 0, col_at_z.call(z, 0.8), 0.8, G, 0.8, 3), true)
	# Shop windows in every bay of the front and the two sides, a brick wall at the back. They stop under the transfer
	# girders that carry the brick walls above (hotel_structure).
	b.with_mat("glass", func():
		for i in 4:
			var x0: float = xs[i] + (0.8 if i == 0 else 0.4)
			var x1: float = xs[i + 1] - (0.8 if i == 3 else 0.4)
			b.box("board", x0, 0, D / 2 - 0.5, x1 - x0, G - TRANSFER, 0.12)
		for x in [-W / 2 + 0.34, W / 2 - 0.46]:
			for j in 2:
				var z0: float = zs[j] + (0.8 if j == 0 else 0.4)
				var z1: float = zs[j + 1] - (0.8 if j == 1 else 0.4)
				b.box("board", x, 0, z0, 0.12, G - TRANSFER, z1 - z0))
	# The ground floor is a concrete frame: the back wall is brick infill between its columns, holding none of it up.
	for i in 4:
		var x0: float = xs[i] + (0.8 if i == 0 else 0.4)
		var x1: float = xs[i + 1] - (0.8 if i == 3 else 0.4)
		Members.infill(b, "brick", true, -D / 2 + 0.15, x0, x1, 0, G - TRANSFER, WALL, 5, maxi(2, roundi((x1 - x0) / 0.95)))
	slab(b, -W / 2, -D / 2, W, D, G, T, 4 * n, 2 * n)

	for s in N:
		var y0 := G + T + s * (H + T)
		# Interior columns where the grid lines cross inside the building.
		b.with_mat("concrete", func():
			for x in xs.slice(1, 4):
				Members.column(b, x - 0.3, y0, -0.3, 0.6, H, 0.6, 1), true)
		# Front and back walls: brick piers on the grid lines, a sill wall, a tall window and a lintel in each bay.
		for side in [[D / 2 - WALL, true], [-D / 2, false]]:
			var z: float = side[0]
			var front: bool = side[1]
			# Above the shops the walls carry the floors: brick piers on the grid lines and the courses on each steel
			# lintel are load-bearing masonry; the sill wall under each window is infill and carries nothing.
			for x in xs:
				Members.bearing_wall(b, "brick", true, z, col_at.call(x, 0.9), col_at.call(x, 0.9) + 0.9, y0, H, WALL, 4, 1)
			for i in 4:
				var x0: float = col_at.call(xs[i], 0.9) + 0.9
				var x1: float = col_at.call(xs[i + 1], 0.9)
				var w := x1 - x0
				Members.infill(b, "brick", true, z, x0, x1, y0, 1.0, WALL, 1, 3)
				Members.bearing_wall(b, "brick", true, z, x0, x1, y0 + H - 0.4, 0.4, WALL, 1, 3)
				# A steel lintel over the window carries the bricks above it, bearing on the piers either side.
				b.with_mat("steel", func(): Members.member(b, "lintel", func(): b.box("beam", x0, y0 + H - 0.55, z, w, 0.15, WALL)))
				b.with_mat("glass", func():
					for c in 2:
						b.box("board", x0 + c * w / 2, y0 + 1.0, z + (0.1 if front else 0.28), w / 2, H - 1.55, 0.12))
		# The two side walls, between the corner piers.
		for x in [-W / 2, W / 2 - WALL]:
			Members.bearing_wall(b, "brick", false, x, -0.45, 0.45, y0, H, WALL, 4, 1)
			for zz in [[-D / 2 + WALL, -0.45], [0.45, D / 2 - WALL]]:
				var z0: float = zz[0]
				var z1: float = zz[1]
				var d := z1 - z0
				Members.infill(b, "brick", false, x, z0, z1, y0, 1.0, WALL, 1, 4)
				Members.bearing_wall(b, "brick", false, x, z0, z1, y0 + H - 0.4, 0.4, WALL, 1, 4)
				b.with_mat("steel", func(): Members.member(b, "lintel", func(): b.box("beam", x, y0 + H - 0.55, z0, WALL, 0.15, d)))
				b.with_mat("glass", func():
					for c in 2:
						b.box("board", x + 0.19, y0 + 1.0, z0 + 0.2 + c * (d - 0.4) / 2, 0.12, H - 1.55, (d - 0.4) / 2))
		slab(b, -W / 2, -D / 2, W, D, y0 + H, T, 4 * n, 2 * n)
	# A stone parapet round the roof.
	var roof := G + T + N * (H + T)
	b.with_mat("stone", func():
		for i in 8:
			b.box("block", -W / 2 + i * W / 8, roof, D / 2 - 0.6, W / 8, 0.9, 0.6)
			b.box("block", -W / 2 + i * W / 8, roof, -D / 2, W / 8, 0.9, 0.6)
		for j in 4:
			var z0 := -D / 2 + 0.6 + j * (D - 1.2) / 4
			b.box("block", -W / 2, roof, z0, 0.6, 0.9, (D - 1.2) / 4)
			b.box("block", W / 2 - 0.6, roof, z0, 0.6, 0.9, (D - 1.2) / 4))
	# The sign: two steel posts over the interior columns, a cross bar, and a painted board between them.
	b.with_mat("steel", func():
		for x in [-3.75, 3.45]:
			b.box("post", x, roof, -0.15, 0.3, 4.6, 0.3)
		b.box("beam", -3.75, roof + 4.6, -0.15, 7.5, 0.3, 0.3))
	b.with_mat("wood", func():
		for k in 4:
			b.box("board", -3.45 + k * 1.725, roof + 1.4, -0.15, 1.725, 3.2, 0.3))
	for p in b.pieces:
		if p.mat == "wood" and p.pos.y > roof + 1:
			p.paint = 0xb3352a
	hotel_structure(b, xs, zs, col_at, col_at_z, G, H, T, N, WALL, W, D)
	hotel_dress(b, xs, zs, col_at, col_at_z, G, H, T, N, WALL, W, D, roof)
	var floors: Array = [{"y0": 0.0, "h": G, "ground": true}]
	for s in N:
		floors.append({"y0": G + T + s * (H + T), "h": H, "ground": false})
	Interiors.fit_out(b, {"kind": "hotel", "W": W, "D": D, "wall": WALL, "xs": xs, "zs": zs, "col": 0.6, "floors": floors,
		"beam": 0.4, "core": Rect2(), "front": "+z"})
	fixtures(b, "panel")
	return b.finish("hotel", "Hotel")


## How deep the hotel's transfer girders are: the deep concrete beams on the ground-floor columns that carry the brick
## walls of the storeys above over the shop windows.
const TRANSFER := 0.6


## The hotel's hidden structure: footings under the column grid and the back wall, tied together by grade beams; deep
## transfer girders on the ground-floor columns round the outside, carrying the brick bearing walls above over the
## shop windows; and concrete beams under every floor between the inner columns and from them out to the walls, so
## each floor's weight goes slab, beam, column, footing.
static func hotel_structure(b: Structure.Builder, xs: Array, zs: Array, col_at: Callable, col_at_z: Callable, G: float, H: float, T: float, N: int, WALL: float, W: float, D: float) -> void:
	var pxs: Array = []
	var pzs: Array = []
	for x in xs:
		pxs.append(col_at.call(x, 0.8) + 0.4)
	for z in zs:
		pzs.append(col_at_z.call(z, 0.8) + 0.4)
	for x in xs:
		for z in zs:
			var cx: float = col_at.call(x, 0.8)
			var cz: float = col_at_z.call(z, 0.8)
			footing(b, cx - 0.4, cz - 0.4, 1.6, 1.6)
	# Grade beams between the pads (the back line already has its strip footing).
	Members.grade_beams(b, pxs, pzs, 1.6, [pzs[0]])
	# Transfer girders round the outside on the ground-floor columns: the front and back under the bearing walls, and
	# the two sides, between the columns.
	b.with_mat("concrete", func():
		for i in 4:
			var x0: float = col_at.call(xs[i], 0.8) + 0.8
			var x1: float = col_at.call(xs[i + 1], 0.8)
			Members.transfer(b, true, x0, x1, D / 2 - WALL / 2, G, TRANSFER, WALL)
			Members.transfer(b, true, x0, x1, -D / 2 + WALL / 2, G, TRANSFER, WALL)
		for j in 2:
			var z0: float = col_at_z.call(zs[j], 0.8) + 0.8
			var z1: float = col_at_z.call(zs[j + 1], 0.8)
			Members.transfer(b, false, z0, z1, -W / 2 + WALL / 2, G, TRANSFER, WALL)
			Members.transfer(b, false, z0, z1, W / 2 - WALL / 2, G, TRANSFER, WALL), true)
	# The back wall's strip footing, between the column pads.
	for i in 4:
		var x0: float = col_at.call(xs[i], 0.8) + 1.2
		var x1: float = col_at.call(xs[i + 1], 0.8) - 0.4
		footing(b, x0, -D / 2 - 0.15, x1 - x0, 0.8, 0.6)
	b.with_mat("concrete", func():
		# Under the first floor: along the middle line between the ground columns, and across from the middle columns
		# to the front and back ones.
		for i in 4:
			beam_x(b, col_at.call(xs[i], 0.8) + 0.8, col_at.call(xs[i + 1], 0.8), 0.0, G, 0.5)
		for x in xs.slice(1, 4):
			beam_z(b, col_at_z.call(zs[0], 0.8) + 0.8, col_at_z.call(zs[1], 0.8), x, G, 0.5)
			beam_z(b, col_at_z.call(zs[1], 0.8) + 0.8, col_at_z.call(zs[2], 0.8), x, G, 0.5)
		# Under each floor above: the inner columns are 0.6 square on the middle line; the side walls and the front and
		# back walls carry the ends.
		for s in N:
			var top := G + T + s * (H + T) + H
			var stops := [-W / 2 + WALL]
			for x in xs.slice(1, 4):
				stops.append(x - 0.3)
				stops.append(x + 0.3)
			stops.append(W / 2 - WALL)
			for k in range(0, stops.size(), 2):
				beam_x(b, stops[k], stops[k + 1], 0.0, top, 0.4)
			for x in xs.slice(1, 4):
				beam_z(b, -D / 2 + WALL, -0.3, x, top, 0.4)
				beam_z(b, 0.3, D / 2 - WALL, x, top, 0.4))


## What makes the hotel read as a 1920s building rather than a stack of boxes: stone bases on the shop-front columns, a
## painted fascia over the shop windows, a stone band at every floor, stone sills and painted frames at every window,
## a deep cornice and a coping on the parapet, and on the roof a stair house, air-conditioning units and a water tank.
static func hotel_dress(b: Structure.Builder, xs: Array, zs: Array, col_at: Callable, col_at_z: Callable, G: float, H: float, T: float, N: int, WALL: float, W: float, D: float, roof: float) -> void:
	var first := b.pieces.size()
	b.with_mat("stone", func():
		# Bases on the ground-floor columns facing the street.
		for x in xs:
			var cx: float = col_at.call(x, 0.8)
			trim(b, "+z", D / 2, cx, cx + 0.8, 0, 0.75, 0.1)
		for z in zs:
			var cz: float = col_at_z.call(z, 0.8)
			trim(b, "-x", -W / 2, cz, cz + 0.8, 0, 0.75, 0.1)
			trim(b, "+x", W / 2, cz, cz + 0.8, 0, 0.75, 0.1)
		)
	b.with_mat("concrete", func():
		# A band at every floor above the first, round all four sides; the top one is the cornice. Cast stone (concrete):
		# a run that long hung off the floor edge needs concrete's reach, as a real string course needs its ties.
		for s in N + 1:
			var yf := G + s * (H + T)
			var top := s == N
			var h := T + (0.25 if top else 0.0)
			var y := yf - (0.25 if top else 0.0)
			var out := 0.35 if top else 0.1
			if s == 0:
				continue
			for i in 4:
				# The front and back runs reach past the corners over the side runs' ends, so the band wraps round.
				var a0: float = xs[i] - (out if i == 0 else 0.0)
				var a1: float = xs[i + 1] + (out if i == 3 else 0.0)
				trim(b, "+z", D / 2, a0, a1, y, h, out)
				trim(b, "-z", -D / 2, a0, a1, y, h, out)
			for j in 2:
				trim(b, "-x", -W / 2, zs[j], zs[j + 1], y, h, out)
				trim(b, "+x", W / 2, zs[j], zs[j + 1], y, h, out)
		)
	b.with_mat("stone", func():
		# Coping on top of the front and back parapet, overhanging the outside.
		for i in 8:
			b.box("board", -W / 2 + i * W / 8, roof + 0.9, D / 2 - 0.6, W / 8, 0.12, 0.72).trim = true
			b.box("board", -W / 2 + i * W / 8, roof + 0.9, -D / 2 - 0.12, W / 8, 0.12, 0.72).trim = true)
	# Stone sills under every upper-floor window, front, back and sides; painted timber frames in the front windows.
	for s in N:
		var y0 := G + T + s * (H + T)
		for i in 4:
			var x0: float = col_at.call(xs[i], 0.9) + 0.9
			var x1: float = col_at.call(xs[i + 1], 0.9)
			var w := x1 - x0
			b.with_mat("stone", func():
				trim(b, "+z", D / 2, x0 - 0.08, x1 + 0.08, y0 + 0.86, 0.14, 0.12)
				trim(b, "-z", -D / 2, x0 - 0.08, x1 + 0.08, y0 + 0.86, 0.14, 0.12))
			b.with_mat("wood", func():
				# The front glass sits 0.1 in from the wall's inner line; frames stand just in front of it on the sill wall:
				# two jambs and a mullion between the panes. They stop just short of the lintel, so the wall above never
				# rests on them.
				var gz := D / 2 - WALL + 0.22
				for fx in [x0, x0 + w / 2 - 0.04, x1 - 0.08]:
					b.box("board", fx, y0 + 1.0, gz, 0.08, H - 1.62, 0.08).trim = true)
		for x in [-W / 2, W / 2 - WALL]:
			var face := "-x" if x < 0 else "+x"
			var plane := -W / 2 if x < 0 else W / 2
			for zz in [[-D / 2 + WALL, -0.45], [0.45, D / 2 - WALL]]:
				b.with_mat("stone", func():
					trim(b, face, plane, zz[0] + 0.12, zz[1] - 0.12, y0 + 0.86, 0.14, 0.12))
	for p in b.pieces.slice(first):
		if p.mat == "wood":
			p.paint = 0xdcd5c4
	# A painted fascia over the shop windows, the length of the front, carrying the hotel's name board.
	b.with_mat("wood", func():
		for i in 4:
			var a: float = col_at.call(xs[i], 0.8) + 0.8
			var e: float = col_at.call(xs[i + 1], 0.8)
			var f := trim(b, "+z", D / 2, a, e, G - 0.55, 0.55 + T, 0.14)
			f.paint = 0x23382f)
	# On the roof: a brick stair house with a concrete lid, three air-conditioning units and a water tank on steel legs.
	b.with_mat("brick", func():
		b.box("block", -6.4, roof, -4.3, 2.2, 2.6, 0.3)
		b.box("block", -6.4, roof, -2.3, 2.2, 2.6, 0.3)
		b.box("block", -6.4, roof, -4.0, 0.3, 2.6, 1.7)
		b.box("block", -4.5, roof, -4.0, 0.3, 2.6, 1.7))
	b.with_mat("concrete", func(): b.box("board", -6.5, roof + 2.6, -4.4, 2.4, 0.2, 2.4))
	b.with_mat("steel", func():
		for u in [[0.6, -3.6], [2.2, -3.6], [0.6, 2.4]]:
			b.box("block", u[0], roof, u[1], 1.2, 0.85, 0.9)
		for lx in [4.4, 5.8]:
			for lz in [1.4, 2.8]:
				b.box("post", lx, roof, lz, 0.15, 1.6, 0.15)
		b.box("board", 4.3, roof + 1.6, 1.3, 1.8, 0.12, 1.8))
	b.with_mat("wood", func():
		var t := b.box("block", 4.4, roof + 1.72, 1.4, 1.6, 1.5, 1.6)
		t.paint = 0x6b5a48)


## [u0, u1] with the gaps (pairs [g0, g1]) cut out of it: a list of the pairs [p0, p1] that are left.
static func cut_gaps(u0: float, u1: float, gaps: Array) -> Array:
	var parts := [[u0, u1]]
	for g in gaps:
		var g0: float = g[0]
		var g1: float = g[1]
		var next := []
		for q in parts:
			var p0: float = q[0]
			var p1: float = q[1]
			if p1 <= g0 or p0 >= g1:
				next.append([p0, p1])
			else:
				next.append([p0, minf(p1, g0)])
				next.append([maxf(p0, g1), p1])
		parts = next
	return parts


## Gaps (pairs [a, e]) each widened by m on both sides.
static func widen(gaps: Array, m: float) -> Array:
	var out := []
	for g in gaps:
		var a: float = g[0]
		var e: float = g[1]
		out.append([a - m, e + m])
	return out


## A ten-storey office tower: a steel frame (columns at every grid point, a steel ring beam at every floor), a concrete
## core in the middle that carries much of the weight, concrete floors, and a glass curtain wall all round.
static func glass_tower(at: Vector2, detail: int, id_base := 30000) -> Structure:
	var b := Structure.Builder.new(at, id_base, detail)
	Members.design(b, "steel_core", "robust", "pads")
	const S := 10.8
	const H := 3.2
	const T := 0.4
	const N := 10
	const C := 0.4
	var lines := [-5.4, -1.8, 1.8, 5.4]
	var n := chunks(detail)
	var at0 := func(c: float) -> float: return minf(S / 2 - C, maxf(-S / 2, c - C / 2))
	for s in N:
		var y0 := s * (H + T)
		# Perimeter columns.
		b.with_mat("steel", func():
			for x in lines:
				for z in lines:
					if not (absf(x) > 2 or absf(z) > 2):
						continue
					column(b, at0.call(x), y0, at0.call(z), C, H, C, 2), true)
		# The core: four concrete walls round the middle bay. The front one has a door into the stair and a pair of lift
		# doors (see InteriorWalls), each with a lintel over it between the piers either side.
		# Its walls are shear walls, cast to the floors: they keep the tower square, so the perimeter frame is bolted.
		b.with_mat("concrete", func(): Members.member(b, "shear_wall", func():
			b.box("block", -1.8, y0, -1.8, 3.6, H, 0.4)
			var sd := InteriorWalls.TOWER_STAIR_DOOR
			var ld := InteriorWalls.TOWER_LIFT_DOOR
			for pier in [[-1.8, sd.x], [sd.y, ld.x], [ld.y, 1.8]]:
				b.box("block", pier[0], y0, 1.4, pier[1] - pier[0], H, 0.4)
			for o in [sd, ld]:
				b.box("block", o.x, y0 + InteriorWalls.DOOR_H, 1.4, o.y - o.x, H - InteriorWalls.DOOR_H, 0.4)
			b.box("block", -1.8, y0, -1.4, 0.4, H, 2.8)
			b.box("block", 1.4, y0, -1.4, 0.4, H, 2.8), "cast"), true)
		# Glass between the perimeter columns, two panes a bay.
		b.with_mat("glass", func():
			for i in 3:
				var a0: float = at0.call(lines[i]) + C
				var a1: float = at0.call(lines[i + 1])
				var w := (a1 - a0) / 2
				for k in 2:
					b.box("board", a0 + k * w, y0, -S / 2, w, H, 0.1)
					b.box("board", a0 + k * w, y0, S / 2 - 0.1, w, H, 0.1)
					b.box("board", -S / 2, y0, a0 + k * w, 0.1, H, w)
					b.box("board", S / 2 - 0.1, y0, a0 + k * w, 0.1, H, w))
		# The floor above: a steel ring girder on the columns (bolted to their caps), concrete inside it.
		var yf := y0 + H
		b.with_mat("steel", func(): Members.member(b, "girder", func():
			for i in 3:
				var a0 := -S / 2 + i * S / 3
				var w := S / 3
				var z_in := C if i == 0 else 0.0
				var w_in := C if (i == 0 or i == 2) else 0.0
				b.box("beam", a0, yf, -S / 2, w, T, C)
				b.box("beam", a0, yf, S / 2 - C, w, T, C)
				b.box("beam", -S / 2, yf, a0 + z_in, C, T, w - w_in)
				b.box("beam", S / 2 - C, yf, a0 + z_in, C, T, w - w_in), "bolted"), true)
		slab(b, -S / 2 + C, -S / 2 + C, S - 2 * C, S - 2 * C, yf, T, 3 * n, 3 * n)
		# Steel floor beams under the slab from the core out to the perimeter columns, on the column lines either side
		# of the core: the slab spans between them, and they tie the frame to the core that keeps it square (a shear
		# tab at the core's cast-in plate, another at the column). Each pair at a corner meets at a right angle, the
		# one along x framing into the side of the one along z.
		b.with_mat("steel", func():
			for sx in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					Members.beam(b, false, minf(sz * 1.8, sz * (S / 2 - C)), maxf(sz * 1.8, sz * (S / 2 - C)), sx * 1.8, yf, FLOOR_BEAM, 0.3)
					var e0: float = sx * (1.8 + 0.15)
					var e1: float = sx * (S / 2 - C)
					Members.beam(b, true, minf(e0, e1), maxf(e0, e1), sz * 1.8, yf, FLOOR_BEAM, 0.3), true)
	# A lattice mast on the roof.
	var roof := N * (H + T)
	b.with_mat("steel", func():
		for k in 4:
			for xz in [[-0.6, -0.6], [0.4, -0.6], [-0.6, 0.4], [0.4, 0.4]]:
				b.box("post", xz[0], roof + k * 1.5, xz[1], 0.2, 1.3, 0.2)
			b.box("board", -0.6, roof + k * 1.5 + 1.3, -0.6, 1.2, 0.2, 1.2))
	# Footings: a pad under each perimeter column and a raft under the core, the perimeter pads tied by grade beams.
	for x in lines:
		for z in lines:
			if absf(x) > 2 or absf(z) > 2:
				footing(b, at0.call(x) - 0.4, at0.call(z) - 0.4, C + 0.8, C + 0.8)
	footing(b, -2.2, -2.2, 4.4, 4.4, 1.2)
	var pc: Array = lines.map(func(l): return at0.call(l) + C / 2)
	for e in [pc[0], pc[3]]:
		for i in 3:
			Members.grade_beam(b, true, pc[i] + 0.6, pc[i + 1] - 0.6, e)
			Members.grade_beam(b, false, pc[i] + 0.6, pc[i + 1] - 0.6, e)
	# Fins: steel mullions outside the glass on every column line, each running down in front of the ring beam below,
	# so the faces read as a curtain wall rather than flat sheets. They sit on the columns, not on the glass: a fin
	# the glass hung from would be overloaded by it.
	b.with_mat("steel", func():
		for s in N:
			var y0 := s * (H + T)
			var yb := y0 - T if s > 0 else 0.0
			var stops := []
			for i in 4:
				stops.append(at0.call(lines[i]) + C / 2)
			for u in stops:
				trim(b, "+z", S / 2, u - 0.06, u + 0.06, yb, y0 + H - yb, 0.22)
				trim(b, "-z", -S / 2, u - 0.06, u + 0.06, yb, y0 + H - yb, 0.22)
				trim(b, "+x", S / 2, u - 0.06, u + 0.06, yb, y0 + H - yb, 0.22)
				trim(b, "-x", -S / 2, u - 0.06, u + 0.06, yb, y0 + H - yb, 0.22)
		# Plant on the roof: air-conditioning units and a lift motor room.
		for u in [[2.2, 2.2], [2.2, -3.4], [-3.6, 2.2]]:
			b.box("block", u[0], roof, u[1], 1.4, 1.0, 1.1))
	b.with_mat("concrete", func(): b.box("block", -4.4, roof, -4.4, 2.4, 2.2, 2.4))
	var tower_floors: Array = []
	for s in N:
		tower_floors.append({"y0": s * (H + T), "h": H, "ground": s == 0})
	Interiors.fit_out(b, {"kind": "office", "W": S, "D": S, "wall": C, "xs": lines, "zs": lines, "col": C, "floors": tower_floors,
		"beam": FLOOR_BEAM, "core": Rect2(-1.8, -1.8, 3.6, 3.6), "front": "+z"})
	fixtures(b, "panel")
	return b.finish("glass tower", "Office tower")


## How deep the office tower's steel floor beams are.
const FLOOR_BEAM := 0.35


## A four-level concrete car park: columns on a grid, slab decks, and a low wall round each deck.
static func garage(at: Vector2, detail: int, id_base := 40000) -> Structure:
	var b := Structure.Builder.new(at, id_base, detail)
	Members.design(b, "rc_flat_slab", "normal", "pads")
	const W := 16.0
	const D := 12.0
	const H := 2.7
	const T := 0.4
	const N := 4
	const C := 0.6
	var xs := [-8.0, -4.0, 0.0, 4.0, 8.0]
	var zs := [-6.0, -2.0, 2.0, 6.0]
	var n := chunks(detail)
	var pos := func(c: float, half: float) -> float: return minf(half - C, maxf(-half, c - C / 2))
	for s in N:
		var y0 := s * (H + T)
		b.with_mat("concrete", func():
			for x in xs:
				for z in zs:
					column(b, pos.call(x, W / 2), y0, pos.call(z, D / 2), C, H, C, 2), true)
		slab(b, -W / 2, -D / 2, W, D, y0 + H, T, 4 * n, 3 * n)
		# The low wall on the deck, between the columns of the level above: along the long sides and the back, open at
		# the front for the ramp.
		b.with_mat("concrete", func():
			for i in 4:
				var a: float = pos.call(xs[i], W / 2) + C
				var e: float = pos.call(xs[i + 1], W / 2)
				var w := (e - a) / 2
				for k in 2:
					b.box("block", a + k * w, y0 + H + T, -D / 2, w, 1, 0.25)
					b.box("block", a + k * w, y0 + H + T, D / 2 - 0.25, w, 1, 0.25)
			for j in 3:
				var a: float = pos.call(zs[j], D / 2) + C
				var e: float = pos.call(zs[j + 1], D / 2)
				b.box("block", -W / 2, y0 + H + T, a, 0.25, 1, e - a))
		# A steel crash barrier along the open end of each deck, between the columns of the level above.
		if s < N - 1:
			b.with_mat("steel", func():
				for j in 3:
					var a: float = pos.call(zs[j], D / 2) + C
					var e: float = pos.call(zs[j + 1], D / 2)
					b.box("beam", W / 2 - 0.2, y0 + H + T + 0.45, a, 0.12, 0.3, e - a))
	# Under each deck, down-stand beams along every row of columns (the deep ribs seen in any car park), and a pad
	# footing under every column.
	for s in N:
		var top := s * (H + T) + H
		b.with_mat("concrete", func():
			for z in zs:
				var zc: float = pos.call(z, D / 2) + C / 2
				for i in 4:
					beam_x(b, pos.call(xs[i], W / 2) + C, pos.call(xs[i + 1], W / 2), zc, top, 0.55, 0.4))
	for x in xs:
		for z in zs:
			footing(b, pos.call(x, W / 2) - 0.4, pos.call(z, D / 2) - 0.4, C + 0.8, C + 0.8)
	Members.grade_beams(b, xs.map(func(x): return pos.call(x, W / 2) + C / 2), zs.map(func(z): return pos.call(z, D / 2) + C / 2), C + 0.8)
	var deck_floors: Array = []
	for s in N:
		deck_floors.append({"y0": s * (H + T), "h": H, "ground": s == 0})
	Interiors.fit_out(b, {"kind": "car_park", "W": W, "D": D, "wall": C, "xs": xs, "zs": zs, "col": C, "floors": deck_floors,
		"beam": 0.55, "core": Rect2(), "front": "+z"})
	fixtures(b, "panel", 4.0)
	return b.finish("garage", "Car park")


## One course of bricks along a warehouse wall from a to z (a < z), offset by half a brick on odd courses.
static func warehouse_course(a: float, z: float, c: int, brick: float, put: Callable) -> void:
	var u := a
	var first := brick / 2 if c % 2 == 1 else brick
	var k := 0
	while u < z - 0.01:
		var u1 := minf(z, u + (first if k == 0 else brick))
		put.call(u, u1)
		u = u1
		k += 1


## A long brick warehouse: walls of bricks in a running bond with steel lintels over tall windows, and a timber roof of
## beams across the building and boards along it.
static func warehouse(at: Vector2, detail: int, id_base := 50000) -> Structure:
	var b := Structure.Builder.new(at, id_base, detail)
	Members.design(b, "bearing_masonry", "normal", "strips")
	var walls_from := b.pieces.size()
	const L := 15.0
	const D := 9.0
	const WALL := 0.45
	const COURSE := 0.5
	const COURSES := 12
	const BRICK := 1.0
	# Windows: on each long wall, three openings from course 3 to course 7, with a steel lintel in course 8 that reaches
	# half a metre into the wall on each side, so it bears on the bricks below its ends.
	var windows := []
	for c in [-5.0, 0.0, 5.0]:
		windows.append([c - 1, c + 1])
	var gaps := func(n: int) -> Array:
		if n >= 3 and n < 8:
			return windows
		if n == 8:
			return widen(windows, 0.5)
		return []
	b.with_mat("brick", func():
		for c in COURSES:
			var y := c * COURSE
			var g: Array = gaps.call(c)
			for z in [-D / 2, D / 2 - WALL]:
				# Bricks that would fill a window are left out; the ones round its edge are cut to the opening.
				warehouse_course(-L / 2, L / 2, c, BRICK, func(u0: float, u1: float):
					for q in cut_gaps(u0, u1, g):
						var p0: float = q[0]
						var p1: float = q[1]
						if p1 - p0 > 0.05:
							b.box("block", p0, y, z, p1 - p0, COURSE, WALL))
			for x in [-L / 2, L / 2 - WALL]:
				warehouse_course(-D / 2 + WALL, D / 2 - WALL, c + 1, BRICK, func(u0: float, u1: float):
					b.box("block", x, y, u0, WALL, COURSE, u1 - u0)), true)
	# Each of the four walls is one load-bearing member, mortared to the next at the corners.
	Members.tag(b, walls_from, "bearing_wall", func(p: Structure.Piece) -> String:
		if absf(absf(p.pos.z - b.origin.z) - (D / 2 - WALL / 2)) < 0.01:
			return "z%d" % signi(p.pos.z - b.origin.z)
		return "x%d" % signi(p.pos.x - b.origin.x), "mortar")
	# Glass in the openings, and a steel lintel over each, carrying the bricks above.
	for z in [-D / 2, D / 2 - WALL]:
		for win in windows:
			var a: float = win[0]
			var e: float = win[1]
			b.with_mat("glass", func():
				b.box("board", a, 3 * COURSE, z + 0.17, (e - a) / 2, 5 * COURSE, 0.1)
				b.box("board", a + (e - a) / 2, 3 * COURSE, z + 0.17, (e - a) / 2, 5 * COURSE, 0.1))
			b.with_mat("steel", func(): Members.member(b, "lintel", func(): b.box("beam", a - 0.5, 8 * COURSE, z, e - a + 1, COURSE, WALL)), true)
	# The roof: timber beams across the building resting on the long walls, boards along it on top.
	var top := COURSES * COURSE
	# Each beam is a joist bearing on the wall tops; the boards are the roof deck, nailed down to them.
	b.with_mat("wood", func():
		for i in 6:
			Members.member(b, "joist", func(): b.box("beam", -L / 2 + 0.6 + i * ((L - 1.6) / 5), top, -D / 2, 0.4, 0.5, D), "bearing")
		Members.member(b, "deck", func():
			for k in 6:
				b.run("board", -L / 2, top + 0.5, -D / 2 + k * (D / 6), L, 0.15, D / 6, true), "nailed"))
	# Strip footings under all four walls.
	for k in 3:
		footing(b, -L / 2 - 0.2 + k * (L + 0.4) / 3, -D / 2 - 0.2, (L + 0.4) / 3, WALL + 0.4, 0.6)
		footing(b, -L / 2 - 0.2 + k * (L + 0.4) / 3, D / 2 - WALL - 0.2, (L + 0.4) / 3, WALL + 0.4, 0.6)
	for x in [-L / 2 - 0.2, L / 2 - WALL - 0.2]:
		footing(b, x, -D / 2 + WALL + 0.2, WALL + 0.4, D - 2 * WALL - 0.4, 0.6)
	# A stone base course along the long walls, stone sills under the windows, a painted fascia along the eaves and a
	# vent on the roof.
	b.with_mat("stone", func():
		for k in 5:
			var a := -L / 2 + k * L / 5
			trim(b, "+z", D / 2, a, a + L / 5, 0, 0.5, 0.08)
			trim(b, "-z", -D / 2, a, a + L / 5, 0, 0.5, 0.08)
		for win in windows:
			trim(b, "+z", D / 2, win[0] - 0.12, win[1] + 0.12, 3 * COURSE - 0.14, 0.14, 0.12)
			trim(b, "-z", -D / 2, win[0] - 0.12, win[1] + 0.12, 3 * COURSE - 0.14, 0.14, 0.12))
	b.with_mat("wood", func():
		for k in 3:
			var a := -L / 2 + k * L / 3
			trim(b, "+z", D / 2, a, a + L / 3, top, 0.65, 0.06).paint = 0x3a4a3f
			trim(b, "-z", -D / 2, a, a + L / 3, top, 0.65, 0.06).paint = 0x3a4a3f)
	b.with_mat("steel", func(): b.box("block", 1.6, top + 0.65, -0.6, 1.2, 0.8, 1.2))
	Interiors.fit_out(b, {"kind": "warehouse", "W": L, "D": D, "wall": WALL, "xs": [], "zs": [], "col": 0.0,
		"floors": [{"y0": 0.0, "h": COURSES * COURSE, "ground": true}], "beam": 0.5, "core": Rect2(), "front": "+z"})
	fixtures(b, "pendant", 3.6)
	return b.finish("warehouse", "Warehouse")


## One course of church blocks along a wall from a to e, offset by half a block on odd courses, leaving out the gaps.
static func church_course(a: float, e: float, c: int, block: float, gaps: Array, put: Callable) -> void:
	var u := a
	var k := 0
	while u < e - 0.01:
		var u1 := minf(e, u + (block / 2 if (k == 0 and c % 2 == 1) else block))
		for q in cut_gaps(u, u1, gaps):
			var p0: float = q[0]
			var p1: float = q[1]
			if p1 - p0 > 0.05:
				put.call(p0, p1)
		u = u1
		k += 1


## A stone church: a nave of thick ashlar walls with tall narrow windows under stone lintels, a timber roof of beams and
## stepped boards, and a square bell tower at the front with open arches, a bell hung from a beam, and a timber spire.
## The front (with the door and the tower) faces -z.
static func church(at: Vector2, detail: int, id_base := 60000) -> Structure:
	var b := Structure.Builder.new(at, id_base, detail)
	Members.design(b, "bearing_stone", "normal", "strips")
	var nave_from := b.pieces.size()
	const W := 10.5
	const L := 18.0
	const T := 0.75
	const C := 0.75
	const BLOCK := 1.5
	const COURSES := 10
	# Windows down each long wall from course 2 to course 7, with a lintel in course 8 bearing half a block each side.
	var windows := []
	for z in [-6.0, -2.0, 2.0, 6.0]:
		windows.append([z - 0.6, z + 0.6])
	var side_gaps := func(c: int) -> Array:
		if c >= 2 and c < 8:
			return windows
		if c == 8:
			return widen(windows, 0.45)
		return []
	# A door in the front wall up to course 4, its lintel in course 4; a tall window in the back wall.
	var door := [[-1.1, 1.1]]
	var back := [[-0.7, 0.7]]
	var front_gaps := func(c: int) -> Array:
		if c < 4:
			return door
		if c == 4:
			return [[-1.6, 1.6]]
		return []
	var back_gaps := func(c: int) -> Array:
		if c >= 2 and c < 8:
			return back
		if c == 8:
			return [[-1.2, 1.2]]
		return []
	b.with_mat("stone", func():
		for c in COURSES:
			var y := c * C
			for x in [-W / 2, W / 2 - T]:
				church_course(-L / 2, L / 2, c, BLOCK, side_gaps.call(c), func(u0: float, u1: float):
					b.box("block", x, y, u0, T, C, u1 - u0))
			church_course(-W / 2 + T, W / 2 - T, c + 1, BLOCK, front_gaps.call(c), func(u0: float, u1: float):
				b.box("block", u0, y, -L / 2, u1 - u0, C, T))
			church_course(-W / 2 + T, W / 2 - T, c + 1, BLOCK, back_gaps.call(c), func(u0: float, u1: float):
				b.box("block", u0, y, L / 2 - T, u1 - u0, C, T))
		for x in [-W / 2, W / 2 - T]:
			for win in windows:
				var a: float = win[0]
				var e: float = win[1]
				b.box("block", x, 8 * C, a - 0.45, T, C, e - a + 0.9)
		b.box("block", -1.6, 4 * C, -L / 2, 3.2, C, T)
		b.box("block", -1.2, 8 * C, L / 2 - T, 2.4, C, T), true)
	# The nave's four walls, each one load-bearing member; the stones over the openings are lintels.
	var lintel_from := b.pieces.size() - 2 - 2 * windows.size()
	Members.tag(b, nave_from, "bearing_wall", func(p: Structure.Piece) -> String:
		var dx := p.pos.x - b.origin.x
		var dz := p.pos.z - b.origin.z
		if absf(absf(dx) - (W / 2 - T / 2)) < 0.01:
			return "x%d" % signi(dx)
		return "z%d" % signi(dz), "mortar")
	Members.tag(b, lintel_from, "lintel", func(p: Structure.Piece) -> String: return str(p.id), "mortar")
	b.with_mat("glass", func():
		for x in [-W / 2 + 0.3, W / 2 - 0.42]:
			for win in windows:
				var a: float = win[0]
				var e: float = win[1]
				b.box("board", x, 2 * C, a, 0.12, 6 * C, e - a)
		b.box("board", -0.7, 2 * C, L / 2 - 0.45, 1.4, 6 * C, 0.12))
	# The roof: beams across on the wall tops, then boards along the nave, each layer narrower, up to a ridge.
	var top := COURSES * C
	# The tie beams bear on the wall tops; the boards are the roof's purlins, each layer one member nailed to the next.
	b.with_mat("wood", func():
		for i in 8:
			Members.member(b, "joist", func(): b.box("beam", -W / 2, top, -L / 2 + 0.2 + i * ((L - 0.8) / 7), W, 0.45, 0.4), "bearing")
		for k in 5:
			var w := W * (1 - k * 0.19)
			var n := maxi(1, roundi(w / 2.2))
			Members.member(b, "purlin", func():
				for i in n:
					b.run("board", -w / 2 + i * w / n, top + 0.45 + k * 0.5, -L / 2, L, 0.5, w / n, false), "nailed"))
	b.part = "tower"
	# The tower: a square of thick walls in front of the nave, an open arch on each side near the top for the bell.
	const S := 4.5
	const TC := 24
	var z0 := -L / 2 - S
	var arch := func(c: int) -> Array:
		if c >= 18 and c < 22:
			return [[-0.8, 0.8]]
		if c == 22:
			return [[-1.25, 1.25]]
		return []
	b.with_mat("stone", func():
		for c in TC:
			var y := c * C
			# Front and back walls of the tower run the full width; the side walls fit between them. The back wall
			# touches the nave.
			var front: Array = door if c < 4 else ([[-1.6, 1.6]] if c == 4 else arch.call(c))
			church_course(-S / 2, S / 2, c, BLOCK, front, func(u0: float, u1: float):
				b.box("block", u0, y, z0, u1 - u0, C, T))
			church_course(-S / 2, S / 2, c, BLOCK, arch.call(c), func(u0: float, u1: float):
				b.box("block", u0, y, z0 + S - T, u1 - u0, C, T))
			var side := []
			for g in arch.call(c):
				var a: float = g[0]
				var e: float = g[1]
				side.append([a + (S / 2 - T), e + (S / 2 - T)])
			for x in [-S / 2, S / 2 - T]:
				church_course(z0 + T - (z0 + T), S - 2 * T, c + 1, BLOCK, side, func(u0: float, u1: float):
					b.box("block", x, y, z0 + T + u0, T, C, u1 - u0))
		# Lintels over the arches (and the tower door), and a stone cap over the top.
		b.box("block", -1.25, 22 * C, z0, 2.5, C, T)
		b.box("block", -1.25, 22 * C, z0 + S - T, 2.5, C, T)
		for x in [-S / 2, S / 2 - T]:
			b.box("block", x, 22 * C, z0 + S / 2 - 1.25, T, C, 2.5)
		b.box("block", -1.6, 4 * C, z0, 3.2, C, T)
		for i in 3:
			for j in 3:
				b.box("block", -S / 2 + i * S / 3, TC * C, z0 + j * S / 3, S / 3, 0.5, S / 3), true)
	# A timber belfry floor across the tower at the foot of the arches, and the bell standing on it.
	b.with_mat("wood", func():
		for i in 3:
			b.box("board", -S / 2 + T, 18 * C - 0.3, z0 + T + i * (S - 2 * T) / 3, S - 2 * T, 0.3, (S - 2 * T) / 3))
	b.with_mat("steel", func(): b.box("block", -0.45, 18 * C, z0 + S / 2 - 0.45, 0.9, 0.9, 0.9))
	# A timber spire on the cap, narrowing in steps.
	b.with_mat("wood", func():
		for k in 6:
			var w := S * (0.8 - k * 0.13)
			b.box("board", -w / 2, TC * C + 0.5 + k * 0.9, z0 + S / 2 - w / 2, w, 0.9, w))
	b.part = ""
	for p in b.pieces:
		if p.mat == "steel":
			p.paint = 0x8a6a3a
	# The church's nave (read church() for where its walls, tower and roof stand: the plan gives only its outline).
	Interiors.fit_out(b, {"kind": "church", "W": W, "D": L, "wall": T, "xs": [], "zs": [], "col": 0.0,
		"floors": [{"y0": 0.0, "h": COURSES * BLOCK * 0.6, "ground": true}], "beam": 0.0, "core": Rect2(), "front": "-z"})
	fixtures(b, "pendant", 4.0, 1.4)
	return b.finish("church", "Church")


## A wooden power pole: a tall post in three lengths, a crossarm on top that carries the wires, and, with transformer,
## a steel transformer box bolted to its side. It stands on the ground unfixed, so a blast or falling rubble can bring it
## down (and the wires with it).
static func pole(at: Vector2, detail: int, id_base: int, transformer := false) -> Structure:
	var b := Structure.Builder.new(at, id_base, detail)
	const H := 7.6
	const S := 0.32
	b.with_mat("wood", func():
		for k in 3:
			b.box("post", -S / 2, k * H / 3, -S / 2, S, H / 3, S)
		b.box("beam", -1.25, H, -0.09, 2.5, 0.18, 0.18), true)
	if transformer:
		b.with_mat("steel", func(): b.box("block", S / 2, 5.2, -0.3, 0.6, 0.8, 0.6))
	for p in b.pieces:
		if p.mat == "steel":
			p.paint = 0x5f6a66
	return b.finish("pole")


# ---------------------------------------------------------------- the small structures, from src/stress/structure.ts

## A five-storey timber tower: four posts a storey, boarded walls, a board floor between each storey.
static func tower(at: Vector2, detail: int, id_base := 0) -> Structure:
	var b := Structure.Builder.new(at, id_base, detail)
	const W := 4.0
	const H := 3.0
	const T := 0.4
	const N := 5
	for s in N:
		var y0 := s * (H + T)
		for pxz in [[0.0, 0.0], [W - 0.6, 0.0], [0.0, W - 0.6], [W - 0.6, W - 0.6]]:
			var px: float = pxz[0]
			var pz: float = pxz[1]
			b.box("post", px - W / 2, y0, pz - W / 2, 0.6, H, 0.6)
		# Four boards high on each wall, between the posts.
		for r in 4:
			var yy := y0 + r * (H / 4)
			var hh := H / 4
			b.run("board", 0.6 - W / 2, yy, -W / 2 + 0.15, W - 1.2, hh, 0.3, true)
			b.run("board", 0.6 - W / 2, yy, W / 2 - 0.45, W - 1.2, hh, 0.3, true)
			b.run("board", -W / 2 + 0.15, yy, 0.6 - W / 2, W - 1.2, hh, 0.3, false)
			b.run("board", W / 2 - 0.45, yy, 0.6 - W / 2, W - 1.2, hh, 0.3, false)
		# The floor above, four boards across.
		for f in 4:
			b.run("board", -W / 2, y0 + H, -W / 2 + f * (W / 4), W, T, W / 4, true)
	return b.finish("tower")


## A footbridge: two stacked-block pylons and a deck of boards over the gap.
static func bridge(at: Vector2, detail: int, id_base := 2000) -> Structure:
	var b := Structure.Builder.new(at, id_base, detail)
	const GAP := 9.0
	const PW := 1.6
	for px in [-GAP / 2 - PW, GAP / 2]:
		for k in 4:
			b.box("block", px, k * 1.2, -1.2, PW, 1.2, 2.4)
	# Two steel girders from pylon to pylon carry the deck, so the long span holds however finely the boards are cut.
	b.with_mat("steel", func():
		for z in [-1.2, 0.8]:
			b.run("beam", -GAP / 2 - PW, 4.8, z, GAP + 2 * PW, 0.4, 0.4, true))
	for d in 3:
		b.run("board", -GAP / 2 - PW, 5.2, -1.2 + d * 0.8, GAP + 2 * PW, 0.4, 0.8, true)
	b.with_mat("steel", func():
		for z in [-1.2, 1.0]:
			b.run("beam", -GAP / 2 - PW, 5.6, z, GAP + 2 * PW, 0.25, 0.2, true))
	return b.finish("bridge")


## A water tank on four stilts with cross bracing.
static func tank(at: Vector2, detail: int, id_base := 3000) -> Structure:
	var b := Structure.Builder.new(at, id_base, detail)
	const W := 3.2
	const H := 6.0
	for pxz in [[0.0, 0.0], [W - 0.4, 0.0], [0.0, W - 0.4], [W - 0.4, W - 0.4]]:
		var px: float = pxz[0]
		var pz: float = pxz[1]
		b.box("post", px - W / 2, 0, pz - W / 2, 0.4, H, 0.4)
	b.run("beam", -W / 2 + 0.4, 2.4, -W / 2, W - 0.8, 0.3, 0.4, true)
	b.run("beam", -W / 2 + 0.4, 2.4, W / 2 - 0.4, W - 0.8, 0.3, 0.4, true)
	b.run("beam", -W / 2, 2.4, -W / 2 + 0.4, W - 0.8, 0.3, 0.4, false)
	b.box("board", -W / 2 - 0.2, H, -W / 2 - 0.2, W + 0.4, 0.4, W + 0.4)
	b.box("block", -W / 2, H + 0.4, -W / 2, W, 2.6, W, 0.9)
	return b.finish("tank")


## Stacked crates: a pyramid of boxes that goes over in pieces.
static func crates(at: Vector2, detail: int, id_base := 7000) -> Structure:
	var b := Structure.Builder.new(at, id_base, detail)
	for r in 4:
		for i in 4 - r:
			b.box("board", -2 + r * 0.55 + i * 1.1, r * 1.1, -0.55, 1.1, 1.1, 1.1)
	return b.finish("crates")


## A picket fence: posts and two rails.
static func fence(at: Vector2, detail: int, id_base := 8000) -> Structure:
	var b := Structure.Builder.new(at, id_base, detail)
	for i in 8:
		b.box("post", -5.6 + i * 1.6, 0, -0.1, 0.25, 1.4, 0.25)
	b.run("beam", -5.6, 0.35, 0.15, 11.4, 0.18, 0.1, true)
	b.run("beam", -5.6, 0.95, 0.15, 11.4, 0.18, 0.1, true)
	return b.finish("fence")


## A tower crane: a wide foundation of blocks bolted into the ground, a tall mast, a jib out to one side and a
## counterweight on the other, weighted so that the whole crane balances over the middle of its base, like a real one.
static func crane(at: Vector2, detail: int, id_base := 4000) -> Structure:
	var b := Structure.Builder.new(at, id_base, detail)
	const BASE := 5.4
	const M := 3.0
	const H := 16
	for i in 3:
		for j in 3:
			b.box("block", -BASE / 2 + i * (BASE / 3), 0, -BASE / 2 + j * (BASE / 3), BASE / 3, 0.9, BASE / 3, -1.0, true)
	for s in H / 2:
		var y0 := 0.9 + s * 2
		for pxz in [[0.0, 0.0], [M - 0.3, 0.0], [0.0, M - 0.3], [M - 0.3, M - 0.3]]:
			var px: float = pxz[0]
			var pz: float = pxz[1]
			b.box("post", px - M / 2, y0, pz - M / 2, 0.3, 2, 0.3)
		b.box("beam", -M / 2 + 0.3, y0 + 0.85, -M / 2, M - 0.6, 0.25, 0.3)
		b.box("beam", -M / 2 + 0.3, y0 + 0.85, M / 2 - 0.3, M - 0.6, 0.25, 0.3)
	var top := 0.9 + H
	b.box("board", -M / 2 - 0.4, top, -M / 2 - 0.4, M + 0.8, 0.5, M + 0.8)
	b.run("beam", -M / 2, top + 0.5, -0.2, 11, 0.4, 0.4, true)
	b.run("beam", -M / 2 - 3, top + 0.5, -0.2, 3, 0.4, 0.4, true)
	b.box("board", -0.4, top + 0.9, -0.5, 1, 1, 1)
	# Size the counterweight so the centre of mass of the whole crane is over the middle of the base.
	var moment := 0.0
	for p in b.pieces:
		moment += p.mass * (p.pos.x - b.origin.x)
	var cw_x := -M / 2 - 3 + 0.8
	var cw_mass := maxf(0.5, -moment / cw_x)
	b.box("block", cw_x - 0.8, top + 0.9, -0.5, 1.6, 1.4, 1, cw_mass / (1.6 * 1.4 * 1))
	return b.finish("crane")


## Everything in the demolition block, in the same order as layout() in src/stress/layout.ts.
static func layout(detail: int) -> Array[Structure]:
	var out: Array[Structure] = [
		hotel(SITES["hotel"], detail),
		glass_tower(SITES["glass"], detail),
		garage(SITES["garage"], detail),
		warehouse(SITES["warehouse"], detail),
		tower(SITES["tower"], detail),
		crane(SITES["crane"], detail),
		church(SITES["church"], detail),
		tank(Vector2(33, 12), detail),
		bridge(Vector2(-26, 31), detail),
		crates(Vector2(-4, 13), detail),
		fence(Vector2(-12, 24), detail),
		fence(Vector2(16, 24), detail, 8100),
	]
	for k in POLES.size():
		out.append(pole(POLES[k], detail, 70000 + k * 100, k == TRANSFORMER_POLE))
	return out
