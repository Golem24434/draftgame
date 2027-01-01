extends SceneTree
func _initialize() -> void:
	var m := StandardMaterial3D.new()
	var names: Array = []
	for p in m.get_property_list():
		var n: String = p["name"]
		if "metal" in n or "rough" in n or "specular" in n:
			names.append(n)
	print("PROPS: ", names)
	var inst := (load("res://assets/environment/room-large.glb") as PackedScene).instantiate()
	_walk(inst)
	quit()
func _walk(n: Node) -> void:
	if n is MeshInstance3D:
		for s in (n as MeshInstance3D).mesh.get_surface_count():
			var mt := (n as MeshInstance3D).mesh.surface_get_material(s) as StandardMaterial3D
			print("MAT: rough_tex=%s metal_tex=%s rough=%s metal=%s spec_mode=%s rough_ch=%s" % [
				mt.roughness_texture, mt.metallic_texture, mt.roughness, mt.metallic,
				mt.specular_mode, mt.roughness_texture_channel])
	for c in n.get_children(): _walk(c)
