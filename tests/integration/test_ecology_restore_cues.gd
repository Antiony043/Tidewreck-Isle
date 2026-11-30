extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func test_night_pending_graze_and_immediate_whistle_match_after_real_save_reload() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	s._wildlife.advance()
	s.world_clock.game_minutes = 1200.0
	s._wildlife.camp_events.advance_live()
	var deer := s.combat.deer[0]
	deer.phase = &"graze"
	deer.remaining = 0.2
	s.combat.advance(0.75, true, &"")
	assert_eq(deer.remaining, 0.2)
	# Explicit near-reentry/save boundary: old far time exists before the next live sample.
	for direction: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		var candidate := deer.position + direction * 16.0
		if s.grid.is_walkable(s.grid.world_to_cell(candidate)):
			s.player.position = candidate
			break
	assert_almost_eq(deer.position.distance_to(s.player.position), 16.0, 0.001)
	var origin := deer.position
	assert_true(app.save_game("quick").ok)
	s.combat.whistle()
	assert_eq(deer.position, origin, "夜间旧吃草时间不会产生白天巡游")
	var expected := deer.to_snapshot()
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, String(loaded.code))
	if not loaded.ok:
		return
	s = app.active_session
	s.set_process(false)
	deer = s.combat.deer[0]
	s.combat.whistle()
	assert_eq(deer.position, origin, "恢复后首步前鸣哨也必须用恢复时钟的夜间状态")
	assert_eq(deer.to_snapshot(), expected)
