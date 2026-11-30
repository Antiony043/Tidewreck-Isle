extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func test_build_barrel_from_coastal_materials() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var plan := s.definitions.get_definition(&"b_rain_barrel") as BuildingDefinition
	assert_not_null(plan, "营地菜单需要可放置的集雨桶")
	if plan == null:
		return
	for id: StringName in [&"coast_wood_01", &"coast_fiber_01"]:
		s.player.position = s.world_state.entities.get_entity(id).position
		assert_true(s.inspect_target(id).ok)
	s.open_crafting()
	assert_true(s.start_crafting(&"r_rope").ok)
	s.advance_simulation(6.1)
	s.player.position = s.grid.cell_to_world(Vector2i(250, 414))
	assert_true(s.start_building(&"b_rain_barrel", Vector2i(250, 413), 0).ok)
	s.advance_simulation(22.6)
	assert_eq(s.buildings.facilities.size(), 1)
	if s.buildings.facilities.is_empty():
		return
	var facility: BuildingState = s.buildings.facilities.values()[0]
	var id := facility.instance_id
	var art: Sprite2D = s._island.get_node("Objects/" + String(id) + "/Visual")
	assert_eq(art.frame, 0, "新集雨桶应为空")
	assert_not_null(facility.barrel)
	if facility.barrel == null:
		return
	s.weather._plans[0][2] = "rain"
	s.advance_simulation(90)
	assert_almost_eq(facility.barrel.water_l, 2.0, 0.00001)
	assert_eq(art.frame, 1, "第一场雨应让世界里的桶出现水面")
	assert_true(s.inspect_target(id).ok)
	s.advance_simulation(90)
	assert_almost_eq(facility.barrel.water_l, 2.0, 0.00001, "开桶面板暂停世界")
	assert_true(
		facility.barrel.draw(&"start_canteen", 0.25, s.supplies.inventory, s.supplies.liquids).ok
	)
	assert_almost_eq(facility.barrel.water_l, 1.75, 0.00001)
	s._camp.dismiss()
	s.open_inventory()
	var before_water := s.survival_state.hydration
	assert_true(s.use_item(&"start_canteen").ok)
	s.advance_simulation(1.6)
	assert_gt(s.survival_state.hydration, before_water + 24)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	facility = s.buildings.facilities[id]
	art = s._island.get_node("Objects/" + String(id) + "/Visual")
	assert_eq(art.frame, 1, "载入后应立即显示实际水量状态")
	assert_almost_eq(facility.barrel.water_l, 1.75 + 1.6 / 45.0, 0.00001)
	# Prepare an empty barrel through its actual transfer and vessel-emptying transactions.
	while facility.barrel.water_l >= 0.25:
		assert_true(s.supplies.liquids.empty(&"start_canteen", true).ok)
		assert_true(
			(
				facility
				. barrel
				. draw(&"start_canteen", 0.25, s.supplies.inventory, s.supplies.liquids)
				. ok
			)
		)
	# Rain leaves fractional water; exact quarter-litre draws need a visible way to empty it.
	assert_false(facility.barrel.switch_mode().ok)
	assert_true(facility.barrel.empty(true).ok)
	assert_eq(art.frame, 0)
	assert_true(facility.barrel.switch_mode().ok)
	assert_eq(art.frame, 2, "空晒盐桶应能与空集雨桶区分")
	assert_true(s.supplies.liquids.empty(&"start_canteen", true).ok)
	for i: int in 2:
		assert_true(s.supplies.liquids.fill(&"start_canteen", &"sea_water", 1.0).ok)
		assert_true(facility.barrel.pour(&"start_canteen", 1.0, s.supplies.locks).ok)
		assert_eq(art.frame, 3)
	s.weather._plans[0][2] = "clear"
	s.advance_simulation(270.0)
	assert_almost_eq(facility.barrel.sunny_minutes, 180.0, 0.00001)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	facility = s.buildings.facilities[id]
	art = s._island.get_node("Objects/" + String(id) + "/Visual")
	assert_eq(art.frame, 3)
	s.advance_simulation(269.9)
	assert_false(facility.barrel.salt_ready)
	s.advance_simulation(0.1)
	assert_true(facility.barrel.salt_ready)
	assert_eq(art.frame, 4, "六个晴昼小时后显示可收取结晶")
	assert_true(facility.barrel.collect_salt(s.supplies.inventory).ok)
	assert_eq(art.frame, 2)
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"salt"], 4)
	assert_false(facility.barrel.collect_salt(s.supplies.inventory).ok)
	assert_true(facility.barrel.switch_mode().ok)
	var prior := SessionRestorer.capture(s)
	var broken := prior.duplicate(true)
	broken.facilities[0].barrel.water_l = 21.0
	assert_true(app.saves.write_slot(1, "manual_2", broken).ok)
	assert_false(app.load_game("manual_2").ok)
	assert_same(app.active_session, s)
	assert_eq(SessionRestorer.capture(s), prior, "坏桶存档不可替换当前岛屿")
	await get_tree().process_frame


func test_salt_stops_at_sunset_and_restarts_after_sunrise() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var facility := BuildingState.new()
	facility.instance_id = &"daylight_barrel"
	facility.definition_id = &"b_rain_barrel"
	facility.origin = Vector2i(250, 413)
	facility.health = 180
	facility.barrel = RainBarrel.new()
	facility.barrel.salt_mode = true
	facility.barrel.water_l = 2
	s.buildings.facilities[facility.instance_id] = facility
	s.weather._plans[0][4] = "clear"
	s.weather._plans[0][5] = "clear"
	s.world_clock.game_minutes = 1139.5
	s.advance_simulation(1.5)
	assert_almost_eq(facility.barrel.sunny_minutes, 0.5, 0.00001)
	s.world_clock.game_minutes = 359.5
	s.weather._plans[0][1] = "clear"
	s.advance_simulation(1.5)
	assert_almost_eq(facility.barrel.sunny_minutes, 1.0, 0.00001)
	facility.health = 0
	s.advance_simulation(90)
	assert_almost_eq(facility.barrel.sunny_minutes, 1.0, 0.00001)
	await get_tree().process_frame
