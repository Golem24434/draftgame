extends SceneTree
## Проба UV окружения: какие области атласа используют поверхности модулей.

func _initialize() -> void:
	var inst := (load("res://assets/environment/room-large.glb") as PackedScene).instantiate()
	var img := Image.load_from_file("res://assets/environment/Textures/colormap.png")
	_walk(inst, img)
	quit()


func _walk(n: Node, img: Image) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		for s in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(s)
			var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
			var mat := mi.mesh.surface_get_material(s) as StandardMaterial3D
			var uv_min := Vector2(9, 9)
			var uv_max := Vector2(-9, -9)
			for uv in uvs:
				uv_min = uv_min.min(uv)
				uv_max = uv_max.max(uv)
			var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR]
			print("%s s%d verts=%d uv=[%s..%s] mat=%s albedo=%s filter=%d vcols=%d vc_as_albedo=%s" % [
				mi.name, s, uvs.size(), uv_min, uv_max,
				mat.resource_name if mat else "null",
				mat.albedo_color if mat else "?",
				mat.texture_filter if mat else -1,
				cols.size(),
				mat.vertex_color_use_as_albedo if mat else "?",
			])
			if cols.size() > 0:
				var cmin := Color(1, 1, 1)
				var cmax := Color(0, 0, 0)
				for c in cols:
					cmin.r = minf(cmin.r, c.r); cmin.g = minf(cmin.g, c.g); cmin.b = minf(cmin.b, c.b)
					cmax.r = maxf(cmax.r, c.r); cmax.g = maxf(cmax.g, c.g); cmax.b = maxf(cmax.b, c.b)
				print("   vcol range %s .. %s" % [cmin, cmax])
	for c in n.get_children():
		_walk(c, img)
