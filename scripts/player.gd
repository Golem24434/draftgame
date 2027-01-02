extends CharacterBody3D
## Изометрический игрок: движение, прыжок, смешивание анимаций Kenney.

signal house_hit(house: House, damage: int)
signal role_changed

const MODEL_SCENE: PackedScene = preload("res://assets/characters/character-medium.glb")
const SKIN_TEXTURE: Texture2D = preload("res://assets/characters/Skins/human-masculine.png")
const HUNTER_SKIN: Texture2D = preload("res://assets/characters/Skins/zombie-masculine.png")
const HUNTER_TINT := Color(1.0, 0.45, 0.4)
const ANIM_DIR := "res://assets/characters/animations/"
const DashTrail := preload("res://scripts/dash_trail.gd")
const ATTACK_SLASH := preload("res://addons/edgeflux_fx/presets/3d/slash_wide_azure.tscn")
const WIDE_SLASH_ARC_MULTIPLIER := 1.6

## Маппинг имён анимаций в файлах Kenney -> внутренние имена состояний.
const ANIM_NAMES := {
	"Idle": &"idle",
	"Walk": &"walk",
	"Run": &"run",
	"Jump": &"jump",
	"Crouch": &"crouch",
	"Death": &"death",
	"Kick": &"kick",
	"Shoot": &"shoot",
}

const WALK_SPEED := 6.75
const RUN_SPEED := 8.25
const HUNTER_RUN_SPEED := 10.5
const MAX_HEALTH := 100
const HIT_FLASH_DURATION := 0.26
const HIT_FLASH_FADE := 0.20
const HIT_FLASH_TINT := Color(1.0, 0.46, 0.46)
const ATTACK_DAMAGE := 25
const ATTACK_RANGE := 2.2
const ATTACK_ARC := 115.0
const ATTACK_HEIGHT := 0.85
const ATTACK_COOLDOWN := 0.325
const GROUND_ACCEL := 115.0
const AIR_ACCEL := 95.0
const SPEED_BRAKE := 150.0
## При удержании подъём примерно на 2.5 м; отпускание резко обрезает подъём.
const JUMP_VELOCITY := 12.01
const AIR_JUMP_VELOCITY := 9.1
const RISE_GRAVITY := 30.0
const FALL_GRAVITY := 42.0
const JUMP_RELEASE_SPEED := 1.55
const MAX_FALL_SPEED := 15.0
const FALL_OUT_Y := -2.0
const RESPAWN_DELAY := 2.0
const COYOTE_TIME := 0.085
const JUMP_BUFFER_TIME := 0.10
const DASH_SPEED := 24.0
const DASH_DURATION := 0.16
const DASH_RECOVERY := 0.22
const DASH_BUFFER := 0.10
const ANIM_BLEND_TIME := 0.075
const TURN_RATE := 32.0
const LOCOMOTION_MIN_SPEED := 0.25
const MODEL_SCALE := 0.47
const STEP_HEIGHT := 0.26
const STEP_MIN_RISE := 0.015
const STEP_PROBE_DEPTH := 0.04
const REMOTE_INPUT_TIMEOUT := 0.35
const LOCAL_REPLICA_RATE := 44.0
const REMOTE_REPLICA_RATE := 22.0

enum Role { VICTIM, HUNTER }

@onready var visual: Node3D = $VisualPivot
@onready var hunter_magic: HunterMagic = $HunterMagic
@onready var _air_jump_fx: CPUParticles3D = $AirJumpFX

static var _shared_animations: AnimationLibrary
var _anim_player: AnimationPlayer
var _model: Node3D
var _skeleton: Skeleton3D
var _skin_materials: Array[StandardMaterial3D] = []
var _skin_colors := PackedColorArray()
var _hit_flash_left := 0.0
var _current_state: StringName = &""
var _step_hit := KinematicCollision3D.new()
var _simulated_input := false
var _simulated_dir := Vector2.ZERO
var _simulated_run := false
var _peer_id := 0
var _spawn_position: Vector3
var _remote_input := Vector2.ZERO
var _remote_running := false
var _remote_jump := false
var _remote_jump_held := false
var _last_jump_sequence := 0
var _remote_dash := false
var _last_dash_sequence := 0
var _remote_attack := false
var _last_attack_sequence := 0
var _facing_yaw := 0.0
var _input_time_left := 0.0
var _coyote_left := 0.0
var _jump_buffer_left := 0.0
var _air_jump_available := false
var _respawn_time_left := 0.0
var _dash_direction := Vector3.ZERO
var _dash_left := 0.0
var _dash_recovery_left := 0.0
var _dash_buffer_left := 0.0
var _dash_used_in_air := false
var _dash_trail: DashTrail
var _attack_slash: Node3D
var _attack_queued := false
var _attack_yaw := 0.0
var _attack_cooldown := 0.0

var net_position := Vector3.ZERO
var net_yaw := 0.0
var net_animation: StringName = &"idle"
var net_dashing := false
var gameplay_input_locked := false
var role := Role.VICTIM:
	set(value):
		if role == value:
			return
		role = value
		if is_node_ready():
			_reset_dash()
			_attack_queued = false
			_attack_cooldown = 0.0
			hunter_magic.reset()
			_apply_role_visuals()
			role_changed.emit()
var health := MAX_HEALTH:
	set(value):
		if value < health and role == Role.VICTIM:
			_hit_flash_left = HIT_FLASH_DURATION
		health = value
var dollars := 0
var trap_presses_left := 0:
	set(value):
		trap_presses_left = value
		if is_node_ready():
			$TrapHint.visible = value > 0
			$TrapHint.text = "КАПКАН · НАЖИМАЙ L  ×%d" % value if value > 0 else ""
var round_active := false:
	set(value):
		if round_active != value and is_node_ready():
			hunter_magic.reset()
		round_active = value


func configure_network(peer_id: int, assigned_role: Role = Role.VICTIM) -> void:
	_peer_id = peer_id
	role = assigned_role
	net_position = position
	$StateSync.public_visibility = peer_id != 0


func _ready() -> void:
	_spawn_position = position
	_setup_model()
	_apply_role_visuals()


func _apply_role_visuals() -> void:
	_apply_skin(_model)
	if role == Role.VICTIM and _dash_trail == null and _skeleton != null:
		_dash_trail = DashTrail.new()
		_dash_trail.name = "DashTrail"
		add_child(_dash_trail)
		_dash_trail.setup(MODEL_SCENE, _model, _skeleton)
	elif role == Role.HUNTER and _attack_slash == null:
		_attack_slash = ATTACK_SLASH.instantiate() as Node3D
		_attack_slash.top_level = true
		_attack_slash.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		_attack_slash.autoplay = false
		_attack_slash.radius = ATTACK_RANGE
		_attack_slash.arc_degrees = ATTACK_ARC / WIDE_SLASH_ARC_MULTIPLIER
		_attack_slash.light_enabled = false
		add_child(_attack_slash)


func _process(delta: float) -> void:
	if _hit_flash_left <= 0.0:
		return
	_hit_flash_left = maxf(0.0, _hit_flash_left - delta)
	var weight := smoothstep(0.0, HIT_FLASH_FADE, _hit_flash_left)
	var tint := Color.WHITE.lerp(HIT_FLASH_TINT, weight)
	for index in _skin_materials.size():
		_skin_materials[index].albedo_color = _skin_colors[index] * tint


func _physics_process(delta: float) -> void:
	if _peer_id != 0 and not multiplayer.is_server():
		_apply_network_state(delta)
		return

	if health <= 0:
		_update_defeat(delta)
	elif _peer_id > 1:
		_simulate_remote_input(delta)
	else:
		var input := read_move_input()
		_update_facing_intent(input, read_attack_input())
		_simulate_movement(delta, input, read_run_input(), read_jump_input(), read_jump_held(), read_dash_input())
	if health > 0:
		_update_respawn(delta)
		_update_attack(delta)
	if _peer_id != 0:
		net_position = position
		net_yaw = visual.rotation.y
		net_animation = _current_state
		net_dashing = _dash_left > 0.0


func _attack_available() -> bool:
	return role == Role.HUNTER and health > 0 and _attack_cooldown <= 0.0 and _respawn_time_left <= 0.0


func can_cast_hunter_spell() -> bool:
	return role == Role.HUNTER and health > 0 and _respawn_time_left <= 0.0


func _update_facing_intent(input: Vector2, attack_pressed: bool) -> void:
	if not input.is_zero_approx():
		_facing_yaw = atan2(input.x, input.y)
	if attack_pressed and _attack_available():
		_attack_queued = true
		_attack_yaw = _facing_yaw


func _update_attack(delta: float) -> void:
	_attack_cooldown = maxf(0.0, _attack_cooldown - delta)
	if role != Role.HUNTER or _respawn_time_left > 0.0:
		_attack_queued = false
		return
	if _attack_queued:
		_attack_queued = false
		_attack_cooldown = ATTACK_COOLDOWN
		_strike()


func _strike() -> void:
	var origin := global_position + Vector3.UP * ATTACK_HEIGHT
	var yaw := _attack_yaw
	var forward := Vector3(sin(yaw), 0.0, cos(yaw))
	if _peer_id == 0:
		_play_attack_slash(origin, yaw)
	else:
		_play_attack_slash.rpc(origin, yaw)
	if round_active:
		_strike_victims(origin, forward)
	if round_active or _peer_id == 0:
		_strike_houses(origin, forward)


func _strike_victims(origin: Vector3, forward: Vector3) -> void:
	for body in get_parent().get_children():
		if body == self or not body.is_in_group("player") or body.role != Role.VICTIM or body.health <= 0:
			continue
		var target: Vector3 = body.global_position + Vector3.UP * ATTACK_HEIGHT
		var offset := target - origin
		var planar := Vector3(offset.x, 0.0, offset.z)
		if absf(offset.y) > 1.0 or planar.length_squared() > ATTACK_RANGE * ATTACK_RANGE:
			continue
		if planar.normalized().dot(forward) < cos(deg_to_rad(ATTACK_ARC * 0.5)):
			continue
		var query := PhysicsRayQueryParameters3D.create(origin, target, collision_mask, [get_rid(), body.get_rid()])
		if get_world_3d().direct_space_state.intersect_ray(query).is_empty():
			body.take_damage(ATTACK_DAMAGE)


func _strike_houses(origin: Vector3, forward: Vector3) -> void:
	for node in get_tree().get_nodes_in_group("house"):
		var house := node as House
		var bounds := house.world_bounds
		var target := origin.clamp(bounds.position, bounds.end)
		var offset := target - origin
		var planar := Vector3(offset.x, 0.0, offset.z)
		if absf(offset.y) > 1.0 or planar.length_squared() > ATTACK_RANGE * ATTACK_RANGE:
			continue
		if not planar.is_zero_approx() and planar.normalized().dot(forward) < cos(deg_to_rad(ATTACK_ARC * 0.5)):
			continue
		var excluded: Array[RID] = [get_rid()]
		for body in house.find_children("*", "CollisionObject3D", true, false):
			excluded.append((body as CollisionObject3D).get_rid())
		var query := PhysicsRayQueryParameters3D.create(origin, target, collision_mask, excluded)
		if get_world_3d().direct_space_state.intersect_ray(query).is_empty():
			house_hit.emit(house, ATTACK_DAMAGE)


@rpc("authority", "call_local", "reliable")
func _play_attack_slash(origin: Vector3, yaw: float) -> void:
	if _attack_slash != null:
		# EDGEFLUX traces the arc along local -Z; the character faces +Z.
		_attack_slash.global_transform = Transform3D(Basis(Vector3.UP, yaw + PI), origin)
		_attack_slash.slash()


func take_damage(amount: int) -> void:
	if multiplayer.is_server() and round_active and role == Role.VICTIM and amount > 0:
		health = maxi(0, health - amount)


func take_item_damage(amount: int) -> void:
	if multiplayer.is_server() and (round_active or _peer_id == 0) and amount > 0:
		health = maxi(0, health - amount)


func _update_defeat(delta: float) -> void:
	_dash_left = 0.0
	_update_dash_trail(false, delta)
	velocity.x = 0.0
	velocity.z = 0.0
	velocity.y = -0.1 if is_on_floor() else maxf(velocity.y - FALL_GRAVITY * delta, -MAX_FALL_SPEED)
	move_and_slide()
	_play_animation(&"death")


func _simulate_remote_input(delta: float) -> void:
	_input_time_left = maxf(0.0, _input_time_left - delta)
	var has_input := _input_time_left > 0.0
	var jump_pressed := _remote_jump
	var dash_pressed := _remote_dash
	var input := _remote_input if has_input else Vector2.ZERO
	_update_facing_intent(input, has_input and _remote_attack)
	_remote_jump = false
	_remote_dash = false
	_remote_attack = false
	_simulate_movement(delta, input,
		_remote_running, has_input and jump_pressed, has_input and _remote_jump_held, has_input and dash_pressed)


func _simulate_movement(delta: float, input: Vector2, running: bool, jump_pressed: bool, jump_held: bool, dash_pressed: bool) -> void:
	var grounded := is_on_floor()
	if trap_presses_left > 0:
		_reset_dash()
		_jump_buffer_left = 0.0
		velocity = Vector3.DOWN * (0.1 if grounded else minf(MAX_FALL_SPEED, maxf(0.0, -velocity.y) + FALL_GRAVITY * delta))
		move_and_slide()
		_update_animation(0.0)
		return
	var direction := input.limit_length()
	if grounded:
		_air_jump_available = true
	_jump_buffer_left = JUMP_BUFFER_TIME if jump_pressed else maxf(0.0, _jump_buffer_left - delta)
	if _update_dash(delta, direction, grounded, dash_pressed):
		return
	if _update_jump(delta, grounded, jump_held):
		grounded = false
	_update_planar_velocity(direction, running, grounded, delta)
	var start := global_position
	var motion := Vector3(velocity.x, 0.0, velocity.z) * delta
	if not grounded or not _try_step_up(motion):
		move_and_slide()

	var displacement := global_position - start
	var planar_speed := Vector2(displacement.x, displacement.z).length() / delta
	_update_visual(direction, delta)
	_update_animation(planar_speed)


func _update_dash(delta: float, input: Vector2, grounded: bool, pressed: bool) -> bool:
	if role == Role.HUNTER:
		return false
	_dash_buffer_left = DASH_BUFFER if pressed else maxf(0.0, _dash_buffer_left - delta)
	if _dash_left <= 0.0:
		_dash_recovery_left = maxf(0.0, _dash_recovery_left - delta)
		if grounded:
			_dash_used_in_air = false
		if _dash_buffer_left <= 0.0 or _dash_recovery_left > 0.0 or _dash_used_in_air or _respawn_time_left > 0.0:
			_update_dash_trail(false, delta)
			return false
		var yaw := visual.rotation.y if input.is_zero_approx() else atan2(input.x, input.y)
		visual.rotation.y = yaw
		_dash_direction = Vector3(sin(yaw), 0.0, cos(yaw))
		_dash_left = DASH_DURATION
		_dash_used_in_air = true
		_dash_buffer_left = 0.0
		_coyote_left = 0.0
		_play_animation(&"run")

	_update_dash_trail(true, delta)
	# Ограничиваем последний тик остатком времени, чтобы длина рывка не зависела от FPS.
	var motion := _dash_direction * DASH_SPEED * minf(delta, _dash_left)
	velocity = motion / delta
	velocity.y = -0.1 if grounded else 0.0
	var blocked := false
	if not grounded or not _try_step_up(motion):
		move_and_slide()
		for i in get_slide_collision_count():
			var normal := get_slide_collision(i).get_normal()
			if normal.dot(up_direction) < cos(floor_max_angle) and normal.dot(_dash_direction) < -0.45:
				blocked = true
				break
	_dash_left = maxf(0.0, _dash_left - delta)
	if blocked or is_zero_approx(_dash_left):
		_dash_left = 0.0
		_dash_recovery_left = DASH_RECOVERY
		velocity = Vector3.ZERO
		_update_dash_trail(false, delta)
	return true


func _update_planar_velocity(input: Vector2, running: bool, grounded: bool, delta: float) -> void:
	# Сглаживаем только модуль скорости. Направление всегда задаёт игрок.
	if input.is_zero_approx():
		velocity.x = 0.0
		velocity.z = 0.0
		return
	var current_speed := Vector2(velocity.x, velocity.z).length()
	var run_speed := HUNTER_RUN_SPEED if role == Role.HUNTER else RUN_SPEED
	var target_speed := input.length() * (run_speed if running else WALK_SPEED)
	var rate := GROUND_ACCEL if grounded else AIR_ACCEL
	if target_speed < current_speed:
		rate = SPEED_BRAKE
	var planar := input.normalized() * move_toward(current_speed, target_speed, rate * delta)
	velocity.x = planar.x
	velocity.z = planar.y


func _update_respawn(delta: float) -> void:
	if _respawn_time_left <= 0.0:
		# Общая плоскость под картой, независимо от участка или направления падения.
		if global_position.y < FALL_OUT_Y:
			_respawn_time_left = RESPAWN_DELAY
		return
	_respawn_time_left -= delta
	if _respawn_time_left > 0.0 and not is_zero_approx(_respawn_time_left):
		return
	_reset_at_spawn()


func reset_round(active: bool) -> void:
	round_active = active
	health = MAX_HEALTH
	dollars = 0
	visual.rotation.y = 0.0
	_facing_yaw = 0.0
	_input_time_left = 0.0
	_reset_at_spawn()


func debug_restore(respawn: bool) -> void:
	if not OS.is_debug_build() or not multiplayer.is_server():
		return
	health = MAX_HEALTH
	if respawn:
		_reset_at_spawn()


func _reset_at_spawn() -> void:
	trap_presses_left = 0
	_respawn_time_left = 0.0
	position = _spawn_position
	net_position = position
	velocity = Vector3.ZERO
	_coyote_left = 0.0
	_jump_buffer_left = 0.0
	_air_jump_available = false
	_remote_jump = false
	_remote_attack = false
	_attack_queued = false
	_attack_cooldown = 0.0
	_reset_dash()
	_play_animation(&"idle")
	reset_physics_interpolation()


func _reset_dash() -> void:
	_remote_dash = false
	_dash_left = 0.0
	_dash_recovery_left = 0.0
	_dash_buffer_left = 0.0
	_dash_used_in_air = false
	_update_dash_trail(false, 0.0)


func _update_jump(delta: float, grounded: bool, held: bool) -> bool:
	_coyote_left = COYOTE_TIME if grounded else maxf(0.0, _coyote_left - delta)
	var ground_jump := _coyote_left > 0.0
	if _jump_buffer_left > 0.0 and (ground_jump or _air_jump_available) and _respawn_time_left <= 0.0:
		_coyote_left = 0.0
		_jump_buffer_left = 0.0
		if ground_jump:
			velocity.y = JUMP_VELOCITY if held else JUMP_RELEASE_SPEED
		else:
			_air_jump_available = false
			# Заменяем скорость падения новым импульсом; скорость первого прыжка не складывается с ним.
			velocity.y = AIR_JUMP_VELOCITY
			var origin := global_position + up_direction * 0.15
			if _peer_id == 0:
				_play_air_jump_fx(origin)
			else:
				_play_air_jump_fx.rpc(origin)
		return true
	if grounded:
		velocity.y = -0.1  # прижать к полу перед move_and_slide
	else:
		if velocity.y > JUMP_RELEASE_SPEED and not held:
			velocity.y = JUMP_RELEASE_SPEED
		var gravity := RISE_GRAVITY if velocity.y > 0.0 else FALL_GRAVITY
		velocity.y = maxf(velocity.y - gravity * delta, -MAX_FALL_SPEED)
	return false


@rpc("authority", "call_local", "unreliable")
func _play_air_jump_fx(origin: Vector3) -> void:
	_air_jump_fx.global_position = origin
	_air_jump_fx.restart()
	_air_jump_fx.emitting = true


func accepts_gameplay_input() -> bool:
	return not gameplay_input_locked and get_viewport().gui_get_focus_owner() == null


func read_move_input() -> Vector2:
	if _simulated_input:
		return _simulated_dir
	if not accepts_gameplay_input():
		return Vector2.ZERO
	var input := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var camera := get_viewport().get_camera_3d()
	if camera == null or input.is_zero_approx():
		return input
	# На сервер уходит уже мировое направление, одинаковое для шага, рывка и удара.
	var axes := camera.global_basis
	var right := Vector2(axes.x.x, axes.x.z).normalized()
	var down := Vector2(axes.z.x, axes.z.z).normalized()
	return right * input.x + down * input.y


func read_run_input() -> bool:
	return _simulated_run if _simulated_input else Input.is_action_pressed("run")


func read_jump_input() -> bool:
	return accepts_gameplay_input() and Input.is_action_just_pressed("jump")


func read_jump_held() -> bool:
	return accepts_gameplay_input() and Input.is_action_pressed("jump")


func read_dash_input() -> bool:
	return role == Role.VICTIM and accepts_gameplay_input() and Input.is_action_just_pressed("dash")


func read_attack_input() -> bool:
	return role == Role.HUNTER and accepts_gameplay_input() and Input.is_action_just_pressed("attack")


func read_build_input() -> bool:
	return accepts_gameplay_input() and Input.is_action_just_pressed("build")


func read_upgrade_input() -> bool:
	return role == Role.VICTIM and accepts_gameplay_input() and Input.is_action_just_pressed("upgrade")


func receive_input(input: Vector2, running: bool, jump_sequence: int, jump_held: bool, dash_sequence: int, attack_sequence: int) -> void:
	_remote_input = input
	_remote_running = running
	_remote_jump_held = jump_held
	_input_time_left = REMOTE_INPUT_TIMEOUT
	if jump_sequence > _last_jump_sequence:
		_last_jump_sequence = jump_sequence
		_remote_jump = true
	if dash_sequence > _last_dash_sequence:
		_last_dash_sequence = dash_sequence
		_remote_dash = true
	if attack_sequence > _last_attack_sequence:
		_last_attack_sequence = attack_sequence
		_remote_attack = true


func _apply_network_state(delta: float) -> void:
	var rate := LOCAL_REPLICA_RATE if _peer_id == multiplayer.get_unique_id() else REMOTE_REPLICA_RATE
	var weight := 1.0 - exp(-rate * delta)
	_update_dash_trail(net_dashing, delta)
	if position.distance_squared_to(net_position) > 16.0:
		position = net_position
		reset_physics_interpolation()
	else:
		position = position.lerp(net_position, weight)
	visual.rotation.y = lerp_angle(visual.rotation.y, net_yaw, weight)
	_play_animation(net_animation)


func _update_dash_trail(active: bool, delta: float) -> void:
	if _dash_trail != null:
		_dash_trail.sample(active and role == Role.VICTIM, delta)


## Порог требует свободного пути вверх и вперёд и опоры в точке приземления.
## Применяем смещение один раз вместо повторного move_and_slide() в том же тике.
func _try_step_up(motion: Vector3) -> bool:
	if motion.is_zero_approx() or not test_move(global_transform, motion, _step_hit):
		return false
	if _step_hit.get_normal().dot(up_direction) >= cos(floor_max_angle):
		return false
	var rise := up_direction * STEP_HEIGHT
	if test_move(global_transform, rise):
		return false
	var raised := global_transform.translated(rise)
	if test_move(raised, motion):
		return false
	var above_step := raised.translated(motion)
	var down := -up_direction * (STEP_HEIGHT + STEP_PROBE_DEPTH)
	if not test_move(above_step, down, _step_hit):
		return false
	if _step_hit.get_normal().dot(up_direction) < cos(floor_max_angle):
		return false
	var landing := above_step.origin + _step_hit.get_travel()
	if (landing - global_position).dot(up_direction) < STEP_MIN_RISE:
		return false
	global_position = landing
	velocity.y = 0.0
	return true


## Программное управление вводом (для автотестов/скриншотов).
func simulate_input(dir: Vector2, run := false) -> void:
	_simulated_input = true
	_simulated_dir = dir
	_simulated_run = run


func _update_visual(input: Vector2, delta: float) -> void:
	if input.is_zero_approx():
		return
	var target_yaw := atan2(input.x, input.y)
	visual.rotation.y = rotate_toward(visual.rotation.y, target_yaw, TURN_RATE * delta)


func _update_animation(planar_speed: float) -> void:
	if _anim_player == null:
		return
	var state: StringName = &"idle"
	if not is_on_floor():
		state = &"jump"
	elif planar_speed > LOCOMOTION_MIN_SPEED:
		state = &"run" if planar_speed > (WALK_SPEED + RUN_SPEED) * 0.5 else &"walk"
	_play_animation(state)


func _play_animation(state: StringName) -> void:
	if state == _current_state:
		return
	if not _anim_player.has_animation(state):
		return
	_current_state = state
	_anim_player.play(state, ANIM_BLEND_TIME)


## --- Setup ---------------------------------------------------------------

func _setup_model() -> void:
	_model = MODEL_SCENE.instantiate() as Node3D
	# Модель Kenney выше игрового ростового тела — подгоняем масштаб.
	_model.scale = Vector3.ONE * MODEL_SCALE
	visual.add_child(_model)

	_skeleton = _find_typed(_model, Skeleton3D) as Skeleton3D
	_anim_player = AnimationPlayer.new()
	_anim_player.name = "AnimPlayer"
	_model.add_child(_anim_player)
	# Пути к костям одинаковы у всех экземпляров модели; треки собираются один раз.
	if _shared_animations == null:
		_shared_animations = AnimationLibrary.new()
		for path in _anim_files():
			_merge_animations(load(path), _shared_animations, _skeleton, _model)
	_anim_player.add_animation_library("", _shared_animations)

	if _anim_player.has_animation(&"idle"):
		_anim_player.play(&"idle")
		_current_state = &"idle"


func _apply_skin(model: Node) -> void:
	_hit_flash_left = 0.0
	_skin_materials.clear()
	_skin_colors.clear()
	var hunter := role == Role.HUNTER
	for mi in _find_mesh_instances(model):
		for s in mi.mesh.get_surface_count():
			var base := mi.mesh.surface_get_material(s) as StandardMaterial3D
			var mat: StandardMaterial3D = base.duplicate() if base else StandardMaterial3D.new()
			mat.albedo_texture = HUNTER_SKIN if hunter else SKIN_TEXTURE
			if hunter:
				mat.albedo_color = HUNTER_TINT
				mat.emission_enabled = true
				mat.emission = Color(0.24, 0.015, 0.01)
				mat.emission_energy_multiplier = 0.4
			mi.set_surface_override_material(s, mat)
			if not hunter:
				_skin_materials.append(mat)
				_skin_colors.append(mat.albedo_color)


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
		# Анимации передвижения повторяются, а смерть проигрывается один раз.
		if mapped != &"death":
			anim.loop_mode = Animation.LOOP_LINEAR
		_retarget_tracks(anim, skeleton, model_root, src_player)
		lib.add_animation(mapped, anim)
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
