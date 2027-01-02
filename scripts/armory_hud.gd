extends Control

signal buy_requested(kind: int)

const Catalog := preload("res://scripts/item_catalog.gd")
const ACCENT := Color(0.34, 0.85, 0.91)
const MUTED := Color(0.61, 0.72, 0.81)

var _slots: Array[Label] = []
var _buttons: Dictionary = {}
var _shop: PanelContainer
var _balance: Label
var _hint: Label
var _hotbar_hint: Label
var _feedback_time := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_hotbar()
	_build_shop()
	_shop.hide()


func shop_open() -> bool:
	return _shop.visible


func set_shop_open(value: bool) -> void:
	_shop.visible = value
	if not value:
		var focused := get_viewport().gui_get_focus_owner()
		if focused != null and _shop.is_ancestor_of(focused):
			focused.release_focus()


func refresh(dollars: int, kinds: PackedInt32Array, counts: PackedInt32Array, live: bool) -> void:
	var empty := false
	for i in _slots.size():
		var kind := kinds[i]
		var slot := _slots[i]
		empty = empty or kind == Catalog.Item.EMPTY
		var text := "%d\n—" % (i + 1)
		var tint := MUTED
		if kind != Catalog.Item.EMPTY:
			text = "%d\n%s  ×%d" % [i + 1, Catalog.ITEMS[kind].icon, counts[i]]
			tint = Catalog.ITEMS[kind].color
		if slot.text != text:
			slot.text = text
			slot.modulate = tint
	if shop_open():
		_balance.text = "БАЛАНС  $%d" % dollars
		for kind: int in _buttons:
			var available := empty
			for i in kinds.size():
				available = available or (kinds[i] == kind and counts[i] < Catalog.STACK_LIMIT)
			_buttons[kind].disabled = not live or dollars < int(Catalog.ITEMS[kind].price) or not available
		if _feedback_time <= 0.0:
			_hint.text = "Нажми 1–9, чтобы поставить предмет" if live else "Покупки доступны после начала матча"


func feedback(text: String) -> void:
	_feedback_time = 2.4
	_hint.text = text
	_hotbar_hint.text = text


func _process(delta: float) -> void:
	if _feedback_time > 0.0:
		_feedback_time = maxf(0.0, _feedback_time - delta)
		if _feedback_time == 0.0:
			_hotbar_hint.text = "СНАРЯЖЕНИЕ   /   B — МАГАЗИН"


func _build_hotbar() -> void:
	var hotbar := VBoxContainer.new()
	add_child(hotbar)
	hotbar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	hotbar.offset_left = -281
	hotbar.offset_right = 281
	hotbar.offset_top = -96
	hotbar.offset_bottom = -14
	_hotbar_hint = _label("СНАРЯЖЕНИЕ   /   B — МАГАЗИН", 13, ACCENT)
	_hotbar_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hotbar.add_child(_hotbar_hint)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 4)
	hotbar.add_child(row)
	for i in Catalog.SLOT_COUNT:
		var cell := PanelContainer.new()
		cell.custom_minimum_size = Vector2(57, 55)
		cell.add_theme_stylebox_override("panel", _style(Color(0.045, 0.075, 0.115, 0.92), Color(0.23, 0.43, 0.52), 3, 5))
		row.add_child(cell)
		var label := _label("%d\n—" % (i + 1), 14, Color.WHITE)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cell.add_child(label)
		_slots.append(label)


func _build_shop() -> void:
	var centering := CenterContainer.new()
	add_child(centering)
	centering.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	centering.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shop = PanelContainer.new()
	_shop.custom_minimum_size = Vector2(510, 0)
	_shop.add_theme_stylebox_override("panel", _style(Color(0.043, 0.075, 0.12, 0.99), ACCENT, 8, 21))
	centering.add_child(_shop)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 9)
	_shop.add_child(content)
	var header := HBoxContainer.new()
	content.add_child(header)
	var title := _label("АРСЕНАЛ  /  ПОСТАВКИ", 23, ACCENT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_balance = _label("БАЛАНС  $0", 17, Color(0.57, 1, 0.73))
	header.add_child(_balance)
	for kind: int in Catalog.ITEMS:
		var item: Dictionary = Catalog.ITEMS[kind]
		var row := HBoxContainer.new()
		content.add_child(row)
		var text := VBoxContainer.new()
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(text)
		text.add_child(_label(item.name, 18, item.color))
		text.add_child(_label(item.description, 13, MUTED))
		var button := Button.new()
		button.text = "Купить  $%d" % item.price
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_stylebox_override("normal", _style(Color(0.11, 0.21, 0.29), ACCENT.darkened(0.4), 4, 8))
		button.add_theme_stylebox_override("hover", _style(Color(0.16, 0.33, 0.40), ACCENT, 4, 8))
		button.pressed.connect(func() -> void: buy_requested.emit(kind))
		row.add_child(button)
		_buttons[kind] = button
	_hint = _label("", 14, ACCENT)
	content.add_child(_hint)
	content.add_child(_label("B / Esc — закрыть", 13, MUTED))


func _label(text: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label


func _style(bg: Color, border: Color, radius: int, margin: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	for side: int in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, margin)
	return style
