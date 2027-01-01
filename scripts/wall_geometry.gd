extends RefCounted
## Kenney хранит пол, стены и декорации модуля в одном меше.

const SECTION_GROUP := &"level_wall"
const OCCLUDER_LAYER := 1 << 1
const OCCLUDER_MESH := &"camera_occluder_mesh"
const OCCLUDER_DETAILS := &"camera_occluder_details"
const FADE_SHADER := preload("res://scripts/wall_fade.gdshader")
const EDGE_BAND := 1.20
const BASE_HEIGHT := 0.20
const WALL_TRIANGLE_MIN_TOP := 0.26
const HEIGHT_FACTOR := 2.0
const COMPACT_PART_SIZE := 2.8


static func mark_occluder(body: CollisionObject3D, mesh: MeshInstance3D) -> void:
	body.collision_layer |= OCCLUDER_LAYER
	body.set_meta(OCCLUDER_MESH, mesh)
	if mesh.material_override is StandardMaterial3D:
		mesh.material_override = make_fade_material(mesh.material_override)


static func link_detail(mesh: MeshInstance3D, detail: MeshInstance3D) -> void:
	var details: Array = mesh.get_meta(OCCLUDER_DETAILS, [])
	details.append(detail)
	mesh.set_meta(OCCLUDER_DETAILS, details)
	if detail.material_override is StandardMaterial3D:
		detail.material_override = make_fade_material(detail.material_override)


static func make_fade_material(base: StandardMaterial3D) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = FADE_SHADER
	material.set_shader_parameter("tint", base.albedo_color)
	material.set_shader_parameter("unlit", base.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED)
	if base.albedo_texture != null:
		material.set_shader_parameter("wall_texture", base.albedo_texture)
	return material


static func raise_and_split(instance: MeshInstance3D) -> void:
	var source := instance.mesh as ArrayMesh
	if source == null:
		return
	var bounds := source.get_aabb()
	var height_scale := (bounds.size.y * HEIGHT_FACTOR - BASE_HEIGHT) / (bounds.size.y - BASE_HEIGHT)
	# Первый меш — пол и внутренние объекты; остальные — четыре стороны периметра.
	var parts: Array[ArrayMesh] = []
	for i in 5:
		parts.append(ArrayMesh.new())
	for surface in source.get_surface_count():
		_split_surface(source, surface, bounds, height_scale, parts)
	for i in range(1, parts.size()):
		if parts[i].get_surface_count() == 0:
			continue
		var wall := MeshInstance3D.new()
		wall.name = "Wall%d" % i
		wall.mesh = parts[i]
		wall.add_to_group(SECTION_GROUP)
		instance.add_child(wall)
	instance.mesh = parts[0]


static func _split_surface(source: ArrayMesh, surface: int, bounds: AABB, height_scale: float, parts: Array[ArrayMesh]) -> void:
	var arrays := source.surface_get_arrays(surface)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var components := _connected_components(vertices, indices)
	var compact_parts: Dictionary[int, int] = {}
	for component: int in components.bounds:
		var span: AABB = components.bounds[component]
		if span.size.x <= COMPACT_PART_SIZE and span.size.z <= COMPACT_PART_SIZE:
			compact_parts[component] = _nearest_wall_side(span.get_center(), bounds) if span.end.y > WALL_TRIANGLE_MIN_TOP else 0
	var builders: Array[SurfaceTool] = []
	var counts := PackedInt32Array([0, 0, 0, 0, 0])
	for i in parts.size():
		var builder := SurfaceTool.new()
		builder.begin(Mesh.PRIMITIVE_TRIANGLES)
		builder.set_material(source.surface_get_material(surface))
		builders.append(builder)
	for i in range(0, indices.size(), 3):
		var a := vertices[indices[i]]
		var b := vertices[indices[i + 1]]
		var c := vertices[indices[i + 2]]
		var component: int = components.roots[indices[i]]
		var part: int = compact_parts.get(component, _wall_side(a, b, c, bounds))
		counts[part] += 1
		var builder := builders[part]
		for j in range(i, i + 3):
			var idx := indices[j]
			var vertex := vertices[idx]
			var normal := normals[idx]
			if part != 0 and vertex.y > BASE_HEIGHT:
				vertex.y = BASE_HEIGHT + (vertex.y - BASE_HEIGHT) * height_scale
				normal = Vector3(normal.x, normal.y / height_scale, normal.z).normalized()
			builder.set_normal(normal)
			builder.set_uv(uvs[idx])
			builder.add_vertex(vertex)
	for i in parts.size():
		if counts[i] != 0:
			builders[i].index()
			builders[i].commit(parts[i])


static func _wall_side(a: Vector3, b: Vector3, c: Vector3, bounds: AABB) -> int:
	if maxf(a.y, maxf(b.y, c.y)) <= WALL_TRIANGLE_MIN_TOP:
		return 0
	return _nearest_wall_side((a + b + c) / 3.0, bounds)


static func _nearest_wall_side(center: Vector3, bounds: AABB) -> int:
	var edges := Vector4(center.x - bounds.position.x, bounds.end.x - center.x,
		center.z - bounds.position.z, bounds.end.z - center.z)
	var nearest := 0
	for i in range(1, 4):
		if edges[i] < edges[nearest]:
			nearest = i
	return nearest + 1 if edges[nearest] <= EDGE_BAND else 0


# Отдельную колонну или деталь относим к одной секции целиком, не режем по треугольникам.
static func _connected_components(vertices: PackedVector3Array, indices: PackedInt32Array) -> Dictionary:
	var parents: Array[int] = []
	var welded: Dictionary[Vector3i, int] = {}
	for i in vertices.size():
		var key := Vector3i((vertices[i] * 10000.0).round())
		parents.append(welded.get(key, i))
		welded[key] = parents[i]
	for i in range(0, indices.size(), 3):
		var a := _find_root(parents, indices[i])
		parents[_find_root(parents, indices[i + 1])] = a
		parents[_find_root(parents, indices[i + 2])] = a
	var spans: Dictionary[int, AABB] = {}
	for i in vertices.size():
		var component := _find_root(parents, i)
		parents[i] = component
		spans[component] = spans[component].expand(vertices[i]) if spans.has(component) else AABB(vertices[i], Vector3.ZERO)
	return {"roots": parents, "bounds": spans}


static func _find_root(parents: Array[int], i: int) -> int:
	while parents[i] != i:
		parents[i] = parents[parents[i]]
		i = parents[i]
	return i
