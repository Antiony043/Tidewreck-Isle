class_name PersonalActionState
extends RefCounted

const ACTION_TYPES: Array[String] = [
	"treatment",
	"medicate",
	"apply_scent",
	"eat",
	"drink",
	"search",
	"skin",
	"craft",
	"build",
	"garden",
	"transfer_water",
	"facility_craft",
	"load_fuel",
	"load_bait",
	"snare_hunt",
	"dismantle",
	"repair_facility",
	"contact",
	"board",
	"install",
	"sleep",
	"tend_fire",
	"fell_tree",
	"mine"
]

var action_id: StringName = &""
var action_type: StringName = &""
var actor_id: StringName = &""
var target_instance_id: StringName = &""
var parameters: Dictionary = {}
var remaining_duration: float = 0.0
var total_duration: float = 0.0
var clock_unit: StringName = &"game_minutes"
var reservations: Array[Dictionary] = []
var settled: bool = false


func _init(
	type: StringName = &"",
	actor: StringName = &"",
	target: StringName = &"",
	duration: float = 0.0,
	unit: StringName = &"game_minutes"
) -> void:
	action_id = StringName(Crypto.new().generate_random_bytes(16).hex_encode())
	action_type = type
	actor_id = actor
	target_instance_id = target
	remaining_duration = duration
	total_duration = duration
	clock_unit = unit


func progress_ratio() -> float:
	return (
		1.0
		if total_duration <= 0.0
		else clampf(1.0 - remaining_duration / total_duration, 0.0, 1.0)
	)


func advance(real_seconds: float, game_minutes: float) -> void:
	if settled or not _nonnegative_number(real_seconds) or not _nonnegative_number(game_minutes):
		return
	remaining_duration = maxf(
		0.0, remaining_duration - (real_seconds if clock_unit == &"real_seconds" else game_minutes)
	)


func to_snapshot() -> Dictionary:
	return {
		"action_id": String(action_id),
		"action_type": String(action_type),
		"actor_id": String(actor_id),
		"target_instance_id": String(target_instance_id),
		"parameters": SnapshotCodec.json_copy(parameters),
		"remaining_duration": remaining_duration,
		"total_duration": total_duration,
		"clock_unit": String(clock_unit),
		"reservations": SnapshotCodec.json_copy(reservations),
		"settled": settled
	}


func restore(snapshot: Dictionary) -> OperationResult:
	var result := validate_snapshot(snapshot)
	if not result.ok:
		return result
	for field: String in [
		"action_id", "action_type", "actor_id", "target_instance_id", "clock_unit"
	]:
		set(field, StringName(snapshot[field]))
	parameters = snapshot.parameters.duplicate(true)
	reservations.assign(snapshot.reservations.duplicate(true))
	remaining_duration = float(snapshot.remaining_duration)
	# Older saves keep their exact remaining time; their visual bar starts at this point.
	total_duration = float(snapshot.get("total_duration", remaining_duration))
	settled = snapshot.settled
	return OperationResult.success([action_id])


static func validate_snapshot(snapshot: Dictionary) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_personal_action")
	for field: String in [
		"action_id", "action_type", "actor_id", "target_instance_id", "clock_unit"
	]:
		if not snapshot.get(field) is String:
			return invalid
	for field: String in ["action_id", "actor_id"]:
		if snapshot[field].strip_edges().is_empty():
			return invalid
	if (
		snapshot.action_type not in ACTION_TYPES
		or snapshot.clock_unit not in ["real_seconds", "game_minutes"]
	):
		return invalid
	if (
		not _nonnegative_number(snapshot.get("remaining_duration"))
		or not snapshot.get("settled") is bool
	):
		return invalid
	if (
		snapshot.has("total_duration")
		and (
			not _nonnegative_number(snapshot.total_duration)
			or float(snapshot.total_duration) < float(snapshot.remaining_duration)
		)
	):
		return invalid
	if (
		not snapshot.get("parameters") is Dictionary
		or not SnapshotCodec.is_json_value(snapshot.parameters)
	):
		return invalid
	if (
		not snapshot.get("reservations") is Array
		or not SnapshotCodec.is_json_value(snapshot.reservations)
	):
		return invalid
	var seen: Dictionary = {}
	for reservation: Variant in snapshot.reservations:
		if not reservation is Dictionary:
			return invalid
		for field: String in ["material_instance_id", "source_container_id", "action_id"]:
			if not reservation.get(field) is String or reservation[field].strip_edges().is_empty():
				return invalid
		if (
			reservation.action_id != snapshot.action_id
			or not _nonnegative_number(reservation.get("quantity"))
			or float(reservation.quantity) == 0.0
		):
			return invalid
		if seen.has(reservation.material_instance_id):
			return invalid
		seen[reservation.material_instance_id] = true
	return OperationResult.success()


static func _nonnegative_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) >= 0.0
