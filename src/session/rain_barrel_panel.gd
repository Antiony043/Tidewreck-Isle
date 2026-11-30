class_name RainBarrelPanel
extends VBoxContainer

var _facility: BuildingState
var _supplies: SupplyActions
var _empty_pending := false
var _status := Label.new()
var _vessels := OptionButton.new()
var _notice := Label.new()
var _draw := HBoxContainer.new()
var _pour := HBoxContainer.new()
var _collect := Button.new()
var _switch := Button.new()
var _empty := Button.new()


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	_vessels.name = "Vessel"
	_vessels.clip_text = true
	_vessels.fit_to_longest_item = false
	_vessels.item_selected.connect(func(_i: int) -> void: _reset_confirmation())
	add_child(_vessels)
	_draw.name = "Draw"
	_pour.name = "Pour"
	for row: HBoxContainer in [_draw, _pour]:
		add_child(row)
		for amount: float in [0.25, 1.0]:
			var button := Button.new()
			button.name = "Quarter" if amount == 0.25 else "Litre"
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			button.text = ("取出" if row == _draw else "放入海水") + " %.2f L" % amount
			button.pressed.connect(_act.bind(&"draw" if row == _draw else &"pour", amount))
			row.add_child(button)
	_collect.name = "Collect"
	_collect.text = "收取食盐 × 4"
	_collect.pressed.connect(_act.bind(&"collect", 0.0))
	add_child(_collect)
	var modes := HBoxContainer.new()
	modes.name = "Mode"
	add_child(modes)
	_switch.name = "Switch"
	_empty.name = "Empty"
	for button: Button in [_switch, _empty]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		modes.add_child(button)
	_switch.pressed.connect(_act.bind(&"switch", 0.0))
	_empty.pressed.connect(_act.bind(&"empty", 0.0))
	_notice.name = "Notice"
	_notice.custom_minimum_size = Vector2(504, 28)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_notice)
	hide()


func present(facility: BuildingState, supplies: SupplyActions) -> void:
	_facility = facility
	_supplies = supplies
	_empty_pending = false
	_notice.text = "世界已暂停，返回岛上后继续接雨或晒盐。"
	_refresh()
	show()
	_vessels.grab_focus()


func _refresh() -> void:
	var barrel := _facility.barrel
	var previous: StringName = &""
	if _vessels.selected >= 0:
		previous = _vessels.get_item_metadata(_vessels.selected)
	_vessels.clear()
	for item: ItemStack in _supplies.inventory.get_inventory(&"pack").stacks:
		var definition: ItemDefinition = _supplies.inventory._registry.get_definition(
			item.definition_id
		)
		if definition.liquid_capacity_l <= 0:
			continue
		var liquid: String = {
			&"": "空", &"clean_water": "清水", &"raw_water": "生水", &"sea_water": "海水"
		}[item.liquid_definition_id]
		var index := _vessels.item_count
		_vessels.add_item("%s　%s %.2f L" % [definition.resource_name, liquid, item.liquid_volume_l])
		_vessels.set_item_metadata(index, item.instance_id)
		if item.instance_id == previous:
			_vessels.select(index)
	var no_vessel := _vessels.item_count == 0
	_vessels.disabled = no_vessel
	for row: HBoxContainer in [_draw, _pour]:
		for button: Button in row.get_children():
			button.disabled = no_vessel
	_status.text = (
		(
			"晒盐模式　海水 %.2f / 2.00 L\n%s"
			% [
				barrel.water_l,
				(
					"食盐已结晶，等待收取。"
					if barrel.salt_ready
					else "晴朗白天 %.1f / 6 小时；雨天与夜间暂停。" % (barrel.sunny_minutes / 60.0)
				)
			]
		)
		if barrel.salt_mode
		else "集雨模式　清水 %.2f / 20.00 L" % barrel.water_l
	)
	_pour.visible = barrel.salt_mode and not barrel.salt_ready
	_collect.visible = barrel.salt_ready
	_switch.text = "改为集雨" if barrel.salt_mode else "改为晒盐"
	_empty.text = "确认倒空" if _empty_pending else "倒空桶内液体"
	if no_vessel:
		_notice.text = "背包没有水具，请带水壶或陶锅。"


func _reset_confirmation() -> void:
	_empty_pending = false
	_empty.text = "倒空桶内液体"
	_notice.text = "取回未完成的海水，会重新计算晒盐时间。"


func _act(operation: StringName, amount: float) -> void:
	if _facility.health <= 0 or _supplies.active != null:
		_notice.text = "请先完成手上的动作，并确认集雨桶完好。"
		return
	var barrel := _facility.barrel
	var vessel: StringName = &""
	if _vessels.selected >= 0:
		vessel = _vessels.get_item_metadata(_vessels.selected)
	var result: OperationResult
	match operation:
		&"draw":
			result = barrel.draw(vessel, amount, _supplies.inventory, _supplies.liquids)
		&"pour":
			result = barrel.pour(vessel, amount, _supplies.locks)
		&"switch":
			result = barrel.switch_mode()
		&"collect":
			result = barrel.collect_salt(_supplies.inventory)
		&"empty":
			result = barrel.empty(_empty_pending)
			if result.code == &"confirmation_required":
				_empty_pending = true
				_empty.text = "确认倒空"
				_notice.text = "再次点击会丢弃桶内液体，并清除未完成的晒盐进度。"
				return
	_reset_confirmation()
	_refresh()
	if result.ok:
		_notice.text = "已完成；水具、桶内余量与背包已更新。"
		_supplies.feedback.emit("已处理集雨桶。")
	else:
		_notice.text = (
			{
				&"no_capacity": "水具容量、背包空间或负重不足，原物资仍保留。",
				&"mixed_liquids": "水具已有不同液体，请先分装或倒空水具。",
				&"reserved_items": "所选水具正在使用，请先完成当前动作。",
				&"insufficient_liquid": "桶内或所选水具的水量不足。",
				&"barrel_not_empty": "请先取回或倒空液体，并收走食盐，再切换模式。",
				&"salt_not_ready": "还没有可收取的食盐。",
				&"needs_sea_water": "晒盐只能使用海水，请在所选水具中准备足量海水。",
				&"needs_salt_mode": "请先切换到晒盐模式。",
				&"unknown_instance": "请在背包中准备水壶或陶锅。"
			}
			. get(result.code, "本次操作未完成，请检查模式、余量和选中的水具。")
		)
