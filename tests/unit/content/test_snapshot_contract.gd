extends "res://addons/gut/test.gd"


func test_operation_result_success_and_failure_contract() -> void:
	var ids: Array[StringName] = [&"instance_a"]
	var success: OperationResult = OperationResult.success(ids)
	assert_true(success.ok)
	assert_eq(success.code, &"ok")
	assert_eq(success.changed_ids, ids)
	ids.append(&"instance_b")
	assert_eq(success.changed_ids.size(), 1)
	var failure: OperationResult = OperationResult.failure(&"unknown_definition")
	assert_false(failure.ok)
	assert_eq(failure.code, &"unknown_definition")
	assert_eq(failure.changed_ids.size(), 0)


func test_positions_use_two_finite_json_numbers_and_restore_vector2() -> void:
	var position := Vector2(-12.25, 840.5)
	var encoded: Array[float] = SnapshotCodec.encode_position(position)
	assert_eq(encoded, [-12.25, 840.5])
	var decoded: SnapshotCodec.PositionResult = SnapshotCodec.decode_position(
		JSON.parse_string(JSON.stringify(encoded))
	)
	assert_true(decoded.ok)
	assert_eq(decoded.position, position)
	assert_eq(typeof(decoded.position), TYPE_VECTOR2)


func test_position_reader_rejects_missing_extra_nonfinite_or_wrong_types() -> void:
	for value: Variant in [null, [], [1], [1, 2, 3], ["1", 2], [true, 2], [INF, 2], [1, NAN]]:
		var result: SnapshotCodec.PositionResult = SnapshotCodec.decode_position(value)
		assert_false(result.ok, str(value))
		assert_eq(result.code, &"invalid_position")


func test_random_state_keeps_all_signed_64_bits_across_json() -> void:
	for state: int in [0, 9223372036854775807, -9223372036854775807 - 1, 9007199254740993]:
		var encoded: String = SnapshotCodec.encode_random_state(state)
		assert_eq(typeof(encoded), TYPE_STRING)
		assert_eq(encoded, str(state))
		var restored: SnapshotCodec.RandomStateResult = SnapshotCodec.decode_random_state(
			JSON.parse_string(JSON.stringify(encoded))
		)
		assert_true(restored.ok)
		assert_eq(restored.state, state)
		var rng := RandomNumberGenerator.new()
		rng.state = state
		var expected: int = rng.randi()
		rng.state = restored.state
		assert_eq(rng.randi(), expected)


func test_random_state_reader_rejects_lossy_or_noncanonical_values() -> void:
	for value: Variant in [null, 1, 1.0, "", "1.0", "1e3", "+1", "01", "-0", "9223372036854775808"]:
		var result: SnapshotCodec.RandomStateResult = SnapshotCodec.decode_random_state(value)
		assert_false(result.ok, str(value))
		assert_eq(result.code, &"invalid_random_state")


func test_new_events_have_unique_stable_identity() -> void:
	var seen: Dictionary[StringName, bool] = {}
	for index: int in range(256):
		var event := DomainEvent.new(&"item_collected", &"player_1", &"stack_1")
		assert_ne(event.event_id, &"")
		assert_false(seen.has(event.event_id), str(index))
		seen[event.event_id] = true
		assert_eq(event.to_snapshot().get("event_id"), String(event.event_id))
		assert_eq(event.to_snapshot().get("event_id"), event.to_snapshot().get("event_id"))


func test_event_json_roundtrip_restores_stringname_identities() -> void:
	var event := DomainEvent.new(
		&"item_collected", &"player_1", &"stack_1", {"definition_id": &"wood", "quantity": 3.0}
	)
	var snapshot: Dictionary = event.to_snapshot()
	for key: String in ["event_id", "event_type", "actor_id", "target_id"]:
		assert_eq(typeof(snapshot.get(key)), TYPE_STRING)
	var parsed: Dictionary = JSON.parse_string(JSON.stringify(snapshot))
	assert_true(DomainEvent.validate_snapshot(parsed).ok)
	var restored := DomainEvent.new()
	assert_true(restored.restore(parsed).ok)
	assert_eq(restored.event_id, event.event_id)
	assert_eq(restored.event_type, &"item_collected")
	assert_eq(restored.actor_id, &"player_1")
	assert_eq(restored.target_id, &"stack_1")
	assert_eq(typeof(restored.event_id), TYPE_STRING_NAME)
	assert_eq(typeof(restored.actor_id), TYPE_STRING_NAME)
	assert_eq(restored.to_snapshot(), snapshot)
	assert_eq(restored.parameters.get("definition_id"), "wood")


func test_event_snapshot_and_restored_parameters_do_not_alias() -> void:
	var source: Dictionary = {"nested": {"ids": ["wood"]}}
	var event := DomainEvent.new(&"collected", &"player_1", &"", source)
	source.nested.ids.append("stone")
	var snapshot: Dictionary = event.to_snapshot()
	assert_eq(snapshot.get("parameters", {}).get("nested", {}).get("ids"), ["wood"])
	var restored := DomainEvent.new()
	assert_true(restored.restore(snapshot).ok)
	if not snapshot.has("parameters"):
		return
	snapshot.parameters.nested.ids.append("fiber")
	assert_eq(event.parameters.nested.ids, ["wood"])
	assert_eq(restored.parameters.get("nested", {}).get("ids"), ["wood"])


func test_missing_event_fields_are_rejected_without_state_change() -> void:
	var event := DomainEvent.new(&"collected", &"player_1", &"stack_1", {"quantity": 2.0})
	var before: Dictionary = event.to_snapshot()
	for key: String in ["event_id", "event_type", "actor_id", "target_id", "parameters"]:
		var invalid: Dictionary = before.duplicate(true)
		invalid.erase(key)
		assert_eq(DomainEvent.validate_snapshot(invalid).code, &"invalid_event_snapshot")
		assert_false(event.restore(invalid).ok)
		assert_eq(event.to_snapshot(), before)


func test_event_identity_types_and_parameters_are_validated() -> void:
	var event := DomainEvent.new(&"collected", &"player_1", &"stack_1")
	var before: Dictionary = event.to_snapshot()
	for key: String in ["event_id", "event_type", "actor_id", "target_id"]:
		var invalid: Dictionary = before.duplicate(true)
		invalid[key] = 42
		assert_eq(DomainEvent.validate_snapshot(invalid).code, &"invalid_event_snapshot")
	for value: Variant in [null, [], {"bad": INF}, {"bad": Vector2.ONE}, {1: "bad"}]:
		var invalid: Dictionary = before.duplicate(true)
		invalid["parameters"] = value
		assert_eq(DomainEvent.validate_snapshot(invalid).code, &"invalid_event_parameters")
		assert_false(event.restore(invalid).ok)
		assert_eq(event.to_snapshot(), before)
	for key: String in ["event_id", "event_type"]:
		var invalid: Dictionary = before.duplicate(true)
		invalid[key] = ""
		assert_eq(DomainEvent.validate_snapshot(invalid).code, &"invalid_event_snapshot")


func test_world_events_allow_explicit_empty_actor_and_target() -> void:
	var event := DomainEvent.new(&"weather_changed")
	var snapshot: Dictionary = event.to_snapshot()
	assert_eq(snapshot.get("actor_id"), "")
	assert_eq(snapshot.get("target_id"), "")
	assert_true(DomainEvent.validate_snapshot(snapshot).ok)
