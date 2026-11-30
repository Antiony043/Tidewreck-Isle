extends "res://addons/gut/test.gd"

const F = preload("res://tests/fixtures/inventory_fixture.gd")


func test_take_all_fills_merge_space_and_continues_after_blocked_stack() -> void:
	var service := InventoryService.new(F.registry())
	if not _has_bulk_transfer(service):
		return
	var pack := F.container(&"pack", 1, 0.0)
	pack.stacks = [F.stack(&"owned", &"wood", 16)]
	service.register_inventory(pack)
	service.register_inventory(F.container(&"box"))
	service.add(&"box", F.stack(&"stone", &"stone", 3))
	service.add(&"box", F.stack(&"wood", &"wood", 8))
	var result: OperationResult = service.call("transfer_all", &"box", &"pack")
	assert_true(result.ok)
	assert_eq(result.code, &"partial_transfer")
	assert_eq(service.get_item(&"pack", &"owned").quantity, 20)
	assert_eq(service.get_item(&"box", &"wood").quantity, 4)
	assert_eq(service.get_item(&"box", &"stone").quantity, 3)
	var before := service.to_snapshot()
	assert_false(service.call("transfer_all", &"box", &"pack").ok)
	assert_eq(service.to_snapshot(), before)


func test_take_all_uses_source_order_and_partial_weight_capacity() -> void:
	var service := InventoryService.new(F.registry())
	if not _has_bulk_transfer(service):
		return
	service.register_inventory(F.container(&"pack", 24, 2.0))
	service.register_inventory(F.container(&"box"))
	service.add(&"box", F.stack(&"stone", &"stone", 5))
	service.add(&"box", F.stack(&"wood", &"wood", 5))
	assert_true(service.call("transfer_all", &"box", &"pack").ok)
	assert_eq(service.get_inventory(&"pack").stacks[0].definition_id, &"stone")
	assert_eq(service.get_inventory(&"pack").stacks[0].quantity, 2)
	assert_eq(service.get_inventory(&"pack").stacks[1].definition_id, &"wood")
	assert_eq(service.get_inventory(&"pack").stacks[1].quantity, 1)
	assert_eq(service.get_item(&"box", &"stone").quantity, 3)
	assert_eq(service.get_item(&"box", &"wood").quantity, 4)


func test_take_all_preserves_reserved_quantity_identity_and_equipped_items() -> void:
	var service := F.service()
	if not _has_bulk_transfer(service):
		return
	service.add(&"box", F.stack(&"wood", &"wood", 8))
	service.add(&"box", F.stack(&"knife", &"knife"))
	service.equipped_refs[&"body"] = &"knife"
	var actions := ReservationService.new(service)
	var action := PersonalActionState.new(&"craft", &"player_1", &"site", 0)
	assert_true(
		(
			actions
			. start(
				action,
				[
					{
						"action_id": String(action.action_id),
						"source_container_id": "box",
						"material_instance_id": "wood",
						"expected_definition_id": "wood",
						"quantity": 3
					}
				]
			)
			. ok
		)
	)
	assert_true(service.call("transfer_all", &"box", &"pack").ok)
	assert_eq(service.get_item(&"box", &"wood").quantity, 3)
	assert_eq(service.available_quantity(&"box", &"wood"), 0)
	assert_not_null(service.get_item(&"box", &"knife"))
	assert_eq(service.get_inventory(&"pack").stacks[0].quantity, 5)
	assert_true(actions.complete(action.action_id).ok)
	assert_eq(service.get_inventory(&"box").stacks.size(), 1)


func test_empty_unknown_and_self_transfers_do_not_change_inventory() -> void:
	var service := F.service()
	if not _has_bulk_transfer(service):
		return
	var before := service.to_snapshot()
	assert_eq(service.call("transfer_all", &"box", &"pack").code, &"nothing_to_take")
	assert_eq(service.call("transfer_all", &"missing", &"pack").code, &"unknown_container")
	assert_eq(service.call("transfer_all", &"pack", &"pack").code, &"self_transfer")
	assert_eq(service.to_snapshot(), before)


func _has_bulk_transfer(service: InventoryService) -> bool:
	assert_true(service.has_method("transfer_all"), "库存服务须提供正式全部拿取入口")
	return service.has_method("transfer_all")
