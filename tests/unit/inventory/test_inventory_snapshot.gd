extends "res://addons/gut/test.gd"

const F = preload("res://tests/fixtures/inventory_fixture.gd")


func test_state_and_service_roundtrip_json_preserve_every_field() -> void:
	var service: InventoryService = F.service()
	var vessel: ItemStack = F.stack(&"vessel_1", &"vessel")
	vessel.liquid_definition_id = &"clean_water"
	vessel.liquid_volume_l = 0.5
	vessel.origin_definition_ids = [&"vessel"]
	service.add(&"pack", vessel)
	service.add(&"box", F.stack(&"knife_1", &"knife"))
	var food: ItemStack = F.stack(&"food_1", &"food", 6)
	food.freshness_remaining_game_minutes = 19.5
	food.origin_definition_ids = [&"shellfish", &"fish"]
	service.add(&"bag", food)
	var encoded: Dictionary = JSON.parse_string(JSON.stringify(service.to_snapshot()))
	var restored := InventoryService.new(F.registry())
	assert_true(restored.restore(encoded).ok)
	assert_eq(restored.to_snapshot(), service.to_snapshot())
	assert_almost_eq(restored.get_inventory(&"pack").total_weight_kg(F.registry()), 0.8, 0.00001)
	var state := InventoryState.new()
	assert_true(state.restore(encoded.inventories[0], F.registry()).ok)
	assert_eq(state.to_snapshot(), service.get_inventory(&"pack").to_snapshot())
	encoded.inventories[0].stacks[0].origin_definition_ids.append("other")
	assert_eq(service.get_inventory(&"pack").stacks[0].origin_definition_ids, [&"vessel"])
	var exported: Dictionary = state.to_snapshot()
	exported.stacks[0].quantity = 99
	assert_eq(state.stacks[0].quantity, 1)


func test_bad_stack_fields_reject_restore_without_changing_old_state() -> void:
	var state: InventoryState = F.container(&"old")
	state.stacks = [F.stack(&"old_wood", &"wood", 5)]
	var before: Dictionary = state.to_snapshot()
	for spec: Array in [
		["quantity", 0],
		["quantity", -1],
		["quantity", 21],
		["quantity", 1.5],
		["quantity", true],
		["quantity", "1"],
		["quantity", INF],
		["instance_id", ""],
		["instance_id", 3],
		["definition_id", "missing"],
		["durability", -1.0],
		["durability", 1.0],
		["durability", NAN],
		["freshness_remaining_game_minutes", 0.0],
		["freshness_remaining_game_minutes", -2.0],
		["liquid_volume_l", 0.5],
		["liquid_volume_l", INF],
		["liquid_definition_id", "clean_water"],
		["origin_definition_ids", [""]],
		["origin_definition_ids", ["wood", "wood"]]
	]:
		var broken: Dictionary = before.duplicate(true)
		broken.stacks[0][spec[0]] = spec[1]
		assert_false(state.restore(broken, F.registry()).ok, str(spec))
		assert_eq(state.to_snapshot(), before)
	var missing: Dictionary = before.duplicate(true)
	missing.stacks[0].erase("durability")
	assert_false(state.restore(missing, F.registry()).ok)
	assert_eq(state.to_snapshot(), before)


func test_bad_container_fields_and_duplicate_ids_are_atomic() -> void:
	var state: InventoryState = F.container(&"old")
	state.stacks = [F.stack(&"old_wood", &"wood", 5)]
	var before: Dictionary = state.to_snapshot()
	for spec: Array in [
		["container_id", ""],
		["container_id", 5],
		["slot_limit", 0],
		["slot_limit", 1.5],
		["soft_weight_limit_kg", -1.0],
		["soft_weight_limit_kg", INF],
		["stacks", {}]
	]:
		var broken: Dictionary = before.duplicate(true)
		broken[spec[0]] = spec[1]
		assert_false(state.restore(broken, F.registry()).ok)
		assert_eq(state.to_snapshot(), before)
	var duplicate: Dictionary = before.duplicate(true)
	duplicate.stacks.append(duplicate.stacks[0].duplicate(true))
	assert_eq(state.restore(duplicate, F.registry()).code, &"duplicate_instance")
	assert_eq(state.to_snapshot(), before)
	duplicate.stacks[1].instance_id = "other"
	duplicate.slot_limit = 1
	assert_eq(state.restore(duplicate, F.registry()).code, &"no_capacity")
	assert_eq(state.to_snapshot(), before)


func test_service_registration_and_global_restore_reject_duplicate_id_atomically() -> void:
	var service: InventoryService = F.service()
	service.add(&"pack", F.stack(&"same", &"wood", 5))
	var before: Dictionary = service.to_snapshot()
	var other: InventoryState = F.container(&"other")
	other.stacks = [F.stack(&"same", &"wood")]
	assert_eq(service.register_inventory(other).code, &"duplicate_instance")
	assert_eq(service.register_inventory(F.container(&"pack")).code, &"duplicate_container")
	assert_eq(service.to_snapshot(), before)
	var broken: Dictionary = before.duplicate(true)
	broken.inventories[1].stacks = broken.inventories[0].stacks.duplicate(true)
	assert_eq(service.restore(broken).code, &"duplicate_instance")
	assert_eq(service.to_snapshot(), before)
	broken = before.duplicate(true)
	broken.inventories.append(broken.inventories[0].duplicate(true))
	assert_eq(service.restore(broken).code, &"duplicate_container")
	assert_eq(service.to_snapshot(), before)
	broken = before.duplicate(true)
	broken.inventories[1].slot_limit = -1
	assert_false(service.restore(broken).ok)
	assert_eq(service.to_snapshot(), before)
	assert_false(service.restore({"inventories": {}}).ok)
	assert_eq(service.to_snapshot(), before)


func test_definition_durability_freshness_and_liquid_fields_are_validated() -> void:
	for field: String in ["max_durability", "shelf_life_game_minutes", "liquid_capacity_l"]:
		for value: float in [-1.0, INF, NAN]:
			var definition := ItemDefinition.new()
			definition.definition_id = &"bad"
			definition.set(field, value)
			assert_false(DefinitionRegistry.new().register(definition).ok)
	var vessel := ItemDefinition.new()
	vessel.definition_id = &"vessel"
	vessel.stack_limit = 2
	vessel.liquid_capacity_l = 1.0
	assert_eq(DefinitionRegistry.new().register(vessel).code, &"invalid_stack_limit")


func test_perishable_tool_and_vessel_validation_boundaries() -> void:
	for id: StringName in [&"food", &"knife", &"vessel"]:
		var state: InventoryState = F.container(&"pack")
		state.stacks = [F.stack(&"item", id)]
		var valid: Dictionary = state.to_snapshot()
		assert_true(state.restore(valid, F.registry()).ok)
		var before: Dictionary = state.to_snapshot()
		var field: String = "freshness_remaining_game_minutes"
		var values: Array = [-1.0, 101.0, NAN]
		if id == &"knife":
			field = "durability"
			values = [-1.0, 81.0, INF]
		elif id == &"vessel":
			field = "liquid_volume_l"
			values = [-1.0, 2.1, NAN]
		for value: Variant in values:
			var broken: Dictionary = valid.duplicate(true)
			broken.stacks[0][field] = value
			assert_false(state.restore(broken, F.registry()).ok)
			assert_eq(state.to_snapshot(), before)
	var vessel_state: InventoryState = F.container(&"pack")
	var vessel: ItemStack = F.stack(&"vessel_1", &"vessel")
	vessel.liquid_volume_l = 2.0
	vessel.liquid_definition_id = &"clean_water"
	vessel_state.stacks = [vessel]
	assert_true(vessel_state.validate(F.registry()).ok)
	vessel.liquid_definition_id = &"wood"
	assert_eq(vessel_state.validate(F.registry()).code, &"invalid_reference_type")
	vessel.liquid_definition_id = &"unknown"
	assert_eq(vessel_state.validate(F.registry()).code, &"unknown_definition")


func test_existing_overweight_snapshot_restores_and_duplicate_registration_isolated() -> void:
	var service := InventoryService.new(F.registry())
	var state: InventoryState = F.container(&"pack", 24, 1.0)
	state.stacks = [F.stack(&"wood_1", &"wood", 20)]
	assert_true(service.register_inventory(state).ok)
	state.stacks[0].quantity = 1
	assert_eq(service.get_inventory(&"pack").stacks[0].quantity, 20)
	var snapshot: Dictionary = JSON.parse_string(JSON.stringify(service.to_snapshot()))
	assert_true(service.restore(snapshot).ok)
	assert_eq(service.get_inventory(&"pack").total_weight_kg(F.registry()), 10.0)


func test_invalid_schema_versions_return_failure_and_preserve_old_state() -> void:
	var service: InventoryService = F.service()
	assert_true(service.add(&"pack", F.stack(&"wood_1", &"wood", 5)).ok)
	var before: Dictionary = service.to_snapshot()
	for version: Variant in [true, false, [], {}, "1", null, NAN, INF, -INF, 0, 2, 1.5]:
		var broken: Dictionary = before.duplicate(true)
		broken.schema_version = version
		var result: OperationResult = service.restore(broken)
		assert_not_null(
			result, "Invalid schema version must return OperationResult: %s" % [version]
		)
		if result != null:
			assert_false(result.ok)
			assert_eq(result.code, &"invalid_inventory_snapshot")
		assert_eq(service.to_snapshot(), before)
	var missing: Dictionary = before.duplicate(true)
	missing.erase("schema_version")
	var result: OperationResult = service.restore(missing)
	assert_not_null(result)
	if result != null:
		assert_false(result.ok)
	assert_eq(service.to_snapshot(), before)
	var json_version: Dictionary = before.duplicate(true)
	json_version.schema_version = 1.0
	result = service.restore(json_version)
	assert_not_null(result)
	if result != null:
		assert_true(result.ok)
	assert_eq(service.to_snapshot(), before)


func test_quantity_accepts_highest_json_safe_integer_and_rejects_next_integer() -> void:
	assert_true(ItemStack.positive_integer(9007199254740991))
	assert_true(ItemStack.positive_integer(float(9007199254740991)))
	assert_false(ItemStack.positive_integer(9007199254740992))
	assert_false(ItemStack.positive_integer(float(9007199254740992)))


func test_highest_legal_merged_quantity_survives_json_service_restore() -> void:
	var registry: DefinitionRegistry = F.registry()
	var definition := ItemDefinition.new()
	definition.definition_id = &"large_stack"
	definition.stack_limit = 9007199254740991
	assert_true(registry.register(definition).ok)
	var service := InventoryService.new(registry)
	assert_true(service.register_inventory(F.container(&"box", 24, 0.0)).ok)
	assert_true(service.add(&"box", F.stack(&"first", &"large_stack", 4503599627370496)).ok)
	assert_true(service.add(&"box", F.stack(&"second", &"large_stack", 4503599627370495)).ok)
	var state: InventoryState = service.get_inventory(&"box")
	assert_eq(state.stacks.size(), 1)
	assert_eq(state.stacks[0].quantity, 9007199254740991)
	assert_true(state.validate(registry).ok)
	var snapshot: Dictionary = JSON.parse_string(JSON.stringify(service.to_snapshot()))
	var restored := InventoryService.new(registry)
	assert_true(restored.restore(snapshot).ok)
	assert_eq(restored.to_snapshot(), service.to_snapshot())
