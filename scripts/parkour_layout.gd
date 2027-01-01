extends RefCounted
## Прыжковые линии собраны вручную; небольшое смещение опор не меняет сложность маршрута.

const WallGeometry := preload("res://scripts/wall_geometry.gd")

# X, Z, высота верха и ширина. Последняя площадка каждой линии шире опор.
const ROUTES := [
	[Vector4(-7.0, -6.4, 1.04, 2.65), Vector4(-8.0, -9.0, 2.72, 2.15),
		Vector4(-6.9, -11.5, 4.18, 1.75), Vector4(-8.2, -14.1, 5.67, 2.65)],
	[Vector4(5.7, -5.2, 1.08, 2.55), Vector4(8.5, -5.9, 2.74, 1.65),
		Vector4(7.75, -9.0, 4.21, 1.42), Vector4(10.0, -11.5, 5.78, 2.4)],
	[Vector4(-5.5, 3.6, 1.10, 2.44), Vector4(-8.1, 4.9, 2.75, 1.60),
		Vector4(-6.9, 7.6, 4.23, 1.58), Vector4(-9.2, 10.1, 5.81, 2.55)],
	[Vector4(7.0, 2.3, 1.12, 2.45), Vector4(9.7, 4.0, 2.79, 1.42),
		Vector4(7.3, 6.5, 4.35, 1.44), Vector4(9.0, 9.4, 5.91, 1.58),
		Vector4(7.45, 12.4, 7.40, 2.55)],
]

const ROUTE_COLORS := [Color(0.29, 0.80, 0.75), Color(0.91, 0.65, 0.34)]
const COLUMN_SIDES := 12


static func build(room: Node3D) -> void:
	var parkour := Node3D.new()
	parkour.name = "Parkour"
	room.add_child(parkour)
	var rng := RandomNumberGenerator.new()
	rng.seed = 73817
	var body_material := _material(Color(0.25, 0.31, 0.42))
	var deck_material := _material(Color(0.48, 0.56, 0.66))
	for i in ROUTES.size():
		var lane := Node3D.new()
		lane.name = "Route%d" % (i + 1)
		parkour.add_child(lane)
		var color: Color = ROUTE_COLORS[i % ROUTE_COLORS.size()]
		var trim_material := _material(color * Color(0.8, 0.8, 0.8))
		var steps: Array = ROUTES[i]
		for j in steps.size():
			var step: Vector4 = steps[j]
			var round_post := step.w <= 1.6
			var offset := Vector2(rng.randf_range(-0.13, 0.13), rng.randf_range(-0.13, 0.13)) if round_post else Vector2.ZERO
			_add_step(lane, step, offset, round_post, body_material, trim_material, deck_material)


static func _add_step(lane: Node3D, step: Vector4, offset: Vector2, round_post: bool,
		body_material: StandardMaterial3D, trim_material: StandardMaterial3D, deck_material: StandardMaterial3D) -> void:
	var top := step.z
	var size := Vector2(step.w, step.w if round_post else step.w * 0.88)
	var body := StaticBody3D.new()
	body.name = "Step%d" % (lane.get_child_count() + 1)
	body.position = Vector3(step.x + offset.x, 0.0, step.y + offset.y)
	lane.add_child(body)
	var collision := CollisionShape3D.new()
	if round_post:
		var cylinder := CylinderShape3D.new()
		cylinder.radius = size.x * 0.5
		cylinder.height = top
		collision.shape = cylinder
	else:
		var box := BoxShape3D.new()
		box.size = Vector3(size.x, top, size.y)
		collision.shape = box
	collision.position.y = top * 0.5
	body.add_child(collision)

	var cap_height := 0.14
	var trunk_height := top - cap_height
	var trunk := _add_piece(body, size * 0.94, trunk_height * 0.5, trunk_height, round_post, body_material)
	var rim := _add_piece(body, size, top - cap_height * 0.5, cap_height, round_post, trim_material)
	var deck := _add_piece(body, size * 0.88, top - 0.024, 0.05, round_post, deck_material)
	if top >= 1.1:
		WallGeometry.mark_occluder(body, trunk)
		WallGeometry.link_detail(trunk, rim)
		WallGeometry.link_detail(trunk, deck)


static func _add_piece(parent: Node3D, size: Vector2, y: float, height: float, round_post: bool, material: Material) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	if round_post:
		var cylinder := CylinderMesh.new()
		cylinder.radial_segments = COLUMN_SIDES
		cylinder.rings = 0
		cylinder.top_radius = size.x * 0.5
		cylinder.bottom_radius = size.x * 0.5
		cylinder.height = height
		piece.mesh = cylinder
	else:
		var box := BoxMesh.new()
		box.size = Vector3(size.x, height, size.y)
		piece.mesh = box
	piece.position.y = y
	piece.material_override = material
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(piece)
	return piece


static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return material
