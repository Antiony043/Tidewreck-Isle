extends GutTest

const Events := preload("res://src/session/camp_events.gd")
var _signals: Array[Dictionary] = []


func before_each() -> void:
	_signals.clear()


func _events():
	var events := Events.new()
	add_child_autofree(events)
	events.warn.connect(
		func(event: Dictionary) -> void: _signals.append({"signal": "warn", "event": event})
	)
	events.start.connect(
		func(event: Dictionary) -> void: _signals.append({"signal": "start", "event": event})
	)
	events.withdraw.connect(
		func(event: Dictionary) -> void: _signals.append({"signal": "withdraw", "event": event})
	)
	return events


func _offer(events, at: float, kind: StringName = &"scout") -> OperationResult:
	var ids: Array[StringName] = [&"human_village_s01_1", &"human_village_a01_1"]
	if kind == &"pack":
		ids = [&"wild_dog_forest_01_s01_1", &"wild_dog_forest_01_s02_1"]
	return events.offer(kind, &"facility_lamp", Vector2(400, 800), ids, at)


func test_night_memory_warns_at_next_six_then_waits_four_hours() -> void:
	var events = _events()
	assert_true(_offer(events, 1320.0).ok)
	assert_eq(events.phase, &"pending")
	assert_eq(_signals.size(), 0)
	events.advance_to(1799.999, true)
	assert_eq(_signals.size(), 0)
	events.advance_to(1800.0, true)
	assert_eq(events.phase, &"warned")
	assert_eq(_signals.size(), 1)
	if _signals.size() != 1:
		return
	assert_eq(_signals[0].event.at, 1800.0)
	assert_eq(_signals[0].event.ready_at, 2040.0)
	events.advance_to(2039.999, true)
	assert_false(events.can_damage())
	events.advance_to(2040.0, true)
	assert_eq(events.phase, &"active")
	assert_true(events.can_damage())


func test_large_step_and_partitioned_step_have_same_deadline_and_cooldown() -> void:
	var large = _events()
	var small = _events()
	assert_true(_offer(large, 480.0).ok)
	assert_true(_offer(small, 480.0).ok)
	large.advance_to(1000.0, true)
	for minute: int in range(481, 1001):
		small.advance_to(float(minute), true)
	assert_eq(large.phase, &"idle")
	assert_eq(large.to_snapshot(), small.to_snapshot())
	assert_eq(large.to_snapshot().cooldown_until, 5220.0)
	assert_eq(
		_signals.filter(func(row: Dictionary) -> bool: return row.signal == "start").size(), 2
	)
	assert_eq(
		_signals.filter(func(row: Dictionary) -> bool: return row.signal == "withdraw").size(), 2
	)


func test_absent_ready_waits_twenty_four_hours_and_never_authorises_damage() -> void:
	var events = _events()
	_offer(events, 480.0, &"pack")
	events.advance_to(720.0, false)
	assert_eq(events.phase, &"warned")
	assert_false(events.can_damage())
	events.advance_to(2159.999, false)
	assert_eq(events.phase, &"warned")
	events.advance_to(2160.0, false)
	assert_eq(events.phase, &"idle")
	assert_eq(_signals.size(), 2)
	if _signals.size() != 2:
		return
	assert_eq(_signals[1].signal, "withdraw")
	assert_eq(_signals[1].event.reason, "absent")
	assert_eq(_signals[1].event.at, 2160.0)
	assert_eq(events.to_snapshot().cooldown_until, 6480.0)


func test_synchronous_callbacks_observe_committed_phase_and_same_ids_once() -> void:
	var events = _events()
	events.warn.connect(
		func(event: Dictionary) -> void:
			assert_eq(events.phase, &"warned")
			events.advance_to(event.at, true)
	)
	events.start.connect(
		func(event: Dictionary) -> void:
			assert_eq(events.phase, &"active")
			events.advance_to(event.at, true)
	)
	events.withdraw.connect(
		func(_event: Dictionary) -> void:
			assert_eq(events.phase, &"idle")
			events.finish(&"duplicate")
	)
	_offer(events, 480.0)
	events.advance_to(900.0, true)
	assert_eq(
		_signals.map(func(row: Dictionary) -> String: return row.signal),
		["warn", "start", "withdraw"]
	)
	if _signals.size() != 3:
		return
	assert_eq(_signals[0].event.participants, _signals[1].event.participants)
	assert_eq(_signals[1].event.participants, _signals[2].event.participants)


func test_restore_pending_warned_waiting_and_active_is_atomic_without_replayed_orders() -> void:
	for stage: String in ["pending", "warned", "waiting", "active"]:
		var original = _events()
		_offer(original, 1320.0 if stage == "pending" else 480.0)
		if stage == "waiting":
			original.advance_to(1000.0, false)
		elif stage == "active":
			original.advance_to(750.0, true)
		var data: Dictionary = JSON.parse_string(JSON.stringify(original.to_snapshot()))
		var loaded = _events()
		var count := _signals.size()
		var restored: OperationResult = loaded.restore(data, data.now)
		assert_true(restored.ok, stage)
		assert_eq(loaded.to_snapshot(), data, stage)
		assert_eq(_signals.size(), count, "restore must not replay orders")
		assert_false(loaded.can_damage(), "world presence must be supplied after restore")
		if restored.ok and stage == "active":
			loaded.advance_to(data.now, true)
			assert_true(loaded.can_damage())
			assert_eq(_signals.size(), count)
			loaded.advance_to(900.0, true)
			assert_eq(loaded.phase, &"idle")
		if restored.ok and stage in ["warned", "waiting"]:
			assert_true(not loaded.journal_line().is_empty())


func test_active_departure_blocks_damage_but_does_not_reset_three_hour_limit() -> void:
	var events = _events()
	_offer(events, 480.0)
	events.advance_to(720.0, true)
	events.advance_to(750.0, true)
	events.advance_to(750.0, false)
	assert_false(events.can_damage())
	events.advance_to(850.0, false)
	events.advance_to(850.0, true)
	assert_true(events.can_damage())
	assert_eq(events.to_snapshot().event.started_at, 720.0)
	events.advance_to(899.999, true)
	assert_eq(events.phase, &"active")
	events.advance_to(900.0, true)
	assert_eq(events.phase, &"idle")
	assert_eq(_signals[2].event.at, 900.0)
	assert_eq(events.to_snapshot().cooldown_until, 5220.0)


func test_paused_same_minute_and_invalid_time_do_not_advance_or_duplicate() -> void:
	var events = _events()
	_offer(events, 480.0)
	events.advance_to(720.0, true)
	var before: Dictionary = events.to_snapshot()
	for _repeat: int in range(20):
		assert_true(events.advance_to(720.0, true).ok)
	assert_eq(events.to_snapshot(), before)
	assert_false(events.advance_to(719.0, true).ok)
	assert_false(events.advance_to(NAN, true).ok)
	assert_eq(events.to_snapshot(), before)
	assert_eq(_signals.size(), 2)
	var text: String = events.journal_line()
	assert_true("180" in text)
	assert_eq(events.to_snapshot(), before, "journal query does not run timers")


func test_busy_cooldown_and_exact_end_do_not_queue_another_wave() -> void:
	var events = _events()
	_offer(events, 480.0)
	assert_eq(_offer(events, 500.0, &"pack").code, &"camp_event_busy")
	events.advance_to(900.0, true)
	assert_eq(_offer(events, 5219.999, &"pack").code, &"camp_event_cooldown")
	events.advance_to(5220.0, true)
	assert_eq(events.phase, &"idle")
	assert_eq(_signals.size(), 3)
	assert_true(_offer(events, 5220.0, &"pack").ok)
	assert_eq(_signals.size(), 4)
	assert_eq(_signals[3].event.kind, "pack")


func test_bay_invalid_source_and_all_dead_withdraw_current_batch_at_current_time() -> void:
	for reason: String in ["bay", "source_invalid", "all_dead"]:
		var events = _events()
		_offer(events, 1320.0, &"pack")
		events.advance_to(
			1400.0, false, reason != "source_invalid", reason != "all_dead", reason == "bay"
		)
		assert_eq(events.phase, &"idle", reason)
		assert_eq(_signals[-1].signal, "withdraw")
		assert_eq(_signals[-1].event.reason, reason)
		assert_eq(_signals[-1].event.at, 1400.0)
		assert_eq(_signals[-1].event.participants.size(), 2)
		assert_eq(events.to_snapshot().cooldown_until, 5720.0)
		var count := _signals.size()
		events.finish(&"duplicate")
		assert_eq(_signals.size(), count)


func test_daylight_edges_and_night_large_step_preserve_all_boundaries() -> void:
	for at: float in [360.0, 1139.999, 1140.0, 1440.0]:
		var events = _events()
		_offer(events, at)
		assert_eq(events.phase, &"warned" if at < 1140.0 else &"pending")
	var large = _events()
	var small = _events()
	_offer(large, 1320.0)
	_offer(small, 1320.0)
	large.advance_to(10000.0, false)
	for minute: float in [1800.0, 2040.0, 3479.0, 3480.0, 7800.0, 10000.0]:
		small.advance_to(minute, false)
	assert_eq(large.to_snapshot(), small.to_snapshot())
	assert_eq(large.phase, &"idle")
	assert_eq(large.to_snapshot().cooldown_until, 7800.0)


func test_observer_payload_and_snapshot_edits_cannot_change_owned_event() -> void:
	var events = _events()
	events.warn.connect(
		func(event: Dictionary) -> void:
			event.participants.append("observer_fake")
			event.position[0] = -100.0
			event.ready_at = 1.0
	)
	_offer(events, 480.0)
	var data: Dictionary = events.to_snapshot()
	assert_eq(data.event.participants.size(), 2)
	assert_eq(data.event.position, [400.0, 800.0])
	assert_eq(data.event.ready_at, 720.0)
	data.event.participants.clear()
	data.event.position[0] = -500.0
	assert_eq(events.to_snapshot().event.participants.size(), 2)
	assert_eq(events.to_snapshot().event.position, [400.0, 800.0])


func test_invalid_offers_do_not_reserve_ids_or_overwrite_existing_memory() -> void:
	var events = _events()
	var invalid_groups: Array[Array] = [[], [&"x", &"x"], [&"1", &"2", &"3", &"4", &"5"]]
	for group: Array in invalid_groups:
		var ids: Array[StringName] = []
		ids.assign(group)
		assert_false(events.offer(&"scout", &"facility", Vector2.ZERO, ids, 480.0).ok)
	var four: Array[StringName] = [&"1", &"2", &"3", &"4"]
	assert_false(events.offer(&"pack", &"facility", Vector2.ZERO, four, 480.0).ok)
	assert_false(events.offer(&"storm", &"facility", Vector2.ZERO, [&"x"], 480.0).ok)
	assert_false(events.offer(&"scout", &"", Vector2.ZERO, [&"x"], 480.0).ok)
	assert_false(events.offer(&"scout", &"facility", Vector2(NAN, 0), [&"x"], 480.0).ok)
	assert_eq(events.phase, &"idle")
	assert_eq(_signals.size(), 0)
	assert_true(_offer(events, 1320.0).ok)
	var before: Dictionary = events.to_snapshot()
	assert_false(_offer(events, 1400.0, &"pack").ok)
	assert_eq(events.to_snapshot(), before)
	var hunted = _events()
	assert_true(
		hunted.offer(&"pack", &"wild_boar_ridge_1", Vector2(320, 640), [&"wild_dog_1"], 480.0).ok
	)
	assert_eq(hunted.to_snapshot().event.anchor_id, "wild_boar_ridge_1")
	assert_false("营地" in hunted.journal_line(), "a real hunted-food anchor needs no camp")


func test_bad_snapshots_reject_structure_types_timing_and_group_without_replacement() -> void:
	var original = _events()
	_offer(original, 480.0)
	original.advance_to(750.0, true)
	var good: Dictionary = original.to_snapshot()
	var bad: Array[Variant] = [null, [], {}, good.merged({"extra": true})]
	for key: String in ["phase", "now", "cooldown_until", "event"]:
		var missing: Dictionary = good.duplicate(true)
		missing.erase(key)
		bad.append(missing)
	for change: Dictionary in [
		{"phase": "waiting"},
		{"now": true},
		{"now": INF},
		{"cooldown_until": 10000.0},
		{"cooldown_until": -1.0}
	]:
		bad.append(good.merged(change, true))
	var event_changes: Array[Dictionary] = [
		{"kind": "storm"},
		{"anchor_id": " "},
		{"participants": []},
		{"participants": ["x", "x"]},
		{"participants": ["1", "2", "3", "4", "5"]},
		{"kind": "pack", "participants": ["1", "2", "3", "4"]},
		{"participants": [true]},
		{"position": [0, INF]},
		{"position": [1, 2, 3]},
		{"found_at": -1.0},
		{"warn_at": 481.0},
		{"ready_at": 719.0},
		{"started_at": 719.0},
		{"started_at": 800.0},
		{"absent_since": 720.0},
		{"extra": "unowned"}
	]
	for change: Dictionary in event_changes:
		var candidate: Dictionary = good.duplicate(true)
		candidate.event.merge(change, true)
		bad.append(candidate)
	var survivor = _events()
	_offer(survivor, 1320.0, &"pack")
	var before: Dictionary = survivor.to_snapshot()
	for data: Variant in bad:
		assert_false(survivor.restore(data, 750.0).ok, str(data))
		assert_eq(survivor.to_snapshot(), before, "bad input leaves current event untouched")
	assert_false(
		survivor.restore(good, 751.0).ok, "snapshot clock must match candidate world clock"
	)
	var deadline: Dictionary = good.duplicate(true)
	deadline.now = 900.0
	assert_false(survivor.restore(deadline, 900.0).ok, "active at exact deadline is invalid")


func test_night_memory_is_not_a_player_warning_until_six() -> void:
	var events = _events()
	_offer(events, 1320.0)
	assert_eq(events.journal_line(), "", "night observation is internal memory")
	events.advance_to(1799.0, true)
	assert_eq(events.journal_line(), "")
	events.advance_to(1800.0, true)
	assert_true(not events.journal_line().is_empty())
	assert_eq(_signals.size(), 1)


func test_restore_cannot_start_an_event_after_its_absence_deadline() -> void:
	var events = _events()
	_offer(events, 480.0)
	events.advance_to(720.0, true)
	var impossible: Dictionary = events.to_snapshot()
	impossible.now = 2200.0
	impossible.event.started_at = 2200.0
	var loaded = _events()
	assert_false(loaded.restore(impossible, 2200.0).ok)


func test_exact_boundary_and_cooldown_snapshots_restore_without_emitting() -> void:
	var events = _events()
	_offer(events, 1320.0)
	for point: Array in [
		[1800.0, false], [2040.0, false], [2040.0, true], [2220.0, true], [6540.0, true]
	]:
		events.advance_to(point[0], point[1])
		var data: Dictionary = events.to_snapshot()
		var loaded = _events()
		var count := _signals.size()
		assert_true(loaded.restore(data, data.now).ok, str(data))
		assert_eq(loaded.to_snapshot(), data)
		assert_eq(_signals.size(), count)
