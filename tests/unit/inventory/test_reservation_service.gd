extends "res://addons/gut/test.gd"

const F = preload("res://tests/fixtures/inventory_fixture.gd")


func test_tool_wear_reserves_one_instance_and_preserves_it_when_broken() -> void:
	var inv: InventoryService = F.service()
	var knife: ItemStack = F.stack(&"blade", &"knife", 1)
	knife.durability = 1.0
	assert_true(inv.add(&"pack", knife).ok)
	var actions := ReservationService.new(inv)
	var action := PersonalActionState.new(&"tend_fire", &"player_1", &"site", 0)
	var line := {
		"action_id": String(action.action_id),
		"material_instance_id": "blade",
		"source_container_id": "pack",
		"quantity": 1,
		"wear_tool": true
	}
	assert_true(actions.start(action, [line]).ok)
	assert_false(inv.transfer(&"pack", &"box", &"blade", 1).ok)
	assert_true(actions.restore(JSON.parse_string(JSON.stringify(actions.to_snapshot()))).ok)
	assert_true(actions.complete(action.action_id).ok)
	assert_true(actions.complete(action.action_id).ok)
	assert_eq(inv.get_item(&"pack", &"blade").durability, 0.0)
	assert_eq(inv.get_item(&"pack", &"blade").quantity, 1)
	var again := PersonalActionState.new(&"tend_fire", &"player_1", &"site", 0)
	line.action_id = String(again.action_id)
	assert_false(actions.start(again, [line]).ok)
	var bundle: ItemStack = F.stack(&"bundle", &"durable_material", 2)
	bundle.durability = 5.0
	assert_true(inv.add(&"pack", bundle).ok)
	line.material_instance_id = "bundle"
	assert_false(actions.start(again, [line]).ok, "预留一个工具不能磨损整叠物品")


func test_inventory_restore_cannot_install_orphan_reservations() -> void:
	var inventory: InventoryService = F.service()
	inventory.add(&"pack", F.stack(&"wood_1", &"wood", 10))
	var before: Dictionary = inventory.to_snapshot()
	var invalid: Dictionary = before.duplicate(true)
	invalid["reservations"] = {
		"missing_action":
		[
			{
				"material_instance_id": "wood_1",
				"source_container_id": "pack",
				"quantity": 4,
				"action_id": "missing_action",
				"expected_definition_id": "wood"
			}
		]
	}
	assert_false(inventory.restore(invalid).ok)
	assert_eq(inventory.to_snapshot(), before)


func test_two_actions_share_only_available_quantity_and_keep_original_identity() -> void:
	var inventory: InventoryService = _inventory()
	var service := ReservationService.new(inventory)
	var first: StringName = _register(service)
	var second: StringName = _register(service)
	assert_true(service.reserve(first, [_line(first, 3)]).ok)
	assert_true(service.reserve(second, [_line(second, 2)]).ok)
	assert_eq(inventory.available_quantity(&"pack", &"wood_1"), 5)
	var before: Dictionary = service.to_snapshot()
	assert_false(inventory.remove(&"pack", &"wood_1", 6).ok)
	assert_false(inventory.transfer(&"pack", &"box", &"wood_1", 10).ok)
	assert_false(inventory.split(&"pack", &"wood_1", 6).ok)
	assert_eq(service.to_snapshot(), before)
	assert_true(inventory.transfer(&"pack", &"box", &"wood_1", 2).ok)
	assert_true(inventory.split(&"pack", &"wood_1", 2).ok)
	assert_true(inventory.remove(&"pack", &"wood_1", 1).ok)
	assert_eq(inventory.get_inventory(&"pack").stacks[0].instance_id, &"wood_1")
	assert_eq(inventory.get_inventory(&"pack").stacks[0].quantity, 5)
	assert_eq(inventory.available_quantity(&"pack", &"wood_1"), 0)
	assert_true(inventory.sort(&"pack").ok)
	assert_true(service.release_unsettled(first).ok)
	assert_eq(inventory.available_quantity(&"pack", &"wood_1"), 3)
	assert_true(service.release_unsettled(first).ok)
	assert_eq(inventory.available_quantity(&"pack", &"wood_1"), 3)
	assert_eq(service.get_action(second).reservations.size(), 1)


func test_invalid_reservations_fail_atomically() -> void:
	var inventory: InventoryService = _inventory()
	var service := ReservationService.new(inventory)
	var id: StringName = _register(service)
	for bad: Variant in [0, -1, 0.5, 9007199254740992, INF, "1", true]:
		var before: Dictionary = service.to_snapshot()
		assert_false(service.reserve(id, [_line(id, bad)]).ok)
		assert_eq(service.to_snapshot(), before)
	for field: String in ["action_id", "material_instance_id", "source_container_id"]:
		var bad: Dictionary = _line(id, 1)
		bad[field] = "wrong"
		var before: Dictionary = service.to_snapshot()
		assert_false(service.reserve(id, [bad]).ok)
		assert_eq(service.to_snapshot(), before)
	var before: Dictionary = service.to_snapshot()
	assert_false(service.reserve(id, [_line(id, 6), _line(id, 5)]).ok)
	assert_false(service.reserve(&"missing", []).ok)
	assert_false(service.reserve(id, [_line(id, 11)]).ok)
	assert_eq(service.to_snapshot(), before)
	assert_true(service.reserve(id, [_line(id, 6)]).ok)
	before = service.to_snapshot()
	assert_false(service.reserve(id, [_line(id, 1)]).ok)
	var other: StringName = _register(service)
	before = service.to_snapshot()
	assert_false(service.reserve(other, [_line(other, 5)]).ok)
	assert_eq(service.to_snapshot(), before)


func test_actions_are_valid_owned_copies_and_input_output_do_not_alias() -> void:
	var inventory: InventoryService = _inventory()
	var service := ReservationService.new(inventory)
	var action := PersonalActionState.new(&"craft", &"player", &"", 3.0)
	var id: StringName = action.action_id
	assert_true(service.register_action(action).ok)
	assert_false(service.register_action(action).ok)
	action.remaining_duration = 99.0
	var lines: Array[Dictionary] = [_line(id, 2)]
	assert_true(service.reserve(id, lines).ok)
	lines[0].quantity = 9
	var copy: PersonalActionState = service.get_action(id)
	copy.reservations[0].quantity = 9
	copy.remaining_duration = 99.0
	assert_eq(service.get_action(id).remaining_duration, 3.0)
	assert_eq(service.get_action(id).reservations[0].quantity, 2)
	var snapshot: Dictionary = service.to_snapshot()
	snapshot.actions[0].reservations[0].quantity = 9
	assert_eq(service.get_action(id).reservations[0].quantity, 2)
	assert_null(service.get_action(&"missing"))
	var invalid := PersonalActionState.new(&"wrong", &"player")
	assert_false(service.register_action(invalid).ok)
	invalid = PersonalActionState.new(&"craft", &"player")
	invalid.settled = true
	assert_false(service.register_action(invalid).ok)
	invalid = PersonalActionState.new(&"craft", &"player")
	invalid.reservations = [_line(invalid.action_id, 1)]
	assert_false(service.register_action(invalid).ok)


func test_completion_requires_expiry_consumes_once_and_does_not_refund() -> void:
	var inventory: InventoryService = _inventory()
	var service := ReservationService.new(inventory)
	var id: StringName = _register(service)
	var other: StringName = _register(service)
	assert_true(service.reserve(id, [_line(id, 3)]).ok)
	assert_true(service.reserve(other, [_line(other, 2)]).ok)
	var before: Dictionary = service.to_snapshot()
	assert_false(service.complete(id).ok)
	assert_eq(service.to_snapshot(), before)
	assert_true(service.advance_action(id, 99.0, 3.0).ok)
	assert_true(service.complete(id).ok)
	assert_true(service.get_action(id).settled)
	assert_eq(inventory.get_inventory(&"pack").stacks[0].quantity, 7)
	assert_eq(inventory.available_quantity(&"pack", &"wood_1"), 5)
	before = service.to_snapshot()
	assert_true(service.complete(id).ok)
	assert_true(service.release_unsettled(id).ok)
	assert_eq(service.to_snapshot(), before)
	assert_false(service.reserve(id, []).ok)
	assert_false(service.release_unsettled(&"missing").ok)
	assert_false(service.complete(&"missing").ok)
	assert_eq(service.to_snapshot(), before)


func test_definition_change_rejects_all_lines_then_cancel_releases() -> void:
	var inventory: InventoryService = _inventory()
	inventory.add(&"box", F.stack(&"second", &"wood", 4))
	var service := ReservationService.new(inventory)
	var id: StringName = _register(service)
	var second: Dictionary = _line(id, 2)
	second.material_instance_id = "second"
	second.source_container_id = "box"
	assert_true(service.reserve(id, [_line(id, 3), second]).ok)
	# Simulate decay preserving identity and ownership, without implementing decay here.
	var changed: Dictionary = inventory.to_snapshot()
	changed.inventories[1].stacks[0].definition_id = "stone"
	assert_true(inventory.restore(changed).ok)
	service.advance_action(id, 0.0, 3.0)
	var before: Dictionary = service.to_snapshot()
	assert_false(service.complete(id).ok)
	assert_eq(service.to_snapshot(), before)
	assert_false(service.get_action(id).settled)
	assert_eq(inventory.available_quantity(&"box", &"second"), 2)
	assert_true(service.release_unsettled(id).ok)
	assert_eq(inventory.available_quantity(&"box", &"second"), 4)
	assert_eq(inventory.get_inventory(&"pack").stacks[0].quantity, 10)


func test_empty_material_action_and_water_vessel_are_item_reservations() -> void:
	var inventory: InventoryService = _inventory()
	var vessel: ItemStack = F.stack(&"bottle", &"vessel")
	vessel.liquid_definition_id = &"clean_water"
	vessel.liquid_volume_l = 1.5
	inventory.add(&"pack", vessel)
	var service := ReservationService.new(inventory)
	var empty: StringName = _register(service)
	assert_true(service.reserve(empty, []).ok)
	service.advance_action(empty, 0.0, 3.0)
	assert_true(service.complete(empty).ok)
	var id: StringName = _register(service)
	var line: Dictionary = _line(id, 1)
	line.material_instance_id = "bottle"
	assert_true(service.reserve(id, [line]).ok)
	assert_false(inventory.transfer(&"pack", &"box", &"bottle", 1).ok)
	assert_eq(inventory.get_inventory(&"pack").stacks[1].liquid_volume_l, 1.5)
	assert_true(service.release_unsettled(id).ok)
	assert_true(inventory.transfer(&"pack", &"box", &"bottle", 1).ok)


func test_add_can_merge_into_reserved_stack_without_changing_lock_or_identity() -> void:
	var inventory: InventoryService = _inventory()
	var service := ReservationService.new(inventory)
	var id: StringName = _register(service)
	assert_true(service.reserve(id, [_line(id, 1)]).ok)
	assert_true(inventory.add(&"pack", F.stack(&"incoming", &"wood", 2)).ok)
	assert_eq(inventory.get_inventory(&"pack").stacks[0].quantity, 12)
	assert_eq(inventory.get_inventory(&"pack").stacks.size(), 1)
	assert_eq(inventory.get_inventory(&"pack").stacks[0].instance_id, &"wood_1")
	assert_eq(inventory.available_quantity(&"pack", &"wood_1"), 11)


func test_full_container_allows_add_and_transfer_merges_with_partial_lock() -> void:
	var inventory := InventoryService.new(F.registry())
	inventory.register_inventory(F.container(&"pack", 1, 0.0))
	inventory.register_inventory(F.container(&"box", 1, 0.0))
	inventory.add(&"pack", F.stack(&"wood_1", &"wood", 10))
	inventory.add(&"box", F.stack(&"incoming", &"wood", 5))
	var service := ReservationService.new(inventory)
	var id: StringName = _register(service)
	assert_true(service.reserve(id, [_line(id, 3)]).ok)
	assert_true(inventory.add(&"pack", F.stack(&"new", &"wood", 5)).ok)
	assert_true(inventory.transfer(&"box", &"pack", &"incoming", 5).ok)
	assert_eq(inventory.get_inventory(&"pack").stacks.size(), 1)
	assert_eq(inventory.get_inventory(&"pack").stacks[0].instance_id, &"wood_1")
	assert_eq(inventory.available_quantity(&"pack", &"wood_1"), 17)
	assert_eq(service.get_action(id).reservations[0].quantity, 3)


func test_completed_full_stack_history_can_restore_without_material_instance() -> void:
	var inventory: InventoryService = _inventory()
	var service := ReservationService.new(inventory)
	var id: StringName = _register(service)
	assert_true(service.reserve(id, [_line(id, 10)]).ok)
	service.advance_action(id, 0.0, 3.0)
	assert_true(service.complete(id).ok)
	assert_null(inventory.get_item(&"pack", &"wood_1"))
	var before: Dictionary = service.to_snapshot()
	assert_true(service.restore(JSON.parse_string(JSON.stringify(before))).ok)
	assert_true(service.complete(id).ok)
	assert_true(service.release_unsettled(id).ok)
	assert_eq(service.to_snapshot(), before)


func test_only_active_actions_can_advance() -> void:
	var service := ReservationService.new(_inventory())
	var id: StringName = _register(service)
	var before: Dictionary = service.to_snapshot()
	assert_false(service.advance_action(id, 0.0, 1.0).ok)
	assert_eq(service.to_snapshot(), before)
	assert_true(service.reserve(id, []).ok)
	assert_true(service.advance_action(id, 0.0, 1.0).ok)
	assert_eq(service.get_action(id).remaining_duration, 2.0)
	assert_true(service.release_unsettled(id).ok)
	before = service.to_snapshot()
	assert_false(service.advance_action(id, 0.0, 1.0).ok)
	assert_eq(service.to_snapshot(), before)
	var finished: StringName = _register(service)
	assert_true(service.reserve(finished, []).ok)
	assert_true(service.advance_action(finished, 0.0, 3.0).ok)
	assert_true(service.complete(finished).ok)
	before = service.to_snapshot()
	assert_false(service.advance_action(finished, 0.0, 1.0).ok)
	assert_eq(service.to_snapshot(), before)


func test_wrong_identifier_types_return_failure_without_locking_materials() -> void:
	var service := ReservationService.new(_inventory())
	var id: StringName = _register(service)
	var before: Dictionary = service.to_snapshot()
	for field: String in ["action_id", "expected_definition_id"]:
		for value: Variant in [false, [], {}, 1, null]:
			var line: Dictionary = _line(id, 1)
			line[field] = value
			var result: OperationResult = service.reserve(id, [line])
			assert_not_null(result)
			if result != null:
				assert_false(result.ok)
			assert_eq(service.to_snapshot(), before)
	assert_true(service.reserve(id, [_line(id, 1)]).ok)


func _inventory() -> InventoryService:
	var result: InventoryService = F.service()
	result.add(&"pack", F.stack(&"wood_1", &"wood", 10))
	return result


func _register(service: ReservationService, unit: StringName = &"game_minutes") -> StringName:
	var action := PersonalActionState.new(&"craft", &"player", &"", 3.0, unit)
	assert_true(service.register_action(action).ok)
	return action.action_id


func _line(id: StringName, quantity: Variant) -> Dictionary:
	return {
		"material_instance_id": "wood_1",
		"source_container_id": "pack",
		"quantity": quantity,
		"action_id": String(id)
	}
