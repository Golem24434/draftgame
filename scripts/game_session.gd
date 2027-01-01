extends Node

signal local_player_changed(player: CharacterBody3D)

const PLAYER_SCENE := preload("res://scenes/player.tscn")
const Player := preload("res://scripts/player.gd")
const PORT := 7000
const MAX_PLAYERS := 4
const MIN_PLAYERS := 2
const JOIN_SETTLE_TIME := 0.55
const JOIN_SETTLE_TICKS := 8
const SPAWN_OFFSETS := [
	Vector3(-4.0, 0.2, -4.0),
	Vector3(-2.5, 0.2, -5.2),
	Vector3(-5.5, 0.2, -5.2),
	Vector3(-4.0, 0.2, -6.4),
]

@onready var _players := $"../Players"
@onready var _level := $"../Level"
@onready var _spawner: MultiplayerSpawner = $PlayerSpawner
@onready var _address: LineEdit = $Interface/Panel/Bar/Address
@onready var _host_button: Button = $Interface/Panel/Bar/Host
@onready var _join_button: Button = $Interface/Panel/Bar/Join
@onready var _leave_button: Button = $Interface/Panel/Bar/Leave
@onready var _start_button: Button = $Interface/Panel/Bar/Start
@onready var _status: Label = $Interface/Panel/Bar/Status
@onready var _role_panel: PanelContainer = $Interface/RolePanel
@onready var _role_label: Label = $Interface/RolePanel/Info/Role
@onready var _role_picker: OptionButton = $Interface/RolePanel/Info/ClassPicker
@onready var _health_bar: ProgressBar = $Interface/RolePanel/Info/Health
@onready var _attack_hint: Label = $Interface/RolePanel/Info/Attack
@onready var _join_overlay: Control = $Interface/JoinOverlay
@onready var _join_title: Label = $Interface/JoinOverlay/Center/Card/Content/Title
@onready var _join_progress: ProgressBar = $Interface/JoinOverlay/Center/Card/Content/Progress

var local_player: CharacterBody3D
var _slots := {}
var _network_peer: ENetMultiplayerPeer
var _connection_time := 0.0
var _jump_sequence := 0
var _dash_sequence := 0
var _attack_sequence := 0
var _joining := false
var _join_settle_left := JOIN_SETTLE_TIME
var _join_ticks := 0
var _join_fade: Tween
var _match_running := false
var _lobby_count := 0
var _host_endpoint := ""


func _ready() -> void:
	_spawner.spawn_function = _make_player
	_spawner.spawned.connect(_on_player_spawned)
	_host_button.pressed.connect(host)
	_join_button.pressed.connect(func() -> void: join(_address.text))
	_address.text_submitted.connect(join)
	_leave_button.pressed.connect(leave)
	_start_button.pressed.connect(start_match)
	_role_picker.add_item("Жертва", Player.Role.VICTIM)
	_role_picker.add_item("Охотник", Player.Role.HUNTER)
	_role_picker.item_selected.connect(_choose_role)
	_health_bar.max_value = Player.MAX_HEALTH
	multiplayer.peer_connected.connect(_register_peer)
	multiplayer.peer_disconnected.connect(_remove_peer)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func() -> void: _go_offline("Не удалось подключиться"))
	multiplayer.server_disconnected.connect(func() -> void: _go_offline("Хост отключился"))
	var args := OS.get_cmdline_user_args()
	if "--shot" in args:
		$Interface.hide()
	_go_offline("Одиночная игра")
	for arg in args:
		if arg.begins_with("--join="):
			join.call_deferred(arg.trim_prefix("--join="))
			break


func _input(event: InputEvent) -> void:
	if _joining:
		if event.is_action_pressed("ui_cancel"):
			leave()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		var focused := get_viewport().gui_get_focus_owner()
		if focused != null:
			focused.release_focus()
			get_viewport().set_input_as_handled()


func host() -> void:
	if _network_peer != null:
		return
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(PORT, MAX_PLAYERS - 1) != OK:
		_status.text = "Не удалось открыть UDP-порт %d" % PORT
		return
	_start_network(peer)
	var addresses := Array(IP.get_local_addresses())
	var ipv4 := addresses.filter(func(address: String) -> bool:
		return address.is_valid_ip_address() and ":" not in address and not address.begins_with("127.")
	)
	_host_endpoint = "Хост • %s • UDP %d" % [", ".join(ipv4) if not ipv4.is_empty() else "127.0.0.1", PORT]
	_register_peer(1)


func join(address: String) -> void:
	if _network_peer != null:
		return
	address = address.strip_edges()
	if address.is_empty():
		address = "127.0.0.1"
	_address.text = address
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(address, PORT) != OK:
		_status.text = "Не удалось подключиться к %s" % address
		return
	_start_network(peer)
	_connection_time = 8.0
	_joining = true
	_join_settle_left = JOIN_SETTLE_TIME
	_join_ticks = 0
	_join_overlay.modulate.a = 1.0
	_join_title.text = "Подключение к хосту"
	_join_progress.value = 0.0
	_join_overlay.show()
	_status.text = "Подключение к %s…" % address


func leave() -> void:
	_go_offline("Одиночная игра")


func _start_network(peer: ENetMultiplayerPeer) -> void:
	_clear_players()
	_network_peer = peer
	multiplayer.multiplayer_peer = peer
	_set_buttons(true)


func _go_offline(message: String) -> void:
	if _network_peer != null:
		_network_peer.close()
		_network_peer = null
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_connection_time = 0.0
	_jump_sequence = 0
	_dash_sequence = 0
	_attack_sequence = 0
	_joining = false
	if _join_fade != null:
		_join_fade.kill()
		_join_fade = null
	_join_overlay.hide()
	_match_running = false
	_lobby_count = 0
	_slots.clear()
	_clear_players()
	var player := _make_player([0, 0, Player.Role.VICTIM])
	_players.add_child(player)
	_set_local_player(player)
	_set_buttons(false)
	_start_button.hide()
	_status.text = message


func _clear_players() -> void:
	_set_local_player(null)
	for player in _players.get_children():
		_players.remove_child(player)
		player.queue_free()


func _set_buttons(online: bool) -> void:
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null:
		focused.release_focus()
	_address.editable = not online
	_host_button.disabled = online
	_join_button.disabled = online
	_leave_button.disabled = not online


func _make_player(data: Array) -> CharacterBody3D:
	var player := PLAYER_SCENE.instantiate() as CharacterBody3D
	var peer_id: int = data[0]
	player.name = str(peer_id)
	player.position = _level.get_spawn_point() + SPAWN_OFFSETS[data[1]]
	player.configure_network(peer_id, data[2])
	return player


func _register_peer(peer_id: int) -> void:
	if _network_peer == null or not multiplayer.is_server() or _slots.has(peer_id):
		return
	for slot in MAX_PLAYERS:
		if slot not in _slots.values():
			_slots[peer_id] = slot
			var role := Player.Role.HUNTER if peer_id == 1 else Player.Role.VICTIM
			var player := _spawner.spawn([peer_id, slot, role]) as CharacterBody3D
			if peer_id == 1:
				_set_local_player(player)
			_broadcast_lobby()
			return


func start_match() -> void:
	_start_button.release_focus()
	if _network_peer == null or not multiplayer.is_server() or _match_running or _slots.size() < MIN_PLAYERS:
		return
	if _count_hunters() != 1:
		return
	_match_running = true
	_network_peer.refuse_new_connections = true
	for player in _players.get_children():
		player.reset_round(true)
	_broadcast_lobby()


func _remove_peer(peer_id: int) -> void:
	if not _slots.erase(peer_id):
		return
	var player := _players.get_node_or_null(str(peer_id))
	if player != null:
		_players.remove_child(player)
		player.queue_free()
	if _match_running and (_slots.size() < MIN_PLAYERS or _count_hunters() != 1):
		_match_running = false
		_network_peer.refuse_new_connections = false
		for remaining in _players.get_children():
			remaining.reset_round(false)
	_broadcast_lobby()


func _choose_role(index: int) -> void:
	if _match_running or not is_instance_valid(local_player):
		return
	var selected := _role_picker.get_item_id(index)
	_role_picker.release_focus()
	if _network_peer == null:
		local_player.role = selected
	elif multiplayer.is_server():
		_set_peer_role(multiplayer.get_unique_id(), selected)
	else:
		_submit_role.rpc_id(1, selected)


@rpc("any_peer", "call_remote", "reliable")
func _submit_role(selected: int) -> void:
	if multiplayer.is_server():
		_set_peer_role(multiplayer.get_remote_sender_id(), selected)


func _set_peer_role(peer_id: int, selected: int) -> void:
	if _match_running or not _slots.has(peer_id) or selected not in [Player.Role.VICTIM, Player.Role.HUNTER]:
		return
	var player := _players.get_node_or_null(str(peer_id))
	if player == null or player.role == selected:
		return
	player.role = selected
	_broadcast_lobby()


func _count_hunters() -> int:
	var hunters := 0
	for player in _players.get_children():
		if player.role == Player.Role.HUNTER:
			hunters += 1
	return hunters


func _broadcast_lobby() -> void:
	var player_count := _slots.size()
	var hunters := _count_hunters()
	_update_lobby(player_count, hunters, _match_running)
	if player_count > 1:
		_receive_lobby.rpc(player_count, hunters, _match_running)


@rpc("authority", "call_remote", "reliable")
func _receive_lobby(player_count: int, hunters: int, started: bool) -> void:
	_update_lobby(player_count, hunters, started)


func _update_lobby(player_count: int, hunters: int, started: bool) -> void:
	_lobby_count = player_count
	_match_running = started
	var hosting := multiplayer.is_server()
	_start_button.visible = hosting and not started and player_count >= MIN_PLAYERS
	_start_button.disabled = hunters != 1
	var state := "Игра началась"
	if not started:
		if player_count < MIN_PLAYERS:
			state = "Ожидание игроков (%d/%d)" % [player_count, MIN_PLAYERS]
		elif hunters != 1:
			state = "Выберите одного охотника • сейчас: %d" % hunters
		else:
			state = "Игроков: %d • %s" % [player_count, "можно начать" if hosting else "ждём старта от хоста"]
	_status.text = "%s • %s" % [state, _host_endpoint] if hosting else state


func _on_connected() -> void:
	if _joining:
		_join_title.text = "Синхронизация игроков"
	if _lobby_count == 0:
		_status.text = "Подключено • загружаем игрока"


func _on_player_spawned(player: Node) -> void:
	if player.name == str(multiplayer.get_unique_id()):
		_set_local_player(player as CharacterBody3D)


func _set_local_player(player: CharacterBody3D) -> void:
	local_player = player
	_role_panel.visible = player != null
	_update_role_hud()
	local_player_changed.emit(player)


func _update_role_hud() -> void:
	if not _role_panel.visible or not is_instance_valid(local_player):
		return
	var victim: bool = local_player.role == Player.Role.VICTIM
	_role_picker.visible = not _match_running
	var role_index := _role_picker.get_item_index(local_player.role)
	if _role_picker.selected != role_index:
		_role_picker.select(role_index)
	_health_bar.visible = victim
	_attack_hint.visible = not victim
	_attack_hint.text = "C — удар" if _match_running else "C — тренировочный удар"
	if victim:
		var health: int = local_player.health
		_health_bar.value = health
		_role_label.text = "Жертва • %d / %d HP" % [health, Player.MAX_HEALTH] if health > 0 else "Жертва • вы выбыли"
	else:
		_role_label.text = "Охотник"


func _process(delta: float) -> void:
	_update_role_hud()
	if _joining and _join_fade == null:
		if is_instance_valid(local_player) and _lobby_count > 0:
			_connection_time = 0.0
			_join_title.text = "Подготовка управления"
			_join_settle_left = maxf(0.0, _join_settle_left - delta)
			_join_progress.value = 0.55 + 0.45 * (1.0 - _join_settle_left / JOIN_SETTLE_TIME)
			if _join_settle_left == 0.0 and _join_ticks >= JOIN_SETTLE_TICKS:
				_join_fade = create_tween()
				_join_fade.tween_property(_join_overlay, "modulate:a", 0.0, 0.22)
				_join_fade.tween_callback(_finish_join)
		else:
			_join_progress.value = move_toward(_join_progress.value, 0.52, delta * 0.4)
	if _connection_time > 0.0:
		_connection_time -= delta
		if _connection_time <= 0.0:
			_go_offline("Хост не ответил")


func _finish_join() -> void:
	_join_overlay.hide()
	_join_fade = null
	_joining = false


func _physics_process(_delta: float) -> void:
	if _joining:
		if is_instance_valid(local_player) and _lobby_count > 0:
			_join_ticks += 1
		return
	if not is_instance_valid(local_player) or _network_peer == null or multiplayer.is_server():
		return
	var input: Vector2 = local_player.read_move_input()
	var running: bool = local_player.read_run_input()
	if local_player.read_jump_input():
		_jump_sequence += 1
	if local_player.read_dash_input():
		_dash_sequence += 1
	if local_player.read_attack_input():
		_attack_sequence += 1
	_submit_input.rpc_id(1, input, running, _jump_sequence, local_player.read_jump_held(), _dash_sequence, _attack_sequence)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _submit_input(input: Vector2, running: bool, jump_sequence: int, jump_held: bool, dash_sequence: int, attack_sequence: int) -> void:
	if not multiplayer.is_server() or not input.is_finite():
		return
	var peer_id := multiplayer.get_remote_sender_id()
	var player := _players.get_node_or_null(str(peer_id))
	if player != null:
		player.receive_input(input.limit_length(), running, jump_sequence, jump_held, dash_sequence, attack_sequence)
