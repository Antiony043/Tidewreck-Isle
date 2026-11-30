extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _run(fine: bool, patrol_time := 0.5, chunks: Array[float] = []) -> Dictionary:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	s._wildlife.humans.advance()
	var actor: HumanScavenger = s.combat.humans[0]
	s.player.position = actor.position + Vector2.DOWN * 16
	actor.phase = &"warning"
	actor.remaining = 0.05
	actor._strike_at = s.player.position
	var patrol := BayRaider.new()
	s.bay.add_child(patrol)
	patrol.setup(false, actor.position + Vector2.RIGHT * 8, s.buildings.rules.navigation)
	patrol.windup = patrol_time
	patrol.aimed_at_player = true
	patrol.strike_at = s.player.position
	s.bay.raiders.append(patrol)
	# Explicit event/fire fixtures isolate the real two schedulers; no claim of building it.
	var fire := BuildingState.new()
	fire.instance_id = &"mixed_step_fixture_fire"
	fire.definition_id = &"b_signal_brazier"
	fire.health = 300.0
	var fire_entity := WorldEntityState.new()
	fire_entity.instance_id = fire.instance_id
	fire_entity.kind = &"facility"
	fire_entity.position = actor.position + Vector2.LEFT * 80
	assert_true(s.world_state.entities.register(fire_entity).ok)
	s.bay.fire = fire
	s.bay.seconds = 1.0
	s.expedition.rescue.status = &"signaling"
	var before := s.survival_state.health
	if not chunks.is_empty():
		for seconds: float in chunks:
			s.advance_simulation(seconds)
	elif fine:
		for index: int in 20:
			s.advance_simulation(0.05)
	else:
		s.advance_simulation(1.0)
	return {
		"damage": before - s.survival_state.health,
		"grace": s.combat._hit_grace,
		"minutes": s.world_clock.game_minutes,
		"bay_seconds": s.bay.seconds,
		"human_phase": String(actor.phase),
		"human_remaining": actor.remaining,
		"patrol_windup": patrol.windup,
		"patrol_cooldown": patrol.cooldown
	}


func test_actual_session_mixed_bay_and_human_hits_are_independent_of_step_partition() -> void:
	var coarse := _run(false)
	var fine := _run(true)
	assert_almost_eq(fine.damage, 28.0, 0.00001)
	assert_almost_eq(coarse.damage, fine.damage, 0.00001)
	for field: String in ["minutes", "bay_seconds", "human_remaining", "patrol_cooldown"]:
		assert_almost_eq(coarse[field], fine[field], 0.000000001, field)


func test_same_step_and_inside_grace_share_one_hit_but_later_strike_can_hit() -> void:
	assert_almost_eq(_run(false, 0.05).damage, 14.0, 0.00001)
	assert_almost_eq(_run(false, 0.2).damage, 14.0, 0.00001)
	assert_almost_eq(_run(false, 0.3).damage, 28.0, 0.00001)
	assert_almost_eq(_run(true, 0.3).damage, 28.0, 0.00001)
	assert_almost_eq(_run(false, 0.35).damage, 28.0, 0.00001)


func test_irregular_frame_partition_keeps_shared_damage_and_absolute_clocks() -> void:
	var coarse := _run(false)
	var chunks := _run(false, 0.5, [0.13, 0.17, 0.07, 0.31, 0.32])
	assert_almost_eq(coarse.damage, chunks.damage, 0.00001)
	assert_almost_eq(coarse.minutes, chunks.minutes, 0.000000001)
	assert_almost_eq(coarse.bay_seconds, chunks.bay_seconds, 0.000000001)
