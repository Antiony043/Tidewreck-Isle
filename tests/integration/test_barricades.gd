extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _stock(s: GameSession, costs: Dictionary) -> void:
	for material: StringName in costs:
		var stack := ItemStack.new()
		stack.instance_id = s.supplies.inventory._new_instance_id()
		stack.definition_id = material
		stack.quantity = costs[material]
		assert_true(s.supplies.inventory.add(&"pack", stack).ok)


func _build(s: GameSession, facing := 0, origin := Vector2i(248, 413)) -> StringName:
	_stock(s, {&"wood": 10, &"rope": 2, &"scrap": 2})
	var definition: BuildingDefinition = s.definitions.get_definition(&"b_barricade")
	var area := PlacementRules.footprint(definition, origin, facing)
	s.player.position = s.grid.cell_to_world(PlacementRules.entrance(area, facing))
	var result := s.start_building(&"b_barricade", origin, facing)
	assert_true(result.ok, String(result.code))
	if not result.ok:
		return &""
	s.advance_simulation(22.6)
	return s.buildings.facilities.keys().back()


func _watch(s: GameSession) -> BuildingState:
	for id: StringName in [
		&"note_z06_a", &"note_z04_a", &"note_z07_a", &"radio_reply", &"bay_survey"
	]:
		s.expedition.read_note(id)
	s.expedition.frequency_known = true
	s.expedition.repaired = true
	_stock(s, {&"wood": 12, &"stone": 8, &"scrap": 4})
	var site := Vector2i(403, 247)
	s.player.position = s.grid.cell_to_world(site + Vector2i(1, 2))
	assert_true(s.start_building(&"b_signal_brazier", site, 0).ok)
	s.advance_simulation(30.1)
	var fire: BuildingState = s.buildings.facilities.values().back()
	s.world_clock.game_minutes = 480.0
	s.weather._plans = [
		["clear", "clear", "clear", "rain", "clear", "clear"],
		["clear", "clear", "clear", "rain", "clear", "clear"],
		["clear", "clear", "rain", "clear", "clear", "clear"],
		["clear", "clear", "clear", "rain", "clear", "clear"]
	]
	assert_true(s.expedition.rescue.reserve(1800, 480, s.weather).ok)
	s.world_clock.game_minutes = 1800.0
	s.expedition.rescue.advance(1800)
	_stock(s, {&"wood": 8, &"resin": 2})
	s.player.position = s.world_state.entities.get_entity(fire.instance_id).position
	assert_true(s.inspect_target(fire.instance_id).ok)
	s._camp.get_node("%SignalFire").pressed.emit()
	assert_eq(s.expedition.rescue.status, &"signaling")
	s.player.position = s.world_state.entities.get_entity(&"rescue_buoy").position - Vector2(640, 0)
	s.advance_simulation(60.01)
	assert_eq(s.bay.raiders.size(), 2)
	return fire


func test_four_facings_build_block_and_restore_the_live_geometry_cache() -> void:
	for facing: int in 4:
		var app := _start()
		var s: GameSession = app.active_session
		var id := _build(s, facing)
		if id == &"":
			return
		var facility: BuildingState = s.buildings.facilities[id]
		var definition: BuildingDefinition = s.definitions.get_definition(&"b_barricade")
		var area := PlacementRules.footprint(definition, facility.origin, facing)
		assert_eq(facility.health, 350.0)
		assert_false(s.grid.is_walkable(area.position))
		assert_true(s.grid.is_walkable(PlacementRules.entrance(area, facing)))
		assert_true(s.bay._barricades.has(id))
		var geometry: Rect2 = s.bay._barricades[id]
		assert_eq(geometry.size, Vector2(area.size * 16))
		assert_true(app.save_game("quick").ok)
		assert_true(app.load_game("quick").ok)
		s = app.active_session
		s.set_process(false)
		assert_eq(s.bay._barricades[id], geometry, "恢复安装信号必须重建活拒马缓存")
		assert_true(s.buildings.damage(id, 350.0).ok)
		assert_false(s.bay._barricades.has(id))
		assert_true(s.grid.is_walkable(area.position))
		await get_tree().process_frame


func test_patrol_windup_roundtrip_breaks_barricade_once_and_continues_toward_fire() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build(s, 0, Vector2i(402, 243))
	if id == &"":
		return
	var fire := _watch(s)
	assert_true(s.buildings.damage(id, 336.0).ok)
	var enemy: BayRaider = s.bay.raiders[0]
	enemy.position = s.grid.cell_to_world(Vector2i(402, 242))
	enemy._path.clear()
	enemy._path_age = 0.0
	s.bay.raiders[1].hide()
	s.advance_simulation(0.1)
	assert_eq(s.buildings.facilities[id].health, 14.0, "前摇开始不结算伤害")
	assert_eq(enemy.get("strike_barricade"), id)
	assert_gt(enemy.windup, 0.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	enemy = s.bay.raiders[0]
	assert_eq(enemy.get("strike_barricade"), id)
	assert_true(enemy.barricades.has(id))
	s.advance_simulation(1.0)
	assert_eq(s.buildings.facilities[id].health, 0.0)
	assert_eq(s.buildings.facilities[fire.instance_id].health, 300.0, "拒马攻击不能串成火盆伤害")
	assert_false(s.bay._barricades.has(id))
	assert_true(s.grid.is_walkable(Vector2i(402, 243)))
	assert_true(s.grid.ruins.has(Vector2i(402, 243)))
	assert_eq(enemy.health, 65.0, "拒马不提供接触反伤")
	s.advance_simulation(1.0)
	assert_gt(enemy.position.y, 244 * 16.0, "拒马损毁后继续接近原目标")
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	assert_false(s.bay._barricades.has(id), "残骸恢复不得重建实心拒马")
	assert_eq(s.buildings.facilities[id].health, 0.0)
	await get_tree().process_frame


func test_old_v19_attack_without_barricade_field_keeps_fire_target() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var fire := _watch(s)
	var door := s.world_state.entities.get_entity(fire.instance_id).position
	var enemy: BayRaider = s.bay.raiders[0]
	enemy.position = door - Vector2(16, 0)
	enemy.windup = 0.4
	enemy.aimed_at_player = false
	enemy.strike_at = door
	s.bay.raiders[1].hide()
	var before := SessionRestorer.capture(s)
	for row: Dictionary in before.signal_fire.raiders:
		row.erase("barricade")
	assert_true(app.saves.write_slot(1, "quick", before).ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	assert_eq(s.bay.raiders[0].get("strike_barricade"), &"")
	s.advance_simulation(0.5)
	assert_eq(s.buildings.facilities[fire.instance_id].health, 286.0)
	await get_tree().process_frame


func test_invalid_barricade_windup_does_not_replace_current_session() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	_watch(s)
	var baseline := SessionRestorer.capture(s)
	for invalid: Dictionary in [
		{"barricade": 123, "windup": 0.4, "player": false},
		{"barricade": "facility_missing", "windup": 0.0, "player": false},
		{"barricade": "facility_missing", "windup": 0.4, "player": true}
	]:
		var data := baseline.duplicate(true)
		data.signal_fire.raiders[0].merge(invalid, true)
		assert_true(app.saves.write_slot(1, "quick", data).ok)
		assert_false(app.load_game("quick").ok)
		assert_same(app.active_session, s)
	await get_tree().process_frame
