extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func test_auto_defers_for_damage_then_rotates_three_slots_without_touching_manual() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	assert_true(app.save_game("manual_2").ok)
	var manual_path: String = app.saves.slot_path(1, "manual_2")
	var stamped := FileAccess.get_sha256(manual_path)
	s.played_seconds = 599.0
	s.injury_service.receive_hit(1)
	s.advance_simulation(2)
	assert_false(FileAccess.file_exists(app.saves.slot_path(1, "auto_1")))
	s.advance_simulation(19)
	assert_true(FileAccess.file_exists(app.saves.slot_path(1, "auto_1")), "伤后等足20秒再存档")
	for cycle: int in 3:
		s.played_seconds += 600
		s.advance_simulation(0.5)
	for slot: String in ["auto_1", "auto_2", "auto_3"]:
		assert_true(app.saves.read_slot(1, slot).ok)
	assert_true(app.saves.read_slot(1, "auto_1", true).ok)
	assert_eq(FileAccess.get_sha256(manual_path), stamped)
	assert_false(FileAccess.file_exists(app.saves.slot_path(1, "rest")))
	assert_false(FileAccess.file_exists(app.saves.slot_path(1, "departure")))
