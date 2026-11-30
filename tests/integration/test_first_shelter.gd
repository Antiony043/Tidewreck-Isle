extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const SITE := Vector2i(258, 416)


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	app.get_node("MainMenu/%StartButton").pressed.emit()
	var session: Node = app.active_session
	session.set_process(false)
	return session


func _build(session: Node) -> BuildingState:
	for id: StringName in [&"coast_wood_01", &"coast_fiber_01"]:
		session.player.position = session.world_state.entities.get_entity(id).position
		assert_true(session.inspect_target(id).ok)
	session.player.position = session.grid.cell_to_world(SITE + Vector2i.LEFT)
	var started: OperationResult = session.start_building(&"b_lean_to", SITE, 0)
	assert_true(started.ok, "用木 8、纤维 6 建造 2×2 简易棚：" + String(started.code))
	if not started.ok:
		return null
	session.advance_simulation(22.5)
	return session.buildings.facilities.values()[0]


func test_sleep_at_legacy_door_reaches_next_day_with_walkable_shelter_floor() -> void:
	var s := _start()
	var hut := _build(s)
	if hut == null:
		return
	var inv: InventoryService = s.supplies.inventory
	assert_null(inv.get_item(&"pack", &"coast_wood_01"))
	assert_eq(inv.get_item(&"pack", &"coast_fiber_01").quantity, 2)
	for y: int in 2:
		for x: int in 2:
			assert_true(s.grid.is_walkable(SITE + Vector2i(x, y)))
			assert_eq(s.grid.floor_owners[SITE + Vector2i(x, y)], hut.instance_id)
	var door: WorldEntityState = s.world_state.entities.get_entity(hut.instance_id)
	var body: StaticBody2D = s.get_node("WorldViewport/Island/Objects/" + String(hut.instance_id))
	assert_true(body.has_node("Roof"))
	for child: Node in body.get_children():
		assert_false(child is CollisionShape2D, "棚的地板不能生成整块阻挡")
	assert_eq(door.position, s.grid.cell_to_world(SITE + Vector2i(0, 2)))
	var weather := WeatherRules.new()
	weather.clear_weight = 0
	weather.rain_weight = 1
	weather.storm_weight = 0
	s.weather = WeatherSystem.new(2, weather)
	s.world_clock.game_minutes = 1380.0
	s.player.position = door.position
	assert_true(s.inspect_target(hut.instance_id).ok)
	var panel: Control = s.get_node("%CampControls")
	assert_eq(panel.get_node("%Title").text, "简易棚")
	panel.get_node("%ChooseFire").pressed.emit()
	assert_false(panel.visible)
	assert_not_null(s.sleep_controller.action)
	if s.sleep_controller.action == null:
		return
	var satiety: float = s.survival_state.satiety
	var hydration: float = s.survival_state.hydration
	s.advance_simulation(60)
	assert_null(s.sleep_controller.action)
	assert_almost_eq(s.world_clock.game_minutes, 1860.0, 0.001)
	assert_almost_eq(s.survival_state.satiety, satiety - 16.0, 0.001)
	assert_almost_eq(s.survival_state.hydration, hydration - 24.0, 0.001)
	assert_eq(s.survival_state.wetness, 0.0)
	assert_eq(s.survival_state.rest, 100.0)
	assert_eq(s.sleep_controller.time_scale, 1.0)
	s.player.position += Vector2(128, 0)
	assert_eq(s.start_sleep(hut.instance_id).code, &"bed_unavailable")
	assert_false(
		s.current_environment().has("shelter") and s.current_environment().shelter == &"shelter"
	)


func test_sleep_can_be_canceled_and_an_exposed_bed_wakes_in_a_storm() -> void:
	var s := _start()
	var hut := _build(s)
	if hut == null:
		return
	s.player.position = s.world_state.entities.get_entity(hut.instance_id).position
	s.survival_state.hydration = 20.0
	assert_eq(s.start_sleep(hut.instance_id).code, &"needs_food_or_water")
	s.survival_state.hydration = 70
	assert_true(s.start_sleep(hut.instance_id).ok)
	var wake := InputEventAction.new()
	wake.action = &"interact"
	wake.pressed = true
	s._input(wake)
	assert_null(s.sleep_controller.action)
	assert_true(s.start_sleep(hut.instance_id).ok)
	var forecast: Dictionary = s.weather.to_snapshot()
	forecast.plans = [["clear", "clear", "rain", "storm", "clear", "clear"]]
	assert_true(s.weather.restore(forecast).ok)
	s.world_clock.game_minutes = 719.0
	assert_eq(s.weather.weather_at(719.0), &"rain")
	assert_eq(s.weather.weather_at(720.0), &"storm")
	s.advance_simulation(0.125)
	assert_almost_eq(s.world_clock.game_minutes, 720.0, 0.001)
	assert_null(s.sleep_controller.action)
	assert_eq(s.sleep_controller.time_scale, 1.0)
	assert_false(s.start_sleep(hut.instance_id).ok)
