extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const LEGACY_WORLD := preload("res://tests/fixtures/legacy_world.gd")


func _stock(s: GameSession, id: StringName, quantity: int) -> void:
	var stack := ItemStack.new()
	stack.instance_id = StringName("production_" + String(id))
	stack.definition_id = id
	stack.quantity = quantity
	assert_true(s.supplies.inventory.add(&"pack", stack).ok)


func test_v9_world_gets_backup_diagram_without_refilling_existing_resources() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.player.position = s.world_state.entities.get_entity(&"forest_grass_01").position
	assert_true(s.inspect_target(&"forest_grass_01").ok)
	var data := SessionRestorer.capture(s)
	data.world.entities = data.world.entities.filter(
		func(e: Dictionary) -> bool:
			return (
				e.id != "water_treatment_rack"
				and not String(e.id).begins_with("ridge_ore_")
				and not String(e.id).begins_with("quarry_ore_")
				and not String(e.id).begins_with("drift_")
				and e.kind != "fish_anchor"
				and e.id not in ["charcoal_toolboard", "east_dock_box"]
			)
	)
	LEGACY_WORLD.remove_medical_caches(data)
	LEGACY_WORLD.remove_post_v19_world_content(data)
	var inventory_before: Dictionary = data.supplies.inventory.duplicate(true)
	var expected_ids := LEGACY_WORLD.expected_entity_ids(data, s.island_layout)
	assert_true(SessionRestorer.restore(s, data, 9).ok)
	for old: Dictionary in inventory_before.inventories:
		assert_eq(
			s.supplies.inventory.get_inventory(StringName(old.container_id)).to_snapshot(),
			old,
			old.container_id
		)
	assert_eq(s.supplies.inventory.to_snapshot().reservations, inventory_before.reservations)
	assert_true(s.world_state.entities.get_entity(&"forest_grass_01").depleted)
	assert_eq(s.world_state.grass_since_seed, 1)
	var site := s.world_state.entities.get_entity(&"water_treatment_rack")
	assert_not_null(site)
	if site == null:
		return
	s.player.position = site.position
	assert_true(s.inspect_target(site.instance_id).ok)
	assert_true(s.expedition.has_plan(&"bp_distiller"))
	s._journal.dismiss()
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	assert_eq(LEGACY_WORLD.entity_ids(SessionRestorer.capture(s)), expected_ids)
	assert_true(s.expedition.has_plan(&"bp_distiller"))
	assert_eq(s.expedition.read_notes.count(&"bp_distiller"), 1)
	await get_tree().process_frame


func test_kiln_and_distiller_are_buildable_and_plan_is_required() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var kiln := s.definitions.get_definition(&"b_kiln") as BuildingDefinition
	var distiller := s.definitions.get_definition(&"b_distiller") as BuildingDefinition
	assert_not_null(kiln, "需要可建造的炭窑")
	assert_not_null(distiller, "需要可建造的蒸馏器")
	if kiln == null or distiller == null:
		return
	assert_eq(distiller.required_plan, &"bp_distiller")
	s.player.position = s.grid.cell_to_world(Vector2i(250, 414))
	assert_eq(s.start_building(&"b_distiller", Vector2i(250, 413), 0).code, &"missing_blueprint")
	await get_tree().process_frame


func test_charcoal_to_clean_water_continues_alongside_personal_actions_after_reload() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	for id: StringName in [
		&"coast_wood_01", &"coast_stone_01", &"coast_clay_01", &"coast_fiber_01"
	]:
		s.player.position = s.world_state.entities.get_entity(id).position
		assert_true(s.inspect_target(id).ok)
	_stock(s, &"stone", 14)
	_stock(s, &"scrap", 10)
	_stock(s, &"copper_wire", 2)
	s.player.position = s.world_state.entities.get_entity(&"archive_z04_b").position
	assert_true(s.inspect_target(&"archive_z04_b").ok)
	s._journal.dismiss()
	assert_true(s.expedition.has_plan(&"bp_distiller"))
	s.player.position = s.grid.cell_to_world(Vector2i(250, 414))
	assert_true(s.start_building(&"b_kiln", Vector2i(250, 412), 0).ok)
	s.advance_simulation(45.1)
	var kiln_id: StringName = s.buildings.facilities.keys()[0]
	var kiln := s.buildings.facilities[kiln_id].kiln
	assert_not_null(kiln)
	if kiln == null:
		return
	s.player.position = s.grid.cell_to_world(Vector2i(247, 414))
	assert_true(s.start_building(&"b_distiller", Vector2i(247, 413), 0).ok)
	s.advance_simulation(45.1)
	assert_eq(s.buildings.facilities.size(), 2)
	if s.buildings.facilities.size() != 2:
		return
	var distiller_id: StringName = s.buildings.facilities.keys()[1]
	assert_true(kiln.deposit(&"coast_wood_01", 8).ok)
	assert_true(kiln.start(&"r_charcoal").ok)
	assert_eq(s.supplies.inventory.get_inventory(kiln.output_id).stacks.size(), 0)
	s.open_crafting()
	assert_true(s.start_crafting(&"r_rope").ok)
	s.advance_simulation(1.5)
	assert_almost_eq(s.supplies.locks.remaining(kiln.action_id), 119.0, 0.00001)
	assert_true(app.save_game("quick").ok)
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, String(loaded.code))
	if not loaded.ok:
		return
	s = app.active_session
	kiln = s.buildings.facilities[kiln_id].kiln
	assert_not_null(s.supplies.active, "个人制作和设施作业各自恢复")
	s.player.position += Vector2(80, 0)
	s.advance_simulation(1.5)
	assert_null(s.supplies.active, "走开只取消个人动作")
	assert_ne(kiln.action_id, &"")
	s.advance_simulation(176.9)
	assert_eq(s.supplies.inventory.get_inventory(kiln.output_id).stacks.size(), 0)
	s.advance_simulation(0.1)
	var output := s.supplies.inventory.get_inventory(kiln.output_id).stacks
	assert_eq(output.size(), 1)
	if output.is_empty():
		return
	assert_eq(output[0].quantity, 4)
	assert_eq(output[0].definition_id, &"charcoal")
	assert_true(kiln.collect(output[0].instance_id, 4).ok)
	assert_eq(s.supplies.inventory.get_inventory(kiln.input_id).stacks[0].quantity, 2)
	var distiller := s.buildings.facilities[distiller_id].distiller
	assert_true(s.supplies.liquids.empty(&"start_canteen", true).ok)
	for i: int in 4:
		assert_true(s.supplies.liquids.fill(&"start_canteen", &"sea_water", 1.0).ok)
		assert_true(distiller.pour(&"start_canteen", 1.0, s.supplies.locks).ok)
	assert_true(distiller.add_fuel(4, s.supplies.inventory, s.supplies.locks).ok)
	assert_true(distiller.start().ok)
	s.player.position = s.world_state.entities.get_entity(distiller_id).position
	assert_true(s.inspect_target(distiller_id).ok)
	s.advance_simulation(300)
	assert_eq(distiller.remaining, 10.0, "设备面板暂停生产")
	s._camp.dismiss()
	s.advance_simulation(7.5)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	distiller = s.buildings.facilities[distiller_id].distiller
	assert_almost_eq(distiller.remaining, 5.0, 0.00001)
	s.advance_simulation(22.5)
	assert_eq(distiller.output_l, 2.0)
	assert_eq(distiller.input_l, 0.0)
	assert_eq(distiller.fuel, 2)
	assert_true(distiller.running)
	assert_true(distiller.draw(&"start_canteen", 1.0, s.supplies.inventory, s.supplies.liquids).ok)
	s.open_inventory()
	s.survival_state.hydration = 40
	assert_true(s.use_item(&"start_canteen").ok)
	s.advance_simulation(1.6)
	assert_gt(s.survival_state.hydration, 64.8)
	var before := SessionRestorer.capture(s)
	var broken := before.duplicate(true)
	broken.facilities[1].distiller.output_l = 5.0
	assert_true(app.saves.write_slot(1, "manual_2", broken).ok)
	assert_false(app.load_game("manual_2").ok)
	assert_same(app.active_session, s)
	assert_eq(SessionRestorer.capture(s), before)
	await get_tree().process_frame
