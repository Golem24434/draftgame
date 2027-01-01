extends Node3D

const OPEN_SPEED := 10.0
const CLOSE_SPEED := 5.0

var _panel: AnimatableBody3D
var _sensor: Area3D
var _open_height: float
var door_open := false


func setup(leaf: MeshInstance3D) -> void:
	var bounds := leaf.get_aabb()
	_open_height = bounds.size.y

	_panel = AnimatableBody3D.new()
	_panel.sync_to_physics = false
	add_child(_panel)
	leaf.reparent(_panel)
	_add_box(_panel, bounds.size, bounds.get_center())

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
