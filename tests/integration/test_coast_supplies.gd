extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const BAG := &"coast_crate_01"


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	app.get_node("MainMenu/%StartButton").pressed.emit()
	var session: Node = app.active_session
	session.set_process(false)
	return session


func test_search_pauses_cancels_and_opens_once() -> void:
	var session := _start()
	var supplies: Variant = session.get("supplies")
	assert_not_null(supplies, "新游戏必须装入真实补给")
	if supplies == null:
		return
	var bag: WorldEntityState = session.world_state.entities.get_entity(BAG)
	var origin: Vector2 = session.player.position
	var before: Dictionary = supplies.inventory.to_snapshot()
	assert_true(session.inspect_target(BAG).ok)
	session.advance_simulation(1.5)
	assert_false(bag.opened)
	session.set_paused(true)
	session.advance_simulation(10.0)
	assert_false(bag.opened)
	session.set_paused(false)
	session.player.position += Vector2.RIGHT
	session.advance_simulation(1.5)
	assert_false(bag.opened)
	assert_eq(supplies.inventory.to_snapshot().inventories, before.inventories)
	session.player.position = origin
	assert_true(session.inspect_target(BAG).ok)
	session.advance_simulation(3.0)
	assert_true(bag.opened)
	assert_true(session.get_node("%InventoryPanel").visible)
	assert_true(session.world_clock.paused)
	assert_true(session.transfer_item(BAG, &"start_bandage", 2).ok)
	session.close_inventory()
	assert_true(session.inspect_target(BAG).ok)
	assert_true(session.get_node("%InventoryPanel").visible)
	assert_null(supplies.inventory.get_item(BAG, &"start_bandage"))
	assert_eq(supplies.inventory.get_item(&"pack", &"start_bandage").quantity, 2)


func test_sip_and_biscuit_consume_once_and_update_real_survival_state() -> void:
	var session := _start()
	var supplies: Variant = session.get("supplies")
	assert_not_null(supplies, "角色随身库存必须存在")
	if supplies == null:
		return
	var inv: InventoryService = supplies.inventory
	var initial_mass := inv.get_inventory(&"pack").total_weight_kg(session.definitions)
	assert_eq(inv.get_item(&"pack", &"start_canteen").liquid_volume_l, 0.5)
	session.open_inventory()
	assert_true(session.use_item(&"start_canteen").ok)
	session.advance_simulation(0.75)
	assert_eq(inv.get_item(&"pack", &"start_canteen").liquid_volume_l, 0.5)
	assert_false(inv.transfer(&"pack", BAG, &"start_canteen", 1).ok)
	session.advance_simulation(0.75)
	assert_eq(inv.get_item(&"pack", &"start_canteen").liquid_volume_l, 0.25)
	assert_almost_eq(session.survival_state.hydration, 94.9, 0.001)
	session.open_inventory()
	assert_true(session.use_item(&"start_biscuit").ok)
	session.advance_simulation(1.5)
	assert_eq(inv.get_item(&"pack", &"start_biscuit").quantity, 1)
	assert_almost_eq(session.survival_state.satiety, 83.0 - 8.0 / 60.0, 0.001)
	assert_almost_eq(
		inv.get_inventory(&"pack").total_weight_kg(session.definitions), initial_mass - 0.45, 0.0001
	)
	session.open_inventory()
	assert_true(session.use_item(&"start_canteen").ok)
	session.advance_simulation(1.5)
	assert_eq(inv.get_item(&"pack", &"start_canteen").liquid_volume_l, 0.0)


func test_looted_bandage_only_treats_selected_wound_and_damage_interrupts() -> void:
	var session := _start()
	var supplies: Variant = session.get("supplies")
	assert_not_null(supplies)
	if supplies == null:
		return
	assert_true(session.inspect_target(BAG).ok)
	session.advance_simulation(3.0)
	assert_true(session.transfer_item(BAG, &"start_bandage", 2).ok)
	session.close_inventory()
	session.injury_service.receive_hit(12, true)
	session.injury_service.receive_hit(12, true)
	var wound: StringName = session.survival_state.wounds[1].wound_id
	session.open_inventory()
	assert_true(session.use_item(&"start_bandage", wound).ok)
	session.advance_simulation(1.0)
	session.injury_service.receive_hit(1, false)
	session.advance_simulation(4.5)
	assert_eq(supplies.inventory.get_item(&"pack", &"start_bandage").quantity, 2)
	assert_eq(session.survival_state.bleeding_layers(), 2)
	session.open_inventory()
	assert_true(session.use_item(&"start_bandage", wound).ok)
	session.advance_simulation(4.5)
	assert_true(session.survival_state.wounds[0].bleeding)
	assert_false(session.survival_state.wounds[1].bleeding)
	assert_eq(supplies.inventory.get_item(&"pack", &"start_bandage").quantity, 1)


func test_coast_hand_picking_marks_only_successful_yields_and_all_five_sources_exist() -> void:
	var session := _start()
	var yields := {"wood": 8, "stone": 8, "fiber": 8, "clay": 6, "shellfish": 4}
	for id: String in yields:
		var point: WorldEntityState = session.world_state.entities.get_entity(
			StringName("coast_" + id + "_01")
		)
		assert_not_null(point, id)
		if point == null:
			continue
		session.player.position = point.position
		assert_true(session.inspect_target(point.instance_id).ok)
		assert_true(point.depleted)
		assert_false(session.inspect_target(point.instance_id).ok)
		var acquired: ItemStack = session.supplies.inventory.get_item(&"pack", point.instance_id)
		assert_not_null(acquired)
		if acquired != null:
			assert_eq(acquired.quantity, int(yields[id]))
			if id == "shellfish":
				assert_eq(acquired.freshness_remaining_game_minutes, 720.0)


func test_overweight_pack_slows_player_and_failed_pickup_keeps_source() -> void:
	var session := _start()
	var inv: InventoryService = session.supplies.inventory
	for index: int in 2:
		var ballast := ItemStack.new()
		ballast.definition_id = &"stone"
		ballast.instance_id = StringName("ballast_%d" % index)
		ballast.quantity = 20
		assert_true(inv.add(&"pack", ballast).ok)
	var point: WorldEntityState = session.world_state.entities.get_entity(&"coast_wood_01")
	session.player.position = point.position
	assert_true(session.inspect_target(point.instance_id).ok)
	assert_true(session.player.overburdened)
	var stone: WorldEntityState = session.world_state.entities.get_entity(&"coast_stone_01")
	if stone == null:
		fail_test("海岸应有固定石头")
		return
	var extra := ItemStack.new()
	extra.definition_id = &"stone"
	extra.instance_id = &"ballast_extra"
	extra.quantity = 6
	assert_true(inv.add(&"pack", extra).ok)
	session.player.position = stone.position
	assert_false(session.inspect_target(stone.instance_id).ok)
	assert_false(stone.depleted)


func test_coast_wood_recovers_on_its_own_deadline_and_preserves_the_first_stack() -> void:
	var session := _start()
	var id := &"coast_wood_01"
	var node: WorldEntityState = session.world_state.entities.get_entity(id)
	session.player.position = node.position
	assert_true(session.inspect_target(id).ok)
	var inv: InventoryService = session.supplies.inventory
	var initial_time: float = session.world_clock.game_minutes
	session.world_clock.game_minutes = initial_time + 1439.0
	session.advance_simulation(0.75)
	assert_false(session.inspect_target(id).ok, "差半分钟，尚未再生")
	session.set_paused(true)
	session.advance_simulation(3.0)
	session.set_paused(false)
	assert_true(node.depleted)
	session.advance_simulation(0.75)
	assert_false(node.depleted, "经过 24 游戏小时，木料可再采")
	if node.depleted:
		return
	assert_true(session.inspect_target(id).ok)
	assert_eq(inv.get_item(&"pack", id).quantity, 16)
	assert_false(session.inspect_target(id).ok)


func test_second_shellfish_harvest_waits_for_low_tide_after_its_daily_recovery() -> void:
	var s := _start()
	var id := &"coast_shellfish_01"
	s.player.position = s.world_state.entities.get_entity(id).position
	assert_true(s.inspect_target(id).ok, "苏醒滩首份固定贝肉随时可取")
	s.world_clock.game_minutes += 1440
	s.advance_simulation(0.1)
	assert_false(s.tide.is_low_tide(s.world_clock.game_minutes))
	assert_eq(s.inspect_target(id).code, &"high_tide")
	s.world_clock.game_minutes += 120
	assert_true(s.tide.is_low_tide(s.world_clock.game_minutes))
	assert_true(s.inspect_target(id).ok)
