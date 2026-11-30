class_name SnarePanel
extends VBoxContainer

signal focus_requested

var _facility: BuildingState
var _supplies: SupplyActions
var _minute := 0.0
var _status := Label.new()
var _notice := Label.new()
var _choices: Dictionary[StringName, OptionButton] = {}


func _ready() -> void:
	add_theme_constant_override("separation", 6)
	_status.name = "Status"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	for name_text: StringName in [&"Pack", &"Berries"]:
		var choice := OptionButton.new()
		choice.name = name_text
		choice.clip_text = true
		choice.fit_to_longest_item = false
		_choices[name_text] = choice
		if name_text == &"Berries":
			choice.item_selected.connect(func(_index: int) -> void: _update_take_button())
		add_child(choice)
	var captions := {
		"Bait": {"Load": "放入所选浆果1份", "Take": "取回未用诱饵1份"},
		"Work": {"Start": "开始捕猎 / 自动续批", "Stop": "停用并保留诱饵"}
	}
	for row_name: String in captions:
		var row := HBoxContainer.new()
		row.name = row_name
		add_child(row)
		for action: String in captions[row_name]:
			var button := Button.new()
			button.name = action
			button.text = captions[row_name][action]
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			button.pressed.connect(_act.bind(action))
			row.add_child(button)
	var catch_choice := OptionButton.new()
	catch_choice.name = "Catch"
	catch_choice.clip_text = true
	catch_choice.fit_to_longest_item = false
	_choices[&"Catch"] = catch_choice
	add_child(catch_choice)
	var collect := HBoxContainer.new()
	collect.name = "Collect"
	add_child(collect)
	for all_items: bool in [false, true]:
		var button := Button.new()
		button.name = "All" if all_items else "One"
		button.text = "收取整组" if all_items else "收取1份"
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.pressed.connect(_act.bind("All" if all_items else "One"))
		collect.add_child(button)
	_notice.name = "Notice"
	_notice.custom_minimum_size = Vector2(504, 42)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_notice)
	hide()


func present(facility: BuildingState, supplies: SupplyActions, minute: float) -> void:
	_facility = facility
	_supplies = supplies
	_minute = minute
	_refresh()
	show()


func _refresh() -> void:
	var trap := _facility.snare
	var counts := {&"Berries": 0, &"Catch": 0}
	var sources: Dictionary[StringName,StringName] = {
		&"Pack": &"pack", &"Berries": trap.bait_id, &"Catch": trap.output_id
	}
	var ready := false
	for name_text: StringName in sources:
		var choice := _choices[name_text]
		var previous: StringName = (
			choice.get_item_metadata(choice.selected) if choice.selected >= 0 else &""
		)
		choice.clear()
		for stack: ItemStack in _supplies.inventory.get_inventory(sources[name_text]).stacks:
			if (
				name_text == &"Pack"
				and (stack.definition_id != &"berry" or stack.freshness_remaining_game_minutes <= 0)
			):
				continue
			var available := _supplies.inventory.available_quantity(
				sources[name_text], stack.instance_id
			)
			var label: String = (
				_supplies.inventory._registry.get_definition(stack.definition_id).resource_name
			)
			label += " ×%d" % stack.quantity
			if stack.freshness_remaining_game_minutes >= 0:
				label += " · 保鲜%.1f小时" % (stack.freshness_remaining_game_minutes / 60.0)
			if name_text == &"Berries":
				label += "（可取%d）" % available
				ready = (
					ready
					or (
						stack.definition_id == &"berry"
						and available > 0
						and stack.freshness_remaining_game_minutes > 0
					)
				)
			choice.add_item(label)
			choice.set_item_metadata(choice.item_count - 1, stack.instance_id)
			if stack.instance_id == previous:
				choice.select(choice.item_count - 1)
			if name_text in counts:
				counts[name_text] += stack.quantity
		choice.disabled = choice.item_count == 0
		if choice.disabled:
			choice.text = {&"Pack": "背包没有新鲜浆果", &"Berries": "套索内没有诱饵", &"Catch": "还没有猎获"}[name_text]
	var region := _supplies.buildings.rules.grid.snare_region(_facility.origin)
	var quota := _supplies.buildings.rules.world.snare_available(region, _minute)
	_status.text = (
		"浆果 %d/2　猎获 %d/2\n%s 今日可捕 %d/4\n" % [counts[&"Berries"], counts[&"Catch"], region, quota]
	)
	if not trap.running:
		_status.text += "已停用；开始后可以离开。"
	elif counts[&"Catch"] >= 2:
		_status.text += "猎获位已满；腐坏物也占容量。"
	elif trap.action_id == &"":
		_status.text += "等候新鲜浆果；投饵后自动续作。"
	else:
		var remaining := _supplies.locks.remaining(trap.action_id)
		_status.text += (
			"今日上限已达，等午夜额度。"
			if remaining == 0 and quota == 0
			else "本批剩余%d小时%d分钟。" % [ceili(remaining) / 60, ceili(remaining) % 60]
		)
	get_node("Bait/Load").disabled = _choices[&"Pack"].disabled or counts[&"Berries"] >= 2
	_update_take_button()
	get_node("Work/Start").disabled = trap.running or not ready or counts[&"Catch"] >= 2
	get_node("Work/Stop").disabled = not trap.running
	get_node("Collect/One").disabled = _choices[&"Catch"].disabled
	get_node("Collect/All").disabled = _choices[&"Catch"].disabled
	_notice.text = "浆果照常腐坏；停用保留未耗诱饵。生肉须尽快收走烹饪或熏制。"
	if trap.last_failure == &"materials_changed":
		_notice.text = "上一批浆果已腐坏，预留已释放。取回腐食，再补新鲜浆果。"


func _update_take_button() -> void:
	var choice := _choices[&"Berries"]
	get_node("Bait/Take").disabled = (
		choice.selected < 0
		or (
			_supplies.inventory.available_quantity(
				_facility.snare.bait_id, choice.get_item_metadata(choice.selected)
			)
			== 0
		)
	)


func focus_available() -> bool:
	for path: String in ["Collect/All", "Work/Start", "Bait/Load", "Bait/Take", "Work/Stop"]:
		var button: Button = get_node(path)
		if button.is_visible_in_tree() and not button.disabled:
			button.grab_focus()
			return true
	return false


func _act(action: String) -> void:
	if _facility.health <= 0 or _supplies.active != null:
		_notice.text = "请先完成手上的动作，并确认套索完好。"
		return
	var trap := _facility.snare
	var result: OperationResult
	var focused := get_viewport().gui_get_focus_owner()
	match action:
		"Start":
			result = trap.start()
		"Stop":
			result = trap.stop()
		_:
			var name_text: StringName = (
				&"Pack" if action == "Load" else (&"Berries" if action == "Take" else &"Catch")
			)
			var choice := _choices[name_text]
			if choice.selected < 0:
				return
			var id: StringName = choice.get_item_metadata(choice.selected)
			if action == "Load":
				result = trap.load_bait(id)
			elif action == "Take":
				result = trap.take_bait(id, 1)
			else:
				var quantity: int = (
					_supplies.inventory.get_item(trap.output_id, id).quantity
					if action == "All"
					else 1
				)
				result = trap.collect(id, quantity)
	_refresh()
	if focused is Button and not focused.disabled and focused.is_visible_in_tree():
		focused.grab_focus()
	else:
		focus_requested.emit()
	_notice.text = (
		{
			"Load": "已放入1份浆果；点击开始捕猎后，可以离开。",
			"Take": "已取回1份未用诱饵。",
			"Start": "已开启自动捕猎；返回岛上继续计时。",
			"Stop": "已停用；本批进度取消，未耗诱饵保留。",
			"One": "已收取1份猎获到背包。",
			"All": "已收取所选整组猎获到背包。"
		}[action]
		if result.ok
		else (
			{
				&"needs_bait": "先放入新鲜浆果。棕榈林的浆果丛可再生。",
				&"reserved_items": "这份浆果正在使用，先停用再取回。",
				&"no_capacity": "诱饵位或背包已满，原物资保留。",
				&"output_full": "先取走猎获；腐坏物也占容量。",
				&"wrong_material": "只接受尚未腐坏的浆果。",
				&"already_running": "套索已经开启。"
			}
			. get(result.code, "操作未完成，请检查诱饵和容量。")
		)
	)
	if result.ok:
		_supplies.feedback.emit("已处理小兽套索。")
