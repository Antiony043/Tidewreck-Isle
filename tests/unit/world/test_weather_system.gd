extends "res://addons/gut/test.gd"


func test_seeded_plans_match_and_every_sliding_three_days_has_rain_and_rescue() -> void:
	for seed_value: int in [0, 1, 42, 9007199254740993]:
		var first := WeatherSystem.new(seed_value)
		var second := WeatherSystem.new(seed_value)
		var plans: Array = []
		var storms: int = 0
		for day: int in range(40):
			var plan: Array[StringName] = first.day_plan(day)
			assert_eq(plan, second.day_plan(day))
			assert_eq(plan.size(), 6)
			plans.append(plan)
			for weather: StringName in plan:
				storms = storms + 1 if weather == &"storm" else 0
				assert_lte(storms, 2)
			if day >= 2:
				var rain: bool = false
				var rescue: bool = false
				for prior: int in range(day - 2, day + 1):
					var prior_plan: Array = plans[prior]
					rain = rain or &"rain" in prior_plan or &"storm" in prior_plan
					if prior_plan.size() == 6:
						rescue = rescue or (prior_plan[1] == &"clear" and prior_plan[2] == &"clear")
				assert_true(rain)
				assert_true(rescue)


func test_weather_snapshot_preserves_plan_rng_and_future_without_reseeding() -> void:
	var weather := WeatherSystem.new(123)
	weather.day_plan(5)
	var before: Dictionary = weather.to_snapshot()
	assert_eq(typeof(before.get("rng_state")), TYPE_STRING)
	var restored := WeatherSystem.new(999)
	assert_true(restored.restore(JSON.parse_string(JSON.stringify(before))).ok)
	assert_eq(restored.to_snapshot(), before)
	assert_eq(weather.day_plan(30), restored.day_plan(30))
	var invalid: Dictionary = before.duplicate(true)
	invalid["rng_state"] = 9007199254740993
	var current: Dictionary = restored.to_snapshot()
	assert_false(restored.restore(invalid).ok)
	assert_eq(restored.to_snapshot(), current)


func test_environment_temperature_uses_real_weather_day_night_ridge_and_cave() -> void:
	var weather := WeatherSystem.new(1)
	var snapshot: Dictionary = {
		"rng_state": "1", "plans": [["clear", "clear", "clear", "rain", "storm", "clear"]]
	}
	assert_true(weather.restore(snapshot).ok)
	assert_eq(weather.environment_temperature(480.0), 26.0)
	assert_eq(weather.environment_temperature(0.0), 18.0)
	assert_eq(weather.environment_temperature(720.0), 24.0)
	assert_eq(weather.environment_temperature(960.0, &"ridge"), 18.0)
	assert_eq(weather.environment_temperature(960.0, &"cave"), 16.0)
