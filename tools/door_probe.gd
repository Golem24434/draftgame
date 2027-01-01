extends SceneTree
## Ищем дверные проёмы: покрываем верхнюю часть стены сеткой XZ и смотрим,
## где нет треугольников меша (значит там проём).

const MODULES := ["room-large", "room-wide", "room-small", "corridor"]


func _initialize() -> void:
	for m in MODULES:
		var inst := (load("res://assets/environment/" + m + ".glb") as PackedScene).instantiate()
		var tris := _collect_triangles(inst)
		var g := _aabb(inst)
		print("== %s size=%s ==" % [m, g.size])
		# Стены выше 2 м (двери ниже). Проекция треугольников на сетку 1x1 м.
		var cell := {}
		for t in tris:
			if (t[0].y + t[1].y + t[2].y) / 3.0 < 2.0:
				continue
			for p in t:
				var key := Vector2i(int(floor(p.x - g.position.x)), int(floor(p.z - g.position.z)))
				cell[key] = true
		var gx := int(ceil(g.size.x))
		var gz := int(ceil(g.size.z))
		for z in gz:
			var row := ""
			for x in gx:
				row += "#" if cell.has(Vector2i(x, z)) else "."
			print(row)
		inst.free()
	quit()


func _collect_triangles(root: Node, xform := Transform3D()) -> Array:
	var out: Array = []
	for n in [root] + root.get_children():
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			var t: Transform3D = xform * mi.global_transform
			for s in mi.mesh.get_surface_count():
				var arr := mi.mesh.surface_get_arrays(s)
				var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
				var src: PackedInt32Array = idx if idx.size() > 0 else _seq(verts.size())
				for i in range(0, src.size(), 3):
					out.append([t * verts[src[i]], t * verts[src[i + 1]], t * verts[src[i + 2]]])
		elif n != root:
			out.append_array(_collect_triangles(n, xform))
	return out


func _seq(n: int) -> PackedInt32Array:
	var p := PackedInt32Array()
	for i in n:
		p.append(i)
	return p


func _aabb(root: Node3D) -> AABB:
	var result := AABB()
	var first := true
	for n in _meshes(root):
		var a: AABB = root.global_transform.affine_inverse() * (n.global_transform * n.get_aabb())
		result = a if first else result.merge(a)
		first = false
	return result


func _meshes(n: Node) -> Array:
	var out: Array = []
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		out.append_array(_meshes(c))
	return out
