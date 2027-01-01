extends CharacterBody3D
## Изометрический игрок: движение, прыжок, смешивание анимаций Kenney.

const MODEL_SCENE: PackedScene = preload("res://assets/characters/character-medium.glb")
const SKIN_TEXTURE: Texture2D = preload("res://assets/characters/Skins/human-masculine.png")
const ANIM_DIR := "res://assets/characters/animations/"
const MouseHeadLook := preload("res://scripts/mouse_head_look.gd")

## Маппинг имён анимаций в файлах Kenney -> внутренние имена состояний.
const ANIM_NAMES := {
	"Idle": &"idle",
	"Walk": &"walk",
	"Run": &"run",
	"Jump": &"jump",
	"Crouch": &"crouch",
	"Death": &"death",
	"Attack": &"attack",
	"Kick": &"kick",
	"Punch": &"punch",
	"Shoot": &"shoot",
}

const WALK_SPEED := 3.0
const RUN_SPEED := 5.5
const ACCEL := 14.0
const DECEL := 16.0
const AIR_ACCEL := 22.0
const AIR_DECEL := 20.0
## Быстрый взлёт и падение, с прежней высотой при удержании (~1.25 м).
const JUMP_VELOCITY := 8.42
const RISE_GRAVITY := 30.0
const FALL_GRAVITY := 42.0
const JUMP_RELEASE_SPEED := 4.2
const MAX_FALL_SPEED := 15.0
const FALL_OUT_Y := -2.0
const RESPAWN_DELAY := 2.0
const COYOTE_TIME := 0.085
const JUMP_BUFFER_TIME := 0.10
const ANIM_BLEND_TIME := 0.15
const MODEL_SCALE := 0.47
## Kenney-модули ставят на порогах дверей планки ~0.2 м — move_and_slide()
## их не берёт, поэтому поднимаем тело на эту высоту и пробуем шаг снова.
const STEP_HEIGHT := 0.26

## Оси экрана в мировых координатах: камера смотрит «с юга сверху»,
## поэтому мировые оси совпадают с экраном (стиль Diablo).
static var ISO_RIGHT := Vector3(1.0, 0.0, 0.0)
static var ISO_FORWARD := Vector3(0.0, 0.0, -1.0)

@onready var visual: Node3D = $VisualPivot

var _anim_player: AnimationPlayer
var _anim_names: Dictionary = {}
var _current_state: StringName = &""
var _facing := Vector3.ZERO
var _simulated_input := false
var _simulated_dir := Vector2.ZERO
var _simulated_run := false
var _peer_id := 0
var _spawn_position: Vector3
var _head_look: MouseHeadLook
var _remote_input := Vector2.ZERO
var _remote_running := false
var _remote_jump := false
var _remote_jump_held := false
var _last_jump_sequence := 0
var _input_time_left := 0.0
var _coyote_left := 0.0
var _jump_buffer_left := 0.0
var _respawn_time_left := 0.0

var net_position := Vector3.ZERO
var net_yaw := 0.0
var net_head_yaw := 0.0
var net_animation: StringName = &"idle"


func configure_network(peer_id: int) -> void:
	_peer_id = peer_id
	net_position = position
	$StateSync.public_visibility = peer_id != 0


func _ready() -> void:
	_spawn_position = position
	_setup_model()


func _physics_process(delta: float) -> void:
	if _peer_id != 0 and not multiplayer.is_server():
		_apply_network_state(delta)
		return

	var was_on_floor := is_on_floor()

	var input_dir: Vector2
	var running: bool
	var jump_pressed: bool
	var jump_held: bool
	if _peer_id > 1:
		_input_time_left = maxf(0.0, _input_time_left - delta)
		input_dir = _remote_input if _input_time_left > 0.0 else Vector2.ZERO
		running = _remote_running
		jump_pressed = _remote_jump
		jump_held = _input_time_left > 0.0 and _remote_jump_held
		_remote_jump = false
	else:
		input_dir = read_move_input()
		running = read_run_input()
		jump_pressed = read_jump_input()
		jump_held = read_jump_held()
	var started_jump := _update_jump(delta, was_on_floor, jump_pressed, jump_held)
	var wish := ISO_RIGHT * input_dir.x + ISO_FORWARD * (-input_dir.y)

	var speed := RUN_SPEED if running else WALK_SPEED
	var planar := Vector2(velocity.x, velocity.z)
	var target := Vector2(wish.x, wish.z) * speed
	var grounded := was_on_floor and not started_jump
	var accel := ACCEL if grounded else AIR_ACCEL
	var decel := DECEL if grounded else AIR_DECEL
	planar = planar.move_toward(target, (decel if wish == Vector3.ZERO else accel) * delta)
	velocity.x = planar.x
	velocity.z = planar.y
	if wish != Vector3.ZERO:
		_facing = wish.normalized()

	var prev := global_position
	# Намерение фиксируем ДО move_and_slide(): при блокировке он обнуляет
	# velocity, и после вызова «что хотели» уже не восстановить.
	var intended := Vector3(velocity.x, 0.0, velocity.z) * delta
	move_and_slide()
	if grounded:
		_try_step_up(prev, intended)
	_update_visual(delta)
	_update_animation()
	_update_respawn(delta)
	if _peer_id != 0:
		net_position = position
		net_yaw = visual.rotation.y
		net_head_yaw = get_head_yaw()
		net_animation = _current_state


func _update_respawn(delta: float) -> void:
	if _respawn_time_left <= 0.0:
		# Общая плоскость под картой, независимо от участка или направления падения.
		if global_position.y < FALL_OUT_Y:
			_respawn_time_left = RESPAWN_DELAY
		return
	_respawn_time_left -= delta
	if _respawn_time_left > 0.0 and not is_zero_approx(_respawn_time_left):
		return
	_respawn_time_left = 0.0
	position = _spawn_position
	velocity = Vector3.ZERO
	_coyote_left = 0.0
	_jump_buffer_left = 0.0
	_remote_jump = false
	_play_animation(&"idle")
	reset_physics_interpolation()


func _update_jump(delta: float, grounded: bool, pressed: bool, held: bool) -> bool:
	_coyote_left = COYOTE_TIME if grounded else maxf(0.0, _coyote_left - delta)
	_jump_buffer_left = JUMP_BUFFER_TIME if pressed else maxf(0.0, _jump_buffer_left - delta)
	if _jump_buffer_left > 0.0 and _coyote_left > 0.0:
		velocity.y = JUMP_VELOCITY if held else JUMP_RELEASE_SPEED
		_coyote_left = 0.0
		_jump_buffer_left = 0.0
		return true
	if grounded:
		velocity.y = -0.1  # прижать к полу перед move_and_slide
	else:
		if velocity.y > JUMP_RELEASE_SPEED and not held:
			velocity.y = JUMP_RELEASE_SPEED
		var gravity := RISE_GRAVITY if velocity.y > 0.0 else FALL_GRAVITY
		velocity.y = maxf(velocity.y - gravity * delta, -MAX_FALL_SPEED)
	return false


func read_move_input() -> Vector2:
	if _simulated_input:
		return _simulated_dir
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return Vector2.ZERO
	return Input.get_vector("move_left", "move_right", "move_up", "move_down")


func read_run_input() -> bool:
	return _simulated_run if _simulated_input else Input.is_action_pressed("run")


func read_jump_input() -> bool:
	return not (get_viewport().gui_get_focus_owner() is LineEdit) and Input.is_action_just_pressed("jump")


func read_jump_held() -> bool:
	return not (get_viewport().gui_get_focus_owner() is LineEdit) and Input.is_action_pressed("jump")


func get_head_yaw() -> float:
	return _head_look.yaw if _head_look != null else 0.0


func receive_input(input: Vector2, running: bool, jump_sequence: int, jump_held: bool, head_yaw: float) -> void:
	_remote_input = input
	_remote_running = running
	_remote_jump_held = jump_held
	_input_time_left = 0.35
	if jump_sequence > _last_jump_sequence:
		_last_jump_sequence = jump_sequence
		_remote_jump = true
	if _head_look != null:
		_head_look.remote_yaw = clampf(head_yaw, -MouseHeadLook.MAX_YAW, MouseHeadLook.MAX_YAW)


func _apply_network_state(delta: float) -> void:
	var weight := 1.0 - exp(-22.0 * delta)
	if position.distance_squared_to(net_position) > 16.0:
		position = net_position
		reset_physics_interpolation()
	else:
		position = position.lerp(net_position, weight)
	visual.rotation.y = lerp_angle(visual.rotation.y, net_yaw, weight)
	_play_animation(net_animation)
	if _head_look != null:
		_head_look.remote_yaw = net_head_yaw


## Перешагивание невысоких препятствий (пороги в дверях Kenney-модулей):
## если горизонтальное движение заблокировано, пробуем тот же сдвиг с высоты
## шага. Если и там стена (test_move блокирует) — отступаем, не «вжимаясь» в неё.
func _try_step_up(prev: Vector3, intended: Vector3) -> void:
	var moved := global_position - prev
	moved.y = 0.0
	var lost := (intended - moved).length()
	if intended.length() < 0.001:
		return
	if lost < minf(0.03, intended.length() * 0.5):
		return  # движение не блокировалось
	var lifted := global_transform
	lifted.origin.y += STEP_HEIGHT
	if test_move(lifted, intended):
		return  # над порогом тоже блокируется — это стена, не ступенька
	global_position.y += STEP_HEIGHT
	velocity.y = maxf(velocity.y, 0.0)
	move_and_slide()


## Программное управление вводом (для автотестов/скриншотов).
func simulate_input(dir: Vector2, run := false) -> void:
	_simulated_input = true
	_simulated_dir = dir
	_simulated_run = run


func _update_visual(delta: float) -> void:
	if Vector2(velocity.x, velocity.z).length_squared() < 0.04:
		return
	var target_yaw := atan2(_facing.x, _facing.z)
	var current_yaw := visual.rotation.y
	var diff := wrapf(target_yaw - current_yaw, -PI, PI)
	visual.rotation.y = current_yaw + diff * (1.0 - exp(-12.0 * delta))


func _update_animation() -> void:
	if _anim_player == null:
		return
	var state: StringName = &"idle"
	if not is_on_floor():
		state = &"jump"
	else:
		var planar := Vector2(velocity.x, velocity.z)
		if planar.length() > 0.3:
			state = &"run" if planar.length() > (WALK_SPEED + RUN_SPEED) * 0.5 else &"walk"
	_play_animation(state)


func _play_animation(state: StringName) -> void:
	if state == _current_state:
		return
	if not _anim_names.has(state):
		return
	_current_state = state
	_anim_player.play(state, ANIM_BLEND_TIME)


## --- Setup ---------------------------------------------------------------

func _setup_model() -> void:
	var model := MODEL_SCENE.instantiate()
	# Модель Kenney выше игрового ростового тела — подгоняем масштаб.
	model.scale = Vector3.ONE * MODEL_SCALE
	_apply_skin(model)
	visual.add_child(model)

	var skeleton := _find_typed(model, Skeleton3D) as Skeleton3D
	if skeleton != null:
		var head_bone := skeleton.find_bone("Head")
		if head_bone >= 0:
			_head_look = MouseHeadLook.new()
			_head_look.facing_pivot = visual
			_head_look.head_bone = head_bone
			_head_look.use_mouse = _peer_id == 0 or _peer_id == multiplayer.get_unique_id()
			skeleton.add_child(_head_look)

	_anim_player = AnimationPlayer.new()
	_anim_player.name = "AnimPlayer"
	model.add_child(_anim_player)
	var lib := AnimationLibrary.new()
	_anim_player.add_animation_library("", lib)

	for path in _anim_files():
		_merge_animations(load(path), lib, skeleton, model)

	if _anim_names.has(&"idle"):
		_anim_player.play(&"idle")
		_current_state = &"idle"


func _apply_skin(model: Node) -> void:
	for mi in _find_mesh_instances(model):
		for s in mi.mesh.get_surface_count():
			var base := mi.mesh.surface_get_material(s) as StandardMaterial3D
			var mat: StandardMaterial3D = base.duplicate() if base else StandardMaterial3D.new()
			mat.albedo_texture = SKIN_TEXTURE
			mi.set_surface_override_material(s, mat)


static func _find_mesh_instances(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if node is MeshInstance3D:
		out.append(node)
	for c in node.get_children():
		out.append_array(_find_mesh_instances(c))
	return out


func _anim_files() -> Array[String]:
	var files: Array[String] = []
	for f in ResourceLoader.list_directory(ANIM_DIR):
		if f.ends_with(".glb"):
			files.append(ANIM_DIR.path_join(f))
	files.sort()
	return files


func _merge_animations(scene_res: Resource, lib: AnimationLibrary, skeleton: Skeleton3D, model_root: Node) -> void:
	var scene := (scene_res as PackedScene).instantiate()
	var src_player := _find_typed(scene, AnimationPlayer) as AnimationPlayer
	if src_player == null:
		scene.free()
		return
	for src_name in src_player.get_animation_list():
		var mapped: StringName = ANIM_NAMES.get(src_name, &"")
		if mapped == &"" or lib.has_animation(mapped):
			continue
		var anim: Animation = src_player.get_animation(src_name).duplicate(true)
		# GLB-анимации Kenney не помечены как циклические — иначе замирают
		# на последнем кадре (~1 с). Зацикливаем все, кроме death.
		if mapped != &"death":
			anim.loop_mode = Animation.LOOP_LINEAR
		_retarget_tracks(anim, skeleton, model_root, src_player)
		lib.add_animation(mapped, anim)
		_anim_names[mapped] = true
	scene.free()


## Пути треков из анимационных GLB могут ссылаться на свою иерархию.
## Перепривязываем их к Skeleton3D модели по именам костей.
func _retarget_tracks(anim: Animation, skeleton: Skeleton3D, model_root: Node, _src: AnimationPlayer) -> void:
	if skeleton == null:
		return
	var skel_path := NodePath(model_root.get_path_to(skeleton))
	for i in anim.get_track_count():
		var parts := str(anim.track_get_path(i)).split(":")
		if parts.size() < 2:
			continue
		var bone := parts[1]
		if skeleton.find_bone(bone) >= 0:
			var new_path := NodePath(str(skel_path) + ":" + ":".join(parts.slice(1)))
			anim.track_set_path(i, new_path)


static func _find_typed(node: Node, type) -> Node:
	if is_instance_of(node, type):
		return node
	for child in node.get_children():
		var found := _find_typed(child, type)
		if found != null:
			return found
	return null
