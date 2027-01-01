extends SceneTree
## Профиль высот в столбце x~0 у южной границы модулей (ищем пороги в дверях).

const MODULES := ["corridor", "corridor-end", "corridor-transition", "corridor-wide", "gate-door", "room-large"]


func _initialize() -> void:
	for m in MODULES:
		var inst := (load("res://assets/environment/" + m + ".glb") as PackedScene).instantiate()
		var tris := _collect(inst)
		var halfz := 0.55
		if m == "room-large":
			halfz = 0.5
		print("=== %s ===" % m)
		var span := _span(tris)
		var z := span[1] * (0.5 - halfz) * 2.0 * 0.5  # от центра к краю
		# проще: от 0 до половины глубины, шаг 0.5
		var depth := span[1] * 0.5
		var zz := depth * 0.4
		while zz <= depth + 0.5:
			var maxy := -1.0
			for t in tris:
				for p in t:
					if absf(p.x) < 1.5 and absf(p.z - zz) < 0.4:
						maxy = maxf(maxy, p.y)
			print("z=%.1f maxY=%.2f" % [zz, maxy])
			zz += 0.5
		inst.free()
	quit()


func _span(tris: Array) -> Vector2:
	var mnx := 999.0
	var mxx := -999.0
	var mnz := 999.0
	var mxz := -999.0
	for t in tris:
		for p in t:
			mnx = minf(mnx, p.x); mxx = maxf(mxx, p.x)
			mnz = minf(mnz, p.z); mxz = maxf(mxz, p.z)
	return Vector2(mxx - mnx, mxz - mnz)


func _collect(root: Node) -> Array:
	var out: Array = []
	for n in root.get_children():
		if n is MeshInstance3D:
			var arr := (n as MeshInstance3D).mesh.surface_get_arrays(0)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			var src: PackedInt32Array = idx if idx.size() > 0 else _seq(verts.size())
			for i in range(0, src.size() - 2, 3):
				out.append([verts[src[i]], verts[src[i + 1]], verts[src[i + 2]]])
		else:
			out.append_array(_collect(n))
	return out


func _seq(n: int) -> PackedInt32Array:
	var p := PackedInt32Array()
	for i in n:
		p.append(i)
	return p
