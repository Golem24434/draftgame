extends Node3D
class_name House
## Дом жертвы: городской low-poly, общий масштаб; апгрейд меняет модель на следующую по размеру.

const SCALE := 0.2684 # самый маленький домик — 0.96 м
const HOUSE_COUNT := 6 # городские меши 0-5; 6-11 — те же дома в пустынной расцветке
const SMALLEST_INDEX := 5 # Concrete House_006 — самый маленький из городских
const MAX_HEALTH := 100
const UPGRADE_COST_STEP := 20
const INCOME_INTERVAL := 5.0
const INCOME_POPUP_TIME := 1.25
const HIT_SCALE := Vector3.ONE * 1.05
const HIT_HOLD_TIME := 0.25
const HIT_RETURN_TIME := 0.25
## Цепочка апгрейдов от самого маленького дома к самому большому (по объёму модели).
const UPGRADE_ORDER := [5, 4, 3, 1, 2, 0]
const CITY_TEXTURE := preload("res://obj/houses/textures/City.png")

var pending_index := 0
var pending_yaw := 0.0
var is_preview := false
var world_bounds := AABB()
var income_time_left := INCOME_INTERVAL
var health := MAX_HEALTH:
	set(value):
		var previous := health
		health = clampi(value, 0, MAX_HEALTH)
		if is_node_ready():
			_update_health_label()
			if health > 0 and health < previous:
				_animate_hit()

var _hit_tween: Tween
var _income_tween: Tween

@onready var _hit_visual: Node3D = $HitVisual
@onready var _health_label: Label3D = $HealthLabel
@onready var _upgrade_hint: Label3D = $UpgradeHint
@onready var _income_label: Label3D = $IncomeLabel


## Следующая по размеру модель; -1 — дальше улучшать нельзя.
static func next_bigger(index: int) -> int:
	var at := UPGRADE_ORDER.find(index)
	if at < 0 or at == UPGRADE_ORDER.size() - 1:
		return -1
	return UPGRADE_ORDER[at + 1]


static func upgrade_cost(next_index: int) -> int:
	return UPGRADE_ORDER.find(next_index) * UPGRADE_COST_STEP


func income_per_payout() -> int:
	return UPGRADE_ORDER.find(pending_index) + 1


func show_income(amount: int) -> void:
	if _income_tween != null:
		_income_tween.kill()
	var start := _upgrade_hint.global_position + Vector3.UP * 0.40
	_income_label.global_position = start
	_income_label.text = "+$%d" % amount
	_income_label.modulate.a = 1.0
	_income_label.outline_modulate.a = 1.0
	_income_label.show()

	var delay := 0.20
	var fade_time := INCOME_POPUP_TIME - delay
	_income_tween = create_tween().set_parallel(true)
	_income_tween.tween_property(_income_label, "global_position", start + Vector3.UP * 1.35, INCOME_POPUP_TIME)
	_income_tween.tween_property(_income_label, "modulate:a", 0.0, fade_time).set_delay(delay)
	_income_tween.tween_property(_income_label, "outline_modulate:a", 0.0, fade_time).set_delay(delay)
	_income_tween.chain().tween_callback(_income_label.hide)


func set_upgrade_hint(text: String) -> void:
	_upgrade_hint.text = text
	_upgrade_hint.visible = not text.is_empty()


func _update_health_label() -> void:
	_health_label.text = "%d / %d HP" % [health, MAX_HEALTH]


func _animate_hit() -> void:
	if _hit_tween != null:
		_hit_tween.kill()
	_hit_visual.scale = HIT_SCALE
	_hit_tween = create_tween()
	_hit_tween.tween_interval(HIT_HOLD_TIME)
	_hit_tween.tween_property(_hit_visual, "scale", Vector3.ONE, HIT_RETURN_TIME)


func _ready() -> void:
	rotation.y = pending_yaw
	var meshes := find_children("*", "MeshInstance3D", true, false)
	if meshes.is_empty():
		return
	var chosen := meshes[clampi(pending_index, 0, meshes.size() - 1)] as MeshInstance3D
	for mesh in meshes:
		if mesh != chosen:
			mesh.free()
	var mat := StandardMaterial3D.new()
	if is_preview:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(0.55, 1.0, 0.60, 0.65)
		chosen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	else:
		mat.albedo_texture = CITY_TEXTURE
	chosen.material_override = mat
	var before := chosen.global_transform * chosen.get_aabb()
	scale *= SCALE
	# Модельки в FBX смещены каждая по-своему: ставим центр пятна застройки и низ
	# ровно в корень, чтобы апгрейд не двигал дом.
	var anchor := Vector3(before.get_center().x, before.position.y, before.get_center().z)
	position -= (anchor - position) * SCALE
	if is_preview:
		_health_label.hide()
		return
	chosen.create_trimesh_collision()
	world_bounds = chosen.global_transform * chosen.get_aabb()
	var center := world_bounds.get_center()
	_hit_visual.global_position = Vector3(center.x, world_bounds.position.y, center.z)
	# Масштабируем только модель, оставляя коллизию на месте.
	var collision := chosen.get_child(-1) as StaticBody3D
	collision.reparent(self)
	chosen.reparent(_hit_visual)
	_health_label.global_position = Vector3(center.x, world_bounds.end.y + 0.42, center.z)
	_upgrade_hint.global_position = _health_label.global_position + Vector3.UP * 0.38
	_update_health_label()
	add_to_group("house")
