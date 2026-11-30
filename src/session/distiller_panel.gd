class_name DistillerPanel
extends VBoxContainer

var _facility: BuildingState
var _supplies: SupplyActions
var _status := Label.new()
var _vessels := OptionButton.new()
var _notice := Label.new()
var _start := Button.new()
var _stop := Button.new()


func _ready() -> void:
	add_theme_constant_override("separation", 6)
	_status.name = "Status"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	_vessels.name = "Vessel"
	_vessels.clip_text = true
	_vessels.fit_to_longest_item = false
	add_child(_vessels)
	var rows := {&"Pour": "放入海水", &"Return": "取回海水", &"Draw": "取出清水"}
	for operation: StringName in rows:
		var row := HBoxContainer.new()
		row.name = operation
		add_child(row)
		for amount: float in [0.25, 1.0]:
			var button := Button.new()
			button.name = "Quarter" if amount == 0.25 else "Litre"
			button.text = rows[operation] + " %.2f L" % amount
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			button.pressed.connect(_act.bind(operation, amount))
			row.add_child(button)
	var fuel := HBoxContainer.new()
	fuel.name = "Fuel"
	add_child(fuel)
	for add_fuel: bool in [true, false]:
		var button := Button.new()
		button.name = "Add" if add_fuel else "Take"
		button.text = "加入木炭 ×1" if add_fuel else "取回闲置木炭 ×1"
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.pressed.connect(_act.bind(&"Add" if add_fuel else &"Take", 1.0))
		fuel.add_child(button)
	var work := HBoxContainer.new()
	work.name = "Work"
	add_child(work)
	_start.name = "Start"
	_start.text = "开始蒸馏 / 自动续批"
	_stop.name = "Stop"
	_stop.text = "停机，保留未用原料"
	for button: Button in [_start, _stop]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		work.add_child(button)
	_start.pressed.connect(_act.bind(&"Start", 0.0))
	_stop.pressed.connect(_act.bind(&"Stop", 0.0))
	_notice.name = "Notice"
	_notice.custom_minimum_size = Vector2(504, 42)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_notice)
	hide()


func present(facility: BuildingState, supplies: SupplyActions) -> void:
	_facility = facility
	_supplies = supplies
	_notice.text = "每批海水 2 L、木炭 1 → 清水 1 L，需 10 分钟。"
	_refresh()
	show()
	_vessels.grab_focus()


func _refresh() -> void:
	var device := _facility.distiller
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
	_vessels.disabled = _vessels.item_count == 0
	for row: String in ["Pour", "Return", "Draw"]:
		for button: Button in get_node(row).get_children():
			button.disabled = _vessels.item_count == 0
	_status.text = (
		"海水 %.2f / 4 L　清水 %.2f / 4 L　木炭 %d / 10\n" % [device.input_l, device.output_l, device.fuel]
	)
	_status.text += (
		"蒸馏中，本批剩余 %d 分钟。" % ceili(device.remaining)
		if device.remaining > 0
		else ("等待补足海水、木炭或取走清水。" if device.running else "已停机。")
	)
	_start.disabled = device.running
	_stop.disabled = not device.running


func _act(operation: StringName, amount: float) -> void:
	if _facility.health <= 0 or _supplies.active != null:
		_notice.text = "请先完成手上的动作，并确认蒸馏器完好。"
		return
	var device := _facility.distiller
	var vessel: StringName = &""
	if _vessels.selected >= 0:
		vessel = _vessels.get_item_metadata(_vessels.selected)
	var result: OperationResult
	match operation:
		&"Pour":
			result = device.pour(vessel, amount, _supplies.locks)
		&"Return":
			result = device.take_input(vessel, amount, _supplies.inventory, _supplies.liquids)
		&"Draw":
			result = device.draw(vessel, amount, _supplies.inventory, _supplies.liquids)
		&"Add":
			result = device.add_fuel(int(amount), _supplies.inventory, _supplies.locks)
		&"Take":
			result = device.take_fuel(int(amount), _supplies.inventory)
		&"Start":
			result = device.start()
		&"Stop":
			result = device.stop()
	_refresh()
	if result.ok:
		_notice.text = "已更新水箱、燃料和作业；返回岛上后继续加工。"
		_supplies.feedback.emit("已处理蒸馏器。")
	else:
		_notice.text = (
			{
				&"no_capacity": "目标水箱、水具或背包空间不足，原物资保留。",
				&"mixed_liquids": "水具已有不同液体，请先分装或倒空水具。",
				&"reserved_items": "这部分原料正在使用；先停机可取回。",
				&"insufficient_liquid": "可用水量不足，请核对水具和水箱。",
				&"insufficient_items": "可用木炭不足，请先在炭窑烧炭。",
				&"needs_sea_water": "请准备足量海水；每批需向输入水箱装入 2 L。",
				&"unknown_instance": "请在背包中准备水壶或陶锅。",
				&"needs_charcoal": "可用木炭不足；每批需要燃料 1。",
				&"output_full": "请先取走清水，为下一批留出 1 L 空间。",
				&"already_running": "蒸馏器已开启，会在材料齐全时自动续批。"
			}
			. get(result.code, "操作未完成，请核对水量、燃料和加工状态。")
		)
