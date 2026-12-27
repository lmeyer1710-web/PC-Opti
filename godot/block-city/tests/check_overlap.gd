extends SceneTree
## Checks that no two pieces of a building overlap (they would be thrown apart the moment they come loose).
## Exits with an error code if any do.

func _init() -> void:
	var bad := 0
	for s in Buildings.layout(1):
		var grid := {}
		for i in s.pieces.size():
			var p: Structure.Piece = s.pieces[i]
			var lo := ((p.pos - p.size / 2) / 2.0).floor()
			var hi := ((p.pos + p.size / 2) / 2.0).floor()
			for x in range(int(lo.x), int(hi.x) + 1):
				for y in range(int(lo.y), int(hi.y) + 1):
					for z in range(int(lo.z), int(hi.z) + 1):
						var k := Vector3i(x, y, z)
						if not grid.has(k):
							grid[k] = []
						grid[k].append(i)
		var seen := {}
		for cell in grid.values():
			for a in cell.size():
				for c in range(a + 1, cell.size()):
					var i: int = cell[a]
					var j: int = cell[c]
					var key := mini(i, j) * 1000003 + maxi(i, j)
					if seen.has(key):
						continue
					seen[key] = true
					var p: Structure.Piece = s.pieces[i]
					var q: Structure.Piece = s.pieces[j]
					var gap := (p.size + q.size) / 2 - (p.pos - q.pos).abs()
					if gap.x > 0.02 and gap.y > 0.02 and gap.z > 0.02:
						bad += 1
						if bad <= 12:
							print("%s: %s %s at %s overlaps %s %s at %s" % [s.name, p.mat, p.kind, p.pos, q.mat, q.kind, q.pos])
		print(s.name, ": ", s.pieces.size(), " pieces")
	print("overlapping pairs: ", bad)
	quit(1 if bad > 0 else 0)
