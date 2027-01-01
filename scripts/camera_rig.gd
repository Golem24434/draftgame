extends Node3D
## Изометрическая камера: ортографическая проекция, классический угол ~45°/35.26°.

@export var target: Node3D
@export var offset := Vector3(0, 13, 13)
@export var smooth := 8.0

@onready var _camera: Camera3D = $Camera


func _ready() -> void:
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = 11.0
	_camera.current = true
	global_position = offset if target == null else _target_pos() + offset
	_camera.look_at(global_position - offset.normalized())


func follow(player: Node3D) -> void:
	target = player
	if target != null:
		global_position = _target_pos() + offset


func _process(delta: float) -> void:
	if target == null:
		return
	var desired := _target_pos() + offset
	global_position = global_position.lerp(desired, 1.0 - exp(-smooth * delta))


func _target_pos() -> Vector3:
	return target.get_global_transform_interpolated().origin + Vector3(0.0, 1.0, 0.0)
