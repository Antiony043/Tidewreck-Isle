extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _stock(inv: InventoryService, id: StringName, amount: int) -> ItemStack:
	var item := ItemStack.new()
	item.definition_id = id
	item.instance_id = StringName("kitchen_" + String(id))
	item.quantity = amount
	item.freshness_remaining_game_minutes = inv._registry.get_definition(id).shelf_life_game_minutes
	if item.freshness_remaining_game_minutes == 0:
		item.freshness_remaining_game_minutes = -1
	assert_true(inv.add(&"pack", item).ok)
	return item


func test_stew_and_tea_share_a_pot_without_consuming_it_or_double_burning_wood() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var inv := s.supplies.inventory
	for target: StringName in [&"coast_wood_01", &"coast_stone_01", &"coast_crate_01"]:
		s.player.position = s.world_state.entities.get_entity(target).position
		assert_true(s.inspect_target(target).ok)
	s.advance_simulation(3.1)
	assert_true(s.transfer_item(&"coast_crate_01", &"start_match", 1).ok)
	s.close_inventory()
	s.player.position = s.grid.cell_to_world(Vector2i(258, 416))
	assert_true(s.start_building(&"b_firepit", Vector2i(258, 415), 0).ok)
	s.advance_simulation(7.6)
	var fire: BuildingState = s.buildings.facilities.values()[0]
	assert_true(s.inspect_target(fire.instance_id).ok)
	assert_true(s.tend_campfire(fire.instance_id).ok)
	var pot := _stock(inv, &"clay_pot", 1)
	_stock(inv, &"root_crop", 2)
	_stock(inv, &"raw_meat", 1)
	_stock(inv, &"herb", 2)
	_stock(inv, &"wood", 6)
	assert_true(s.inspect_target(fire.instance_id).ok)
	s.open_camp_kitchen()
	var start := s.start_crafting(&"r_stew")
	assert_true(start.ok, String(start.code))
	if not start.ok:
		return
	assert_eq(inv.available_quantity(&"pack", pot.instance_id), 0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	inv = s.supplies.inventory
	s.advance_simulation(18.0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"stew", 0), 2)
	assert_not_null(inv.get_item(&"pack", pot.instance_id))
	assert_eq(inv.get_item(&"pack", &"start_canteen").liquid_volume_l, 0.0)
	assert_true(s.supplies.liquids.fill(pot.instance_id, &"clean_water", 0.5).ok)
	assert_true(s.inspect_target(fire.instance_id).ok)
	s.open_camp_kitchen()
	assert_true(s.start_crafting(&"r_tea").ok)
	s.advance_simulation(12.0)
	assert_eq(inv.get_item(&"pack", pot.instance_id).liquid_volume_l, 0.0)
	var tea: ItemStack
	for item: ItemStack in inv.get_inventory(&"pack").stacks:
		if item.definition_id == &"herbal_tea":
			tea = item
	assert_not_null(tea)
	if tea == null:
		return
	assert_eq(tea.quantity, 2)
	s.survival_state.poison_minutes = 300
	s.survival_state.hydration = 30
	s.open_inventory()
	assert_true(s.use_item(tea.instance_id).ok)
	s.advance_simulation(1.6)
	assert_gt(s.survival_state.hydration, 44.8)
	assert_lte(s.survival_state.poison_minutes, 60.0)
	await get_tree().process_frame
