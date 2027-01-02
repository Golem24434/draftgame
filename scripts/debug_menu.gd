extends Control

const Player := preload("res://scripts/player.gd")
const CASH_GRANT := 100

@onready var _actions := $Center/Card/Actions
@onready var _picker: OptionButton = _actions.get_node("Player")
@onready var _status: Label = _actions.get_node("Status")
@onready var _feedback: Label = _actions.get_node("Feedback")
@onready var _income: Button = _actions.get_node("Income")
@onready var _heal: Button = _actions.get_node("Heal")

var _session: Node
var _players: Node


func setup(session: Node, players: Node) -> void:
	_session = session
	_players = players
	_players.child_order_changed.connect(_refresh_players)


func _ready() -> void:
	_actions.get_node("Cash").pressed.connect(_grant_money)
	_income.pressed.connect(_collect_income)
	_heal.pressed.connect(_restore_health)
	_actions.get_node("Spawn").pressed.connect(_return_to_spawn)
	_actions.get_node("Close").pressed.connect(close_menu)
	set_process(false)


func handle_input(event: InputEvent) -> bool:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and (key.physical_keycode == KEY_F3 or key.keycode == KEY_F3):
		if visible:
			close_menu()
		elif _can_use():
			_open_menu()
		else:
			return false
		return true
	if visible and event.is_action_pressed("ui_cancel"):
		close_menu()
		return true
	return false


func close_menu() -> void:
	if not visible:
		return
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null and is_ancestor_of(focused):
		focused.release_focus()
	if is_instance_valid(_session.local_player):
		_session.local_player.gameplay_input_locked = false
	hide()
	set_process(false)


func _open_menu() -> void:
	_session.local_player.gameplay_input_locked = true
	_feedback.text = ""
	show()
	_refresh_players()
	_picker.grab_focus()
	set_process(true)


func _can_use() -> bool:
	return OS.is_debug_build() and multiplayer.is_server() and is_instance_valid(_session.local_player)


func _refresh_players() -> void:
	if not visible:
		return
	var selected := _picker.get_selected_id()
	_picker.clear()
	for player in _players.get_children():
		var id := int(player.name)
		var label := "Вы" if player == _session.local_player else "Игрок %d" % id
		_picker.add_item(label, id)
	var index := _picker.get_item_index(selected)
	if index < 0:
		index = _picker.get_item_index(int(_session.local_player.name))
	_picker.select(index)


func _target() -> Player:
	if not _can_use() or not visible:
		return null
	return _players.get_node_or_null(str(_picker.get_selected_id())) as Player


func _process(_delta: float) -> void:
	var player := _target()
	if player == null:
		close_menu()
		return
	var role_name := "Жертва" if player.role == Player.Role.VICTIM else "Охотник"
	_status.text = "%s • %d / %d HP • $%d" % [role_name, player.health, Player.MAX_HEALTH, player.dollars]
	_income.disabled = player.role != Player.Role.VICTIM
	_heal.text = "Воскресить" if player.health <= 0 else "Восстановить HP"


func _grant_money() -> void:
	var player := _target()
	if player != null:
		player.dollars += CASH_GRANT
		_feedback.text = "Выдано $%d" % CASH_GRANT


func _collect_income() -> void:
	var player := _target()
	if player != null:
		var amount: int = _session.debug_collect_house_income(player)
		_feedback.text = "Собрано $%d" % amount if amount > 0 else "Нет домиков для сбора дохода"


func _restore_health() -> void:
	var player := _target()
	if player != null:
		var defeated := player.health <= 0
		player.debug_restore(defeated)
		_feedback.text = "Игрок воскрешён" if defeated else "Здоровье восстановлено"


func _return_to_spawn() -> void:
	var player := _target()
	if player != null:
		player.debug_restore(true)
		_feedback.text = "Игрок возвращён на точку появления"
