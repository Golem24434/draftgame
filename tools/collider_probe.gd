extends SceneTree
## Запуск: godot --headless --path <proj> -s res://tools/collider_probe.gd
## Ищем физку, перекрывающую дверной проём room-large -> corridor (мировая z=20).

var _props_shown := false
var _verbose := true

const WINDOWS := [
	{"name": "door-room-small z~40.6", "z0": 40.3, "z1": 40.9, "yr": 1.6, "xr": 0.5},
]


func _initialize() -> void:
	var scene := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await process_frame
	for w in WINDOWS:
		print("=== %s ===" % w.name)
		_scan(root, w)
	quit()


func _scan(n: Node, w: Dictionary) -> void:
	for c in n.get_children():
		if c is CollisionShape3D:
			_inspect(c as CollisionShape3D, w)
		_scan(c, w)


func _inspect(cs: CollisionShape3D, w: Dictionary) -> void:
	var shape := cs.shape
	if not (shape is ConcavePolygonShape3D):
		return
	var xform := cs.global_transform
	if not _props_shown:
		_props_shown = true
		var names: Array = []
		for pi in shape.get_property_list():
			names.append(pi.name)
		print("PROPS(%s): %s" % [shape.get_class(), ", ".join(names)])
	var pts: PackedVector3Array = shape.call("get_faces") if shape.has_method("get_faces") else shape.get("faces")
	var hits := 0
	for i in range(0, pts.size() - 2, 3):
		var tri := [xform * pts[i], xform * pts[i + 1], xform * pts[i + 2]]
		var lo := Vector3(INF, INF, INF)
		var hi := Vector3(-INF, -INF, -INF)
		for p in tri:
			var v: Vector3 = p
			lo = Vector3(minf(lo.x, v.x), minf(lo.y, v.y), minf(lo.z, v.z))
			hi = Vector3(maxf(hi.x, v.x), maxf(hi.y, v.y), maxf(hi.z, v.z))
		if hi.z < w.z0 or lo.z > w.z1:
			continue
		if hi.x < -w.xr or lo.x > w.xr:
			continue
		if lo.y >= w.yr:
			continue
		hits += 1
		if hits <= 250 and _verbose:
			print("%s: %s %s %s" % [cs.get_path(), _v(tri[0]), _v(tri[1]), _v(tri[2])])
		elif hits <= 250:
			print("%s tri lo=%s hi=%s" % [cs.get_path(), _v(lo), _v(hi)])
	print("-- %s: %d треугольников в окне" % [w.name, hits])


func _v(v: Vector3) -> String:
	return "(%.2f, %.2f, %.2f)" % [v.x, v.y, v.z]
