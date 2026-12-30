extends Node3D

const SHOT_PATH := "user://shot.png"

@onready var _level: Node3D = $Level
@onready var _player: Node3D = $Player


func _ready() -> void:
	_player.global_position = _level.get_spawn_point() + Vector3(-4.0, 0.2, -4.0)
	if "--shot" in OS.get_cmdline_user_args():
		_take_screenshots.call_deferred()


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
	# Обзорный кадр всей цепочки комнат
	($CameraRig/Camera as Camera3D).size = 42.0
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://shot_map.png")
	get_tree().quit()
