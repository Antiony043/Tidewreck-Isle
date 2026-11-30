extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const LEGACY_WORLD := preload("res://tests/fixtures/legacy_world.gd")
const SOURCES := [&"charcoal_toolboard", &"east_dock_box"]


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	var started: OperationResult = app.start_game()
	assert_true(started.ok, String(started.code))
	app.active_session.set_process(false)
	return app


func _available(s: GameSession) -> bool:
	assert_not_null(s.definitions.get_definition(&"b_smoker"), "需要可操作的烟熏架")
	return s.definitions.get_definition(&"b_smoker") != null


func _stock(s: GameSession, id: StringName, amount: int) -> StringName:
	var stack := ItemStack.new()
	stack.instance_id = s.supplies.inventory._new_instance_id()
	stack.definition_id = id
	stack.quantity = amount
	var definition: ItemDefinition = s.definitions.get_definition(id)
	if definition.shelf_life_game_minutes > 0:
		stack.freshness_remaining_game_minutes = definition.shelf_life_game_minutes
	assert_true(s.supplies.inventory.add(&"pack", stack).ok)
	return stack.instance_id


func _build(s: GameSession) -> BuildingState:
	var definition: BuildingDefinition = s.definitions.get_definition(&"b_smoker")
	for id: StringName in definition.materials:
		_stock(s, id, definition.materials[id])
	s.player.position = s.world_state.entities.get_entity(SOURCES[0]).position
	assert_true(s.inspect_target(SOURCES[0]).ok)
	s._journal.dismiss()
	s.player.position = s.grid.cell_to_world(Vector2i(250, 414))
	assert_true(s.start_building(&"b_smoker", Vector2i(250, 413), 0).ok)
	s.advance_simulation(30.1)
	return s.buildings.facilities.values().back()


func test_both_blueprint_sources_unlock_building_once_and_old_world_gains_them() -> void:
	for source: StringName in SOURCES:
		var app := _start()
		var s: GameSession = app.active_session
		if not _available(s):
			return
		assert_false(s.expedition.has_plan(&"bp_smoker"))
		s.player.position = s.grid.cell_to_world(Vector2i(250, 414))
		assert_eq(s.start_building(&"b_smoker", Vector2i(250, 413), 0).code, &"missing_blueprint")
		var site := s.world_state.entities.get_entity(source)
		assert_not_null(site)
		assert_false(
			(
				s
				. buildings
				. rules
				. navigation
				. get_path(s.island_layout.spawn_cell, s.grid.world_to_cell(site.position))
				. is_empty()
			)
		)
		s.player.position = site.position
		assert_true(s.inspect_target(source).ok)
		assert_true(s.expedition.has_plan(&"bp_smoker"))
		s._journal.dismiss()
		assert_true(s.inspect_target(source).ok)
		s._journal.dismiss()
		assert_eq(s.expedition.read_notes.count(&"bp_smoker"), 1)
	var app := _start()
	var s: GameSession = app.active_session
	if not _available(s):
		return
	var legacy := SessionRestorer.capture(s)
	legacy.world.entities = legacy.world.entities.filter(
		func(e: Dictionary) -> bool: return StringName(e.id) not in SOURCES
	)
	LEGACY_WORLD.remove_medical_caches(legacy)
	LEGACY_WORLD.remove_post_v19_world_content(legacy)
	var stock: Dictionary = legacy.supplies.inventory.duplicate(true)
	var expected_ids := LEGACY_WORLD.expected_entity_ids(legacy, s.island_layout)
	assert_true(SessionRestorer.restore(s, legacy, 13).ok)
	for old: Dictionary in stock.inventories:
		assert_eq(
			s.supplies.inventory.get_inventory(StringName(old.container_id)).to_snapshot(),
			old,
			old.container_id
		)
	assert_eq(s.supplies.inventory.to_snapshot().reservations, stock.reservations)
	assert_eq(LEGACY_WORLD.entity_ids(SessionRestorer.capture(s)), expected_ids)
	await get_tree().process_frame


func test_smoking_queue_survives_pause_disk_reload_and_food_can_be_eaten() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _available(s):
		return
	var facility := _build(s)
	var facility_id := facility.instance_id
	var smoker: Variant = facility.get("smoker")
	assert_not_null(smoker)
	if smoker == null:
		return
	for row: Array in [[&"raw_fish", 4], [&"raw_meat", 2], [&"salt", 3], [&"wood", 6]]:
		assert_true(smoker.deposit(_stock(s, row[0], row[1]), row[1]).ok)
	for recipe: StringName in [&"r_smoke_fish", &"r_smoke_meat", &"r_smoke_fish"]:
		assert_true(smoker.enqueue(recipe).ok)
	assert_false(smoker.enqueue(&"r_smoke_fish").ok)
	var queue: Array = smoker.queue.duplicate()
	s.advance_simulation(45.0)
	assert_almost_eq(s.supplies.locks.remaining(queue[0]), 30.0, 0.001)
	s._camp.inspect_facility(facility, &"none", false)
	s.advance_simulation(300.0)
	assert_almost_eq(s.supplies.locks.remaining(queue[0]), 30.0, 0.001)
	s._camp.dismiss()
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	smoker = s.buildings.facilities[facility_id].get("smoker")
	assert_eq(smoker.queue, queue)
	s.advance_simulation(225.1)
	assert_true(smoker.queue.is_empty())
	var output := s.supplies.inventory.get_inventory(smoker.output_id)
	var amounts: Dictionary[StringName, int] = {}
	for stack: ItemStack in output.stacks:
		amounts[stack.definition_id] = amounts.get(stack.definition_id, 0) + stack.quantity
		assert_between(stack.freshness_remaining_game_minutes, 7079.9, 7200.0)
		assert_true(smoker.collect(stack.instance_id, stack.quantity).ok)
	assert_eq(amounts, {&"smoked_fish": 4, &"smoked_meat": 2})
	assert_true(s.supplies.inventory.get_inventory(smoker.input_id).stacks.is_empty())
	for stack: ItemStack in s.supplies.inventory.get_inventory(&"pack").stacks:
		if stack.definition_id == &"smoked_fish":
			s.survival_state.satiety = 40.0
			s.survival_state.hydration = 60.0
			assert_true(s.supplies.use(stack.instance_id, &"", false, s.player.position).ok)
			s.advance_simulation(1.5)
			assert_between(s.survival_state.satiety, 63.0, 64.0)
			assert_between(s.survival_state.hydration, 57.0, 58.0)
			break
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	assert_true(app.active_session.buildings.facilities[facility_id].get("smoker").queue.is_empty())
	await get_tree().process_frame


func test_smoker_panel_moves_materials_and_cancels_the_selected_waiting_batch() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _available(s):
		return
	var facility := _build(s)
	var smoker: Variant = facility.get("smoker")
	for row: Array in [[&"raw_fish", 4], [&"salt", 2], [&"wood", 4]]:
		_stock(s, row[0], row[1])
	s._camp.inspect_facility(facility, &"none", false)
	var panel: Control = s._camp.get_node("%Stock").get_parent().get_node("SmokerPanel")
	for i: int in 3:
		panel.get_node("Pack/All").pressed.emit()
	panel.get_node("Work/Start").pressed.emit()
	panel.get_node("Work/Start").pressed.emit()
	assert_eq(smoker.queue.size(), 2)
	var first: StringName = smoker.queue[0]
	panel.get_node("Queue").select(1)
	panel.get_node("Work/Stop").pressed.emit()
	assert_eq(smoker.queue, [first])
	panel.get_node("Input/All").pressed.emit()
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"raw_fish", 0), 2)
	s._camp.dismiss()
	s.advance_simulation(90.1)
	s._camp.inspect_facility(facility, &"none", false)
	panel.get_node("Output/All").pressed.emit()
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"smoked_fish", 0), 2)
	s._camp.dismiss()
	await get_tree().process_frame


func test_corrupted_queue_is_rejected_but_legally_spoiled_input_can_restore() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _available(s):
		return
	var facility := _build(s)
	var facility_id := facility.instance_id
	var smoker: Variant = facility.get("smoker")
	for row: Array in [[&"raw_fish", 2], [&"salt", 1], [&"wood", 2]]:
		assert_true(smoker.deposit(_stock(s, row[0], row[1]), row[1]).ok)
	assert_true(smoker.enqueue(&"r_smoke_fish").ok)
	s.advance_simulation(30.0)
	var good := SessionRestorer.capture(s)
	for mutation: String in ["missing", "duplicate", "foreign", "short_cost"]:
		var bad := good.duplicate(true)
		var queue: Array = bad.facilities[0].smoker.queue
		match mutation:
			"missing":
				queue.clear()
			"duplicate":
				queue.append(queue[0])
			"foreign":
				queue[0] = "missing_action"
			"short_cost":
				var action_id: String = queue[0]
				for action: Dictionary in bad.supplies.actions:
					if action.action_id == action_id:
						action.reservations[0].quantity = 1
				bad.supplies.inventory.reservations[action_id][0].quantity = 1
		assert_true(app.saves.write_slot(1, "manual_1", bad).ok)
		assert_false(app.load_game("manual_1").ok, mutation)
		assert_same(app.active_session, s)
		assert_eq(SessionRestorer.capture(s), good)
	s.supplies.decay.advance(720.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	s.advance_simulation(90.1)
	smoker = s.buildings.facilities[facility_id].get("smoker")
	assert_true(smoker.queue.is_empty())
	assert_true(s.supplies.inventory.get_inventory(smoker.output_id).stacks.is_empty())
	var totals: Dictionary[StringName, int] = {}
	for stack: ItemStack in s.supplies.inventory.get_inventory(smoker.input_id).stacks:
		totals[stack.definition_id] = totals.get(stack.definition_id, 0) + stack.quantity
	assert_eq(totals, {&"spoiled_food": 2, &"salt": 1, &"wood": 2})
	await get_tree().process_frame


func test_completion_and_spoilage_follow_the_same_timeline_at_every_step_size() -> void:
	for freshness: float in [60.5, 59.875]:
		var app := _start()
		var s: GameSession = app.active_session
		var facility := _build(s)
		var id := facility.instance_id
		var smoker: Variant = facility.get("smoker")
		var fish := _stock(s, &"raw_fish", 2)
		var fish_stack: ItemStack = s.supplies.inventory._inventories[&"pack"].stacks.back()
		fish_stack.freshness_remaining_game_minutes = freshness
		assert_true(smoker.deposit(fish, 2).ok)
		for row: Array in [[&"raw_meat", 2], [&"salt", 2], [&"wood", 4]]:
			assert_true(smoker.deposit(_stock(s, row[0], row[1]), row[1]).ok)
		s.world_clock.game_minutes = 600.25
		assert_true(smoker.enqueue(&"r_smoke_fish").ok)
		assert_true(smoker.enqueue(&"r_smoke_meat").ok)
		s.advance_simulation(59.75 * 1.5)
		assert_true(app.save_game("manual_2").ok)
		var signatures: Array[Dictionary] = []
		for steps: Array in [[1.5], [0.1875, 0.1875, 1.125]]:
			assert_true(app.load_game("manual_2").ok)
			s = app.active_session
			s.set_process(false)
			for seconds: float in steps:
				s.advance_simulation(seconds)
			smoker = s.buildings.facilities[id].get("smoker")
			var output := s.supplies.inventory.get_inventory(smoker.output_id)
			var rows: Array = []
			for stack: ItemStack in output.stacks:
				rows.append(
					[stack.definition_id, stack.quantity, stack.freshness_remaining_game_minutes]
				)
			signatures.append(
				{"rows": rows, "remaining": s.supplies.locks.remaining(smoker.queue[0])}
			)
		assert_eq(signatures[0], signatures[1], "完成与腐坏必须按时序发生")
		assert_eq(signatures[0].rows.size(), 1 if freshness == 60.5 else 0)
		assert_almost_eq(signatures[0].remaining, 59.25 if freshness == 60.5 else 59.125, 0.00001)
		await get_tree().process_frame
