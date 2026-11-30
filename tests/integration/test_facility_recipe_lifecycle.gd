extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const CLOCK := preload("res://src/world/world_clock.gd")
const CATALOG: ContentCatalog = preload("res://data/catalog.tres")


func test_spoiled_stacks_can_hold_every_perishable_source_but_reject_twenty_one() -> void:
	var registry := DefinitionRegistry.new()
	assert_true(registry.load_catalog(CATALOG).ok)
	var spoiled: ItemDefinition = registry.get_definition(&"spoiled_food")
	for resource: Resource in CATALOG.definitions:
		var item := resource as ItemDefinition
		if item != null and item.shelf_life_game_minutes > 0.0:
			assert_lte(item.stack_limit, spoiled.stack_limit, String(item.definition_id))
	var excess := ItemStack.new()
	excess.instance_id = &"oversized_spoiled"
	excess.definition_id = &"spoiled_food"
	excess.origin_definition_ids = [&"smoked_fish"]
	excess.quantity = 21
	assert_eq(ItemStack.validate_snapshot(excess.to_snapshot(), registry).code, &"invalid_quantity")


func _stock(
	s: GameSession, container: StringName, item: StringName, amount: int, freshness := -1.0
) -> StringName:
	var stack := ItemStack.new()
	stack.instance_id = s.supplies.inventory._new_instance_id()
	stack.definition_id = item
	stack.quantity = amount
	var definition: ItemDefinition = s.definitions.get_definition(item)
	if definition.shelf_life_game_minutes > 0.0:
		stack.freshness_remaining_game_minutes = (
			definition.shelf_life_game_minutes if freshness < 0.0 else freshness
		)
	var result := s.supplies.inventory.add(container, stack)
	assert_true(result.ok, String(result.code))
	return stack.instance_id


func test_ready_batch_survives_a_full_output_on_disk_and_settles_once_when_unblocked(
	kind: StringName = use_parameters([&"b_kiln", &"b_smoker"])
) -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	var definition: BuildingDefinition = s.definitions.get_definition(kind)
	if definition.required_plan != &"":
		s.expedition.read_note(definition.required_plan)
	for item: StringName in definition.materials:
		_stock(s, &"pack", item, definition.materials[item])
	var origin := Vector2i(250, 412)
	var area := PlacementRules.footprint(definition, origin, 0)
	s.player.position = s.grid.cell_to_world(PlacementRules.entrance(area, 0, definition))
	var started := s.start_building(kind, origin, 0)
	assert_true(started.ok, String(started.code))
	if not started.ok:
		return
	var id := s.supplies.active.target_instance_id
	s.advance_simulation(definition.duration_game_minutes * CLOCK.REAL_SECONDS_PER_GAME_MINUTE)
	var facility := s.buildings.facilities[id]
	var kiln := kind == &"b_kiln"
	var input := facility.kiln.input_id if kiln else facility.smoker.input_id
	var output := facility.kiln.output_id if kiln else facility.smoker.output_id
	var blocker := &"charcoal" if kiln else &"smoked_fish"
	var product := &"scrap" if kiln else &"smoked_meat"
	var stack_limit: int = s.definitions.get_definition(blocker).stack_limit
	var full_stacks: Array[StringName] = []
	for slot: int in s.supplies.inventory.get_inventory(output).slot_limit:
		# A full, nearly expired stack is legal when the smoked-meat batch starts.
		full_stacks.append(_stock(s, output, blocker, stack_limit, 1.0 if slot == 0 else -1.0))
	var cost := {&"ore": 3, &"charcoal": 2} if kiln else {&"raw_meat": 2, &"salt": 1, &"wood": 2}
	for item: StringName in cost:
		var stock := _stock(s, &"pack", item, cost[item])
		if kiln:
			assert_true(facility.kiln.deposit(stock, cost[item]).ok)
		else:
			assert_true(facility.smoker.deposit(stock, cost[item]).ok)
	var action_id: StringName
	if kiln:
		assert_true(facility.kiln.start(&"r_refine").ok)
		action_id = facility.kiln.action_id
	else:
		assert_true(facility.smoker.enqueue(&"r_smoke_meat").ok)
		action_id = facility.smoker.queue[0]
	var minutes := 180.0 if kiln else 60.0
	s.advance_simulation(minutes * CLOCK.REAL_SECONDS_PER_GAME_MINUTE)
	assert_eq(s.supplies.locks.remaining(action_id), 0.0)
	assert_false(s.supplies.locks.get_action(action_id).settled)
	if not kiln:
		var spoiled := s.supplies.inventory.get_item(output, full_stacks[0])
		assert_eq(spoiled.definition_id, &"spoiled_food")
		assert_eq(spoiled.quantity, stack_limit)
		assert_has(spoiled.origin_definition_ids, blocker)

	assert_true(app.save_game("quick").ok)
	var repository: SaveRepository = app.saves
	assert_true(FileAccess.file_exists(repository.slot_path(app.profile, "quick")))
	var disk := repository.read_slot(app.profile, "quick")
	assert_true(disk.ok, String(disk.code))
	assert_false(disk.state.is_empty())
	if not disk.ok or disk.state.is_empty():
		return
	var saved: Dictionary = disk.state.facilities[0]
	assert_eq(saved.id, String(id))
	if kiln:
		assert_eq(saved.kiln.active, String(action_id))
	else:
		assert_eq(saved.smoker.queue, [String(action_id)])
	var actions: Array = disk.state.supplies.actions.filter(
		func(a: Dictionary) -> bool: return a.action_id == String(action_id)
	)
	assert_eq(actions.size(), 1)
	assert_eq(float(actions[0].remaining_duration), 0.0)
	assert_false(actions[0].settled)
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, "满出料的合法零余时存档应能恢复：%s" % loaded.code)
	if not loaded.ok:
		return
	assert_not_same(s, app.active_session)
	s = app.active_session
	s.set_process(false)
	facility = s.buildings.facilities[id]
	var inv := s.supplies.inventory
	if not kiln:
		var recovered := inv.get_item(output, full_stacks[0])
		assert_not_null(recovered, "读档保留腐坏整堆的实例")
		if recovered == null:
			return
		assert_eq(recovered.definition_id, &"spoiled_food")
		assert_eq(recovered.quantity, stack_limit)
		assert_has(recovered.origin_definition_ids, blocker)
	s.advance_simulation(1.5)
	assert_false(s.supplies.locks.get_action(action_id).settled)
	for stack: ItemStack in inv.get_inventory(input).stacks:
		assert_eq(stack.quantity, int(cost[stack.definition_id]))
		assert_eq(inv.available_quantity(input, stack.instance_id), 0)
	assert_eq(inv.get_inventory(input).stacks.size(), cost.size())
	var moved := (
		facility.kiln.collect(full_stacks[1], stack_limit)
		if kiln
		else facility.smoker.collect(full_stacks[1], stack_limit)
	)
	assert_true(moved.ok, String(moved.code))
	s.advance_simulation(1.5)
	assert_true(s.supplies.locks.get_action(action_id).settled)
	assert_true(inv.get_inventory(input).stacks.is_empty())
	for i: int in 2:
		var total := 0
		for stack: ItemStack in inv.get_inventory(output).stacks:
			if stack.definition_id == product:
				total += stack.quantity
		assert_eq(total, 3 if kiln else 2, "腾位后只结算一批")
		s.advance_simulation(1.5)
	await get_tree().process_frame
