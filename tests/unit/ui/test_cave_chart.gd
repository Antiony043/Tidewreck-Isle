extends "res://addons/gut/test.gd"

const LAYOUT: IslandLayout = preload("res://data/world/island_layout.tres")
const THEME: Theme = preload("res://assets/ui/game_theme.tres")
var _chart: IslandChart
var _book: ExpeditionLog


func before_each() -> void:
	_book = ExpeditionLog.new()
	_book.pin = Vector2i(24, 64)
	_book.visited_pois.append(&"poi_z03_01")
	_book.explored[Vector2i(16, 26)] = true
	var snapshot := _book.to_snapshot()
	snapshot["caves"] = {
		"cave_resonance": {"explored": [[8, 48], [9, 48]], "pin": [9, 48]},
		"cave_tidal": {"explored": [[8, 13]], "pin": [-1, -1]}
	}
	assert_true(_book.restore(snapshot, LAYOUT).ok)
	_chart = autofree(IslandChart.new())
	_chart.theme = THEME
	_chart.layout = LAYOUT
	_chart.logbook = _book
	_chart.grid = WorldGrid.new()
	assert_true(_chart.grid.initialize(LAYOUT).ok)
	_chart.size = Vector2(860, 510)
	_chart.player_cell = Vector2i(24, 64)
	_chart.camps = [Vector2i(256, 418)]
	add_child(_chart)


func test_cave_markers_show_only_own_player_marker_and_explored_exit() -> void:
	_chart.open_view()
	var rows := _chart.map_markers()
	assert_false(rows.any(func(row: Dictionary) -> bool: return row.kind == &"camp"))
	assert_false(rows.any(func(row: Dictionary) -> bool: return row.kind == &"building"))
	assert_true(
		rows.any(func(row: Dictionary) -> bool: return row.id == &"cave_resonance_quarry_exit")
	)
	assert_false(
		rows.any(func(row: Dictionary) -> bool: return row.id == &"cave_tidal_observation_exit")
	)
	var player: Dictionary = rows.filter(func(row: Dictionary) -> bool: return row.id == &"player")[0]
	assert_string_contains(player.description, "8 东 / 48 南")


func test_cave_marking_does_not_overwrite_original_surface_sea_marker() -> void:
	_chart.open_view()
	var marker := InputEventMouseButton.new()
	marker.position = _chart._screen(Vector2(25, 64))
	marker.button_index = MOUSE_BUTTON_RIGHT
	marker.pressed = true
	_chart._gui_input(marker)
	assert_eq(_book.pin, Vector2i(24, 64))
	var caves: Dictionary = _book.to_snapshot().get("caves", {})
	assert_true(caves.has("cave_resonance"))


func test_switching_maps_keeps_cave_marks_separate_and_recentres_view() -> void:
	_chart.open_view()
	_chart.player_cell = Vector2i(424, 445)
	_chart.open_view()
	assert_eq(_chart.view_center, Vector2(424, 445))
	var rows := _chart.map_markers()
	assert_false(rows.any(func(row: Dictionary) -> bool: return row.id == &"pin"))
	assert_true(
		rows.any(func(row: Dictionary) -> bool: return row.id == &"cave_tidal_observation_exit")
	)
	_chart.player_cell = Vector2i(256, 416)
	_chart.open_view()
	rows = _chart.map_markers()
	var marker: Dictionary = rows.filter(func(row: Dictionary) -> bool: return row.id == &"pin")[0]
	assert_eq(marker.cell, Vector2(24, 64), "旧海上标记仍显示在地表图")
	assert_false(rows.any(func(row: Dictionary) -> bool: return row.kind == &"exit"))


func test_surface_chart_never_paints_cave_pocket_even_if_old_block_was_marked() -> void:
	var block := Vector2i(1, 4)
	_book.explored[block] = true
	_chart.player_cell = Vector2i(256, 416)
	_chart.open_view()
	await wait_process_frames(3)
	assert_true(_chart.surveyed_tiles.has(block))
	if _chart.surveyed_tiles.has(block):
		var tile := _chart.surveyed_tiles[block].get_image()
		assert_eq(tile.get_pixel(8, 0), IslandChart.SEA, "承载洞图的角落保持原海面")


func test_cave_panel_uses_local_coordinates_and_toolbar_fits_largest_text() -> void:
	var panel: ExpeditionPanel = autofree(
		preload("res://scenes/ui/expedition_panel.tscn").instantiate()
	)
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.size = Vector2(1280, 720)
	panel.get_node("%Chart").grid = _chart.grid
	add_child(panel)
	panel.apply_preferences({"ui_scale": 1.5, "text_scale": 1.4})
	panel.present(_book, LAYOUT, Vector2i(424, 445), [Vector2i(256, 418)], &"", &"", true)
	await wait_process_frames(4)
	assert_string_contains(panel.get_node("%BookTitle").text, "潮声洞道")
	assert_string_contains(panel.get_node("%MapPosition").text, "8 东 / 13 南")
	assert_false(panel.get_node("%Overview").disabled, "未读海图也可看本洞已探图")
	assert_false(panel.get_node("%FoodSites").visible)
	for control_name: String in ["CloseBook", "FocusPlayer", "Overview", "MapTab", "Recall"]:
		var control: Control = panel.get_node("%" + control_name)
		assert_true(panel.get_global_rect().encloses(control.get_global_rect()), control_name)
