extends "res://addons/gut/test.gd"

const CHART := preload("res://src/ui/island_chart.gd")
const LAYOUT := preload("res://data/world/island_layout.tres")
const THEME := preload("res://assets/ui/game_theme.tres")
var _chart: IslandChart
var _log: ExpeditionLog


func before_each() -> void:
	_log = ExpeditionLog.new()
	_log.explored[Vector2i(16, 26)] = true
	_chart = autofree(CHART.new())
	_chart.theme = THEME
	_chart.layout = LAYOUT
	_chart.logbook = _log
	_chart.grid = WorldGrid.new()
	assert_true(_chart.grid.initialize(LAYOUT).ok)
	_chart.size = Vector2(860, 510)
	_chart.player_cell = Vector2i(256, 416)
	add_child(_chart)


func test_open_view_centres_player_and_wheel_keeps_map_cell_beneath_pointer() -> void:
	assert_true(_chart.has_method("focus_player"), "地图应有玩家居中和可用的开图比例")
	if not _chart.has_method("focus_player"):
		return
	_chart.open_view()
	assert_eq(_chart.cell_at(_chart.size / 2.0), Vector2(_chart.player_cell))
	assert_gte(_chart._scale() * 16.0, 170.0, "开局已探块不应只是全图中的小斑点")
	var point := Vector2(200, 210)
	var before: Vector2 = _chart.cell_at(point)
	_chart.zoom_at(1.3, point)
	assert_almost_eq(_chart.cell_at(point).distance_to(before), 0.0, 0.0001)
	var marker := InputEventMouseButton.new()
	marker.position = point
	marker.button_index = MOUSE_BUTTON_RIGHT
	marker.pressed = true
	_chart._gui_input(marker)
	assert_eq(_log.pin, Vector2i(before.floor()))
	_chart.focus_player()
	assert_eq(_chart.shift, Vector2.ZERO)
	assert_eq(_chart.zoom, 1.0)


func test_marker_knowledge_never_infers_unvisited_buildings_or_other_resources() -> void:
	assert_true(_chart.has_method("map_markers"), "地图知识层需要可检查的统一标识入口")
	if not _chart.has_method("map_markers"):
		return
	_chart.focus_player()
	var before := _log.to_snapshot()
	var markers: Array = _chart.map_markers()
	assert_false(markers.any(func(row: Dictionary) -> bool: return row.kind == &"building"))
	assert_false(markers.any(func(row: Dictionary) -> bool: return row.id == &"relay_console"))
	_log.visited_pois.append(&"poi_z03_01")
	_log.surveyed_landmarks.append(&"relay_console")
	markers = _chart.map_markers()
	var building_known := false
	for row: Dictionary in markers:
		building_known = building_known or row.id == &"poi_z03_01" and row.kind == &"building"
	assert_true(building_known)
	var relay: Array = markers.filter(
		func(row: Dictionary) -> bool: return row.id == &"relay_console"
	)
	assert_eq(relay.size(), 1)
	assert_eq(relay[0].kind, &"survey")
	assert_string_contains(relay[0].description, "远望")
	_log.visited_pois.clear()
	_log.surveyed_landmarks.clear()
	assert_eq(_log.to_snapshot(), before, "浏览地图不改变探索或任务知识")


func test_sulfur_mine_is_visible_only_after_exploration_and_collection_filter() -> void:
	var id := &"ridge_ore_05"
	assert_false(_chart.map_markers().any(func(row: Dictionary) -> bool: return row.id == id))
	_chart.show_food = true
	assert_false(_chart.map_markers().any(func(row: Dictionary) -> bool: return row.id == id))
	_log.explored[Vector2i(17, 14)] = true
	var mines := _chart.map_markers().filter(func(row: Dictionary) -> bool: return row.id == id)
	assert_eq(mines.size(), 1)
	if mines.is_empty():
		return
	assert_eq(mines[0].kind, &"sulfur")
	assert_string_contains(mines[0].title, "硫质")
	_chart.show_food = false
	assert_false(_chart.map_markers().any(func(row: Dictionary) -> bool: return row.id == id))


func test_dense_annotations_do_not_overlap_and_cluster_tooltip_keeps_names() -> void:
	assert_true(_chart.has_method("annotations"), "地图标签需要统一避让而不是直接逐层叠写")
	if not _chart.has_method("annotations"):
		return
	for point: Dictionary in LAYOUT.points_of_interest:
		_log.visited_pois.append(StringName(point.id))
		_log.explored[Vector2i(point.position / WorldGrid.CELL_SIZE / 16.0)] = true
	_chart.player_cell = Vector2i(359, 341)
	var enlarged: Theme = THEME.duplicate()
	enlarged.default_font_size = 50
	_chart.theme = enlarged
	_chart.camps = [Vector2i(357, 341), Vector2i(361, 343), Vector2i(362, 343)]
	_chart.focus_player()
	_chart.zoom_at(0.5, _chart.size / 2)
	var notes: Dictionary = _chart.annotations()
	for first: int in notes.labels.size():
		var a: Rect2 = notes.labels[first].rect
		assert_true(Rect2(Vector2.ZERO, _chart.size).encloses(a))
		for second: int in range(first + 1, notes.labels.size()):
			assert_false(a.intersects(notes.labels[second].rect), "密集渔村标签不应重叠")
	var clusters: Array = notes.markers.filter(
		func(row: Dictionary) -> bool: return row.members.size() > 1
	)
	assert_false(clusters.is_empty())
	var names_kept := false
	for row: Dictionary in clusters:
		names_kept = names_kept or row.description.contains("诊所") or row.description.contains("营地")
	assert_true(names_kept)
	assert_true(notes.labels.any(func(row: Dictionary) -> bool: return row.id == &"player"))
