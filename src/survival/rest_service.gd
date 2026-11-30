class_name RestService
extends RefCounted

var state: SurvivalState


func _init(initial_state: SurvivalState) -> void:
	state = initial_state


func validate_start(
	bed_id: StringName, context: Dictionary, minutes: float = 480.0
) -> OperationResult:
	if not _bed_available(bed_id, context):
		return OperationResult.failure(&"bed_unavailable")
	if not SurvivalState.finite_nonnegative(minutes) or minutes <= 0.0:
		return OperationResult.failure(&"invalid_duration")
	if state.health <= 0.0 or state.bleeding_layers() > 0:
		return OperationResult.failure(&"injured")
	if state.satiety <= 20.0 or state.hydration <= 20.0:
		return OperationResult.failure(&"needs_food_or_water")
	if context.get("alert_enemy_within_24m", false):
		return OperationResult.failure(&"enemy_alert")
	return (
		OperationResult.success()
		if can_continue(bed_id, context)
		else OperationResult.failure(&"unsafe_bed")
	)


func can_continue(bed_id: StringName, context: Dictionary) -> bool:
	return (
		_bed_available(bed_id, context)
		and state.health > 0.0
		and state.bleeding_layers() == 0
		and not context.get("injured", false)
		and not context.get("storm_intrusion", false)
		and not context.get("enemy_within_16m", false)
	)


func _bed_available(bed_id: StringName, context: Dictionary) -> bool:
	return (
		bed_id != &""
		and context.get("bed_available", false)
		and String(context.get("bed_id", "")) == String(bed_id)
	)
