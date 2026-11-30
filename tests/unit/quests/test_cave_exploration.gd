extends "res://addons/gut/test.gd"

const LAYOUT: IslandLayout = preload("res://data/world/island_layout.tres")


func test_new_snapshot_has_separate_cave_knowledge_and_missing_field_is_rejected() -> void:
	var book := ExpeditionLog.new()
	var snapshot := book.to_snapshot()
	assert_true(snapshot.get("caves") is Dictionary, "洞图知识有独立的保存字段")
	snapshot.erase("caves")
	assert_false(ExpeditionLog.new().restore(snapshot, LAYOUT).ok, "新格式不能静默丢失洞图")


func test_restore_preserves_surface_sea_marker_and_local_cave_map() -> void:
	var book := ExpeditionLog.new()
	book.pin = Vector2i(24, 64)
	book.explored[Vector2i(16, 26)] = true
	var snapshot := book.to_snapshot()
	snapshot["caves"] = {"cave_resonance": {"explored": [[8, 48], [9, 48]], "pin": [9, 48]}}
	var restored := ExpeditionLog.new()
	assert_true(restored.restore(snapshot, LAYOUT).ok)
	assert_eq(restored.pin, book.pin, "原海上标记仍属于地表，不改归洞内")
	assert_eq(restored.to_snapshot().get("caves"), snapshot.caves)


func test_restore_rejects_unknown_cave_and_nonfloor_or_duplicate_exploration() -> void:
	for cave_data: Dictionary in [
		{"unknown_cave": {"explored": [], "pin": [-1, -1]}},
		{"cave_resonance": {"explored": [[0, 0]], "pin": [-1, -1]}},
		{"cave_resonance": {"explored": [[8, 48], [8, 48]], "pin": [-1, -1]}},
		{"cave_resonance": {"explored": [[8, 48]], "pin": [81, 48]}}
	]:
		var book := ExpeditionLog.new()
		var snapshot := book.to_snapshot()
		snapshot["caves"] = cave_data
		assert_false(book.restore(snapshot, LAYOUT).ok, "拒绝不属于真实洞域的地图知识")


func test_cave_observation_uses_three_metre_los_and_keeps_surface_knowledge() -> void:
	var book := ExpeditionLog.new()
	book.layout = LAYOUT
	book.pin = Vector2i(24, 64)
	book.explored[Vector2i(16, 26)] = true
	var surface := book.explored.duplicate()
	var grid := WorldGrid.new()
	assert_true(grid.initialize(LAYOUT).ok)
	var position := grid.cell_to_world(Vector2i(29, 64))
	book.observe_cave(position, grid)
	var known: Dictionary = book.cave_explored[&"cave_resonance"]
	assert_true(known.has(Vector2i(13, 48)), "脚下格被探明")
	assert_true(known.has(Vector2i(13, 47)), "可见前路被探明")
	assert_false(known.has(Vector2i(15, 46)), "三米内被岩角挡住的通道仍未知")
	assert_false(known.has(Vector2i(70, 14)), "另一出口不提前揭露")
	for local: Vector2i in known:
		var center := grid.cell_to_world(local + Vector2i(16, 16))
		assert_lte(position.distance_to(center), 48.0)
		assert_true(grid.has_line_of_sight(position, center))
	assert_false(book.observe(Vector2i(29, 64), position, Vector2.ZERO, LAYOUT))
	assert_eq(book.explored, surface)
	assert_eq(book.pin, Vector2i(24, 64))
	assert_true(book.visited_regions.is_empty())
