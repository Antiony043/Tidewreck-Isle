extends "res://addons/gut/test.gd"


func test_progress_preserves_original_duration_after_save_and_load() -> void:
	var action := PersonalActionState.new(&"search", &"player_1", &"crate", 2.0)
	action.advance(1.5, 1.0)
	var saved := action.to_snapshot()
	assert_true(saved.has("total_duration"), "正式动作保存总时长，界面不自行累计业务时间")
	if not saved.has("total_duration"):
		return
	var loaded := PersonalActionState.new()
	assert_true(loaded.restore(saved).ok)
	assert_eq(loaded.total_duration, 2.0)
	assert_eq(loaded.remaining_duration, 1.0)
	assert_almost_eq(loaded.progress_ratio(), 0.5, 0.001)
	loaded.advance(1.5, 1.0)
	assert_eq(loaded.progress_ratio(), 1.0)
	assert_false(loaded.settled, "进度达到100%也不私自结算")


func test_legacy_action_without_total_keeps_remaining_time() -> void:
	var action := PersonalActionState.new(&"drink", &"player_1", &"", 1.0)
	var old := action.to_snapshot()
	old.erase("total_duration")
	old.remaining_duration = 0.5
	var loaded := PersonalActionState.new()
	assert_true(loaded.restore(old).ok)
	assert_eq(loaded.remaining_duration, 0.5)
	assert_true(loaded.has_method("progress_ratio"))


func test_invalid_total_rejects_before_mutating_live_action() -> void:
	var action := PersonalActionState.new(&"search", &"player_1", &"crate", 2.0)
	var before := action.to_snapshot()
	for value: Variant in [-1, INF, "2", 1]:
		var bad := before.duplicate(true)
		bad.total_duration = value
		assert_false(action.restore(bad).ok)
		assert_eq(action.to_snapshot(), before)
