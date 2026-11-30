extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _session() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	app.get_node("MainMenu/%StartButton").pressed.emit()
	var session: Node = app.active_session
	session.set_process(false)
	return session


func _visit(session: Node, id: StringName) -> void:
	var object: WorldEntityState = session.world_state.entities.get_entity(id)
	session.player.position = object.position
	assert_true(session.inspect_target(id).ok)


func _camp(session: Node) -> BuildingState:
	_visit(session, &"coast_crate_01")
	session.advance_simulation(3)
	session.transfer_item(&"coast_crate_01", &"start_match", 1)
	session.close_inventory()
	for source: StringName in [
		&"coast_clay_01", &"coast_shellfish_01", &"coast_wood_01", &"coast_stone_01"
	]:
		_visit(session, source)
	assert_true(session.start_building(&"b_firepit", Vector2i(258, 415), 0).ok)
	session.advance_simulation(7.5)
	var fire: BuildingState = session.buildings.facilities.values()[0]
	_visit(session, fire.instance_id)
	assert_true(session.tend_campfire(fire.instance_id).ok)
	return fire


func _item(inv: InventoryService, definition: StringName) -> ItemStack:
	for stack: ItemStack in inv.get_inventory(&"pack").stacks:
		if stack.definition_id == definition:
			return stack
	return null


func test_pot_and_stream_produce_a_litre_of_clean_water_without_double_fuel() -> void:
	var s := _session()
	var fire := _camp(s)
	assert_true(s.has_method("open_camp_kitchen"), "点着的篝火可以加工")
	if not s.has_method("open_camp_kitchen"):
		return
	var inv: InventoryService = s.supplies.inventory
	_visit(s, fire.instance_id)
	s.open_camp_kitchen()
	assert_true(s.start_crafting(&"r_pot").ok)
	s.advance_simulation(15)
	assert_almost_eq(fire.fuel_minutes, 60.0, 0.0001)
	var pot := _item(inv, &"clay_pot")
	assert_not_null(pot)
	if pot == null:
		return
	_visit(s, &"coast_creek")
	assert_true(s.collect_water(pot.instance_id, 1.0).ok)
	assert_eq(inv.get_item(&"pack", pot.instance_id).liquid_definition_id, &"raw_water")
	s.close_inventory()
	_visit(s, fire.instance_id)
	s.open_camp_kitchen()
	assert_true(s.start_crafting(&"r_boil", pot.instance_id, pot.instance_id).ok)
	s.advance_simulation(7.5)
	pot = inv.get_item(&"pack", pot.instance_id)
	assert_eq(pot.liquid_definition_id, &"clean_water")
	assert_eq(pot.liquid_volume_l, 1.0)
	assert_null(_item(inv, &"wood"))
	assert_almost_eq(fire.fuel_minutes, 60.0, 0.0001)
	s.open_inventory()
	assert_true(s.use_item(pot.instance_id).ok)
	s.advance_simulation(1.5)
	assert_eq(inv.get_item(&"pack", pot.instance_id).liquid_volume_l, 0.75)
	assert_almost_eq(fire.fuel_minutes, 59.0, 0.0001)


func test_fire_loss_cancels_cooking_and_baked_shellfish_is_edible() -> void:
	var s := _session()
	var fire := _camp(s)
	if not s.has_method("open_camp_kitchen"):
		fail_test("烹饪要随火势取消")
		return
	var inv: InventoryService = s.supplies.inventory
	_visit(s, fire.instance_id)
	s.open_camp_kitchen()
	assert_true(s.start_crafting(&"r_shellfish").ok)
	fire.lit = false
	s.advance_simulation(1.5)
	assert_null(s.supplies.active)
	assert_eq(_item(inv, &"shellfish").quantity, 4)
	assert_eq(_item(inv, &"wood").quantity, 3)
	fire.lit = true
	_visit(s, fire.instance_id)
	s.open_camp_kitchen()
	assert_true(s.start_crafting(&"r_shellfish").ok)
	s.advance_simulation(6)
	var cooked := _item(inv, &"cooked_shellfish")
	assert_not_null(cooked)
	if cooked == null:
		return
	assert_eq(_item(inv, &"shellfish").quantity, 3)
	assert_eq(_item(inv, &"wood").quantity, 2)
	assert_eq(cooked.freshness_remaining_game_minutes, 1440.0)
	var hunger: float = s.survival_state.satiety
	s.open_inventory()
	assert_true(s.use_item(cooked.instance_id).ok)
	s.advance_simulation(1.5)
	assert_gt(s.survival_state.satiety, hunger + 13)


func test_overfilled_pot_requires_separate_vessel_and_capacity_loss_keeps_water_and_fuel() -> void:
	var s := _session()
	var fire := _camp(s)
	var inv: InventoryService = s.supplies.inventory
	_visit(s, fire.instance_id)
	s.open_camp_kitchen()
	assert_true(s.start_crafting(&"r_pot").ok)
	s.advance_simulation(15)
	var pot_id := _item(inv, &"clay_pot").instance_id
	_visit(s, &"coast_creek")
	assert_true(s.collect_water(pot_id, 1.0).ok)
	assert_true(s.collect_water(pot_id, 0.25).ok)
	var canteen := _item(inv, &"canteen").instance_id
	assert_eq(s.collect_water(canteen, 0.25).code, &"mixed_liquids")
	s.close_inventory()
	_visit(s, fire.instance_id)
	s.open_camp_kitchen()
	var before := inv.to_snapshot()
	assert_eq(s.start_crafting(&"r_boil", pot_id, pot_id).code, &"requires_exact_litre")
	assert_eq(s.start_crafting(&"r_boil", pot_id, canteen).code, &"no_capacity")
	assert_eq(inv.to_snapshot(), before)
	assert_true(s.supplies.liquids.empty(canteen, true).ok)
	assert_true(s.start_crafting(&"r_boil", pot_id, canteen).ok)
	assert_eq(s.supplies.liquids.empty(pot_id, true).code, &"reserved_items")
	assert_true(s.supplies.liquids.fill(canteen, &"sea_water", 0.25).ok)
	s.advance_simulation(7.5)
	assert_eq(inv.get_item(&"pack", pot_id).liquid_volume_l, 1.25)
	assert_eq(inv.get_item(&"pack", canteen).liquid_definition_id, &"sea_water")
	assert_eq(_item(inv, &"wood").quantity, 1)
	assert_true(s.supplies.liquids.empty(canteen, true).ok)
	_visit(s, fire.instance_id)
	s.open_camp_kitchen()
	assert_true(s.start_crafting(&"r_boil", pot_id, canteen).ok)
	s.advance_simulation(7.5)
	assert_eq(inv.get_item(&"pack", pot_id).liquid_volume_l, 0.25)
	assert_eq(inv.get_item(&"pack", pot_id).liquid_definition_id, &"raw_water")
	assert_eq(inv.get_item(&"pack", canteen).liquid_volume_l, 1.0)
	assert_eq(inv.get_item(&"pack", canteen).liquid_definition_id, &"clean_water")
	assert_null(_item(inv, &"wood"))


func test_game_meat_can_be_roasted_or_eaten_raw_with_consent() -> void:
	var s := _session()
	var fire := _camp(s)
	_visit(s, &"coast_crate_01")
	assert_true(s.transfer_item(&"coast_crate_01", &"start_salvage_knife", 1).ok)
	s.close_inventory()
	var boar: ForestBoar = s.get_node("WorldViewport/Island/ForestBoar")
	boar.receive_hit(boar.health, s.player.position)
	_visit(s, boar.entity.instance_id)
	s.advance_simulation(7.5)
	assert_true(s.transfer_item(boar.entity.instance_id, &"forest_boar_01_raw_meat", 2).ok)
	s.close_inventory()
	_visit(s, fire.instance_id)
	s.open_camp_kitchen()
	assert_true(s.start_crafting(&"r_meat").ok)
	s.advance_simulation(9)
	var inv: InventoryService = s.supplies.inventory
	var cooked := _item(inv, &"cooked_meat")
	assert_not_null(cooked)
	if cooked == null:
		return
	assert_eq(cooked.freshness_remaining_game_minutes, 1440.0)
	assert_eq(_item(inv, &"wood").quantity, 2)
	assert_eq(_item(inv, &"raw_meat").quantity, 1)
	s.survival_state.satiety = 42.0
	s.open_inventory()
	assert_true(s.use_item(cooked.instance_id).ok)
	s.advance_simulation(1.5)
	assert_almost_eq(s.survival_state.satiety, 72.0, 0.1)
	assert_eq(s.survival_state.poison_minutes, 0.0)
	s.open_inventory()
	var raw_id := _item(inv, &"raw_meat").instance_id
	assert_eq(s.use_item(raw_id).code, &"confirm_unsafe_food")
	assert_eq(inv.get_item(&"pack", raw_id).quantity, 1)
	assert_true(s.use_item(raw_id, &"", true).ok)
	s.advance_simulation(1.5)
	assert_null(inv.get_item(&"pack", raw_id))
	assert_eq(s.survival_state.poison_minutes, 360.0)
