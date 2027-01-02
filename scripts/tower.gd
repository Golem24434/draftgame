extends Node3D
class_name Tower

const MAX_HEALTH := 100

var is_preview := false
var world_bounds := AABB()
var health := MAX_HEALTH:
	set(value):
		health = clampi(value, 0, MAX_HEALTH)
		if is_node_ready():
			_update_health_label()

@onready var _model: MeshInstance3D = $Model
@onready var _health_label: Label3D = $HealthLabel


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
		world_bounds = _model.global_transform * bounds
		var roof := world_bounds.get_center()
		roof.y = world_bounds.end.y
		_health_label.global_position = roof + Vector3.UP * 0.42
		_update_health_label()
		_health_label.show()


func _update_health_label() -> void:
	_health_label.text = "%d / %d HP" % [health, MAX_HEALTH]
