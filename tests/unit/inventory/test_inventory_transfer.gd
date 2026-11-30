extends "res://addons/gut/test.gd"

const F = preload("res://tests/fixtures/inventory_fixture.gd")


func test_whole_transfer_keeps_identity_partial_transfer_creates_identity() -> void:
	var service: InventoryService = F.service()
	service.add(&"pack", F.stack(&"wood_1", &"wood", 12))
	assert_true(service.transfer(&"pack", &"box", &"wood_1", 12).ok)
	assert_eq(service.get_inventory(&"pack").stacks.size(), 0)
	assert_eq(service.get_inventory(&"box").stacks[0].instance_id, &"wood_1")
	var result: OperationResult = service.transfer(&"box", &"bag", &"wood_1", 5)
	assert_true(result.ok)
	assert_eq(service.get_inventory(&"box").stacks[0].quantity, 7)
	var moved: ItemStack = service.get_inventory(&"bag").stacks[0]
	assert_eq(moved.quantity, 5)
	assert_ne(moved.instance_id, &"wood_1")
	assert_has(result.changed_ids, moved.instance_id)
	assert_has(result.changed_ids, &"wood_1")


func test_transfer_absorption_retains_destination_id_and_reports_removed_id() -> void:
	var service: InventoryService = F.service()
	service.add(&"pack", F.stack(&"first", &"wood", 12))
	service.add(&"box", F.stack(&"second", &"wood", 8))
	var result: OperationResult = service.transfer(&"box", &"pack", &"second", 8)
	assert_true(result.ok)
	assert_eq(service.get_inventory(&"box").stacks.size(), 0)
	assert_eq(service.get_inventory(&"pack").stacks[0].instance_id, &"first")
	assert_eq(service.get_inventory(&"pack").stacks[0].quantity, 20)
	assert_has(result.changed_ids, &"first")
	assert_has(result.changed_ids, &"second")


func test_transfer_failures_preserve_both_complete_snapshots() -> void:
	var service := InventoryService.new(F.registry())
	service.register_inventory(F.container(&"source"))
	service.register_inventory(F.container(&"target", 1))
	service.add(&"source", F.stack(&"source_wood", &"wood", 10))
	service.add(&"target", F.stack(&"target_wood", &"wood", 15))
	var before: Dictionary = service.to_snapshot()
	for spec: Array in [
		[&"source", &"target", &"source_wood", 6, &"no_capacity"],
		[&"source", &"target", &"source_wood", 0, &"invalid_quantity"],
		[&"source", &"target", &"source_wood", -1, &"invalid_quantity"],
		[&"source", &"target", &"source_wood", 11, &"insufficient_items"],
		[&"source", &"source", &"source_wood", 1, &"self_transfer"],
		[&"unknown", &"target", &"source_wood", 1, &"unknown_container"],
		[&"source", &"unknown", &"source_wood", 1, &"unknown_container"],
		[&"source", &"target", &"unknown", 1, &"unknown_instance"]
	]:
		var result: OperationResult = service.transfer(spec[0], spec[1], spec[2], spec[3])
		assert_eq(result.code, spec[4])
		assert_eq(result.changed_ids.size(), 0)
		assert_eq(service.to_snapshot(), before)
	var result: OperationResult = service.transfer(&"source", &"target", &"source_wood", 5)
	assert_true(result.ok)
	if not result.ok:
		return
	assert_eq(service.get_inventory(&"target").stacks[0].quantity, 20)
	assert_eq(service.get_inventory(&"source").stacks[0].quantity, 5)


func test_merge_uses_earliest_freshness_and_union_of_origins() -> void:
	var service: InventoryService = F.service()
	var first: ItemStack = F.stack(&"first", &"food", 3)
	first.freshness_remaining_game_minutes = 80.0
	first.origin_definition_ids = [&"shellfish"]
	var second: ItemStack = F.stack(&"second", &"food", 4)
	second.freshness_remaining_game_minutes = 30.0
	second.origin_definition_ids = [&"fish", &"shellfish"]
	service.add(&"pack", first)
	service.add(&"box", second)
	assert_true(service.transfer(&"box", &"pack", &"second", 4).ok)
	var merged: ItemStack = service.get_inventory(&"pack").stacks[0]
	assert_eq(merged.quantity, 7)
	assert_eq(merged.freshness_remaining_game_minutes, 30.0)
	assert_eq(merged.origin_definition_ids.size(), 2)
	assert_has(merged.origin_definition_ids, &"fish")
	assert_has(merged.origin_definition_ids, &"shellfish")
	assert_eq(first.freshness_remaining_game_minutes, 80.0)
	assert_eq(second.freshness_remaining_game_minutes, 30.0)


func test_distinct_stages_durabilities_and_liquids_do_not_merge() -> void:
	var service: InventoryService = F.service()
	for spec: Array in [[&"fresh", 30.0], [&"stale", 25.0], [&"expired", 0.0]]:
		var food: ItemStack = F.stack(spec[0], &"food", 2)
		food.freshness_remaining_game_minutes = spec[1]
		assert_true(service.add(&"pack", food).ok)
	for i: int in range(2):
		var material: ItemStack = F.stack(StringName("durable_%s" % i), &"durable_material")
		material.durability = float(i)
		assert_true(service.add(&"pack", material).ok)
		var vessel: ItemStack = F.stack(StringName("vessel_%s" % i), &"vessel")
		vessel.liquid_definition_id = &"clean_water" if i == 0 else &"raw_water"
		vessel.liquid_volume_l = 1.0
		assert_true(service.add(&"pack", vessel).ok)
	assert_eq(service.get_inventory(&"pack").stacks.size(), 7)
	assert_almost_eq(service.get_inventory(&"pack").total_weight_kg(F.registry()), 4.0, 0.00001)


func test_one_hundred_roundtrips_conserve_quantity_mass_and_durability() -> void:
	var service: InventoryService = F.service()
	service.add(&"pack", F.stack(&"wood_1", &"wood", 17))
	service.add(&"pack", F.stack(&"knife_1", &"knife"))
	for i: int in range(100):
		assert_true(service.transfer(&"pack", &"box", &"wood_1", 17).ok)
		assert_true(service.transfer(&"pack", &"box", &"knife_1", 1).ok)
		assert_true(service.transfer(&"box", &"pack", &"wood_1", 17).ok)
		assert_true(service.transfer(&"box", &"pack", &"knife_1", 1).ok)
		assert_eq(service.get_inventory(&"pack").stacks[0].quantity, 17)
		assert_eq(service.get_inventory(&"pack").stacks[1].durability, 40.0)
		assert_almost_eq(service.get_inventory(&"pack").total_weight_kg(F.registry()), 8.9, 0.00001)
		assert_eq(service.get_inventory(&"box").stacks.size(), 0)
	assert_eq(service.get_inventory(&"bag").stacks.size(), 0)


func test_over_hard_limit_existing_state_can_split_sort_remove_and_transfer_out() -> void:
	var service := InventoryService.new(F.registry())
	var heavy: InventoryState = F.container(&"heavy", 24, 1.0)
	heavy.stacks = [F.stack(&"stone_1", &"stone", 10)]
	assert_true(service.register_inventory(heavy).ok)
	service.register_inventory(F.container(&"box", 24, 0.0))
	assert_true(service.split(&"heavy", &"stone_1", 2).ok)
	assert_true(service.sort(&"heavy").ok)
	assert_true(service.remove(&"heavy", &"stone_1", 1).ok)
	assert_true(service.transfer(&"heavy", &"box", &"stone_1", 2).ok)
	var before: Dictionary = service.to_snapshot()
	assert_eq(service.transfer(&"box", &"heavy", &"stone_1", 1).code, &"unknown_instance")
	var outgoing: StringName = service.get_inventory(&"box").stacks[0].instance_id
	assert_eq(service.transfer(&"box", &"heavy", outgoing, 1).code, &"no_capacity")
	assert_eq(service.to_snapshot(), before)


func test_transfer_fills_all_compatible_stacks_before_creating_remainder() -> void:
	var service := InventoryService.new(F.registry())
	var target: InventoryState = F.container(&"target", 3, 0.0)
	target.stacks = [F.stack(&"first", &"wood", 15), F.stack(&"second", &"wood", 18)]
	service.register_inventory(target)
	service.register_inventory(F.container(&"source"))
	service.add(&"source", F.stack(&"moving", &"wood", 10))
	assert_true(service.transfer(&"source", &"target", &"moving", 10).ok)
	var stacks: Array[ItemStack] = service.get_inventory(&"target").stacks
	assert_eq(stacks[0].quantity, 20)
	assert_eq(stacks[1].quantity, 20)
	assert_eq(stacks[2].quantity, 3)
	assert_eq(stacks[2].instance_id, &"moving")
	assert_eq(service.get_inventory(&"source").stacks.size(), 0)
