extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func test_bay_record_keeps_long_task_text_in_its_column_and_full_excerpt_visible() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var session: GameSession = app.active_session
	session.set_process(false)
	session.theme = load("res://assets/ui/game_theme.tres")
	for note: StringName in [
		&"note_z01_b",
		&"bp_repair",
		&"note_z04_a",
		&"note_z07_a",
		&"note_z08_a",
		&"note_z06_a",
		&"radio_reply"
	]:
		session.expedition.read_note(note)
	session.expedition.frequency_known = true
	session.expedition.battery_made = true
	session.expedition.repaired = true
	session.player.position = session.grid.cell_to_world(Vector2i(410, 249))
	session.relay.inspect_site(&"rescue_buoy")
	for frame: int in 5:
		await get_tree().process_frame
	var book := session._journal
	var left: Control = book.get_node("%Left")
	var right: Control = book.get_node("%Right")
	var tasks: Label = book.get_node("%Tasks")
	var records: ItemList = book.get_node("%Records")
	var excerpt: Label = book.get_node("%Excerpt")
	assert_true(book.visible)
	assert_string_contains(tasks.text, "搜集十二份并读取封存终端")
	assert_lte(left.get_combined_minimum_size().x, 320.0)
	assert_lte(left.size.x, 320.0)
	assert_lte(tasks.size.x, left.size.x)
	assert_gte(right.size.x, 360.0)
	assert_true(records.is_visible_in_tree())
	assert_eq(records.item_count, 8)
	assert_true(excerpt.is_visible_in_tree())
	assert_eq(excerpt.text, ExpeditionLog.RECORDS[&"bay_survey"][1])
	assert_lte(excerpt.get_global_rect().end.x, right.get_global_rect().end.x + 1.0)
	assert_lte(excerpt.get_global_rect().end.y, right.get_global_rect().end.y + 1.0)


func test_small_chart_layout_skips_annotation_bounds_until_size_is_usable() -> void:
	var chart := IslandChart.new()
	chart.size = Vector2(8, 8)
	chart.logbook = ExpeditionLog.new()
	chart.layout = IslandLayout.new()
	var notes := chart.annotations()
	assert_true(notes.markers.is_empty())
	assert_true(notes.labels.is_empty())
	chart.free()
