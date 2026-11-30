extends "res://addons/gut/test.gd"


func _layout() -> IslandLayout:
	var layout := IslandLayout.new()
	layout.entities = [
		{"id": "edge_site", "kind": "quest_site", "position": Vector2(640, 0), "name": "边缘屋 · 记录"},
		{"id": "near_marker", "kind": "landmark", "position": Vector2(20, 10), "name": "路标"},
		{"id": "outside_site", "kind": "quest_site", "position": Vector2(640.01, 0), "name": "远处屋"},
		{"id": "near_berry", "kind": "gather", "position": Vector2(10, 0), "name": "浆果"},
		{"id": "near_enemy", "kind": "boar", "position": Vector2(10, 0), "name": "野猪"}
	]
	return layout


func test_survey_has_exact_range_and_never_grants_actual_exploration_or_records() -> void:
	var book := ExpeditionLog.new()
	var before := book.to_snapshot()
	assert_eq(book.call("survey_landmarks", Vector2.ZERO, _layout()), 2)
	assert_eq(book.get("surveyed_landmarks"), [&"edge_site", &"near_marker"])
	assert_eq(book.explored, {})
	assert_eq(book.visited_regions, [])
	assert_eq(book.discovered, [])
	assert_eq(book.read_notes, [])
	assert_false(book.tower_seen)
	assert_eq(book.to_snapshot().read, before.read)
	assert_eq(book.call("survey_landmarks", Vector2.ZERO, _layout()), 0)


func test_survey_restores_separately_and_missing_legacy_field_is_empty() -> void:
	var book := ExpeditionLog.new()
	book.call("survey_landmarks", Vector2.ZERO, _layout())
	var restored := ExpeditionLog.new()
	assert_true(restored.restore(book.to_snapshot(), _layout()).ok)
	assert_eq(restored.get("surveyed_landmarks"), [&"edge_site", &"near_marker"])
	var legacy := book.to_snapshot()
	legacy.erase("surveyed_landmarks")
	assert_true(restored.restore(legacy, _layout()).ok)
	assert_eq(restored.get("surveyed_landmarks"), [])


func test_invalid_survey_values_are_rejected_before_changing_the_current_log() -> void:
	var book := ExpeditionLog.new()
	book.call("survey_landmarks", Vector2.ZERO, _layout())
	var before := book.to_snapshot()
	for value: Variant in [
		null, {}, 1, ["missing"], ["near_berry"], ["near_enemy"], [1], ["edge_site", "edge_site"]
	]:
		var snapshot := before.duplicate(true)
		snapshot["surveyed_landmarks"] = value
		assert_false(book.restore(snapshot, _layout()).ok, str(value))
		assert_eq(book.to_snapshot(), before)
