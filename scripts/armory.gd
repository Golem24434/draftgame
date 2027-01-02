extends Node
## Хост хранит запасы, проверяет покупки и обрабатывает установленные предметы.

const Catalog := preload("res://scripts/item_catalog.gd")
const Device := preload("res://scripts/arena_device.gd")
const HUD := preload("res://scripts/armory_hud.gd")
const Player := preload("res://scripts/player.gd")
const BLAST_RADIUS := 3.0
const C4_DAMAGE := 30
const TRIGGER_RADIUS := 0.72
const MAX_DEVICES := 48

@onready var _session := get_parent()
@onready var _players := $"../../Players"
@onready var _props := $"../../Props"
var _hud: HUD
var _devices: Node3D
var _inventories := {}
var _captures := {}
var _pending: Array[Vector3i] = []
var _serial := 0
var _local_kinds := PackedInt32Array()
var _local_counts := PackedInt32Array()


func _ready() -> void:
	_local_kinds.resize(Catalog.SLOT_COUNT)
	_local_counts.resize(Catalog.SLOT_COUNT)
	_devices = Node3D.new()
	_devices.name = "Devices"
	add_child(_devices)
	_hud = HUD.new()
	get_node("../Interface").add_child(_hud)
	get_node("../Interface").move_child(_hud, get_node("../Interface/JoinOverlay").get_index())
	_hud.buy_requested.connect(_buy_local)
	_hud.hide()


func reset() -> void:
	for player in _captures:
		if is_instance_valid(player):
			player.trap_presses_left = 0
	_captures.clear()
	_pending.clear()
	_inventories.clear()
	for device in _devices.get_children():
		_devices.remove_child(device)
		device.queue_free()
	_clear_local_inventory()


func forget_peer(peer: int) -> void:
	_inventories.erase(peer)


func on_player_role_changed(player: Player) -> void:
	if player.role == Player.Role.VICTIM:
		return
	if multiplayer.is_server():
		forget_peer(int(player.name))
	if player == _session.local_player:
		_clear_local_inventory()


func _clear_local_inventory() -> void:
	_local_kinds.fill(0)
	_local_counts.fill(0)
	_hud.set_shop_open(false)


func handle_input(event: InputEvent) -> bool:
	var key := event as InputEventKey
	var player = _session.local_player
	if key == null or not key.pressed or key.echo or not is_instance_valid(player) or player.health <= 0:
		return false
	var code := key.physical_keycode if key.physical_keycode != 0 else key.keycode
	if code == KEY_ESCAPE and _hud.shop_open():
		_hud.set_shop_open(false)
		return true
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return false
	if code == KEY_L and player.trap_presses_left > 0:
		if multiplayer.is_server():
			_escape(player)
		else:
			_escape_remote.rpc_id(1)
		return true
	if player.role != Player.Role.VICTIM:
		return false
	if code == KEY_B:
		_hud.set_shop_open(not _hud.shop_open())
		return true
	if code >= KEY_1 and code <= KEY_9:
		var slot := code - KEY_1
		var kind := _local_kinds[slot]
		if kind != Catalog.Item.EMPTY:
			_hud.set_shop_open(false)
			if multiplayer.is_server():
				_queue_use(int(player.name), slot, kind)
			else:
				_use_remote.rpc_id(1, slot, kind)
		return true
	return false


func _process(_delta: float) -> void:
	var player = _session.local_player
	var show_hud: bool = _is_living_victim(player) and not _session._joining
	_hud.visible = show_hud
	if show_hud:
		_hud.refresh(player.dollars, _local_kinds, _local_counts, _allowed(player))
	else:
		_hud.set_shop_open(false)


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	for request in _pending:
		_try_use(_player(request.x), request.y, request.z)
	_pending.clear()
	_update_captures(delta)
	for device: Device in _devices.get_children():
		if device.kind == Catalog.Item.C4:
			if device.age >= Catalog.FUSE:
				_blast(device)
			continue
		if device.age < 0.35:
			continue
		for player in _players.get_children():
			if int(player.name) == device.owner_id or player.health <= 0 or player.trap_presses_left > 0:
				continue
			var offset: Vector3 = player.global_position - device.global_position
			if absf(offset.y) > 0.52 or Vector2(offset.x, offset.z).length() > TRIGGER_RADIUS:
				continue
			if device.kind == Catalog.Item.MINE:
				player.take_item_damage(40)
			else:
				player.trap_presses_left = Catalog.TRAP_PRESSES
				_captures[player] = Catalog.TRAP_INTERVAL
			_remove_device(device)
			break


func _allowed(player) -> bool:
	return _is_living_victim(player) and (_session._network_peer == null or _session._match_running)


func _is_living_victim(player) -> bool:
	return is_instance_valid(player) and player.role == Player.Role.VICTIM and player.health > 0


func _player(peer: int) -> CharacterBody3D:
	return _players.get_node_or_null(str(peer)) as CharacterBody3D


func _buy_local(kind: int) -> void:
	if not _allowed(_session.local_player):
		return
	if multiplayer.is_server():
		_try_buy(_session.local_player, kind)
	else:
		_buy_remote.rpc_id(1, kind)


@rpc("any_peer", "call_remote", "reliable")
func _buy_remote(kind: int) -> void:
	if multiplayer.is_server():
		_try_buy(_player(multiplayer.get_remote_sender_id()), kind)


func _inventory(peer: int) -> Dictionary:
	if not _inventories.has(peer):
		var kinds := PackedInt32Array()
		var counts := PackedInt32Array()
		kinds.resize(Catalog.SLOT_COUNT)
		counts.resize(Catalog.SLOT_COUNT)
		_inventories[peer] = {"kinds": kinds, "counts": counts}
	return _inventories[peer]


func _try_buy(player, kind: int) -> void:
	if not _allowed(player) or not Catalog.ITEMS.has(kind):
		return
	var item: Dictionary = Catalog.ITEMS[kind]
	var peer := int(player.name)
	var inventory := _inventory(peer)
	var kinds: PackedInt32Array = inventory.kinds
	var counts: PackedInt32Array = inventory.counts
	var slot := -1
	var empty := -1
	for i in Catalog.SLOT_COUNT:
		if kinds[i] == kind and counts[i] < Catalog.STACK_LIMIT:
			slot = i
			break
		if empty < 0 and kinds[i] == Catalog.Item.EMPTY:
			empty = i
	if slot < 0:
		slot = empty
	if player.dollars < int(item.price) or slot < 0:
		return
	player.dollars -= int(item.price)
	kinds[slot] = kind
	counts[slot] += 1
	_save_inventory(peer, kinds, counts, "%s → ячейка %d" % [item.name, slot + 1])


func _save_inventory(peer: int, kinds: PackedInt32Array, counts: PackedInt32Array, text := "") -> void:
	_inventories[peer] = {"kinds": kinds, "counts": counts}
	if peer == 0 or peer == multiplayer.get_unique_id():
		_receive_inventory(kinds, counts, text)
	else:
		_receive_inventory.rpc_id(peer, kinds, counts, text)


@rpc("authority", "call_remote", "reliable")
func _receive_inventory(kinds: PackedInt32Array, counts: PackedInt32Array, text: String) -> void:
	if not _is_living_victim(_session.local_player):
		return
	_local_kinds = kinds
	_local_counts = counts
	if not text.is_empty():
		_hud.feedback(text)


@rpc("any_peer", "call_remote", "reliable")
func _use_remote(slot: int, kind: int) -> void:
	if multiplayer.is_server():
		_queue_use(multiplayer.get_remote_sender_id(), slot, kind)


func _queue_use(peer: int, slot: int, kind: int) -> void:
	if slot >= 0 and slot < Catalog.SLOT_COUNT and Catalog.ITEMS.has(kind) and _pending.size() < 32 and _allowed(_player(peer)):
		_pending.append(Vector3i(peer, slot, kind))


func _try_use(player, slot: int, expected_kind: int) -> void:
	if not _allowed(player) or player.trap_presses_left > 0 or not player.is_on_floor() or _devices.get_child_count() >= MAX_DEVICES:
		return
	var peer := int(player.name)
	var inventory := _inventory(peer)
	var kinds: PackedInt32Array = inventory.kinds
	var counts: PackedInt32Array = inventory.counts
	if kinds[slot] != expected_kind or counts[slot] <= 0:
		return
	var yaw: float = player.visual.rotation.y
	var forward := Vector3(sin(yaw), 0.0, cos(yaw))
	var start: Vector3 = player.global_position + Vector3.UP * 0.42
	var target := start + forward * 0.95
	var excluded: Array[RID] = [player.get_rid()]
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	if not space.intersect_ray(PhysicsRayQueryParameters3D.create(start, target, 1, excluded)).is_empty():
		return
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(target, target - Vector3.UP * 0.95, 1, excluded))
	if hit.is_empty() or hit.normal.y < 0.75 or hit.collider is CharacterBody3D:
		return
	var position: Vector3 = hit.position
	for device in _devices.get_children():
		if device.global_position.distance_squared_to(position) < 0.49:
			return
	counts[slot] -= 1
	if counts[slot] == 0:
		kinds[slot] = Catalog.Item.EMPTY
	_save_inventory(peer, kinds, counts)
	_serial += 1
	if _session._network_peer == null:
		_spawn_device(_serial, expected_kind, peer, position)
	else:
		_spawn_device.rpc(_serial, expected_kind, peer, position)


@rpc("authority", "call_local", "reliable")
func _spawn_device(id: int, kind: int, owner: int, position: Vector3) -> void:
	var device := Device.new()
	device.name = "Device%d" % id
	device.kind = kind
	device.owner_id = owner
	device.position = _devices.to_local(position)
	_devices.add_child(device)


func _blast(device: Device) -> void:
	var center := device.global_position
	var radius_sq := BLAST_RADIUS * BLAST_RADIUS
	for player in _players.get_children():
		if center.distance_squared_to(player.global_position) <= radius_sq:
			player.take_item_damage(C4_DAMAGE)
	for prop in _props.get_children():
		if prop is House or prop is Tower:
			var bounds: AABB = prop.world_bounds
			if center.distance_squared_to(center.clamp(bounds.position, bounds.end)) <= radius_sq:
				_session.damage_structure(prop, C4_DAMAGE)
	_remove_device(device)


func _remove_device(device: Device) -> void:
	if _session._network_peer == null:
		_device_spent(device.name)
	else:
		_device_spent.rpc(device.name)


@rpc("authority", "call_local", "reliable")
func _device_spent(device_name: StringName) -> void:
	var device := _devices.get_node_or_null(NodePath(device_name)) as Device
	if device == null:
		return
	var pulse := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radial_segments = 16
	sphere.rings = 8
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var tint: Color = Catalog.ITEMS[device.kind].color
	tint.a = 0.32
	material.albedo_color = tint
	pulse.mesh = sphere
	pulse.material_override = material
	pulse.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pulse.position = device.position + Vector3.UP * 0.18
	pulse.scale = Vector3.ONE * 0.3
	_devices.remove_child(device)
	device.queue_free()
	# Эффект вне контейнера устройств, чтобы не участвовать в серверных проверках.
	add_child(pulse)
	var tween := pulse.create_tween().set_parallel()
	tween.tween_property(pulse, "scale", Vector3.ONE * (BLAST_RADIUS * 2.0 if device.kind == Catalog.Item.C4 else 1.8), 0.26)
	tween.tween_property(material, "albedo_color:a", 0.0, 0.26)
	tween.chain().tween_callback(pulse.queue_free)


func _update_captures(delta: float) -> void:
	for player in _captures.keys():
		if not is_instance_valid(player) or player.health <= 0 or player.trap_presses_left <= 0:
			_captures.erase(player)
			continue
		var time: float = _captures[player] - delta
		if time <= 0.00001:
			player.take_item_damage(10)
			time += Catalog.TRAP_INTERVAL
			if player.health <= 0:
				player.trap_presses_left = 0
		_captures[player] = time


@rpc("any_peer", "call_remote", "reliable")
func _escape_remote() -> void:
	if multiplayer.is_server():
		_escape(_player(multiplayer.get_remote_sender_id()))


func _escape(player: CharacterBody3D) -> void:
	if not _captures.has(player) or player.trap_presses_left <= 0:
		return
	player.trap_presses_left -= 1
	if player.trap_presses_left == 0:
		_captures.erase(player)
