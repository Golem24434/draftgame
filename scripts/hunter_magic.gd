extends Node
class_name HunterMagic

enum Spell { FIRE_PILLAR, FROST_WAVE }

const Effect := preload("res://scripts/hunter_spell_effect.gd")
const SPELLS := {
	Spell.FIRE_PILLAR: {"radius": 2.5, "range": 4.5, "damage": 35, "height": 3.0, "windup": 0.75, "cooldown": 8.0},
	Spell.FROST_WAVE: {"radius": 3.5, "range": 0.0, "damage": 25, "height": 1.5, "windup": 0.45, "cooldown": 6.0},
}

@onready var _caster: CharacterBody3D = get_parent()

var _cooldowns := [0.0, 0.0]
var _queued_spell := -1
var _casting_spell := -1
var _cast_center := Vector3.ZERO
var _windup_left := 0.0
var _warning: Node3D


func queue_spell(spell: int) -> void:
	if not SPELLS.has(spell) or not _caster.can_cast_hunter_spell():
		return
	if _queued_spell < 0 and _casting_spell < 0 and cooldown_left(spell) <= 0.0:
		_queued_spell = spell


func cooldown_left(spell: Spell) -> float:
	return _cooldowns[spell]


func reset() -> void:
	_cooldowns.fill(0.0)
	_queued_spell = -1
	_casting_spell = -1
	if is_instance_valid(_warning):
		_warning.queue_free()


func _physics_process(delta: float) -> void:
	for spell in SPELLS:
		_cooldowns[spell] = maxf(0.0, _cooldowns[spell] - delta)
	if not multiplayer.is_server():
		return
	if _casting_spell >= 0:
		_windup_left -= delta
		if _windup_left <= 0.0:
			var spell := _casting_spell
			_casting_spell = -1
			if _caster.can_cast_hunter_spell():
				_show_spell(spell, _cast_center, true)
				_damage_area(_cast_center, SPELLS[spell])
	elif _queued_spell >= 0:
		var spell := _queued_spell
		_queued_spell = -1
		if _caster.can_cast_hunter_spell():
			_start_spell(spell)


func _start_spell(spell: int) -> void:
	var config: Dictionary = SPELLS[spell]
	var ground := _find_spell_ground(config.range)
	if ground.is_empty():
		return
	_casting_spell = spell
	_cast_center = ground.position
	_windup_left = config.windup
	_show_spell(spell, _cast_center, false)


func _find_spell_ground(cast_range: float) -> Dictionary:
	var origin := _caster.global_position + Vector3.UP * 0.8
	var yaw: float = _caster.visual.rotation.y
	var forward := Vector3(sin(yaw), 0.0, cos(yaw))
	var target := origin + forward * cast_range
	var excluded: Array[RID] = []
	for player in _caster.get_parent().get_children():
		excluded.append((player as CollisionObject3D).get_rid())
	var space := _caster.get_world_3d().direct_space_state
	if cast_range > 0.0:
		var obstacle := space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, target, _caster.collision_mask, excluded))
		if not obstacle.is_empty():
			target = obstacle.position - forward * 0.18
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(target + Vector3.UP * 0.35, target - Vector3.UP * 5.0, _caster.collision_mask, excluded))


func _damage_area(center: Vector3, config: Dictionary) -> void:
	if _caster.round_active:
		for body in _caster.get_parent().get_children():
			if body != _caster and body.is_in_group("player") and absf(body.global_position.y - center.y) <= config.height:
				var target: Vector3 = body.global_position + Vector3.UP * 0.65
				if _area_reaches(center, target, config.radius, [body.get_rid()]):
					body.take_damage(config.damage)
	if _caster.round_active or multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		for node in get_tree().get_nodes_in_group("house"):
			var house := node as House
			var bounds := house.world_bounds
			var target := (center + Vector3.UP * 0.65).clamp(bounds.position, bounds.end)
			if absf(target.y - center.y) > config.height:
				continue
			var excluded: Array[RID] = []
			for body in house.find_children("*", "CollisionObject3D", true, false):
				excluded.append((body as CollisionObject3D).get_rid())
			if _area_reaches(center, target, config.radius, excluded):
				_caster.house_hit.emit(house, config.damage)


func _area_reaches(center: Vector3, target: Vector3, radius: float, excluded: Array[RID]) -> bool:
	var offset := target - center
	if Vector2(offset.x, offset.z).length_squared() > radius * radius:
		return false
	excluded.append(_caster.get_rid())
	var origin := center + Vector3.UP * 0.65
	var query := PhysicsRayQueryParameters3D.create(origin, target, _caster.collision_mask, excluded)
	return _caster.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _show_spell(spell: int, center: Vector3, impact: bool) -> void:
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		_play_spell_effect(spell, center, impact)
	else:
		_play_spell_effect.rpc(spell, center, impact)


@rpc("authority", "call_local", "reliable")
func _play_spell_effect(spell: int, center: Vector3, impact: bool) -> void:
	var config: Dictionary = SPELLS[spell]
	if not impact:
		_cooldowns[spell] = config.cooldown
	if is_instance_valid(_warning):
		_warning.queue_free()
	var effect := Effect.new()
	effect.top_level = true
	effect.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(effect)
	effect.global_position = center
	effect.play(config.radius, spell == Spell.FIRE_PILLAR, 0.0 if impact else config.windup)
	if not impact:
		_warning = effect
