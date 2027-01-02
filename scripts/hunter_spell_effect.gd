extends Node3D

const GROUND_SHADER := preload("res://scripts/hunter_spell_ground.gdshader")
const FIRE_SHADER := preload("res://scripts/hunter_spell_fire.gdshader")
const FIRE_COLOR := Color(1.0, 0.41, 0.12)
const FROST_COLOR := Color(0.33, 0.82, 1.0)
const IMPACT_TIME := 0.65


func play(radius: float, is_fire: bool, windup: float) -> void:
	var impact := windup <= 0.0
	var mat := ShaderMaterial.new()
	mat.shader = GROUND_SHADER
	mat.set_shader_parameter("tint", FIRE_COLOR if is_fire else FROST_COLOR)
	mat.set_shader_parameter("impact", impact)
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * radius * 2.08
	var ring := _add_mesh(plane, mat)
	ring.position.y = 0.045

	var duration := IMPACT_TIME if impact else windup
	var tween := create_tween().set_parallel(true)
	tween.tween_method(func(value: float) -> void: mat.set_shader_parameter("progress", value), 0.0, 1.0, duration)
	if impact:
		if is_fire:
			_add_fire_pillar(radius, tween)
		else:
			_add_ice_shards(radius, tween)
	tween.chain().tween_callback(queue_free)


func _add_fire_pillar(radius: float, tween: Tween) -> void:
	var fire := CylinderMesh.new()
	fire.bottom_radius = radius * 0.65
	fire.top_radius = radius * 0.37
	fire.height = 3.8
	fire.cap_top = false
	fire.cap_bottom = false
	var mat := ShaderMaterial.new()
	mat.shader = FIRE_SHADER
	var pillar := _add_mesh(fire, mat)
	pillar.position.y = fire.height * 0.175
	pillar.scale = Vector3(0.55, 0.35, 0.55)
	tween.tween_property(pillar, "scale", Vector3.ONE, 0.17).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(pillar, "position:y", fire.height * 0.5, 0.17).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_method(func(value: float) -> void: mat.set_shader_parameter("fade", value), 1.0, 0.0, 0.48).set_delay(0.17)


func _add_ice_shards(radius: float, tween: Tween) -> void:
	var ice := CylinderMesh.new()
	ice.bottom_radius = 0.24
	ice.top_radius = 0.0
	ice.height = 1.25
	ice.radial_segments = 5
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = FROST_COLOR.lightened(0.23)
	for index in 12:
		var angle := TAU * float(index) / 12.0
		var outward := Vector3(cos(angle), 0.0, sin(angle))
		var shard := _add_mesh(ice, mat)
		var ring_radius := radius * (0.72 if index % 2 == 0 else 0.89)
		shard.position = outward * ring_radius - Vector3.UP * 0.53
		shard.rotation = Vector3(outward.z, angle, -outward.x) * 0.35
		tween.tween_property(shard, "position:y", 0.56, 0.19).set_delay(0.09 if index % 2 == 0 else 0.14)
	tween.tween_property(mat, "albedo_color:a", 0.0, 0.35).set_delay(0.3)


func _add_mesh(mesh: Mesh, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node
