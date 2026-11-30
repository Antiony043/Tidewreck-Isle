extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _build(s: GameSession, facing: int) -> StringName:
	for material: StringName in {&"wood": 16, &"rope": 4, &"scrap": 4}:
		var stack := ItemStack.new()
		stack.instance_id = s.supplies.inventory._new_instance_id()
		stack.definition_id = material
		stack.quantity = {&"wood": 16, &"rope": 4, &"scrap": 4}[material]
		assert_true(s.supplies.inventory.add(&"pack", stack).ok)
	var origin := Vector2i(248, 413)
	var area := Rect2i(origin, Vector2i(2, 2))
	s.player.position = s.grid.cell_to_world(PlacementRules.entrance(area, facing))
	var result := s.start_building(&"b_lookout", origin, facing)
	assert_true(result.ok, String(result.code))
	if not result.ok:
		return &""
	s.advance_simulation(45.1)
	return s.buildings.facilities.keys().back()


func test_built_lookout_uses_active_ui_to_survey_and_roundtrip_keeps_only_outlines() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build(s, 0)
	if id == &"":
		return
	var before_records := s.expedition.read_notes.duplicate()
	var before_regions := s.expedition.visited_regions.duplicate()
	var before_explored := s.expedition.explored.duplicate()
	assert_true(s.inspect_target(id).ok)
	assert_true(s._camp.visible)
	assert_same(get_viewport().gui_get_focus_owner(), s._camp.get_node("%ChooseFire"))
	s._camp.get_node("%ChooseFire").pressed.emit()
	assert_true(s._journal.visible)
	assert_true(s._journal.on_map)
	assert_false(s._camp.visible)
	assert_gt(s.expedition.get("surveyed_landmarks").size(), 0)
	assert_eq(s.expedition.read_notes, before_records)
	assert_eq(s.expedition.visited_regions, before_regions)
	assert_eq(s.expedition.explored, before_explored)
	var surveys: Array = s.expedition.get("surveyed_landmarks").duplicate()
	s._journal.dismiss()
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	assert_eq(s.expedition.get("surveyed_landmarks"), surveys)
	assert_true(s.inspect_target(id).ok)
	s._camp.get_node("%ChooseFire").pressed.emit()
	assert_eq(s.expedition.get("surveyed_landmarks"), surveys)
	assert_true(s._journal.visible)
	s._journal.dismiss()
	s.relay.present(&"", &"", true)
	assert_true(s._journal.get_node("%MapLegend").text.contains("□ 远望"), "重开岛图仍要解释保留的远望标记")
	var chart: IslandChart = s._journal.get_node("%Chart")
	await wait_process_frames(2)
	assert_gt(chart.size.x, 16.0)
	assert_gt(chart.size.y, 16.0)
	var marker := s.world_state.entities.get_entity(&"coast_marker_01")
	var hover := InputEventMouseMotion.new()
	hover.position = chart._screen(marker.position / WorldGrid.CELL_SIZE)
	chart._gui_input(hover)
	assert_true(chart.tooltip_text.contains(marker.display_name), "相近地标应提示鼠标最近的一处")
	await get_tree().process_frame


func test_four_facings_block_footprint_keep_door_and_do_not_create_an_invulnerable_player() -> void:
	for facing: int in 4:
		var app := _start()
		var s: GameSession = app.active_session
		var id := _build(s, facing)
		if id == &"":
			return
		var b: BuildingState = s.buildings.facilities[id]
		assert_eq(b.health, 350.0)
		var door := PlacementRules.entrance(Rect2i(b.origin, Vector2i(2, 2)), facing)
		assert_true(s.grid.is_walkable(door))
		assert_false(s.grid.is_walkable(b.origin))
		assert_true(s.inspect_target(id).ok)
		s._camp.get_node("%ChooseFire").pressed.emit()
		s._journal.dismiss()
		var health := s.survival_state.health
		s.injury_service.receive_hit(10.0, false)
		assert_eq(s.survival_state.health, health - 10.0)
		await get_tree().process_frame


func test_action_rechecks_destroyed_target_and_corrupt_survey_does_not_replace_live_session(
) -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build(s, 0)
	if id == &"":
		return
	assert_true(s.inspect_target(id).ok)
	var button: Button = s._camp.get_node("%ChooseFire")
	assert_true(s.buildings.damage(id, 350.0).ok)
	button.pressed.emit()
	assert_false(s._journal.visible)
	assert_eq(s.expedition.get("surveyed_landmarks"), [])
	s._camp.dismiss()
	var snapshot := SessionRestorer.capture(s)
	snapshot.expedition["surveyed_landmarks"] = ["forest_boar_01"]
	assert_true(app.saves.write_slot(1, "quick", snapshot).ok)
	assert_false(app.load_game("quick").ok)
	assert_same(app.active_session, s)
	assert_eq(s.expedition.get("surveyed_landmarks"), [])
	await get_tree().process_frame


func test_dismantle_returns_materials_and_keeps_acquired_map_knowledge() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build(s, 0)
	if id == &"":
		return
	var origin: Vector2i = s.buildings.facilities[id].origin
	assert_true(s.inspect_target(id).ok)
	s._camp.get_node("%ChooseFire").pressed.emit()
	var surveyed: Array = s.expedition.get("surveyed_landmarks").duplicate()
	s._journal.dismiss()
	assert_true(s.inspect_target(id).ok)
	s._maintenance.shortcut.pressed.emit()
	var dismantle: Button = s._maintenance.get_node("Center/Paper/Rows/Dismantle")
	dismantle.pressed.emit()
	assert_null(s.supplies.active, "第一次操作只展示不可逆拆除确认")
	dismantle.pressed.emit()
	assert_not_null(s.supplies.active)
	s.advance_simulation(15.1)
	assert_false(s.buildings.facilities.has(id))
	assert_true(s.grid.is_walkable(origin))
	var counts := s.supplies.crafting.ingredient_counts(&"")
	assert_eq(counts.get(&"wood", 0), 12)
	assert_eq(counts.get(&"rope", 0), 3)
	assert_eq(counts.get(&"scrap", 0), 3)
	assert_eq(s.expedition.get("surveyed_landmarks"), surveyed)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	assert_false(app.active_session.buildings.facilities.has(id))
	assert_eq(app.active_session.expedition.get("surveyed_landmarks"), surveyed)
	await get_tree().process_frame
