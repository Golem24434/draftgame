extends Node3D
## Сохраняет позу при рывке: силуэты остаются в мире и не повторяют анимацию игрока.

const TRAIL_SHADER := preload("res://scripts/dash_trail.gdshader")
const MAX_GHOSTS := 6
const EMIT_INTERVAL := 0.027
const GHOST_LIFETIME := 0.24

class Ghost:
	var model: Node3D
	var skeleton: Skeleton3D
	var material: ShaderMaterial
	var remaining := 0.0

var _model_scene: PackedScene
var _source_model: Node3D
var _source_skeleton: Skeleton3D
var _skeleton_path: NodePath
var _pool: Array[Ghost] = []
var _next_slot := 0
var _until_emit := 0.0


func setup(scene: PackedScene, model: Node3D, skeleton: Skeleton3D) -> void:
	_model_scene = scene
	_source_model = model
	_source_skeleton = skeleton
	_skeleton_path = model.get_path_to(skeleton)
	set_process(false)


func sample(active: bool, delta: float) -> void:
	if not active:
		_until_emit = 0.0
		return
	_until_emit -= delta
	if _until_emit > 0.0:
		return
	_until_emit += EMIT_INTERVAL
	if _until_emit <= 0.0:
		_until_emit = EMIT_INTERVAL

	if _next_slot == _pool.size():
		_pool.append(_make_ghost())
	var ghost := _pool[_next_slot]
	_next_slot = (_next_slot + 1) % MAX_GHOSTS
	ghost.model.global_transform = _source_model.global_transform
	for i in _source_skeleton.get_bone_count():
		ghost.skeleton.set_bone_pose(i, _source_skeleton.get_bone_pose(i))
	ghost.remaining = GHOST_LIFETIME
	ghost.material.set_shader_parameter("opacity", 1.0)
	ghost.model.show()
	set_process(true)


func _process(delta: float) -> void:
	var any_visible := false
	for ghost in _pool:
		if ghost.remaining <= 0.0:
			continue
		ghost.remaining = maxf(0.0, ghost.remaining - delta)
		if ghost.remaining == 0.0:
			ghost.model.hide()
		else:
			var ratio := ghost.remaining / GHOST_LIFETIME
			ghost.material.set_shader_parameter("opacity", smoothstep(0.0, 0.9, ratio))
			any_visible = true
	set_process(any_visible)


func _make_ghost() -> Ghost:
	var ghost := Ghost.new()
	ghost.model = _model_scene.instantiate() as Node3D
	ghost.model.top_level = true
	ghost.model.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	ghost.model.process_mode = Node.PROCESS_MODE_DISABLED
	ghost.skeleton = ghost.model.get_node(_skeleton_path) as Skeleton3D
	ghost.material = ShaderMaterial.new()
	ghost.material.shader = TRAIL_SHADER
	for child in ghost.model.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		mesh.material_override = ghost.material
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ghost.model)
	return ghost
