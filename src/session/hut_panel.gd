class_name HutPanel
extends VBoxContainer

signal sleep_requested
var _facility: BuildingState
var _supplies: SupplyActions
var _water := Label.new()
var _vessels := OptionButton.new()
var _notice := Label.new()


func _ready() -> void:
	add_theme_constant_override("separation", 10)
	_water.name = "Water"
	_water.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_vessels.name = "Vessels"
	_vessels.clip_text = true
	_vessels.fit_to_longest_item = false
	add_child(_water)
	add_child(_vessels)
	for store: bool in [true, false]:
		var row := HBoxContainer.new()
		row.name = "Store" if store else "Draw"
		add_child(row)
		for amount: float in [0.25, 1.0]:
			var button := Button.new()
			button.name = "Quarter" if amount == 0.25 else "Litre"
			button.text = ("存入" if store else "取出") + " %.2f L清水" % amount
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			button.pressed.connect(_transfer.bind(store, amount))
			row.add_child(button)
	var sleep := Button.new()
	sleep.name = "Sleep"
	sleep.text = "躺下休息 · 8小时"
	sleep.pressed.connect(func() -> void: sleep_requested.emit())
	add_child(sleep)
	_notice.name = "Notice"
	_notice.custom_minimum_size.x = 500
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_notice)
	hide()


func present(facility: BuildingState, supplies: SupplyActions) -> void:
	_facility = facility
	_supplies = supplies
	_refresh()
	_notice.text = "水箱不自动产水，只接受清水。水具保留；拆除前须取空，残骸仍可回收水。"
	show()


func _refresh() -> void:
	_water.text = "清水箱 %.2f / 20 L" % _facility.hut_water_l
	var previous: StringName = (
		_vessels.get_item_metadata(_vessels.selected) if _vessels.selected >= 0 else &""
	)
	_vessels.clear()
	for stack: ItemStack in _supplies.inventory.get_inventory(&"pack").stacks:
		var definition: ItemDefinition = _supplies.inventory._registry.get_definition(
			stack.definition_id
		)
		if definition.liquid_capacity_l <= 0:
			continue
		var liquid: String = (
			{&"": "空", &"clean_water": "清水", &"raw_water": "生水", &"sea_water": "海水"}
			. get(stack.liquid_definition_id, "")
		)
		_vessels.add_item(
			"%s · %s %.2f L" % [definition.resource_name, liquid, stack.liquid_volume_l]
		)
		_vessels.set_item_metadata(_vessels.item_count - 1, stack.instance_id)
		if stack.instance_id == previous:
			_vessels.select(_vessels.item_count - 1)
	_vessels.disabled = _vessels.item_count == 0
	if _vessels.disabled:
		_vessels.text = "随身没有水具"
	for path: String in ["Store/Quarter", "Store/Litre", "Draw/Quarter", "Draw/Litre"]:
		get_node(path).disabled = _vessels.disabled


func _transfer(store: bool, volume: float) -> void:
	if _supplies.active != null:
		_notice.text = "请先完成手上的动作，或返回岛上移动取消它。"
		return
	if _vessels.selected < 0 or _facility.health <= 0:
		return
	var vessel: StringName = _vessels.get_item_metadata(_vessels.selected)
	var result: OperationResult = (
		_supplies.buildings.contents.store_hut_water(_facility, vessel, volume)
		if store
		else _supplies.buildings.contents.draw(_facility, &"hut", vessel, volume)
	)
	_refresh()
	_notice.text = (
		("已%s%.2f L清水，水具保留。" % ["存入" if store else "取出", volume])
		if result.ok
		else (
			{
				&"no_capacity": "水箱或水具已满；原水保留。",
				&"insufficient_liquid": "水箱清水不足。",
				&"mixed_liquids": "水具中有其他水，请选空具或清水具。",
				&"reserved_items": "水具正在使用，请先结束该动作。",
				&"insufficient_items": "所选水具正在使用，或清水不足。",
				&"materials_changed": "水箱只接受清水，请先将生水煮开。"
			}
			. get(result.code, "未转移清水，请检查水量与水具。")
		)
	)
	if result.ok:
		_supplies.feedback.emit(_notice.text)
