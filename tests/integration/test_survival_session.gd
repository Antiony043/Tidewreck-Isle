extends "res://addons/gut/test.gd"

const SESSION: PackedScene = preload("res://scenes/session/game_session.tscn")
const FIXTURE = preload("res://tests/fixtures/world_fixture.gd")


func _session() -> GameSession:
	var session: GameSession = autofree(SESSION.instantiate())
	session.island_layout = FIXTURE.layout()
	add_child(session)
	session.set_process(false)
	return session


func test_real_session_owns_survival_and_pause_freezes_all_state() -> void:
	var session := _session()
	assert_true(session.has_method("advance_simulation"))
	if not session.has_method("advance_simulation"):
		return
	session.advance_simulation(90.0)
	assert_almost_eq(session.survival_state.satiety, 61.0, 0.0001)
	var before: Dictionary = session.survival_state.to_snapshot()
	var weather_before: Dictionary = session.weather.to_snapshot()
	var clock_before: float = session.world_clock.game_minutes
	session.set_paused(true)
	session.advance_simulation(90.0)
	assert_eq(session.survival_state.to_snapshot(), before)
	assert_eq(session.weather.to_snapshot(), weather_before)
	assert_eq(session.world_clock.game_minutes, clock_before)
	session.set_paused(false)
	session.set_focus_paused(true)
	session.advance_simulation(90.0)
	assert_eq(session.survival_state.to_snapshot(), before)


func test_session_sleep_substeps_and_pause_keep_action_identity() -> void:
	var session := _session()
	assert_true(session.has_method("start_sleep"))
	if not session.has_method("start_sleep"):
		return
	assert_eq(session.start_sleep(&"bed_1").code, &"bed_unavailable")
	session.rest_context_provider = func() -> Dictionary:
		return {"bed_available": true, "bed_id": "bed_1"}
	var started := session.sleep_controller.start_sleep(
		&"bed_1", session.rest_context_provider.call()
	)
	assert_true(started.ok, String(started.code))
	var action_id: StringName = session.sleep_controller.action.action_id
	session.advance_simulation(7.5)
	assert_almost_eq(session.world_clock.game_minutes, 540.0, 0.0001)
	assert_almost_eq(session.survival_state.rest, 92.0, 0.0001)
	assert_lte(session.largest_simulation_step, 1.0)
	session.set_paused(true)
	session.advance_simulation(90.0)
	assert_eq(session.sleep_controller.action.action_id, action_id)
	assert_almost_eq(session.sleep_controller.action.remaining_duration, 420.0, 0.0001)
	session.set_paused(false)
	session.rest_context_provider = func() -> Dictionary: return {}
	session.advance_simulation(1.5)
	assert_eq(session.sleep_controller.time_scale, 1.0)
	assert_null(session.sleep_controller.action)
	assert_almost_eq(session.world_clock.game_minutes, 541.0, 0.0001)


func test_death_freezes_world_and_returns_through_real_menu_button() -> void:
	var session := _session()
	assert_true(session.has_method("advance_simulation"))
	if not session.has_method("advance_simulation"):
		return
	watch_signals(session)
	session.survival_state.health = 0.1
	session.survival_state.hydration = 0.0
	session.advance_simulation(10.0)
	assert_eq(session.survival_state.health, 0.0)
	assert_true(session.is_input_blocked())
	assert_true(session.player.input_blocked)
	assert_true(session.get_node("%DeathPanel").visible)
	var before: float = session.world_clock.game_minutes
	session.advance_simulation(90.0)
	assert_eq(session.world_clock.game_minutes, before)
	session.get_node("%DeathMenuButton").pressed.emit()
	assert_signal_emit_count(session, "return_requested", 1)


func test_session_hud_and_night_modulate_only_world_image() -> void:
	var session := _session()
	assert_true(session.has_method("refresh_survival_hud"))
	if not session.has_method("refresh_survival_hud"):
		return
	session.world_clock.game_minutes = 0.0
	session.refresh_survival_hud()
	var text: String = session.get_node("%SurvivalStats").text
	for field: String in ["生命", "饱腹", "水分", "精力", "体力", "湿度", "受寒"]:
		assert_true(field in text)
	assert_lt(session.world_display.modulate.r, 1.0)
	assert_eq(session.get_node("HUD").modulate, Color.WHITE)
	assert_true(
		"晴" in session.get_node("%Environment").text or "雨" in session.get_node("%Environment").text
	)


func test_actual_damage_immediately_wakes_sleep_and_fatal_hit_shows_death() -> void:
	var session := _session()
	session.rest_context_provider = func() -> Dictionary:
		return {"bed_available": true, "bed_id": "bed_1"}
	var started := session.sleep_controller.start_sleep(
		&"bed_1", session.rest_context_provider.call()
	)
	assert_true(started.ok, String(started.code))
	session.injury_service.receive_hit(2.0)
	assert_null(session.sleep_controller.action)
	assert_eq(session.sleep_controller.time_scale, 1.0)
	session.injury_service.receive_hit(100.0)
	assert_true(session.get_node("%DeathPanel").visible)
	assert_true(session.is_input_blocked())


func test_zero_remaining_sleep_settles_before_advancing_more_world_time() -> void:
	var session := _session()
	session.rest_context_provider = func() -> Dictionary:
		return {"bed_available": true, "bed_id": "bed_1"}
	var started := session.sleep_controller.start_sleep(
		&"bed_1", session.rest_context_provider.call()
	)
	assert_true(started.ok, String(started.code))
	var snapshot: Dictionary = session.sleep_controller.action.to_snapshot()
	snapshot.remaining_duration = 0.0
	assert_true(
		session.sleep_controller.restore_sleep(snapshot, session.rest_context_provider.call()).ok
	)
	session.advance_simulation(1.5)
	assert_almost_eq(session.world_clock.game_minutes, 481.0, 0.0001)
	assert_almost_eq(session.survival_state.rest, 79.9, 0.0001)
	assert_null(session.sleep_controller.action)


func test_new_session_starts_in_ordinary_clothes_and_equipment_context_can_override() -> void:
	var session := _session()
	var temperature: float = session.weather.environment_temperature(
		session.world_clock.game_minutes
	)
	var environment: Dictionary = session.current_environment()
	assert_eq(environment.get("clothing"), &"ordinary")
	assert_false(environment.get("near_fire", false))
	assert_eq(environment.get("shelter", &""), &"")
	assert_almost_eq(
		session.survival_system.felt_temperature(environment), temperature + 2.0, 0.0001
	)
	session.rest_context_provider = func() -> Dictionary: return {"clothing": &"poncho"}
	assert_almost_eq(
		session.survival_system.felt_temperature(session.current_environment()),
		temperature + 4.0,
		0.0001
	)
	session.rest_context_provider = func() -> Dictionary: return {"clothing": &""}
	assert_almost_eq(
		session.survival_system.felt_temperature(session.current_environment()), temperature, 0.0001
	)


func test_real_shallow_terrain_doubles_sprint_stamina_and_pause_freezes_cost() -> void:
	var session := _session()
	session.player.position = Vector2(24.0, 80.0)
	assert_true(session.current_environment().shallow_water)
	session.player.activity = &"sprint"
	session.advance_simulation(1.0)
	assert_almost_eq(session.survival_state.stamina, 72.0, 0.0001)
	var before: Dictionary = session.survival_state.to_snapshot()
	session.set_paused(true)
	session.advance_simulation(9.0)
	assert_eq(session.survival_state.to_snapshot(), before)
	session.set_paused(false)
	session.player.activity = &"walk"
	session.advance_simulation(2.0)
	assert_almost_eq(session.survival_state.stamina, 84.0, 0.0001)
	session.player.position = session.grid.cell_to_world(Vector2i(6, 10))
	assert_false(session.current_environment().shallow_water)
	session.player.activity = &"sprint"
	session.advance_simulation(1.0)
	assert_almost_eq(session.survival_state.stamina, 70.0, 0.0001)


func test_death_keeps_keyboard_focus_after_fatal_hit_or_natural_death_and_focus_return() -> void:
	for cause: String in ["hit", "dehydration"]:
		var session := _session()
		watch_signals(session)
		if cause == "hit":
			session.injury_service.receive_hit(100.0)
		else:
			session.survival_state.health = 0.1
			session.survival_state.hydration = 0.0
			session.advance_simulation(10.0)
		var button: Button = session.get_node("%DeathMenuButton")
		assert_true(button.has_focus(), cause)
		session.set_focus_paused(true)
		assert_true(button.has_focus(), cause + " focus out")
		session.set_focus_paused(false)
		assert_true(button.has_focus(), cause + " focus return")
		for pressed: bool in [true, false]:
			var event := InputEventKey.new()
			event.keycode = KEY_ENTER
			event.physical_keycode = KEY_ENTER
			event.pressed = pressed
			session.get_viewport().push_input(event, true)
		assert_signal_emit_count(session, "return_requested", 1)
		assert_null(session.get_viewport().gui_get_focus_owner(), "close releases GUI focus")
