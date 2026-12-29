extends SceneTree
var f := 0
func _process(_d):
	f += 1
	if f == 3:
		var pm := ParticleProcessMaterial.new()
		pm.gravity = Vector3(0, -9.8, 0)
		pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
		var p := GPUParticles3D.new()
		p.process_material = pm
		root.add_child(p)
	if f == 6:
		var pm: ParticleProcessMaterial = (root.get_child(root.get_child_count() - 1) as GPUParticles3D).process_material
		var code := RenderingServer.shader_get_code(pm.get_shader_rid())
		var n := 0
		for l in code.split("\n"):
			if "COLOR" in l or "color_value" in l:
				print(n, ": ", l)
			n += 1
		print("lines ", n)
		quit(0)
	return false
