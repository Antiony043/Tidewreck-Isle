extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	app.get_node("MainMenu/%StartButton").pressed.emit()
	var session: Node = app.active_session
	session.set_process(false)
	return session


func _gather(session: Node, point: StringName) -> void:
	session.player.position = session.world_state.entities.get_entity(point).position
	assert_true(session.inspect_target(point).ok)


func test_first_campfire_is_free_placed_timed_and_solid_after_completion_only() -> void:
	var session := _start()
	assert_true(session.has_method("start_building"), "玩家须能自行选址建造")
	if not session.has_method("start_building"):
		return
	_gather(session, &"coast_wood_01")
	_gather(session, &"coast_stone_01")
	var cell := Vector2i(258, 415)
	var player_cell := Vector2i(258, 414)
	session.player.position = session.grid.cell_to_world(player_cell)
	var inv: InventoryService = session.supplies.inventory
	assert_true(session.start_building(&"b_firepit", cell, 0).ok)
	assert_true(session.grid.is_walkable(cell))
	assert_eq(inv.available_quantity(&"pack", &"coast_stone_01"), 2)
	session.advance_simulation(3.0)
	session.player.position += Vector2.RIGHT
	session.advance_simulation(0.1)
	assert_eq(inv.available_quantity(&"pack", &"coast_stone_01"), 8)
	assert_true(session.grid.is_walkable(cell))
	assert_true(session.start_building(&"b_firepit", cell, 0).ok)
	session.advance_simulation(7.5)
	assert_eq(inv.get_item(&"pack", &"coast_wood_01").quantity, 4)
	assert_eq(inv.get_item(&"pack", &"coast_stone_01").quantity, 2)
	assert_false(session.grid.is_walkable(cell))
	var fires: Array = session.buildings.facilities.values()
	assert_eq(fires.size(), 1)
	if fires.size() != 1:
		return
	var fire: Variant = fires[0]
	assert_eq(fire.origin, cell)
	assert_eq(fire.definition_id, &"b_firepit")
	assert_eq(fire.health, 180.0)
	assert_not_null(
		session.get_node("WorldViewport/Island/Objects").get_node_or_null(String(fire.instance_id))
	)
	assert_true(session.world_state.entities.get_entity(fire.instance_id) != null)
	assert_false(session.start_building(&"b_firepit", cell, 2).ok)


func test_illegal_click_and_injected_registration_failure_preserve_materials_and_map() -> void:
	var session := _start()
	assert_true(session.has_method("start_building"))
	if not session.has_method("start_building"):
		return
	_gather(session, &"coast_wood_01")
	_gather(session, &"coast_stone_01")
	var inv: InventoryService = session.supplies.inventory
	var before := inv.to_snapshot()
	assert_false(session.start_building(&"b_firepit", Vector2i(256, 416), 0).ok)
	assert_eq(inv.to_snapshot(), before)
	var cell := Vector2i(258, 415)
	assert_true(session.start_building(&"b_firepit", cell, 0).ok)
	var id: StringName = StringName("facility_" + String(session.supplies.active.action_id))
	var conflicting := WorldEntityState.new()
	conflicting.instance_id = id
	conflicting.position = session.player.position
	assert_true(session.world_state.entities.register(conflicting).ok)
	session.advance_simulation(7.5)
	assert_eq(inv.get_inventory(&"pack").to_snapshot(), before.inventories[0])
	assert_true(session.grid.is_walkable(cell))
	assert_true(session.buildings.facilities.is_empty())
	assert_same(session.world_state.entities.get_entity(id), conflicting)


func test_match_lights_real_wood_pause_holds_heat_and_storm_keeps_unburnt_fuel() -> void:
	var session := _start()
	assert_true(session.has_method("tend_campfire"))
	if not session.has_method("tend_campfire"):
		return
	var clear_rules := WeatherRules.new()
	clear_rules.clear_weight = 1
	clear_rules.rain_weight = 0
	clear_rules.storm_weight = 0
	session.weather = WeatherSystem.new(2, clear_rules)
	assert_true(session.inspect_target(&"coast_crate_01").ok)
	session.advance_simulation(3)
	assert_true(session.transfer_item(&"coast_crate_01", &"start_match", 6).ok)
	session.close_inventory()
	_gather(session, &"coast_wood_01")
	_gather(session, &"coast_stone_01")
	assert_true(session.start_building(&"b_firepit", Vector2i(258, 415), 0).ok)
	session.advance_simulation(7.5)
	var fire: Variant = session.buildings.facilities.values()[0]
	session.player.position = session.world_state.entities.get_entity(fire.instance_id).position
	assert_true(session.inspect_target(fire.instance_id).ok)
	assert_true(session.tend_campfire(fire.instance_id).ok)
	var inv: InventoryService = session.supplies.inventory
	assert_eq(inv.get_item(&"pack", &"start_match").quantity, 5)
	assert_eq(inv.get_item(&"pack", &"coast_wood_01").quantity, 3)
	assert_eq(fire.fuel_minutes, 60.0)
	assert_true(session.current_environment().near_fire)
	session.set_paused(true)
	session.advance_simulation(30)
	assert_eq(fire.fuel_minutes, 60.0)
	session.set_paused(false)
	session.advance_simulation(15)
	assert_almost_eq(fire.fuel_minutes, 50.0, 0.00001)
	session.player.position += Vector2(65, 0)
	assert_false(session.current_environment().near_fire)
	var before := inv.to_snapshot()
	assert_false(session.tend_campfire(fire.instance_id).ok)
	assert_eq(inv.to_snapshot(), before)
	var weather_save: Dictionary = session.weather.to_snapshot()
	weather_save.plans[0] = ["clear", "clear", "storm", "clear", "clear", "clear"]
	assert_true(session.weather.restore(weather_save).ok)
	session.world_clock.game_minutes = 480.0
	session.advance_simulation(18.0)
	assert_false(fire.lit)
	assert_almost_eq(fire.fuel_minutes, 40.0, 0.00001)


func test_build_click_uses_event_position_even_when_system_cursor_is_elsewhere() -> void:
	var session := _start()
	_gather(session, &"coast_wood_01")
	_gather(session, &"coast_stone_01")
	var cell := Vector2i(258, 415)
	var camp: CampControls = session.get_node("%CampControls")
	camp.open(session.supplies.crafting.ingredient_counts(&""))
	camp.get_node("%ChooseFire").pressed.emit()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = (
		session.world_display.position
		+ session.world_display.world_to_display(session.grid.cell_to_world(cell))
	)
	session._unhandled_input(click)
	assert_not_null(session.supplies.active)
	if session.supplies.active != null:
		assert_eq(session.supplies.active.parameters.x, cell.x)
		assert_eq(session.supplies.active.parameters.y, cell.y)


func test_player_collision_radius_cannot_overlap_a_new_footprint_from_adjacent_tile() -> void:
	var session := _start()
	_gather(session, &"coast_wood_01")
	_gather(session, &"coast_stone_01")
	var cell := Vector2i(258, 415)
	session.player.position = session.grid.cell_to_world(cell) + Vector2(9, 0)
	assert_ne(session.grid.world_to_cell(session.player.position), cell)
	assert_eq(session.start_building(&"b_firepit", cell, 0).code, &"player_space")
