extends Node

signal local_player_changed(player: CharacterBody3D)

const PLAYER_SCENE := preload("res://scenes/player.tscn")
const PORT := 7000
const MAX_PLAYERS := 4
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
@onready var _status: Label = $Interface/Panel/Bar/Status

var local_player: CharacterBody3D
var _slots := {}
var _network_peer: ENetMultiplayerPeer
var _connection_time := 0.0
var _jump_sequence := 0
var _dash_sequence := 0


func _ready() -> void:
	_spawner.spawn_function = _make_player
	_spawner.spawned.connect(_on_player_spawned)
	_host_button.pressed.connect(host)
	_join_button.pressed.connect(func() -> void: join(_address.text))
	_address.text_submitted.connect(join)
	_leave_button.pressed.connect(leave)
	multiplayer.peer_connected.connect(_spawn_peer)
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


func host() -> void:
	if _network_peer != null:
		return
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(PORT, MAX_PLAYERS - 1) != OK:
		_status.text = "Не удалось открыть UDP-порт %d" % PORT
		return
	_start_network(peer)
	_spawn_peer(1)
	var addresses := Array(IP.get_local_addresses())
	var ipv4 := addresses.filter(func(address: String) -> bool:
		return address.is_valid_ip_address() and ":" not in address and not address.begins_with("127.")
	)
	_status.text = "Хост • %s • UDP %d" % [", ".join(ipv4) if not ipv4.is_empty() else "127.0.0.1", PORT]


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
	_slots.clear()
	_clear_players()
	var player := _make_player([0, 0])
	_players.add_child(player)
	_set_local_player(player)
	_set_buttons(false)
	_status.text = message


func _clear_players() -> void:
	_set_local_player(null)
	for player in _players.get_children():
		_players.remove_child(player)
		player.queue_free()


func _set_buttons(online: bool) -> void:
	_address.release_focus()
	_address.editable = not online
	_host_button.disabled = online
	_join_button.disabled = online
	_leave_button.disabled = not online


func _make_player(data: Array) -> CharacterBody3D:
	var player := PLAYER_SCENE.instantiate() as CharacterBody3D
	var peer_id: int = data[0]
	player.name = str(peer_id)
	player.position = _level.get_spawn_point() + SPAWN_OFFSETS[data[1]]
	player.configure_network(peer_id)
	return player


func _spawn_peer(peer_id: int) -> void:
	if _network_peer == null or not multiplayer.is_server() or _slots.has(peer_id):
		return
	for slot in MAX_PLAYERS:
		if slot not in _slots.values():
			_slots[peer_id] = slot
			var player := _spawner.spawn([peer_id, slot]) as CharacterBody3D
			if peer_id == 1:
				_set_local_player(player)
			return


func _remove_peer(peer_id: int) -> void:
	if not _slots.erase(peer_id):
		return
	var player := _players.get_node_or_null(str(peer_id))
	if player != null:
		player.queue_free()


func _on_connected() -> void:
	_status.text = "Подключено • %s" % _address.text.strip_edges()


func _on_player_spawned(player: Node) -> void:
	if player.name == str(multiplayer.get_unique_id()):
		_connection_time = 0.0
		_set_local_player(player as CharacterBody3D)


func _set_local_player(player: CharacterBody3D) -> void:
	local_player = player
	local_player_changed.emit(player)


func _process(delta: float) -> void:
	if _connection_time > 0.0:
		_connection_time -= delta
		if _connection_time <= 0.0:
			_go_offline("Хост не ответил")


func _physics_process(_delta: float) -> void:
	if local_player == null or _network_peer == null or multiplayer.is_server():
		return
	var input: Vector2 = local_player.read_move_input()
	var running: bool = local_player.read_run_input()
	if local_player.read_jump_input():
		_jump_sequence += 1
	if local_player.read_dash_input():
		_dash_sequence += 1
	_submit_input.rpc_id(1, input, running, _jump_sequence, local_player.read_jump_held(), _dash_sequence, local_player.get_head_yaw())


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _submit_input(input: Vector2, running: bool, jump_sequence: int, jump_held: bool, dash_sequence: int, head_yaw: float) -> void:
	if not multiplayer.is_server() or not input.is_finite() or not is_finite(head_yaw):
		return
	var peer_id := multiplayer.get_remote_sender_id()
	var player := _players.get_node_or_null(str(peer_id))
	if player != null:
		player.receive_input(input.limit_length(), running, jump_sequence, jump_held, dash_sequence, head_yaw)
