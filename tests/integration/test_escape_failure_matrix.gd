extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _marked(s: GameSession) -> BuildingState:
	for id: StringName in [
		&"note_z06_a", &"note_z04_a", &"note_z07_a", &"radio_reply", &"bay_survey"
	]:
		s.expedition.read_note(id)
	s.expedition.frequency_known = true
	s.expedition.repaired = true
	for id: StringName in [&"wood", &"stone", &"scrap"]:
		var material := ItemStack.new()
		material.definition_id = id
		material.instance_id = StringName("survey_" + String(id))
		material.quantity = {&"wood": 12, &"stone": 8, &"scrap": 4}[id]
		assert_true(s.supplies.inventory.add(&"pack", material).ok)
	var site := Vector2i(403, 247)
	s.player.position = s.grid.cell_to_world(site + Vector2i(1, 2))
	assert_true(s.start_building(&"b_signal_brazier", site, 0).ok)
	s.advance_simulation(31)
	assert_true(s.expedition.done(&"m_08"))
	s.world_clock.game_minutes = 480
	# Rain at noon preserves the wet-weather quota; day 3 is clear at 06:00 but wet at 08:00.
	s.weather._plans = [
		["clear", "clear", "clear", "rain", "clear", "clear"],
		["clear", "clear", "clear", "rain", "clear", "clear"],
		["clear", "clear", "rain", "clear", "clear", "clear"],
		["clear", "clear", "clear", "rain", "clear", "clear"]
	]
	return s.buildings.facilities.values()[0]


func test_booking_at_the_radio_is_free_replaceable_and_broken_brazier_can_be_retried() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var fire := _marked(s)
	s.combat.boars.clear()
	var book: ExpeditionPanel = s.get_node("%Journal")
	var button := book.get_node_or_null("%ReserveWindow") as Button
	assert_not_null(button, "塔台必须能实际选择并预约晴窗")
	if button == null:
		return
	for id: StringName in [&"wood", &"scrap", &"copper_wire", &"electronics"]:
		var supply := ItemStack.new()
		supply.instance_id = StringName("desk_" + String(id))
		supply.definition_id = id
		supply.quantity = {&"wood": 8, &"scrap": 6, &"copper_wire": 4, &"electronics": 2}[id]
		assert_true(s.supplies.inventory.add(&"pack", supply).ok)
	var site := Vector2i(270, 250)
	s.player.position = s.grid.cell_to_world(site + Vector2i.DOWN)
	assert_true(s.start_building(&"b_radio_desk", site, 0).ok)
	s.advance_simulation(46.0)
	var desk: BuildingState
	for facility: BuildingState in s.buildings.facilities.values():
		if facility.definition_id == &"b_radio_desk":
			desk = facility
	assert_not_null(desk, "测试必须先建造收音桌")
	var pack := s.supplies.inventory.get_inventory(&"pack").to_snapshot()
	s.player.position = s.relay_position
	s.interaction.input_blocked = false
	assert_true(s.inspect_target(&"relay_console").ok)
	var choices: ItemList = book.get_node("%WindowChoices")
	assert_eq(choices.item_count, 2, "仅第2天和第4天的整段黎明晴朗")
	assert_eq(choices.get_item_metadata(0), 1800)
	assert_eq(choices.get_item_metadata(1), 4680)
	assert_true(book.get_node("%Timetable").is_visible_in_tree())
	button.pressed.emit()
	assert_true(s.expedition.done(&"m_09"))
	assert_string_contains(s.get_node("%RescueNotice").text, "第2天")
	assert_string_contains(s.get_node("%RescueNotice").text, "410")
	button.pressed.emit()
	var first: Dictionary = SessionRestorer.capture(s).rescue
	assert_eq(int(first.attempt), 1, "重复点击不创建第二次预约")
	book.dismiss()
	s.relay.present(&"", &"")
	book.get_node("%TimetableTab").pressed.emit()
	assert_false(button.is_visible_in_tree(), "在野外可以重读预约，不能呼叫改期")
	book.get_node("%CancelWindow").pressed.emit()
	assert_eq(SessionRestorer.capture(s).rescue, first)
	book.dismiss()
	s.player.position = s.world_state.entities.get_entity(desk.instance_id).position
	s.interaction.input_blocked = false
	assert_true(s.inspect_target(desk.instance_id).ok)
	assert_true(book.get_node("%Timetable").is_visible_in_tree())
	choices.select(1)
	choices.item_selected.emit(1)
	button.pressed.emit()
	assert_eq(int(SessionRestorer.capture(s).rescue.start), 4680)
	assert_eq(int(SessionRestorer.capture(s).rescue.attempt), 2)
	book.get_node("%CancelWindow").pressed.emit()
	assert_false(s.expedition.done(&"m_09"))
	assert_eq(s.get_node("%RescueNotice").text, "")
	fire.health = 0
	button.pressed.emit()
	assert_false(s.expedition.done(&"m_09"))
	assert_string_contains(book.get_node("%WindowStatus").text, "火盆")
	fire.health = 300
	button.pressed.emit()
	assert_true(s.expedition.done(&"m_09"))
	assert_eq(s.supplies.inventory.get_inventory(&"pack").to_snapshot(), pack)
	await get_tree().process_frame


func test_dawn_exactly_72_hours_ahead_and_same_morning_before_0600() -> void:
	var service := RescueEventService.new()
	var weather := WeatherSystem.new()
	for i: int in 4:
		weather._plans.append(["clear", "clear", "clear", "rain", "clear", "clear"])
	assert_eq(service.available_windows(359.0, weather), [360, 1800, 3240])
	assert_eq(service.available_windows(360.0, weather), [360, 1800, 3240, 4680])
	assert_eq(service.available_windows(360.1, weather), [1800, 3240, 4680])
	assert_false(service.reserve(4680, 359.0, weather).ok)
	watch_signals(service)
	assert_true(service.reserve(360, 359.0, weather).ok)
	assert_signal_emit_count(service, "alert", 1)
	service.advance(359.5)
	service.advance(419.99)
	assert_signal_emit_count(service, "alert", 1)
	service.advance(420.0)
	assert_eq(service.status, &"missed")
	assert_signal_emit_count(service, "alert", 2)


func test_reminder_reload_expiry_and_rebooking_preserve_the_absolute_day_and_world() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	_marked(s)
	var book: ExpeditionPanel = s.get_node("%Journal")
	var button := book.get_node_or_null("%ReserveWindow") as Button
	assert_not_null(button)
	if button == null:
		return
	s.player.position = s.relay_position
	assert_true(s.inspect_target(&"relay_console").ok)
	button.pressed.emit()
	book.dismiss()
	s.world_clock.game_minutes = 1559
	s.set_paused(true)
	s.advance_simulation(10.0)
	assert_false(SessionRestorer.capture(s).rescue.reminded)
	s.set_paused(false)
	s.advance_simulation(1.5)
	assert_true(SessionRestorer.capture(s).rescue.reminded)
	assert_string_contains(s.get_node("%Message").text, "4 小时")
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	assert_eq(int(SessionRestorer.capture(s).rescue.start), 1800)
	assert_true(SessionRestorer.capture(s).rescue.reminded)
	assert_string_contains(s.get_node("%RescueNotice").text, "第2天")
	assert_false("4 小时" in s.get_node("%Message").text, "读取预约不会重播提示")
	s.world_clock.game_minutes = 1859
	s.advance_simulation(1.5)
	assert_false(s.expedition.done(&"m_09"), "07:00 后未发信号可重新预约")
	assert_true(s.expedition.done(&"m_08"))
	assert_true(s.inspect_target(&"relay_console").ok)
	assert_string_contains(s.get_node("%Journal/%WindowStatus").text, "错过")
	s.get_node("%Journal/%ReserveWindow").pressed.emit()
	assert_eq(int(SessionRestorer.capture(s).rescue.start), 4680)
	assert_true(s.expedition.done(&"m_09"))
	var candidate := SessionRestorer.capture(s)
	candidate.rescue.start = 3240
	assert_true(app.saves.write_slot(1, "manual_2", candidate).ok)
	assert_false(app.load_game("manual_2").ok, "不得恢复一个天气不符的预约")
	assert_same(app.active_session, s)
	assert_eq(int(SessionRestorer.capture(s).rescue.start), 4680)
	await get_tree().process_frame


func test_signal_burns_once_pauses_and_can_fail_away_without_losing_the_station() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var fire := _marked(s)
	var book := s.expedition.rescue
	assert_true(book.reserve(1800, 480, s.weather).ok)
	s.world_clock.game_minutes = 1800
	book.advance(1800)
	s.player.position = s.world_state.entities.get_entity(fire.instance_id).position
	assert_true(s.inspect_target(fire.instance_id).ok)
	var button := s.get_node_or_null("%CampControls/%SignalFire") as Button
	assert_not_null(button, "火盆须提供发信操作")
	if button == null:
		return
	button.pressed.emit()
	assert_eq(book.status, &"booked", "缺料不开始")
	assert_string_contains(s.get_node("%CampControls/%Stock").text, "树脂")
	for id: StringName in [&"wood", &"resin"]:
		var item := ItemStack.new()
		item.instance_id = StringName("signal_" + String(id))
		item.definition_id = id
		item.quantity = 8 if id == &"wood" else 2
		assert_true(s.supplies.inventory.add(&"pack", item).ok)
	button.pressed.emit()
	assert_eq(book.status, &"signaling")
	assert_null(s.supplies.inventory.get_item(&"pack", &"signal_wood"))
	assert_false(s.get_node("%CampControls").visible)
	s.advance_simulation(59.0)
	var before := SessionRestorer.capture(s)
	assert_eq(before.signal_fire.raiders.size(), 0)
	s.set_paused(true)
	s.advance_simulation(5.0)
	assert_eq(SessionRestorer.capture(s).signal_fire, before.signal_fire)
	s.set_paused(false)
	s.advance_simulation(2.0)
	assert_eq(SessionRestorer.capture(s).signal_fire.raiders.size(), 2)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	assert_almost_eq(float(SessionRestorer.capture(s).signal_fire.seconds), 61.0, 0.01)
	assert_eq(SessionRestorer.capture(s).signal_fire.raiders.size(), 2)
	s.player.position = s.relay_position
	s.advance_simulation(30.0)
	assert_eq(s.expedition.rescue.status, &"signaling", "离开满20游戏分钟仍来得及返回")
	s.advance_simulation(0.1)
	assert_eq(s.expedition.rescue.status, &"failed")
	assert_true(s.expedition.done(&"m_08"))
	assert_eq(SessionRestorer.capture(s).signal_fire, {})
	assert_null(s.supplies.inventory.get_item(&"pack", &"signal_resin"))
	await get_tree().process_frame


func test_handmade_decoys_are_thrown_and_keep_their_remaining_sound_after_loading() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	for id: StringName in [&"scrap", &"stone", &"fiber"]:
		var material := ItemStack.new()
		material.instance_id = StringName("noise_" + String(id))
		material.definition_id = id
		assert_true(s.supplies.inventory.add(&"pack", material).ok)
	s.open_crafting()
	var crafted := s.start_crafting(&"r_decoy")
	assert_true(crafted.ok, "能用普通材料做两个引敌响罐")
	if not crafted.ok:
		return
	s.advance_simulation(6.1)
	var pack := s.supplies.inventory.get_inventory(&"pack")
	var decoy: ItemStack
	for item: ItemStack in pack.stacks:
		if item.definition_id == &"decoy":
			decoy = item
	assert_not_null(decoy)
	assert_eq(decoy.quantity, 2)
	s._quickbar.bind_item(3, decoy.instance_id)
	s._quickbar.select_slot(3)
	var at := s.player.position + Vector2(16, 16)
	assert_true(s.held_items.use_quick_item(at).ok)
	assert_eq(s.supplies.inventory.get_item(&"pack", decoy.instance_id).quantity, 1)
	s.advance_simulation(3)
	var after := SessionRestorer.capture(s)
	assert_almost_eq(float(after.combat.decoys[0].left), 5.0, 0.02)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	assert_eq(SessionRestorer.capture(s).combat.decoys, after.combat.decoys)
	s.advance_simulation(5.1)
	assert_true(SessionRestorer.capture(s).combat.decoys.is_empty())
	await get_tree().process_frame


func _light_booked_fire(s: GameSession) -> BuildingState:
	var fire := _marked(s)
	assert_true(s.expedition.rescue.reserve(1800, 480, s.weather).ok)
	s.world_clock.game_minutes = 1800
	s.expedition.rescue.advance(1800)
	s.player.position = s.world_state.entities.get_entity(fire.instance_id).position
	for id: StringName in [&"wood", &"resin"]:
		var stack := ItemStack.new()
		stack.instance_id = StringName("watch_" + String(id))
		stack.definition_id = id
		stack.quantity = 8 if id == &"wood" else 2
		assert_true(s.supplies.inventory.add(&"pack", stack).ok)
	assert_true(s.inspect_target(fire.instance_id).ok)
	s.get_node("%CampControls/%SignalFire").pressed.emit()
	return fire


func test_patrols_can_be_led_away_and_an_unboarded_boat_leaves_in_one_hour() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var fire := _light_booked_fire(s)
	var center := s.grid.cell_to_world(Vector2i(402, 247))
	for t: int in range(181):
		s.player.position = center + Vector2.from_angle(t * 0.36) * 8.0 * WorldGrid.CELL_SIZE
		s.advance_simulation(1)
		if t == 121:
			assert_eq(s.bay.raiders.size(), 4)
			assert_true(s.bay.raiders[2].dog)
	assert_gt(s.survival_state.health, 0.0)
	assert_gt(fire.health, 0.0)
	assert_true(s.expedition.done(&"m_10"))
	assert_true(s.get_node("%CampControls").visible, "船抵达时暂停，角色仍在岸上")
	var hull := s.bay._boat.position
	assert_true(
		(
			s.grid.terrain_at(s.grid.world_to_cell(hull))
			in [WorldGrid.Terrain.DEEP_WATER, WorldGrid.Terrain.SHALLOW_WATER]
		),
		"救援艇停在水面"
	)
	var arrived := s.world_clock.game_minutes
	s.advance_simulation(150)
	assert_eq(s.world_clock.game_minutes, arrived)
	s.get_node("%CampControls/%Back").pressed.emit()
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	assert_eq(s.expedition.rescue.status, &"arrived")
	s.advance_simulation(89.8)
	assert_eq(s.expedition.rescue.status, &"arrived")
	s.advance_simulation(0.3)
	assert_eq(s.expedition.rescue.status, &"departed")
	assert_true(s.expedition.rescue.reserve(4680, s.world_clock.game_minutes, s.weather).ok)
	await get_tree().process_frame


func test_abandoned_brazier_takes_patrol_damage_and_the_player_can_call_again() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var fire := _light_booked_fire(s)
	assert_true(s.grid.is_walkable(Vector2i(387, 272)))
	s.player.position = s.grid.cell_to_world(Vector2i(387, 272))
	s.advance_simulation(173.0)
	assert_eq(fire.health, 0.0)
	assert_eq(s.expedition.rescue.status, &"failed")
	assert_true(s.expedition.done(&"m_08"))
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	assert_false(s.relay.has_bay_brazier())
	s.player.position = s.relay_position
	assert_true(s.inspect_target(&"relay_console").ok)
	s.get_node("%Journal/%ReserveWindow").pressed.emit()
	assert_string_contains(s.get_node("%Journal/%WindowStatus").text, "火盆")
	s.get_node("%Journal").dismiss()
	for id: StringName in [&"wood", &"stone", &"scrap"]:
		var material := ItemStack.new()
		material.definition_id = id
		material.instance_id = StringName("rebuild_" + String(id))
		material.quantity = {&"wood": 12, &"stone": 8, &"scrap": 4}[id]
		assert_true(s.supplies.inventory.add(&"pack", material).ok)
	var replacement := Vector2i(405, 250)
	s.player.position = s.grid.cell_to_world(replacement + Vector2i(1, 2))
	assert_true(s.start_building(&"b_signal_brazier", replacement, 0).ok)
	s.advance_simulation(31.0)
	assert_true(s.relay.has_bay_brazier())
	s.player.position = s.relay_position
	assert_true(s.inspect_target(&"relay_console").ok)
	s.get_node("%Journal/%ReserveWindow").pressed.emit()
	assert_eq(s.expedition.rescue.status, &"booked")
	assert_eq(s.expedition.rescue.attempt, 2)
	await get_tree().process_frame


func test_cancelling_the_lit_signal_from_its_fire_spends_fuel_and_removes_the_patrol() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var fire := _light_booked_fire(s)
	s.advance_simulation(61)
	assert_true(s.inspect_target(fire.instance_id).ok)
	var button: Button = s.get_node("%CampControls/%SignalFire")
	assert_string_contains(button.text, "取消")
	button.pressed.emit()
	assert_eq(s.expedition.rescue.status, &"failed")
	assert_true(s.bay.raiders.is_empty())
	assert_false(s.supplies.crafting.ingredient_counts(&"").has(&"resin"))
	await get_tree().process_frame


func test_patrol_commits_to_its_warned_strike_and_frontal_guard_uses_stamina() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var at := s.player.position
	var enemy: BayRaider = autofree(BayRaider.new())
	enemy.setup(false, at + Vector2(12, 0), s.buildings.rules.navigation)
	assert_eq(enemy.step(0.1, at, at), &"")
	assert_gt(enemy.windup, 0.0)
	assert_eq(enemy.step(1.0, at + Vector2(0, 14), at), &"", "侧移离开预警圈后攻击应落空")
	s.combat.guarding = true
	s.combat.aim = Vector2.RIGHT
	var hp := s.survival_state.health
	var stamina := s.survival_state.stamina
	s.combat.receive_patrol_hit(enemy, 14)
	assert_almost_eq(s.survival_state.health, hp - 7.7, 0.001)
	assert_eq(s.survival_state.stamina, stamina - 8.0)
	await get_tree().process_frame
