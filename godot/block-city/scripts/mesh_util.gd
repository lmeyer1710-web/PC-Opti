class_name MeshUtil
extends RefCounted
## Small helpers for meshes built in code (trees.gd, props.gd, the charge markers).


## True when triangle a, b, c faces the way of normal n as Godot draws it. Godot treats a triangle whose corners run
## clockwise, seen from in front, as its front, which in a right-handed space means (b - a) x (c - a) points away from
## the viewer; built meshes give each corner the normal they mean, and this keeps every triangle's front on that side.
static func faces(a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> bool:
	return (b - a).cross(c - a).dot(n) <= 0.0


## Adds a triangle to st with its corners' normals, uvs and colours ([] for none), in the order that puts its front on
## the side its normals point to.
static func tri(st: SurfaceTool, v: Array, n: Array, uv: Array = [], col: Array = [], uv2: Array = []) -> void:
	var order := [0, 1, 2]
	if not faces(v[0], v[1], v[2], n[0] + n[1] + n[2]):
		order = [0, 2, 1]
	for i in order:
		st.set_color(Color.WHITE if col.is_empty() else col[i])
		if not uv.is_empty():
			st.set_uv(uv[i])
		if not uv2.is_empty():
			st.set_uv2(uv2[i])
		st.set_normal(n[i])
		st.add_vertex(v[i])
