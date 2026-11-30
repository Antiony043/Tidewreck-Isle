extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const CELL := Vector2i(250, 413)


func _stock(s: GameSession, id: StringName, quantity: int) -> void:
	var stack := ItemStack.new()
	stack.instance_id = s.supplies.inventory._new_instance_id()
	stack.definition_id = id
	stack.quantity = quantity
	assert_true(s.supplies.inventory.add(&"pack", stack).ok)


func _build(s: GameSession) -> StringName:
	_stock(s, &"wood", 12)
	_stock(s, &"stone", 4)
	_stock(s, &"rope", 3)
	_stock(s, &"scrap", 8)
	s.player.position = s.grid.cell_to_world(CELL + Vector2i.DOWN)
	var started := s.start_building(&"b_workbench", CELL, 0)
	assert_true(started.ok, String(started.code))
	if not started.ok:
		return &""
	s.advance_simulation(30.1)
	return s.buildings.facilities.keys()[0]


func test_workbench_and_pickaxe_have_design_costs_and_require_a_real_station() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var definition := s.definitions.get_definition(&"b_workbench") as BuildingDefinition
	assert_not_null(definition, "需要实际工作台定义")
	if definition == null:
		return
	assert_eq(definition.required_plan, &"")
	assert_eq(definition.footprint, Vector2i(2, 1))
	assert_eq(definition.max_health, 220.0)
	assert_eq(definition.duration_game_minutes, 20.0)
	var pick := s.definitions.get_definition(&"pickaxe") as ItemDefinition
	assert_not_null(pick)
	assert_eq(pick.max_durability, 100.0)
	assert_eq(pick.unit_weight, 2.2)
	assert_eq(pick.melee_damage, 18.0)
	var before := s.supplies.crafting.ingredient_counts(&"")
	s.player.position = s.grid.cell_to_world(CELL + Vector2i.DOWN)
	assert_eq(s.start_building(&"b_workbench", CELL, 0).code, &"insufficient_items")
	assert_eq(s.supplies.crafting.ingredient_counts(&""), before)
	var id := _build(s)
	assert_ne(id, &"")
	if id == &"":
		return
	before = s.supplies.crafting.ingredient_counts(&"")
	assert_eq(before.get(&"wood"), 2)
	assert_eq(before.get(&"rope"), 1)
	assert_eq(before.get(&"stone", 0), 0)
	s.open_crafting()
	assert_false(s.start_crafting(&"r_pickaxe").ok, "徒手不能做镐")
	s.close_crafting()
	assert_eq(
		(
			s
			. supplies
			. start_craft(&"r_pickaxe", &"", s.player.position, &"", &"", &"", &"missing")
			. code
		),
		&"requires_bench"
	)
	assert_eq(
		s.supplies.start_craft(&"r_battery", &"", s.player.position, &"", &"", &"", id).code,
		&"requires_bench",
		"工作台不能代替修理台"
	)
	assert_eq(s.supplies.crafting.ingredient_counts(&""), before)
	_stock(s, &"wood", 10)
	_stock(s, &"copper_wire", 2)
	s.expedition.read_note(&"bp_repair")
	s.player.position = s.grid.cell_to_world(Vector2i(247, 414))
	assert_true(s.start_building(&"b_repair_bench", Vector2i(247, 413), 0).ok)
	s.advance_simulation(45.1)
	var repair_id: StringName = s.buildings.facilities.keys()[1]
	assert_true(s.inspect_target(repair_id).ok)
	before = s.supplies.crafting.ingredient_counts(&"")
	assert_eq(s.start_crafting(&"r_pickaxe").code, &"requires_bench", "修理台不能代替工作台")
	assert_eq(s.supplies.crafting.ingredient_counts(&""), before)
	await get_tree().process_frame


func test_pickaxe_crafting_pauses_cancels_and_finishes_once_after_reload() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	assert_not_null(s.definitions.get_definition(&"b_workbench"))
	if s.definitions.get_definition(&"b_workbench") == null:
		return
	var id := _build(s)
	if id == &"":
		return
	assert_true(s.inspect_target(id).ok)
	var panel: CraftingPanel = s.get_node("%CraftingPanel")
	assert_eq(panel.get_node("%Title").text, "工作台")
	var list: ItemList = panel.get_node("%Recipes")
	assert_gte(list.item_count, 3)
	assert_eq(list.get_item_metadata(0), &"r_pickaxe")
	var before := s.supplies.crafting.ingredient_counts(&"")
	panel.get_node("%Make").pressed.emit()
	assert_not_null(s.supplies.active)
	if s.supplies.active == null:
		return
	assert_eq(s.supplies.active.remaining_duration, 20.0)
	s.set_paused(true)
	s.advance_simulation(90)
	assert_eq(s.supplies.active.remaining_duration, 20.0)
	s.set_paused(false)
	s.player.position += Vector2(4, 0)
	s.advance_simulation(0.1)
	assert_null(s.supplies.active)
	assert_eq(s.supplies.crafting.ingredient_counts(&""), before)
	s.player.position = s.world_state.entities.get_entity(id).position
	assert_true(s.inspect_target(id).ok)
	assert_true(s.start_crafting(&"r_pickaxe").ok)
	s.advance_simulation(7.5)
	var action_id := s.supplies.active.action_id
	assert_almost_eq(s.supplies.locks.remaining(action_id), 15.0, 0.00001)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	assert_not_null(s.supplies.active)
	if s.supplies.active == null:
		return
	assert_eq(s.supplies.active.action_id, action_id)
	assert_almost_eq(s.supplies.active.remaining_duration, 15.0, 0.00001)
	s.advance_simulation(22.6)
	assert_null(s.supplies.active)
	var tool := s.supplies.inventory.get_item(&"pack", StringName("crafted_" + String(action_id)))
	assert_not_null(tool)
	assert_eq(tool.definition_id, &"pickaxe")
	assert_eq(tool.durability, 100.0)
	assert_eq(tool.quantity, 1)
	var after := s.supplies.crafting.ingredient_counts(&"")
	assert_eq(after.get(&"scrap", 0), 0)
	assert_eq(after.get(&"rope", 0), 0)
	assert_eq(after.get(&"wood", 0), 0)
	s.advance_simulation(31.0)
	assert_eq(s.supplies.crafting.ingredient_counts(&""), after)
	await get_tree().process_frame


func test_workbench_range_is_two_and_a_half_metres() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var id := _build(s)
	if id == &"":
		return
	var door := s.world_state.entities.get_entity(id).position
	s.player.position = door + Vector2(31, 0)
	assert_true(s.supplies.start_craft(&"r_pickaxe", &"", s.player.position, &"", &"", &"", id).ok)
	s.supplies.cancel()
	s.player.position = door + Vector2(40, 0)
	assert_true(s.supplies.start_craft(&"r_pickaxe", &"", s.player.position, &"", &"", &"", id).ok)
	s.supplies.cancel()
	s.player.position = door + Vector2(41, 0)
	var before := s.supplies.crafting.ingredient_counts(&"")
	assert_eq(
		s.supplies.start_craft(&"r_pickaxe", &"", s.player.position, &"", &"", &"", id).code,
		&"requires_bench"
	)
	assert_eq(s.supplies.crafting.ingredient_counts(&""), before)
	await get_tree().process_frame


func test_forged_station_snapshot_cannot_replace_running_workbench_session() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	assert_not_null(s.definitions.get_definition(&"b_workbench"))
	if s.definitions.get_definition(&"b_workbench") == null:
		return
	var id := _build(s)
	if id == &"":
		return
	assert_true(s.inspect_target(id).ok)
	assert_true(s.start_crafting(&"r_pickaxe").ok)
	var before := SessionRestorer.capture(s)
	for defect: String in ["missing_bench", "wrong_recipe", "missing_material", "keep_material"]:
		var broken := before.duplicate(true)
		for action: Dictionary in broken.supplies.actions:
			if action.action_id != broken.active:
				continue
			if defect == "wrong_recipe":
				action.parameters.recipe = "r_battery"
			elif defect == "missing_bench":
				action.parameters.erase("bench")
			else:
				for line: Dictionary in action.reservations:
					if line.expected_definition_id == "scrap":
						if defect == "missing_material":
							line.quantity = 1
						else:
							line["wear_tool"] = true
				broken.supplies.inventory.reservations[broken.active] = (
					action.reservations.duplicate(true)
				)
		assert_true(app.saves.write_slot(1, "manual_2", broken).ok)
		assert_false(app.load_game("manual_2").ok, defect)
		assert_same(app.active_session, s)
		assert_eq(SessionRestorer.capture(s), before)
	await get_tree().process_frame
