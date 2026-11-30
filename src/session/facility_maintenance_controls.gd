class_name FacilityMaintenanceControls
extends ColorRect

var shortcut := Button.new()
var facility_id: StringName = &""
var _session: GameSession
var _camp_shortcut: Button
var _title := Label.new()
var _status := Label.new()
var _cost := Label.new()
var _repair := Button.new()
var _dismantle := Button.new()
var _recover := Button.new()
var _notice := Label.new()
var _recovery := VBoxContainer.new()
var _items := OptionButton.new()
var _liquids := OptionButton.new()
var _vessels := OptionButton.new()
var _recovering := false
var _confirmation: StringName = &""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Color(0.014, 0.038, 0.046, 0.82)
	var center := CenterContainer.new()
	center.name = "Center"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var paper := PanelContainer.new()
	paper.name = "Paper"
	paper.custom_minimum_size = Vector2(660, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("12282b")
	style.border_width_top = 3
	style.border_color = Color("d1b078")
	style.content_margin_left = 28
	style.content_margin_right = 28
	style.content_margin_top = 24
	style.content_margin_bottom = 24
	paper.add_theme_stylebox_override("panel", style)
	center.add_child(paper)
	var rows := VBoxContainer.new()
	rows.name = "Rows"
	rows.add_theme_constant_override("separation", 14)
	paper.add_child(rows)
	_title.add_theme_font_size_override("font_size", 32)
	_status.name = "Status"
	_cost.name = "Cost"
	_repair.name = "Repair"
	_repair.text = "维修设施 · 10 分钟"
	_repair.custom_minimum_size.y = 44
	_repair.pressed.connect(_begin_repair)
	_dismantle.name = "Dismantle"
	_dismantle.pressed.connect(_begin_dismantle)
	_recover.name = "Recover"
	_recover.text = "取回物资 / 停工清空"
	_recover.pressed.connect(
		func() -> void:
			_recovering = true
			_refresh()
	)
	_recovery.name = "Recovery"
	_recovery.add_theme_constant_override("separation", 8)
	_notice.name = "Notice"
	_notice.custom_minimum_size.x = 600
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.add_theme_font_size_override("font_size", 19)
	var back := Button.new()
	back.name = "Back"
	back.pressed.connect(_back)
	for control: Control in [
		_title, _status, _cost, _repair, _dismantle, _recover, _recovery, _notice, back
	]:
		rows.add_child(control)
	var stop := Button.new()
	stop.name = "Stop"
	stop.text = "停止作业 / 熄火（保留物资）"
	stop.pressed.connect(_stop)
	_recovery.add_child(stop)
	_items.name = "Items"
	_items.item_selected.connect(func(_index: int) -> void: _update_take_buttons())
	_recovery.add_child(_items)
	var take := HBoxContainer.new()
	take.name = "Take"
	_recovery.add_child(take)
	for all_items: bool in [false, true]:
		var button := Button.new()
		button.name = "All" if all_items else "One"
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_take.bind(all_items))
		take.add_child(button)
	_liquids.name = "Liquids"
	_vessels.name = "Vessels"
	_recovery.add_child(_liquids)
	_recovery.add_child(_vessels)
	var draw := HBoxContainer.new()
	draw.name = "Draw"
	_recovery.add_child(draw)
	for litres: float in [0.25, 1.0]:
		var button := Button.new()
		button.name = "Quarter" if litres == 0.25 else "Litre"
		button.text = "装入水具 %.2f L" % litres
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_draw_water.bind(litres))
		draw.add_child(button)
	var discard := Button.new()
	discard.name = "Discard"
	discard.pressed.connect(_discard)
	_recovery.add_child(discard)
	hide()


func attach(session: GameSession) -> void:
	_session = session
	session._camp.lookout_requested.connect(_survey_from_lookout)
	session.add_child(shortcut)
	session.add_child(self)
	shortcut.name = "FacilityMaintenanceShortcut"
	shortcut.text = "维护设施"
	shortcut.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	shortcut.pressed.connect(func() -> void: present(facility_id))
	shortcut.hide()
	_camp_shortcut = session._camp.get_node("%Maintenance")
	_camp_shortcut.pressed.connect(func() -> void: present(_session._camp.facility_id))
	session.buildings.contents.changed.connect(session._island.refresh_facility)
	session.buildings.destroyed.connect(_destroyed)
	session.buildings.removed.connect(session._island.remove_facility)
	session.buildings.is_in_use = func(id: StringName) -> bool:
		return (
			session.expedition.rescue.status == &"signaling"
			and session.bay.fire != null
			and session.bay.fire.instance_id == id
		)


func inspect(id: StringName) -> void:
	var facility: BuildingState = _session.buildings.facilities[id]
	if facility.health <= 0 or facility.definition_id == &"b_barricade":
		present(id)
	elif facility.definition_id == &"b_chest":
		_session._show_inventory(id)
	elif facility.definition_id in [&"b_repair_bench", &"b_workbench"]:
		_session._craft_panel.present(
			_session.supplies.crafting,
			&"",
			&"",
			_session.supplies.inventory.get_inventory(&"pack"),
			id,
			facility.definition_id
		)
		_session._apply_pause()
	elif facility.definition_id == &"b_radio_desk":
		_session.relay.present(&"radio_desk", &"", false, id)
	else:
		_session._camp.inspect_facility(
			facility,
			_session.expedition.rescue.status,
			_session.bay.fire == facility,
			_session.world_clock.game_minutes
		)


func _survey_from_lookout(id: StringName) -> OperationResult:
	var s := _session
	var facility: BuildingState = s.buildings.facilities.get(id)
	if (
		facility == null
		or facility.definition_id != &"b_lookout"
		or facility.health <= 0
		or not s._camp.visible
		or s._camp.facility_id != id
		or s.manual_paused
		or s.focus_paused
		or s.supplies.active != null
	):
		s._camp.get_node("%Stock").text = "请先完成手上动作，确认观察台完好并位于入口。"
		return OperationResult.failure(&"lookout_unavailable")
	var reach := s.buildings.evaluate_reach(id, s.player.position)
	if not reach.ok:
		s._camp.get_node("%Stock").text = (
			"请回到观察台的入口，再进行远望。" if reach.code == &"out_of_range" else "入口被遮挡，请换个位置。"
		)
		return reach
	var definition: BuildingDefinition = s.definitions.get_definition(facility.definition_id)
	var area := PlacementRules.footprint(definition, facility.origin, facility.facing)
	var center := (Vector2(area.position) + Vector2(area.size) * 0.5) * WorldGrid.CELL_SIZE
	var added := s.expedition.survey_landmarks(center, s.island_layout)
	s._camp.dismiss()
	s.relay.present(&"", &"", true)
	s._journal.get_node("%MapLegend").text += ("\n本次远望新增%d处。" % added)
	return OperationResult.success([id])


func _destroyed(facility: BuildingState) -> void:
	_session.supplies.cancel_for_facility(facility.instance_id)
	_session._island.refresh_facility(facility)


func handle_input(event: InputEvent) -> bool:
	if not visible:
		return false
	if event.is_action_pressed(&"pause"):
		_back()
		get_viewport().set_input_as_handled()
	return true


func sync_shortcut() -> void:
	_camp_shortcut.hide()
	if visible:
		shortcut.hide()
		return
	facility_id = &""
	var close: Button
	if _session._camp.visible:
		facility_id = _session._camp.facility_id
	elif _session._craft_panel.visible:
		facility_id = _session._craft_panel.bench_id
		close = _session._craft_panel.get_node("%Close")
	elif _session._inventory_panel.visible:
		facility_id = _session._inventory_panel.other_id
		close = _session._inventory_panel.get_node("%Close")
	elif _session._journal.visible:
		facility_id = _session._journal.facility_id
		close = _session._journal.get_node("%CloseBook")
	shortcut.visible = (
		_session.buildings.facilities.has(facility_id)
		and not _session.manual_paused
		and not _session.focus_paused
		and _session.survival_state.health > 0
	)
	if _session._camp.visible:
		_camp_shortcut.visible = shortcut.visible
		shortcut.hide()
	elif shortcut.visible:
		if shortcut.get_parent() != close.get_parent():
			shortcut.reparent(close.get_parent(), false)
		shortcut.add_theme_font_size_override("font_size", close.get_theme_font_size("font_size"))
		shortcut.custom_minimum_size.y = close.custom_minimum_size.y


func present(id: StringName) -> void:
	_session._camp.dismiss()
	_session.close_crafting()
	_session.close_inventory()
	_session._journal.dismiss()
	facility_id = id
	_recovering = false
	_refresh()
	show()
	_session._apply_pause()


func _refresh() -> void:
	_confirmation = &""
	var facility: BuildingState = _session.buildings.facilities[facility_id]
	var definition: BuildingDefinition = _session.definitions.get_definition(facility.definition_id)
	_title.text = (
		definition.resource_name
		+ ("残骸" if facility.health <= 0 else "")
		+ (" · 回收" if _recovering else " · 维护")
	)
	for control: Control in [_status, _cost, _repair, _dismantle, _recover]:
		control.visible = not _recovering
	_recovery.visible = _recovering
	get_node("Center/Paper/Rows/Back").text = (
		InputHints.text("返回维护 [{pause}]") if _recovering else InputHints.text("返回岛上 [{pause}]")
	)
	var contents := _session.buildings.contents
	var busy: bool = (
		_session.supplies.active != null or _session.buildings.is_in_use.call(facility_id)
	)
	if _recovering:
		_refresh_contents(facility, busy)
		restore_focus()
		return
	var after := minf(definition.max_health, facility.health + 100.0)
	_status.text = "耐久 %.0f / %.0f　→　%.0f" % [facility.health, definition.max_health, after]
	var counts := _session.supplies.crafting.ingredient_counts(&"")
	_cost.text = "维修：木料 %d / 2　·　废金属 %d / 1" % [counts.get(&"wood", 0), counts.get(&"scrap", 0)]
	_repair.disabled = (
		facility.health <= 0
		or facility.health >= definition.max_health
		or counts.get(&"wood", 0) < 2
		or counts.get(&"scrap", 0) < 1
		or busy
	)
	_dismantle.text = "清理残骸 · 10 分钟" if facility.health <= 0 else "拆除设施 · 返还75%建材"
	_dismantle.disabled = (
		busy or not _session.buildings.evaluate_dismantle(facility_id, _session.player.position).ok
	)
	_recover.disabled = busy
	_notice.text = "维修恢复100耐久并封顶。拆除前须清空；原地作业，移动或受伤取消。"
	if facility.definition_id == &"b_barricade" and facility.health > 0:
		_notice.text = "阻挡并延缓进路，敌人可攻击摧毁；接触不造成伤害。\n" + _notice.text
	if not contents.is_empty(facility):
		_notice.text = "请先取回物资并停工清空，再拆除或清理。"
	elif facility.health <= 0:
		_notice.text = "残骸不再生产；清理后可重新建造，不返还已毁建材。"
	if facility.health <= 0:
		_status.text = "已损毁 · 回收物资后清理"
		_cost.hide()
		_repair.hide()
	if busy:
		_notice.text = "先结束当前动作；用于接应的火盆须先取消本次信号。"
	restore_focus()


func _refresh_contents(facility: BuildingState, busy: bool) -> void:
	var contents := _session.buildings.contents
	_recovery.get_node("Stop").disabled = busy or not contents.is_working(facility)
	var previous_item: Dictionary = (
		_items.get_item_metadata(_items.selected) if _items.selected >= 0 else {}
	)
	var previous_index := _items.selected
	_items.clear()
	var retained := -1
	for row: Dictionary in contents.items(facility):
		var title: String = _session.definitions.get_definition(row.definition).resource_name
		var label := "%s ×%d（可取%d）" % [title, row.quantity, row.available]
		if row.kind == &"crop":
			label += " · 附带种子%d" % (2 if row.definition == &"root_crop" else 1)
		_items.add_item(label)
		_items.set_item_metadata(_items.item_count - 1, row)
		if (
			row.kind == previous_item.get("kind")
			and row.source == previous_item.get("source")
			and row.instance == previous_item.get("instance")
		):
			retained = _items.item_count - 1
	if _items.item_count > 0:
		_items.select(
			retained if retained >= 0 else clampi(previous_index, 0, _items.item_count - 1)
		)
	_items.disabled = _items.item_count == 0 or busy
	if _items.item_count == 0:
		_items.text = "没有可回收物品"
	_update_take_buttons()
	var previous_liquid: StringName = (
		_liquids.get_item_metadata(_liquids.selected) if _liquids.selected >= 0 else &""
	)
	_liquids.clear()
	for row: Dictionary in contents.liquids(facility):
		var title: String = _session.definitions.get_definition(row.definition).resource_name
		_liquids.add_item("%s %.2f L" % [title, row.volume])
		_liquids.set_item_metadata(_liquids.item_count - 1, row.kind)
		if row.kind == previous_liquid:
			_liquids.select(_liquids.item_count - 1)
	var previous_vessel: StringName = (
		_vessels.get_item_metadata(_vessels.selected) if _vessels.selected >= 0 else &""
	)
	_vessels.clear()
	for stack: ItemStack in _session.supplies.inventory.get_inventory(&"pack").stacks:
		var definition: ItemDefinition = _session.definitions.get_definition(stack.definition_id)
		if definition.liquid_capacity_l > 0:
			_vessels.add_item(
				(
					"%s · %.2f / %.2f L"
					% [
						definition.resource_name,
						stack.liquid_volume_l,
						definition.liquid_capacity_l
					]
				)
			)
			_vessels.set_item_metadata(_vessels.item_count - 1, stack.instance_id)
			if stack.instance_id == previous_vessel:
				_vessels.select(_vessels.item_count - 1)
	_liquids.disabled = _liquids.item_count == 0 or busy
	if _liquids.item_count == 0:
		_liquids.text = "没有剩余液体"
	if _vessels.item_count == 0:
		_vessels.text = "背包没有水具"
	_vessels.disabled = _vessels.item_count == 0 or busy
	for button: Button in _recovery.get_node("Draw").get_children():
		button.disabled = _liquids.disabled or _vessels.disabled
	var discard: Button = _recovery.get_node("Discard")
	discard.text = "倒空余液 / 舍弃余烬与未成熟作物"
	discard.disabled = (
		busy
		or contents.is_working(facility)
		or not contents.items(facility).is_empty()
		or contents.is_empty(facility)
	)
	_notice.text = "整件物资与成熟作物优先回收。作物成批含种子；半燃木不返整木，未成熟作物清除不返种。"
	if facility.definition_id == &"b_lamp_post":
		_notice.text = "灯架余量 %d 分钟。关灯可保留；燃过的木炭不返整炭，舍弃余烬须确认。" % ceili(facility.fuel_minutes)


func _update_take_buttons() -> void:
	var one: Button = _recovery.get_node("Take/One")
	var all_items: Button = _recovery.get_node("Take/All")
	one.text = "取回 1 份"
	all_items.text = "取回整组"
	one.disabled = _items.disabled
	all_items.disabled = _items.disabled
	if not _items.disabled:
		var row: Dictionary = _items.get_item_metadata(_items.selected)
		one.disabled = row.batch or row.available <= 0
		all_items.disabled = row.available <= 0
		all_items.text = (
			"收取这一批（含种子）" if row.kind == &"crop" else ("收取这一批" if row.batch else "取回可用整组")
		)


func _can_change() -> bool:
	if _session.supplies.active != null or _session.buildings.is_in_use.call(facility_id):
		_notice.text = "先结束当前动作或取消接应信号。"
		return false
	return true


func _stop() -> void:
	if _can_change():
		_report(_session.buildings.contents.stop(_session.buildings.facilities[facility_id]))


func _take(all_items: bool) -> void:
	if not _can_change() or _items.selected < 0:
		return
	var row: Dictionary = _items.get_item_metadata(_items.selected)
	_report(
		_session.buildings.contents.recover(
			_session.buildings.facilities[facility_id],
			row.kind,
			row.source,
			row.instance,
			row.available if all_items else 1
		)
	)


func _draw_water(litres: float) -> void:
	if not _can_change() or _liquids.selected < 0 or _vessels.selected < 0:
		return
	_report(
		_session.buildings.contents.draw(
			_session.buildings.facilities[facility_id],
			_liquids.get_item_metadata(_liquids.selected),
			_vessels.get_item_metadata(_vessels.selected),
			litres
		)
	)


func _discard() -> void:
	if not _can_change():
		return
	if _confirmation != &"discard":
		_confirmation = &"discard"
		_recovery.get_node("Discard").text = "确认舍弃余液、余烬与未成熟作物"
		_notice.text = InputHints.text("此操作不会返还水或种子。可先用水具取走液体；按 {pause} 取消确认。")
		return
	_report(
		_session.buildings.contents.discard_remainders(
			_session.buildings.facilities[facility_id], true
		)
	)


func _begin_dismantle() -> void:
	if not _can_change():
		return
	if _confirmation != &"dismantle":
		_confirmation = &"dismantle"
		var refunds: Array[String] = []
		for stack: ItemStack in _session.buildings.refund_for(facility_id):
			refunds.append(
				(
					"%s ×%d"
					% [
						_session.definitions.get_definition(stack.definition_id).resource_name,
						stack.quantity
					]
				)
			)
		_notice.text = (
			("返还：" + "、".join(refunds) if not refunds.is_empty() else "清理残骸不返建材。")
			+ InputHints.text(" 作业完成会移除设施；按 {pause} 取消确认。")
		)
		_dismantle.text = "确认拆除 / 清理 · 10 分钟"
		return
	var result := _session.supplies.start_dismantle(facility_id, _session.player.position)
	if result.ok:
		dismiss()
	else:
		_report(result)


func _begin_repair() -> void:
	var result := _session.supplies.start_facility_repair(facility_id, _session.player.position)
	if result.ok:
		dismiss()
	else:
		_report(result)


func _report(result: OperationResult) -> void:
	var focused := get_viewport().gui_get_focus_owner()
	_session._update_load()
	_refresh()
	if focused is Button and not focused.disabled and focused.is_visible_in_tree():
		focused.grab_focus()
	_notice.text = (
		"物资与设施状态已更新。"
		if result.ok
		else (
			{
				&"no_capacity": "背包或水具空间不足，原物资保留。",
				&"mixed_liquids": "水具中有不同液体，请换空容器。",
				&"reserved_items": "原料正在使用，先停工作业。",
				&"insufficient_liquid": "这里的液体不足所选数量。",
				&"facility_not_empty": "先取空所有物资、液体、燃料与作业。",
				&"facility_in_use": "设施仍在使用，请先结束作业。",
				&"recover_items_first": "先回收整件物资和成熟产出。",
				&"production_running": "先停止生产或熄火。",
				&"insufficient_items": "需要木料2、废金属1。",
				&"out_of_range": "请靠近设施入口。",
				&"occluded": "入口被遮挡，换个位置。",
				&"facility_full": "设施完好，无需维修。",
				&"facility_ruined": "残骸不能维修，回收后清理。"
			}
			. get(result.code, "操作未完成，原物资保留。")
		)
	)


func restore_focus() -> void:
	if visible:
		if not _recovering and not _repair.disabled:
			_repair.grab_focus()
		else:
			get_node("Center/Paper/Rows/Back").grab_focus()


func _back() -> void:
	if _confirmation != &"":
		_refresh()
	elif _recovering:
		_recovering = false
		_refresh()
	else:
		dismiss()


func dismiss() -> void:
	hide()
	facility_id = &""
	_session._apply_pause()
