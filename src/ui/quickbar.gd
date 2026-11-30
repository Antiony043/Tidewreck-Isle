class_name Quickbar
extends HBoxContainer

signal held_changed(definition_id: StringName)

var slots: Array[StringName] = [&"start_canteen", &"start_biscuit", &"", &"", &"", &""]
var selected := 0
var _inventory: InventoryService
var _definitions: DefinitionRegistry
var _normal := StyleBoxFlat.new()
var _active := StyleBoxFlat.new()
var _ui_scale := 1.0


func attach(inventory: InventoryService, definitions: DefinitionRegistry) -> void:
	_inventory = inventory
	_definitions = definitions
	for style: StyleBoxFlat in [_normal, _active]:
		style.bg_color = Color("#14292ae8")
	_active.bg_color = Color("#464a36f4")
	_active.border_color = Color("#e9c885")
	_active.border_width_left = 2
	_active.border_width_right = 2
	_active.border_width_top = 2
	_active.border_width_bottom = 3
	for index: int in slots.size():
		var slot := Button.new()
		slot.focus_mode = Control.FOCUS_NONE
		slot.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		slot.expand_icon = true
		slot.pressed.connect(select_slot.bind(index))
		for caption: String in ["Binding", "Amount"]:
			var badge := Label.new()
			badge.name = caption
			badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
			badge.add_theme_color_override("font_color", Color("#eee0b6"))
			badge.add_theme_color_override("font_outline_color", Color("#0c1919"))
			badge.add_theme_constant_override("outline_size", 4)
			slot.add_child(badge)
		add_child(slot)
	apply_preferences({"ui_scale": 1.0, "text_scale": 1.0})


func apply_preferences(values: Dictionary) -> void:
	_ui_scale = float(values.ui_scale)
	var font_size := roundi(14 * _ui_scale * float(values.text_scale))
	add_theme_constant_override("separation", roundi(4 * _ui_scale))
	for style: StyleBoxFlat in [_normal, _active]:
		style.content_margin_left = 4 * _ui_scale
		style.content_margin_right = 4 * _ui_scale
		style.content_margin_top = 4 * _ui_scale
		style.content_margin_bottom = 4 * _ui_scale
	for slot: Button in get_children():
		slot.add_theme_font_size_override("font_size", font_size)
		slot.add_theme_constant_override("icon_max_width", roundi(32 * _ui_scale))
		for badge: Label in slot.get_children():
			badge.add_theme_font_size_override("font_size", font_size)
	refresh()


func bind_item(index: int, id: StringName) -> bool:
	if _inventory.get_item(&"pack", id) == null:
		return false
	var previous := slots.find(id)
	if previous >= 0:
		slots[previous] = &""
	slots[index] = id
	select_slot(index)
	return true


func select_slot(index: int) -> void:
	selected = wrapi(index, 0, slots.size())
	refresh()


func refresh() -> void:
	if _inventory == null:
		return
	var held: StringName = &""
	for index: int in slots.size():
		var slot := get_child(index) as Button
		var binding := slot.get_node("Binding") as Label
		var amount := slot.get_node("Amount") as Label
		var item := _inventory.get_item(&"pack", slots[index]) if slots[index] != &"" else null
		binding.text = InputHints.label("quick_slot_%d" % (index + 1))
		amount.text = ""
		slot.text = "—" if item == null else ""
		if item == null:
			slots[index] = &""
			slot.icon = null
			slot.tooltip_text = "空槽\n在背包选中物品后按 %s 绑定。" % binding.text
		else:
			var definition: ItemDefinition = _definitions.get_definition(item.definition_id)
			var available := _inventory.available_quantity(&"pack", item.instance_id)
			var caption := (
				"%s\n数量 %d · 可用 %d" % [definition.resource_name, item.quantity, available]
			)
			if definition.stack_limit > 1 or available == 0:
				amount.text = str(available)
			if definition.liquid_capacity_l > 0.0:
				caption += (
					"\n水量 %.2f / %.2f 升" % [item.liquid_volume_l, definition.liquid_capacity_l]
				)
				if available > 0 and item.liquid_volume_l == 0.0:
					amount.text = "空"
			if definition.max_durability > 0.0:
				caption += "\n耐久 %d / %d" % [item.durability, definition.max_durability]
				if available > 0 and item.durability < 1.0:
					amount.text = "坏"
			slot.icon = ItemIcons.texture(item.definition_id)
			slot.tooltip_text = caption + InputHints.text("\n选择后，{use_item} 显式使用一份；左键不会吃喝。")
			if index == selected:
				held = item.definition_id
		amount.visible = not amount.text.is_empty()
		_fit_slot(slot, binding, amount)
		for state: String in ["normal", "hover", "pressed"]:
			slot.add_theme_stylebox_override(state, _active if index == selected else _normal)
		slot.modulate = (
			Color.WHITE if index == selected or item != null else Color(0.8, 0.84, 0.81)
		)
	held_changed.emit(held)


func _fit_slot(slot: Button, binding: Label, amount: Label) -> void:
	var inset := roundf(2 * _ui_scale)
	var key_size := binding.get_combined_minimum_size()
	var amount_size := amount.get_combined_minimum_size() if amount.visible else Vector2.ZERO
	slot.custom_minimum_size = Vector2(
		maxf(48 * _ui_scale, key_size.x + amount_size.x + 3 * inset),
		maxf(48 * _ui_scale, maxf(key_size.y, amount_size.y) + 2 * inset)
	)
	binding.position = Vector2(inset, inset)
	binding.size = key_size
	amount.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	amount.offset_left = -amount_size.x - inset
	amount.offset_top = -amount_size.y - inset
	amount.offset_right = -inset
	amount.offset_bottom = -inset
