extends RefCounted
## Стартовый зал из панелей фиксированного размера, совместимый с существующими дверями.

const WallGeometry := preload("res://scripts/wall_geometry.gd")
const ORIGINAL_ROOM := preload("res://assets/environment/room-large.glb")
const FLOOR_SHADER := preload("res://scripts/spawn_floor.gdshader")
const SIZE := Vector3(30, 8.5, 40)
const TILE_SIZE := 2.0
const ORIGINAL_HALF_SIZE := 10.0
const OPENING_BAND := 2.6
const WALL_STRETCH := Vector2(SIZE.x * 0.5 - ORIGINAL_HALF_SIZE, SIZE.z * 0.5 - ORIGINAL_HALF_SIZE) / (ORIGINAL_HALF_SIZE - OPENING_BAND)


static func build() -> Node3D:
	var hall := Node3D.new()
	hall.name = "SpawnHall"
	_build_floor(hall)
	_restore_walls(hall)
	for side: int in [-1, 1]:
		for edge: int in [-1, 1]:
			var marker := _box(hall, Vector3(0.65, 0.015, 0.07), Vector3(side * 14.6, 0.009, edge * 1.38),
				_material(Color(0.88, 0.61, 0.30), true))
			marker.name = "ExitMarker"
	return hall


static func _build_floor(hall: Node3D) -> void:
	var surface := StaticBody3D.new()
	surface.name = "Floor"
	hall.add_child(surface)
	_collision(surface, Vector3(SIZE.x, 0.24, SIZE.z), Vector3(0, -0.12, 0))
	var tile := PlaneMesh.new()
	tile.size = Vector2.ONE * TILE_SIZE
	var material := ShaderMaterial.new()
	material.shader = FLOOR_SHADER
	var tiles := MultiMesh.new()
	tiles.transform_format = MultiMesh.TRANSFORM_3D
	tiles.mesh = tile
	var columns := int(SIZE.x / TILE_SIZE)
	var rows := int(SIZE.z / TILE_SIZE)
	tiles.instance_count = columns * rows
	for z in rows:
		for x in columns:
			var center := Vector3((x + 0.5) * TILE_SIZE - SIZE.x * 0.5, 0.0, (z + 0.5) * TILE_SIZE - SIZE.z * 0.5)
			tiles.set_instance_transform(z * columns + x, Transform3D(Basis.IDENTITY, center))
	var floor_mesh := MultiMeshInstance3D.new()
	floor_mesh.name = "DeckPanels"
	floor_mesh.multimesh = tiles
	floor_mesh.material_override = material
	floor_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	surface.add_child(floor_mesh)


static func _restore_walls(hall: Node3D) -> void:
	var source_room := ORIGINAL_ROOM.instantiate() as Node3D
	var sources := source_room.find_children("*", "MeshInstance3D", true, false)
	if source_room is MeshInstance3D:
		sources.push_front(source_room)
	for source: MeshInstance3D in sources:
		WallGeometry.raise_and_split(source)
		for child in source.get_children():
			var wall := child as MeshInstance3D
			if wall == null or not wall.is_in_group(WallGeometry.SECTION_GROUP):
				continue
			var wall_transform := wall.transform
			var ancestor: Node3D = source
			while ancestor != null:
				wall_transform = ancestor.transform * wall_transform
				ancestor = ancestor.get_parent() as Node3D
			source.remove_child(wall)
			hall.add_child(wall, true)
			wall.transform = Transform3D.IDENTITY
			wall.mesh = _fit_wall(wall.mesh as ArrayMesh, wall_transform)
			wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			for surface in wall.mesh.get_surface_count():
				var material := wall.mesh.surface_get_material(surface) as StandardMaterial3D
				if material != null:
					wall.set_surface_override_material(surface, WallGeometry.make_fade_material(material))
			var body := StaticBody3D.new()
			wall.add_child(body)
			var collision := CollisionShape3D.new()
			collision.shape = wall.mesh.create_trimesh_shape()
			body.add_child(collision)
			WallGeometry.mark_occluder(body, wall)
	source_room.free()


static func _fit_wall(source: ArrayMesh, transform: Transform3D) -> ArrayMesh:
	# Подгоняем только периметр; пол из исходной комнаты не переносится.
	var fitted := ArrayMesh.new()
	var normal_basis := transform.basis.inverse().transposed()
	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for i in vertices.size():
			var point := transform * vertices[i]
			var extension := (Vector2(absf(point.x), absf(point.z)) - Vector2.ONE * OPENING_BAND).max(Vector2.ZERO)
			var stretch_x := WALL_STRETCH.x if extension.x > 0 else 0.0
			var stretch_z := WALL_STRETCH.y if extension.y > 0 else 0.0
			point.x += signf(point.x) * extension.x * stretch_x
			point.z += signf(point.z) * extension.y * stretch_z
			vertices[i] = point
			normals[i] = ((normal_basis * normals[i]) / Vector3(1.0 + stretch_x, 1.0, 1.0 + stretch_z)).normalized()
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		fitted.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays)
		fitted.surface_set_material(surface, source.surface_get_material(surface))
	return fitted


static func _collision(body: StaticBody3D, size: Vector3, position: Vector3) -> void:
	var box := BoxShape3D.new()
	box.size = size
	var collision := CollisionShape3D.new()
	collision.shape = box
	collision.position = position
	body.add_child(collision)


static func _box(parent: Node3D, size: Vector3, position: Vector3, material: Material) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	return _mesh(parent, box, position, material)


static func _mesh(parent: Node3D, mesh: Mesh, position: Vector3, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = position
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


static func _material(color: Color, unlit := false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.88
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	if unlit:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return material
