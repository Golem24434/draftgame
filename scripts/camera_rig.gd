extends Node3D
## Изометрическая камера: ортографическая проекция, классический угол ~45°/35.26°.

const TELEPORT_DISTANCE := 4.0
const WallOcclusion := preload("res://scripts/wall_occlusion.gd")

@export var target: Node3D
@export var offset := Vector3(16, 16, 16)
@export var view_size := 15.0
@export var vertical_follow_rate := 22.0

@onready var _camera: Camera3D = $Camera
var _last_target_pos := Vector3.ZERO
var _wall_occlusion := WallOcclusion.new()


func _ready() -> void:
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = view_size
	_camera.current = true
	if target != null:
		_last_target_pos = _target_pos()
	global_position = _last_target_pos + offset
	_camera.look_at(global_position - offset.normalized())


func follow(player: Node3D) -> void:
	target = player
	_wall_occlusion.reset_sampling()
	if target != null:
		_last_target_pos = _target_pos()
		global_position = _last_target_pos + offset


func _process(delta: float) -> void:
	_wall_occlusion.update(delta)
	if not is_instance_valid(target) or not target.is_inside_tree():
		return
	var target_pos := _target_pos()
	var desired := target_pos + offset
	if _last_target_pos.distance_squared_to(target_pos) <= TELEPORT_DISTANCE * TELEPORT_DISTANCE:
		# Интерполяция игрока уже сглаживает X/Z; дополнительно смягчаем только высоту.
		desired.y = lerpf(global_position.y, desired.y, 1.0 - exp(-vertical_follow_rate * delta))
	global_position = desired
	_last_target_pos = target_pos


func _physics_process(delta: float) -> void:
	_wall_occlusion.sample(_camera, target if is_instance_valid(target) else null, delta)


func _target_pos() -> Vector3:
	return target.get_global_transform_interpolated().origin + Vector3(0.0, 1.0, 0.0)
