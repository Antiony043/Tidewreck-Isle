extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const LEGACY_WORLD := preload("res://tests/fixtures/legacy_world.gd")
const PACKS: Array[StringName] = [
	&"drift_south_01", &"drift_east_01", &"drift_south_02", &"drift_east_02"
]


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _present(s: GameSession) -> bool:
	var found := 0
	for id: StringName in PACKS:
		if s.world_state.entities.get_entity(id) != null:
			found += 1
	assert_eq(found, 4, "南岸和东岸各有两个固定漂流点")
	return found == 4


func _advance_guarded(s: GameSession, seconds: float) -> void:
	# Resource recovery is under test; keep wandering hostiles from ending the route.
	var previous_grace: float = s.combat._hit_grace
	s.combat._hit_grace = seconds + 3600.0
	s.advance_simulation(seconds)
	s.combat._hit_grace = previous_grace


func _fill_pack(s: GameSession) -> void:
	var used: Dictionary[StringName, bool] = {}
	for stack: ItemStack in s.supplies.inventory.get_inventory(&"pack").stacks:
		used[stack.definition_id] = true
	for definition_id: StringName in [
		&"match",
		&"seed",
		&"antibiotic",
		&"arrow",
		&"bandage",
		&"fiber",
		&"herb",
		&"salt",
		&"copper_wire",
		&"resin",
		&"salve",
		&"scent_pouch",
		&"sinew",
		&"electronics",
		&"charcoal",
		&"rope",
		&"clay",
		&"sulfur_ore",
		&"stone",
		&"wood",
		&"scrap"
	]:
		var current := s.supplies.inventory.get_inventory(&"pack")
		if current.stacks.size() >= current.slot_limit:
			break
		if used.has(definition_id):
			continue
		var stack := ItemStack.new()
		stack.instance_id = s.supplies.inventory._new_instance_id()
		stack.definition_id = definition_id
		stack.quantity = 1
		var result := s.supplies.inventory.add(&"pack", stack)
		assert_true(result.ok, "%s: %s" % [definition_id, result.code])
		if result.ok:
			used[definition_id] = true
	var filled := s.supplies.inventory.get_inventory(&"pack")
	assert_eq(filled.stacks.size(), filled.slot_limit, "fixture must fill all real pack slots")


func test_four_reachable_packs_give_a_saved_guarantee_across_both_coasts() -> void:
	for seed_value: int in [2, 19, -3]:
		var app := _start()
		var s: GameSession = app.active_session
		if not _present(s):
			return
		s.weather_seed = seed_value
		var bonuses: Array[StringName] = []
		for index: int in 8:
			if index == 4:
				s.world_clock.game_minutes += 2880.0
				s.weather.weather_at(s.world_clock.game_minutes)
				s.world_state.regrow_due(s.world_clock.game_minutes)
				s._wildlife.camp_events.advance_to(s.world_clock.game_minutes, false)
			var pack := s.world_state.entities.get_entity(PACKS[index % 4])
			var cell := s.grid.world_to_cell(pack.position)
			assert_true(s.grid.is_walkable(cell))
			assert_ne(s.grid.terrain_at(cell), WorldGrid.Terrain.PATH)
			assert_false(
				s.buildings.rules.navigation.get_path(s.island_layout.spawn_cell, cell).is_empty()
			)
			s.player.position = pack.position
			var before := s.supplies.crafting.ingredient_counts(&"")
			var weather_before := s.weather.to_snapshot()
			assert_true(s.inspect_target(pack.instance_id).ok)
			assert_eq(s.weather.to_snapshot(), weather_before, "回收不改变天气随机流")
			var after := s.supplies.crafting.ingredient_counts(&"")
			assert_eq(after.get(&"scrap", 0) - before.get(&"scrap", 0), 2)
			assert_eq(after.get(&"fiber", 0) - before.get(&"fiber", 0), 2)
			for bonus: StringName in [&"copper_wire", &"electronics", &"resin"]:
				if after.get(bonus, 0) - before.get(bonus, 0) == 1:
					bonuses.append(bonus)
			assert_true(pack.depleted)
			assert_eq(
				s.get_node("WorldViewport/Island/Objects/" + String(pack.instance_id)).frame, 1
			)
			assert_eq(pack.regrow_at, s.world_clock.game_minutes + 2880.0)
			assert_eq(s.inspect_target(pack.instance_id).code, &"depleted")
			assert_eq(s.world_state.to_snapshot().get("drift_cursor"), (index + 1) % 4)
			if index in [1, 4]:
				var snapshot := SessionRestorer.capture(s)
				assert_true(app.save_game("quick").ok)
				var loaded: OperationResult = app.load_game("quick")
				assert_true(loaded.ok, "%s at seed %d / pack %d" % [loaded.code, seed_value, index])
				s = app.active_session
				s.set_process(false)
				assert_eq(SessionRestorer.capture(s).world, snapshot.world)
				assert_eq(s.weather_seed, seed_value)
		assert_eq(bonuses.size(), 8)
		for offset: int in 5:
			var four := bonuses.slice(offset, offset + 4)
			assert_eq(four.count(&"copper_wire"), 2)
			assert_eq(four.count(&"electronics"), 1)
			assert_eq(four.count(&"resin"), 1)
		await get_tree().process_frame


func test_full_pack_and_pause_preserve_bundle_and_guarantee_until_claimed() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _present(s):
		return
	var pack := s.world_state.entities.get_entity(PACKS[0])
	s.player.position = pack.position
	_fill_pack(s)
	var snapshot := s.supplies.inventory.to_snapshot()
	var before := SessionRestorer.capture(s)
	assert_eq(s.inspect_target(pack.instance_id).code, &"no_capacity")
	assert_eq(s.supplies.inventory.to_snapshot(), snapshot)
	assert_false(pack.depleted)
	assert_eq(s.world_state.to_snapshot().get("drift_cursor"), 0)
	assert_true(app.save_game("quick").ok)
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, String(loaded.code))
	s = app.active_session
	pack = s.world_state.entities.get_entity(PACKS[0])
	assert_eq(s.inspect_target(pack.instance_id).code, &"no_capacity")
	assert_true(s.supplies.inventory.remove(&"pack", &"start_whistle", 1).ok)
	assert_true(s.inspect_target(pack.instance_id).ok)
	var due := pack.regrow_at
	s.set_paused(true)
	s.advance_simulation(4320.0)
	assert_eq(s.world_clock.game_minutes, before.minutes)
	s.set_paused(false)
	s.world_state.regrow_due(due - 0.01)
	assert_true(pack.depleted)
	s.world_state.regrow_due(due)
	assert_false(pack.depleted)
	assert_eq(s.get_node("WorldViewport/Island/Objects/" + String(pack.instance_id)).frame, 0)
	assert_eq(s.world_state.to_snapshot().get("drift_cursor"), 1)
	await get_tree().process_frame


func test_v11_adds_drift_sites_without_refilling_inventory_and_rejects_bad_cursor() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _present(s):
		return
	var grass := s.world_state.entities.get_entity(&"forest_grass_01")
	s.player.position = grass.position
	assert_true(s.inspect_target(grass.instance_id).ok)
	var legacy := SessionRestorer.capture(s)
	legacy.world.erase("drift_cursor")
	legacy.world.entities = legacy.world.entities.filter(
		func(e: Dictionary) -> bool:
			return (
				not String(e.id).begins_with("drift_")
				and e.kind != "fish_anchor"
				and e.id not in ["charcoal_toolboard", "east_dock_box"]
			)
	)
	LEGACY_WORLD.remove_medical_caches(legacy)
	LEGACY_WORLD.remove_post_v19_world_content(legacy)
	var inventory_before: Dictionary = legacy.supplies.inventory.duplicate(true)
	var expected_ids := LEGACY_WORLD.expected_entity_ids(legacy, s.island_layout)
	assert_true(SessionRestorer.restore(s, legacy, 11).ok)
	for old: Dictionary in inventory_before.inventories:
		assert_eq(
			s.supplies.inventory.get_inventory(StringName(old.container_id)).to_snapshot(),
			old,
			old.container_id
		)
	assert_eq(s.supplies.inventory.to_snapshot().reservations, inventory_before.reservations)
	assert_true(s.world_state.entities.get_entity(grass.instance_id).depleted)
	assert_eq(LEGACY_WORLD.entity_ids(SessionRestorer.capture(s)), expected_ids)
	assert_eq(s.world_state.to_snapshot().get("drift_cursor"), 0)
	var before := SessionRestorer.capture(s)
	for bad: Variant in [null, -1, 4, 0.5, "1", true]:
		var snapshot := before.duplicate(true)
		if bad == null:
			snapshot.world.erase("drift_cursor")
		else:
			snapshot.world.drift_cursor = bad
		assert_true(app.saves.write_slot(1, "quick", snapshot).ok)
		assert_false(app.load_game("quick").ok)
		assert_same(app.active_session, s)
		assert_eq(SessionRestorer.capture(s), before)
	await get_tree().process_frame


func _camp(s: GameSession, definition_id: StringName, cell: Vector2i) -> StringName:
	var definition: BuildingDefinition = s.definitions.get_definition(definition_id)
	for id: StringName in definition.materials:
		var stack := ItemStack.new()
		stack.instance_id = s.supplies.inventory._new_instance_id()
		stack.definition_id = id
		stack.quantity = definition.materials[id]
		assert_true(s.supplies.inventory.add(&"pack", stack).ok)
	var area := PlacementRules.footprint(definition, cell, 0)
	s.player.position = s.grid.cell_to_world(PlacementRules.entrance(area, 0))
	var started := s.start_building(definition_id, cell, 0)
	assert_true(started.ok, String(started.code))
	if not started.ok:
		return &""
	s.advance_simulation(definition.duration_game_minutes * 1.5 + 0.1)
	return s.buildings.facilities.keys().back()


func test_empty_supplies_recover_seed_pickaxe_and_battery_from_renewable_sources() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _present(s):
		return
	# Existing camp and learned plans remain; all inventory contents are then lost.
	s.expedition.read_note(&"bp_repair")
	s.expedition.read_note(&"note_z08_a")
	assert_true(s.expedition.has_plan(&"bp_battery"))
	var workbench := _camp(s, &"b_workbench", Vector2i(247, 413))
	var repair := _camp(s, &"b_repair_bench", Vector2i(244, 413))
	var kiln_id := _camp(s, &"b_kiln", Vector2i(250, 412))
	if workbench == &"" or repair == &"" or kiln_id == &"":
		return
	var empty := s.supplies.inventory.to_snapshot()
	for bag: Dictionary in empty.inventories:
		bag.stacks = []
	assert_true(s.supplies.inventory.restore(empty).ok)
	s._quickbar.refresh()
	assert_true(s.supplies.crafting.ingredient_counts(&"").is_empty())
	for number: int in range(1, 13):
		var grass := s.world_state.entities.get_entity(StringName("forest_grass_%02d" % number))
		s.player.position = grass.position
		assert_true(s.inspect_target(grass.instance_id).ok)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"seed", 0), 1)
	for cycle: int in 4:
		if cycle > 0:
			s.world_clock.game_minutes += 2880.0
			s.weather.weather_at(s.world_clock.game_minutes)
			s.world_state.regrow_due(s.world_clock.game_minutes)
			s._wildlife.camp_events.advance_to(s.world_clock.game_minutes, false)
		for id: StringName in PACKS:
			var pack := s.world_state.entities.get_entity(id)
			s.player.position = pack.position
			assert_true(s.inspect_target(id).ok)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"electronics", 0), 4)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"copper_wire", 0), 8)
	s.player.position = s.world_state.entities.get_entity(&"coast_wood_01").position
	assert_true(s.inspect_target(&"coast_wood_01").ok)
	s.open_crafting()
	assert_true(s.start_crafting(&"r_rope").ok)
	s.advance_simulation(6.1)
	s.player.position = s.world_state.entities.get_entity(workbench).position
	assert_true(s.inspect_target(workbench).ok)
	var made := s.start_crafting(&"r_pickaxe")
	assert_true(made.ok, String(made.code))
	if not made.ok:
		return
	s.advance_simulation(30.1)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"pickaxe", 0), 1)
	s.player.position = s.world_state.entities.get_entity(&"ridge_ore_01").position
	assert_true(s.inspect_target(&"ridge_ore_01").ok)
	_advance_guarded(s, 6.1)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"ore", 0), 3)
	var kiln: KilnState = s.buildings.facilities[kiln_id].kiln
	for stack: ItemStack in s.supplies.inventory.get_inventory(&"pack").stacks:
		if stack.definition_id == &"wood":
			assert_true(kiln.deposit(stack.instance_id, 6).ok)
	assert_true(kiln.start(&"r_charcoal").ok)
	s.player.position = s.world_state.entities.get_entity(kiln_id).position
	_advance_guarded(s, 180.1)
	var kiln_output := s.supplies.inventory.get_inventory(kiln.output_id)
	assert_eq(kiln_output.stacks.size(), 1, "finished kiln must keep its charcoal batch")
	if kiln_output.stacks.is_empty():
		return
	var charcoal := kiln_output.stacks[0]
	assert_true(kiln.collect(charcoal.instance_id, 4).ok)
	for stack: ItemStack in s.supplies.inventory.get_inventory(&"pack").stacks:
		if stack.definition_id in [&"ore", &"charcoal"]:
			assert_true(
				kiln.deposit(stack.instance_id, 3 if stack.definition_id == &"ore" else 2).ok
			)
	var refine := kiln.start(&"r_refine")
	var input_rows: Array[String] = []
	for stack: ItemStack in s.supplies.inventory.get_inventory(kiln.input_id).stacks:
		input_rows.append("%s=%d" % [stack.definition_id, stack.quantity])
	assert_true(
		refine.ok,
		"%s input [%s] message %s" % [refine.code, ", ".join(input_rows), s._message.text]
	)
	if refine.ok:
		_advance_guarded(s, 270.1)
		var metal_output := s.supplies.inventory.get_inventory(kiln.output_id)
		assert_eq(metal_output.stacks.size(), 1, "finished refine must keep its scrap batch")
		if not metal_output.stacks.is_empty():
			var metal := metal_output.stacks[0]
			assert_true(kiln.collect(metal.instance_id, 3).ok)
	assert_true(app.save_game("quick").ok)
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, String(loaded.code))
	if not loaded.ok:
		return
	s = app.active_session
	s.set_process(false)
	s.player.position = s.world_state.entities.get_entity(repair).position
	assert_true(s.inspect_target(repair).ok)
	assert_true(s.start_crafting(&"r_battery").ok)
	s.advance_simulation(90.1)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"battery_pack", 0), 1)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"seed", 0), 1)
	assert_true(s.expedition.battery_made)
	await get_tree().process_frame
