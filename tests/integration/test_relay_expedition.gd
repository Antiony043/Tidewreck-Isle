extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const LEGACY_WORLD := preload("res://tests/fixtures/legacy_world.gd")


func test_bag_chart_is_read_deliberately_then_saved_without_consumption() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	assert_true(s.inspect_target(&"coast_crate_01").ok)
	s.advance_simulation(3.0)
	var note := &"start_note_z01_b"
	assert_true(s.transfer_item(&"coast_crate_01", note, 1).ok)
	var journal: Control = s.get_node_or_null("%Journal")
	assert_not_null(journal, "游戏内可查看日记及海图")
	if journal == null:
		return
	assert_false(s.get("expedition").done(&"m_01"))
	assert_true(s.use_item(note).ok)
	assert_true(journal.visible)
	assert_true(s.is_input_blocked())
	assert_true(s.get("expedition").done(&"m_01"))
	assert_not_null(s.supplies.inventory.get_item(&"pack", note))
	assert_true(app.save_game("quick").ok)
	var read: OperationResult = app.load_game("quick")
	assert_true(read.ok, String(read.code))
	assert_true(app.active_session.expedition.done(&"m_01"))
	assert_false(app.active_session.expedition.done(&"m_02"))
	await get_tree().process_frame


func test_station_can_be_found_before_chart_and_evidence_can_precede_station() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var relay := s.world_state.entities.get_entity(&"relay_console")
	assert_not_null(relay, "岛上有可检查的中继站")
	if relay == null:
		return
	assert_eq(s.inspect_target(relay.instance_id).code, &"out_of_range")
	var tools := s.world_state.entities.get_entity(&"quarry_toolroom")
	s.player.position = tools.position
	assert_true(s.inspect_target(tools.instance_id).ok)
	assert_true(s.get("expedition").done(&"m_03"))
	s.get_node("%Journal").dismiss()
	s.player.position = relay.position + Vector2(32, 0)
	s._process(0)
	assert_true(s.get("expedition").done(&"m_01"))
	assert_false(s.get("expedition").done(&"m_02"))
	s.player.position = relay.position
	assert_true(s.inspect_target(relay.instance_id).ok)
	assert_true(s.get("expedition").done(&"m_02"))
	assert_true(s.get("expedition").done(&"m_03"))
	assert_false(s.get("expedition").read_notes.has(&"note_z01_b"))


func test_wetland_dials_require_field_time_and_save_the_working_frequency() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var hut := s.world_state.entities.get_entity(&"marsh_monitor")
	s.player.position = hut.position
	assert_true(s.inspect_target(hut.instance_id).ok)
	var panel: ExpeditionPanel = s.get_node("%Journal")
	assert_true(panel.get_node("%Dials").visible)
	assert_string_contains(panel.get_node("%Excerpt").text, "第 3 档")
	panel.get_node("%Tune").pressed.emit()
	var until := s.expedition.retry_at
	assert_eq(until, s.played_seconds + 15.0)
	panel.get_node("%DialA").select(1)
	panel.get_node("%DialC").select(2)
	s.advance_simulation(16.0)
	panel.get_node("%Tune").pressed.emit()
	assert_false(s.expedition.frequency_known, "暂停时继电器不冷却")
	assert_eq(s.expedition.retry_at, until, "重复试错不延长冷却")
	panel.dismiss()
	s.advance_simulation(15.1)
	assert_true(s.inspect_target(hut.instance_id).ok)
	panel.get_node("%DialA").select(1)
	panel.get_node("%DialC").select(2)
	panel.get_node("%Tune").pressed.emit()
	assert_true(s.expedition.done(&"m_04"))
	assert_false(panel.get_node("%Dials").visible)
	s.expedition.pin = Vector2i(300, 220)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	assert_true(app.active_session.expedition.done(&"m_04"))
	assert_eq(app.active_session.expedition.pin, Vector2i(300, 220))
	await get_tree().process_frame


func test_previous_release_adds_sites_without_replacing_pack_and_v2_requires_journal() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	assert_true(s.inspect_target(&"coast_crate_01").ok)
	s.advance_simulation(3.0)
	assert_true(s.transfer_item(&"coast_crate_01", &"start_note_z01_b", 1).ok)
	var legacy := SessionRestorer.capture(s)
	legacy.erase("expedition")
	legacy.world.entities = legacy.world.entities.filter(
		func(e: Dictionary) -> bool:
			return (
				e.kind != "quest_site"
				and e.id not in ["ridge_loose_stone", "estuary_shellfish"]
				and not String(e.id).begins_with("forest_berry_")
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
	var new_caches := ["ranger_cache", "fishing_spares", "estuary_spares", "charcoal_shed"]
	legacy.world.entities = legacy.world.entities.filter(
		func(e: Dictionary) -> bool: return e.id not in new_caches
	)
	legacy.supplies.inventory.inventories = legacy.supplies.inventory.inventories.filter(
		func(i: Dictionary) -> bool: return i.container_id not in new_caches
	)
	LEGACY_WORLD.remove_medical_caches(legacy)
	LEGACY_WORLD.remove_post_v19_world_content(legacy)
	assert_true(app.saves.write_slot(1, "manual_1", legacy).ok)
	assert_false(app.load_game("manual_1").ok, "当前格式缺少日记须拒绝")
	assert_same(app.active_session, s)
	var path: String = app.saves.slot_path(1, "manual_1")
	var envelope: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var header: Dictionary = JSON.parse_string(envelope.body)
	header.content_version = 1
	var body := JSON.stringify(header, "", true, true)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"body": body, "sha256": body.sha256_text()}))
	file.close()
	var read: OperationResult = app.load_game("manual_1")
	assert_true(read.ok, String(read.code))
	if not read.ok:
		return
	s = app.active_session
	assert_false(s.expedition.done(&"m_01"))
	assert_not_null(s.supplies.inventory.get_item(&"pack", &"start_note_z01_b"))
	for id: StringName in ExpeditionLog.SITE_NOTES:
		assert_not_null(s.world_state.entities.get_entity(id))
	s.open_inventory()
	assert_true(s.use_item(&"start_note_z01_b").ok)
	assert_true(s.expedition.done(&"m_01"))
	assert_true(app.save_game("manual_1").ok)
	assert_eq(app.saves.read_slot(1, "manual_1").content_version, SaveRepository.CONTENT_VERSION)
	assert_eq(app.saves.read_slot(1, "manual_1", true).content_version, 1)
	await get_tree().process_frame


func test_village_record_and_map_are_available_without_a_chart() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var house := s.world_state.entities.get_entity(&"village_dispatch")
	s.player.position = house.position
	s._process(0)
	assert_true(s.inspect_target(house.instance_id).ok)
	assert_true(s.expedition.done(&"m_01"))
	assert_false(s.expedition.done(&"m_02"))
	var book: ExpeditionPanel = s.get_node("%Journal")
	book.get_node("%MapTab").pressed.emit()
	assert_true(book.on_map)
	var clock_before := s.world_clock.game_minutes
	s.advance_simulation(20)
	assert_eq(s.world_clock.game_minutes, clock_before)
	assert_false(s.expedition.explored.is_empty())
	assert_false(&"note_z01_b" in s.expedition.read_notes)
	book.dismiss()
	assert_false(s.is_input_blocked())


func test_chart_marker_zoom_drag_and_invalid_record_preserve_current_session() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s._process(0)
	var action := InputEventAction.new()
	action.action = &"island_map"
	action.pressed = true
	s._input(action)
	var book: ExpeditionPanel = s.get_node("%Journal")
	assert_true(book.on_map)
	await get_tree().process_frame
	var chart: IslandChart = book.get_node("%Chart")
	var pointer := InputEventMouseButton.new()
	pointer.position = chart.size / 2
	pointer.button_index = MOUSE_BUTTON_RIGHT
	pointer.pressed = true
	chart._gui_input(pointer)
	assert_eq(s.expedition.pin, s.grid.world_to_cell(s.player.position))
	pointer.button_index = MOUSE_BUTTON_WHEEL_UP
	chart._gui_input(pointer)
	assert_gt(chart.zoom, 1.0)
	var drag := InputEventMouseMotion.new()
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	drag.relative = Vector2(32, -8)
	chart._gui_input(drag)
	assert_eq(chart.shift, Vector2(32, -8))
	pointer.position += drag.relative
	pointer.button_index = MOUSE_BUTTON_RIGHT
	chart._gui_input(pointer)
	assert_eq(s.expedition.pin, Vector2i(-1, -1))
	var broken := SessionRestorer.capture(s)
	broken.expedition.read = ["note_z06_a"]
	assert_true(app.saves.write_slot(1, "manual_1", broken).ok)
	assert_eq(app.load_game("manual_1").code, &"invalid_expedition")
	assert_same(app.active_session, s)
