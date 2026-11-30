extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const SITE := &"archive_z08_b"
const RECORD := &"note_z08_b"


func _read_with_f(s: GameSession) -> void:
	var site := s.world_state.entities.get_entity(SITE)
	var camera: Camera2D = s.player.get_node("Camera2D")
	camera.force_update_scroll()
	var motion := InputEventMouseMotion.new()
	motion.position = s.world_display.position + s.world_display.world_to_display(site.position)
	s.get_viewport().push_input(motion, true)
	s._process(0.0)
	assert_eq(s.selected_target, SITE, "鼠标指向防水箱后，正式F入口选择这份记录")
	var requests := s.interaction.completed_requests
	for pressed: bool in [true, false]:
		var key := InputEventKey.new()
		key.physical_keycode = KEY_F
		key.pressed = pressed
		s.get_viewport().push_input(key, true)
	assert_eq(s.interaction.completed_requests, requests + 1)
	assert_true(s._journal.visible)
	assert_eq(s._journal.site, SITE)
	assert_eq(s._journal.open_note, RECORD)
	assert_string_contains(s._journal.get_node("%Excerpt").text, "22:50")
	var records: ItemList = s._journal.get_node("%Records")
	var selected := records.get_selected_items()
	assert_eq(selected.size(), 1)
	if not selected.is_empty():
		assert_eq(records.get_item_text(selected[0]), "航标接线记录")


func test_estuary_record_f_read_repeat_and_disk_reopen_preserve_unique_page_and_inventory() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	var started: OperationResult = app.start_game()
	assert_true(started.ok, String(started.code))
	if not started.ok:
		return
	var s: GameSession = app.active_session
	s.set_process(false)
	var site := s.world_state.entities.get_entity(SITE)
	assert_not_null(site, "搁浅浮台保留实际可交互的防水箱记录")
	if site == null:
		return
	assert_eq(site.kind, &"quest_site")
	assert_true(s.grid.is_walkable(s.grid.world_to_cell(site.position)))
	# Position fixture only: reading, input dispatch and disk persistence use real services.
	s.player.position = site.position
	var inventory := s.supplies.inventory.to_snapshot()
	var pages := s.expedition.story_page_count()
	assert_false(RECORD in s.expedition.read_notes)
	_read_with_f(s)
	assert_eq(s.expedition.story_page_count(), pages + 1)
	assert_eq(s.expedition.read_notes.count(RECORD), 1)
	assert_eq(s.supplies.inventory.to_snapshot(), inventory, "读取不消耗或生成背包物品")
	assert_null(s.supplies.active, "阅读立即完成，不伪造搜索或制作动作")
	s._journal.dismiss()
	var notes := s.expedition.read_notes.duplicate()
	_read_with_f(s)
	assert_eq(s.expedition.read_notes, notes, "再次F阅读不能重复计页")
	assert_eq(s.expedition.story_page_count(), pages + 1)
	assert_eq(s.supplies.inventory.to_snapshot(), inventory)
	s._journal.dismiss()
	var saved: OperationResult = app.save_game("quick")
	assert_true(saved.ok, String(saved.code))
	if not saved.ok:
		return
	var disk: SaveRepository.ReadResult = app.saves.read_slot(app.profile, "quick")
	assert_true(disk.ok, String(disk.code))
	if not disk.ok:
		return
	assert_eq(disk.state.expedition.read.count(String(RECORD)), 1)
	s.return_requested.emit()
	assert_null(app.active_session)
	await wait_process_frames(2)
	assert_false(is_instance_valid(s), "旧会话释放后再从磁盘建立新会话")
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, String(loaded.code))
	if not loaded.ok:
		return
	s = app.active_session
	s.set_process(false)
	assert_eq(s.expedition.read_notes, notes)
	assert_eq(s.expedition.story_page_count(), pages + 1)
	assert_eq(s.supplies.inventory.to_snapshot(), inventory)
	assert_eq(s.player.position, site.position)
	_read_with_f(s)
	assert_eq(s.expedition.read_notes, notes, "新会话重新阅读也不能重复计页")
	assert_eq(s.expedition.story_page_count(), pages + 1)
	assert_eq(s.supplies.inventory.to_snapshot(), inventory)
	s._journal.dismiss()
