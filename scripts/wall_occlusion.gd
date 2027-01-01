extends RefCounted
## Скрывает отдельные секции между ортографической камерой и локальным игроком.

const WallGeometry := preload("res://scripts/wall_geometry.gd")
const HIDDEN_OPACITY := 0.065
const FADE_OUT_SPEED := 10.0
const RESTORE_SPEED := 4.5
const SAMPLE_INTERVAL := 1.0 / 30.0
const SAMPLE_POINTS := [Vector2(0, 0.35), Vector2(-0.22, 1.10), Vector2(0.22, 1.42)]

class FadeState:
	var materials: Array[ShaderMaterial] = []
	var opacity := 1.0

var _ray := PhysicsRayQueryParameters3D.new()
var _occluded: Dictionary[MeshInstance3D, bool] = {}
var _fades: Dictionary[MeshInstance3D, FadeState] = {}
var _remaining := 0.0
var _last_feet := Vector3.ZERO


func _init() -> void:
	_ray.collision_mask = WallGeometry.OCCLUDER_LAYER
	_ray.hit_from_inside = true


func reset_sampling() -> void:
	_remaining = 0.0
	_occluded.clear()


func sample(camera: Camera3D, target: Node3D, delta: float) -> void:
	if not is_instance_valid(target) or not target.is_inside_tree():
		reset_sampling()
		return
	var feet := target.global_position
	_remaining -= delta
	if _remaining > 0.00001 and _last_feet.distance_squared_to(feet) < 4.0:
		return
	_remaining = SAMPLE_INTERVAL
	_last_feet = feet
	_occluded.clear()
	var space := camera.get_world_3d().direct_space_state
	var basis := camera.global_basis
	for point: Vector2 in SAMPLE_POINTS:
		var end := feet + Vector3.UP * point.y + basis.x * point.x
		var depth := (camera.global_position - end).dot(basis.z)
		if depth > 0.0:
			_collect_hit_walls(space, end + basis.z * depth, end)


func _collect_hit_walls(space: PhysicsDirectSpaceState3D, start: Vector3, end: Vector3) -> void:
	_ray.from = start
	_ray.to = end
	var excluded: Array[RID] = []
	for i in 8:
		_ray.exclude = excluded
		var hit := space.intersect_ray(_ray)
		if hit.is_empty():
			break
		excluded.append(hit.rid)
		var wall := hit.collider.get_meta(WallGeometry.OCCLUDER_MESH, null) as MeshInstance3D
		if wall != null:
			_occluded[wall] = true


func update(delta: float) -> void:
	for wall in _occluded:
		if not _fades.has(wall) and is_instance_valid(wall):
			var fade := FadeState.new()
			_collect_materials(wall, fade.materials)
			for detail: MeshInstance3D in wall.get_meta(WallGeometry.OCCLUDER_DETAILS, []):
				_collect_materials(detail, fade.materials)
			_fades[wall] = fade
	for wall in _fades.keys():
		if not is_instance_valid(wall):
			_fades.erase(wall)
			continue
		var fade := _fades[wall]
		var hidden := _occluded.has(wall)
		var opacity := move_toward(fade.opacity, HIDDEN_OPACITY if hidden else 1.0,
			(FADE_OUT_SPEED if hidden else RESTORE_SPEED) * delta)
		if opacity == fade.opacity:
			continue
		for material in fade.materials:
			material.set_shader_parameter("opacity", opacity)
		fade.opacity = opacity
		if opacity == 1.0:
			_fades.erase(wall)


func _collect_materials(mesh: MeshInstance3D, materials: Array[ShaderMaterial]) -> void:
	if mesh.material_override is ShaderMaterial:
		materials.append(mesh.material_override as ShaderMaterial)
		return
	for surface in mesh.mesh.get_surface_count():
		var material := mesh.get_surface_override_material(surface) as ShaderMaterial
		if material != null:
			materials.append(material)
