extends "res://addons/gut/test.gd"

const PANEL := preload("res://scenes/ui/expedition_panel.tscn")
const LAYOUT := preload("res://data/world/island_layout.tres")
var _panel: ExpeditionPanel
var _log: ExpeditionLog


func before_each() -> void:
	_log = ExpeditionLog.new()
	_log.explored[Vector2i(16, 26)] = true
	_panel = autofree(PANEL.instantiate())
	_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_panel.size = Vector2(1280, 720)
	_panel.get_node("%Chart").grid = WorldGrid.new()
	assert_true(_panel.get_node("%Chart").grid.initialize(LAYOUT).ok)
	add_child(_panel)


func test_map_toolbar_and_selection_do_not_reveal_unknown_chart_or_change_progress() -> void:
	assert_true(_panel.has_node("%FocusPlayer"), "地图需要可发现的定位和缩放控件")
	if not _panel.has_node("%FocusPlayer"):
		return
	var before := _log.to_snapshot()
	_panel.present(_log, LAYOUT, Vector2i(256, 416), [], &"", &"", true)
	await wait_process_frames(3)
	assert_true(_panel.get_node("%Overview").disabled, "未读海图时不能显示全岛轮廓")
	_panel.get_node("%ZoomIn").pressed.emit()
	assert_gt(_panel.get_node("%Chart").zoom, 1.0)
	_panel.get_node("%FocusPlayer").pressed.emit()
	assert_eq(_panel.get_node("%Chart").shift, Vector2.ZERO)
	_panel.get_node("%Chart").selection_changed.emit({"description": "营地\n已建立的个人营地"})
	assert_string_contains(_panel.get_node("%MapSelection").text, "营地")
	assert_eq(_log.to_snapshot(), before)


func test_map_journal_and_recall_remain_reachable_at_three_resolutions_and_largest_text() -> void:
	assert_true(_panel.has_method("apply_preferences"), "日记与地图需要实际消费UI和文字大小")
	if not _panel.has_method("apply_preferences"):
		return
	_log.read_note(&"note_z01_b")
	_log.read_note(&"note_z06_a")
	for resolution: Vector2 in [Vector2(1280, 720), Vector2(1920, 1080), Vector2(2560, 1440)]:
		_panel.size = resolution
		_panel.apply_preferences({"ui_scale": 1.5, "text_scale": 1.4})
		_panel.present(_log, LAYOUT, Vector2i(256, 416), [], &"", &"", true)
		await wait_process_frames(4)
		for name: String in ["CloseBook", "FocusPlayer", "ZoomIn", "Overview", "MapTab", "Recall"]:
			var control: Control = _panel.get_node("%" + name)
			assert_true(_panel.get_global_rect().encloses(control.get_global_rect()), name)
		assert_gte(_panel.get_node("%Chart").size.y, 240.0)
		_panel.get_node("%Recall").pressed.emit()
		assert_false(_panel.on_map)
		assert_string_contains(_panel.get_node("%Excerpt").text, "调查船")
		assert_eq(
			_panel.get_node("%RecordScroll").horizontal_scroll_mode,
			ScrollContainer.SCROLL_MODE_DISABLED
		)


func test_frequency_and_timetable_controls_can_scroll_without_horizontal_overflow_in_large_text(
) -> void:
	_panel.apply_preferences({"ui_scale": 1.5, "text_scale": 1.4})
	_log.read_note(&"note_z04_a")
	_panel.present(_log, LAYOUT, Vector2i(116, 224), [], &"marsh_monitor", &"note_z04_a", false)
	await wait_process_frames(4)
	var right: Control = _panel.get_node("%Right")
	var tune: Control = _panel.get_node("%Tune")
	assert_lte(tune.get_global_rect().end.x, right.get_global_rect().end.x)
	assert_true(_panel.has_node("%TimetableScroll"), "接应表长文和预约按钮需要滚动区")
	if not _panel.has_node("%TimetableScroll"):
		return
	_log.read_note(&"bay_ready")
	_panel.show_timetable()
	_panel.show_windows([1440, 2880], true)
	await wait_process_frames(3)
	assert_lte(
		_panel.get_node("%ReserveWindow").get_global_rect().end.x, _panel.get_global_rect().end.x
	)
	assert_lte(_panel.get_node("%Timetable").get_combined_minimum_size().x, _panel.size.x)
