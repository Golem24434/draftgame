extends Node3D
## Изометрическая камера: ортографическая проекция, классический угол ~45°/35.26°.

const TELEPORT_DISTANCE := 4.0

@export var target: Node3D
@export var offset := Vector3(0, 13, 13)
@export var vertical_follow_rate := 22.0

@onready var _camera: Camera3D = $Camera
var _last_target_pos := Vector3.ZERO


func _ready() -> void:
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = 11.0
	_camera.current = true
	if target != null:
		_last_target_pos = _target_pos()
	global_position = _last_target_pos + offset
	_camera.look_at(global_position - offset.normalized())


func follow(player: Node3D) -> void:
	target = player
	if target != null:
		_last_target_pos = _target_pos()
		global_position = _last_target_pos + offset


func _process(delta: float) -> void:
	if target == null:
		return
	var target_pos := _target_pos()
	var desired := target_pos + offset
	if _last_target_pos.distance_squared_to(target_pos) <= TELEPORT_DISTANCE * TELEPORT_DISTANCE:
		# Интерполяция игрока уже сглаживает X/Z; дополнительно смягчаем только высоту.
		desired.y = lerpf(global_position.y, desired.y, 1.0 - exp(-vertical_follow_rate * delta))
	global_position = desired
	_last_target_pos = target_pos


func _target_pos() -> Vector3:
	return target.get_global_transform_interpolated().origin + Vector3(0.0, 1.0, 0.0)
