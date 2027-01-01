extends MeshInstance3D
## Отмечает поверхность под локальным игроком, даже когда его ноги высоко над ней.

const PROBE_HEIGHT := 0.12
const PROBE_DEPTH := 4.0
const SURFACE_OFFSET := 0.012
const MIN_SURFACE_NORMAL_Y := 0.7

var _player: CharacterBody3D
var _surface_point := Vector3.ZERO
var _surface_normal := Vector3.UP
var _has_surface := false
var _ray := PhysicsRayQueryParameters3D.new()
@onready var _material := material_override as ShaderMaterial


func follow(player: CharacterBody3D) -> void:
	_player = player
	_has_surface = false
	hide()


func _physics_process(_delta: float) -> void:
	_has_surface = false
	if not is_instance_valid(_player) or not _player.is_inside_tree():
		return
	var excluded: Array[RID] = []
	for node in get_tree().get_nodes_in_group("player"):
		var body := node as CollisionObject3D
		if body != null:
			excluded.append(body.get_rid())
	_ray.exclude = excluded
	_ray.from = _player.global_position + Vector3.UP * PROBE_HEIGHT
	_ray.to = _player.global_position + Vector3.DOWN * PROBE_DEPTH
	var hit := get_world_3d().direct_space_state.intersect_ray(_ray)
	if hit.is_empty() or hit.normal.y < MIN_SURFACE_NORMAL_Y:
		return
	_surface_point = hit.position
	_surface_normal = hit.normal
	_has_surface = true


func _process(_delta: float) -> void:
	if not _has_surface or not is_instance_valid(_player) or not _player.is_inside_tree():
		hide()
		return
	# Берём отрисовываемые X/Z, чтобы метка не дрожала между физическими тиками.
	var feet := _player.get_global_transform_interpolated().origin
	var height := _surface_normal.dot(feet - _surface_point) / _surface_normal.y
	if height < -PROBE_HEIGHT or height > PROBE_DEPTH:
		hide()
		return
	var ground := feet - Vector3.UP * height
	var tangent_z := Vector3.RIGHT.cross(_surface_normal).normalized()
	var tangent_x := _surface_normal.cross(tangent_z)
	var size_factor := lerpf(0.78, 1.15, smoothstep(0.0, 2.5, height))
	var basis := Basis(tangent_x * size_factor, _surface_normal, tangent_z * size_factor)
	global_transform = Transform3D(basis, ground + _surface_normal * SURFACE_OFFSET)
	_material.set_shader_parameter("ground_gap", maxf(0.0, height))
	show()
