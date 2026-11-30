extends "res://addons/gut/test.gd"

const F := preload("res://tests/fixtures/inventory_fixture.gd")


func _start() -> Node:
	var app: Node = autofree(preload("res://tests/fixtures/isolated_app.gd").instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _stock(s: GameSession, id: StringName, amount: int, durability := -1.0) -> StringName:
	var definition: ItemDefinition = s.definitions.get_definition(id)
	var first: StringName = &""
	while amount > 0:
		var stack := F.stack(
			s.supplies.inventory._new_instance_id(), id, mini(amount, definition.stack_limit)
		)
		stack.durability = definition.max_durability if durability < 0.0 else durability
		amount -= stack.quantity
		assert_true(s.supplies.inventory.add(&"pack", stack).ok)
		if first == &"":
			first = stack.instance_id
	return first


func _wear(s: GameSession, id: StringName) -> bool:
	s._show_inventory(&"")
	s._inventory_panel.select_pack_item(id)
	var button: Button = s._inventory_panel.get_node_or_null("%EquipGear")
	assert_not_null(button, "必须有正式穿戴入口和状态，不能只接后台规则")
	if button == null:
		return false
	assert_true(button.visible)
	button.pressed.emit()
	return true


func test_real_wear_controls_preserve_selection_and_change_rain_and_hit_effects() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var cloak := _stock(s, &"rain_cloak", 1, 1.0)
	var vest := _stock(s, &"hide_vest", 1)
	if not _wear(s, cloak) or not _wear(s, vest):
		return
	assert_eq(s._inventory_panel.selected_pack_id(), vest)
	assert_string_contains(s._inventory_panel.get_node("%EquipGear").text, "卸下")
	assert_string_contains(s._inventory_panel.get_node("%EquipmentStatus").text, "30%")
	await get_tree().process_frame
	var paper: Control = s._inventory_panel.get_node("Center/Paper")
	assert_true(
		s._inventory_panel.get_global_rect().encloses(paper.get_global_rect()), "穿戴提示和状态不得撑出窗口"
	)
	assert_same(s.get_viewport().gui_get_focus_owner(), s._inventory_panel.get_node("%EquipGear"))
	assert_eq(s.current_environment().clothing, &"poncho")
	s.survival_state.wetness = 0.0
	s.survival_system.advance(
		0.0,
		60.0,
		&"idle",
		{"rain": true, "clothing": s.current_environment().clothing, "temperature": 26.0}
	)
	assert_almost_eq(s.survival_state.wetness, 12.0, 0.0001)
	assert_true(s.injury_service.receive_hit(20.0).ok)
	assert_eq(s.survival_state.health, 86.0)
	assert_eq(s.current_environment().clothing, &"ordinary")
	s.close_inventory()
	s._show_inventory(&"")
	assert_string_contains(s._inventory_panel.get_node("%EquipmentStatus").text, "破损")
	assert_string_contains(s._inventory_panel.get_node("%EquipmentStatus").text, "25%")
	await get_tree().process_frame


func test_pack_roundtrip_and_bad_equipment_reference_preserves_current_session() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var pack := _stock(s, &"reinforced_pack", 1)
	var cloak := _stock(s, &"rain_cloak", 1)
	if not _wear(s, pack) or not _wear(s, cloak):
		return
	s.close_inventory()
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	assert_true(s.supplies.equipment.is_equipped(pack))
	assert_true(s.supplies.equipment.is_equipped(cloak))
	assert_eq(s.supplies.inventory.get_inventory(&"pack").slot_limit, 32)
	assert_eq(s.current_environment().clothing, &"poncho")
	var snapshot := SessionRestorer.capture(s)
	snapshot.equipment.outer = "missing_cloak"
	assert_true(app.saves.write_slot(1, "quick", snapshot).ok)
	assert_false(app.load_game("quick").ok)
	assert_same(app.active_session, s)
	assert_true(s.supplies.equipment.is_equipped(cloak))
	await get_tree().process_frame


func test_workbench_clothing_and_repair_recover_mid_action_without_extra_outputs() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var definition: BuildingDefinition = s.definitions.get_definition(&"b_workbench")
	for id: StringName in definition.materials:
		_stock(s, id, definition.materials[id])
	var cell := Vector2i(248, 413)
	var area := PlacementRules.footprint(definition, cell, 0)
	s.player.position = s.grid.cell_to_world(PlacementRules.entrance(area, 0, definition))
	assert_true(s.start_building(&"b_workbench", cell, 0).ok)
	s.advance_simulation(definition.duration_game_minutes * 1.5 + 0.1)
	var bench: StringName = s.buildings.facilities.keys()[0]
	_stock(s, &"cloth", 14)
	_stock(s, &"hide", 6)
	_stock(s, &"resin", 2)
	_stock(s, &"rope", 5)
	for recipe: StringName in [&"r_cloak", &"r_vest", &"r_pack"]:
		assert_true(s.inspect_target(bench).ok)
		var recipes: ItemList = s._craft_panel.get_node("%Recipes")
		var index := -1
		for n: int in recipes.item_count:
			if recipes.get_item_metadata(n) == recipe:
				index = n
		assert_gte(index, 0, "工位须列出正式配方")
		if index < 0:
			return
		recipes.select(index)
		recipes.item_selected.emit(index)
		assert_true(s.start_crafting(recipe).ok)
		s.advance_simulation(12.0)
		assert_true(app.save_game("quick").ok)
		assert_true(app.load_game("quick").ok)
		s = app.active_session
		s.set_process(false)
		s.advance_simulation(30.0)
	var cloak: StringName = &""
	for item: ItemStack in s.supplies.inventory.get_inventory(&"pack").stacks:
		if item.definition_id == &"rain_cloak":
			cloak = item.instance_id
	if not _wear(s, cloak):
		return
	s.close_inventory()
	for hit: int in 100:
		s.supplies.inventory.wear_tool(cloak)
	assert_true(s.inspect_target(bench).ok)
	assert_eq(s.supplies.inventory.get_item(&"pack", cloak).durability, 0.0)
	# Cloth repair is performed at the repair bench, with the same worn item reference.
	var plan: BuildingDefinition = s.definitions.get_definition(&"b_repair_bench")
	s.close_crafting()
	s.expedition.read_note(&"bp_repair")
	for id: StringName in plan.materials:
		_stock(s, id, plan.materials[id])
	cell = Vector2i(242, 413)
	area = PlacementRules.footprint(plan, cell, 0)
	s.player.position = s.grid.cell_to_world(PlacementRules.entrance(area, 0, plan))
	var built := s.start_building(&"b_repair_bench", cell, 0)
	assert_true(built.ok, String(built.code))
	if not built.ok:
		return
	s.advance_simulation(plan.duration_game_minutes * 1.5 + 0.1)
	var repair: StringName = s.buildings.facilities.keys().back()
	assert_true(s.inspect_target(repair).ok)
	assert_true(s.start_crafting(&"r_repair_cloth", &"", cloak).ok)
	s.advance_simulation(9.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	s.advance_simulation(10.0)
	assert_eq(s.supplies.inventory.get_item(&"pack", cloak).durability, 50.0)
	assert_true(s.supplies.equipment.is_equipped(cloak))
	assert_eq(s.current_environment().clothing, &"poncho")
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"hide", 0), 0)
	await get_tree().process_frame


func test_reopening_repair_keeps_chosen_clothing_after_inventory_reorders() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	s.expedition.read_note(&"bp_repair")
	var plan: BuildingDefinition = s.definitions.get_definition(&"b_repair_bench")
	for item: StringName in plan.materials:
		_stock(s, item, plan.materials[item])
	var cell := Vector2i(242, 413)
	var area := PlacementRules.footprint(plan, cell, 0)
	s.player.position = s.grid.cell_to_world(PlacementRules.entrance(area, 0, plan))
	assert_true(s.start_building(&"b_repair_bench", cell, 0).ok)
	s.advance_simulation(plan.duration_game_minutes * 1.5 + 0.1)
	var bench: StringName = s.buildings.facilities.keys()[0]
	_stock(s, &"hide_vest", 1, 60.0)
	var cloak := _stock(s, &"rain_cloak", 1, 20.0)
	_stock(s, &"cloth", 4)
	_stock(s, &"hide", 2)
	assert_true(s.inspect_target(bench).ok)
	var recipes: ItemList = s._craft_panel.get_node("%Recipes")
	for n: int in recipes.item_count:
		if recipes.get_item_metadata(n) == &"r_repair_cloth":
			recipes.select(n)
			recipes.item_selected.emit(n)
	var targets: OptionButton = s._craft_panel.get_node("%Targets")
	for n: int in targets.item_count:
		if targets.get_item_metadata(n) == cloak:
			targets.select(n)
			targets.item_selected.emit(n)
	s._craft_panel.get_node("%Make").pressed.emit()
	assert_not_null(s.supplies.active)
	s.advance_simulation(18.1)
	assert_true(s.inspect_target(bench).ok)
	assert_eq(targets.get_item_metadata(targets.selected), cloak, "连续修理不得悄悄切到另一件衣甲")
	assert_string_contains(s._craft_panel.get_node("%Output").text, "70 → 100")
	await get_tree().process_frame
