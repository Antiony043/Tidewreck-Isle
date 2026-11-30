extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const SITE := Vector2i(258, 415)


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	app.get_node("MainMenu/%StartButton").pressed.emit()
	var s: Node = app.active_session
	s.set_process(false)
	for source: StringName in [&"coast_wood_01", &"coast_fiber_01", &"coast_stone_01"]:
		s.player.position = s.world_state.entities.get_entity(source).position
		assert_true(s.inspect_target(source).ok)
	s.open_crafting()
	assert_true(s.start_crafting(&"r_rope").ok)
	s.advance_simulation(6)
	return s


func test_built_chest_shares_only_its_open_stock_and_keeps_item_identity() -> void:
	var s := _start()
	var inv: InventoryService = s.supplies.inventory
	var started: OperationResult = s.start_building(&"b_chest", SITE, 0)
	assert_true(started.ok, "可用木料 6、绳索 1 施工：" + String(started.code))
	if not started.ok:
		return
	s.advance_simulation(15)
	var chest: BuildingState = s.buildings.facilities.values()[0]
	var id := chest.instance_id
	var stock := inv.get_inventory(id)
	assert_not_null(stock)
	if stock == null:
		return
	assert_eq(stock.slot_limit, 24)
	assert_eq(stock.soft_weight_limit_kg, 0.0)
	s.player.position = s.world_state.entities.get_entity(id).position
	assert_true(s.inspect_target(id).ok)
	var panel: Node = s.get_node("%InventoryPanel")
	assert_eq(panel.other_id, id)
	assert_string_contains(panel.get_node("%CacheTitle").text, "储物箱")
	assert_true(s.transfer_item(&"pack", &"start_canteen", 1).ok)
	assert_eq(inv.get_item(id, &"start_canteen").liquid_volume_l, 0.5)
	assert_true(s.transfer_item(&"pack", &"coast_stone_01", 8).ok)
	s.close_inventory()
	assert_true(s.inspect_target(id).ok)
	assert_eq(inv.get_inventory(id).stacks.size(), 2)
	s.open_crafting()
	assert_true(s.start_crafting(&"r_stone_knife").ok)
	s.advance_simulation(7.5)
	assert_eq(inv.get_item(id, &"coast_stone_01").quantity, 6)
	s.open_crafting()
	assert_false(s.start_crafting(&"r_stone_knife").ok, "单独打开手工制作不能从箱中隔空取料")
	s.close_crafting()
	assert_true(s.inspect_target(id).ok)
	assert_true(s.transfer_item(id, &"start_canteen", 1).ok)
	assert_eq(inv.get_item(&"pack", &"start_canteen").liquid_volume_l, 0.5)
	assert_null(inv.get_item(id, &"start_canteen"))
	assert_eq(inv.get_item(&"pack", &"coast_wood_01").quantity, 2)


func test_failed_chest_settlement_leaves_no_container_or_collision() -> void:
	var s := _start()
	var inv: InventoryService = s.supplies.inventory
	var before := inv.get_inventory(&"pack").to_snapshot()
	assert_true(s.start_building(&"b_chest", SITE, 0).ok)
	var action: PersonalActionState = s.supplies.active
	assert_true(s.supplies.locks.release_unsettled(action.action_id).ok)
	assert_false(s.buildings.finish(action, s.player.position).ok)
	assert_null(inv.get_inventory(action.target_instance_id))
	assert_null(s.world_state.entities.get_entity(action.target_instance_id))
	assert_false(s.grid.occupied.has(SITE))
	assert_eq(inv.get_inventory(&"pack").to_snapshot(), before)
