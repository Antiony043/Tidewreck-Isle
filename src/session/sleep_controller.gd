class_name SleepController
extends RefCounted

signal ended(reason: StringName)

var before_rest: Callable
var rules: RestService
var action: PersonalActionState
var time_scale: float = 1.0


func _init(rest_rules: RestService) -> void:
	rules = rest_rules


func start_sleep(
	bed_id: StringName, context: Dictionary, minutes: float = 480.0
) -> OperationResult:
	if action != null:
		return OperationResult.failure(&"action_busy")
	var result := rules.validate_start(bed_id, context, minutes)
	if not result.ok:
		return result
	if before_rest.is_valid():
		result = before_rest.call()
		if not result.ok:
			return result
	action = PersonalActionState.new(&"sleep", &"player_1", bed_id, minutes)
	time_scale = 12.0
	return OperationResult.success([action.action_id])


func check_continuation(context: Dictionary) -> void:
	if action != null and not rules.can_continue(action.target_instance_id, context):
		wake(&"storm" if context.get("storm_intrusion", false) else &"unsafe")


func restore_sleep(snapshot: Dictionary, context: Dictionary) -> OperationResult:
	var candidate := PersonalActionState.new()
	var result := candidate.restore(snapshot)
	if not result.ok:
		return result
	if (
		candidate.action_type != &"sleep"
		or candidate.actor_id != &"player_1"
		or candidate.target_instance_id == &""
		or candidate.clock_unit != &"game_minutes"
		or not candidate.reservations.is_empty()
	):
		return OperationResult.failure(&"invalid_sleep_action")
	time_scale = 1.0
	action = candidate
	if candidate.settled or not rules.can_continue(candidate.target_instance_id, context):
		wake()
	else:
		time_scale = 12.0
	return OperationResult.success()


func advance(real_seconds: float, game_minutes: float) -> void:
	if action == null:
		return
	action.advance(real_seconds, game_minutes)
	if action.remaining_duration <= 0.000000001:
		action.remaining_duration = 0.0
		action.settled = true
		wake(&"rested")


func wake(reason: StringName = &"canceled") -> void:
	var was_sleeping := action != null
	action = null
	time_scale = 1.0
	if was_sleeping:
		ended.emit(reason)
