extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _stock(s: GameSession, item: StringName, amount: int) -> StringName:
	var stack := ItemStack.new()
	stack.instance_id = s.supplies.inventory._new_instance_id()
	stack.definition_id = item
	stack.quantity = amount
	var definition: ItemDefinition = s.definitions.get_definition(item)
	if definition.shelf_life_game_minutes > 0:
		stack.freshness_remaining_game_minutes = definition.shelf_life_game_minutes
	assert_true(s.supplies.inventory.add(&"pack", stack).ok)
	return stack.instance_id


func _build(s: GameSession, cell := Vector2i(198, 335)) -> StringName:
	_stock(s, &"wood", 3)
	_stock(s, &"rope", 2)
	s.player.position = s.grid.cell_to_world(cell + Vector2i.DOWN)
	var result := s.start_building(&"b_snare", cell, 0)
	assert_true(result.ok, String(result.code))
	if not result.ok:
		return &""
	s.advance_simulation(15.1)
	return s.buildings.facilities.keys().back()


func _snare(s: GameSession, id: StringName) -> Variant:
	var snare: Variant = s.buildings.facilities[id].get("snare")
	assert_not_null(snare, "套索必须接入实际生产状态")
	return snare


func test_only_forest_grass_is_eligible_and_the_real_panel_preserves_paused_progress() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	s.player.position = s.grid.cell_to_world(Vector2i(250, 414))
	assert_eq(
		s.buildings.evaluate(&"b_snare", Vector2i(250, 413), 0, s.player.position).code,
		&"needs_forest"
	)
	var id := _build(s)
	if id == &"":
		return
	var snare: Variant = _snare(s, id)
	if snare == null:
		return
	_stock(s, &"berry", 2)
	assert_true(s.inspect_target(id).ok)
	var panel: Control = s._camp.get_node("%Stock").get_parent().get_node("SnarePanel")
	assert_same(get_viewport().gui_get_focus_owner(), panel.get_node("Bait/Load"))
	panel.get_node("Bait/Load").pressed.emit()
	panel.get_node("Work/Start").grab_focus()
	panel.get_node("Work/Start").pressed.emit()
	assert_false((get_viewport().gui_get_focus_owner() as BaseButton).disabled)
	assert_true(snare.running)
	var action: StringName = snare.action_id
	s.advance_simulation(15.0)
	assert_eq(s.supplies.locks.remaining(action), 720.0)
	s._camp.dismiss()
	s.advance_simulation(90.0)
	assert_almost_eq(s.supplies.locks.remaining(action), 660.0, 0.001)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	snare = _snare(s, id)
	assert_eq(snare.action_id, action)
	assert_almost_eq(s.supplies.locks.remaining(action), 660.0, 0.001)
	assert_true(s.inspect_target(id).ok)
	panel = s._camp.get_node("%Stock").get_parent().get_node("SnarePanel")
	panel.get_node("Work/Stop").grab_focus()
	panel.get_node("Work/Stop").pressed.emit()
	assert_false((get_viewport().gui_get_focus_owner() as BaseButton).disabled)
	assert_eq(snare.action_id, &"")
	panel.get_node("Bait/Take").pressed.emit()
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"berry", 0), 2)
	assert_false(snare.running)
	s._camp.dismiss()
	await get_tree().process_frame


func test_five_snares_share_four_daily_catches_and_midnight_does_not_reset_history() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var ids: Array[StringName] = []
	for x: int in [198, 202, 204, 206, 208]:
		var id := _build(s, Vector2i(x, 335))
		if id == &"":
			return
		ids.append(id)
		var trap: Variant = _snare(s, id)
		if trap == null:
			return
		assert_true(trap.load_bait(_stock(s, &"berry", 1)).ok)
	s.world_clock.game_minutes = 480.0
	s.survival_state.satiety = 100
	s.survival_state.hydration = 100
	s.survival_state.rest = 100
	for id: StringName in ids:
		assert_true(s.buildings.facilities[id].get("snare").start().ok)
	s.advance_simulation(720.0 * 1.5 + 0.01)
	assert_eq(s.world_state.snare_available(WorldGrid.SNARE_REGION, 1200.0), 0)
	var caught := 0
	for id: StringName in ids:
		var trap: Variant = s.buildings.facilities[id].get("snare")
		for stack: ItemStack in s.supplies.inventory.get_inventory(trap.output_id).stacks:
			assert_eq(stack.definition_id, &"raw_meat")
			caught += stack.quantity
	assert_eq(caught, 4)
	s.advance_simulation(240.0 * 1.5)
	assert_eq(s.world_state.snare_available(WorldGrid.SNARE_REGION, 1440.0), 3)
	assert_eq(s.world_state.snare_available(WorldGrid.SNARE_REGION, 1200.0), 0)
	var budgets := s.world_state.snare_catches.duplicate()
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	assert_eq(s.world_state.snare_catches, budgets)
	await get_tree().process_frame


func test_snare_destroyed_mid_hunt_keeps_actual_berry_and_recovery_then_clears() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build(s)
	if id == &"":
		return
	var trap: Variant = _snare(s, id)
	if trap == null:
		return
	assert_true(trap.load_bait(_stock(s, &"berry", 1)).ok)
	assert_true(trap.start().ok)
	s.advance_simulation(15.0)
	assert_true(s.buildings.damage(id, 100.0).ok)
	assert_false(trap.running)
	assert_eq(trap.action_id, &"")
	var rows := s.buildings.contents.items(s.buildings.facilities[id])
	assert_eq(rows.size(), 1)
	assert_true(
		(
			s
			. buildings
			. contents
			. recover(s.buildings.facilities[id], rows[0].kind, rows[0].source, rows[0].instance, 1)
			. ok
		)
	)
	assert_true(s.supplies.start_dismantle(id, s.player.position).ok)
	s.advance_simulation(15.1)
	assert_false(s.buildings.facilities.has(id))
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"berry", 0), 1)
	assert_eq(s.world_state.snare_available(WorldGrid.SNARE_REGION, s.world_clock.game_minutes), 4)
	await get_tree().process_frame


func test_budget_action_and_region_tampering_are_rejected_without_replacing_session() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build(s)
	var trap: Variant = _snare(s, id)
	assert_true(trap.load_bait(_stock(s, &"berry", 1)).ok)
	assert_true(trap.start().ok)
	var before := SessionRestorer.capture(s)
	for defect: String in ["missing_budget", "limit", "future", "region", "orphan", "quantity"]:
		var bad := before.duplicate(true)
		match defect:
			"missing_budget":
				bad.world.erase("snare_catches")
			"limit":
				bad.world.snare_catches = {"0|棕榈林": 5}
			"future":
				bad.world.snare_catches = {"1|棕榈林": 1}
			"region":
				bad.world.snare_catches = {"0|潮白湾": 1}
			"orphan":
				bad.facilities[0].snare.active = ""
			"quantity":
				for action: Dictionary in bad.supplies.actions:
					if action.action_id == String(trap.action_id):
						action.reservations[0].quantity = 2
						bad.supplies.inventory.reservations[action.action_id] = (
							action.reservations.duplicate(true)
						)
		assert_true(app.saves.write_slot(1, "manual_1", bad).ok)
		assert_false(app.load_game("manual_1").ok, defect)
		assert_same(app.active_session, s)
		assert_eq(SessionRestorer.capture(s), before)
	await get_tree().process_frame


func test_bait_expiry_and_capture_follow_the_same_order_for_large_and_small_steps() -> void:
	for freshness: float in [720.5, 719.875]:
		var app := _start()
		var s: GameSession = app.active_session
		var id := _build(s, Vector2i(208, 335))
		var trap: Variant = _snare(s, id)
		var berry := _stock(s, &"berry", 1)
		s.supplies.inventory._owned_item(berry).freshness_remaining_game_minutes = freshness
		assert_true(trap.load_bait(berry).ok)
		s.world_clock.game_minutes = 600.25
		s.survival_state.satiety = 100
		s.survival_state.hydration = 100
		s.survival_state.rest = 100
		assert_true(trap.start().ok)
		s.advance_simulation(719.75 * 1.5)
		assert_true(app.save_game("manual_2").ok)
		var results: Array[Dictionary] = []
		for steps: Array in [[1.5], [0.1875, 0.1875, 1.125]]:
			assert_true(app.load_game("manual_2").ok)
			s = app.active_session
			s.set_process(false)
			for seconds: float in steps:
				s.advance_simulation(seconds)
			trap = s.buildings.facilities[id].snare
			var output := s.supplies.inventory.get_inventory(trap.output_id).stacks
			results.append(
				{
					"count": output.size(),
					"budget":
					s.world_state.snare_available(
						WorldGrid.SNARE_REGION, s.world_clock.game_minutes
					),
					"freshness":
					output[0].freshness_remaining_game_minutes if not output.is_empty() else 0.0
				}
			)
		assert_eq(results[0].count, 1 if freshness == 720.5 else 0)
		assert_eq(results[0].count, results[1].count)
		assert_eq(results[0].budget, results[1].budget)
		assert_almost_eq(results[0].freshness, results[1].freshness, 0.00001)
		await get_tree().process_frame
