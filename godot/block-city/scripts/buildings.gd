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
	b.with_mat("concrete", func():
		for i in nx:
			for j in nz:
				b.box("board", x0 + i * w / nx, y, z0 + j * d / nz, w / nx, t, d / nz))


## A column in segs stacked pieces, so a charge at its foot can take out the bottom without the whole column.
static func column(b: Structure.Builder, x: float, y: float, z: float, sx: float, h: float, sz: float, segs: int) -> void:
	for k in segs:
		b.box("post", x, y + k * h / segs, z, sx, h / segs, sz)


## Chunks per bay along one side: more, smaller chunks at higher detail levels.
static func chunks(detail: int) -> int:
	return mini(4, 1 + ceili(detail / 2.0))


## A seven-storey hotel from the 1920s: a ground floor of concrete columns with glass shop fronts, six storeys of brick
## walls with tall windows, concrete floors on a column grid, a stone parapet and a sign on a steel frame on the roof.
## The front (with the shop windows) faces +z.
static func hotel(at: Vector2, detail: int, id_base := 20000) -> Structure:
	var b := Structure.Builder.new(at, id_base)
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
	# Shop windows in every bay of the front and the two sides, a brick wall at the back.
	b.with_mat("glass", func():
		for i in 4:
			var x0: float = xs[i] + (0.8 if i == 0 else 0.4)
			var x1: float = xs[i + 1] - (0.8 if i == 3 else 0.4)
			b.box("board", x0, 0, D / 2 - 0.5, x1 - x0, G, 0.12)
		for x in [-W / 2 + 0.34, W / 2 - 0.46]:
			for j in 2:
				var z0: float = zs[j] + (0.8 if j == 0 else 0.4)
				var z1: float = zs[j + 1] - (0.8 if j == 1 else 0.4)
				b.box("board", x, 0, z0, 0.12, G, z1 - z0))
	b.with_mat("brick", func():
		for i in 4:
			var x0: float = xs[i] + (0.8 if i == 0 else 0.4)
			var x1: float = xs[i + 1] - (0.8 if i == 3 else 0.4)
			var cols := maxi(2, roundi((x1 - x0) / 0.95))
			var rows := 5
			for r in rows:
				for c in cols:
					b.box("block", x0 + c * (x1 - x0) / cols, r * G / rows, -D / 2 + 0.15, (x1 - x0) / cols, G / rows, WALL))
	slab(b, -W / 2, -D / 2, W, D, G, T, 4 * n, 2 * n)

	for s in N:
		var y0 := G + T + s * (H + T)
		# Interior columns where the grid lines cross inside the building.
		b.with_mat("concrete", func():
			for x in xs.slice(1, 4):
				b.box("post", x - 0.3, y0, -0.3, 0.6, H, 0.6), true)
		# Front and back walls: brick piers on the grid lines, a sill wall, a tall window and a lintel in each bay.
		for side in [[D / 2 - WALL, true], [-D / 2, false]]:
			var z: float = side[0]
			var front: bool = side[1]
			b.with_mat("brick", func():
				for x in xs:
					for r in 4:
						b.box("block", col_at.call(x, 0.9), y0 + r * (H / 4), z, 0.9, H / 4, WALL), true)
			for i in 4:
				var x0: float = col_at.call(xs[i], 0.9) + 0.9
				var x1: float = col_at.call(xs[i + 1], 0.9)
				var w := x1 - x0
				b.with_mat("brick", func():
					for c in 3:
						b.box("block", x0 + c * w / 3, y0, z, w / 3, 1.0, WALL)
						b.box("block", x0 + c * w / 3, y0 + H - 0.4, z, w / 3, 0.4, WALL))
				# A steel lintel over the window carries the bricks above it.
				b.with_mat("steel", func(): b.box("beam", x0, y0 + H - 0.55, z, w, 0.15, WALL))
				b.with_mat("glass", func():
					for c in 2:
						b.box("board", x0 + c * w / 2, y0 + 1.0, z + (0.1 if front else 0.28), w / 2, H - 1.55, 0.12))
		# The two side walls, between the corner piers.
		for x in [-W / 2, W / 2 - WALL]:
			b.with_mat("brick", func():
				for r in 4:
					b.box("block", x, y0 + r * (H / 4), -0.45, WALL, H / 4, 0.9), true)
			for zz in [[-D / 2 + WALL, -0.45], [0.45, D / 2 - WALL]]:
				var z0: float = zz[0]
				var z1: float = zz[1]
				var d := z1 - z0
				b.with_mat("brick", func():
					for c in 4:
						b.box("block", x, y0, z0 + c * d / 4, WALL, 1.0, d / 4)
						b.box("block", x, y0 + H - 0.4, z0 + c * d / 4, WALL, 0.4, d / 4))
				b.with_mat("steel", func(): b.box("beam", x, y0 + H - 0.55, z0, WALL, 0.15, d))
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
	return b.finish("hotel", "Hotel")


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
		# The core: four concrete walls round the middle bay.
		b.with_mat("concrete", func():
			b.box("block", -1.8, y0, -1.8, 3.6, H, 0.4)
			b.box("block", -1.8, y0, 1.4, 3.6, H, 0.4)
			b.box("block", -1.8, y0, -1.4, 0.4, H, 2.8)
			b.box("block", 1.4, y0, -1.4, 0.4, H, 2.8), true)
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
		# The floor above: a steel ring beam on the columns, concrete inside it.
		var yf := y0 + H
		b.with_mat("steel", func():
			for i in 3:
				var a0 := -S / 2 + i * S / 3
				var w := S / 3
				var z_in := C if i == 0 else 0.0
				var w_in := C if (i == 0 or i == 2) else 0.0
				b.box("beam", a0, yf, -S / 2, w, T, C)
				b.box("beam", a0, yf, S / 2 - C, w, T, C)
				b.box("beam", -S / 2, yf, a0 + z_in, C, T, w - w_in)
				b.box("beam", S / 2 - C, yf, a0 + z_in, C, T, w - w_in), true)
		slab(b, -S / 2 + C, -S / 2 + C, S - 2 * C, S - 2 * C, yf, T, 3 * n, 3 * n)
	# A lattice mast on the roof.
	var roof := N * (H + T)
	b.with_mat("steel", func():
		for k in 4:
			for xz in [[-0.6, -0.6], [0.4, -0.6], [-0.6, 0.4], [0.4, 0.4]]:
				b.box("post", xz[0], roof + k * 1.5, xz[1], 0.2, 1.3, 0.2)
			b.box("board", -0.6, roof + k * 1.5 + 1.3, -0.6, 1.2, 0.2, 1.2))
	return b.finish("glass tower", "Office tower")


## A four-level concrete car park: columns on a grid, slab decks, and a low wall round each deck.
static func garage(at: Vector2, detail: int, id_base := 40000) -> Structure:
	var b := Structure.Builder.new(at, id_base, detail)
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
	# Glass in the openings, and a steel lintel over each, carrying the bricks above.
	for z in [-D / 2, D / 2 - WALL]:
		for win in windows:
			var a: float = win[0]
			var e: float = win[1]
			b.with_mat("glass", func():
				b.box("board", a, 3 * COURSE, z + 0.17, (e - a) / 2, 5 * COURSE, 0.1)
				b.box("board", a + (e - a) / 2, 3 * COURSE, z + 0.17, (e - a) / 2, 5 * COURSE, 0.1))
			b.with_mat("steel", func(): b.box("beam", a - 0.5, 8 * COURSE, z, e - a + 1, COURSE, WALL), true)
	# The roof: timber beams across the building resting on the long walls, boards along it on top.
	var top := COURSES * COURSE
	b.with_mat("wood", func():
		for i in 6:
			b.box("beam", -L / 2 + 0.6 + i * ((L - 1.6) / 5), top, -D / 2, 0.4, 0.5, D)
		for k in 6:
			b.run("board", -L / 2, top + 0.5, -D / 2 + k * (D / 6), L, 0.15, D / 6, true))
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
	b.with_mat("glass", func():
		for x in [-W / 2 + 0.3, W / 2 - 0.42]:
			for win in windows:
				var a: float = win[0]
				var e: float = win[1]
				b.box("board", x, 2 * C, a, 0.12, 6 * C, e - a)
		b.box("board", -0.7, 2 * C, L / 2 - 0.45, 1.4, 6 * C, 0.12))
	# The roof: beams across on the wall tops, then boards along the nave, each layer narrower, up to a ridge.
	var top := COURSES * C
	b.with_mat("wood", func():
		for i in 8:
			b.box("beam", -W / 2, top, -L / 2 + 0.2 + i * ((L - 0.8) / 7), W, 0.45, 0.4)
		for k in 5:
			var w := W * (1 - k * 0.19)
			var n := maxi(1, roundi(w / 2.2))
			for i in n:
				b.run("board", -w / 2 + i * w / n, top + 0.45 + k * 0.5, -L / 2, L, 0.5, w / n, false))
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
