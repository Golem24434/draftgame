extends Node3D
class_name Tower

var is_preview := false

@onready var _model: MeshInstance3D = $Model


func _ready() -> void:
	var bounds := _model.get_aabb()
	var center := bounds.get_center()
	_model.position = -Vector3(center.x, bounds.position.y, center.z) * _model.scale
	if is_preview:
		var material := StandardMaterial3D.new()
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color(0.55, 1.0, 0.60, 0.65)
		_model.material_override = material
		_model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	else:
		_model.create_trimesh_collision()
