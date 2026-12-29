class_name PlaceableIcon
extends Control
## A small drawn symbol for a placeable item, so the game needs no image files for its icons. The symbol says what
## the item does at a glance: a burst for an even push, a blade for cutting, bricks for breaking walls, arrows for
## pushing wide, one arrow for a ram, arrows pointing in for a pull, a crack for a crack field, an hourglass for a
## weakener and three bursts for a repeater. An unknown symbol draws a plain block.

var shape := "burst":
	set(v):
		shape = v
		queue_redraw()
var color := UiTheme.TEXT:
	set(v):
		color = v
		queue_redraw()


func _init(s := "burst", size_px := 36.0) -> void:
	shape = s
	custom_minimum_size = Vector2(size_px, size_px)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var r := minf(size.x, size.y) * 0.5
	var c := size * 0.5
	draw_circle(c, r, Color(1, 1, 1, 0.06))
	var w := maxf(r * 0.12, 1.5)
	match shape:
		"burst":
			# Even rays all round: the same push in every direction.
			for i in 8:
				var a := TAU * i / 8.0
				var d := Vector2(cos(a), sin(a))
				draw_line(c + d * r * 0.25, c + d * r * 0.7, color, w, true)
			draw_circle(c, r * 0.18, color)
		"cut":
			# A thin upright block with a slash through it.
			draw_rect(Rect2(c - Vector2(r * 0.18, r * 0.6), Vector2(r * 0.36, r * 1.2)), color * Color(1, 1, 1, 0.5))
			draw_line(c + Vector2(-r * 0.6, r * 0.35), c + Vector2(r * 0.6, -r * 0.35), color, w * 1.3, true)
		"brick":
			# A patch of brick wall in a running bond, one brick knocked out.
			var bw := r * 0.5
			var bh := r * 0.28
			for row in 3:
				var off := 0.0 if row % 2 == 0 else bw * 0.5
				for col in 3:
					if row == 1 and col == 1:
						continue
					var x := c.x - bw * 1.25 + off + col * bw
					var y := c.y - bh * 1.5 + row * bh
					var rect := Rect2(Vector2(x, y), Vector2(bw - 2, bh - 2)).intersection(Rect2(c - Vector2(r, r) * 0.8, Vector2(r, r) * 1.6))
					if rect.has_area():
						draw_rect(rect, color)
		"push":
			# Arrows pushing outwards to both sides.
			draw_circle(c, r * 0.16, color)
			for s in [-1.0, 1.0]:
				var tip := c + Vector2(s * r * 0.72, 0)
				draw_line(c + Vector2(s * r * 0.25, 0), tip, color, w, true)
				draw_line(tip, tip + Vector2(-s * r * 0.25, -r * 0.22), color, w, true)
				draw_line(tip, tip + Vector2(-s * r * 0.25, r * 0.22), color, w, true)
		"ram":
			# A block with one big arrow driving through it to the right: everything goes one way.
			draw_rect(Rect2(c + Vector2(-r * 0.65, -r * 0.35), Vector2(r * 0.25, r * 0.7)), color * Color(1, 1, 1, 0.5))
			draw_line(c + Vector2(-r * 0.3, 0), c + Vector2(r * 0.55, 0), color, w * 1.6, true)
			draw_colored_polygon(PackedVector2Array([c + Vector2(r * 0.75, 0), c + Vector2(r * 0.4, -r * 0.32),
				c + Vector2(r * 0.4, r * 0.32)]), color)
		"pull":
			# Arrows from four sides pointing in at a dot: pieces drawn inward.
			draw_circle(c, r * 0.14, color)
			for i in 4:
				var a := TAU * i / 4.0 + TAU / 8.0
				var d := Vector2(cos(a), sin(a))
				var tip := c + d * r * 0.3
				draw_line(c + d * r * 0.75, tip, color, w, true)
				var side := Vector2(-d.y, d.x)
				draw_line(tip, tip + d * r * 0.2 + side * r * 0.16, color, w, true)
				draw_line(tip, tip + d * r * 0.2 - side * r * 0.16, color, w, true)
		"crack":
			# A slab with a branching crack across it, nothing broken off.
			draw_rect(Rect2(c - Vector2(r * 0.7, r * 0.45), Vector2(r * 1.4, r * 0.9)), color * Color(1, 1, 1, 0.35))
			var pts := PackedVector2Array([c + Vector2(-r * 0.7, -r * 0.1), c + Vector2(-r * 0.3, r * 0.12),
				c + Vector2(0, -r * 0.15), c + Vector2(r * 0.3, r * 0.15), c + Vector2(r * 0.7, -r * 0.05)])
			draw_polyline(pts, color, w, true)
			draw_line(pts[2], c + Vector2(r * 0.1, -r * 0.45), color, w * 0.8, true)
			draw_line(pts[3], c + Vector2(r * 0.2, r * 0.45), color, w * 0.8, true)
		"weaken":
			# An hourglass: it takes its time.
			var hw := r * 0.45
			var hh := r * 0.6
			draw_line(c + Vector2(-hw, -hh), c + Vector2(hw, -hh), color, w, true)
			draw_line(c + Vector2(-hw, hh), c + Vector2(hw, hh), color, w, true)
			draw_line(c + Vector2(-hw * 0.8, -hh), c + Vector2(hw * 0.8, hh), color, w, true)
			draw_line(c + Vector2(hw * 0.8, -hh), c + Vector2(-hw * 0.8, hh), color, w, true)
			draw_colored_polygon(PackedVector2Array([c + Vector2(-hw * 0.5, hh * 0.85), c + Vector2(hw * 0.5, hh * 0.85),
				c + Vector2(0, hh * 0.35)]), color)
		"repeat":
			# Three bursts in a row, getting brighter: pop, pop, pop.
			for i in 3:
				var p := c + Vector2((i - 1) * r * 0.55, 0)
				var a := 0.45 + 0.275 * i
				draw_circle(p, r * 0.17, color * Color(1, 1, 1, a))
				for k in 4:
					var ang := TAU * k / 4.0 + TAU / 8.0
					var d := Vector2(cos(ang), sin(ang))
					draw_line(p + d * r * 0.2, p + d * r * 0.3, color * Color(1, 1, 1, a), w * 0.7, true)
		_:
			draw_rect(Rect2(c - Vector2(r, r) * 0.45, Vector2(r, r) * 0.9), color)
