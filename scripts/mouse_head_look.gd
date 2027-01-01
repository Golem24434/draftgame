extends SkeletonModifier3D

const MAX_YAW := deg_to_rad(65.0)
const TURN_SPEED := 14.0
const CURSOR_DEAD_ZONE := 0.18

var facing_pivot: Node3D
var head_bone: int
var use_mouse := true
var remote_yaw := 0.0
var yaw := 0.0


func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	var viewport := get_viewport()
	var camera := viewport.get_camera_3d()
	var target_yaw := 0.0 if use_mouse else remote_yaw
	var cursor := viewport.get_mouse_position()
	if use_mouse and camera != null and viewport.get_visible_rect().has_point(cursor):
		var head_world := skeleton.to_global(skeleton.get_bone_global_pose(head_bone).origin)
		var head_plane := Plane(Vector3.UP, head_world.y)
		var hit: Variant = head_plane.intersects_ray(
			camera.project_ray_origin(cursor), camera.project_ray_normal(cursor)
		)
		if hit != null:
			var direction: Vector3 = hit - head_world
			if direction.length_squared() > CURSOR_DEAD_ZONE * CURSOR_DEAD_ZONE:
				var local_direction := facing_pivot.global_basis.inverse() * direction
				target_yaw = clampf(atan2(local_direction.x, local_direction.z), -MAX_YAW, MAX_YAW)

	yaw = lerpf(yaw, target_yaw, 1.0 - exp(-TURN_SPEED * delta))

	# Накладываем доворот поверх текущей анимации вокруг мировой вертикали.
	var parent_bone := skeleton.get_bone_parent(head_bone)
	var parent_world_basis := skeleton.global_basis * skeleton.get_bone_global_pose(parent_bone).basis
	var yaw_axis := (parent_world_basis.inverse() * Vector3.UP).normalized()
	var animated_rotation := skeleton.get_bone_pose_rotation(head_bone)
	skeleton.set_bone_pose_rotation(head_bone, Quaternion(yaw_axis, yaw) * animated_rotation)
