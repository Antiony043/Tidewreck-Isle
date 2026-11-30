extends "res://addons/gut/test.gd"


func _system() -> SurvivalSystem:
	return SurvivalSystem.new(SurvivalState.new(), SurvivalRules.new())


func test_shallow_water_doubles_sprint_cost_for_real_only_and_normal_time() -> void:
	for game_minutes: float in [0.0, 4.0 / 3.0]:
		var system := _system()
		system.advance(2.0, game_minutes, &"sprint", {"shallow_water": true})
		assert_almost_eq(system.state.stamina, 44.0, 0.0001)
		system.advance(2.0, game_minutes, &"walk", {"shallow_water": true})
		assert_almost_eq(system.state.stamina, 56.0, 0.0001)
		var walking := _system()
		walking.advance(2.0, game_minutes, &"walk", {"shallow_water": true})
		assert_eq(walking.state.stamina, 100.0)
