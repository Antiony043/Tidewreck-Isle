extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	app.active_session._wildlife.advance()
	return app


func _dog_row(data: Dictionary) -> Dictionary:
	for row: Dictionary in data.wildlife.fauna.bodies:
		if row.spawn == "dog_forest_01_s01":
			return row
	return {}


func test_saved_short_pounce_keeps_health_remaining_and_one_bite() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var dog := s.combat.dogs[0]
	for other: WildDog in s.combat.dogs:
		if other != dog:
			other.receive_hit(1000.0, other.position)
	dog.receive_hit(10.0, dog.position)
	s.player.position = dog.position + Vector2.DOWN * 16
	s.combat.advance(0.7, false, &"")
	assert_eq(dog.phase, &"pounce")
	var remaining := dog.remaining
	var id := dog.entity.instance_id
	assert_true(app.save_game("quick").ok)
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, String(loaded.code))
	if loaded.ok:
		s = app.active_session
		s.set_process(false)
		dog = s.combat.dogs[0]
		assert_eq(dog.entity.instance_id, id)
		assert_same(dog.entity, s.world_state.entities.get_entity(id))
		assert_eq(dog.health, 35.0)
		assert_almost_eq(dog.remaining, remaining, 0.000000001)
		var before := s.survival_state.health
		s.combat.advance(0.2, false, &"")
		assert_almost_eq(s.survival_state.health, before - 10.0, 0.00001)
		s.combat.advance(0.5, false, &"")
		assert_almost_eq(s.survival_state.health, before - 10.0, 0.00001)
	await get_tree().process_frame


func test_bad_dog_source_life_space_timer_and_partial_initial_pack_keep_current_session() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	for fault: String in ["source", "duplicate", "slot", "life", "space", "due", "partial"]:
		var data := SessionRestorer.capture(s)
		var row := _dog_row(data)
		var id: String = row.actor.id
		match fault:
			"source":
				data.wildlife.fauna.spawns.erase(row.spawn)
			"duplicate":
				data.wildlife.fauna.bodies.append(row.duplicate(true))
			"slot":
				row.spawn = "dog_forest_01_s09"
			"life":
				row.actor.health = 0.0
			"space":
				for entity: Dictionary in data.world.entities:
					if entity.id == id:
						entity.position = [392.0, 1032.0]
			"due":
				data.wildlife.fauna.spawns[row.spawn].due += 0.001
			"partial":
				data.wildlife.fauna.spawns[row.spawn].generation = 0
				data.wildlife.fauna.bodies.erase(row)
				data.world.entities = data.world.entities.filter(
					func(entity: Dictionary) -> bool: return entity.id != id
				)
		assert_true(app.saves.write_slot(1, "quick", data).ok)
		var path: String = app.saves.slot_path(1, "quick")
		var before := FileAccess.get_sha256(path)
		assert_false(app.load_game("quick").ok, fault)
		assert_same(app.active_session, s)
		assert_eq(FileAccess.get_sha256(path), before)
	await get_tree().process_frame


func test_snapshot_cannot_put_dog_inside_restored_real_facility_wall() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	for id: StringName in [&"wood", &"rope", &"scrap"]:
		var stack := ItemStack.new()
		stack.instance_id = StringName("dog_wall_" + String(id))
		stack.definition_id = id
		stack.quantity = 10 if id == &"wood" else 2
		assert_true(s.supplies.inventory.add(&"pack", stack).ok)
	var site := Vector2i(248, 413)
	s.player.position = s.grid.cell_to_world(site + Vector2i.DOWN)
	assert_true(s.start_building(&"b_barricade", site, 0).ok)
	s.advance_simulation(22.6)
	assert_eq(s.buildings.facilities.size(), 1)
	var data := SessionRestorer.capture(s)
	var id: String = _dog_row(data).actor.id
	for entity: Dictionary in data.world.entities:
		if entity.id == id:
			entity.position = SnapshotCodec.encode_position(s.grid.cell_to_world(site))
	assert_true(app.saves.write_slot(1, "quick", data).ok)
	assert_false(app.load_game("quick").ok, "犬位置必须在设施几何恢复之后仍可走")
	assert_same(app.active_session, s)
	await get_tree().process_frame


func test_real_placement_protects_carcass_and_ruined_floor_keeps_dead_dog_inventory() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var dog := s.combat.dogs[0]
	var protected_dog := s.combat.dogs[1]
	protected_dog.receive_hit(100.0, protected_dog.position)
	var protected_cell := s.grid.world_to_cell(protected_dog.position)
	s.player.position = s.grid.cell_to_world(protected_cell + Vector2i.DOWN * 3)
	assert_eq(
		s.buildings.evaluate(&"b_barricade", protected_cell, 0, s.player.position).code,
		&"protected_site",
		"实际露地尸体不能被新建筑覆盖"
	)
	var site := Vector2i(172, 354)
	var definition: BuildingDefinition = s.definitions.get_definition(&"b_lean_to")
	var area := PlacementRules.footprint(definition, site, 0)
	s.player.position = s.grid.cell_to_world(site + Vector2i.DOWN * 3)
	var legal := s.buildings.evaluate(&"b_lean_to", site, 0, s.player.position)
	assert_true(legal.ok, String(legal.code))
	if not legal.ok:
		return
	# Geometry fixture uses the real evaluated install; it does not claim material/time settlement.
	var facility := BuildingState.new()
	facility.instance_id = &"facility_dog_floor_fixture"
	facility.definition_id = &"b_lean_to"
	facility.origin = site
	facility.facing = 0
	facility.health = definition.max_health
	var entity := WorldEntityState.new()
	entity.instance_id = facility.instance_id
	entity.kind = &"facility"
	entity.position = s.grid.cell_to_world(PlacementRules.entrance(area, 0, definition))
	assert_true(s.world_state.entities.register(entity).ok)
	s.buildings.install(facility, area)
	var target := s.grid.cell_to_world(site + Vector2i.ONE)
	s.player.position = target
	dog.hear_noise(target, 24.0)
	dog.advance(7.0, target, false, false)
	assert_true(area.has_point(s.grid.world_to_cell(dog.position)), "犬真正走到合法棚地板")
	var id := dog.entity.instance_id
	dog.receive_hit(100.0, dog.position)
	var corpse_cell := s.grid.world_to_cell(dog.position)
	s.player.position = s.grid.cell_to_world(corpse_cell + Vector2i.DOWN * 3)
	var inventory := s.supplies.inventory.get_inventory(id).to_snapshot()
	assert_true(s.buildings.damage(facility.instance_id, definition.max_health).ok)
	assert_true(s.grid.is_walkable(corpse_cell), "毁棚解除了solid，残骸不是不可走墙")
	assert_true(app.save_game("quick").ok)
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, String(loaded.code))
	if loaded.ok:
		s = app.active_session
		s.set_process(false)
		assert_eq(s.supplies.inventory.get_inventory(id).to_snapshot(), inventory)
		assert_eq(s.world_state.entities.get_entity(id).kind, &"carcass")
		assert_eq(s.buildings.facilities[facility.instance_id].health, 0.0)
	await get_tree().process_frame
