class_name FishTrapPanel
extends VBoxContainer

var _facility: BuildingState
var _supplies: SupplyActions
var _minute := 0.0
var _status := Label.new()
var _items := OptionButton.new()
var _notice := Label.new()


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	_status.name = "Status"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	var rows := {
		"Bait": {"Add": "放入鱼饵 ×1", "Take": "取回闲置鱼饵 ×1"},
		"Work": {"Start": "开始捕鱼 / 自动续批", "Stop": "停机，保留鱼饵"}
	}
	for row_name: String in rows:
		var row := HBoxContainer.new()
		row.name = row_name
		add_child(row)
		for action: String in rows[row_name]:
			var button := Button.new()
			button.name = action
			button.text = rows[row_name][action]
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			button.pressed.connect(_act.bind(action))
			row.add_child(button)
	_items.name = "Items"
	_items.clip_text = true
	_items.fit_to_longest_item = false
	add_child(_items)
	var collect := HBoxContainer.new()
	collect.name = "Collect"
	add_child(collect)
	for all_items: bool in [false, true]:
		var button := Button.new()
		button.name = "All" if all_items else "One"
		button.text = "收取整组" if all_items else "收取 1"
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.pressed.connect(_act.bind("All" if all_items else "One"))
		collect.add_child(button)
	_notice.name = "Notice"
	_notice.custom_minimum_size = Vector2(504, 45)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_notice)
	hide()


func present(facility: BuildingState, supplies: SupplyActions, minute: float) -> void:
	_facility = facility
	_supplies = supplies
	_minute = minute
	_notice.text = "鱼饵 1、6 小时 → 生鱼 1。笼中渔获也会腐坏。"
	_refresh()
	show()
	get_node("Bait/Add").grab_focus()


func _refresh() -> void:
	var trap := _facility.fish_trap
	var region: StringName = _supplies.buildings.rules.grid.fishing_anchors[_facility.origin]
	_status.text = (
		"鱼饵 %d / 4　渔获 %d / 4\n%s 今日余量 %d / 8\n"
		% [
			trap.bait,
			trap.catch_count(),
			region,
			_supplies.buildings.rules.world.fish_available(region, _minute)
		]
	)
	_status.text += (
		"本批剩余 %d 分钟；缺饵、满笼或配额用尽时等待。" % ceili(trap.remaining) if trap.running else "已停机，开始后可离开。"
	)
	var selected: StringName = (
		_items.get_item_metadata(_items.selected) if _items.selected >= 0 else &""
	)
	_items.clear()
	for item: ItemStack in _supplies.inventory.get_inventory(trap.output_id).stacks:
		var title: String = (
			_supplies.inventory._registry.get_definition(item.definition_id).resource_name
		)
		var label := "%s ×%d" % [title, item.quantity]
		if item.freshness_remaining_game_minutes >= 0:
			label += "　剩余约 %d 小时" % ceili(item.freshness_remaining_game_minutes / 60.0)
		_items.add_item(label)
		_items.set_item_metadata(_items.item_count - 1, item.instance_id)
		if item.instance_id == selected:
			_items.select(_items.item_count - 1)
	_items.disabled = _items.item_count == 0
	get_node("Collect/One").disabled = _items.disabled
	get_node("Collect/All").disabled = _items.disabled
	get_node("Work/Start").disabled = trap.running
	get_node("Work/Stop").disabled = not trap.running


func _act(action: String) -> void:
	if _facility.health <= 0 or _supplies.active != null:
		_notice.text = "请先完成手上的动作，并确认捕鱼笼完好。"
		return
	var trap := _facility.fish_trap
	var result: OperationResult
	match action:
		"Add":
			result = trap.add_bait()
		"Take":
			result = trap.take_bait()
		"Start":
			result = trap.start()
		"Stop":
			result = trap.stop()
		_:
			if _items.selected < 0:
				return
			var id: StringName = _items.get_item_metadata(_items.selected)
			var amount := (
				_supplies.inventory.get_item(trap.output_id, id).quantity if action == "All" else 1
			)
			result = trap.collect(id, amount)
	_refresh()
	_notice.text = (
		"已处理鱼饵与渔获；返回岛上后继续计时。"
		if result.ok
		else (
			{
				&"needs_bait": InputHints.text("鱼饵不足。按 {crafting} 用贝肉或腐食制作。"),
				&"reserved_items": "这一份鱼饵正在使用，请先停机再取回。",
				&"no_capacity": "饵仓或背包空间不足，原物资保留。",
				&"catch_full": "渔获已满，请先收取；腐食也占容量。",
				&"action_busy": "捕鱼笼已经开启。"
			}
			. get(result.code, "操作未完成，请检查背包与捕鱼笼状态。")
		)
	)
	if result.ok:
		_supplies.feedback.emit("已处理捕鱼笼。")
