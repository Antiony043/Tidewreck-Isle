extends "res://addons/gut/test.gd"


func _context() -> Dictionary:
	return {
		"bed_available": true,
		"bed_id": "bed_1",
		"alert_enemy_within_24m": false,
		"enemy_within_16m": false,
		"injured": false,
		"storm_intrusion": false
	}


func test_sleep_requires_real_bed_and_start_conditions() -> void:
	var state := SurvivalState.new()
	var rest := SleepController.new(RestService.new(state))
	assert_eq(rest.start_sleep(&"", {}).code, &"bed_unavailable")
	state.satiety = 20.0
	assert_eq(rest.start_sleep(&"bed_1", _context()).code, &"needs_food_or_water")
	state.satiety = 21.0
	var unsafe: Dictionary = _context()
	unsafe.alert_enemy_within_24m = true
	assert_eq(rest.start_sleep(&"bed_1", unsafe).code, &"enemy_alert")
	assert_true(rest.start_sleep(&"bed_1", _context()).ok)
	assert_eq(rest.time_scale, 12.0)


func test_sleep_restore_checks_continuation_without_reapplying_start_thresholds() -> void:
	var state := SurvivalState.new()
	var rest := SleepController.new(RestService.new(state))
	assert_true(rest.start_sleep(&"bed_1", _context()).ok)
	if rest.action == null:
		return
	rest.advance(7.5, 60.0)
	var snapshot: Dictionary = rest.action.to_snapshot()
	state.satiety = 10.0
	state.hydration = 10.0
	var restored := SleepController.new(RestService.new(state))
	assert_true(restored.restore_sleep(JSON.parse_string(JSON.stringify(snapshot)), _context()).ok)
	assert_eq(restored.time_scale, 12.0)
	if restored.action != null:
		assert_eq(restored.action.action_id, rest.action.action_id)
		assert_eq(restored.action.remaining_duration, 420.0)
	var unsafe: Dictionary = _context()
	unsafe.enemy_within_16m = true
	restored.check_continuation(unsafe)
	assert_eq(restored.time_scale, 1.0)
	assert_null(restored.action)


func test_restore_with_lost_bed_wakes_without_replaying_elapsed_sleep() -> void:
	var state := SurvivalState.new()
	var rest := SleepController.new(RestService.new(state))
	rest.start_sleep(&"bed_1", _context())
	if rest.action == null:
		fail_test("有效床位上下文应开始睡眠")
		return
	var snapshot: Dictionary = rest.action.to_snapshot()
	var before: Dictionary = state.to_snapshot()
	assert_true(rest.restore_sleep(snapshot, {}).ok)
	assert_null(rest.action)
	assert_eq(rest.time_scale, 1.0)
	assert_eq(state.to_snapshot(), before)


func test_restored_tiny_positive_sleep_tail_finishes_without_advancing_clock_or_body() -> void:
	var state := SurvivalState.new()
	var original := SleepController.new(RestService.new(state))
	assert_true(original.start_sleep(&"bed_1", _context()).ok)
	var snapshot := original.action.to_snapshot()
	# Actual native JSON continuation reached this tail at game minute1037.5222222220098.
	snapshot.remaining_duration = 0.00000000001580247
	var restored := SleepController.new(RestService.new(state))
	assert_true(restored.restore_sleep(snapshot, _context()).ok)
	var before := state.to_snapshot()
	restored.advance(0.0, 0.0)
	assert_null(
		restored.action, "tiny tail must settle before GameSession limits the next clock step"
	)
	assert_eq(restored.time_scale, 1.0)
	assert_eq(state.to_snapshot(), before, "settling a timer must not reapply survival effects")
