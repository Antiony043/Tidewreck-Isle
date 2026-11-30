extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _available(s: GameSession) -> bool:
	assert_not_null(s.definitions.get_definition(&"r_repair_light"), "修理台需要真实的轻型修理配方")
	return s.definitions.get_definition(&"r_repair_light") != null


func _stock(s: GameSession, id: StringName, amount: int, durability := 0.0) -> StringName:
	var stack := ItemStack.new()
	stack.instance_id = s.supplies.inventory._new_instance_id()
	stack.definition_id = id
	stack.quantity = amount
	stack.durability = durability
	assert_true(s.supplies.inventory.add(&"pack", stack).ok)
	return stack.instance_id


func _bench(s: GameSession) -> StringName:
	for row: Array in [[&"wood", 10], [&"scrap", 8], [&"copper_wire", 2]]:
		_stock(s, row[0], row[1])
	s.player.position = s.world_state.entities.get_entity(&"fishing_manual").position
	assert_true(s.inspect_target(&"fishing_manual").ok)
	s._journal.dismiss()
	s.player.position = s.grid.cell_to_world(Vector2i(250, 414))
	assert_true(s.start_building(&"b_repair_bench", Vector2i(250, 413), 0).ok)
	s.advance_simulation(45.1)
	return s.buildings.facilities.keys().back()


func _select_repair(s: GameSession, bench: StringName) -> void:
	assert_true(s.inspect_target(bench).ok)
	var list: ItemList = s._craft_panel.get_node("%Recipes")
	for index: int in list.item_count:
		if list.get_item_metadata(index) == &"r_repair_light":
			list.select(index)
			list.item_selected.emit(index)
			return
	fail_test("修理台列表未提供轻型工具修理")


func test_repair_panel_preserves_identity_quickbar_and_partial_action_across_disk() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _available(s):
		return
	var bench := _bench(s)
	var pick := _stock(s, &"pickaxe", 1)
	_stock(s, &"scrap", 2)
	_stock(s, &"fiber", 4)
	assert_true(s._quickbar.bind_item(2, pick))
	_select_repair(s, bench)
	var targets: OptionButton = s._craft_panel.get_node("%Targets")
	assert_eq(targets.item_count, 1)
	assert_eq(targets.get_item_metadata(0), pick)
	assert_string_contains(s._craft_panel.get_node("%Output").text, "0 → 50")
	var unchanged := s.supplies.inventory.to_snapshot()
	s._craft_panel._select(1)
	assert_eq(s.supplies.inventory.to_snapshot(), unchanged, "预览不修改耐久或材料")
	s._craft_panel.get_node("%Make").pressed.emit()
	assert_not_null(s.supplies.active)
	var action_id := s.supplies.active.action_id
	assert_eq(s.supplies.inventory.available_quantity(&"pack", pick), 0)
	assert_false(s.supplies.inventory.transfer(&"pack", &"coast_crate_01", pick, 1).ok)
	s.advance_simulation(6.0)
	assert_eq(s.supplies.inventory.get_item(&"pack", pick).durability, 0.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	assert_eq(s.supplies.active.action_id, action_id)
	assert_almost_eq(s.supplies.locks.remaining(action_id), 6.0, 0.0001)
	s.advance_simulation(9.1)
	assert_null(s.supplies.active)
	assert_eq(s.supplies.inventory.get_item(&"pack", pick).durability, 50.0)
	assert_eq(s._quickbar.slots[2], pick)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"scrap", 0), 1)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"fiber", 0), 2)
	assert_true(s.supplies.locks.complete(action_id).ok)
	assert_eq(s.supplies.inventory.get_item(&"pack", pick).durability, 50.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	assert_eq(app.active_session.supplies.inventory.get_item(&"pack", pick).durability, 50.0)
	assert_eq(app.active_session._quickbar.slots[2], pick)
	await get_tree().process_frame


func test_repair_target_preview_updates_caps_gain_and_requires_the_actual_bench() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _available(s):
		return
	var bench := _bench(s)
	var damaged := _stock(s, &"pickaxe", 1, 80.0)
	var broken := _stock(s, &"stone_knife", 1)
	_stock(s, &"drill", 1, 30.0)
	_stock(s, &"scrap", 1)
	_stock(s, &"fiber", 2)
	_select_repair(s, bench)
	var targets: OptionButton = s._craft_panel.get_node("%Targets")
	assert_eq(targets.item_count, 2, "满耐久工具不列为修理目标")
	assert_string_contains(s._craft_panel.get_node("%Output").text, "80 → 100")
	targets.select(1)
	targets.item_selected.emit(1)
	assert_string_contains(s._craft_panel.get_node("%Output").text, "0 → 20")
	assert_eq(targets.get_item_metadata(1), broken)
	s.close_crafting()
	assert_eq(
		s.supplies.start_craft(&"r_repair_light", &"", s.player.position, &"", &"", damaged).code,
		&"requires_bench"
	)
	_select_repair(s, bench)
	assert_true(s.start_crafting(&"r_repair_light", &"", damaged).ok)
	s.advance_simulation(3.0)
	s.player.position += Vector2.RIGHT
	s.advance_simulation(0.1)
	assert_null(s.supplies.active)
	assert_eq(s.supplies.inventory.get_item(&"pack", damaged).durability, 80.0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"scrap", 0), 1)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"fiber", 0), 2)
	_select_repair(s, bench)
	assert_true(s.start_crafting(&"r_repair_light", &"", damaged).ok)
	s.advance_simulation(15.1)
	assert_eq(s.supplies.inventory.get_item(&"pack", damaged).durability, 100.0)
	await get_tree().process_frame


func test_forged_repair_target_or_materials_cannot_replace_the_running_session() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _available(s):
		return
	var bench := _bench(s)
	var pick := _stock(s, &"pickaxe", 1, 10.0)
	var other := _stock(s, &"stone_axe", 1, 5.0)
	_stock(s, &"scrap", 1)
	_stock(s, &"fiber", 2)
	_select_repair(s, bench)
	assert_true(s.start_crafting(&"r_repair_light", &"", pick).ok)
	s.advance_simulation(1.5)
	var before := SessionRestorer.capture(s)
	for defect: String in [
		"missing_target", "other_target", "missing_tool_lock", "cost", "no_bench", "full_tool"
	]:
		var bad := before.duplicate(true)
		for action: Dictionary in bad.supplies.actions:
			if action.action_id != bad.active:
				continue
			match defect:
				"missing_target":
					action.parameters.erase("repair_target")
				"other_target":
					action.parameters.repair_target = String(other)
				"missing_tool_lock":
					action.reservations = action.reservations.filter(
						func(line: Dictionary) -> bool:
							return line.material_instance_id != String(pick)
					)
				"cost":
					for line: Dictionary in action.reservations:
						if line.expected_definition_id == "fiber":
							line.quantity = 1
				"no_bench":
					action.parameters.erase("bench")
				"full_tool":
					for container: Dictionary in bad.supplies.inventory.inventories:
						for stack: Dictionary in container.stacks:
							if stack.instance_id == String(pick):
								stack.durability = 100.0
			bad.supplies.inventory.reservations[bad.active] = action.reservations.duplicate(true)
		assert_true(app.saves.write_slot(1, "manual_1", bad).ok)
		assert_false(app.load_game("manual_1").ok, defect)
		assert_same(app.active_session, s)
		assert_eq(SessionRestorer.capture(s), before)
	await get_tree().process_frame
