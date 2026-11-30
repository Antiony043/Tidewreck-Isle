extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const LEGACY_WORLD := preload("res://tests/fixtures/legacy_world.gd")


func _docked(s: GameSession) -> void:
	for id: StringName in [
		&"note_z06_a", &"note_z07_a", &"note_z04_a", &"radio_reply", &"bay_survey", &"bay_ready"
	]:
		s.expedition.read_note(id)
	s.expedition.frequency_known = true
	s.expedition.repaired = true
	s.weather._plans = [
		["clear", "clear", "clear", "rain", "clear", "clear"],
		["clear", "clear", "clear", "rain", "clear", "clear"],
		["clear", "clear", "clear", "rain", "clear", "clear"]
	]
	s.world_clock.game_minutes = 480
	assert_true(s.expedition.rescue.reserve(1800, 480, s.weather).ok)
	s.world_clock.game_minutes = 1920
	s._wildlife.camp_events.advance_to(1920, false)
	s.expedition.rescue.status = &"arrived"
	s.bay.departure = 1980
	s.player.position = s.world_state.entities.get_entity(&"rescue_buoy").position
	assert_true(s.inspect_target(&"rescue_buoy").ok)


func test_sailing_requires_three_seconds_and_leaves_a_restartable_island() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	_docked(s)
	var board := s.get_node_or_null("%CampControls/%Board") as Button
	assert_not_null(board, "浮标必须有实际登艇入口")
	if board == null:
		return
	assert_true(board.is_visible_in_tree())
	board.pressed.emit()
	s.advance_simulation(1)
	s.player.position += Vector2(2, 0)
	s.advance_simulation(2.1)
	assert_false(app.saves.read_slot(1, "departure").ok)
	assert_true(s.inspect_target(&"rescue_buoy").ok)
	board.pressed.emit()
	s.advance_simulation(1.4)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.advance_simulation(1.5)
	assert_false(app.saves.read_slot(1, "departure").ok)
	var island := s.world_id
	s.advance_simulation(0.11)
	var file: OperationResult = app.saves.read_slot(1, "departure")
	assert_true(file.ok, "确认登艇才生成并保留离岛前槽")
	if not file.ok:
		return
	assert_eq(file.state.world_id, island)
	assert_eq(file.state.active, "")
	assert_eq(file.state.rescue.status, "arrived")
	assert_true(app.get_node("Ending").is_visible_in_tree())
	assert_string_contains(app.get_node("Ending/%Title").text, "求救信息")
	assert_false(app.save_game("quick").ok)
	app.get_node("Ending/%Menu").pressed.emit()
	assert_true(app._menu.get_node("%ReturnIsland").is_visible_in_tree())
	var again: Node = autofree(APP.instantiate())
	again.saves.directory = app.saves.directory
	add_child(again)
	var back: Button = again._menu.get_node("%ReturnIsland")
	assert_true(back.is_visible_in_tree())
	again._menu.get_node("%Profile").item_selected.emit(1)
	assert_false(back.is_visible_in_tree())
	again._menu.get_node("%Profile").item_selected.emit(0)
	back.pressed.emit()
	assert_eq(again.active_session.world_id, island)
	assert_eq(
		again.active_session.player.position,
		s.grid.cell_to_world(Vector2i(410, 248)) + Vector2(2, 0)
	)
	assert_null(again.active_session.supplies.active)
	await get_tree().process_frame


func test_waiting_staying_and_missing_the_boat_are_distinct() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	_docked(s)
	var stay := s.get_node_or_null("%CampControls/%Stay") as Button
	assert_not_null(stay)
	if stay == null:
		return
	s.get_node("%CampControls/%Back").pressed.emit()
	assert_eq(s.expedition.rescue.status, &"arrived")
	assert_true(s.inspect_target(&"rescue_buoy").ok)
	stay.pressed.emit()
	assert_false(s.get_node("%CampControls").visible)
	assert_eq(s.expedition.rescue.status, &"departed")
	assert_eq(s.expedition.rescue.to_snapshot().get("stayed"), 1)
	assert_false(app.saves.read_slot(1, "departure").ok)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	assert_eq(s.expedition.rescue.to_snapshot().get("stayed"), 1)
	assert_true(s.expedition.rescue.reserve(3240, s.world_clock.game_minutes, s.weather).ok)
	await get_tree().process_frame


func test_truth_needs_twelve_distinct_story_pages_and_the_vault_terminal() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	_docked(s)
	var board := s.get_node_or_null("%CampControls/%Board") as Button
	assert_not_null(board)
	if board == null:
		return
	s._camp.dismiss()
	var ids := [
		&"archive_z01_a",
		&"archive_z02_a",
		&"archive_z02_b",
		&"village_dispatch",
		&"archive_z03_b",
		&"archive_z04_b",
		&"archive_z05_a",
		&"archive_z05_b",
		&"archive_z06_b"
	]
	for id: StringName in ids:
		var site := s.world_state.entities.get_entity(id)
		assert_not_null(site)
		if site == null:
			return
		s.player.position = site.position
		assert_true(s.grid.is_walkable(s.grid.world_to_cell(site.position)))
		assert_true(s.inspect_target(id).ok)
		s._journal.dismiss()
	assert_false(s.expedition.done(&"s_04"), "十二份手记但没到过封存库")
	var terminal := s.world_state.entities.get_entity(&"archive_z07_b")
	s.player.position = terminal.position
	assert_true(s.inspect_target(terminal.instance_id).ok)
	assert_true(s.expedition.done(&"s_04"))
	s._journal.dismiss()
	s.player.position = s.world_state.entities.get_entity(&"rescue_buoy").position
	assert_true(s.inspect_target(&"rescue_buoy").ok)
	board.pressed.emit()
	s.advance_simulation(3.01)
	assert_string_contains(app.get_node("Ending/%Title").text, "完整监测记录")
	await get_tree().process_frame


func test_disk_failure_keeps_player_at_buoy_and_allows_a_retry() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	_docked(s)
	var temp_path: String = app.saves.slot_path(1, "departure") + ".tmp"
	assert_true(app.save_game("quick").ok)
	assert_eq(DirAccess.make_dir_absolute(temp_path), OK)
	s.get_node("%CampControls/%Board").pressed.emit()
	s.advance_simulation(3.01)
	assert_null(app.get_node_or_null("Ending"))
	assert_false(s._closing)
	assert_eq(s.expedition.rescue.status, &"arrived")
	assert_string_contains(s._message.text, "写入失败")
	assert_eq(DirAccess.remove_absolute(temp_path), OK)
	assert_true(s.inspect_target(&"rescue_buoy").ok)
	s.get_node("%CampControls/%Board").pressed.emit()
	s.advance_simulation(3.01)
	assert_true(app.saves.read_slot(1, "departure").ok)
	await get_tree().process_frame


func test_v6_map_adds_ten_reachable_sites_and_counts_only_read_story_pages() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var data := SessionRestorer.capture(s)
	data.expedition.erase("regions")
	data.rescue.erase("stayed")
	data.world.entities = data.world.entities.filter(
		func(e: Dictionary) -> bool:
			return (
				e.id != "ranger_cache"
				and not String(e.id).begins_with("archive_z")
				and not String(e.id).begins_with("forest_grass_")
				and not String(e.id).begins_with("forest_herb_")
				and e.id != "water_treatment_rack"
				and not String(e.id).begins_with("ridge_ore_")
				and not String(e.id).begins_with("quarry_ore_")
				and not String(e.id).begins_with("drift_")
				and e.kind != "fish_anchor"
				and e.id not in ["charcoal_toolboard", "east_dock_box"]
			)
	)
	data.supplies.inventory.inventories = data.supplies.inventory.inventories.filter(
		func(i: Dictionary) -> bool: return i.container_id != "ranger_cache"
	)
	LEGACY_WORLD.remove_medical_caches(data)
	assert_true(SessionRestorer.restore(s, data, 6).ok)
	var archive_count := 0
	for site: WorldEntityState in s.world_state.entities.get_all():
		if not String(site.instance_id).begins_with("archive_z"):
			continue
		archive_count += 1
		assert_true(s.grid.is_walkable(s.grid.world_to_cell(site.position)), site.display_name)
	assert_eq(archive_count, 10)
	for id: StringName in [
		&"note_z07_b",
		&"note_z01_a",
		&"note_z01_b",
		&"note_z02_a",
		&"note_z02_b",
		&"note_z03_a",
		&"note_z03_b",
		&"note_z04_a",
		&"note_z04_b",
		&"note_z05_a",
		&"note_z05_b",
		&"bp_repair",
		&"bay_survey"
	]:
		s.expedition.read_note(id)
	s.expedition.read_note(&"note_z07_b")
	s.expedition.discover(&"note_z06_b")
	assert_eq(s.expedition.story_page_count(), 11)
	assert_false(s.expedition.done(&"s_04"))
	s.expedition.read_note(&"note_z06_b")
	assert_true(s.expedition.done(&"s_04"))
	await get_tree().process_frame


func test_last_three_seconds_before_the_boat_leaves_settle_at_the_exact_instant() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	_docked(s)
	s.world_clock.game_minutes = 1920.3
	s.bay.departure = 1922.31
	s.get_node("%CampControls/%Board").pressed.emit()
	s.advance_simulation(4.0)
	var file: SaveRepository.ReadResult = app.saves.read_slot(1, "departure")
	assert_true(file.ok, "开始时来得及登艇，较长模拟步也应按时上船")
	if file.ok:
		assert_almost_eq(float(file.state.minutes), 1922.3, 0.00001)
	await get_tree().process_frame
