extends Node3D
## Подключает коллизии и отсечение стен к импортированной арене.

const WallGeometry := preload("res://scripts/wall_geometry.gd")
const CENTRAL_STAIRS := &"TDM_Ma_1"
const STAIR_LANDING_INNER_X := 8.25
const STAIR_LANDING_TOP_Y := 4.4

const SPAWNS := [
	Vector3(-3.0, 0.15, 29.5),
	Vector3(3.0, 0.15, 29.5),
	Vector3(-3.0, 0.15, 31.0),
	Vector3(3.0, 0.15, 31.0),
]


func _ready() -> void:
	for node in $Arena.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.mesh == null:
			continue
		if mesh.name == CENTRAL_STAIRS:
			_add_stair_colliders(mesh)
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		var bounds := mesh.transform * mesh.get_aabb()
		var collider := mesh.mesh.create_trimesh_shape()
		if collider == null:
			continue
		var body := StaticBody3D.new()
		mesh.add_child(body)
		var collision := CollisionShape3D.new()
		collision.shape = collider
		body.add_child(collision)
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if bounds.end.y > 1.0:
			WallGeometry.mark_occluder(body, mesh)
			for surface in mesh.mesh.get_surface_count():
				var material := mesh.mesh.surface_get_material(surface) as StandardMaterial3D
				if material != null:
					mesh.set_surface_override_material(surface, WallGeometry.make_fade_material(material))


func _add_stair_colliders(mesh: MeshInstance3D) -> void:
	# Ступени остаются в модели, но для движения используем две сплошные наклонные поверхности.
	var bounds := mesh.get_aabb()
	var landing_y := STAIR_LANDING_TOP_Y - mesh.position.y
	var body := StaticBody3D.new()
	body.name = "StairCollision"
	mesh.add_child(body)
	for side: int in [-1, 1]:
		var outer_x := bounds.position.x if side < 0 else bounds.end.x
		var inner_x := side * STAIR_LANDING_INNER_X
		var vertices := PackedVector3Array()
		for z: float in [bounds.position.z, bounds.end.z]:
			vertices.append(Vector3(outer_x, bounds.position.y, z))
			vertices.append(Vector3(inner_x, bounds.position.y, z))
			vertices.append(Vector3(inner_x, landing_y, z))
		var wedge := ConvexPolygonShape3D.new()
		wedge.points = vertices
		var collision := CollisionShape3D.new()
		collision.shape = wedge
		body.add_child(collision)


func get_spawn_point(slot: int = 0) -> Vector3:
	return SPAWNS[slot]
