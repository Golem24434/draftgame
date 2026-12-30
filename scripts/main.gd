extends Node3D

const SHOT_PATH := "user://shot.png"

@onready var _level: Node3D = $Level
@onready var _player: Node3D = $Player


func _ready() -> void:
	_player.global_position = _level.get_spawn_point() + Vector3(-4.0, 0.2, -4.0)
	if "--shot" in OS.get_cmdline_user_args():
		if "--noshadow" in OS.get_cmdline_user_args():
			($Sun as DirectionalLight3D).shadow_enabled = false
		if "--flatmat" in OS.get_cmdline_user_args():
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			if "--textured" in OS.get_cmdline_user_args():
				mat.albedo_texture = load("res://assets/environment/Textures/colormap.png")
			if "--shadeonly" in OS.get_cmdline_user_args():
				mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
				mat.albedo_texture = load("res://assets/environment/Textures/colormap.png")
			for mi in _find_meshes(_level):
				mi.material_override = mat
		_take_screenshots.call_deferred()


func _find_meshes(n: Node) -> Array:
	var out: Array = []
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		out.append_array(_find_meshes(c))
	return out


func _take_screenshots() -> void:
	for i in 6:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(SHOT_PATH)
	# Прогуляем игрока и снимем ещё кадр
	Engine.time_scale = 4.0
	for i in 100:
		await get_tree().physics_frame
		_player.simulate_input(Vector2(0.0, -1.0), true)
	for i in 4:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://shot_walk.png")
	# Ещё кадр в середине цикла бега: позы должны различаться (loop-тест)
	for i in 55:
		await get_tree().physics_frame
		_player.simulate_input(Vector2(0.0, -1.0), true)
	for i in 2:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://shot_walk2.png")
	# Обзорный кадр всей цепочки комнат
	($CameraRig/Camera as Camera3D).size = 42.0
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://shot_map.png")
	get_tree().quit()
