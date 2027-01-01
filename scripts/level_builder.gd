extends Node3D
## Собирает уровень из модулей Kenney Modular Space Kit по цепочке вдоль +Z.
## Каждый модуль нормализуется: центр XZ в (0,0), низ по y=0.

const MODULE_DIR := "res://assets/environment/"
const Door := preload("res://scripts/module_door.gd")
const WallGeometry := preload("res://scripts/wall_geometry.gd")
const Parkour := preload("res://scripts/parkour_layout.gd")
## Центры трёх отдельных квадратных платформ в координатах меша room-large (XZ).
const SPAWN_PLATFORM_CENTERS := [Vector2(-4.4898, -0.2788), Vector2(-0.4898, -8.2788), Vector2(3.5102, 3.7212)]
const SPAWN_PLATFORM_HEIGHT_SCALE := 3.0
const SPAWN_HALF_SIZE := Vector2(15.0, 20.0)
const ORIGINAL_HALF_SIZE := 10.0
const DOOR_LANE_HALF_WIDTH := 2.6

## Цепочка модулей от входа к выходу. rot: поворот вокруг Y в четвертях (0..3).
## ВАЖНО: у модулей Kenney проёмы смотрят не на все 4 стороны одинаково.
## У комнат двери на торцах ±Z, у corridor — на сторонах ±X, поэтому
## коридоры ставятся с rot=1 (поворот на 90° разворачивает проёмы к ±Z).
@export var chain: Array = [
	{"module": "room-large", "rot": 0},
	{"module": "corridor", "rot": 1},
	{"module": "room-wide", "rot": 0},
	{"module": "corridor", "rot": 1},
	{"module": "room-small", "rot": 0},
]

var _placed: Array[Dictionary] = []


func _ready() -> void:
	for entry in chain:
		_placed.append(_spawn(entry, _placed.is_empty()))
	_arrange_chain()


## Точка появления игрока: центр первого модуля.
func get_spawn_point() -> Vector3:
	if _placed.is_empty():
		return Vector3.ZERO
	return _placed[0].node.position


func _spawn(entry: Dictionary, is_start: bool) -> Dictionary:
	var module := load(MODULE_DIR + entry.module + ".glb").instantiate() as Node3D
	add_child(module)
	var is_spawn_room: bool = is_start and entry.module == "room-large"
	if is_spawn_room:
		_raise_spawn_platforms(module)
	for mesh in _find_mesh_instances(module):
		WallGeometry.raise_and_split(mesh)
	if is_spawn_room:
		for mesh in _find_mesh_instances(module):
			_expand_spawn_mesh(mesh)
	var g := _global_aabb(module)
	_add_collision(module)
	_tune_materials(module)
	if is_spawn_room:
		_add_spawn_side_opening_trim(module)
	# Нормализация: центр XZ -> (0,0), нижняя грань -> y=0.
	module.position += Vector3(-g.get_center().x, -g.position.y, -g.get_center().z)
	module.rotation.y = float(entry.rot) * PI / 2.0
	var s := g.size
	var half: Vector3
	if int(entry.rot) % 2 == 1:
		half = Vector3(s.z, s.y, s.x) * 0.5
	else:
		half = s * 0.5
	return {"node": module, "half": half, "is_spawn_room": is_spawn_room}


func _expand_spawn_mesh(instance: MeshInstance3D) -> void:
	var source := instance.mesh as ArrayMesh
	var expanded := ArrayMesh.new()
	var scale := (SPAWN_HALF_SIZE - Vector2.ONE * DOOR_LANE_HALF_WIDTH) / (ORIGINAL_HALF_SIZE - DOOR_LANE_HALF_WIDTH)
	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for i in vertices.size():
			var v := vertices[i]
			var sx := scale.x if absf(v.x) > DOOR_LANE_HALF_WIDTH else 1.0
			var sz := scale.y if absf(v.z) > DOOR_LANE_HALF_WIDTH else 1.0
			vertices[i] = _expand_spawn_point(v)
			normals[i] = (normals[i] / Vector3(sx, 1.0, sz)).normalized()
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		expanded.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays)
		expanded.surface_set_material(surface, source.surface_get_material(surface))
	instance.mesh = expanded


func _expand_spawn_point(point: Vector3) -> Vector3:
	# Растягиваем боковые зоны; ширина стыков и боковых проёмов остаётся прежней.
	point.x = _expand_spawn_axis(point.x, SPAWN_HALF_SIZE.x)
	point.z = _expand_spawn_axis(point.z, SPAWN_HALF_SIZE.y)
	return point


func _expand_spawn_axis(value: float, new_half: float) -> float:
	var stretch := (new_half - ORIGINAL_HALF_SIZE) / (ORIGINAL_HALF_SIZE - DOOR_LANE_HALF_WIDTH)
	return value + signf(value) * maxf(0.0, absf(value) - DOOR_LANE_HALF_WIDTH) * stretch


func _add_spawn_side_opening_trim(room: Node3D) -> void:
	# Встроенные боковые проёмы room-large: отделка только по краям и на пороге.
	var trim := Node3D.new()
	trim.name = "SideOpeningTrim"
	room.add_child(trim)
	var amber := StandardMaterial3D.new()
	amber.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	amber.albedo_color = Color(0.86, 0.62, 0.35)
	var dark := StandardMaterial3D.new()
	dark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dark.albedo_color = Color(0.16, 0.15, 0.19)
	for side: int in [-1, 1]:
		var x := side * 9.16
		_add_opening_trim_piece(trim, Vector3(x, 0.032, 0), Vector3(0.37, 0.02, 2.56), dark)
		_add_opening_trim_piece(trim, Vector3(x, 0.046, 0), Vector3(0.075, 0.01, 2.25), amber)
		for edge: int in [-1, 1]:
			var z := edge * 1.41
			_add_opening_trim_piece(trim, Vector3(side * 9.53, 1.24, z), Vector3(0.10, 2.4, 0.20), dark)
			_add_opening_trim_piece(trim, Vector3(side * 9.47, 1.22, z), Vector3(0.035, 2.2, 0.07), amber)
			_add_opening_trim_piece(trim, Vector3(side * 8.86, 0.033, edge * 1.20), Vector3(0.56, 0.018, 0.075), amber)


func _add_opening_trim_piece(parent: Node3D, center: Vector3, size: Vector3, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = _expand_spawn_point(center + size * 0.5) - _expand_spawn_point(center - size * 0.5)
	mesh.material = material
	var piece := MeshInstance3D.new()
	piece.mesh = mesh
	piece.position = _expand_spawn_point(center)
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(piece)


func _raise_spawn_platforms(module: Node3D) -> void:
	# Платформы и комната импортируются одним мешем. Меняем только вершины
	# платформ; _add_collision затем строит коллизию по этому же мешу.
	for mi in _find_mesh_instances(module):
		var source := mi.mesh as ArrayMesh
		if source == null:
			continue
		var raised := ArrayMesh.new()
		for surface in source.get_surface_count():
			var arrays := source.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
			for i in vertices.size():
				var v := vertices[i]
				if v.y < -0.001 or v.y > 0.113:
					continue
				var xz := Vector2(v.x, v.z)
				for center: Vector2 in SPAWN_PLATFORM_CENTERS:
					var offset := (xz - center).abs()
					if offset.x > 1.23 or offset.y > 1.23:
						continue
					vertices[i].y *= SPAWN_PLATFORM_HEIGHT_SCALE
					normals[i] = (normals[i] * Vector3(1.0, 1.0 / SPAWN_PLATFORM_HEIGHT_SCALE, 1.0)).normalized()
					if not tangents.is_empty():
						var t := i * 4
						var tangent := Vector3(tangents[t], tangents[t + 1] * SPAWN_PLATFORM_HEIGHT_SCALE, tangents[t + 2]).normalized()
						tangents[t] = tangent.x
						tangents[t + 1] = tangent.y
						tangents[t + 2] = tangent.z
					break
			arrays[Mesh.ARRAY_VERTEX] = vertices
			arrays[Mesh.ARRAY_NORMAL] = normals
			if not tangents.is_empty():
				arrays[Mesh.ARRAY_TANGENT] = tangents
			raised.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays)
			raised.surface_set_material(surface, source.surface_get_material(surface))
		mi.mesh = raised


func _arrange_chain() -> void:
	var cursor := 0.0  # дальний край предыдущего модуля вдоль +Z
	for index in _placed.size():
		var md := _placed[index]
		var half: Vector3 = md.half
		var node: Node3D = md.node
		node.position = Vector3(0.0, 0.0, cursor + half.z)
		if md.is_spawn_room:
			Parkour.build(node)
		cursor += half.z * 2.0
		if index < _placed.size() - 1:
			_add_door(cursor, index)


func _add_door(seam_z: float, index: int) -> void:
	var gate := Door.new()
	gate.name = "Gate%d" % index
	gate.position.z = seam_z
	add_child(gate)


## Мелкий трафаретный узор Kenney даёт moiré под углом — включаем анизотропию.
func _tune_materials(module: Node3D) -> void:
	var tuned := 0
	for mi in _find_mesh_instances(module):
		for s in mi.mesh.get_surface_count():
			var base := mi.mesh.surface_get_material(s) as StandardMaterial3D
			if base == null:
				continue
			var mat: StandardMaterial3D = base.duplicate()
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			# Kenney — чистый диффузный стиль: отключаем блики (specular),
			# иначе косой directional light даёт рябь на стенах.
			mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			mat.metallic = 0.0
			mat.roughness = 1.0
			if mi.is_in_group(WallGeometry.SECTION_GROUP):
				mi.set_surface_override_material(s, WallGeometry.make_fade_material(mat))
			else:
				mi.set_surface_override_material(s, mat)
			tuned += 1
		# Окружение не отбрасывает теней: косой свет даёт shadow acne
		# («штриховку») на самозатенённых стенах. Тени от игрока остаются.
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	print("[tune] %s: поверхностей настроено: %d" % [module.name, tuned])


func _add_collision(module: Node3D) -> void:
	for mi in _find_mesh_instances(module):
		if mi.mesh == null:
			continue
		var body := StaticBody3D.new()
		mi.add_child(body)
		if mi.is_in_group(WallGeometry.SECTION_GROUP):
			WallGeometry.mark_occluder(body, mi)
		var shape_node := CollisionShape3D.new()
		shape_node.shape = mi.mesh.create_trimesh_shape()
		body.add_child(shape_node)


func _global_aabb(root: Node3D) -> AABB:
	var result := AABB()
	var first := true
	var xform := root.global_transform.affine_inverse()
	for mi in _find_mesh_instances(root):
		var a := xform * mi.global_transform * mi.get_aabb()
		result = a if first else result.merge(a)
		first = false
	return result


static func _find_mesh_instances(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if node is MeshInstance3D:
		out.append(node)
	for c in node.get_children():
		out.append_array(_find_mesh_instances(c))
	return out
