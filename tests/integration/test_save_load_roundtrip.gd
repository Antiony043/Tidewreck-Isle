extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func test_quick_slot_survives_fresh_app_and_resumes_search_once() -> void:
	var first: Node = autofree(APP.instantiate())
	add_child(first)
	first.get_node("MainMenu/%StartButton").pressed.emit()
	assert_true(first.has_method("save_game"), "活跃会话可写入磁盘")
	if not first.has_method("save_game"):
		return
	var folder: String = first.saves.directory
	var session: GameSession = first.active_session
	var bag := session.world_state.entities.get_entity(&"coast_crate_01")
	session.player.position = bag.position + Vector2.LEFT * 4
	assert_true(session.inspect_target(bag.instance_id).ok)
	session.advance_simulation(1.5)
	var action_id := session.supplies.active.action_id
	assert_true(first.save_game("quick").ok)
	var reopened: Node = autofree(APP.instantiate())
	add_child(reopened)
	reopened.saves.directory = folder
	var read: OperationResult = reopened.load_game("quick")
	assert_true(read.ok, String(read.code))
	if not read.ok:
		return
	var loaded: GameSession = reopened.active_session
	assert_eq(loaded.player.position, session.player.position)
	assert_eq(loaded.world_clock.game_minutes, session.world_clock.game_minutes)
	assert_eq(loaded.supplies.active.action_id, action_id)
	assert_almost_eq(loaded.supplies.active.remaining_duration, 1.0, 0.00001)
	loaded.advance_simulation(1.5)
	assert_true(loaded.get_node("%InventoryPanel").visible)
	assert_true(loaded.transfer_item(bag.instance_id, &"start_match", 1).ok)
	loaded.close_inventory()
	assert_true(reopened.save_game("quick").ok)
	assert_true(reopened.load_game("quick", true).ok)
	assert_eq(reopened.active_session.supplies.active.action_id, action_id)
	await get_tree().process_frame


func test_built_shelter_sleep_and_boar_carcass_resume_without_new_rewards() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	for id: StringName in [&"coast_wood_01", &"coast_fiber_01"]:
		s.player.position = s.world_state.entities.get_entity(id).position
		assert_true(s.inspect_target(id).ok)
	var site := Vector2i(258, 416)
	s.player.position = s.grid.cell_to_world(site + Vector2i.LEFT)
	assert_true(s.start_building(&"b_lean_to", site, 0).ok)
	s.advance_simulation(7.5)
	assert_true(app.save_game("manual_3").ok)
	var load_build: OperationResult = app.load_game("manual_3")
	assert_true(load_build.ok, String(load_build.code))
	if not load_build.ok:
		return
	s = app.active_session
	s.advance_simulation(15.0)
	assert_eq(s.buildings.facilities.size(), 1)
	var hut: BuildingState = s.buildings.facilities.values()[0]
	var door := s.world_state.entities.get_entity(hut.instance_id).position
	s.player.position = door
	s.combat.boars[0].receive_hit(80, s.player.position)
	s._quickbar.bind_item(4, &"start_canteen")
	assert_true(s.start_sleep(hut.instance_id).ok)
	s.advance_simulation(1.5)
	var remaining := s.sleep_controller.action.remaining_duration
	assert_true(app.save_game("quick").ok)
	var load_sleep: OperationResult = app.load_game("quick")
	assert_true(load_sleep.ok, String(load_sleep.code))
	if not load_sleep.ok:
		return
	s = app.active_session
	assert_eq(s.sleep_controller.action.remaining_duration, remaining)
	assert_eq(s.sleep_controller.time_scale, 12.0)
	assert_false(s.player.get_node("Visual").visible)
	assert_true(s.grid.is_walkable(site), "棚的地板可走，恢复不能把整块棚变成实墙")
	assert_eq(s.grid.floor_owners.get(site), hut.instance_id)
	assert_true(s.has_node("WorldViewport/Island/Objects/" + String(hut.instance_id) + "/Visual"))
	assert_true(s.world_state.entities.get_entity(&"coast_wood_01").depleted)
	assert_eq(s._quickbar.slots[4], &"start_canteen")
	assert_eq(s.combat.boars[0].phase, &"dead")
	assert_eq(s.supplies.inventory.get_inventory(&"forest_boar_01").stacks[0].quantity, 4)
	s.sleep_controller.wake()
	assert_true(app.load_game("rest").ok)
	assert_null(app.active_session.sleep_controller.action)
	assert_eq(app.active_session.player.position, door)
	assert_eq(app.active_session.sleep_controller.time_scale, 1.0)
	await get_tree().process_frame


func test_stowing_a_weapon_during_recovery_keeps_the_save_readable() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	assert_true(s.inspect_target(&"coast_crate_01").ok)
	s.advance_simulation(3)
	assert_true(s.transfer_item(&"coast_crate_01", &"start_salvage_knife", 1).ok)
	s.close_inventory()
	s._quickbar.bind_item(3, &"start_salvage_knife")
	assert_true(s.held_items.swing_at(s.player.position + Vector2.UP).ok)
	assert_true(s.inspect_target(&"coast_crate_01").ok)
	assert_true(s.transfer_item(&"pack", &"start_salvage_knife", 1).ok)
	assert_true(app.save_game("quick").ok)
	var result: OperationResult = app.load_game("quick")
	assert_true(result.ok, String(result.code))
	if not result.ok:
		return
	s = app.active_session
	assert_gt(s.combat.swing_left, 0.0)
	s.advance_simulation(0.75)
	assert_eq(
		s.supplies.inventory.get_item(&"coast_crate_01", &"start_salvage_knife").durability, 40.0
	)
	await get_tree().process_frame


func test_bandage_at_zero_remaining_settles_once_after_restarting() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	assert_true(s.inspect_target(&"coast_crate_01").ok)
	s.advance_simulation(3)
	assert_true(s.transfer_item(&"coast_crate_01", &"start_bandage", 2).ok)
	s.close_inventory()
	s.injury_service.receive_hit(12, true)
	var wound := StringName(s.survival_state.wounds[0].wound_id)
	s.open_inventory()
	assert_true(s.use_item(&"start_bandage", wound).ok)
	s.advance_simulation(1.5)
	assert_true(app.save_game("manual_1").ok)
	assert_true(app.load_game("manual_1").ok)
	s = app.active_session
	assert_eq(s.supplies.active.remaining_duration, 2.0)
	assert_true(s.supplies.locks.advance_action(s.supplies.active.action_id, 0.0, 2.0).ok)
	assert_true(app.save_game("manual_2").ok)
	assert_true(app.load_game("manual_2").ok)
	s = app.active_session
	assert_eq(s.supplies.active.remaining_duration, 0.0)
	assert_eq(s.survival_state.bleeding_layers(), 1)
	s.advance_simulation(0.1)
	assert_eq(s.survival_state.bleeding_layers(), 0)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"start_bandage").quantity, 1)
	assert_true(app.save_game("manual_3").ok)
	assert_true(app.load_game("manual_3").ok)
	s = app.active_session
	s.advance_simulation(5)
	assert_null(s.supplies.active)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"start_bandage").quantity, 1)
	await get_tree().process_frame


func test_bad_food_action_contract_does_not_replace_the_current_session() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	s.open_inventory()
	assert_true(s.use_item(&"start_biscuit").ok)
	var snapshot := SessionRestorer.capture(s)
	var stock := s.supplies.inventory.to_snapshot()
	for change: String in ["effect", "poison", "clock", "duration", "target"]:
		var data: Dictionary = snapshot.duplicate(true)
		var action: Dictionary = data.supplies.actions[0]
		match change:
			"effect":
				action.parameters.effect = "herbal_tea"
			"poison":
				action.parameters.poison = true
			"clock":
				action.clock_unit = "real_seconds"
			"duration":
				action.remaining_duration = 100.0
			"target":
				action.target_instance_id = "start_canteen"
		assert_true(app.saves.write_slot(1, "manual_1", data).ok)
		assert_false(app.load_game("manual_1").ok, change)
		assert_same(app.active_session, s)
		assert_eq(s.supplies.inventory.to_snapshot(), stock)


func test_legitimate_eating_midpoint_and_zero_remaining_restore_settle_once() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	s.open_inventory()
	assert_true(s.use_item(&"start_biscuit").ok)
	s.advance_simulation(0.75)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	assert_almost_eq(s.supplies.active.remaining_duration, 0.5, 0.00001)
	assert_true(s.supplies.locks.advance_action(s.supplies.active.action_id, 0.0, 0.5).ok)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	var satiety := s.survival_state.satiety
	s.advance_simulation(0.1)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"start_biscuit").quantity, 1)
	await get_tree().process_frame
	assert_gt(s.survival_state.satiety, satiety + 17.0)
	s.advance_simulation(0.1)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"start_biscuit").quantity, 1)
	await get_tree().process_frame


func test_food_that_spoils_during_eating_can_restore_and_cancels_without_consumption() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	var food := ItemStack.new()
	food.instance_id = &"expiry_during_eating"
	food.definition_id = &"cooked_fish"
	food.freshness_remaining_game_minutes = 0.1
	assert_true(s.supplies.inventory.add(&"pack", food).ok)
	s.open_inventory()
	assert_true(s.use_item(food.instance_id).ok)
	s.advance_simulation(0.3)
	assert_eq(
		s.supplies.inventory.get_item(&"pack", food.instance_id).definition_id, &"spoiled_food"
	)
	assert_not_null(s.supplies.active)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	var satiety := s.survival_state.satiety
	s.advance_simulation(1.3)
	assert_null(s.supplies.active)
	assert_eq(s.supplies.inventory.get_item(&"pack", food.instance_id).quantity, 1)
	assert_lte(s.survival_state.satiety, satiety)
	assert_eq(s.supplies.inventory.available_quantity(&"pack", food.instance_id), 1)
	await get_tree().process_frame


func test_death_read_button_restores_the_last_quick_slot_and_closes_the_death_panel() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var saved_world := s.world_id
	var saved_minutes := s.world_clock.game_minutes
	assert_true(app.save_game("quick").ok)
	s.injury_service.receive_hit(100.0)
	assert_true(s.get_node("%DeathPanel").visible)
	var death_load := s.get_node("%DeathLoad") as Button
	assert_not_null(death_load)
	if death_load == null:
		return
	death_load.pressed.emit()
	assert_not_null(app._files.panel, "死亡面板读取入口应打开存档页")
	if app._files.panel == null:
		return
	var read := app._files.panel.get_node("%Read") as Button
	assert_false(read.disabled, "刚保存的快速槽应可读取")
	read.pressed.emit()
	s = app.active_session
	assert_gt(s.survival_state.health, 0.0)
	assert_false(s.get_node("%DeathPanel").visible)
	assert_eq(s.world_id, saved_world)
	assert_eq(s.world_clock.game_minutes, saved_minutes)
	assert_null(app._files.panel)
	await get_tree().process_frame
