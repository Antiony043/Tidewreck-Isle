extends "res://addons/gut/test.gd"

const F = preload("res://tests/fixtures/inventory_fixture.gd")


func test_add_remove_and_definition_ownership() -> void:
	var registry: DefinitionRegistry = F.registry()
	var service := InventoryService.new(registry)
	for id: StringName in [&"pack", &"box", &"bag"]:
		assert_true(service.register_inventory(F.container(id)).ok)
	var item: ItemStack = F.stack(&"wood_1", &"wood", 10)
	assert_true(service.add(&"pack", item).ok)
	item.quantity = 1
	assert_eq(service.get_inventory(&"pack").stacks[0].quantity, 10)
	assert_true(service.remove(&"pack", &"wood_1", 3).ok)
	assert_eq(service.get_inventory(&"pack").stacks[0].quantity, 7)
	assert_eq(service.get_inventory(&"pack").total_weight_kg(F.registry()), 3.5)
	assert_eq(service.get_inventory(&"box").stacks.size(), 0)
	var copy: InventoryState = service.get_inventory(&"pack")
	copy.stacks[0].quantity = 99
	assert_eq(service.get_inventory(&"pack").stacks[0].quantity, 7)
	assert_true(service.add(&"box", F.stack(&"other_wood", &"wood", 9)).ok)
	assert_eq(service.get_inventory(&"pack").stacks[0].quantity, 7)
	assert_eq(service.get_inventory(&"box").stacks[0].quantity, 9)
	assert_eq(service.get_inventory(&"bag").stacks.size(), 0)
	var definition: ItemDefinition = registry.get_definition(&"wood")
	assert_eq(definition.stack_limit, 20)
	assert_eq(definition.unit_weight, 0.5)


func test_initial_and_reinforced_capacity_boundaries() -> void:
	for spec: Array in [[24, 24.0], [32, 32.0]]:
		var service := InventoryService.new(F.registry())
		assert_true(service.register_inventory(F.container(&"pack", spec[0], spec[1])).ok)
		for i: int in range(spec[0]):
			assert_true(service.add(&"pack", F.stack(StringName("knife_%s" % i), &"knife")).ok)
		var before: Dictionary = service.to_snapshot()
		assert_eq(service.add(&"pack", F.stack(&"extra", &"knife")).code, &"no_capacity")
		assert_eq(service.to_snapshot(), before)


func test_soft_weight_hard_weight_and_unlimited_boxes() -> void:
	var service: InventoryService = F.service()
	assert_true(service.add(&"pack", F.stack(&"stone_1", &"stone", 20)).ok)
	assert_false(service.get_inventory(&"pack").is_overburdened(F.registry()))
	assert_true(service.add(&"pack", F.stack(&"stone_2", &"stone", 4)).ok)
	assert_false(service.get_inventory(&"pack").is_overburdened(F.registry()))
	assert_true(service.add(&"pack", F.stack(&"stone_3", &"stone", 6)).ok)
	assert_true(service.get_inventory(&"pack").is_overburdened(F.registry()))
	assert_eq(service.get_inventory(&"pack").total_weight_kg(F.registry()), 30.0)
	var before: Dictionary = service.to_snapshot()
	assert_eq(service.add(&"pack", F.stack(&"stone_4", &"stone")).code, &"no_capacity")
	assert_eq(service.to_snapshot(), before)
	for i: int in range(24):
		assert_true(service.add(&"box", F.stack(StringName("box_%s" % i), &"stone", 20)).ok)
	assert_eq(service.get_inventory(&"box").total_weight_kg(F.registry()), 480.0)
	assert_false(service.get_inventory(&"box").is_overburdened(F.registry()))
	var reinforced := InventoryService.new(F.registry())
	reinforced.register_inventory(F.container(&"pack", 32, 32.0))
	assert_true(reinforced.add(&"pack", F.stack(&"first", &"stone", 20)).ok)
	assert_true(reinforced.add(&"pack", F.stack(&"second", &"stone", 12)).ok)
	assert_false(reinforced.get_inventory(&"pack").is_overburdened(F.registry()))
	assert_true(reinforced.add(&"pack", F.stack(&"third", &"stone", 8)).ok)
	assert_true(reinforced.get_inventory(&"pack").is_overburdened(F.registry()))
	assert_eq(reinforced.get_inventory(&"pack").total_weight_kg(F.registry()), 40.0)
	before = reinforced.to_snapshot()
	assert_eq(reinforced.add(&"pack", F.stack(&"excess", &"stone")).code, &"no_capacity")
	assert_eq(reinforced.to_snapshot(), before)


func test_full_container_merges_and_rejection_does_not_partially_merge() -> void:
	var service := InventoryService.new(F.registry())
	service.register_inventory(F.container(&"pack", 1, 0.0))
	assert_true(service.add(&"pack", F.stack(&"first", &"wood", 15)).ok)
	var before: Dictionary = service.to_snapshot()
	assert_eq(service.add(&"pack", F.stack(&"too_many", &"wood", 6)).code, &"no_capacity")
	assert_eq(service.to_snapshot(), before)
	var result: OperationResult = service.add(&"pack", F.stack(&"absorbed", &"wood", 5))
	assert_true(result.ok)
	assert_has(result.changed_ids, &"first")
	assert_has(result.changed_ids, &"absorbed")
	assert_eq(service.get_inventory(&"pack").stacks[0].instance_id, &"first")
	assert_eq(service.get_inventory(&"pack").stacks[0].quantity, 20)


func test_invalid_operations_are_atomic() -> void:
	var service: InventoryService = F.service()
	service.add(&"pack", F.stack(&"first", &"wood", 5))
	for quantity: int in [0, -1, 6]:
		var before: Dictionary = service.to_snapshot()
		var code: StringName = &"insufficient_items" if quantity == 6 else &"invalid_quantity"
		assert_eq(service.remove(&"pack", &"first", quantity).code, code)
		assert_eq(service.to_snapshot(), before)
	var before: Dictionary = service.to_snapshot()
	assert_eq(service.add(&"pack", F.stack(&"unknown", &"missing")).code, &"unknown_definition")
	assert_eq(
		service.add(&"pack", F.stack(&"liquid", &"clean_water")).code, &"invalid_reference_type"
	)
	assert_eq(service.add(&"pack", F.stack(&"first", &"wood")).code, &"duplicate_instance")
	assert_eq(service.add(&"missing", F.stack(&"new", &"wood")).code, &"unknown_container")
	assert_eq(service.remove(&"pack", &"missing", 1).code, &"unknown_instance")
	assert_eq(service.remove(&"missing", &"first", 1).code, &"unknown_container")
	for quantity: int in [0, -1, 21]:
		assert_eq(
			service.add(&"pack", F.stack(&"bad", &"wood", quantity)).code, &"invalid_quantity"
		)
	assert_eq(service.to_snapshot(), before)
	assert_true(service.remove(&"pack", &"first", 5).ok)
	assert_eq(service.get_inventory(&"pack").stacks.size(), 0)


func test_split_and_sort_preserve_attributes_and_ids() -> void:
	var service: InventoryService = F.service()
	var food: ItemStack = F.stack(&"food_1", &"food", 8)
	food.freshness_remaining_game_minutes = 19.0
	food.origin_definition_ids = [&"shellfish"]
	service.add(&"pack", food)
	service.add(&"pack", F.stack(&"wood_1", &"wood", 3))
	var result: OperationResult = service.split(&"pack", &"food_1", 3)
	assert_true(result.ok)
	var state: InventoryState = service.get_inventory(&"pack")
	assert_eq(state.stacks.size(), 3)
	assert_eq(state.stacks[0].instance_id, &"food_1")
	assert_eq(state.stacks[0].quantity, 5)
	assert_ne(state.stacks[2].instance_id, &"food_1")
	assert_eq(state.stacks[2].quantity, 3)
	assert_eq(state.stacks[2].freshness_remaining_game_minutes, 19.0)
	assert_eq(state.stacks[2].origin_definition_ids, [&"shellfish"])
	var ids: Array[StringName] = []
	for stack: ItemStack in state.stacks:
		ids.append(stack.instance_id)
	assert_true(service.sort(&"pack").ok)
	assert_eq(service.get_inventory(&"pack").stacks.size(), 3)
	for stack: ItemStack in service.get_inventory(&"pack").stacks:
		assert_has(ids, stack.instance_id)
	assert_eq(service.get_inventory(&"pack").stacks[0].definition_id, &"food")


func test_split_failures_do_not_change_state() -> void:
	var service := InventoryService.new(F.registry())
	service.register_inventory(F.container(&"pack", 1))
	service.add(&"pack", F.stack(&"wood_1", &"wood", 10))
	var before: Dictionary = service.to_snapshot()
	for quantity: int in [0, -1, 10, 11]:
		assert_false(service.split(&"pack", &"wood_1", quantity).ok)
		assert_eq(service.to_snapshot(), before)
	assert_eq(service.split(&"pack", &"wood_1", 2).code, &"no_capacity")
	assert_eq(service.split(&"missing", &"wood_1", 2).code, &"unknown_container")
	assert_eq(service.split(&"pack", &"missing", 2).code, &"unknown_instance")
	assert_eq(service.sort(&"missing").code, &"unknown_container")
	assert_eq(service.to_snapshot(), before)


func test_decimal_weights_accept_exact_limit_without_roundoff_rejection() -> void:
	var registry: DefinitionRegistry = F.registry()
	var definition := ItemDefinition.new()
	definition.definition_id = &"small"
	definition.unit_weight = 0.1
	definition.stack_limit = 1
	assert_true(registry.register(definition).ok)
	var service := InventoryService.new(registry)
	service.register_inventory(F.container(&"pack", 400, 24.0))
	for i: int in range(300):
		assert_true(service.add(&"pack", F.stack(StringName("small_%s" % i), &"small")).ok)
		if i == 239:
			assert_false(service.get_inventory(&"pack").is_overburdened(registry))
	var before: Dictionary = service.to_snapshot()
	assert_eq(service.add(&"pack", F.stack(&"excess", &"small")).code, &"no_capacity")
	assert_eq(service.to_snapshot(), before)
