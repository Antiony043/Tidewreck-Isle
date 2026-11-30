class_name WeatherSystem
extends RefCounted

var rules: WeatherRules
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _plans: Array[Array] = []


func _init(seed_value: int = 0, initial_rules: WeatherRules = null) -> void:
	rules = initial_rules if initial_rules != null else WeatherRules.new()
	_rng.seed = seed_value


func day_plan(day: int) -> Array[StringName]:
	var result: Array[StringName] = []
	if day < 0:
		return result
	while _plans.size() <= day:
		_generate_day()
	for entry: String in _plans[day]:
		result.append(StringName(entry))
	return result


func weather_at(minutes: float) -> StringName:
	if not is_finite(minutes) or minutes < 0.0:
		return &"clear"
	return day_plan(int(minutes / 1440.0))[int(fmod(minutes, 1440.0) / 240.0)]


## Negative denotes dry or ordinary rain. Adjacent storm slots are one continuous storm.
func storm_elapsed(minutes: float) -> float:
	if weather_at(minutes) != &"storm":
		return -1.0
	var start := floorf(minutes / 240.0) * 240.0
	while start >= 240.0 and weather_at(start - 1.0) == &"storm":
		start -= 240.0
	return minutes - start


func is_daylight(minutes: float) -> bool:
	var minute := fposmod(minutes, 1440.0)
	return minute >= 360.0 and minute < 1140.0


func environment_temperature(minutes: float, region: StringName = &"coast") -> float:
	if region == &"cave":
		return 16.0
	var temperature: float = 26.0 if is_daylight(minutes) else 18.0
	match weather_at(minutes):
		&"rain":
			temperature -= 2.0
		&"storm":
			temperature -= 4.0
	return temperature - (4.0 if region == &"ridge" else 0.0)


func to_snapshot() -> Dictionary:
	return {
		"rng_state": SnapshotCodec.encode_random_state(_rng.state), "plans": _plans.duplicate(true)
	}


func restore(snapshot: Dictionary) -> OperationResult:
	var random_state := SnapshotCodec.decode_random_state(snapshot.get("rng_state"))
	if not random_state.ok or not snapshot.get("plans") is Array:
		return OperationResult.failure(&"invalid_weather_snapshot")
	var storms: int = 0
	var rain_days: Array[bool] = []
	var rescue_days: Array[bool] = []
	for plan: Variant in snapshot.plans:
		if not plan is Array or plan.size() != 6:
			return OperationResult.failure(&"invalid_weather_snapshot")
		var rain: bool = false
		for weather: Variant in plan:
			if not weather is String or weather not in ["clear", "rain", "storm"]:
				return OperationResult.failure(&"invalid_weather_snapshot")
			storms = storms + 1 if weather == "storm" else 0
			if storms > 2:
				return OperationResult.failure(&"invalid_weather_snapshot")
			rain = rain or weather != "clear"
		rain_days.append(rain)
		rescue_days.append(plan[1] == "clear" and plan[2] == "clear")
		var size: int = rain_days.size()
		if (
			size >= 3
			and (
				not (rain_days[size - 1] or rain_days[size - 2] or rain_days[size - 3])
				or not (rescue_days[size - 1] or rescue_days[size - 2] or rescue_days[size - 3])
			)
		):
			return OperationResult.failure(&"invalid_weather_snapshot")
	_plans.assign(snapshot.plans.duplicate(true))
	_rng.state = random_state.state
	return OperationResult.success()


func _generate_day() -> void:
	var plan: Array = []
	var storms: int = 0
	if not _plans.is_empty():
		for index: int in range(5, -1, -1):
			if _plans.back()[index] != "storm":
				break
			storms += 1
	var total: int = rules.clear_weight + rules.rain_weight + rules.storm_weight
	for index: int in range(6):
		var draw: int = _rng.randi_range(0, maxi(1, total) - 1)
		var weather: String = (
			"clear"
			if draw < rules.clear_weight
			else ("rain" if draw < rules.clear_weight + rules.rain_weight else "storm")
		)
		if weather == "storm" and storms >= 2:
			weather = "rain"
		storms = storms + 1 if weather == "storm" else 0
		plan.append(weather)
	if _plans.size() >= 2:
		var rain: bool = false
		var rescue: bool = false
		for previous: Array in [_plans[-2], _plans[-1]]:
			rain = rain or "rain" in previous or "storm" in previous
			rescue = rescue or (previous[1] == "clear" and previous[2] == "clear")
		if not rescue:
			plan[1] = "clear"
			plan[2] = "clear"
		if not rain and "rain" not in plan and "storm" not in plan:
			plan[3] = "rain"
	_plans.append(plan)
