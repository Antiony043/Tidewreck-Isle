extends "res://addons/gut/test.gd"


func _system() -> SurvivalSystem:
	return SurvivalSystem.new(SurvivalState.new(), SurvivalRules.new())


func test_initial_state_and_hourly_awake_consumption() -> void:
	var system := _system()
	assert_eq(system.state.health, 100.0)
	assert_eq(system.state.satiety, 65.0)
	assert_eq(system.state.hydration, 70.0)
	assert_eq(system.state.rest, 80.0)
	system.advance(90.0, 60.0, &"walk", {})
	assert_almost_eq(system.state.satiety, 61.0, 0.0001)
	assert_almost_eq(system.state.hydration, 64.0, 0.0001)
	assert_almost_eq(system.state.rest, 74.0, 0.0001)
	assert_eq(system.state.health, 100.0)


func test_real_seconds_only_drive_stamina_and_one_second_recovery_delay() -> void:
	var system := _system()
	system.advance(2.0, 0.0, &"sprint", {})
	assert_almost_eq(system.state.stamina, 72.0, 0.0001)
	assert_eq(system.state.satiety, 65.0)
	system.advance(0.5, 0.0, &"walk", {})
	assert_almost_eq(system.state.stamina, 72.0, 0.0001)
	system.advance(1.0, 0.0, &"walk", {})
	assert_almost_eq(system.state.stamina, 78.0, 0.0001)
	system.state.stamina = 0.0
	assert_false(system.can_sprint())
	assert_eq(system.speed_multiplier(), 1.0)
	assert_false(system.can_sprint(true))
	assert_almost_eq(system.speed_multiplier(true), 0.75, 0.0001)


func test_all_caps_multiply_and_speed_uses_exhaustion_and_sprain() -> void:
	var system := _system()
	system.state.satiety = 20.0
	system.state.hydration = 20.0
	system.state.rest = 0.0
	system.state.cold_stress = 60.0
	assert_almost_eq(system.stamina_limit(), 35.7, 0.0001)
	system.state.sprain_minutes = 240.0
	assert_almost_eq(system.speed_multiplier(), 0.68, 0.0001)


func test_zero_crossings_only_damage_for_elapsed_time_after_zero() -> void:
	var system := _system()
	system.state.satiety = 0.1
	system.state.hydration = 0.1
	system.advance(90.0, 60.0, &"walk", {})
	assert_almost_eq(system.state.health, 100.0 - 2.0 * 58.5 / 60.0 - 8.0 * 59.0 / 60.0, 0.0001)


func test_step_size_equivalence_near_zero_and_all_low_thresholds() -> void:
	for initial: float in [0.1, 20.1, 65.0]:
		var small := _system()
		var large := _system()
		for system: SurvivalSystem in [small, large]:
			system.state.satiety = initial
			system.state.hydration = initial
			system.state.rest = initial
			system.state.wetness = 59.9
			system.state.cold_stress = 89.9
		var environment: Dictionary = {"temperature": 8.0, "rain": true}
		for index: int in range(60):
			small.advance(1.0, 2.0 / 3.0, &"walk", environment)
		large.advance(60.0, 40.0, &"walk", environment)
		for field: String in [
			"health", "satiety", "hydration", "rest", "stamina", "wetness", "cold_stress"
		]:
			assert_almost_eq(
				float(small.state.get(field)), float(large.state.get(field)), 0.001, field
			)


func test_sleep_rates_and_healthy_rest_regeneration() -> void:
	var system := _system()
	system.state.health = 50.0
	system.advance(7.5, 60.0, &"sleep", {})
	assert_almost_eq(system.state.satiety, 63.0, 0.0001)
	assert_almost_eq(system.state.hydration, 67.0, 0.0001)
	assert_almost_eq(system.state.rest, 92.0, 0.0001)
	assert_almost_eq(system.state.health, 52.0, 0.0001)


func test_wetness_temperature_clothes_shelter_and_fire_contract() -> void:
	var system := _system()
	system.advance(90.0, 60.0, &"walk", {"rain": true})
	assert_almost_eq(system.state.wetness, 30.0, 0.0001)
	system.advance(90.0, 60.0, &"walk", {"shallow_water": true})
	assert_almost_eq(system.state.wetness, 80.0, 0.0001)
	assert_almost_eq(
		system.felt_temperature(
			{"temperature": 18.0, "clothing": &"poncho", "shelter": &"hut", "near_fire": true}
		),
		27.0,
		0.0001
	)
	system.advance(90.0, 60.0, &"walk", {"near_fire": true})
	assert_almost_eq(system.state.wetness, 20.0, 0.0001)
	system.advance(90.0, 60.0, &"walk", {})
	assert_almost_eq(system.state.wetness, 0.0, 0.0001)


func test_unknown_effect_and_invalid_deltas_cannot_mutate_state() -> void:
	var system := _system()
	var before: Dictionary = system.state.to_snapshot()
	assert_eq(system.apply_effect(&"unlisted").code, &"unknown_effect")
	for delta: float in [-1.0, INF, NAN]:
		system.advance(delta, 1.0, &"sprint", {})
		system.advance(1.0, delta, &"sprint", {})
	assert_eq(system.state.to_snapshot(), before)
	assert_true(system.apply_effect(&"clean_water_025").ok)
	assert_eq(system.state.hydration, 95.0)
	assert_true(system.apply_effect(&"biscuit").ok)
	assert_eq(system.state.satiety, 83.0)
	assert_eq(system.state.hydration, 93.0)


func test_death_emits_once_and_stops_later_simulation() -> void:
	var system := _system()
	watch_signals(system)
	system.state.health = 1.0
	system.state.satiety = 0.0
	system.state.hydration = 0.0
	system.advance(90.0, 60.0, &"walk", {})
	assert_eq(system.state.health, 0.0)
	assert_signal_emit_count(system, "died", 1)
	var before: Dictionary = system.state.to_snapshot()
	system.advance(90.0, 60.0, &"walk", {})
	assert_eq(system.state.to_snapshot(), before)
	assert_signal_emit_count(system, "died", 1)


func test_state_json_roundtrip_and_failed_restore_are_atomic() -> void:
	var state := SurvivalState.new()
	state.wounds = [
		{
			"wound_id": "wound_1",
			"bleeding": true,
			"clean": false,
			"age_minutes": 21.0,
			"infection_triggered": false
		}
	]
	state.stamina_idle_seconds = 0.4
	state.poison_minutes = 19.0
	var snapshot: Dictionary = state.to_snapshot()
	assert_eq(snapshot.get("clock_unit"), "game_minutes")
	var restored := SurvivalState.new()
	assert_true(restored.restore(JSON.parse_string(JSON.stringify(snapshot))).ok)
	assert_eq(restored.to_snapshot(), snapshot)
	for value: Variant in [-1.0, 101.0, NAN, "70"]:
		var invalid: Dictionary = snapshot.duplicate(true)
		invalid["hydration"] = value
		assert_false(restored.restore(invalid).ok)
		assert_eq(restored.to_snapshot(), snapshot)
	state.wounds[0].clean = true
	if restored.wounds.size() == 1:
		assert_false(restored.wounds[0].clean)


func test_rain_poncho_reduces_only_rain_wetting_to_forty_percent() -> void:
	var system := _system()
	system.advance(0.0, 60.0, &"walk", {"rain": true, "clothing": &"poncho"})
	assert_almost_eq(system.state.wetness, 12.0, 0.0001)
	system.advance(0.0, 60.0, &"walk", {"rain": true, "clothing": &"poncho", "shallow_water": true})
	assert_almost_eq(system.state.wetness, 62.0, 0.0001)


func test_positive_crossing_wet_sixty_uses_new_clothing_temperature_immediately() -> void:
	for clothing: StringName in [&"ordinary", &"poncho"]:
		for wetness: float in [59.9, 60.0]:
			var small := _system()
			var large := _system()
			for system: SurvivalSystem in [small, large]:
				system.state.wetness = wetness
			var environment: Dictionary = {"temperature": 18.0, "rain": true, "clothing": clothing}
			for index: int in range(600):
				small.advance(0.1, 1.0 / 15.0, &"walk", environment)
			large.advance(60.0, 40.0, &"walk", environment)
			assert_almost_eq(
				small.state.cold_stress,
				large.state.cold_stress,
				0.001,
				"%s / %s" % [clothing, wetness]
			)


func test_wound_snapshots_reject_missing_and_duplicate_identity_atomically() -> void:
	var state := SurvivalState.new()
	var injuries := InjuryService.new(state)
	injuries.receive_hit(12.0, true)
	var snapshot: Dictionary = state.to_snapshot()
	assert_eq(snapshot.wounds.size(), 1)
	if snapshot.wounds.is_empty():
		return
	assert_ne(snapshot.wounds[0].get("wound_id", ""), "")
	var missing: Dictionary = snapshot.duplicate(true)
	missing.wounds[0].erase("wound_id")
	assert_false(state.restore(missing).ok)
	assert_eq(state.to_snapshot(), snapshot)
	var duplicate: Dictionary = snapshot.duplicate(true)
	duplicate.wounds.append(duplicate.wounds[0].duplicate(true))
	assert_false(state.restore(duplicate).ok)
	assert_eq(state.to_snapshot(), snapshot)


func test_sleep_recovering_past_low_rest_threshold_is_step_invariant() -> void:
	var small := _system()
	var large := _system()
	for system: SurvivalSystem in [small, large]:
		system.state.rest = 19.9
		system.state.stamina = 70.0
	for index: int in range(15):
		small.advance(0.1, 1.0 / 15.0, &"sleep", {})
	large.advance(1.5, 1.0, &"sleep", {})
	assert_almost_eq(small.state.stamina, large.state.stamina, 0.001)
	assert_almost_eq(large.state.stamina, 79.0, 0.001)


func test_positive_health_never_triggers_death_without_damage() -> void:
	var system := _system()
	watch_signals(system)
	system.state.health = 0.0000000001
	system.advance(0.0, 0.0, &"idle", {})
	assert_signal_not_emitted(system, "died")
	assert_gt(system.state.health, 0.0)


func test_wetting_clamped_at_one_hundred_does_not_keep_accelerating_cold() -> void:
	var small := _system()
	var large := _system()
	for system: SurvivalSystem in [small, large]:
		system.state.wetness = 80.0
	var environment: Dictionary = {
		"temperature": 18.0, "shallow_water": true, "clothing": &"ordinary"
	}
	for index: int in range(600):
		small.advance(0.1, 1.0 / 15.0, &"walk", environment)
	large.advance(60.0, 40.0, &"walk", environment)
	assert_eq(small.state.wetness, 100.0)
	assert_eq(large.state.wetness, 100.0)
	assert_almost_eq(small.state.cold_stress, large.state.cold_stress, 0.00000001)
	assert_almost_eq(large.state.cold_stress, 11.733333333333333, 0.00000001)


func test_drying_clamped_at_zero_does_not_keep_warming_after_dry() -> void:
	var environment: Dictionary = {"temperature": 9.0, "clothing": &"ordinary"}
	for initial_wetness: float in [6.1, 0.0000000000001]:
		var small := _system()
		var large := _system()
		for system: SurvivalSystem in [small, large]:
			system.state.wetness = initial_wetness
		for index: int in range(600):
			small.advance(0.1, 1.0 / 15.0, &"walk", environment)
		large.advance(60.0, 40.0, &"walk", environment)
		assert_eq(small.state.wetness, 0.0)
		assert_eq(large.state.wetness, 0.0)
		assert_almost_eq(small.state.cold_stress, large.state.cold_stress, 0.00000001)
		var expected_cold: float = (
			8.0 + 0.5 * initial_wetness * (initial_wetness * 3.0) * 0.1 * 4.0 / 60.0
		)
		assert_almost_eq(large.state.cold_stress, expected_cold, 0.00000001)


func test_fourteen_degree_float_residue_does_not_skip_cold_acceleration() -> void:
	var small := _system()
	var large := _system()
	for system: SurvivalSystem in [small, large]:
		system.state.wetness = 81.0
		system.state.cold_stress = 50.0
	var environment: Dictionary = {
		"temperature": 21.1, "shallow_water": true, "clothing": &"ordinary"
	}
	for index: int in range(15):
		small.advance(0.1, 1.0 / 15.0, &"walk", environment)
	large.advance(1.5, 1.0, &"walk", environment)
	assert_almost_eq(small.state.cold_stress, large.state.cold_stress, 0.00000001)
	assert_almost_eq(large.state.cold_stress, 50.0 + 1.0 / 360.0, 0.00000001)


func test_fourteen_degree_float_residue_when_drying_uses_warm_side_immediately() -> void:
	var system := _system()
	system.state.wetness = 81.0
	system.state.cold_stress = 50.0
	var environment: Dictionary = {"temperature": 21.099999999999998, "clothing": &"ordinary"}
	system.advance(1.5, 1.0, &"walk", environment)
	assert_almost_eq(system.state.cold_stress, 50.0 - 1.0 / 6.0, 0.00000001)


func test_drying_across_wet_sixty_switches_clothing_back_without_extra_cold_step() -> void:
	for clothing: StringName in [&"ordinary", &"poncho"]:
		var small := _system()
		var large := _system()
		for system: SurvivalSystem in [small, large]:
			system.state.wetness = 61.0
			system.state.cold_stress = 50.0
		var environment: Dictionary = {
			"temperature": 18.0 if clothing == &"ordinary" else 16.0, "clothing": clothing
		}
		for index: int in range(600):
			small.advance(0.015, 0.01, &"walk", environment)
		large.advance(9.0, 6.0, &"walk", environment)
		var expected_cold: float = 49.71 if clothing == &"ordinary" else 50.11
		assert_almost_eq(small.state.cold_stress, large.state.cold_stress, 0.00000001)
		assert_almost_eq(small.state.cold_stress, expected_cold, 0.00000001)
		assert_almost_eq(large.state.cold_stress, expected_cold, 0.00000001)
