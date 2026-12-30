extends SceneTree
## Запуск: godot --headless --path <proj> -s res://tools/inspect.gd

const ENV_DIR := "res://assets/environment/"
const MODS := ["room-large", "room-wide", "room-small", "corridor", "corridor-wide", "gate-door", "stairs"]


func _initialize() -> void:
	print("== MODULE AABBs ==")
	for m in MODS:
		var inst := (load(ENV_DIR + m + ".glb") as PackedScene).instantiate()
		var root := Node3D.new()
		root.add_child(inst)
		root.global_position = Vector3.ZERO
		var g := _aabb_of(inst, inst.global_transform.affine_inverse())
		print("%s: pos=%s size=%s" % [m, _v(g.position), _v(g.size)])
		inst.free()
		root.free()

	print("== COLLISION ==")
	for m in MODS:
		var inst3 := (load(ENV_DIR + m + ".glb") as PackedScene).instantiate()
		var bodies := _find_all(inst3, "StaticBody3D")
		var shapes := _count(inst3, "CollisionShape3D")
		print("%s: bodies=%d shapes=%d" % [m, bodies.size(), shapes])
		inst3.free()

	print("== MATERIALS ==")
	for m in MODS.slice(0, 3):
		var inst2 := (load(ENV_DIR + m + ".glb") as PackedScene).instantiate()
		for mi in _meshes(inst2):
			for s in mi.mesh.get_surface_count():
				var mat := mi.mesh.surface_get_material(s) as StandardMaterial3D
				if mat:
					var tex := mat.albedo_texture
					print("%s: mat=%s tex=%s %s" % [m, mat.resource_name, tex, tex.get_size() if tex else ""])
				else:
					print("%s: surface %d no material" % [m, s])
		inst2.free()
	print("== CHAR MATERIALS ==")
	var char_model := (load("res://assets/characters/character-medium.glb") as PackedScene).instantiate()
	for mi in _meshes(char_model):
		for s in mi.mesh.get_surface_count():
			var cm := mi.mesh.surface_get_material(s) as StandardMaterial3D
			print("char: mat tex=%s %s" % [cm.albedo_texture, cm.albedo_texture.get_size() if cm.albedo_texture else ""])
	char_model.free()

	print("== CHARACTER MODEL ==")
	var model := (load("res://assets/characters/character-medium.glb") as PackedScene).instantiate()
	_dump(model, 0)
	var skel := _find(model, "Skeleton3D") as Skeleton3D
	if skel:
		print("bones: %d, first: %s" % [skel.get_bone_count(), skel.get_bone_name(0)])
		var rest: Transform3D = skel.get_bone_rest(0)
		print("bone0 rest origin: %s" % _v(rest.origin))
	# рост модели по AABB
	var mg := _aabb_of(model, model.global_transform.affine_inverse())
	print("model aabb pos=%s size=%s" % [_v(mg.position), _v(mg.size)])
	model.free()

	print("== ANIMATION idle.glb ==")
	var anim_scene := (load("res://assets/characters/animations/idle.glb") as PackedScene).instantiate()
	_dump(anim_scene, 0)
	var ap := _find(anim_scene, "AnimationPlayer")
	if ap:
		for a in ap.get_animation_list():
			var an: Animation = ap.get_animation(a)
			print("anim '%s' len=%.2f tracks=%d" % [a, an.length, an.get_track_count()])
			for i in min(an.get_track_count(), 3):
				print("   track %d: %s (%d)" % [i, an.track_get_path(i), an.track_get_type(i)])
	anim_scene.free()
	quit()


func _dump(n: Node, d: int) -> void:
	print("%s%s (%s)" % ["  ".repeat(d), n.name, n.get_class()])
	for c in n.get_children():
		if d < 2:
			_dump(c, d + 1)


func _find(n: Node, cls: String) -> Node:
	if n.is_class(cls):
		return n
	for c in n.get_children():
		var f := _find(c, cls)
		if f:
			return f
	return null


func _find_all(n: Node, cls: String) -> Array:
	var out: Array = []
	if n.is_class(cls):
		out.append(n)
	for c in n.get_children():
		out.append_array(_find_all(c, cls))
	return out


func _count(n: Node, cls: String) -> int:
	return _find_all(n, cls).size()


func _aabb_of(root: Node3D, xform: Transform3D) -> AABB:
	var result := AABB()
	var first := true
	for mi in _meshes(root):
		var a: AABB = xform * (mi.global_transform * mi.get_aabb())
		result = a if first else result.merge(a)
		first = false
	return result


func _meshes(n: Node) -> Array:
	var out: Array = []
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		out.append_array(_meshes(c))
	return out


func _v(v: Vector3) -> String:
	return "(%.2f, %.2f, %.2f)" % [v.x, v.y, v.z]
