extends Node3D
## Подключает коллизии и отсечение стен к импортированной арене.

const WallGeometry := preload("res://scripts/wall_geometry.gd")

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


func get_spawn_point(slot: int = 0) -> Vector3:
	return SPAWNS[slot]
