extends Node3D
## Собирает уровень из модулей Kenney Modular Space Kit по цепочке вдоль +Z.
## Каждый модуль нормализуется: центр XZ в (0,0), низ по y=0.

const MODULE_DIR := "res://assets/environment/"
const Door := preload("res://scripts/module_door.gd")
const WallGeometry := preload("res://scripts/wall_geometry.gd")
const Parkour := preload("res://scripts/parkour_layout.gd")
const SpawnHall := preload("res://scripts/spawn_hall.gd")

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
	if is_start and entry.module == "room-large":
		var hall := SpawnHall.build()
		add_child(hall)
		return {"node": hall, "half": SpawnHall.SIZE * 0.5, "is_spawn_room": true}
	var module := load(MODULE_DIR + entry.module + ".glb").instantiate() as Node3D
	add_child(module)
	for mesh in _find_mesh_instances(module):
		WallGeometry.raise_and_split(mesh)
	var g := _global_aabb(module)
	_add_collision(module)
	_tune_materials(module)
	# Нормализация: центр XZ -> (0,0), нижняя грань -> y=0.
	module.position += Vector3(-g.get_center().x, -g.position.y, -g.get_center().z)
	module.rotation.y = float(entry.rot) * PI / 2.0
	var s := g.size
	var half: Vector3
	if int(entry.rot) % 2 == 1:
		half = Vector3(s.z, s.y, s.x) * 0.5
	else:
		half = s * 0.5
	return {"node": module, "half": half, "is_spawn_room": false}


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
