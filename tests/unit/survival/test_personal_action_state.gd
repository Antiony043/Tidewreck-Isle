extends "res://addons/gut/test.gd"


func test_unique_stable_id_and_timer_never_implicitly_settles() -> void:
	var action := PersonalActionState.new(&"treatment", &"player_1", &"", 3.0)
	var second := PersonalActionState.new(&"search", &"player_1", &"crate", 2.0, &"real_seconds")
	assert_ne(action.action_id, &"")
	assert_ne(action.action_id, second.action_id)
	var identity: StringName = action.action_id
	action.advance(99.0, 1.0)
	assert_eq(action.remaining_duration, 2.0)
	second.advance(1.0, 99.0)
	assert_eq(second.remaining_duration, 1.0)
	action.advance(99.0, 99.0)
	action.advance(99.0, 99.0)
	assert_eq(action.remaining_duration, 0.0)
	assert_false(action.settled)
	assert_eq(action.action_id, identity)


func test_action_json_deep_isolation_and_reservations_belong_to_action() -> void:
	var action := PersonalActionState.new(&"treatment", &"player_1", &"", 3.0)
	action.parameters = {"type": &"bandage", "nested": {"ids": ["one"]}}
	action.reservations = [
		{
			"material_instance_id": "bandage_1",
			"source_container_id": "bag",
			"quantity": 1.0,
			"action_id": String(action.action_id)
		}
	]
	var snapshot: Dictionary = action.to_snapshot()
	assert_eq(typeof(snapshot.get("action_id")), TYPE_STRING)
	var restored := PersonalActionState.new()
	assert_true(restored.restore(JSON.parse_string(JSON.stringify(snapshot))).ok)
	assert_eq(restored.to_snapshot(), snapshot)
	for field: String in ["remaining_duration", "clock_unit", "reservations", "action_id"]:
		var invalid: Dictionary = snapshot.duplicate(true)
		invalid[field] = -1.0 if field == "remaining_duration" else "bad"
		assert_false(restored.restore(invalid).ok)
		assert_eq(restored.to_snapshot(), snapshot)
	if not snapshot.has("reservations"):
		return
	var invalid: Dictionary = snapshot.duplicate(true)
	invalid.reservations[0].action_id = "another_action"
	assert_false(restored.restore(invalid).ok)
	action.parameters.nested.ids.append("two")
	assert_eq(restored.parameters.get("nested", {}).get("ids"), ["one"])


func test_nonfinite_or_negative_action_time_does_not_advance() -> void:
	var action := PersonalActionState.new(&"search", &"player_1", &"crate", 3.0)
	for delta: float in [-1.0, NAN, INF]:
		action.advance(delta, 1.0)
		action.advance(1.0, delta)
	assert_eq(action.remaining_duration, 3.0)


func test_reservation_extra_values_must_also_be_valid_json() -> void:
	var action := PersonalActionState.new(&"treatment", &"player_1", &"", 3.0)
	action.reservations = [
		{
			"material_instance_id": "b1",
			"source_container_id": "bag",
			"quantity": 1.0,
			"action_id": String(action.action_id)
		}
	]
	var snapshot: Dictionary = action.to_snapshot()
	var before: Dictionary = action.to_snapshot()
	snapshot.reservations[0]["extra"] = INF
	assert_false(action.restore(snapshot).ok)
	assert_eq(action.to_snapshot(), before)
