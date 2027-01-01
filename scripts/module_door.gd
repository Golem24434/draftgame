extends Node3D

const WallGeometry := preload("res://scripts/wall_geometry.gd")
const HALF_OPENING := 1.20
const PANEL_HEIGHT := 3.72
const TRAVEL := 1.24
const OPEN_SPEED := 8.5
const CLOSE_SPEED := 4.2
const GUIDE_COLOR := Color(0.35, 0.68, 0.79)
const CLEAR_COLOR := Color(0.52, 0.94, 0.76)

var door_open := false
var _panels: Array[AnimatableBody3D] = []
var _indicators: Array[ShaderMaterial] = []
var _sensor: Area3D
var _slide := 0.0
var _indicator_progress := 0.0


func _ready() -> void:
	for side: int in [-1, 1]:
		_build_side(side)
	_build_floor_guides()
	_sensor = Area3D.new()
	_sensor.collision_layer = 0
	add_child(_sensor)
	_add_collision(_sensor, Vector3(3.2, 4.0, 5.4), Vector3(0, 2.0, 0))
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
	var slide := move_toward(_slide, TRAVEL if door_open else 0.0,
		(OPEN_SPEED if door_open else CLOSE_SPEED) * delta)
	if slide != _slide:
		_slide = slide
		var offset := HALF_OPENING * 0.5 + _slide
		_panels[0].position.x = -offset
		_panels[1].position.x = offset
	var progress := move_toward(_indicator_progress, 1.0 if _slide >= TRAVEL - 0.02 else 0.0, 7.0 * delta)
	if progress == _indicator_progress:
		return
	_indicator_progress = progress
	var tint := GUIDE_COLOR.lerp(CLEAR_COLOR, progress)
	for light in _indicators:
		light.set_shader_parameter("tint", tint)


func _build_side(side: int) -> void:
	# Две глухие боковые ниши закрывают створки, когда те разъезжаются.
	var pocket := StaticBody3D.new()
	pocket.position.x = side * (HALF_OPENING + 0.66)
	add_child(pocket)
	var case_size := Vector3(1.32, 4.25, 0.82)
	var center := Vector3.UP * case_size.y * 0.5
	var case_mesh := _add_box(pocket, case_size, center, Color(0.34, 0.37, 0.48))
	_add_collision(pocket, case_size, center)
	WallGeometry.mark_occluder(pocket, case_mesh)

	var panel := AnimatableBody3D.new()
	panel.sync_to_physics = false
	panel.position.x = side * HALF_OPENING * 0.5
	add_child(panel)
	_panels.append(panel)
	var panel_size := Vector3(HALF_OPENING, PANEL_HEIGHT, 0.32)
	var panel_center := Vector3.UP * PANEL_HEIGHT * 0.5
	var panel_mesh := _add_box(panel, panel_size, panel_center, Color(0.68, 0.46, 0.21))
	_add_collision(panel, panel_size, panel_center)
	WallGeometry.mark_occluder(panel, panel_mesh)

	for face: int in [-1, 1]:
		var light := _add_box(pocket, Vector3(0.09, 2.25, 0.025),
			Vector3(-side * 0.46, 2.26, face * 0.417), GUIDE_COLOR, true)
		WallGeometry.link_detail(case_mesh, light)
		_indicators.append(light.material_override as ShaderMaterial)
		var inset := _add_box(panel, Vector3(0.77, 2.69, 0.025),
			Vector3(0.0, 1.86, face * 0.165), Color(0.38, 0.26, 0.17))
		WallGeometry.link_detail(panel_mesh, inset)


func _build_floor_guides() -> void:
	for side: int in [-1, 1]:
		for distance: float in [1.32, 1.72]:
			for half: int in [-1, 1]:
				var bar := _add_box(self, Vector3(0.39, 0.01, 0.058),
					Vector3(half * 0.15, 0.024, side * distance), GUIDE_COLOR.darkened(0.15), true)
				bar.rotation.y = -side * half * deg_to_rad(32.0)


func _add_box(parent: Node3D, size: Vector3, center: Vector3, color: Color, emissive := false) -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.84
	if emissive:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var box := BoxMesh.new()
	box.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = box
	instance.material_override = material
	instance.position = center
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


func _add_collision(parent: CollisionObject3D, size: Vector3, center: Vector3) -> void:
	var box := BoxShape3D.new()
	box.size = size
	var collision := CollisionShape3D.new()
	collision.shape = box
	collision.position = center
	parent.add_child(collision)


func _has_player_nearby() -> bool:
	for body in _sensor.get_overlapping_bodies():
		if body.is_in_group("player"):
			return true
	return false
