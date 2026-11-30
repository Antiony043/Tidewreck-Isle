class_name DomainEvent
extends RefCounted

## Preserve this identity on restore; a new committed action gets a new event.
var event_id: StringName:
	get:
		return _event_id
var event_type: StringName = &""
var actor_id: StringName = &""
var target_id: StringName = &""
var parameters: Dictionary = {}

var _event_id: StringName


func _init(
	type: StringName = &"",
	actor: StringName = &"",
	target: StringName = &"",
	params: Dictionary = {}
) -> void:
	_event_id = StringName(Crypto.new().generate_random_bytes(16).hex_encode())
	event_type = type
	actor_id = actor
	target_id = target
	parameters = params.duplicate(true)


func to_snapshot() -> Dictionary:
	return {
		"event_id": String(event_id),
		"event_type": String(event_type),
		"actor_id": String(actor_id),
		"target_id": String(target_id),
		"parameters": SnapshotCodec.json_copy(parameters),
	}


static func validate_snapshot(snapshot: Dictionary) -> OperationResult:
	for key: String in ["event_id", "event_type", "actor_id", "target_id", "parameters"]:
		if not snapshot.has(key):
			return OperationResult.failure(&"invalid_event_snapshot")
	for key: String in ["event_id", "event_type", "actor_id", "target_id"]:
		if not snapshot[key] is String:
			return OperationResult.failure(&"invalid_event_snapshot")
	for key: String in ["event_id", "event_type"]:
		if snapshot[key].strip_edges().is_empty():
			return OperationResult.failure(&"invalid_event_snapshot")
	if (
		not snapshot.parameters is Dictionary
		or not SnapshotCodec.is_json_value(snapshot.parameters)
	):
		return OperationResult.failure(&"invalid_event_parameters")
	return OperationResult.success()


func restore(snapshot: Dictionary) -> OperationResult:
	var result: OperationResult = validate_snapshot(snapshot)
	if not result.ok:
		return result
	_event_id = StringName(snapshot.event_id)
	event_type = StringName(snapshot.event_type)
	actor_id = StringName(snapshot.actor_id)
	target_id = StringName(snapshot.target_id)
	parameters = snapshot.parameters.duplicate(true)
	return OperationResult.success([event_id])
