extends Node3D
## Изометрическая камера: ортографическая проекция, классический угол ~45°/35.26°.

@export var target: Node3D
@export var offset := Vector3(12, 12, 12)
@export var smooth := 8.0

@onready var _camera: Camera3D = $Camera


func _ready() -> void:
	if target == null:
		target = get_node_or_null(NodePath("../Player"))
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = 11.0
	_camera.current = true
	global_position = _target_pos() + offset
	_camera.look_at(global_position + Vector3(-1, -1, -1))


func _physics_process(delta: float) -> void:
	if target == null:
		return
	var desired := _target_pos() + offset
	global_position = global_position.lerp(desired, minf(1.0, smooth * delta))


func _target_pos() -> Vector3:
	return target.global_position + Vector3(0.0, 1.0, 0.0)
