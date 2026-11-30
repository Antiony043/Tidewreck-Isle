extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	app.active_session._wildlife.humans.advance()
	return app


func _archer(s: GameSession) -> HumanScavenger:
	for actor: HumanScavenger in s.combat.humans:
		if actor.definition.definition_id == &"e_archer":
			return actor
	return null


func _flight(s: GameSession) -> HumanScavenger:
	var actor := _archer(s)
	# Actual surface floor with the first outpost's independently checked clear west approach.
	actor.position = s.combat.humans[0].position
	actor.entity.position = actor.position
	s.player.position = actor.position + Vector2.LEFT * 96
	assert_true(s.grid.has_line_of_sight(actor.position, s.player.position))
	s.combat.hostile_arrows.release(actor, actor.position, s.player.position)
	s.combat.hostile_arrows.shots[0].recoverable = true
	s.combat.hostile_arrows.advance(0.1)
	assert_eq(s.combat.hostile_arrows.shots.size(), 1)
	return actor


func test_saved_flight_after_shooter_death_lands_restores_and_picks_up_once() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var actor := _flight(s)
	var id: StringName = s.combat.hostile_arrows.shots[0].id
	actor.receive_hit(100.0, actor.position)
	var flight := s.combat.hostile_arrows.to_snapshot()
	var health := s.survival_state.health
	assert_true(app.save_game("quick").ok)
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, String(loaded.code))
	if not loaded.ok:
		return
	s = app.active_session
	s.set_process(false)
	assert_eq(s.combat.hostile_arrows.to_snapshot(), flight)
	assert_eq(_archer(s).health, 0.0)
	s.combat.hostile_arrows.advance(0.3)
	assert_almost_eq(s.survival_state.health, health - 16.0, 0.00001)
	assert_true(s.combat.hostile_arrows.shots.is_empty())
	assert_has(s.combat.ranged.drops, id)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	assert_has(s.combat.ranged.drops, id)
	assert_true(s.combat.ranged.pickup(id).ok)
	assert_not_null(s.supplies.inventory.get_item(&"pack", id))
	assert_null(s.world_state.entities.get_entity(id))
	await get_tree().process_frame


func test_saved_archer_warning_keeps_original_aim_and_can_be_dodged_after_read() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var actor := _archer(s)
	actor.position = s.combat.humans[0].position
	actor.entity.position = actor.position
	s.player.position = actor.position + Vector2.LEFT * 96
	actor._begin_warning(s.player.position)
	actor.advance(0.3, s.player.position, false, false, false)
	var locked := actor._strike_at
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	actor = _archer(s)
	assert_almost_eq(actor.remaining, 0.6, 0.00000001)
	assert_eq(actor._strike_at, locked)
	s.player.position += Vector2.DOWN * 48
	var health := s.survival_state.health
	actor.advance(0.61, s.player.position, false, false, false)
	assert_eq(s.combat.hostile_arrows.shots.size(), 1)
	s.combat.hostile_arrows.advance(1.0)
	assert_eq(s.survival_state.health, health)
	await get_tree().process_frame


func test_bad_enemy_flight_owner_progress_direction_space_and_cross_arrow_id_are_rejected() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	_flight(s)
	for fault: String in ["owner", "progress", "direction", "space", "duplicate", "player_id"]:
		var data := SessionRestorer.capture(s)
		var shot: Dictionary = data.humans.arrows[0]
		match fault:
			"owner":
				shot.owner = "human_village_1_s01"
			"progress":
				shot.travelled = 192.0
			"direction":
				shot.direction = [0.0, 0.0]
			"space":
				shot.origin = [392.0, 1032.0]
			"duplicate":
				data.humans.arrows.append(shot.duplicate(true))
			"player_id":
				var player_shot := shot.duplicate(true)
				player_shot.damage = 26.0
				data.ranged.shots.append(player_shot)
		assert_true(app.saves.write_slot(1, "quick", data).ok)
		var path: String = app.saves.slot_path(1, "quick")
		var before := FileAccess.get_sha256(path)
		assert_eq(app.load_game("quick").code, &"invalid_hostile_arrows", fault)
		assert_same(app.active_session, s)
		assert_eq(FileAccess.get_sha256(path), before)
	await get_tree().process_frame
