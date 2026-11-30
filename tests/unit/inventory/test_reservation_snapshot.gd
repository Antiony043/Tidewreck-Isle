extends "res://addons/gut/test.gd"

const F = preload("res://tests/fixtures/inventory_fixture.gd")


func test_joint_json_roundtrip_keeps_remaining_time_locks_and_settled_history() -> void:
	var inventory: InventoryService = _inventory()
	var service := ReservationService.new(inventory)
	var id: StringName = _start(service, 3)
	var done: StringName = _start(service, 2)
	service.advance_action(done, 0.0, 3.0)
	assert_true(service.complete(done).ok)
	service.advance_action(id, 0.0, 1.0)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(service.to_snapshot()))
	var restored_inventory: InventoryService = F.service()
	var restored := ReservationService.new(restored_inventory)
	assert_true(restored.restore(saved).ok)
	assert_eq(restored.to_snapshot(), service.to_snapshot())
	assert_eq(restored.get_action(id).remaining_duration, 2.0)
	assert_eq(restored_inventory.available_quantity(&"pack", &"wood_1"), 5)
	assert_true(restored.restore(saved).ok)
	assert_true(restored.complete(done).ok)
	assert_true(restored.release_unsettled(done).ok)
	assert_eq(restored.to_snapshot(), service.to_snapshot())
	assert_false(restored.complete(id).ok)
	restored.advance_action(id, 0.0, 2.0)
	assert_true(restored.complete(id).ok)
	assert_eq(restored_inventory.get_inventory(&"pack").stacks[0].quantity, 5)
	assert_eq(inventory.get_inventory(&"pack").stacks[0].quantity, 8)
	saved.actions[0].remaining_duration = 99
	assert_eq(restored.get_action(id).remaining_duration, 0.0)


func test_corrupt_joint_snapshots_do_not_publish_inventory_or_actions() -> void:
	var inventory: InventoryService = _inventory()
	var service := ReservationService.new(inventory)
	var id: StringName = _start(service, 3)
	var second: StringName = _start(service, 2)
	var good: Dictionary = service.to_snapshot()
	for field: String in [
		"material_instance_id",
		"source_container_id",
		"action_id",
		"expected_definition_id",
		"quantity"
	]:
		var bad: Dictionary = good.duplicate(true)
		var value: Variant = 11 if field == "quantity" else "missing"
		bad.actions[0].reservations[0][field] = value
		bad.inventory.reservations[String(id)][0][field] = value
		assert_false(service.restore(bad).ok, field)
		assert_eq(service.to_snapshot(), good)
	var bad: Dictionary = good.duplicate(true)
	bad.actions.remove_at(0)
	assert_false(service.restore(bad).ok)
	assert_eq(service.to_snapshot(), good)
	bad = good.duplicate(true)
	bad.inventory.reservations.erase(String(id))
	assert_false(service.restore(bad).ok)
	assert_eq(service.to_snapshot(), good)
	bad = good.duplicate(true)
	bad.actions[0].settled = true
	assert_false(service.restore(bad).ok)
	assert_eq(service.to_snapshot(), good)
	bad = good.duplicate(true)
	bad.actions[0].reservations.append(bad.actions[0].reservations[0].duplicate(true))
	bad.inventory.reservations[String(id)] = bad.actions[0].reservations.duplicate(true)
	assert_false(service.restore(bad).ok)
	assert_eq(service.to_snapshot(), good)
	bad = good.duplicate(true)
	bad.actions[0].reservations[0].quantity = 9
	bad.inventory.reservations[String(id)][0].quantity = 9
	assert_false(service.restore(bad).ok)
	assert_eq(service.to_snapshot(), good)
	bad = good.duplicate(true)
	bad.inventory.reservations[String(second)][0].quantity = 1
	assert_false(service.restore(bad).ok)
	assert_eq(service.to_snapshot(), good)
	for invalid: Variant in [[], null, {"inventories": []}]:
		bad = good.duplicate(true)
		bad.inventory = invalid
		assert_false(service.restore(bad).ok)
		assert_eq(service.to_snapshot(), good)


func test_standalone_inventory_restore_must_preserve_locks_and_references() -> void:
	var inventory: InventoryService = _inventory()
	var service := ReservationService.new(inventory)
	var id: StringName = _start(service, 3)
	var good: Dictionary = inventory.to_snapshot()
	assert_true(inventory.restore(JSON.parse_string(JSON.stringify(good))).ok)
	for change: String in ["omit", "erase", "source", "quantity", "instance"]:
		var bad: Dictionary = good.duplicate(true)
		match change:
			"omit":
				bad.erase("reservations")
			"erase":
				bad.reservations.clear()
			"source":
				bad.reservations[String(id)][0].source_container_id = "box"
			"quantity":
				bad.inventories[0].stacks[0].quantity = 2
			"instance":
				bad.inventories[0].stacks[0].instance_id = "replacement"
		assert_false(inventory.restore(bad).ok, change)
		assert_eq(inventory.to_snapshot(), good)
	assert_eq(service.get_action(id).reservations[0].quantity, 3)


func test_three_worlds_and_real_second_clock_do_not_share_state() -> void:
	var inventories: Array[InventoryService] = [_inventory(), _inventory(), _inventory()]
	var services: Array[ReservationService] = []
	var ids: Array[StringName] = []
	for inventory: InventoryService in inventories:
		var service := ReservationService.new(inventory)
		var action := PersonalActionState.new(&"craft", &"player", &"", 3.0, &"real_seconds")
		service.register_action(action)
		service.reserve(action.action_id, [_line(action.action_id, 4)])
		services.append(service)
		ids.append(action.action_id)
	services[0].advance_action(ids[0], 1.0, 99.0)
	assert_eq(services[0].get_action(ids[0]).remaining_duration, 2.0)
	assert_eq(services[1].get_action(ids[1]).remaining_duration, 3.0)
	services[0].advance_action(ids[0], 2.0, 0.0)
	assert_true(services[0].complete(ids[0]).ok)
	assert_true(services[1].release_unsettled(ids[1]).ok)
	assert_eq(inventories[0].get_inventory(&"pack").stacks[0].quantity, 6)
	assert_eq(inventories[1].available_quantity(&"pack", &"wood_1"), 10)
	assert_eq(inventories[2].available_quantity(&"pack", &"wood_1"), 6)
	assert_false(services[2].advance_action(&"missing", 1.0, 1.0).ok)
	assert_false(services[2].advance_action(ids[2], -1.0, 1.0).ok)
	assert_eq(services[2].get_action(ids[2]).remaining_duration, 3.0)


func test_cancelled_action_cannot_restart_after_json_restore() -> void:
	var inventory: InventoryService = _inventory()
	var service := ReservationService.new(inventory)
	var id: StringName = _start(service, 3)
	assert_true(service.release_unsettled(id).ok)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(service.to_snapshot()))
	assert_true(service.restore(saved).ok)
	var before: Dictionary = service.to_snapshot()
	assert_false(service.reserve(id, [_line(id, 3)]).ok)
	assert_false(service.reserve(id, []).ok)
	assert_true(service.release_unsettled(id).ok)
	assert_eq(service.to_snapshot(), before)
	service.advance_action(id, 0.0, 3.0)
	assert_false(service.complete(id).ok)
	assert_false(service.get_action(id).settled)
	assert_eq(inventory.available_quantity(&"pack", &"wood_1"), 10)


func test_changed_definition_restores_then_completion_rejects_without_unlocking() -> void:
	var inventory: InventoryService = _inventory()
	var service := ReservationService.new(inventory)
	var id: StringName = _start(service, 3)
	service.advance_action(id, 0.0, 3.0)
	var changed: Dictionary = service.to_snapshot()
	changed.inventory.inventories[0].stacks[0].definition_id = "stone"
	assert_true(service.restore(JSON.parse_string(JSON.stringify(changed))).ok)
	var before: Dictionary = service.to_snapshot()
	assert_eq(service.complete(id).code, &"materials_changed")
	assert_eq(service.to_snapshot(), before)
	assert_eq(inventory.available_quantity(&"pack", &"wood_1"), 7)
	assert_true(service.release_unsettled(id).ok)
	assert_eq(inventory.available_quantity(&"pack", &"wood_1"), 10)
	assert_eq(inventory.get_item(&"pack", &"wood_1").definition_id, &"stone")


func test_started_id_snapshot_corruption_is_atomic() -> void:
	var inventory: InventoryService = _inventory()
	var service := ReservationService.new(inventory)
	var id: StringName = _start(service, 3)
	var before: Dictionary = service.to_snapshot()
	for invalid: Variant in [[], ["missing"], [String(id), String(id)], [false], {}]:
		var bad: Dictionary = before.duplicate(true)
		bad.started_action_ids = invalid
		assert_false(service.restore(bad).ok)
		assert_eq(service.to_snapshot(), before)
	var bad: Dictionary = before.duplicate(true)
	bad.actions.append(bad.actions[0].duplicate(true))
	assert_false(service.restore(bad).ok)
	assert_eq(service.to_snapshot(), before)
	bad = before.duplicate(true)
	bad.inventory.reservations[String(id)][0].quantity = 0.5
	bad.actions[0].reservations[0].quantity = 0.5
	assert_false(service.restore(bad).ok)
	assert_eq(service.to_snapshot(), before)


func _inventory() -> InventoryService:
	var result: InventoryService = F.service()
	result.add(&"pack", F.stack(&"wood_1", &"wood", 10))
	return result


func _start(service: ReservationService, quantity: int) -> StringName:
	var action := PersonalActionState.new(&"craft", &"player", &"", 3.0)
	assert_true(service.register_action(action).ok)
	assert_true(service.reserve(action.action_id, [_line(action.action_id, quantity)]).ok)
	return action.action_id


func _line(id: StringName, quantity: int) -> Dictionary:
	return {
		"material_instance_id": "wood_1",
		"source_container_id": "pack",
		"quantity": quantity,
		"action_id": String(id)
	}
