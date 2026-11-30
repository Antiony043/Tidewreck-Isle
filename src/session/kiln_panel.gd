class_name KilnPanel
extends VBoxContainer

var _facility: BuildingState
var _supplies: SupplyActions
var _status := Label.new()
var _recipe := OptionButton.new()
var _notice := Label.new()
var _choices: Dictionary[StringName, OptionButton] = {}
var _start := Button.new()
var _stop := Button.new()


func _ready() -> void:
	add_theme_constant_override("separation", 6)
	_status.name = "Status"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	var captions := {&"Pack": "装入", &"Input": "取回", &"Output": "收取"}
	for source: StringName in captions:
		var row := HBoxContainer.new()
		row.name = source
		add_child(row)
		var choice := OptionButton.new()
		choice.name = "Items"
		choice.custom_minimum_size.x = 270
		choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		choice.clip_text = true
		choice.fit_to_longest_item = false
		choice.add_theme_constant_override("icon_max_width", 40)
		row.add_child(choice)
		_choices[source] = choice
		for all_items: bool in [false, true]:
			var button := Button.new()
			button.name = "All" if all_items else "One"
			button.text = captions[source] + ("整组" if all_items else " 1")
			button.pressed.connect(_move.bind(source, all_items))
			row.add_child(button)
	_recipe.name = "Recipe"
	_recipe.add_item("烧木炭　木料 6 → 木炭 4　/　120 分钟")
	_recipe.add_item("炼矿　矿石 3、木炭 2 → 废金属 3　/　180 分钟")
	_recipe.clip_text = true
	_recipe.fit_to_longest_item = false
	add_child(_recipe)
	var work := HBoxContainer.new()
	work.name = "Work"
	add_child(work)
	_start.name = "Start"
	_start.text = "开始这批加工"
	_stop.name = "Stop"
	_stop.text = "取消并保留原料"
	for button: Button in [_start, _stop]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		work.add_child(button)
	_start.pressed.connect(_work.bind(true))
	_stop.pressed.connect(_work.bind(false))
	_notice.name = "Notice"
	_notice.custom_minimum_size = Vector2(504, 42)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_notice)
	hide()


func present(facility: BuildingState, supplies: SupplyActions) -> void:
	_facility = facility
	_supplies = supplies
	_notice.text = "先从背包装入原料；返回岛上后加工，可离开炭窑。"
	_refresh()
	show()
	_recipe.grab_focus()


func _refresh() -> void:
	var kiln := _facility.kiln
	var sources: Dictionary[StringName, StringName] = {
		&"Pack": &"pack", &"Input": kiln.input_id, &"Output": kiln.output_id
	}
	for source: StringName in sources:
		var choice := _choices[source]
		var previous: StringName = &""
		if choice.selected >= 0:
			previous = choice.get_item_metadata(choice.selected)
		choice.clear()
		var contents := _supplies.inventory.get_inventory(sources[source])
		for item: ItemStack in contents.stacks:
			if source == &"Pack" and item.definition_id not in [&"wood", &"ore", &"charcoal"]:
				continue
			var title: String = (
				_supplies.inventory._registry.get_definition(item.definition_id).resource_name
			)
			var free := _supplies.inventory.available_quantity(sources[source], item.instance_id)
			var label := "%s ×%d" % [title, item.quantity]
			if free < item.quantity:
				label += "（预留 %d）" % (item.quantity - free)
			var index := choice.item_count
			choice.add_icon_item(ItemIcons.texture(item.definition_id), label)
			choice.set_item_metadata(index, item.instance_id)
			if item.instance_id == previous:
				choice.select(index)
		choice.disabled = choice.item_count == 0
		if choice.disabled:
			choice.text = {&"Pack": "背包没有可用原料", &"Input": "尚未装入原料", &"Output": "暂无成品"}[source]
		choice.get_parent().get_node("One").disabled = choice.item_count == 0
		choice.get_parent().get_node("All").disabled = choice.item_count == 0
	var input := _supplies.inventory.get_inventory(kiln.input_id)
	var output := _supplies.inventory.get_inventory(kiln.output_id)
	var idle := kiln.action_id == &""
	_status.text = "入料 %d / 10 格　·　出料 %d / 10 格\n" % [input.stacks.size(), output.stacks.size()]
	if idle:
		_status.text += "空闲，选择配方开始一批。"
	else:
		var action := _supplies.locks.get_action(kiln.action_id)
		_recipe.select(1 if action.parameters.recipe == "r_refine" else 0)
		var remaining := _supplies.locks.remaining(kiln.action_id)
		_status.text += (
			"加工中，剩余 %d 游戏分钟。" % ceili(remaining) if remaining > 0 else "加工待结算，请先腾出出料空间。"
		)
	_recipe.disabled = not idle
	_start.disabled = not idle
	_stop.disabled = idle


func _move(source: StringName, all_items: bool) -> void:
	if _facility.health <= 0 or _supplies.active != null:
		_notice.text = "请先完成手上的动作，并确认炭窑完好。"
		return
	var choice := _choices[source]
	if choice.selected < 0:
		return
	var kiln := _facility.kiln
	var id: StringName = choice.get_item_metadata(choice.selected)
	var containers := {&"Pack": &"pack", &"Input": kiln.input_id, &"Output": kiln.output_id}
	var amount := _supplies.inventory.available_quantity(containers[source], id) if all_items else 1
	if amount == 0:
		_notice.text = "这组原料正在加工，请先取消作业再取回。"
		return
	var result: OperationResult
	match source:
		&"Pack":
			result = kiln.deposit(id, amount)
		&"Input":
			result = kiln.withdraw_input(id, amount)
		&"Output":
			result = kiln.collect(id, amount)
	_report(result)


func _work(starting: bool) -> void:
	if _facility.health <= 0 or _supplies.active != null:
		_notice.text = "请先完成手上的动作，并确认炭窑完好。"
		return
	_report(
		(
			_facility.kiln.start(&"r_charcoal" if _recipe.selected == 0 else &"r_refine")
			if starting
			else _facility.kiln.cancel()
		)
	)


func _report(result: OperationResult) -> void:
	_refresh()
	if result.ok:
		_notice.text = "已更新原料与作业。世界暂停时加工也会暂停。"
		_supplies.feedback.emit("已处理炭窑。")
	else:
		_notice.text = (
			{
				&"no_capacity": "目标容器空间或背包负重不足，原物资保留。",
				&"reserved_items": "这份原料已预留，取消当前作业后可取回。",
				&"insufficient_items": "入料区原料不足；请按选中配方装入所需材料。",
				&"action_busy": "炭窑正在加工，完成或取消后才能换配方。",
				&"materials_changed": "作业所需原料已变化，请取消后重新装料。"
			}
			. get(result.code, "操作未完成，请检查原料数量、作业状态和容器空间。")
		)
