extends Node

signal local_player_changed(player: CharacterBody3D)

const PLAYER_SCENE := preload("res://scenes/player.tscn")
const Player := preload("res://scripts/player.gd")
const HOUSE_SCENE := preload("res://scenes/house.tscn")
const TOWER_SCENE := preload("res://scenes/tower.tscn")
const PORT := 7000
const MAX_PLAYERS := 4
const MIN_PLAYERS := 2
const MAX_HOUSES_PER_VICTIM := 2
const MAX_TOWERS_PER_HUNTER := 1
const JOIN_SETTLE_TIME := 0.55
const JOIN_SETTLE_TICKS := 8
const BUILD_FORWARD_DISTANCE := 3.0
const BUILD_NETWORK_MARGIN := 1.0
const UPGRADE_RANGE := 3.0

@onready var _players := $"../Players"
@onready var _props := $"../Props"
@onready var _level := $"../Level"
@onready var _spawner: MultiplayerSpawner = $PlayerSpawner
@onready var _armory := $Armory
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
@onready var _dollars_label: Label = $Interface/RolePanel/Info/Dollars
@onready var _attack_hint: Label = $Interface/RolePanel/Info/Attack
@onready var _spells_hint: Label = $Interface/RolePanel/Info/Spells
@onready var _debug_menu := $Interface/DebugMenu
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
var _structure_counter := 0
var _build_preview: Node3D
var _build_preview_role := Player.Role.VICTIM
var _build_rotation_steps := 0
var _build_rng := RandomNumberGenerator.new()
var _joining := false
var _join_settle_left := JOIN_SETTLE_TIME
var _join_ticks := 0
var _join_fade: Tween
var _match_running := false
var _lobby_count := 0
var _host_endpoint := ""


func _ready() -> void:
	_debug_menu.setup(self, _players)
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
	elif _debug_menu.handle_input(event):
		get_viewport().set_input_as_handled()
	elif _debug_menu.visible:
		return
	elif _armory.handle_input(event):
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		var focused := get_viewport().gui_get_focus_owner()
		if focused != null:
			focused.release_focus()
			get_viewport().set_input_as_handled()
		elif _build_preview != null:
			_cancel_build_preview()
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
	_reset_props()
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
	_reset_props()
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
	player.position = _level.get_spawn_point(data[1])
	player.configure_network(peer_id, data[2])
	player.house_hit.connect(_on_house_hit)
	player.role_changed.connect(_armory.on_player_role_changed.bind(player))
	return player


func _make_house(data: Array) -> House:
	var house := HOUSE_SCENE.instantiate() as House
	house.position = data[1]
	house.pending_index = data[0]
	house.pending_yaw = data[2]
	house.health = data[4]
	house.set_meta("owner", data[3])
	house.set_meta("index", data[0])
	house.set_meta("yaw", data[2])
	# Корень домика смещён от визуального центра, поэтому запоминаем саму точку установки.
	house.set_meta("anchor", data[1])
	return house


func _update_house_income(delta: float) -> void:
	for prop in _props.get_children():
		var house := prop as House
		if house == null:
			continue
		house.income_time_left -= delta
		if house.income_time_left > 0.000001:
			continue
		house.income_time_left += House.INCOME_INTERVAL
		var owner := _players.get_node_or_null(str(house.get_meta("owner", -1))) as Player
		if owner != null and owner.role == Player.Role.VICTIM:
			_pay_house_income(house, owner)


func debug_collect_house_income(player: Player) -> int:
	if not OS.is_debug_build() or not multiplayer.is_server() or player.role != Player.Role.VICTIM:
		return 0
	var amount := 0
	var owner_id := int(player.name)
	for prop in _props.get_children():
		if prop is House and int(prop.get_meta("owner", -1)) == owner_id:
			prop.income_time_left = House.INCOME_INTERVAL
			amount += _pay_house_income(prop, player)
	return amount


func _pay_house_income(house: House, owner: Player) -> int:
	var amount := house.income_per_payout()
	owner.dollars += amount
	if _network_peer == null:
		house.show_income(amount)
	else:
		_show_house_income.rpc(house.name, amount)
	return amount


func _on_house_hit(house: House, damage: int) -> void:
	damage_structure(house, damage)


func damage_structure(structure: Node3D, damage: int) -> void:
	if not multiplayer.is_server() or not (structure is House or structure is Tower):
		return
	if structure.get_parent() != _props or damage <= 0:
		return
	structure.health -= damage
	if structure.health > 0:
		if _network_peer != null:
			_set_structure_health_remote.rpc(structure.name, structure.health)
		return
	_remove_structure(structure)


## Хост меняет домик хозяина на следующую по размеру модель.
func _try_upgrade_house(player: Node, house: House) -> void:
	if _house_upgrade_distance(house, player) == INF:
		return
	var next := House.next_bigger(house.pending_index)
	var cost := House.upgrade_cost(next)
	if player.dollars < cost:
		return
	var data := [next, house.get_meta("anchor", house.position), float(house.get_meta("yaw", 0.0)), int(player.name), house.health]
	var income_time_left := house.income_time_left
	player.dollars -= cost
	_remove_structure(house)
	_spawn_house(data).income_time_left = income_time_left


func _nearest_upgradeable_house(player: Node) -> House:
	var nearest: House
	var nearest_distance := INF
	for prop in _props.get_children():
		var house := prop as House
		var distance := _house_upgrade_distance(house, player)
		if distance < nearest_distance:
			nearest = house
			nearest_distance = distance
	return nearest


func _house_upgrade_distance(house: House, player: Node) -> float:
	if house == null or house.is_queued_for_deletion() or not is_instance_valid(player):
		return INF
	if player.role != Player.Role.VICTIM or player.health <= 0:
		return INF
	if int(house.get_meta("owner", -1)) != int(player.name) or House.next_bigger(house.pending_index) < 0:
		return INF
	# Проверяем расстояние по земле до точки установки, а не до смещённого корня модели.
	var anchor: Vector3 = house.get_meta("anchor", house.position)
	var offset: Vector3 = _props.to_global(anchor) - player.global_position
	var distance := Vector2(offset.x, offset.z).length()
	if distance > UPGRADE_RANGE and not is_equal_approx(distance, UPGRADE_RANGE):
		return INF
	return distance


## Сбрасывает постройки: хост рассылает удаление, остальные чистят локально.
func _reset_props() -> void:
	_armory.reset()
	_cancel_build_preview()
	for prop in _props.get_children():
		if _network_peer != null and multiplayer.is_server():
			_remove_structure_remote.rpc(prop.name)
		_props.remove_child(prop)
		prop.queue_free()


func _spawn_house(data: Array) -> House:
	_structure_counter += 1
	var house_name := "house_%d" % _structure_counter
	if _network_peer != null:
		_spawn_house_remote.rpc(house_name, data)
	return _add_house_locally(house_name, data)


func _remove_structure(structure: Node3D) -> void:
	if _network_peer != null:
		_remove_structure_remote.rpc(structure.name)
	_props.remove_child(structure)
	structure.queue_free()


func _add_house_locally(house_name: String, data: Array) -> House:
	if _props.get_node_or_null(house_name) != null:
		return null
	var house := _make_house(data)
	house.name = house_name
	_props.add_child(house)
	return house


@rpc("authority", "call_remote", "reliable")
func _spawn_house_remote(house_name: String, data: Array) -> void:
	_add_house_locally(house_name, data)


@rpc("authority", "call_remote", "reliable")
func _set_structure_health_remote(structure_name: String, health: int) -> void:
	var structure := _props.get_node_or_null(NodePath(structure_name))
	if structure is House or structure is Tower:
		structure.health = health


@rpc("authority", "call_local", "reliable")
func _show_house_income(house_name: String, amount: int) -> void:
	var house := _props.get_node_or_null(NodePath(house_name)) as House
	if house != null:
		house.show_income(amount)


@rpc("authority", "call_remote", "reliable")
func _remove_structure_remote(structure_name: String) -> void:
	var node := _props.get_node_or_null(structure_name)
	if node != null:
		node.queue_free()


func _can_build_structure(player: Node) -> bool:
	if not is_instance_valid(player) or player.health <= 0:
		return false
	var builds_tower: bool = player.role == Player.Role.HUNTER
	var limit := MAX_TOWERS_PER_HUNTER if builds_tower else MAX_HOUSES_PER_VICTIM
	return _owned_structure_count(int(player.name), builds_tower) < limit


func _owned_structure_count(owner_id: int, counts_towers: bool) -> int:
	var count := 0
	for prop in _props.get_children():
		if (prop is Tower) == counts_towers and not prop.is_queued_for_deletion() and int(prop.get_meta("owner", -1)) == owner_id:
			count += 1
	return count


func _find_build_ground(player: Node3D, target: Vector3) -> Dictionary:
	var from := Vector3(target.x, player.global_position.y + 1.0, target.z)
	var excluded: Array[RID] = []
	for body in _players.get_children():
		excluded.append((body as CollisionObject3D).get_rid())
	var hit := player.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 4.0, 4294967295, excluded)
	)
	if not hit.is_empty() and _props.is_ancestor_of(hit.collider):
		return {}
	return hit


func _update_build_preview() -> void:
	var pressed: bool = local_player.read_build_input()
	if _build_preview != null and _build_preview_role != local_player.role:
		_cancel_build_preview()
	if _build_preview == null and not pressed:
		return
	if not _can_build_structure(local_player):
		_cancel_build_preview()
		return

	var confirm := _build_preview != null and pressed
	if _build_preview == null:
		_build_preview_role = local_player.role
		_build_rotation_steps = _build_rng.randi_range(0, 3)
		_build_preview = Node3D.new()
		_build_preview.name = "BuildPreview"
		_build_preview.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(_build_preview)
		var rotation_y := _build_rotation_steps * PI * 0.5
		if _build_preview_role == Player.Role.HUNTER:
			var tower := TOWER_SCENE.instantiate() as Tower
			tower.is_preview = true
			tower.rotation.y = rotation_y
			_build_preview.add_child(tower)
		else:
			var house := HOUSE_SCENE.instantiate() as House
			house.is_preview = true
			house.pending_index = House.SMALLEST_INDEX
			house.pending_yaw = rotation_y
			_build_preview.add_child(house)

	var yaw: float = local_player.visual.rotation.y
	var forward := Vector3(sin(yaw), 0.0, cos(yaw))
	var hit := _find_build_ground(local_player, local_player.global_position + forward * BUILD_FORWARD_DISTANCE)
	_build_preview.visible = not hit.is_empty()
	if hit.is_empty():
		return

	var anchor: Vector3 = hit.position
	_build_preview.global_position = anchor
	if confirm:
		_cancel_build_preview()
		if _network_peer == null or multiplayer.is_server():
			_try_place_structure(local_player, anchor, _build_rotation_steps, _build_preview_role)
		else:
			_request_place_structure.rpc_id(1, anchor, _build_rotation_steps, _build_preview_role)


func _cancel_build_preview() -> void:
	if _build_preview != null:
		_build_preview.hide()
		_build_preview.queue_free()
		_build_preview = null


@rpc("any_peer", "call_remote", "reliable")
func _request_place_structure(anchor: Vector3, rotation_steps: int, role: int) -> void:
	if multiplayer.is_server():
		var player := _players.get_node_or_null(str(multiplayer.get_remote_sender_id())) as Node3D
		_try_place_structure(player, anchor, rotation_steps, role)


func _try_place_structure(player: Node3D, anchor: Vector3, rotation_steps: int, role: int) -> void:
	if not _can_build_structure(player) or role != player.role:
		return
	if not anchor.is_finite() or rotation_steps < 0 or rotation_steps > 3:
		return
	# Допуск учитывает разницу между позицией игрока на клиенте и на сервере.
	var offset := anchor - player.global_position
	if Vector2(offset.x, offset.z).length() > BUILD_FORWARD_DISTANCE + BUILD_NETWORK_MARGIN:
		return
	var hit := _find_build_ground(player, anchor)
	if hit.is_empty() or anchor.distance_to(hit.position) > 0.1:
		return

	var position: Vector3 = _props.to_local(hit.position)
	var rotation_y := rotation_steps * PI * 0.5
	var owner_id := int(player.name)
	if role == Player.Role.HUNTER:
		_structure_counter += 1
		var tower_name := "tower_%d" % _structure_counter
		if _network_peer != null:
			_spawn_tower_remote.rpc(tower_name, position, rotation_y, owner_id)
		_spawn_tower_remote(tower_name, position, rotation_y, owner_id)
		return

	var data := [
		House.SMALLEST_INDEX,
		position,
		rotation_y,
		owner_id,
		House.MAX_HEALTH,
	]
	_spawn_house(data)


@rpc("authority", "call_remote", "reliable")
func _spawn_tower_remote(tower_name: String, position: Vector3, rotation_y: float, owner_id: int) -> void:
	if _props.get_node_or_null(tower_name) != null:
		return
	var tower := TOWER_SCENE.instantiate() as Tower
	tower.name = tower_name
	tower.position = position
	tower.rotation.y = rotation_y
	tower.set_meta("owner", owner_id)
	_props.add_child(tower)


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
	_reset_props()
	for player in _players.get_children():
		player.reset_round(true)
	_broadcast_lobby()


func _remove_peer(peer_id: int) -> void:
	if not _slots.erase(peer_id):
		return
	_armory.forget_peer(peer_id)
	var player := _players.get_node_or_null(str(peer_id))
	if player != null:
		_players.remove_child(player)
		player.queue_free()
	if _match_running and (_slots.size() < MIN_PLAYERS or _count_hunters() != 1):
		_match_running = false
		_network_peer.refuse_new_connections = false
		_reset_props()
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
	if started != _match_running:
		_cancel_build_preview()
		_armory.reset()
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
	_debug_menu.close_menu()
	_cancel_build_preview()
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
	_health_bar.visible = true
	_dollars_label.visible = victim
	_dollars_label.text = "Баланс: $%d" % local_player.dollars
	_health_bar.value = local_player.health
	_attack_hint.visible = true
	_spells_hint.visible = not victim
	if _build_preview != null:
		_attack_hint.text = "Q — поставить • Esc — отменить" if _build_preview.visible else "Нет места для постройки • Esc — отменить"
	elif victim:
		var count := _owned_structure_count(int(local_player.name), false)
		_attack_hint.text = "Домики: %d/%d • Q — строить • E — улучшить" % [count, MAX_HOUSES_PER_VICTIM]
	else:
		_attack_hint.text = "Q — построить башню • C — удар"
	if victim:
		var health: int = local_player.health
		_role_label.text = "Жертва • %d / %d HP" % [health, Player.MAX_HEALTH] if health > 0 else "Жертва • вы выбыли"
	else:
		_role_label.text = "Охотник • %d / %d HP" % [local_player.health, Player.MAX_HEALTH] if local_player.health > 0 else "Охотник • вы выбыли"
		var magic: HunterMagic = local_player.hunter_magic
		var fire := magic.cooldown_left(HunterMagic.Spell.FIRE_PILLAR)
		var frost := magic.cooldown_left(HunterMagic.Spell.FROST_WAVE)
		_spells_hint.text = "R — Огненный столб%s\nT — Ледяная волна%s" % [
			" (%d с)" % ceili(fire) if fire > 0.0 else "",
			" (%d с)" % ceili(frost) if frost > 0.0 else "",
		]


func _process(delta: float) -> void:
	_update_role_hud()
	var upgrade_target := _nearest_upgradeable_house(local_player)
	for prop in _props.get_children():
		var house := prop as House
		if house == null:
			continue
		if house != upgrade_target:
			house.set_upgrade_hint("")
			continue
		var cost := House.upgrade_cost(House.next_bigger(house.pending_index))
		var missing: int = cost - local_player.dollars
		var hint := "E — улучшить за $%d" % cost
		if missing > 0:
			hint = "Цена $%d • не хватает $%d" % [cost, missing]
		house.set_upgrade_hint(hint)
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


func _physics_process(delta: float) -> void:
	if _joining:
		if is_instance_valid(local_player) and _lobby_count > 0:
			_join_ticks += 1
		return
	if is_instance_valid(local_player):
		_update_build_preview()
		_read_hunter_spells()
		if local_player.read_upgrade_input():
			var house := _nearest_upgradeable_house(local_player)
			if house != null:
				if multiplayer.is_server():
					_try_upgrade_house(local_player, house)
				else:
					_request_house_upgrade.rpc_id(1, house.name)
	# Оффлайн и хост читают локальный ввод напрямую; клиенты шлют его серверу ниже.
	if _network_peer == null or multiplayer.is_server():
		_update_house_income(delta)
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


func _read_hunter_spells() -> void:
	if not local_player.can_cast_hunter_spell() or not local_player.accepts_gameplay_input():
		return
	var spell: int
	if Input.is_action_just_pressed("hunter_fire_pillar"):
		spell = HunterMagic.Spell.FIRE_PILLAR
	elif Input.is_action_just_pressed("hunter_frost_wave"):
		spell = HunterMagic.Spell.FROST_WAVE
	else:
		return
	if multiplayer.is_server():
		local_player.hunter_magic.queue_spell(spell)
	else:
		_request_hunter_spell.rpc_id(1, spell)


@rpc("any_peer", "call_remote", "reliable")
func _request_hunter_spell(spell: int) -> void:
	if multiplayer.is_server():
		var player := _players.get_node_or_null(str(multiplayer.get_remote_sender_id())) as Player
		if player != null:
			player.hunter_magic.queue_spell(spell)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _submit_input(input: Vector2, running: bool, jump_sequence: int, jump_held: bool, dash_sequence: int, attack_sequence: int) -> void:
	if not multiplayer.is_server() or not input.is_finite():
		return
	var peer_id := multiplayer.get_remote_sender_id()
	var player := _players.get_node_or_null(str(peer_id))
	if player != null:
		player.receive_input(input.limit_length(), running, jump_sequence, jump_held, dash_sequence, attack_sequence)


@rpc("any_peer", "call_remote", "reliable")
func _request_house_upgrade(house_name: StringName) -> void:
	if multiplayer.is_server():
		var player := _players.get_node_or_null(str(multiplayer.get_remote_sender_id()))
		var house := _props.get_node_or_null(NodePath(house_name)) as House
		if house != null and house.get_parent() == _props:
			_try_upgrade_house(player, house)
