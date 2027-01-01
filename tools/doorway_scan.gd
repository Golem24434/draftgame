extends SceneTree
## Запуск: godot --headless --path <proj> -s res://tools/doorway_scan.gd
## Для каждого модуля: на торцевых плоскостях z=±half смотрим, какие x-ячейки
## закрыты геометрией на высоте прохода (0.25..1.5 м). '.' = проход свободно.

const MODULES := [
	"corridor", "corridor-wide", "corridor-end", "corridor-wide-end",
	"corridor-junction", "corridor-transition", "corridor-corner",
	"corridor-wide-junction", "corridor-wide-corner",
	"gate", "gate-door", "gate-door-window", "gate-lasers",
	"room-large", "room-wide", "room-small",
]

const Y_LO := 0.25
const Y_HI := 1.5
const STEP := 0.25


func _initialize() -> void:
	for m in MODULES:
		var path := "res://assets/environment/%s.glb" % m
		if not ResourceLoader.exists(path):
			print("%s: НЕТ ФАЙЛА" % m)
			continue
		var inst := (load(path) as PackedScene).instantiate()
		var tris := _collect(inst)
		inst.free()
		var g := _bounds(tris)
		var hz := g.size.z * 0.5
		var hx := g.size.x * 0.5
		# Толщина стен ~0.5 м от торца: ищем грани у обоих торцов.
		var south := _row(tris, -hz, hx)
		var north := _row(tris, hz, hx)
		var west := _row_z(tris, -hx, hz)
		var east := _row_z(tris, hx, hz)
		print("== %s size=(%.1f x %.1f) ==" % [m, g.size.x, g.size.z])
		print("  z=%.1f (юг): %s" % [-hz, south])
		print("  z=%.1f (сев): %s" % [hz, north])
		print("  x=%.1f (зап): %s" % [-hx, west])
		print("  x=%.1f (вост): %s" % [hx, east])
	quit()


func _row(tris: Array, zplane: float, hx: float) -> String:
	var n := int(max(1.0, ceil(hx * 2.0 / STEP)))
	var cells := []
	for i in n:
		cells.append(".")
	for t in tris:
		# Треугольник лежит в торцевой плоскости (все вершины близко)?
		var in_plane := true
		for p in t:
			if absf(p.z - zplane) > 0.12:
				in_plane = false
				break
		if not in_plane:
			continue
		# Покрытие по высоте: хоть часть в диапазоне прохода?
		var lo_y := minf(minf(t[0].y, t[1].y), t[2].y)
		var hi_y := maxf(maxf(t[0].y, t[1].y), t[2].y)
		if hi_y < Y_LO or lo_y > Y_HI:
			continue
		var lo_x := minf(minf(t[0].x, t[1].x), t[2].x)
		var hi_x := maxf(maxf(t[0].x, t[1].x), t[2].x)
		var i0 := clampi(int(floor((lo_x + hx) / STEP)), 0, n - 1)
		var i1 := clampi(int(floor((hi_x + hx) / STEP)), 0, n - 1)
		for i in range(i0, i1 + 1):
			cells[i] = "#"
	return "".join(cells)


## То же, но для плоскостей x=const; строка по координате z.
func _row_z(tris: Array, xplane: float, hz: float) -> String:
	var n := int(max(1.0, ceil(hz * 2.0 / STEP)))
	var cells := []
	for i in n:
		cells.append(".")
	for t in tris:
		var in_plane := true
		for p in t:
			if absf(p.x - xplane) > 0.12:
				in_plane = false
				break
		if not in_plane:
			continue
		var lo_y := minf(minf(t[0].y, t[1].y), t[2].y)
		var hi_y := maxf(maxf(t[0].y, t[1].y), t[2].y)
		if hi_y < Y_LO or lo_y > Y_HI:
			continue
		var lo_z := minf(minf(t[0].z, t[1].z), t[2].z)
		var hi_z := maxf(maxf(t[0].z, t[1].z), t[2].z)
		var i0 := clampi(int(floor((lo_z + hz) / STEP)), 0, n - 1)
		var i1 := clampi(int(floor((hi_z + hz) / STEP)), 0, n - 1)
		for i in range(i0, i1 + 1):
			cells[i] = "#"
	return "".join(cells)


func _bounds(tris: Array) -> AABB:
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	for t in tris:
		for p in t:
			lo = Vector3(minf(lo.x, p.x), minf(lo.y, p.y), minf(lo.z, p.z))
			hi = Vector3(maxf(hi.x, p.x), maxf(hi.y, p.y), maxf(hi.z, p.z))
	return AABB(lo, hi - lo)


func _g_max(a: float, b: float) -> int:
	return int(a) if a > b else int(b)


func _collect(root: Node) -> Array:
	var out: Array = []
	for n in root.get_children():
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			var arr := mi.mesh.surface_get_arrays(0)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			var src: PackedInt32Array = idx if idx.size() > 0 else _seq(verts.size())
			var xf := mi.transform
			for i in range(0, src.size() - 2, 3):
				out.append([
					xf * verts[src[i]], xf * verts[src[i + 1]], xf * verts[src[i + 2]],
				])
		else:
			out.append_array(_collect(n))
	return out


func _seq(n: int) -> PackedInt32Array:
	var p := PackedInt32Array()
	for i in n:
		p.append(i)
	return p
