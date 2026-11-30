extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const FIELD_RECORDS := {
	&"note_z01_a": &"archive_z01_a",
	&"note_z02_a": &"archive_z02_a",
	&"note_z02_b": &"archive_z02_b",
	&"note_z03_a": &"village_dispatch",
	&"note_z03_b": &"archive_z03_b",
	&"note_z04_a": &"marsh_monitor",
	&"note_z04_b": &"archive_z04_b",
	&"note_z05_a": &"archive_z05_a",
	&"note_z05_b": &"archive_z05_b",
	&"note_z06_a": &"relay_console",
	&"note_z06_b": &"archive_z06_b",
	&"note_z07_a": &"quarry_toolroom",
	&"note_z07_b": &"archive_z07_b",
	&"note_z08_a": &"observation_table",
	&"note_z08_b": &"archive_z08_b"
}


func _read_field_record(s: GameSession, record: StringName) -> bool:
	var source: StringName = FIELD_RECORDS[record]
	var site := s.world_state.entities.get_entity(source)
	assert_not_null(site, String(source))
	if site == null:
		return false
	assert_true(s.grid.is_walkable(s.grid.world_to_cell(site.position)), String(source))
	# Only positioning is a fixture; selection and reading use the normal mouse/F route.
	s.player.position = site.position
	s.player.get_node("Camera2D").force_update_scroll()
	var motion := InputEventMouseMotion.new()
	motion.position = s.world_display.position + s.world_display.world_to_display(site.position)
	s.get_viewport().push_input(motion, true)
	s._process(0.0)
	assert_eq(s.selected_target, source, String(record))
	if s.selected_target != source:
		return false
	var requests := s.interaction.completed_requests
	for pressed: bool in [true, false]:
		var key := InputEventKey.new()
		key.physical_keycode = KEY_F
		key.pressed = pressed
		s.get_viewport().push_input(key, true)
	assert_eq(s.interaction.completed_requests, requests + 1, String(record))
	assert_true(s._journal.visible, String(record))
	assert_eq(s._journal.site, source)
	assert_eq(s._journal.open_note, record)
	assert_string_contains(s._journal.get_node("%Excerpt").text, ExpeditionLog.RECORDS[record][1])
	assert_eq(s.expedition.read_notes.count(record), 1, String(record))
	assert_null(s.supplies.active, "记录不能伪造个人耗时动作")
	return true


func _read_chart(s: GameSession) -> void:
	s.open_inventory()
	var before := s.supplies.inventory.to_snapshot()
	var result := s.use_item(&"start_note_z01_b")
	assert_true(result.ok, String(result.code))
	assert_true(s._journal.visible)
	assert_eq(s._journal.open_note, &"note_z01_b")
	assert_eq(s.expedition.read_notes.count(&"note_z01_b"), 1)
	assert_eq(s.supplies.inventory.to_snapshot(), before, "海图显式阅读不消耗纸张")
	s._journal.dismiss()


func test_all_sixteen_records_have_deliberate_inputs_and_survive_unique_disk_reopening() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	s.player.set_physics_process(false)
	assert_true(s.inspect_target(&"coast_crate_01").ok)
	s.advance_simulation(3.1)
	assert_true(s.transfer_item(&"coast_crate_01", &"start_note_z01_b", 1).ok)
	s.close_inventory()
	assert_eq(s.expedition.story_page_count(), 0, "找到和拿走海图不等于阅读")
	_read_chart(s)
	_read_chart(s)
	print(
		"RECORD_MATRIX ",
		JSON.stringify(
			{
				"id": "note_z01_b",
				"source": "coast_crate_01/start_note_z01_b",
				"phase": "read_repeat",
				"count": s.expedition.read_notes.count(&"note_z01_b")
			}
		)
	)
	var inventory := s.supplies.inventory.to_snapshot()
	for record: StringName in FIELD_RECORDS:
		if not _read_field_record(s, record):
			return
		s._journal.dismiss()
		if not _read_field_record(s, record):
			return
		s._journal.dismiss()
		assert_eq(s.supplies.inventory.to_snapshot(), inventory, String(record))
		print(
			"RECORD_MATRIX ",
			JSON.stringify(
				{
					"id": record,
					"source": FIELD_RECORDS[record],
					"phase": "read_repeat",
					"count": s.expedition.read_notes.count(record)
				}
			)
		)
	assert_eq(s.expedition.story_page_count(), 16)
	assert_true(s.expedition.done(&"s_04"), "封存终端和至少12页真实阅读满足真相条件")
	var notes := s.expedition.read_notes.duplicate()
	assert_true(app.save_game("quick").ok)
	var disk: SaveRepository.ReadResult = app.saves.read_slot(app.profile, "quick")
	assert_true(disk.ok, String(disk.code))
	assert_eq(disk.state.expedition.read.size(), 16)
	s.return_requested.emit()
	await wait_process_frames(2)
	assert_false(is_instance_valid(s))
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, String(loaded.code))
	if not loaded.ok:
		return
	s = app.active_session
	s.set_process(false)
	s.player.set_physics_process(false)
	assert_eq(s.expedition.read_notes, notes)
	assert_eq(s.supplies.inventory.to_snapshot(), inventory)
	_read_chart(s)
	print(
		"RECORD_MATRIX ",
		JSON.stringify(
			{
				"id": "note_z01_b",
				"source": "coast_crate_01/start_note_z01_b",
				"phase": "disk_reread",
				"count": s.expedition.read_notes.count(&"note_z01_b")
			}
		)
	)
	for record: StringName in FIELD_RECORDS:
		if not _read_field_record(s, record):
			return
		s._journal.dismiss()
		assert_eq(s.expedition.read_notes, notes, String(record))
		assert_eq(s.supplies.inventory.to_snapshot(), inventory, String(record))
		print(
			"RECORD_MATRIX ",
			JSON.stringify(
				{
					"id": record,
					"source": FIELD_RECORDS[record],
					"phase": "disk_reread",
					"count": s.expedition.read_notes.count(record)
				}
			)
		)
	assert_eq(s.expedition.story_page_count(), 16)
