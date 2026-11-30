extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func test_invalid_item_reference_preserves_live_session_and_death_can_load() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var original: GameSession = app.active_session
	assert_true(original.inspect_target(&"coast_crate_01").ok)
	original.supplies.cancel()
	assert_true(app.save_game("quick").ok)
	var altered := SessionRestorer.capture(original)
	altered.quickbar[1] = "missing_biscuit"
	assert_true(app.saves.write_slot(1, "manual_1", altered).ok)
	assert_eq(app.load_game("manual_1").code, &"invalid_quickbar")
	assert_same(app.active_session, original)
	assert_eq(original.survival_state.health, 100.0)
	original.injury_service.receive_hit(100)
	assert_true(original.get_node("%DeathPanel").visible)
	assert_eq(app.save_game("quick").code, &"cannot_save")
	assert_true(app.load_game("quick").ok)
	assert_false(app.active_session.get_node("%DeathPanel").visible)
	assert_eq(app.active_session.survival_state.health, 100.0)
	assert_null(app.active_session.supplies.active)
	assert_true(app.active_session.inspect_target(&"coast_crate_01").ok)
	await get_tree().process_frame
