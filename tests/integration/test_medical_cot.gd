extends "res://addons/gut/test.gd"


func _start() -> Node:
	var app: Node = autofree(preload("res://tests/fixtures/isolated_app.gd").instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _stock(s: GameSession, costs: Dictionary) -> void:
	for item: StringName in costs:
		var amount: int = costs[item]
		var definition: ItemDefinition = s.definitions.get_definition(item)
		while amount > 0:
			var stack := ItemStack.new()
			stack.instance_id = s.supplies.inventory._new_instance_id()
			stack.definition_id = item
			stack.quantity = mini(amount, definition.stack_limit)
			amount -= stack.quantity
			assert_true(s.supplies.inventory.add(&"pack", stack).ok)


func _build(s: GameSession, kind: StringName, cell: Vector2i, facing := 0) -> StringName:
	var definition: BuildingDefinition = s.definitions.get_definition(kind)
	assert_not_null(definition, "休养床须进入真实目录和正式建造流程")
	if definition == null:
		return &""
	_stock(s, definition.materials)
	var area := PlacementRules.footprint(definition, cell, facing)
	s.player.position = s.grid.cell_to_world(PlacementRules.entrance(area, facing, definition))
	var result := s.start_building(kind, cell, facing)
	assert_true(result.ok, String(result.code))
	if not result.ok:
		return &""
	s.advance_simulation(definition.duration_game_minutes * 1.5 + 0.1)
	return s.buildings.facilities.keys().back()


func _hut(s: GameSession) -> StringName:
	s.expedition.read_note(&"bp_hut")
	return _build(s, &"b_hut", Vector2i(240, 380))


func _rest(s: GameSession, id: StringName) -> void:
	s.player.position = s.buildings.bed_position(id)
	s.survival_state.satiety = 100.0
	s.survival_state.hydration = 100.0
	s.survival_state.health = 50.0
	assert_true(s.inspect_target(id).ok)
	if s._camp.building_id == &"b_hut":
		s._camp.get_node("%Stock").get_parent().get_node("HutPanel/Sleep").pressed.emit()
	else:
		s._camp.get_node("%ChooseFire").pressed.emit()
	assert_not_null(s.sleep_controller.action)


func test_outdoor_rejected_and_four_facings_in_hut_preserve_routes() -> void:
	for facing: int in 4:
		var app := _start()
		var s: GameSession = app.active_session
		assert_not_null(s.definitions.get_definition(&"b_medical_cot"))
		if s.definitions.get_definition(&"b_medical_cot") == null:
			return
		s.player.position = s.grid.cell_to_world(Vector2i(248, 415))
		assert_eq(
			(
				s
				. buildings
				. evaluate(&"b_medical_cot", Vector2i(248, 413), facing, s.player.position)
				. code
			),
			&"needs_shelter"
		)
		_hut(s)
		var id := _build(s, &"b_medical_cot", Vector2i(242, 382), facing)
		if id == &"":
			return
		assert_eq(s.buildings.facilities[id].health, 180.0)
		assert_false(s.grid.is_walkable(Vector2i(242, 382)))
		assert_true(s.buildings.bed_available(id, s.player.position))
		assert_true(s.inspect_target(id).ok)
		assert_string_contains(s._camp.get_node("%Stock").text, "4")
		s._camp.dismiss()
		assert_true(app.save_game("quick").ok)
		assert_true(app.load_game("quick").ok)
		assert_eq(app.active_session.buildings.facilities[id].health, 180.0)
		await get_tree().process_frame


func test_cot_heals_four_per_hour_only_during_actual_rest_and_roundtrip() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var hut := _hut(s)
	var cot := _build(s, &"b_medical_cot", Vector2i(242, 382))
	if cot == &"":
		return
	_rest(s, hut)
	s.advance_simulation(7.5)
	assert_almost_eq(s.survival_state.health, 52.0, 0.001)
	s.sleep_controller.wake()
	_rest(s, cot)
	var health := s.survival_state.health
	for query: int in 4:
		s.refresh_survival_hud()
	assert_eq(s.survival_state.health, health, "查询不会结算恢复")
	s.set_paused(true)
	s.advance_simulation(7.5)
	assert_eq(s.survival_state.health, health)
	s.set_paused(false)
	s.advance_simulation(7.5)
	assert_almost_eq(s.survival_state.health, 54.0, 0.001)
	var action := s.sleep_controller.action.action_id
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	assert_eq(s.sleep_controller.action.action_id, action)
	s.advance_simulation(7.5)
	assert_almost_eq(s.survival_state.health, 58.0, 0.001)
	s.sleep_controller.wake()
	s.advance_simulation(90.0)
	assert_almost_eq(s.survival_state.health, 58.0, 0.001, "醒来后不再享有床的恢复")
	await get_tree().process_frame


func test_food_and_infection_conditions_still_gate_cot_recovery() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	_hut(s)
	var cot := _build(s, &"b_medical_cot", Vector2i(242, 382))
	if cot == &"":
		return
	_rest(s, cot)
	s.survival_state.satiety = 39.0
	s.advance_simulation(7.5)
	assert_almost_eq(s.survival_state.health, 50.0, 0.001)
	s.sleep_controller.wake()
	_rest(s, cot)
	s.survival_state.infected = true
	s.advance_simulation(7.5)
	assert_lt(s.survival_state.health, 50.0, "感染只造成损耗，不会被休养床治愈")
	assert_null(s.sleep_controller.action, "受到感染损耗仍按原规则唤醒")
	s.sleep_controller.wake()
	s.survival_state.infected = false
	s.survival_state.hydration = 20.0
	assert_eq(s.start_sleep(cot).code, &"needs_food_or_water")
	s.survival_state.hydration = 100.0
	s.injury_service.receive_hit(12.0, true)
	assert_eq(s.start_sleep(cot).code, &"injured")
	await get_tree().process_frame


func test_non_bed_sleep_reference_is_rejected_and_destroyed_cot_wakes_without_healing() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	_hut(s)
	var cot := _build(s, &"b_medical_cot", Vector2i(242, 382))
	if cot == &"":
		return
	var chest := _build(s, &"b_chest", Vector2i(244, 383))
	_rest(s, cot)
	var snapshot := SessionRestorer.capture(s)
	snapshot.sleep.target_instance_id = String(chest)
	assert_true(app.saves.write_slot(1, "quick", snapshot).ok)
	var loaded: OperationResult = app.load_game("quick")
	assert_false(loaded.ok)
	if loaded.ok:
		return
	assert_same(app.active_session, s)
	assert_true(s.buildings.damage(cot, 180.0).ok)
	s.advance_simulation(0.1)
	assert_null(s.sleep_controller.action)
	assert_eq(s.survival_state.health, 50.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	assert_false(app.active_session.start_sleep(cot).ok)
	await get_tree().process_frame


func test_destroyed_or_removed_roof_leaves_cot_but_cancels_and_disables_rest() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var hut := _hut(s)
	var cot := _build(s, &"b_medical_cot", Vector2i(242, 382))
	if cot == &"":
		return
	_rest(s, cot)
	assert_true(s.buildings.damage(hut, 600.0).ok)
	s.advance_simulation(0.1)
	assert_null(s.sleep_controller.action)
	assert_eq(s.survival_state.health, 50.0)
	assert_false(s.buildings.bed_available(cot, s.player.position))
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	assert_eq(s.buildings.facilities[cot].health, 180.0)
	assert_false(s.start_sleep(cot).ok)
	assert_true(s.inspect_target(cot).ok)
	assert_same(get_viewport().gui_get_focus_owner(), s._camp.get_node("%Back"), "停用床须把焦点留给可用返回操作")
	s._camp.dismiss()
	s.player.position = s.world_state.entities.get_entity(hut).position
	assert_true(s.supplies.start_dismantle(hut, s.player.position).ok)
	s.advance_simulation(15.1)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	assert_true(app.active_session.buildings.facilities.has(cot))
	assert_false(app.active_session.start_sleep(cot).ok)
	await get_tree().process_frame


func test_cot_in_shelter_and_dismantling_keep_material_ownership() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	_build(s, &"b_lean_to", Vector2i(248, 413))
	var cot := _build(s, &"b_medical_cot", Vector2i(248, 413))
	if cot == &"":
		return
	_rest(s, cot)
	s.advance_simulation(7.5)
	assert_almost_eq(s.survival_state.health, 54.0, 0.001)
	s.sleep_controller.wake()
	assert_true(s.supplies.start_dismantle(cot, s.player.position).ok)
	s.advance_simulation(15.1)
	assert_false(s.buildings.facilities.has(cot))
	var counts := s.supplies.crafting.ingredient_counts(&"")
	assert_eq(counts.get(&"wood", 0), 6)
	assert_eq(counts.get(&"cloth", 0), 6, "原有布2 + 退款4")
	assert_eq(counts.get(&"hide", 0), 0, "兽皮1按75%向下取整不退款")
	await get_tree().process_frame
