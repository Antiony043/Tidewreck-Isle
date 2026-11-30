class_name InjuryService
extends RefCounted

signal damaged(actual_damage: float)

var state: SurvivalState
var equipment: EquipmentService


func _init(initial_state: SurvivalState) -> void:
	state = initial_state


func receive_hit(damage: float, cut: bool = false, heavy: bool = false) -> OperationResult:
	if not SurvivalState.finite_nonnegative(damage) or state.health <= 0.0:
		return OperationResult.failure(&"invalid_damage")
	var protected := equipment.absorb_hit(damage) if equipment != null else damage
	var actual: float = minf(state.health, protected)
	state.health -= actual
	if cut and actual >= 12.0 and state.bleeding_layers() < 2:
		state.wounds.append(
			{
				"wound_id": Crypto.new().generate_random_bytes(16).hex_encode(),
				"bleeding": true,
				"clean": false,
				"age_minutes": 0.0,
				"infection_triggered": false
			}
		)
	if heavy and actual >= 15.0:
		state.sprain_minutes = 240.0
	if actual > 0.0:
		damaged.emit(actual)
	return OperationResult.success([&"player_1"])


## Rule settlement only. The inventory owner must validate and atomically consume
## reserved materials before invoking this; there is no player-facing free treatment.
func apply_treatment(treatment: StringName) -> OperationResult:
	if state.health <= 0.0:
		return OperationResult.failure(&"dead")
	match treatment:
		&"clean":
			for wound: Dictionary in state.wounds:
				wound.clean = true
		&"bandage":
			for wound: Dictionary in state.wounds:
				if wound.bleeding:
					wound.bleeding = false
					break
		&"ointment":
			if state.ointment_minutes > 0.0:
				return OperationResult.failure(&"effect_active")
			state.infected = false
			state.ointment_minutes = 240.0
		&"antibiotic":
			state.infected = false
		&"herbal_tea":
			state.poison_minutes = minf(state.poison_minutes, 60.0)
		&"splint":
			state.sprain_minutes = 0.0
		_:
			return OperationResult.failure(&"unknown_treatment")
	return OperationResult.success([&"player_1"])


func can_medicate(treatment: StringName) -> OperationResult:
	if state.health <= 0:
		return OperationResult.failure(&"dead")
	var reason: StringName = &""
	match treatment:
		&"ointment":
			if state.ointment_minutes > 0:
				reason = &"effect_active"
			elif not state.infected and state.health >= 100:
				reason = &"treatment_not_needed"
		&"antibiotic":
			if not state.infected:
				reason = &"treatment_not_needed"
		&"splint":
			if state.sprain_minutes <= 0:
				reason = &"treatment_not_needed"
		_:
			reason = &"unknown_treatment"
	return OperationResult.success() if reason == &"" else OperationResult.failure(reason)


func poison() -> void:
	if state.health > 0.0:
		state.poison_minutes = 360.0


func wound_for_treatment(id: StringName, treatment: StringName) -> Dictionary:
	for wound: Dictionary in state.wounds:
		if String(wound.wound_id) == String(id):
			if (
				(treatment == &"bandage" and wound.bleeding)
				or (treatment == &"clean" and not wound.clean)
			):
				return wound
	return {}


func treat_wound(id: StringName, treatment: StringName) -> OperationResult:
	var wound := wound_for_treatment(id, treatment)
	if wound.is_empty():
		return OperationResult.failure(&"wound_unavailable")
	if treatment == &"bandage":
		wound.bleeding = false
	else:
		wound.clean = true
	return OperationResult.success([id])


func request_treatment(_treatment: StringName) -> OperationResult:
	return OperationResult.failure(&"material_service_unavailable")
