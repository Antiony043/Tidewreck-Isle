extends "res://addons/gut/test.gd"

const LEGACY_WORLD := preload("res://tests/fixtures/legacy_world.gd")

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _stock(s: GameSession, item: StringName, amount: int) -> StringName:
	var stack := ItemStack.new()
	stack.instance_id = s.supplies.inventory._new_instance_id()
	stack.definition_id = item
	stack.quantity = amount
	var definition: ItemDefinition = s.definitions.get_definition(item)
	if definition.shelf_life_game_minutes > 0:
		stack.freshness_remaining_game_minutes = definition.shelf_life_game_minutes
	assert_true(s.supplies.inventory.add(&"pack", stack).ok)
	return stack.instance_id


func _build(s: GameSession, kind: StringName) -> StringName:
	var definition: BuildingDefinition = s.definitions.get_definition(kind)
	for item: StringName in definition.materials:
		_stock(s, item, definition.materials[item])
	if definition.required_plan != &"":
		s.expedition.read_note(definition.required_plan)
	s.player.position = s.grid.cell_to_world(
		PlacementRules.entrance(PlacementRules.footprint(definition, Vector2i(250, 413), 0), 0)
	)
	assert_true(s.start_building(kind, Vector2i(250, 413), 0).ok)
	s.advance_simulation(definition.duration_game_minutes * 1.5 + 0.1)
	return s.buildings.facilities.keys().back()


func _open(s: GameSession, id: StringName) -> Control:
	assert_true(s.inspect_target(id).ok)
	if not s._maintenance.visible:
		s._maintenance.shortcut.pressed.emit()
	assert_true(s._maintenance.visible)
	return s._maintenance


func _available(panel: Control) -> bool:
	assert_not_null(panel.get_node_or_null("Center/Paper/Rows/Dismantle"), "需要正式拆除确认入口")
	return panel.get_node_or_null("Center/Paper/Rows/Dismantle") != null


func test_clear_chest_confirm_dismantle_resume_and_restore_freed_navigation() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build(s, &"b_chest")
	var stone := _stock(s, &"stone", 3)
	assert_true(s.supplies.inventory.transfer(&"pack", id, stone, 3).ok)
	var panel := _open(s, id)
	if not _available(panel):
		return
	var remove: Button = panel.get_node("Center/Paper/Rows/Dismantle")
	assert_true(remove.disabled)
	panel.get_node("Center/Paper/Rows/Recover").pressed.emit()
	panel.get_node("Center/Paper/Rows/Recovery/Take/All").pressed.emit()
	assert_eq(s.supplies.inventory.get_item(&"pack", stone).quantity, 3)
	panel.get_node("Center/Paper/Rows/Back").pressed.emit()
	assert_false(remove.disabled)
	remove.pressed.emit()
	assert_null(s.supplies.active, "拆除必须先确认")
	remove.pressed.emit()
	assert_not_null(s.supplies.active)
	assert_eq(s.supplies.active.action_type, &"dismantle")
	var action_id := s.supplies.active.action_id
	s.advance_simulation(6.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	assert_eq(s.supplies.active.action_id, action_id)
	assert_false(s.grid.is_walkable(Vector2i(250, 413)))
	s.advance_simulation(9.1)
	assert_false(s.buildings.facilities.has(id))
	assert_null(s.world_state.entities.get_entity(id))
	assert_null(s.supplies.inventory.get_inventory(id))
	assert_true(s.grid.is_walkable(Vector2i(250, 413)))
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"wood", 0), 4)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"rope", 0), 0)
	assert_eq(s.supplies.inventory.get_item(&"pack", stone).quantity, 3)
	await get_tree().process_frame
	assert_null(s._island.get_node("Objects").get_node_or_null(String(id)))
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	assert_true(app.active_session.grid.is_walkable(Vector2i(250, 413)))
	assert_false(app.active_session.buildings.facilities.has(id))
	await get_tree().process_frame


func test_destroyed_smoker_keeps_reserved_food_and_can_be_looted_then_cleared() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build(s, &"b_smoker")
	if not s.buildings.has_method("damage"):
		fail_test("缺少设施损毁入口")
		return
	var facility := s.buildings.facilities[id]
	for row: Array in [[&"raw_fish", 2], [&"salt", 1], [&"wood", 2]]:
		assert_true(facility.smoker.deposit(_stock(s, row[0], row[1]), row[1]).ok)
	assert_true(facility.smoker.enqueue(&"r_smoke_fish").ok)
	s.advance_simulation(3.0)
	assert_true(s.buildings.call("damage", id, 180.0).ok)
	assert_eq(facility.health, 0.0)
	assert_true(facility.smoker.queue.is_empty())
	assert_true(s.grid.is_walkable(Vector2i(250, 413)))
	assert_true(s.grid.get("ruins").has(Vector2i(250, 413)))
	assert_eq(
		s.buildings.evaluate(&"b_chest", Vector2i(250, 413), 0, s.player.position).code,
		&"uncleared_ruins"
	)
	await get_tree().process_frame
	assert_eq(s._island.get_node("Objects/" + String(id)).collision_layer, 0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	var panel := _open(s, id)
	if not _available(panel):
		return
	assert_true(s._maintenance.visible, "残骸直接进入回收维护入口")
	panel.get_node("Center/Paper/Rows/Recover").pressed.emit()
	for i: int in 3:
		panel.get_node("Center/Paper/Rows/Recovery/Take/All").pressed.emit()
	panel.get_node("Center/Paper/Rows/Back").pressed.emit()
	panel.get_node("Center/Paper/Rows/Dismantle").pressed.emit()
	panel.get_node("Center/Paper/Rows/Dismantle").pressed.emit()
	s.advance_simulation(15.1)
	assert_false(s.buildings.facilities.has(id))
	assert_false(s.grid.get("ruins").has(Vector2i(250, 413)))
	var amounts := s.supplies.crafting.ingredient_counts(&"")
	assert_eq(amounts.get(&"wood", 0), 2, "残骸只取回未消耗原料，不退建材")
	assert_eq(amounts.get(&"raw_fish", 0), 2)
	assert_eq(amounts.get(&"salt", 0), 1)
	assert_eq(amounts.get(&"smoked_fish", 0), 0)
	assert_true(s.buildings.evaluate(&"b_chest", Vector2i(250, 413), 0, s.player.position).ok)
	await get_tree().process_frame


func test_fire_wreck_retains_whole_fuel_and_discards_only_confirmed_embers() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build(s, &"b_firepit")
	if not s.buildings.has_method("damage"):
		fail_test("缺少设施损毁入口")
		return
	_stock(s, &"wood", 2)
	_stock(s, &"match", 1)
	assert_true(s.inspect_target(id).ok)
	assert_true(s.tend_campfire(id).ok)
	assert_true(s.inspect_target(id).ok)
	assert_true(s.tend_campfire(id).ok)
	s.advance_simulation(67.5)
	var facility := s.buildings.facilities[id]
	assert_almost_eq(facility.fuel_minutes, 75.0, 0.001)
	assert_true(s.buildings.call("damage", id, 180.0).ok)
	assert_false(facility.lit)
	assert_almost_eq(facility.fuel_minutes, 75.0, 0.001)
	var panel := _open(s, id)
	if not _available(panel):
		return
	panel.get_node("Center/Paper/Rows/Recover").pressed.emit()
	panel.get_node("Center/Paper/Rows/Recovery/Take/All").pressed.emit()
	assert_almost_eq(facility.fuel_minutes, 15.0, 0.001)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"wood", 0), 1)
	panel.get_node("Center/Paper/Rows/Recovery/Discard").pressed.emit()
	assert_gt(facility.fuel_minutes, 0.0)
	panel.get_node("Center/Paper/Rows/Recovery/Discard").pressed.emit()
	assert_eq(facility.fuel_minutes, 0.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	assert_eq(app.active_session.buildings.facilities[id].fuel_minutes, 0.0)
	assert_eq(app.active_session.supplies.crafting.ingredient_counts(&"").get(&"wood", 0), 1)
	await get_tree().process_frame


func test_new_contents_in_a_pending_dismantle_save_cancel_without_losing_the_chest() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build(s, &"b_chest")
	var stone := _stock(s, &"stone", 2)
	assert_true(s.supplies.start_dismantle(id, s.player.position).ok)
	s.advance_simulation(3.0)
	assert_true(s.supplies.inventory.transfer(&"pack", id, stone, 2).ok)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	s.advance_simulation(0.1)
	assert_null(s.supplies.active)
	assert_true(s.buildings.facilities.has(id))
	assert_eq(s.supplies.inventory.get_item(id, stone).quantity, 2)
	assert_false(s.grid.is_walkable(Vector2i(250, 413)))
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"wood", 0), 0)
	await get_tree().process_frame


func test_destroyed_workbench_cancels_personal_craft_and_keeps_all_reserved_materials() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build(s, &"b_workbench")
	var recipe: RecipeDefinition = s.definitions.get_definition(&"r_pickaxe")
	for material: StringName in recipe.materials:
		_stock(s, material, recipe.materials[material])
	assert_true(s.inspect_target(id).ok)
	assert_true(s.start_crafting(&"r_pickaxe").ok)
	s.advance_simulation(3.0)
	assert_true(s.buildings.damage(id, 220.0).ok)
	assert_null(s.supplies.active)
	var counts := s.supplies.crafting.ingredient_counts(&"")
	for material: StringName in recipe.materials:
		assert_eq(counts.get(material, 0), recipe.materials[material])
	assert_eq(counts.get(&"pickaxe", 0), 0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	assert_eq(app.active_session.buildings.facilities[id].health, 0.0)
	await get_tree().process_frame


func test_bad_dismantle_actions_are_rejected_but_old_ruined_production_is_stopped() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build(s, &"b_chest")
	assert_true(s.supplies.start_dismantle(id, s.player.position).ok)
	var before := SessionRestorer.capture(s)
	for defect: String in ["target", "duration", "clock", "parameter"]:
		var bad := before.duplicate(true)
		for action: Dictionary in bad.supplies.actions:
			if action.action_id != bad.active:
				continue
			match defect:
				"target":
					action.target_instance_id = "coast_crate_01"
				"duration":
					action.remaining_duration = 11.0
				"clock":
					action.clock_unit = "real_seconds"
				"parameter":
					action.parameters.refund = 100
		assert_true(app.saves.write_slot(1, "manual_1", bad).ok)
		assert_false(app.load_game("manual_1").ok, defect)
		assert_same(app.active_session, s)
		assert_eq(SessionRestorer.capture(s), before)
	var old_app := _start()
	s = old_app.active_session
	id = _build(s, &"b_smoker")
	var smoker := s.buildings.facilities[id].smoker
	for row: Array in [[&"raw_fish", 2], [&"salt", 1], [&"wood", 2]]:
		assert_true(smoker.deposit(_stock(s, row[0], row[1]), row[1]).ok)
	assert_true(smoker.enqueue(&"r_smoke_fish").ok)
	var legacy := SessionRestorer.capture(s)
	legacy.facilities[0].health = 0.0
	assert_true(old_app.saves.write_slot(1, "quick", legacy).ok)
	assert_false(old_app.load_game("quick").ok, "当前版本损毁时必须已停工")
	var path: String = old_app.saves.slot_path(1, "quick")
	var envelope: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var header: Dictionary = JSON.parse_string(envelope.body)
	header.content_version = 16
	LEGACY_WORLD.remove_medical_caches(header.state)
	LEGACY_WORLD.remove_post_v19_world_content(header.state)
	envelope.body = JSON.stringify(header)
	envelope.sha256 = envelope.body.sha256_text()
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(envelope))
	file.close()
	assert_true(old_app.load_game("quick").ok)
	s = old_app.active_session
	s.set_process(false)
	smoker = s.buildings.facilities[id].smoker
	assert_true(smoker.queue.is_empty())
	assert_eq(s.supplies.inventory.get_inventory(smoker.input_id).stacks.size(), 3)
	assert_true(s.grid.is_walkable(Vector2i(250, 413)))
	assert_true(s.grid.ruins.has(Vector2i(250, 413)))
	assert_true(old_app.save_game("quick").ok)
	assert_true(old_app.load_game("quick").ok)
	await get_tree().process_frame


func test_active_rescue_fire_is_protected_from_dismantling() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	s.expedition.read_note(&"radio_reply")
	var id := _build(s, &"b_signal_brazier")
	s.expedition.rescue.status = &"signaling"
	s.bay.fire = s.buildings.facilities[id]
	assert_eq(s.buildings.evaluate_dismantle(id, s.player.position).code, &"facility_in_use")
	assert_false(s.supplies.start_dismantle(id, s.player.position).ok)
	s.expedition.rescue.status = &"failed"
	s.bay.fire = null
	assert_true(s.buildings.evaluate_dismantle(id, s.player.position).ok)
	await get_tree().process_frame


func test_personal_repair_and_dismantling_of_processing_stations_restore_independently() -> void:
	for kind: StringName in [&"b_kiln", &"b_smoker"]:
		var app := _start()
		var s: GameSession = app.active_session
		var id := _build(s, kind)
		var definition: BuildingDefinition = s.definitions.get_definition(kind)
		assert_true(s.buildings.damage(id, definition.max_health - 85.0).ok)
		_stock(s, &"wood", 2)
		_stock(s, &"scrap", 1)
		assert_true(s.supplies.start_facility_repair(id, s.player.position).ok)
		s.advance_simulation(3.0)
		assert_true(app.save_game("quick").ok)
		var loaded: OperationResult = app.load_game("quick")
		assert_true(loaded.ok, String(kind) + " repair " + String(loaded.code))
		if not loaded.ok:
			continue
		s = app.active_session
		s.set_process(false)
		s.advance_simulation(12.1)
		assert_eq(s.buildings.facilities[id].health, minf(185.0, definition.max_health))
		assert_true(s.supplies.start_dismantle(id, s.player.position).ok)
		s.advance_simulation(3.0)
		assert_true(app.save_game("quick").ok)
		loaded = app.load_game("quick")
		assert_true(loaded.ok, String(kind) + " dismantle " + String(loaded.code))
		if not loaded.ok:
			continue
		s = app.active_session
		s.set_process(false)
		s.advance_simulation(12.1)
		assert_false(s.buildings.facilities.has(id))
		assert_null(s.supplies.inventory.get_inventory(StringName(String(id) + "_input")))
		assert_null(s.supplies.inventory.get_inventory(StringName(String(id) + "_output")))
		await get_tree().process_frame


func test_fish_trap_ruin_keeps_interaction_until_cleared_then_restores_its_anchor() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var definition: BuildingDefinition = s.definitions.get_definition(&"b_fish_trap")
	for material: StringName in definition.materials:
		_stock(s, material, definition.materials[material])
	var cell := Vector2i(264, 423)
	s.player.position = s.grid.cell_to_world(cell + Vector2i.UP)
	assert_true(s.start_building(&"b_fish_trap", cell, 2).ok)
	s.advance_simulation(15.1)
	var id: StringName = s.buildings.facilities.keys().back()
	assert_true(s.buildings.damage(id, definition.max_health).ok)
	var cursor := s.grid.cell_to_world(cell)
	assert_eq(s.interaction.nearest_target(cursor).instance_id, id)
	assert_false(s.interaction.cycle_overlapping(1, cursor + Vector2(0, -8)))
	assert_false(s._island._anchor_sprites[cell].visible)
	assert_true(s.supplies.start_dismantle(id, s.player.position).ok)
	s.advance_simulation(15.1)
	assert_eq(s.interaction.nearest_target(cursor).instance_id, &"fish_anchor_south_01")
	assert_true(s._island._anchor_sprites[cell].visible)
	await get_tree().process_frame
