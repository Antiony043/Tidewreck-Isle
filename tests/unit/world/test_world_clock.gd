extends "res://addons/gut/test.gd"

const WorldClock = preload("res://src/world/world_clock.gd")


func test_starts_at_day_one_eight_am() -> void:
	var clock: WorldClock = WorldClock.new()
	assert_eq(clock.game_minutes, 480.0)
	assert_false(clock.paused)


func test_accumulates_fractional_elapsed_seconds() -> void:
	var clock: WorldClock = WorldClock.new()
	clock.advance(0.75)
	clock.advance(0.75)
	assert_almost_eq(clock.game_minutes, 481.0, 0.00001)


func test_one_day_takes_thirty_six_real_minutes() -> void:
	var clock: WorldClock = WorldClock.new()
	clock.advance(36.0 * 60.0)
	assert_almost_eq(clock.game_minutes, 1920.0, 0.00001)


func test_negative_delta_does_not_reverse_time() -> void:
	var clock: WorldClock = WorldClock.new()
	clock.advance(3.0)
	var previous_time: float = clock.game_minutes
	clock.advance(-1.5)
	assert_eq(clock.game_minutes, previous_time)


func test_paused_clock_does_not_advance() -> void:
	var clock: WorldClock = WorldClock.new()
	clock.advance(3.0)
	clock.set_paused(true)
	clock.advance(8.0)
	assert_true(clock.paused)
	assert_almost_eq(clock.game_minutes, 482.0, 0.00001)


func test_resuming_does_not_replay_paused_time() -> void:
	var clock: WorldClock = WorldClock.new()
	clock.set_paused(true)
	clock.advance(60.0)
	clock.set_paused(false)
	clock.advance(1.5)
	assert_false(clock.paused)
	assert_almost_eq(clock.game_minutes, 481.0, 0.00001)


func test_clock_instances_keep_independent_time_and_pause() -> void:
	var first: WorldClock = WorldClock.new()
	var second: WorldClock = WorldClock.new()
	first.advance(3.0)
	first.set_paused(true)
	second.advance(1.5)
	assert_almost_eq(first.game_minutes, 482.0, 0.00001)
	assert_almost_eq(second.game_minutes, 481.0, 0.00001)
	assert_false(second.paused)


func test_nonfinite_elapsed_time_does_not_poison_clock() -> void:
	var clock: WorldClock = WorldClock.new()
	for delta: float in [INF, NAN, -INF]:
		clock.advance(delta)
	assert_eq(clock.game_minutes, 480.0)
