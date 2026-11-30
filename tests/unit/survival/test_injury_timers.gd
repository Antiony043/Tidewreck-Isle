extends "res://addons/gut/test.gd"


func test_poison_natural_expiry_has_no_extra_damage_in_following_minute() -> void:
	var state := SurvivalState.new()
	var system := SurvivalSystem.new(state, SurvivalRules.new())
	InjuryService.new(state).poison()
	for index: int in range(5400):
		system.advance(0.1, 1.0 / 15.0, &"walk", {})
	assert_eq(state.poison_minutes, 0.0)
	assert_almost_eq(state.health, 94.0, 0.00000001)
	var before_health: float = state.health
	var before_water: float = state.hydration
	system.advance(1.5, 1.0, &"walk", {})
	assert_almost_eq(state.health, before_health, 0.00000001)
	assert_almost_eq(state.hydration, before_water - 0.1, 0.00000001)


func test_ointment_and_sprain_natural_expiry_leave_no_extra_effect() -> void:
	var state := SurvivalState.new()
	state.health = 40.0
	var system := SurvivalSystem.new(state, SurvivalRules.new())
	InjuryService.new(state).apply_treatment(&"ointment")
	state.sprain_minutes = 240.0
	for index: int in range(3600):
		system.advance(0.1, 1.0 / 15.0, &"walk", {})
	assert_eq(state.ointment_minutes, 0.0)
	assert_eq(state.sprain_minutes, 0.0)
	assert_almost_eq(state.health, 52.0, 0.00000001)
	assert_eq(system.speed_multiplier(), 1.0)
	system.advance(1.5, 1.0, &"walk", {})
	assert_almost_eq(state.health, 52.0, 0.00000001)


func test_restored_tiny_timer_residue_does_not_extend_effect_for_whole_step() -> void:
	for residue: float in [0.00000000001, 0.000000001]:
		var state := SurvivalState.new()
		state.health = 50.0
		for timer: String in ["poison_minutes", "sprain_minutes", "ointment_minutes"]:
			state.set(timer, residue)
		var restored := SurvivalState.new()
		assert_true(restored.restore(JSON.parse_string(JSON.stringify(state.to_snapshot()))).ok)
		var system := SurvivalSystem.new(restored, SurvivalRules.new())
		system.advance(1.5, 1.0, &"walk", {})
		assert_almost_eq(restored.health, 50.0, 0.00000001)
		assert_almost_eq(restored.hydration, 69.9, 0.00000001)
		assert_eq(system.speed_multiplier(), 1.0)
		for timer: String in ["poison_minutes", "sprain_minutes", "ointment_minutes"]:
			assert_eq(float(restored.get(timer)), 0.0)


func test_active_timers_keep_effect_before_expiry_and_only_until_exact_duration() -> void:
	for timer: String in ["poison_minutes", "sprain_minutes", "ointment_minutes"]:
		var state := SurvivalState.new()
		state.health = 40.0
		state.set(timer, 0.1)
		var system := SurvivalSystem.new(state, SurvivalRules.new())
		var health_per_hour: float = (
			-1.0 if timer == "poison_minutes" else (3.0 if timer == "ointment_minutes" else 0.0)
		)
		system.advance(0.0, 0.05, &"walk", {})
		assert_almost_eq(float(state.get(timer)), 0.05, 0.00000001)
		assert_almost_eq(state.health, 40.0 + health_per_hour * 0.05 / 60.0, 0.00000001)
		if timer == "sprain_minutes":
			assert_eq(system.speed_multiplier(), 0.85)
		system.advance(0.0, 0.1, &"walk", {})
		assert_eq(float(state.get(timer)), 0.0)
		assert_almost_eq(state.health, 40.0 + health_per_hour * 0.1 / 60.0, 0.00000001)
		assert_eq(system.speed_multiplier(), 1.0)
