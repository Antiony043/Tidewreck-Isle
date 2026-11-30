extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _visit(s: Node, id: StringName) -> void:
	s.player.position = s.world_state.entities.get_entity(id).position
	assert_true(s.inspect_target(id).ok)


func _camp() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	app.get_node("MainMenu/%StartButton").pressed.emit()
	var s: Node = app.active_session
	s.set_process(false)
	for id: StringName in [&"coast_wood_01", &"coast_fiber_01", &"coast_stone_01"]:
		_visit(s, id)
	s.open_crafting()
	assert_true(s.start_crafting(&"r_drill").ok)
	s.advance_simulation(9)
	assert_true(s.start_building(&"b_firepit", Vector2i(258, 415), 0).ok)
	s.advance_simulation(7.5)
	return s


func _drill(inv: InventoryService) -> ItemStack:
	for stack: ItemStack in inv.get_inventory(&"pack").stacks:
		if stack.definition_id == &"drill":
			return stack
	return null


func test_dry_drill_from_coast_fuels_fire_and_wears_only_on_success() -> void:
	var s := _camp()
	var fire: BuildingState = s.buildings.facilities.values()[0]
	_visit(s, fire.instance_id)
	var panel: Node = s.get_node("%CampControls")
	var button := panel.get_node_or_null("%Drill")
	assert_not_null(button, "篝火提供钻木取火操作")
	if button == null:
		return
	var inv: InventoryService = s.supplies.inventory
	var drill := _drill(inv)
	assert_not_null(drill)
	assert_null(inv.get_item(&"pack", &"start_match"))
	button.pressed.emit()
	assert_false(panel.visible)
	assert_eq(inv.available_quantity(&"pack", drill.instance_id), 0)
	assert_eq(inv.get_item(&"pack", &"coast_wood_01").quantity, 2)
	s.advance_simulation(6)
	assert_false(fire.lit)
	s.player.position += Vector2.RIGHT
	s.advance_simulation(0.1)
	assert_null(s.supplies.active)
	assert_eq(inv.available_quantity(&"pack", &"coast_wood_01"), 2)
	assert_eq(_drill(inv).durability, 30.0)
	_visit(s, fire.instance_id)
	button.pressed.emit()
	s.advance_simulation(14.9)
	assert_false(fire.lit)
	s.advance_simulation(0.1)
	assert_true(fire.lit)
	assert_almost_eq(fire.fuel_minutes, 60.0, 0.00001)
	assert_eq(_drill(inv).durability, 29.0)
	assert_eq(inv.get_item(&"pack", &"coast_wood_01").quantity, 1)
	s.advance_simulation(1.5)
	assert_eq(_drill(inv).durability, 29.0)
	assert_almost_eq(fire.fuel_minutes, 59.0, 0.00001)


func test_rain_arrival_interrupts_drilling_and_unused_fuel_can_be_relit() -> void:
	var s := _camp()
	var fire: BuildingState = s.buildings.facilities.values()[0]
	_visit(s, fire.instance_id)
	var button: Button = s._camp.get_node_or_null("%Drill")
	assert_not_null(button, "露天取火检查篝火所在地天气")
	if button == null:
		return
	var inv: InventoryService = s.supplies.inventory
	var forecast: Dictionary = s.weather.to_snapshot()
	forecast.plans = [["clear", "clear", "clear", "rain", "clear", "clear"]]
	assert_true(s.weather.restore(forecast).ok)
	s.world_clock.game_minutes = 718.0
	button.pressed.emit()
	s.advance_simulation(3.0)
	assert_null(s.supplies.active)
	assert_false(fire.lit)
	assert_eq(_drill(inv).durability, 30.0)
	assert_eq(inv.available_quantity(&"pack", &"coast_wood_01"), 2)
	_visit(s, fire.instance_id)
	button.pressed.emit()
	assert_true(s.get_node("%CampControls").visible)
	assert_string_contains(s.get_node("%CampControls/%Stock").text, "雨")
	assert_null(s.supplies.active)
	s.world_clock.game_minutes = 970.0
	fire.fuel_minutes = 24.0
	assert_true(inv.remove(&"pack", &"coast_wood_01", 2).ok)
	button.pressed.emit()
	s.advance_simulation(15.0)
	assert_true(fire.lit)
	assert_almost_eq(fire.fuel_minutes, 24.0, 0.00001)
	assert_eq(_drill(inv).durability, 29.0)


func test_exhausted_old_residual_shows_and_pays_firewood_for_relighting() -> void:
	var s := _camp()
	var fire: BuildingState = s.buildings.facilities.values()[0]
	fire.fuel_minutes = 2.3408119886880735e-10
	_visit(s, fire.instance_id)
	var panel: Control = s.get_node("%CampControls")
	assert_string_contains(panel.get_node("%Drill").text, "木料 × 1")
	assert_string_contains(panel.get_node("%ChooseFire").text, "木料 × 1")
	panel.get_node("%Drill").pressed.emit()
	s.advance_simulation(15.1)
	assert_true(fire.lit)
	assert_gt(fire.fuel_minutes, 59.0)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"coast_wood_01").quantity, 1)
	assert_eq(_drill(s.supplies.inventory).durability, 29.0)
