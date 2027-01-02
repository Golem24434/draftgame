extends Node3D

const Catalog := preload("res://scripts/item_catalog.gd")

var kind: int
var owner_id: int
var age := 0.0
var _timer_label: Label3D


func _ready() -> void:
	var tint: Color = Catalog.ITEMS[kind].color
	var base := CylinderMesh.new()
	base.top_radius = 0.34
	base.bottom_radius = 0.42
	base.height = 0.15
	base.radial_segments = 8
	_add_mesh(base, Vector3.UP * 0.075, Color(0.18, 0.23, 0.29), false)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.25
	ring.outer_radius = 0.35
	ring.rings = 16
	ring.ring_segments = 6
	_add_mesh(ring, Vector3.UP * 0.16, tint, true)
	_timer_label = Label3D.new()
	_timer_label.position.y = 0.34
	_timer_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_timer_label.modulate = tint
	_timer_label.font_size = 30
	_timer_label.pixel_size = 0.012
	add_child(_timer_label)
	_update_label()


func _process(delta: float) -> void:
	age += delta
	_update_label()


func _update_label() -> void:
	var caption: String = Catalog.ITEMS[kind].icon
	if kind == Catalog.Item.C4:
		caption = "%s  %02d" % [caption, maxi(0, ceili(Catalog.FUSE - age))]
	if _timer_label.text != caption:
		_timer_label.text = caption


func _add_mesh(mesh: Mesh, offset: Vector3, color: Color, emissive: bool) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.72
	if emissive:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.position = offset
	add_child(part)
