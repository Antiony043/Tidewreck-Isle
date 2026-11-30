extends "res://addons/gut/test.gd"

var registry: DefinitionRegistry
var inventory: InventoryService
var locks: ReservationService
var crafting: CraftingService


func before_each() -> void:
	registry = DefinitionRegistry.new()
	assert_true(registry.load_catalog(load("res://data/catalog.tres")).ok)
	inventory = InventoryService.new(registry)
	for id: StringName in [&"pack", &"box"]:
		var state := InventoryState.new()
		state.container_id = id
		assert_true(inventory.register_inventory(state).ok)
	locks = ReservationService.new(inventory)
	crafting = CraftingService.new(registry, inventory, locks)


func test_broken_tool_repairs_half_max_and_preserves_identity_and_metadata() -> void:
	_add(&"tool", &"salvage_knife", 1, 0.0)
	_materials()
	var before := inventory.get_item(&"pack", &"tool").to_snapshot()
	var result := _start()
	assert_true(result.ok, String(result.code))
	if not result.ok:
		return
	var id: StringName = result.changed_ids[0]
	var action := locks.get_action(id)
	assert_eq(action.remaining_duration, 10.0)
	assert_eq(action.parameters.repair_target, "tool")
	assert_false(action.parameters.has("clean_water_target"))
	assert_true(locks.advance_action(id, 1.0, 10.0).ok)
	assert_true(locks.complete(id, crafting.output_for(locks.get_action(id))).ok)
	var expected: Dictionary = before.duplicate(true)
	var definition: ItemDefinition = registry.get_definition(&"salvage_knife")
	expected.durability = definition.max_durability * 0.5
	assert_eq(inventory.get_item(&"pack", &"tool").to_snapshot(), expected)
	assert_eq(inventory.get_item(&"pack", &"scrap").quantity, 1)
	assert_eq(inventory.get_item(&"pack", &"fiber").quantity, 2)
	var settled := locks.to_snapshot()
	assert_true(locks.complete(id, crafting.output_for(locks.get_action(id))).ok)
	assert_eq(locks.to_snapshot(), settled, "重复结算不重复修理或扣料")


func test_repair_clamps_to_maximum() -> void:
	var definition: ItemDefinition = registry.get_definition(&"stone_axe")
	_add(&"tool", &"stone_axe", 1, definition.max_durability - 1.0)
	_materials()
	var result := _start()
	assert_true(result.ok, String(result.code))
	if not result.ok:
		return
	var id: StringName = result.changed_ids[0]
	assert_true(locks.advance_action(id, 1.0, 10.0).ok)
	assert_true(locks.complete(id, crafting.output_for(locks.get_action(id))).ok)
	assert_eq(inventory.get_item(&"pack", &"tool").durability, definition.max_durability)


func test_target_and_materials_are_locked_and_cancel_leaves_every_item_unchanged() -> void:
	_add(&"tool", &"drill", 1, 1.0)
	_materials()
	var before := inventory.to_snapshot()
	var result := _start()
	assert_true(result.ok, String(result.code))
	if not result.ok:
		return
	var id: StringName = result.changed_ids[0]
	assert_eq(inventory.available_quantity(&"pack", &"tool"), 0)
	assert_eq(inventory.available_quantity(&"pack", &"scrap"), 1)
	assert_eq(inventory.available_quantity(&"pack", &"fiber"), 2)
	var tool_line: Dictionary = locks.get_action(id).reservations[-1]
	assert_eq(tool_line.expected_definition_id, "drill")
	assert_eq(tool_line.quantity, 1)
	assert_false(tool_line.has("wear_tool"))
	var reserved := locks.to_snapshot()
	assert_false(inventory.transfer(&"pack", &"box", &"tool", 1).ok)
	assert_false(inventory.wear_tool(&"tool").ok)
	assert_false(_start().ok)
	assert_eq(locks.to_snapshot(), reserved)
	assert_true(locks.release_unsettled(id).ok)
	assert_eq(inventory.to_snapshot(), before)


func test_missing_materials_full_durability_and_invalid_targets_do_not_mutate_state() -> void:
	_add(&"tool", &"stone_knife", 1, 0.0)
	var before := locks.to_snapshot()
	assert_false(_start().ok)
	assert_eq(locks.to_snapshot(), before)
	_materials()
	var definition: ItemDefinition = registry.get_definition(&"pickaxe")
	_add(&"full", &"pickaxe", 1, definition.max_durability)
	var torch := ItemDefinition.new()
	torch.definition_id = &"repair_test_torch"
	torch.max_durability = 100.0
	assert_true(registry.register(torch).ok)
	_add(&"torch", &"repair_test_torch", 1, 1.0)
	for target: StringName in [&"full", &"torch", &"scrap", &"missing", &""]:
		before = locks.to_snapshot()
		assert_false(crafting.start(&"r_repair_light", &"", &"", &"", target, &"bench").ok)
		assert_eq(locks.to_snapshot(), before)
	assert_true(inventory.transfer(&"pack", &"box", &"tool", 1).ok)
	before = locks.to_snapshot()
	assert_false(_start(&"box").ok, "打开箱子里的工具不能冒充背包目标")
	assert_eq(locks.to_snapshot(), before)


func test_full_pack_replaces_target_in_place_using_open_box_materials() -> void:
	_add(&"tool", &"pickaxe", 1, 0.0)
	_materials(&"box")
	var snapshot := inventory.to_snapshot()
	snapshot.inventories[0].slot_limit = 1
	assert_true(inventory.restore(snapshot).ok)
	var result := _start(&"box")
	assert_true(result.ok, String(result.code))
	if not result.ok:
		return
	var id: StringName = result.changed_ids[0]
	assert_true(locks.advance_action(id, 1.0, 10.0).ok)
	assert_true(locks.complete(id, crafting.output_for(locks.get_action(id))).ok)
	assert_eq(inventory.get_inventory(&"pack").stacks.size(), 1)
	assert_gt(inventory.get_item(&"pack", &"tool").durability, 0.0)


func test_output_uses_current_durability_and_does_not_mutate_inventory() -> void:
	_add(&"tool", &"salvage_knife", 1, 10.0)
	_materials()
	var result := _start()
	assert_true(result.ok, String(result.code))
	if not result.ok:
		return
	var id: StringName = result.changed_ids[0]
	inventory._owned_item(&"tool").durability = 5.0
	var before := inventory.to_snapshot()
	var output := crafting.output_for(locks.get_action(id))
	var definition: ItemDefinition = registry.get_definition(&"salvage_knife")
	assert_eq(output.durability, 5.0 + definition.max_durability * 0.5)
	assert_eq(inventory.to_snapshot(), before)


func test_catalog_repair_has_dynamic_output_and_requires_repair_bench() -> void:
	var recipe := registry.get_definition(&"r_repair_light") as RecipeDefinition
	assert_not_null(recipe)
	if recipe == null:
		return
	assert_eq(recipe.get("restores_durability"), true)
	assert_eq(recipe.output_definition_id, &"")
	assert_eq(recipe.output_quantity, 1)
	assert_eq(recipe.output_volume_l, 0.0)
	assert_eq(recipe.materials, {&"scrap": 1, &"fiber": 2})
	assert_eq(CraftingService.bench_for(&"r_repair_light"), &"b_repair_bench")
	_add(&"tool", &"stone_knife", 1, 0.0)
	_materials()
	assert_false(crafting.start(&"r_repair_light", &"", &"", &"", &"tool").ok)


func test_registry_validates_dynamic_output_combinations_and_materials() -> void:
	var valid := _repair_recipe()
	assert_true(registry.register(valid).ok)
	for field: String in ["output_definition_id", "output_quantity", "output_volume_l"]:
		var invalid := _repair_recipe()
		invalid.definition_id = StringName("bad_" + field)
		if field == "output_definition_id":
			invalid.output_definition_id = &"stone_knife"
		elif field == "output_quantity":
			invalid.output_quantity = 2
		else:
			invalid.output_volume_l = 1.0
		assert_false(registry.register(invalid).ok)
		assert_null(registry.get_definition(invalid.definition_id))
	for material: StringName in [&"missing", &"clean_water"]:
		var invalid := _repair_recipe()
		invalid.definition_id = StringName("bad_material_" + String(material))
		invalid.materials = {material: 1}
		assert_false(registry.register(invalid).ok)
	var invalid := _repair_recipe()
	invalid.definition_id = &"bad_material_quantity"
	invalid.materials = {&"scrap": 0}
	assert_false(registry.register(invalid).ok)
	var ordinary := RecipeDefinition.new()
	ordinary.definition_id = &"ordinary_missing_output"
	ordinary.materials = {&"scrap": 1}
	assert_false(registry.register(ordinary).ok)


func _repair_recipe() -> RecipeDefinition:
	var recipe := RecipeDefinition.new()
	recipe.definition_id = &"dynamic_test"
	recipe.materials = {&"scrap": 1}
	recipe.set("restores_durability", true)
	return recipe


func _start(other: StringName = &"") -> OperationResult:
	return crafting.start(&"r_repair_light", other, &"", &"", &"tool", &"bench")


func _materials(container: StringName = &"pack") -> void:
	_add(&"scrap", &"scrap", 2, 0.0, container)
	_add(&"fiber", &"fiber", 4, 0.0, container)


func _add(
	id: StringName,
	definition: StringName,
	quantity: int,
	durability: float,
	container: StringName = &"pack"
) -> void:
	var stack := ItemStack.new()
	stack.instance_id = id
	stack.definition_id = definition
	stack.quantity = quantity
	stack.durability = durability
	stack.origin_definition_ids = [&"salvaged_origin"]
	assert_true(inventory.add(container, stack).ok)
