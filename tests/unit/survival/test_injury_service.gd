extends "res://addons/gut/test.gd"


func test_cut_and_heavy_damage_thresholds_bleeding_cap_and_sprain() -> void:
	var state := SurvivalState.new()
	var injuries := InjuryService.new(state)
	assert_true(injuries.receive_hit(11.0, true).ok)
	assert_eq(state.bleeding_layers(), 0)
	for index: int in range(3):
		assert_true(injuries.receive_hit(12.0, true).ok)
	assert_eq(state.bleeding_layers(), 2)
	assert_true(injuries.receive_hit(15.0, false, true).ok)
	assert_eq(state.sprain_minutes, 240.0)
	var before: Dictionary = state.to_snapshot()
	assert_false(injuries.receive_hit(NAN).ok)
	assert_eq(state.to_snapshot(), before)


func test_dirty_wound_infects_once_after_three_hours_and_never_stacks() -> void:
	var state := SurvivalState.new()
	var system := SurvivalSystem.new(state, SurvivalRules.new())
	var injuries := InjuryService.new(state)
	injuries.receive_hit(12.0, true)
	state.satiety = 100.0
	state.hydration = 100.0
	system.advance(0.0, 179.0, &"walk", {})
	assert_false(state.infected)
	system.advance(0.0, 1.0, &"walk", {})
	assert_true(state.infected)
	assert_true(injuries.apply_treatment(&"antibiotic").ok)
	system.advance(0.0, 60.0, &"walk", {})
	assert_false(state.infected)
	assert_eq(state.wounds.size(), 1)


func test_clean_then_bandage_prevents_infection_and_poison_tea_and_ointment_do_not_stack() -> void:
	var state := SurvivalState.new()
	var injuries := InjuryService.new(state)
	injuries.receive_hit(12.0, true)
	assert_true(injuries.apply_treatment(&"clean").ok)
	assert_true(injuries.apply_treatment(&"bandage").ok)
	assert_eq(state.bleeding_layers(), 0)
	injuries.poison()
	assert_eq(state.poison_minutes, 360.0)
	assert_true(injuries.apply_treatment(&"herbal_tea").ok)
	assert_eq(state.poison_minutes, 60.0)
	state.infected = true
	assert_true(injuries.apply_treatment(&"ointment").ok)
	assert_false(state.infected)
	assert_eq(state.ointment_minutes, 240.0)
	assert_eq(injuries.apply_treatment(&"ointment").code, &"effect_active")
	assert_true(injuries.apply_treatment(&"splint").ok)
	assert_eq(state.sprain_minutes, 0.0)
	assert_eq(injuries.request_treatment(&"bandage").code, &"material_service_unavailable")


func test_poison_rates_expire_and_ointment_totals_twelve_health_over_four_hours() -> void:
	var state := SurvivalState.new()
	var injuries := InjuryService.new(state)
	var system := SurvivalSystem.new(state, SurvivalRules.new())
	injuries.poison()
	system.advance(0.0, 60.0, &"walk", {})
	assert_almost_eq(state.health, 99.0, 0.0001)
	assert_almost_eq(state.hydration, 61.0, 0.0001)
	assert_almost_eq(state.poison_minutes, 300.0, 0.0001)
	injuries.apply_treatment(&"herbal_tea")
	system.advance(0.0, 90.0, &"walk", {})
	assert_eq(state.poison_minutes, 0.0)
	assert_almost_eq(state.health, 98.0, 0.0001)
	state.health = 40.0
	state.satiety = 100.0
	state.hydration = 100.0
	state.infected = true
	injuries.apply_treatment(&"ointment")
	system.advance(0.0, 240.0, &"walk", {})
	assert_almost_eq(state.health, 52.0, 0.0001)
	assert_eq(state.ointment_minutes, 0.0)
	assert_false(state.infected)


func test_infection_stamina_recovery_multiplier_and_wound_judgment_lifetime() -> void:
	var state := SurvivalState.new()
	state.infected = true
	state.stamina = 10.0
	var system := SurvivalSystem.new(state, SurvivalRules.new())
	system.advance(1.0, 0.0, &"walk", {})
	assert_almost_eq(state.stamina, 19.6, 0.0001)
	state.wounds = [
		{
			"wound_id": "old",
			"bleeding": false,
			"clean": false,
			"age_minutes": 1439.0,
			"infection_triggered": true
		}
	]
	system.advance(0.0, 10.0, &"walk", {})
	assert_almost_eq(state.wounds[0].age_minutes, 1440.0, 0.0001)
