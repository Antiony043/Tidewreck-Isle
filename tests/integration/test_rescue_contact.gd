extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _powered(s: GameSession) -> void:
	for id: StringName in [&"note_z06_a", &"note_z04_a", &"note_z07_a"]:
		s.expedition.read_note(id)
	s.expedition.frequency_known = true
	s.expedition.repaired = true
	s.player.position = s.world_state.entities.get_entity(&"relay_console").position
	s.weather.day_plan(0)
	s.weather._plans[0] = ["clear", "clear", "rain", "storm", "clear", "clear"]


func _clear_bay_scavenger(s: GameSession) -> void:
	var buoy := s.world_state.entities.get_entity(&"rescue_buoy").position
	for human: HumanScavenger in s.combat.humans:
		if human.home.distance_to(buoy) <= 40.0 * WorldGrid.CELL_SIZE:
			human.receive_hit(999.0, s.player.position)


func test_tower_contact_rejects_off_hours_and_radio_desk_without_mutation() -> void:
	for minute: int in [359, 720, 1138, 1140]:
		var app: Node = APP.instantiate()
		add_child(app)
		assert_true(app.start_game().ok)
		var s: GameSession = app.active_session
		_powered(s)
		s.world_clock.game_minutes = minute
		var book: ExpeditionPanel = s.get_node("%Journal")
		var button := book.get_node_or_null("%Call") as Button
		assert_not_null(button, "机房必须有呼叫入口")
		if button == null:
			return
		assert_true(s.inspect_target(&"relay_console").ok)
		button.pressed.emit()
		if minute == 1138:
			assert_not_null(s.supplies.active, "窗口结束前6秒可开始")
			s.advance_simulation(6.0)
			assert_null(s.supplies.active, "越过19:00后联络中止")
			assert_false(s.expedition.done(&"m_07"))
		else:
			assert_null(s.supplies.active, "非白昼/晴窗不得开始联络：%d" % minute)
			assert_true(book.visible)
			book.dismiss()
		app.queue_free()
		await get_tree().process_frame
	var radio_app: Node = APP.instantiate()
	add_child(radio_app)
	assert_true(radio_app.start_game().ok)
	var radio_session: GameSession = radio_app.active_session
	_powered(radio_session)
	radio_session.relay.present(&"radio_desk", &"")
	var radio_button := radio_session.get_node("%Journal/%Call") as Button
	assert_false(radio_button.visible)
	radio_button.pressed.emit()
	assert_null(radio_session.supplies.active, "塔台以外的收听台不能直接发信")
	radio_app.queue_free()
	await get_tree().process_frame


func test_tower_contact_requires_clear_twelve_minutes_and_resumes_after_load() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	_powered(s)
	var book: ExpeditionPanel = s.get_node("%Journal")
	var button := book.get_node_or_null("%Call") as Button
	assert_not_null(button, "机房必须有呼叫入口")
	if button == null:
		return
	var pack := s.supplies.inventory.get_inventory(&"pack").to_snapshot()
	assert_true(s.inspect_target(&"relay_console").ok)
	button.pressed.emit()
	assert_not_null(s.supplies.active)
	if s.supplies.active == null:
		return
	s.advance_simulation(4.5)
	s.set_paused(true)
	var remaining := s.supplies.active.remaining_duration
	s.advance_simulation(60)
	assert_eq(s.supplies.active.remaining_duration, remaining)
	s.set_paused(false)
	s.player.position += Vector2(1, 0)
	s.advance_simulation(1.0)
	assert_null(s.supplies.active)
	assert_false(s.expedition.done(&"m_07"))
	assert_true(s.inspect_target(&"relay_console").ok)
	button.pressed.emit()
	s.injury_service.receive_hit(1.0)
	assert_null(s.supplies.active)
	assert_false(s.expedition.done(&"m_07"))
	assert_true(s.inspect_target(&"relay_console").ok)
	button.pressed.emit()
	assert_not_null(s.supplies.active)
	if s.supplies.active == null:
		return
	s.advance_simulation(6.0)
	var quick_save: OperationResult = app.save_game("quick")
	assert_true(quick_save.ok, String(quick_save.code))
	var quick_load: OperationResult = app.load_game("quick")
	assert_true(quick_load.ok, String(quick_load.code))
	s = app.active_session
	assert_not_null(s.supplies.active)
	if s.supplies.active == null:
		return
	assert_almost_eq(s.supplies.active.remaining_duration, 8.0, 0.0001)
	s.advance_simulation(11.0)
	assert_false(s.expedition.done(&"m_07"))
	s.advance_simulation(1.1)
	assert_true(s.expedition.done(&"m_07"))
	assert_true(s.expedition.has_plan(&"bp_signal"))
	assert_eq(s.supplies.inventory.get_inventory(&"pack").to_snapshot(), pack)
	s.relay.present(&"radio_desk", &"")
	assert_string_contains(s.get_node("%Journal/%Excerpt").text, "410")
	assert_false(s.get_node("%Journal/%Call").visible)
	var manual_save: OperationResult = app.save_game("manual_1")
	assert_true(manual_save.ok, String(manual_save.code))
	var manual_load: OperationResult = app.load_game("manual_1")
	assert_true(manual_load.ok, String(manual_load.code))
	assert_true(app.active_session.expedition.done(&"m_07"))
	await get_tree().process_frame


func test_bay_survey_needs_a_live_local_brazier_and_can_be_discovered_first() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var buoy := s.world_state.entities.get_entity(&"rescue_buoy")
	assert_not_null(buoy, "图上的接应标记应当是能走到的真实浮标")
	if buoy == null:
		return
	s.player.position = buoy.position
	assert_true(s.inspect_target(buoy.instance_id).ok)
	s.get_node("%Journal").dismiss()
	assert_false(s.expedition.done(&"m_08"))
	var far := Vector2i(385, 244)
	s.player.position = s.grid.cell_to_world(far + Vector2i(1, 2))
	assert_eq(s.start_building(&"b_signal_brazier", far, 0).code, &"missing_blueprint")
	_powered(s)
	s.world_clock.game_minutes = 360.0
	s._wildlife.camp_events._now = 360.0
	assert_true(s.inspect_target(&"relay_console").ok)
	s.get_node("%Journal/%Call").pressed.emit()
	s.advance_simulation(18.1)
	s.get_node("%Journal").dismiss()
	_clear_bay_scavenger(s)
	for site: Vector2i in [far, Vector2i(403, 247)]:
		for material: StringName in [&"wood", &"stone", &"scrap"]:
			var stack := ItemStack.new()
			stack.definition_id = material
			stack.instance_id = StringName("bay_%d_%s" % [site.x, material])
			stack.quantity = {&"wood": 12, &"stone": 8, &"scrap": 4}[material]
			assert_true(s.supplies.inventory.add(&"pack", stack).ok)
		s.player.position = s.grid.cell_to_world(site + Vector2i(1, 2))
		var build_result: OperationResult = s.start_building(&"b_signal_brazier", site, 0)
		assert_true(build_result.ok, String(build_result.code))
		if not build_result.ok:
			return
		s.advance_simulation(30.1)
		assert_eq(s.expedition.done(&"m_08"), site != far)
	var near: BuildingState = s.buildings.facilities.values().back()
	var wood := ItemStack.new()
	wood.instance_id = &"firewood"
	wood.definition_id = &"wood"
	wood.quantity = 1
	assert_true(s.supplies.inventory.add(&"pack", wood).ok)
	assert_true(s.supplies.inventory.transfer(&"coast_crate_01", &"pack", &"start_match", 1).ok)
	s.player.position = s.world_state.entities.get_entity(near.instance_id).position
	assert_true(s.inspect_target(near.instance_id).ok)
	assert_true(s.tend_campfire(near.instance_id).ok)
	assert_true(s.facilities.near_fire(s.player.position))
	assert_false(s.buildings.can_cook(near.instance_id, s.player.position))
	var quick_save: OperationResult = app.save_game("quick")
	assert_true(quick_save.ok, String(quick_save.code))
	var quick_load: OperationResult = app.load_game("quick")
	assert_true(quick_load.ok, String(quick_load.code))
	s = app.active_session
	assert_true(s._island.get_node("Objects/%s/Firelight" % near.instance_id).enabled)
	assert_true(s.expedition.done(&"m_08"))
	assert_eq(s.buildings.facilities.size(), 2)
	await get_tree().process_frame


func test_ridge_stone_supplies_the_return_trip_and_only_regrows_after_a_day() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var stone := s.world_state.entities.get_entity(&"ridge_loose_stone")
	assert_not_null(stone, "海岸石料用来做斧头后，山脊有可手拾的散石")
	if stone == null:
		return
	s.player.position = stone.position
	assert_true(s.inspect_target(stone.instance_id).ok)
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"stone"], 4)
	assert_eq(s.inspect_target(stone.instance_id).code, &"depleted")
	s.world_state.regrow_due(stone.regrow_at - 1.0, s.grid)
	assert_true(stone.depleted)
	s.world_state.regrow_due(stone.regrow_at, s.grid)
	assert_false(stone.depleted)
