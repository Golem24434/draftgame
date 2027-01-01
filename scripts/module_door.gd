extends Node3D

const OPEN_SPEED := 10.0
const CLOSE_SPEED := 5.0
const GUIDE_COLOR := Color(0.35, 0.68, 0.79)
const CLEAR_COLOR := Color(0.52, 0.94, 0.76)
const PASSABLE_HEIGHT := 1.75

var _panel: AnimatableBody3D
var _sensor: Area3D
var _open_height: float
var _indicator: StandardMaterial3D
var door_open := false


func setup(leaf: MeshInstance3D) -> void:
	var bounds := leaf.get_aabb()
	_open_height = bounds.size.y

	_panel = AnimatableBody3D.new()
	_panel.sync_to_physics = false
	add_child(_panel)
	leaf.reparent(_panel)
	_add_box(_panel, bounds.size, bounds.get_center())
	_add_portal_guides(bounds)

	_sensor = Area3D.new()
	_sensor.collision_layer = 0
	add_child(_sensor)
	_add_box(_sensor, Vector3(3.2, 4.0, 5.0), Vector3(0.0, 2.0, 0.0))

	var replication := SceneReplicationConfig.new()
	var property := NodePath(".:door_open")
	replication.add_property(property)
	replication.property_set_replication_mode(property, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
	var sync := MultiplayerSynchronizer.new()
	sync.name = "DoorSync"
	sync.replication_config = replication
	sync.replication_interval = 0.05
	add_child(sync)


func _physics_process(delta: float) -> void:
	if is_multiplayer_authority():
		door_open = _has_player_nearby()
	var target := _open_height if door_open else 0.0
	var speed := OPEN_SPEED if door_open else CLOSE_SPEED
	_panel.position.y = move_toward(_panel.position.y, target, speed * delta)
	var color := CLEAR_COLOR if _panel.position.y >= PASSABLE_HEIGHT else GUIDE_COLOR
	_indicator.albedo_color = _indicator.albedo_color.lerp(color, 1.0 - exp(-12.0 * delta))


func _add_portal_guides(bounds: AABB) -> void:
	# Огни на стойках видны сверху и не закрываются поднятой створкой.
	_indicator = _guide_material(GUIDE_COLOR)
	var roof_y := bounds.end.y + 0.9
	var housing := _guide_material(Color(0.13, 0.18, 0.23))
	for side: int in [-1, 1]:
		var x := side * (bounds.size.x * 0.5 + 0.18)
		_add_guide_bar(Vector3(0.27, 0.032, 0.84), Vector3(x, roof_y + 0.016, 0), housing)
		_add_guide_bar(Vector3(0.12, 0.016, 0.64), Vector3(x, roof_y + 0.037, 0), _indicator)

	# Метки встроены в пол с обеих сторон и указывают на проём.
	var floor_guide := _guide_material(GUIDE_COLOR.darkened(0.15))
	for side: int in [-1, 1]:
		for distance: float in [1.32, 1.72]:
			for half: int in [-1, 1]:
				_add_guide_bar(Vector3(0.39, 0.01, 0.058),
					Vector3(half * 0.15, 0.024, side * distance), floor_guide,
					-side * half * deg_to_rad(32.0))


func _guide_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	return material


func _add_guide_bar(size: Vector3, center: Vector3, material: Material, yaw := 0.0) -> void:
	var box := BoxMesh.new()
	box.size = size
	box.material = material
	var bar := MeshInstance3D.new()
	bar.mesh = box
	bar.position = center
	bar.rotation.y = yaw
	bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bar)


func _has_player_nearby() -> bool:
	for body in _sensor.get_overlapping_bodies():
		if body.is_in_group("player"):
			return true
	return false


func _add_box(parent: CollisionObject3D, size: Vector3, center: Vector3) -> void:
	var box := BoxShape3D.new()
	box.size = size
	var collision := CollisionShape3D.new()
	collision.shape = box
	collision.position = center
	parent.add_child(collision)
