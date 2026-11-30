class_name SurvivalSystem
extends RefCounted

signal died

var state: SurvivalState
var rules: SurvivalRules


func _init(initial_state: SurvivalState, initial_rules: SurvivalRules) -> void:
	state = initial_state
	rules = initial_rules


func advance(
	real_seconds: float, game_minutes_delta: float, activity: StringName, environment: Dictionary
) -> void:
	if (
		not SurvivalState.finite_nonnegative(real_seconds)
		or not SurvivalState.finite_nonnegative(game_minutes_delta)
	):
		return
	if state.health <= 0.0:
		_report_death()
		return
	_advance_injury_timers(0.0)
	var remaining: float = game_minutes_delta
	if remaining == 0.0:
		_advance_stamina(real_seconds, activity, environment)
	while remaining > 0.000000001 and state.health > 0.0:
		var step: float = minf(1.0, remaining)
		var sleeping: bool = activity == &"sleep"
		var satiety_rate: float = (
			-(rules.satiety_sleep_per_hour if sleeping else rules.satiety_awake_per_hour) / 60.0
		)
		var hydration_rate: float = (
			-(rules.hydration_sleep_per_hour if sleeping else rules.hydration_awake_per_hour) / 60.0
		)
		if activity == &"sprint":
			satiety_rate *= rules.sprint_consumption_multiplier
			hydration_rate *= rules.sprint_consumption_multiplier
		if state.poison_minutes > 0.0:
			hydration_rate *= 1.5
		# Split at resource/health thresholds, wound transitions and expiring treatments.
		for threshold: float in [0.0, 20.0, 40.0]:
			step = _until_boundary(step, state.satiety, satiety_rate, threshold)
			step = _until_boundary(step, state.hydration, hydration_rate, threshold)
		var rest_rate: float = (
			(rules.rest_sleep_per_hour if sleeping else -rules.rest_awake_per_hour) / 60.0
		)
		for threshold: float in [0.0, 20.0, 100.0]:
			step = _until_boundary(step, state.rest, rest_rate, threshold)
		for timer: float in [state.poison_minutes, state.sprain_minutes, state.ointment_minutes]:
			if timer > 0.000000001:
				step = minf(step, timer)
		for wound: Dictionary in state.wounds:
			if not wound.clean and not wound.infection_triggered:
				step = _until_boundary(step, float(wound.age_minutes), 1.0, 180.0)
		var wet_rate: float = _wet_rate(environment)
		for threshold: float in [0.0, 60.0, 100.0]:
			step = _until_boundary(step, state.wetness, wet_rate, threshold)
		var temperature: float = felt_temperature(environment)
		if wet_rate > 0.0 and absf(state.wetness - 60.0) < 0.000000001:
			temperature = felt_temperature(environment, 60.00000001)
		if absf(temperature - 14.0) < 0.000000001:
			temperature = 14.0
		# Within each segment wetness is linear, so cold accumulation is quadratic.
		var temp_rate: float = -wet_rate * 0.1
		step = _until_boundary(step, temperature, temp_rate, 14.0)
		var cold_rate: float = (
			4.0 * (14.0 - temperature) / 60.0
			if temperature < 14.0 or (temperature == 14.0 and temp_rate < 0.0)
			else -10.0 / 60.0
		)
		var cold_accel: float = -4.0 * temp_rate / 60.0 if cold_rate >= 0.0 else 0.0
		for threshold: float in [0.0, 60.0, 90.0, 100.0]:
			step = _until_cold_boundary(step, cold_rate, cold_accel, threshold)
		var health_rate: float = -3.0 * state.bleeding_layers() / 60.0
		if state.satiety <= 0.000000001:
			health_rate -= 2.0 / 60.0
		if state.hydration <= 0.000000001:
			health_rate -= 8.0 / 60.0
		if state.cold_stress >= 90.0 - 0.000000001 and cold_rate >= 0.0:
			health_rate -= 4.0 / 60.0
		elif state.cold_stress > 90.0 + 0.000000001:
			health_rate -= 4.0 / 60.0
		if state.infected:
			health_rate -= 2.0 / 60.0
		if state.poison_minutes > 0.0:
			health_rate -= 1.0 / 60.0
		if state.ointment_minutes > 0.0:
			health_rate += 3.0 / 60.0
		if (
			activity in [&"sleep", &"rest"]
			and state.satiety > 40.000000001
			and state.hydration > 40.000000001
			and state.bleeding_layers() == 0
			and not state.infected
		):
			health_rate += (4.0 if environment.get("medical_rest", false) else 2.0) / 60.0
		step = _until_boundary(step, state.health, health_rate, 0.0)
		state.health = clampf(state.health + health_rate * step, 0.0, 100.0)
		state.satiety = clampf(state.satiety + satiety_rate * step, 0.0, 100.0)
		state.hydration = clampf(state.hydration + hydration_rate * step, 0.0, 100.0)
		state.rest = clampf(
			(
				state.rest
				+ (
					(rules.rest_sleep_per_hour if sleeping else -rules.rest_awake_per_hour)
					* step
					/ 60.0
				)
			),
			0.0,
			100.0
		)
		state.wetness = clampf(state.wetness + wet_rate * step, 0.0, 100.0)
		state.cold_stress = clampf(
			state.cold_stress + cold_rate * step + 0.5 * cold_accel * step * step, 0.0, 100.0
		)
		_advance_stamina(real_seconds * step / game_minutes_delta, activity, environment)
		state.stamina = minf(state.stamina, stamina_limit())
		_advance_injuries(step)
		remaining -= step
	_report_death()


func stamina_limit() -> float:
	var limit: float = 100.0
	if state.rest <= 20.0:
		limit *= 0.7
	if state.satiety <= 20.0:
		limit *= 0.85
	if state.hydration <= 20.0:
		limit *= 0.75
	if state.cold_stress >= 60.0:
		limit *= 0.8
	return maxf(35.0, limit)


func speed_multiplier(overburdened: bool = false) -> float:
	var multiplier: float = 0.75 if overburdened else 1.0
	if state.rest <= 0.0:
		multiplier *= 0.8
	if state.sprain_minutes > 0.0:
		multiplier *= 0.85
	return multiplier


func can_sprint(overburdened: bool = false) -> bool:
	return state.health > 0.0 and state.stamina > 0.0 and not overburdened


func felt_temperature(environment: Dictionary, wetness_override: float = -1.0) -> float:
	var wetness: float = state.wetness if wetness_override < 0.0 else wetness_override
	var temperature: float = float(environment.get("temperature", 26.0))
	var clothing: float = 0.0
	match String(environment.get("clothing", "")):
		"ordinary":
			clothing = 2.0
		"poncho":
			clothing = 4.0
	if clothing > 0.0 and wetness > 60.0:
		clothing = 1.0
	var shelter: float = 0.0
	match String(environment.get("shelter", "")):
		"shelter":
			shelter = 3.0
		"hut":
			shelter = 6.0
	return (
		temperature
		- wetness * 0.1
		+ clothing
		+ shelter
		+ (10.0 if environment.get("near_fire", false) else 0.0)
	)


func apply_effect(effect_id: StringName) -> OperationResult:
	if state.health <= 0.0:
		return OperationResult.failure(&"dead")
	if effect_id == &"scent_pouch":
		if state.scent_minutes > 0.0:
			return OperationResult.failure(&"effect_active")
		state.scent_minutes = 240.0
		return OperationResult.success([&"player_1"])
	if not rules.consumption_effects.has(String(effect_id)):
		return OperationResult.failure(&"unknown_effect")
	var effect: Dictionary = rules.consumption_effects[String(effect_id)]
	for field: String in effect:
		set_state_percent(field, float(effect[field]))
	return OperationResult.success([&"player_1"])


func set_state_percent(field: String, delta: float) -> void:
	if field in SurvivalState.PERCENT_FIELDS and is_finite(delta):
		state.set(field, clampf(float(state.get(field)) + delta, 0.0, 100.0))


func _advance_stamina(seconds: float, activity: StringName, environment: Dictionary) -> void:
	if activity == &"guard":
		state.stamina = maxf(0.0, state.stamina - seconds * 4.0)
		state.stamina_idle_seconds = 0.0
	elif activity == &"sprint":
		var cost_multiplier: float = 2.0 if environment.get("shallow_water", false) else 1.0
		state.stamina = maxf(
			0.0, state.stamina - rules.stamina_sprint_per_second * cost_multiplier * seconds
		)
		state.stamina_idle_seconds = 0.0
	else:
		var previous: float = state.stamina_idle_seconds
		state.stamina_idle_seconds = minf(rules.stamina_recovery_delay_seconds, previous + seconds)
		var recovery: float = maxf(
			0.0, seconds - maxf(0.0, rules.stamina_recovery_delay_seconds - previous)
		)
		state.stamina = minf(
			stamina_limit(),
			(
				state.stamina
				+ recovery * rules.stamina_recovery_per_second * (0.8 if state.infected else 1.0)
			)
		)


func _wet_rate(environment: Dictionary) -> float:
	# Arithmetic residue must not delay a clamp or a clothing threshold transition.
	if absf(state.wetness) < 0.000000001:
		state.wetness = 0.0
	elif absf(state.wetness - 60.0) < 0.000000001:
		state.wetness = 60.0
	elif absf(state.wetness - 100.0) < 0.000000001:
		state.wetness = 100.0
	var rate: float = -20.0
	if environment.get("shallow_water", false):
		rate = 50.0
	elif environment.get("rain", false) and String(environment.get("shelter", "")).is_empty():
		rate = (
			30.0
			* (
				rules.poncho_rain_multiplier
				if String(environment.get("clothing", "")) == "poncho"
				else 1.0
			)
		)
	if environment.get("near_fire", false):
		rate = -60.0
	if (state.wetness <= 0.0 and rate < 0.0) or (state.wetness >= 100.0 and rate > 0.0):
		return 0.0
	return rate / 60.0


func _advance_injuries(minutes: float) -> void:
	_advance_injury_timers(minutes)
	for wound: Dictionary in state.wounds:
		wound.age_minutes = minf(1440.0, float(wound.age_minutes) + minutes)
		if (
			not wound.clean
			and not wound.infection_triggered
			and wound.age_minutes >= 180.0 - 0.000000001
		):
			wound.infection_triggered = true
			state.infected = true


func _advance_injury_timers(minutes: float) -> void:
	for timer: String in ["poison_minutes", "sprain_minutes", "ointment_minutes", "scent_minutes"]:
		var remaining: float = maxf(0.0, float(state.get(timer)) - minutes)
		state.set(timer, 0.0 if remaining <= 0.000000001 else remaining)


func _report_death() -> void:
	if state.health <= 0.0 and not state.death_reported:
		state.health = 0.0
		state.death_reported = true
		died.emit()


func _until_boundary(step: float, value: float, rate: float, boundary: float) -> float:
	if rate != 0.0:
		var crossing: float = (boundary - value) / rate
		if crossing > 0.000000001:
			return minf(step, crossing)
	return step


func _until_cold_boundary(step: float, rate: float, acceleration: float, boundary: float) -> float:
	if acceleration == 0.0:
		return _until_boundary(step, state.cold_stress, rate, boundary)
	var discriminant: float = rate * rate - 2.0 * acceleration * (state.cold_stress - boundary)
	if discriminant < 0.0:
		return step
	for crossing: float in [
		(-rate + sqrt(discriminant)) / acceleration, (-rate - sqrt(discriminant)) / acceleration
	]:
		if crossing > 0.000000001:
			step = minf(step, crossing)
	return step
