extends "res://addons/gut/test.gd"


func _start() -> Node:
	var app: Node = autofree(preload("res://tests/fixtures/isolated_app.gd").instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _stock(s: GameSession, item: StringName, amount: int) -> void:
	var definition: ItemDefinition = s.definitions.get_definition(item)
	while amount > 0:
		var stack := ItemStack.new()
		stack.instance_id = s.supplies.inventory._new_instance_id()
		stack.definition_id = item
		stack.quantity = mini(amount, definition.stack_limit)
		amount -= stack.quantity
		assert_true(s.supplies.inventory.add(&"pack", stack).ok)


func _build_hut(s: GameSession, facing := 0) -> StringName:
	s.expedition.read_note(&"bp_hut")
	for pair: Array in [[&"wood", 40], [&"stone", 12], [&"rope", 6], [&"cloth", 4]]:
		_stock(s, pair[0], pair[1])
	var definition: BuildingDefinition = s.definitions.get_definition(&"b_hut")
	var origin := Vector2i(240, 380)
	var area := PlacementRules.footprint(definition, origin, facing)
	s.player.position = s.grid.cell_to_world(PlacementRules.entrance(area, facing, definition))
	var result := s.start_building(&"b_hut", origin, facing)
	assert_true(result.ok, String(result.code))
	if not result.ok:
		return &""
	s.advance_simulation(90.1)
	return s.buildings.facilities.keys().back()


func _chest(s: GameSession, hut: BuildingState) -> StringName:
	var definition: BuildingDefinition = s.definitions.get_definition(&"b_hut")
	var cell := (
		hut.origin + PlacementRules.rotate_cell(Vector2i(1, 3), definition.footprint, hut.facing)
	)
	s.player.position = s.grid.cell_to_world(
		hut.origin + PlacementRules.rotate_cell(Vector2i(3, 3), definition.footprint, hut.facing)
	)
	_stock(s, &"wood", 6)
	_stock(s, &"rope", 1)
	var result := s.start_building(&"b_chest", cell, hut.facing)
	assert_true(result.ok, String(result.code))
	if not result.ok:
		return &""
	s.advance_simulation(15.1)
	return s.buildings.facilities.keys().back()


func test_four_facings_walkable_floor_furniture_and_outdoor_rejection() -> void:
	for facing: int in 4:
		var app := _start()
		var s: GameSession = app.active_session
		var id := _build_hut(s, facing)
		if id == &"":
			return
		var hut: BuildingState = s.buildings.facilities[id]
		var definition: BuildingDefinition = s.definitions.get_definition(&"b_hut")
		var floor_area := PlacementRules.floor_cells(definition, hut.origin, facing)
		for cell: Vector2i in floor_area:
			assert_true(s.grid.is_walkable(cell))
		for cell: Vector2i in PlacementRules.solid_cells(definition, hut.origin, facing):
			assert_false(s.grid.is_walkable(cell))
		var door := s.grid.world_to_cell(s.world_state.entities.get_entity(id).position)
		assert_false(s.buildings.rules.navigation.get_path(door, floor_area[0]).is_empty())
		var chest := _chest(s, hut)
		if chest == &"":
			return
		assert_false(s.grid.is_walkable(s.buildings.facilities[chest].origin))
		assert_false(
			(
				s
				. buildings
				. rules
				. navigation
				. get_path(
					door, s.grid.world_to_cell(s.world_state.entities.get_entity(chest).position)
				)
				. is_empty()
			)
		)
		var cell := (
			hut.origin + PlacementRules.rotate_cell(Vector2i(3, 2), definition.footprint, facing)
		)
		assert_eq(
			s.buildings.evaluate(&"b_firepit", cell, 0, s.player.position).code,
			&"indoor_only_furniture"
		)
		assert_true(app.save_game("quick").ok)
		assert_true(app.load_game("quick").ok)
		assert_eq(app.active_session.buildings.facilities.size(), 2)
		await get_tree().process_frame


func test_water_transfer_ui_and_ruined_hut_preserve_furniture_and_recover_water() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build_hut(s)
	if id == &"":
		return
	var hut: BuildingState = s.buildings.facilities[id]
	assert_true(s.inspect_target(id).ok)
	var panel: Control = s._camp.get_node("%Stock").get_parent().get_node("HutPanel")
	assert_true(panel.visible)
	panel.get_node("Store/Quarter").pressed.emit()
	assert_eq(hut.hut_water_l, 0.25)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"start_canteen").liquid_volume_l, 0.25)
	panel.get_node("Draw/Quarter").pressed.emit()
	assert_eq(hut.hut_water_l, 0.0)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"start_canteen").liquid_volume_l, 0.5)
	panel.get_node("Store/Quarter").pressed.emit()
	s._camp.dismiss()
	var chest := _chest(s, hut)
	if chest == &"":
		return
	var occupied: Vector2i = s.buildings.facilities[chest].origin
	assert_true(s.buildings.damage(id, 600).ok)
	assert_false(s.grid.is_walkable(occupied), "失去屋顶不能删除家具占位")
	assert_eq(s.buildings.shelter_at(s.player.position), &"")
	assert_eq(hut.hut_water_l, 0.25)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok, "损毁木屋和存活家具必须恢复")
	s = app.active_session
	s.set_process(false)
	hut = s.buildings.facilities[id]
	assert_true(s.buildings.contents.draw(hut, &"hut", &"start_canteen", 0.25).ok)
	assert_eq(hut.hut_water_l, 0.0)
	s.player.position = s.world_state.entities.get_entity(id).position
	assert_true(s.supplies.start_dismantle(id, s.player.position).ok)
	s.advance_simulation(15.1)
	assert_false(s.buildings.facilities.has(id))
	assert_false(s.grid.is_walkable(occupied))
	assert_eq(s.buildings.facilities[chest].health, 150.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	await get_tree().process_frame


func test_hut_blocks_storm_and_preserves_sleep_across_disk_restore() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build_hut(s)
	if id == &"":
		return
	s.weather._plans = [["clear", "storm", "storm", "clear", "rain", "clear"]]
	s.survival_state.satiety = 100
	s.survival_state.hydration = 100
	assert_eq(s.current_environment().shelter, &"hut")
	assert_true(s.inspect_target(id).ok)
	s._camp.get_node("%Stock").get_parent().get_node("HutPanel/Sleep").pressed.emit()
	assert_not_null(s.sleep_controller.action)
	var action: StringName = s.sleep_controller.action.action_id
	s.advance_simulation(30.0)
	assert_not_null(s.sleep_controller.action, "木屋暴雨中不惊醒")
	assert_eq(s.survival_state.wetness, 0.0)
	assert_true(app.save_game("quick").ok)
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, String(loaded.code))
	assert_eq(app.active_session.sleep_controller.action.action_id, action)
	s = app.active_session
	s.set_process(false)
	var bed := s.buildings.bed_position(id)
	assert_eq(s.player.position, bed)
	s.sleep_controller.wake()
	s._apply_pause()
	assert_eq(s.interaction.nearest_target(bed).instance_id, id)
	assert_true(s.inspect_target(id).ok, "醒后在室内床边仍可E打开同一木屋")
	s._camp.dismiss()
	assert_eq(
		s.buildings.evaluate(&"b_chest", s.grid.world_to_cell(bed), 0, bed + Vector2(16, 16)).code,
		&"bed_space"
	)
	await get_tree().process_frame


func test_hut_has_walkable_floor_and_only_indoor_furniture_overlaps() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var definition: BuildingDefinition = s.definitions.get_definition(&"b_hut")
	assert_not_null(definition, "风雨木屋必须是真实目录设施")
	if definition == null:
		return
	assert_eq(definition.footprint, Vector2i(6, 6))
	var geometry: Variant = load("res://src/building/placement_rules.gd")
	assert_eq(geometry.floor_cells(definition, Vector2i.ZERO, 0).size(), 16)
	assert_eq(geometry.solid_cells(definition, Vector2i.ZERO, 0).size(), 18)
	await get_tree().process_frame


func test_hut_water_rejects_raw_water_overflow_and_bad_snapshot_without_losing_current_session(
) -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build_hut(s)
	if id == &"":
		return
	var hut: BuildingState = s.buildings.facilities[id]
	var vessel := s.supplies.inventory.get_item(&"pack", &"start_canteen")
	assert_true(s.supplies.liquids.empty(vessel.instance_id, true).ok)
	assert_true(s.supplies.liquids.fill(vessel.instance_id, &"raw_water", 0.5).ok)
	assert_false(s.buildings.contents.store_hut_water(hut, vessel.instance_id, 0.25).ok)
	assert_eq(vessel.liquid_volume_l, 0.5)
	assert_eq(hut.hut_water_l, 0.0)
	assert_true(s.supplies.liquids.empty(vessel.instance_id, true).ok)
	assert_true(s.supplies.liquids.fill(vessel.instance_id, &"clean_water", 0.5).ok)
	hut.hut_water_l = 20.0
	assert_eq(
		s.buildings.contents.store_hut_water(hut, vessel.instance_id, 0.25).code, &"no_capacity"
	)
	assert_eq(vessel.liquid_volume_l, 0.5)
	var snapshot := SessionRestorer.capture(s)
	for amount: Variant in [-1, 20.25, 0.1, "water"]:
		var changed := snapshot.duplicate(true)
		changed.facilities[0].hut_water = amount
		assert_true(app.saves.write_slot(1, "quick", changed).ok)
		assert_false(app.load_game("quick").ok)
		assert_same(app.active_session, s)
		assert_eq(hut.hut_water_l, 20.0)
	await get_tree().process_frame


func test_old_v19_lean_to_sleep_keeps_identity_position_and_new_blueprint_sources() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	_stock(s, &"wood", 8)
	_stock(s, &"fiber", 6)
	s.player.position = s.grid.cell_to_world(Vector2i(248, 415))
	assert_true(s.start_building(&"b_lean_to", Vector2i(248, 413), 0).ok)
	s.advance_simulation(22.6)
	var id: StringName = s.buildings.facilities.keys()[0]
	assert_true(s.start_sleep(id).ok)
	s.advance_simulation(2.0)
	var action: StringName = s.sleep_controller.action.action_id
	var before_position := s.player.position
	var snapshot := SessionRestorer.capture(s)
	snapshot.world.entities = snapshot.world.entities.filter(
		func(row: Dictionary) -> bool:
			return row.id not in ["line_camp_ledger", "maintenance_quarters_cabinet"]
	)
	preload("res://tests/fixtures/legacy_world.gd").remove_post_v19_world_content(snapshot)
	assert_true(app.saves.write_slot(1, "quick", snapshot).ok)
	var encoded: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string(app.saves.slot_path(1, "quick"))
	)
	var header: Dictionary = JSON.parse_string(encoded.body)
	header.content_version = 19
	var body := JSON.stringify(header)
	var file := FileAccess.open(app.saves.slot_path(1, "quick"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"body": body, "sha256": body.sha256_text()}))
	file.close()
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	assert_eq(s.player.position, before_position)
	assert_eq(s.sleep_controller.action.action_id, action)
	assert_eq(s.buildings.bed_entrances[Vector2i(248, 415)], id)
	assert_not_null(s.world_state.entities.get_entity(&"line_camp_ledger"))
	assert_not_null(s.world_state.entities.get_entity(&"maintenance_quarters_cabinet"))
	s.sleep_controller.wake()
	s.player.position = s.world_state.entities.get_entity(&"maintenance_quarters_cabinet").position
	assert_true(s.inspect_target(&"maintenance_quarters_cabinet").ok)
	assert_true(s.expedition.has_plan(&"bp_hut"))
	await get_tree().process_frame


func test_dismantle_hut_returns_thirty_timber_in_legal_stacks_and_tree_waits_for_floor_removal(
) -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build_hut(s)
	if id == &"":
		return
	var hut: BuildingState = s.buildings.facilities[id]
	var definition: BuildingDefinition = s.definitions.get_definition(&"b_hut")
	var tree := s.world_state.entities.get_entity(&"palm_tree_01")
	tree.position = s.grid.cell_to_world(hut.origin + Vector2i(2, 2))
	s.world_state.mark_harvested(tree, 0, 10)
	s.world_state.regrow_due(11, s.grid)
	assert_true(tree.depleted, "可走地板仍抑制树桩穿屋再生")
	var refund := s.buildings.refund_for(id)
	var wood := 0
	for stack: ItemStack in refund:
		assert_lte(
			stack.quantity,
			(s.definitions.get_definition(stack.definition_id) as ItemDefinition).stack_limit
		)
		if stack.definition_id == &"wood":
			wood += stack.quantity
	assert_eq(wood, 30)
	assert_true(s.supplies.start_dismantle(id, s.player.position).ok)
	s.advance_simulation(15.1)
	assert_false(s.buildings.facilities.has(id))
	s.world_state.regrow_due(s.world_clock.game_minutes + 1.0, s.grid)
	assert_false(tree.depleted)
	await get_tree().process_frame


func test_shelter_can_cover_existing_chest_and_removal_does_not_release_chest_occupancy() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	s.player.position = s.grid.cell_to_world(Vector2i(248, 415))
	_stock(s, &"wood", 6)
	_stock(s, &"rope", 1)
	assert_true(s.start_building(&"b_chest", Vector2i(248, 413), 0).ok)
	s.advance_simulation(15.1)
	var chest: StringName = s.buildings.facilities.keys()[0]
	_stock(s, &"wood", 8)
	_stock(s, &"fiber", 6)
	assert_true(s.start_building(&"b_lean_to", Vector2i(248, 413), 0).ok)
	s.advance_simulation(22.6)
	var shelter: StringName = s.buildings.facilities.keys().back()
	assert_eq(s.buildings.facilities[shelter].definition_id, &"b_lean_to")
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	assert_true(s.supplies.start_dismantle(shelter, s.player.position).ok)
	s.advance_simulation(15.1)
	assert_true(s.buildings.facilities.has(chest))
	assert_false(s.grid.is_walkable(Vector2i(248, 413)))
	assert_false(s.grid.floor_owners.has(Vector2i(248, 413)))
	await get_tree().process_frame


func test_saved_furniture_cannot_fill_a_hut_doorway() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build_hut(s)
	if id == &"":
		return
	var chest := _chest(s, s.buildings.facilities[id])
	if chest == &"":
		return
	var snapshot := SessionRestorer.capture(s)
	for row: Dictionary in snapshot.facilities:
		if row.id == String(chest):
			row.cell = [242, 385]
	for row: Dictionary in snapshot.world.entities:
		if row.id == String(chest):
			row.position = SnapshotCodec.encode_position(s.grid.cell_to_world(Vector2i(242, 386)))
	assert_true(app.saves.write_slot(1, "quick", snapshot).ok)
	assert_false(app.load_game("quick").ok)
	assert_same(app.active_session, s)
	await get_tree().process_frame


func test_hut_blueprint_locked_menu_explains_both_sources_and_either_unlocks_building() -> void:
	for source: StringName in [&"line_camp_ledger", &"maintenance_quarters_cabinet"]:
		var app := _start()
		var s: GameSession = app.active_session
		s._camp.open(s.supplies.crafting.ingredient_counts(&""))
		var index := CampControls.PLANS.find(&"b_hut")
		s._camp.get_node("%BuildingChoice").select(index)
		s._camp.get_node("%BuildingChoice").item_selected.emit(index)
		assert_true(s._camp.get_node("%ChooseFire").disabled)
		assert_true(s._camp.get_node("%Requirement").text.contains("巡线营"))
		assert_true(s._camp.get_node("%Requirement").text.contains("维修宿舍"))
		assert_true(s._camp.get_node("%Stock").text.contains("木料"))
		s._camp.dismiss()
		s.player.position = s.world_state.entities.get_entity(source).position
		assert_true(s.inspect_target(source).ok)
		assert_true(s.expedition.has_plan(&"bp_hut"))
		s._journal.dismiss()
		s._camp.open(s.supplies.crafting.ingredient_counts(&""))
		s._camp.get_node("%BuildingChoice").select(index)
		s._camp.get_node("%BuildingChoice").item_selected.emit(index)
		assert_false(s._camp.get_node("%ChooseFire").disabled)
		await get_tree().process_frame


func test_resource_boundary_rejects_invalid_floor_and_door_geometry() -> void:
	var catalog: ContentCatalog = load("res://data/catalog.tres").duplicate(true)
	var hut: BuildingDefinition
	for index: int in catalog.definitions.size():
		if catalog.definitions[index].definition_id == &"b_hut":
			hut = catalog.definitions[index].duplicate(true)
			catalog.definitions[index] = hut
	for floor_area: Rect2i in [Rect2i(0, 0, -1, 2), Rect2i(4, 4, 4, 4)]:
		hut.walkable_floor = floor_area
		assert_eq(DefinitionRegistry.new().load_catalog(catalog).code, &"invalid_floor")
	hut.walkable_floor = Rect2i(1, 1, 4, 4)
	for doors: Array in [[Vector2i(1, 1)], [Vector2i(6, 5)], [Vector2i(2, 5), Vector2i(2, 5)]]:
		hut.doorway.assign(doors)
		assert_eq(DefinitionRegistry.new().load_catalog(catalog).code, &"invalid_doorway")
	assert_eq(
		(load("res://data/buildings/hut.tres") as BuildingDefinition).walkable_floor,
		Rect2i(1, 1, 4, 4)
	)


func test_doorway_stump_cannot_regrow_through_roof() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build_hut(s)
	if id == &"":
		return
	var hut: BuildingState = s.buildings.facilities[id]
	var tree := s.world_state.entities.get_entity(&"palm_tree_01")
	var doorway := hut.origin + Vector2i(2, 5)
	tree.position = s.grid.cell_to_world(doorway)
	s.world_state.mark_harvested(tree, 0, 10)
	s.world_state.regrow_due(11, s.grid)
	assert_true(tree.depleted, "门洞也是木屋占地，不应长出树干")
	await get_tree().process_frame


func test_restore_rejects_workbench_straddling_shelter_floor() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	_stock(s, &"wood", 8)
	_stock(s, &"fiber", 6)
	s.player.position = s.grid.cell_to_world(Vector2i(248, 415))
	assert_true(s.start_building(&"b_lean_to", Vector2i(248, 413), 0).ok)
	s.advance_simulation(22.6)
	s.player.position = s.grid.cell_to_world(Vector2i(250, 415))
	assert_eq(
		s.buildings.evaluate(&"b_workbench", Vector2i(249, 413), 0, s.player.position).code,
		&"outside_floor"
	)
	_stock(s, &"wood", 10)
	_stock(s, &"stone", 4)
	_stock(s, &"rope", 2)
	s.player.position = s.grid.cell_to_world(Vector2i(252, 416))
	var built := s.start_building(&"b_workbench", Vector2i(252, 414), 0)
	assert_true(built.ok, String(built.code))
	if not built.ok:
		return
	s.advance_simulation(30.1)
	var bench: StringName = s.buildings.facilities.keys().back()
	var snapshot := SessionRestorer.capture(s)
	for row: Dictionary in snapshot.facilities:
		if row.id == String(bench):
			row.cell = [249, 413]
	for row: Dictionary in snapshot.world.entities:
		if row.id == String(bench):
			row.position = SnapshotCodec.encode_position(s.grid.cell_to_world(Vector2i(249, 414)))
	assert_true(app.saves.write_slot(1, "quick", snapshot).ok)
	var restored: OperationResult = app.load_game("quick")
	assert_false(restored.ok, "恢复必须遵守完整落在同一屋内地板的实际放置约束")
	await get_tree().process_frame
