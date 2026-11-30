extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const F := preload("res://tests/fixtures/inventory_fixture.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func test_four_portals_go_to_fixed_end_and_return_without_restocking_or_time_jump() -> void:
	var s: GameSession = _start().active_session
	var opened := s.world_state.entities.get_entity(&"coast_crate_01")
	opened.opened = true
	assert_true(s.supplies.inventory.remove(&"coast_crate_01", &"start_match", 1).ok)
	var before := s.supplies.inventory.get_inventory(&"coast_crate_01").to_snapshot()
	var minute := s.world_clock.game_minutes
	for cave: Dictionary in s.island_layout.caves:
		for portal: Dictionary in cave.portals:
			var anchor := s.world_state.entities.get_entity(StringName(portal.surface_anchor))
			s.player.position = anchor.position
			assert_true(s.inspect_target(anchor.instance_id).ok)
			assert_eq(s.grid.world_to_cell(s.player.position), portal.inside_cell)
			assert_true(s.inspect_target(StringName(portal.inside_exit)).ok)
			assert_eq(s.player.position, anchor.position)
	assert_eq(s.world_clock.game_minutes, minute)
	assert_true(opened.opened)
	assert_eq(s.supplies.inventory.get_inventory(&"coast_crate_01").to_snapshot(), before)


func test_cave_environment_is_constant_and_does_not_change_global_weather() -> void:
	var s: GameSession = _start().active_session
	var weather := s.weather.to_snapshot()
	s.player.position = s.grid.cell_to_world(Vector2i(24, 64))
	assert_eq(s.current_environment().temperature, 16.0)
	assert_false(s.current_environment().rain)
	assert_false(s.current_environment().daylight)
	assert_eq(s.weather.to_snapshot(), weather)


func test_cave_corpse_does_not_block_legal_surface_building_and_cave_building_fails() -> void:
	var s: GameSession = _start().active_session
	var corpse := WorldEntityState.new()
	corpse.instance_id = &"test_cave_corpse"
	corpse.kind = &"container"
	corpse.position = s.grid.cell_to_world(Vector2i(49, 50))
	assert_true(s.world_state.entities.register(corpse).ok)
	var definition := s.definitions.get_definition(&"b_firepit") as BuildingDefinition
	assert_true(
		s.buildings.rules.evaluate(definition, Vector2i(257, 418), 0, s.island_layout.spawn_cell).ok
	)
	assert_false(s.buildings.rules.evaluate(definition, Vector2i(23, 62), 0, Vector2i(24, 64)).ok)
	assert_false(s.buildings.rules.can_restore(definition, Vector2i(23, 62), 0))


func test_surface_rain_collection_and_sun_drying_keep_advancing_while_player_is_in_cave() -> void:
	var surface: GameSession = _start().active_session
	var underground: GameSession = _start().active_session
	underground.player.position = underground.grid.cell_to_world(Vector2i(24, 64))
	var barrels: Array[RainBarrel] = []
	for s: GameSession in [surface, underground]:
		var building := BuildingState.new()
		building.instance_id = &"test_surface_barrel"
		building.definition_id = &"b_rain_barrel"
		building.health = 200.0
		building.origin = Vector2i(250, 413)
		building.barrel = RainBarrel.new()
		s.buildings.facilities[building.instance_id] = building
		barrels.append(building.barrel)
		s.weather._plans[0][2] = "rain"
		s.advance_simulation(1.5)
	assert_gt(barrels[1].water_l, 0.0, "入洞不能让地表停止下雨")
	assert_eq(barrels[0].water_l, barrels[1].water_l)
	assert_eq(underground.survival_state.wetness, 0.0)
	assert_gt(surface.survival_state.wetness, 0.0)
	for s: GameSession in [surface, underground]:
		var barrel: RainBarrel = s.buildings.facilities[&"test_surface_barrel"].barrel
		barrel.salt_mode = true
		barrel.water_l = 2.0
		s.weather._plans[0][2] = "clear"
		s.advance_simulation(1.5)
	assert_gt(barrels[1].sunny_minutes, 0.0, "洞内常暗不能关闭地表日照晒盐")
	assert_eq(barrels[0].sunny_minutes, barrels[1].sunny_minutes)


func test_blocked_exit_fails_without_moving_player_or_modifying_obstacle() -> void:
	var s: GameSession = _start().active_session
	var cell := Vector2i(171, 119)
	s.player.position = s.grid.cell_to_world(Vector2i(24, 64))
	s.grid.occupied[cell] = true
	var at := s.player.position
	assert_false(s.inspect_target(&"cave_resonance_quarry_exit").ok)
	assert_eq(s.player.position, at)
	assert_true(s.grid.occupied.has(cell))
