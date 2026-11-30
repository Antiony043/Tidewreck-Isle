extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const LEGACY_WORLD := preload("res://tests/fixtures/legacy_world.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _pick(s: GameSession, durability := 100.0) -> void:
	var pick := ItemStack.new()
	pick.instance_id = &"test_pick"
	pick.definition_id = &"pickaxe"
	pick.durability = durability
	assert_true(s.supplies.inventory.add(&"pack", pick).ok)


func test_mining_requires_a_pick_and_cannot_bypass_through_hand_gather() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var vein := s.world_state.entities.get_entity(&"ridge_ore_01")
	assert_not_null(vein, "山脊有固定矿点")
	if vein == null:
		return
	s.player.position = vein.position
	assert_string_contains(s.held_items.target_prompt(vein), "用镐采矿")
	assert_eq(s.inspect_target(vein.instance_id).code, &"needs_pickaxe")
	assert_eq(s.supplies.gather(vein, 480.0, true, s.weather_seed).code, &"needs_pickaxe")
	_pick(s, 0.0)
	assert_eq(s.inspect_target(vein.instance_id).code, &"needs_pickaxe")
	assert_false(vein.depleted)
	assert_null(s.supplies.active)


func test_mining_cancels_without_wear_then_resumes_from_disk_and_regrows_once() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var vein := s.world_state.entities.get_entity(&"quarry_ore_01")
	assert_not_null(vein)
	if vein == null:
		return
	_pick(s)
	s.player.position = vein.position
	assert_true(s.inspect_target(vein.instance_id).ok)
	s.advance_simulation(1.5)
	s.player.position += Vector2.RIGHT
	s.advance_simulation(0.1)
	assert_null(s.supplies.active)
	assert_false(vein.depleted)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"test_pick").durability, 100.0)
	s.player.position = vein.position
	assert_true(s.inspect_target(vein.instance_id).ok)
	s.advance_simulation(3.0)
	s.set_paused(true)
	var remaining := s.supplies.locks.remaining(s.supplies.active.action_id)
	s.advance_simulation(10.0)
	assert_eq(s.supplies.locks.remaining(s.supplies.active.action_id), remaining)
	s.set_paused(false)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	vein = s.world_state.entities.get_entity(&"quarry_ore_01")
	assert_not_null(s.supplies.active)
	assert_eq(s.supplies.locks.remaining(s.supplies.active.action_id), remaining)
	s.advance_simulation(3.0)
	assert_null(s.supplies.active)
	assert_true(vein.depleted)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"ore", 0), 3)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"test_pick").durability, 99.0)
	assert_almost_eq(vein.regrow_at - s.world_clock.game_minutes, 5760.0, 0.01)
	assert_eq(s.inspect_target(vein.instance_id).code, &"depleted")
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	vein = s.world_state.entities.get_entity(&"quarry_ore_01")
	s.world_state.regrow_due(vein.regrow_at - 0.01)
	assert_true(vein.depleted)
	s.world_state.regrow_due(vein.regrow_at)
	assert_false(vein.depleted)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"ore", 0), 3)
	await get_tree().process_frame


func test_mined_ore_is_refined_in_the_built_kiln_after_reload() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var vein := s.world_state.entities.get_entity(&"ridge_ore_01")
	assert_not_null(vein)
	if vein == null:
		return
	_pick(s)
	s.player.position = vein.position
	assert_true(s.inspect_target(vein.instance_id).ok)
	s.advance_simulation(6.0)
	for entry: Array in [["stone", 16], ["clay", 6], ["scrap", 2], ["charcoal", 2]]:
		var stock := ItemStack.new()
		stock.instance_id = StringName("mine_" + entry[0])
		stock.definition_id = StringName(entry[0])
		stock.quantity = entry[1]
		assert_true(s.supplies.inventory.add(&"pack", stock).ok)
	s.player.position = s.grid.cell_to_world(Vector2i(250, 414))
	assert_true(s.start_building(&"b_kiln", Vector2i(250, 412), 0).ok)
	s.advance_simulation(45.0)
	var kiln: KilnState = s.buildings.facilities.values()[0].kiln
	for stack: ItemStack in s.supplies.inventory.get_inventory(&"pack").stacks:
		if stack.definition_id in [&"ore", &"charcoal"]:
			assert_true(kiln.deposit(stack.instance_id, stack.quantity).ok)
	assert_true(kiln.start(&"r_refine").ok)
	s.advance_simulation(135.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	s.advance_simulation(135.1)
	kiln = s.buildings.facilities.values()[0].kiln
	assert_eq(kiln.action_id, &"")
	assert_true(s.supplies.inventory.get_inventory(kiln.input_id).stacks.is_empty())
	var output := s.supplies.inventory.get_inventory(kiln.output_id).stacks[0]
	assert_eq(output.definition_id, &"scrap")
	assert_eq(output.quantity, 3)
	assert_true(kiln.collect(output.instance_id, 3).ok)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"scrap", 0), 3)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"test_pick").durability, 99.0)
	assert_true(s.world_state.entities.get_entity(&"ridge_ore_01").depleted)
	await get_tree().process_frame


func test_full_pack_before_or_during_mining_preserves_vein_and_pick() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var vein := s.world_state.entities.get_entity(&"ridge_ore_01")
	assert_not_null(vein)
	if vein == null:
		return
	_pick(s)
	s.player.position = vein.position
	var inv := s.supplies.inventory
	var snapshot := inv.to_snapshot()
	for container: Dictionary in snapshot.inventories:
		if container.container_id == "pack":
			container.slot_limit = container.stacks.size()
	assert_true(inv.restore(snapshot).ok)
	var before := inv.to_snapshot()
	assert_eq(s.inspect_target(vein.instance_id).code, &"no_capacity")
	assert_eq(inv.to_snapshot(), before)
	var whistle := inv.get_item(&"pack", &"start_whistle")
	assert_true(inv.remove(&"pack", whistle.instance_id, 1).ok)
	assert_true(s.inspect_target(vein.instance_id).ok)
	assert_eq(inv.available_quantity(&"pack", &"test_pick"), 0)
	assert_true(inv.add(&"pack", whistle).ok)
	s.advance_simulation(6.0)
	assert_false(vein.depleted)
	assert_null(s.supplies.active)
	assert_eq(inv.get_item(&"pack", &"test_pick").durability, 100.0)
	assert_eq(inv.available_quantity(&"pack", &"test_pick"), 1)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"ore", 0), 0)


func test_v10_upgrade_adds_only_mines_without_refilling_old_resources() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var grass := s.world_state.entities.get_entity(&"forest_grass_01")
	s.player.position = grass.position
	assert_true(s.inspect_target(grass.instance_id).ok)
	var data := SessionRestorer.capture(s)
	data.world.entities = data.world.entities.filter(
		func(e: Dictionary) -> bool:
			return (
				not String(e.id).begins_with("ridge_ore_")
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
	assert_true(SessionRestorer.restore(s, data, 10).ok)
	for old: Dictionary in inventory_before.inventories:
		assert_eq(
			s.supplies.inventory.get_inventory(StringName(old.container_id)).to_snapshot(),
			old,
			old.container_id
		)
	assert_eq(s.supplies.inventory.to_snapshot().reservations, inventory_before.reservations)
	assert_true(s.world_state.entities.get_entity(grass.instance_id).depleted)
	assert_eq(s.world_state.grass_since_seed, 1)
	assert_eq(LEGACY_WORLD.entity_ids(SessionRestorer.capture(s)), expected_ids)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	assert_eq(LEGACY_WORLD.entity_ids(SessionRestorer.capture(app.active_session)), expected_ids)
	await get_tree().process_frame


func test_forged_mining_target_or_reserved_tool_cannot_replace_running_world() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var vein := s.world_state.entities.get_entity(&"ridge_ore_01")
	assert_not_null(vein)
	if vein == null:
		return
	_pick(s)
	s.player.position = vein.position
	assert_true(s.inspect_target(vein.instance_id).ok)
	s.advance_simulation(1.5)
	var snapshot := SessionRestorer.capture(s)
	for defect: String in ["target", "wear", "duration", "parameters"]:
		var corrupt := snapshot.duplicate(true)
		for action: Dictionary in corrupt.supplies.actions:
			if action.action_id != corrupt.active:
				continue
			match defect:
				"target":
					action.target_instance_id = "coast_wood_01"
				"wear":
					action.reservations[0].erase("wear_tool")
					corrupt.supplies.inventory.reservations[corrupt.active][0].erase("wear_tool")
				"duration":
					action.remaining_duration = 5.0
				"parameters":
					action.parameters["clean_water_target"] = "start_canteen"
		assert_true(app.saves.write_slot(1, "quick", corrupt).ok)
		assert_false(app.load_game("quick").ok, defect)
		assert_same(app.active_session, s)
		assert_eq(SessionRestorer.capture(s), snapshot)
	await get_tree().process_frame
