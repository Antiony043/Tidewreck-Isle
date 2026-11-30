class_name HeldItemControls
extends RefCounted

var session: GameSession
var panel: InventoryPanel
var bar: Quickbar
var _equipment: EquipmentControls
var _lighting := PortableLightControls.new()
var _use_down := false


func release_use() -> void:
	_use_down = false


func _init(owner: GameSession, inventory_panel: InventoryPanel, quickbar: Quickbar) -> void:
	session = owner
	panel = inventory_panel
	bar = quickbar
	_equipment = EquipmentControls.new(owner, inventory_panel)
	owner._island.add_child(_lighting)
	_lighting.attach(owner, inventory_panel)


func slot_key(event: InputEvent) -> bool:
	if not (event is InputEventKey or event is InputEventAction):
		return false
	if event.is_action_released(&"use_item"):
		_use_down = false
		return not session._camp.previewing
	if event.is_action_pressed(&"use_item") and not session._camp.previewing:
		if not _use_down and not event.is_echo():
			_use_down = true
			use_quick_item(
				session.world_display.display_to_world(
					session.world_display.make_canvas_position_local(session._cursor_ui)
				)
			)
		return true
	if event.is_action_pressed(&"toggle_light"):
		if not session.is_input_blocked():
			_lighting.toggle()
		return true
	for index: int in 6:
		if not event.is_action_pressed("quick_slot_%d" % (index + 1)):
			continue
		if panel.visible:
			if bar.bind_item(index, panel.selected_pack_id()):
				panel.get_node("%Notice").text = "已放入快捷栏 %d。" % (index + 1)
		elif not session.is_input_blocked() and not session._camp.previewing:
			bar.select_slot(index)
		return true
	return false


func world_mouse(event: InputEventMouseButton) -> bool:
	var point := session.world_display.display_to_world(
		session.world_display.make_canvas_position_local(event.position)
	)
	var held := session.supplies.inventory.get_item(&"pack", bar.slots[bar.selected])
	if held != null and held.definition_id == &"bow":
		if event.button_index == MOUSE_BUTTON_RIGHT:
			session.player.bow_aiming = (
				event.pressed
				and held.durability >= 1
				and not session.supplies.inventory.bow_is_blocked()
			)
			return true
		if event.button_index == MOUSE_BUTTON_LEFT:
			if session.supplies.active != null:
				session.combat.ranged.cancel_input()
				session._message.text = "先完成手上的动作，再拉弓。"
			else:
				var result := (
					session.combat.ranged.press(held.instance_id, point)
					if event.pressed
					else session.combat.ranged.release(point)
				)
				if not result.ok:
					session._message.text = (
						{
							&"short_draw": "松弦过早，未耗箭；至少蓄力0.25秒。",
							&"no_arrows": InputHints.text("没有可用木箭。按 {crafting}，用木2、石1、纤维1和刀具制箭。"),
							&"no_stamina": "体力不足，稍等片刻再射。",
							&"tool_unusable": "木弓已破损，带到修理台修复。",
							&"tool_reserved": "木弓正在用于其他作业。",
							&"offhand_occupied": "先在背包收起副手火炬，再拉弓；腰挂提灯可以与弓同用。"
						}
						. get(result.code, "请重新按住左键拉弓。")
					)
			return true
	if event.button_index == MOUSE_BUTTON_RIGHT:
		session.combat.set_guard(event.pressed, point, bar.slots[bar.selected])
		return true
	if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		cycle_held_or_target(-1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1, point)
		return true
	if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		# Choosing a consumable never turns a world click into eating or drinking.
		if held == null or session.definitions.get_definition(held.definition_id).melee_damage > 0:
			swing_at(point)
		return true
	return false


func cycle_held_or_target(direction: int, cursor: Vector2) -> void:
	if session.interaction.cycle_overlapping(direction, cursor):
		session.selected_target = session.interaction.cycled_id
		session._island.selected = session.world_state.entities.get_entity(session.selected_target)
	else:
		bar.select_slot(bar.selected + direction)


func use_quick_item(point: Vector2 = Vector2.ZERO) -> OperationResult:
	if session.is_input_blocked() or session._camp.previewing or session.supplies.active != null:
		return OperationResult.failure(&"input_blocked")
	var id := bar.slots[bar.selected]
	var item := session.supplies.inventory.get_item(&"pack", id)
	if item == null:
		return OperationResult.failure(&"empty_slot")
	var definition: ItemDefinition = session.definitions.get_definition(item.definition_id)
	if item.definition_id in [&"whistle", &"decoy"]:
		return session.combat.use_noisemaker(item, point)
	if item.definition_id == &"note_z01_b":
		session._show_inventory(&"")
		return session.use_item(id)
	if definition.melee_damage > 0:
		return swing_at(point)
	var result := session.supplies.use(id, &"", false, session.player.position)
	if not result.ok:
		session._show_inventory(&"")
		panel.select_pack_item(id)
		if result.code != &"unknown_effect" and result.code != &"wound_unavailable":
			panel.show_error(result.code)
	return result


func swing_at(point: Vector2) -> OperationResult:
	if session.is_input_blocked() or session._camp.previewing or session.supplies.active != null:
		return OperationResult.failure(&"input_blocked")
	var result := session.combat.start_swing(bar.slots[bar.selected], point)
	if result.code == &"no_stamina":
		session._message.text = "体力不足，稍等片刻再挥击。"
	elif result.code == &"tool_unusable":
		session._message.text = "手里的工具已破损或不可用。"
	return result


func target_prompt(target: WorldEntityState) -> String:
	var prompt := ""
	if session.supplies.active != null:
		prompt = session.supplies.action_hint()
	elif target == null:
		prompt = (
			"靠近目标按 %s 互动　·　%s 打开背包"
			% [InputHints.label(&"interact"), InputHints.label(&"inventory")]
		)
	elif not session.island_layout.portal_for(target.instance_id).is_empty():
		prompt = "%s %s" % [InputHints.label(&"interact"), session.caves.hint(target.instance_id)]
		if not session.interaction.within_reach(target):
			prompt += "　·　再靠近一些"
	else:
		var verb := "查看"
		if target.kind == &"carcass":
			verb = "打开" if target.opened else "用刀剥取"
		elif target.kind == &"arrow_drop":
			verb = "拾回"
		elif target.kind in [&"container", &"animal_remains", &"ground_bag"]:
			verb = "打开" if target.opened else "搜索"
		elif (
			target.kind == &"facility"
			and session.buildings.facilities[target.instance_id].definition_id == &"b_chest"
		):
			verb = "打开"
		elif target.kind in [&"creek", &"sea"]:
			verb = "取水"
		elif target.kind == &"tree":
			verb = (
				(
					"树桩 · 再过 %d 小时成材"
					% maxi(0, ceili((target.regrow_at - session.world_clock.game_minutes) / 60.0))
				)
				if target.depleted
				else "用斧伐木"
			)
		elif target.kind == &"gather":
			verb = session.supplies.gather_prompt(
				target,
				session.world_clock.game_minutes,
				session.tide.is_low_tide(session.world_clock.game_minutes)
			)
		prompt = "%s  %s · %s" % [InputHints.label(&"interact"), verb, target.display_name]
		if not session.interaction.within_reach(target):
			prompt += "　·　再靠近一些"
		if session.interaction.cycled_id != &"":
			prompt += "　滚轮切换目标"
	if session.combat.ranged.draw_id != &"":
		prompt = (
			"拉弓 %d%% · 松开左键射出（木箭1 / 体力8）　" % int(session.combat.ranged.charge / 0.6 * 100) + prompt
		)
	else:
		var carried := session.supplies.lights.current_item()
		if carried != null:
			prompt += (
				"　%s %s · 余%d分"
				% [
					InputHints.label(&"toggle_light"),
					"熄灯" if session.supplies.lights.lit else "点亮",
					ceili(session.supplies.lights.fuel(carried.instance_id))
				]
			)
	return prompt


func take_all_items() -> OperationResult:
	var other := panel.other_id
	if not panel.visible or other == &"" or session.manual_paused or session.focus_paused:
		return OperationResult.failure(&"container_closed")
	var before := 0
	for stack: ItemStack in session.supplies.inventory.get_inventory(other).stacks:
		before += stack.quantity
	var result := session.supplies.inventory.transfer_all(other, &"pack")
	if result.ok:
		var remaining := 0
		for stack: ItemStack in session.supplies.inventory.get_inventory(other).stacks:
			remaining += stack.quantity
		session._update_load()
		present_inventory(&"" if session.ground_items.reclaim_empty(other) else other)
		panel.get_node("%Notice").text = (
			"已拿取 %d 件%s"
			% [before - remaining, "，其余留在原处（容量或预留限制）。" if remaining > 0 else "，外部容器已取空。"]
		)
	else:
		panel.show_error(result.code)
	return result


func transfer_item(source: StringName, id: StringName, quantity: int) -> OperationResult:
	var other := panel.other_id
	if not panel.visible or other == &"" or source not in [other, &"pack"]:
		return OperationResult.failure(&"container_closed")
	var result := session.supplies.inventory.transfer_available(
		source, other if source == &"pack" else &"pack", id, quantity
	)
	if result.ok:
		session._update_load()
		present_inventory(&"" if session.ground_items.reclaim_empty(other) else other)
		if result.code == &"partial_transfer":
			panel.get_node("%Notice").text = "已转移能装下的部分，剩余物品保留在原处。"
	else:
		panel.show_error(result.code)
	return result


func drop_to_ground(id: StringName, quantity: int) -> OperationResult:
	var result := session.ground_items.drop_from_pack(id, quantity)
	if result.ok:
		session._update_load()
		present_inventory(panel.other_id)
		panel.get_node("%Notice").text = (
			"已放到脚边 %d 件，按 %s 可打开地面袋。" % [quantity, InputHints.label(&"interact")]
		)
	else:
		panel.show_error(result.code)
	return result


func merge_ground_bags(source: StringName, target: StringName) -> OperationResult:
	var destination := session.supplies.inventory.get_inventory(target)
	var before := 0
	if destination != null:
		for stack: ItemStack in destination.stacks:
			before += stack.quantity
	var result := session.ground_items.merge_available(source, target)
	if result.ok:
		var after := 0
		for stack: ItemStack in session.supplies.inventory.get_inventory(target).stacks:
			after += stack.quantity
		session._update_load()
		present_inventory(target)
		panel.get_node("%Notice").text = (
			"合并了 %d 件%s"
			% [after - before, "，其余留在原袋。" if result.code == &"partial_transfer" else "。"]
		)
	else:
		panel.show_error(result.code)
	return result


func split_item(source: StringName, id: StringName, quantity: int) -> OperationResult:
	if not panel.visible or source not in [&"pack", panel.other_id]:
		return OperationResult.failure(&"container_closed")
	var result := session.supplies.inventory.split(source, id, quantity)
	if result.ok:
		session._show_inventory(panel.other_id)
		panel.get_node("%Notice").text = "已拆分 %d 件，仍保留在原物品栏。" % quantity
	else:
		panel.show_error(result.code)
	return result


func present_inventory(other: StringName) -> void:
	var cache := session.supplies.inventory.get_inventory(other)
	var title := (
		session.world_state.entities.get_entity(other).display_name if cache != null else ""
	)
	if cache != null:
		for item: ItemStack in cache.stacks:
			if item.definition_id == &"note_z01_b":
				session.expedition.discover(item.definition_id)
		var facility: BuildingState = session.buildings.facilities.get(other)
		if (
			(facility != null and facility.definition_id == &"b_chest")
			or session.world_state.entities.get_entity(other).kind == &"ground_bag"
		):
			title += "　%d / %d 格" % [cache.stacks.size(), cache.slot_limit]
			session._prompt.text = "已打开 · " + title
		else:
			session._prompt.text = "已搜索 · " + title
		session._message.text = ""
	panel.present(
		session.supplies.inventory.get_inventory(&"pack"),
		cache,
		title,
		session.definitions,
		session.survival_state.wounds,
		(
			session.world_state.entities.get_entity(session.water_source).display_name
			if session.water_source != &""
			else ""
		)
	)
	var is_ground_bag := (
		cache != null and session.world_state.entities.get_entity(other).kind == &"ground_bag"
	)
	var neighbors: Array[Dictionary] = []
	if is_ground_bag:
		neighbors = session.ground_items.nearby_entries(other)
	panel.refresh_ground_options(other if is_ground_bag else &"", neighbors)
	session._island.set_open_container(other)
	session._apply_pause()
