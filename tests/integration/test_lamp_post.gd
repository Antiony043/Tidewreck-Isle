extends "res://addons/gut/test.gd"


func _start() -> Node:
	var app: Node = autofree(preload("res://tests/fixtures/isolated_app.gd").instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _stock(s: GameSession, item: StringName, amount: int) -> void:
	var stack := ItemStack.new()
	stack.instance_id = s.supplies.inventory._new_instance_id()
	stack.definition_id = item
	stack.quantity = amount
	assert_true(s.supplies.inventory.add(&"pack", stack).ok)


func _build(s: GameSession) -> StringName:
	var plan: BuildingDefinition = s.definitions.get_definition(&"b_lamp_post")
	assert_not_null(plan, "灯架须接入正式目录与建造入口")
	if plan == null:
		return &""
	assert_eq(plan.materials, {&"wood": 4, &"scrap": 2, &"copper_wire": 1})
	assert_eq(plan.duration_game_minutes, 10.0)
	assert_eq(plan.footprint, Vector2i.ONE)
	assert_eq(plan.max_health, 180.0)
	for item: StringName in plan.materials:
		_stock(s, item, plan.materials[item])
	s.player.position = s.grid.cell_to_world(Vector2i(250, 414))
	assert_true(s.start_building(&"b_lamp_post", Vector2i(250, 413), 0).ok)
	s.advance_simulation(15.1)
	return s.buildings.facilities.keys().back()


func test_lighting_switch_remaining_fuel_and_roundtrip_use_real_controls() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build(s)
	if id == &"":
		return
	_stock(s, &"charcoal", 2)
	var lamp: BuildingState = s.buildings.facilities[id]
	assert_true(s.inspect_target(id).ok)
	assert_false(s._camp.get_node("%Kitchen").visible)
	assert_false(s._camp.get_node("%Drill").visible)
	assert_string_contains(s._camp.get_node("%Stock").text, "12")
	s._camp.get_node("%ChooseFire").pressed.emit()
	assert_true(lamp.lit)
	assert_eq(lamp.fuel_minutes, 360.0)
	assert_true(s.bay._lamps.has(id))
	assert_false(s.facilities.near_fire(s.grid.cell_to_world(lamp.origin)), "灯架不充当取暖篝火")
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"charcoal"], 1)
	assert_true(s._camp.visible, "开关后保留面板，并显示结算结果")
	assert_string_contains(s._camp.get_node("%ChooseFire").text, "关灯")
	s.advance_simulation(30.0)
	assert_eq(lamp.fuel_minutes, 360.0, "面板暂停世界，不暗中扣燃料")
	s._camp.dismiss()
	s.advance_simulation(30.0)
	assert_almost_eq(lamp.fuel_minutes, 340.0, 0.001)
	assert_true(s.inspect_target(id).ok)
	s._camp.get_node("%ChooseFire").pressed.emit()
	assert_false(lamp.lit)
	assert_false(s.bay._lamps.has(id))
	s._camp.dismiss()
	s.advance_simulation(20.0)
	assert_almost_eq(lamp.fuel_minutes, 340.0, 0.001)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	lamp = s.buildings.facilities[id]
	assert_false(lamp.lit)
	assert_almost_eq(lamp.fuel_minutes, 340.0, 0.001)
	s.player.position = s.grid.cell_to_world(Vector2i(250, 414))
	assert_true(s.inspect_target(id).ok)
	s._camp.get_node("%ChooseFire").pressed.emit()
	assert_true(lamp.lit)
	assert_almost_eq(lamp.fuel_minutes, 340.0, 0.001)
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"charcoal"], 1)
	var glow: PointLight2D = s._island.get_node("Objects/" + String(id) + "/Firelight")
	assert_true(glow.enabled)
	assert_eq(glow.texture.get_width() * glow.texture_scale / 2.0, 12.0 * WorldGrid.CELL_SIZE)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	assert_true(app.active_session.buildings.facilities[id].lit)
	assert_true(app.active_session.bay._lamps.has(id))
	await get_tree().process_frame


func test_missing_fuel_storm_ruins_and_charcoal_conservation() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build(s)
	if id == &"":
		return
	var lamp: BuildingState = s.buildings.facilities[id]
	assert_true(s.inspect_target(id).ok)
	s._camp.get_node("%ChooseFire").pressed.emit()
	assert_false(lamp.lit)
	assert_eq(lamp.fuel_minutes, 0.0)
	assert_string_contains(s._camp.get_node("%Stock").text, "木炭")
	_stock(s, &"charcoal", 1)
	s._camp.get_node("%ChooseFire").pressed.emit()
	assert_true(lamp.lit)
	assert_false(s.supplies.crafting.ingredient_counts(&"").has(&"charcoal"))
	s.facilities.advance(1.0, 9.0)
	assert_false(lamp.lit)
	assert_eq(lamp.fuel_minutes, 359.0)
	assert_false(s.bay._lamps.has(id), "天气熄灯后感知列表同步失效")
	assert_eq(s.buildings.contents.items(lamp), [], "燃过的木炭不能换回整炭或木料")
	s.buildings.damage(id, 180.0)
	assert_false(s.bay._lamps.has(id))
	assert_false(lamp.lit)
	assert_eq(lamp.fuel_minutes, 359.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	lamp = s.buildings.facilities[id]
	assert_eq(lamp.health, 0.0)
	assert_eq(lamp.fuel_minutes, 359.0)
	assert_false(s.buildings.contents.discard_remainders(lamp, false).ok)
	assert_true(s.buildings.contents.discard_remainders(lamp, true).ok)
	assert_eq(lamp.fuel_minutes, 0.0)
	assert_true(s.buildings.contents.is_empty(lamp))
	await get_tree().process_frame


func test_whole_unused_charcoal_is_recoverable_and_invalid_fuel_keeps_current_game() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build(s)
	if id == &"":
		return
	_stock(s, &"charcoal", 1)
	var lamp: BuildingState = s.buildings.facilities[id]
	assert_true(s.facilities.switch_lamp(lamp, -1.0).ok)
	assert_true(s.facilities.switch_lamp(lamp, -1.0).ok)
	var rows := s.buildings.contents.items(lamp)
	assert_eq(rows.size(), 1)
	assert_eq(rows[0].definition, &"charcoal")
	assert_eq(rows[0].available, 1)
	assert_true(s.buildings.contents.recover(lamp, &"lamp_fuel", &"", &"", 1).ok)
	assert_eq(lamp.fuel_minutes, 0.0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"charcoal"], 1)
	assert_eq(s.facilities.switch_lamp(lamp, 10.0).code, &"exposed_storm")
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"charcoal"], 1)
	var snapshot := SessionRestorer.capture(s)
	for invalid: Dictionary in [{"fuel": 361.0, "lit": false}, {"fuel": 0.0, "lit": true}]:
		var bad := snapshot.duplicate(true)
		bad.facilities[0].fuel = invalid.fuel
		bad.facilities[0].lit = invalid.lit
		assert_true(app.saves.write_slot(1, "quick", bad).ok)
		assert_false(app.load_game("quick").ok)
		assert_same(app.active_session, s)
		assert_eq(s.buildings.facilities[id].fuel_minutes, 0.0)
	await get_tree().process_frame
