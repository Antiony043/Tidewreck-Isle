extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func test_new_game_has_skippable_context_and_live_guidance_without_granting_items() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.has_method("present_opening"))
	if not app.has_method("present_opening"):
		return
	app.opening_enabled = true
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	var opening: Control = app.get_node("OpeningLayer/Opening")
	assert_true(opening.visible)
	assert_true(s.is_input_blocked())
	var before := s.supplies.inventory.to_snapshot()
	opening.get_node("%Continue").pressed.emit()
	assert_false(opening.visible)
	assert_false(s.is_input_blocked())
	assert_eq(s.supplies.inventory.to_snapshot(), before)
	s._feedback.refresh_guidance()
	assert_string_contains(s.get_node("%IntentText").text, "救生")
	s.guidance_enabled = false
	s._feedback.refresh_guidance()
	assert_false(s.get_node("%IntentPanel").visible)
	s.guidance_enabled = true
	s._feedback.refresh_guidance()
	assert_true(s.get_node("%IntentPanel").visible)
	s.survival_state.hydration = 10
	s._feedback.refresh_guidance()
	assert_string_contains(s.get_node("%IntentText").text, "水")
	assert_eq(s.supplies.inventory.to_snapshot(), before)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	await wait_process_frames(2)
	assert_false(opening.visible, "读档不会重播开场")
