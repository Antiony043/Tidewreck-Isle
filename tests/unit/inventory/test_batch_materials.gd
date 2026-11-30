extends "res://addons/gut/test.gd"

var _definitions: DefinitionRegistry
var _inventory: InventoryService
var _locks: ReservationService
var _crafting: CraftingService


func before_each() -> void:
	_definitions = DefinitionRegistry.new()
	assert_true(_definitions.load_catalog(load("res://data/catalog.tres")).ok)
	_inventory = InventoryService.new(_definitions)
	var pack := InventoryState.new()
	pack.container_id = &"pack"
	assert_true(_inventory.register_inventory(pack).ok)
	_locks = ReservationService.new(_inventory)
	_crafting = CraftingService.new(_definitions, _inventory, _locks)
	_crafting.knows_plan = func(_id: StringName) -> bool: return true


func _add(id: StringName, count: int = 1) -> ItemStack:
	var item := ItemStack.new()
	item.instance_id = StringName("batch_fixture_" + id)
	item.definition_id = id
	item.quantity = count
	item.durability = _definitions.get_definition(id).max_durability
	assert_true(_inventory.add(&"pack", item).ok)
	return item


func test_arrows_split_outputs_at_stack_limit_and_keep_single_knife() -> void:
	_add(&"wood", 8)
	_add(&"stone", 4)
	_add(&"fiber", 4)
	var knife := _add(&"stone_knife")
	var result := _crafting.start(&"r_arrow", &"", &"", &"", &"", &"", 4)
	assert_true(result.ok)
	if not result.ok:
		return
	var id := result.changed_ids[0]
	assert_true(_locks.advance_action(id, 0.0, 20.0).ok)
	var outputs := _crafting.outputs_for(_locks.get_action(id))
	var total := 0
	for output: ItemStack in outputs:
		total += output.quantity
		assert_lte(output.quantity, _definitions.get_definition(&"arrow").stack_limit)
	assert_eq(total, 24)
	assert_true(_locks.complete_outputs(id, outputs).ok)
	assert_true(_locks.complete_outputs(id, outputs).ok)
	assert_eq(_crafting.ingredient_counts(&"").get(&"arrow", 0), 24)
	assert_eq(_inventory.get_item(&"pack", knife.instance_id).durability, knife.durability)
	assert_eq(_crafting.ingredient_counts(&"").get(&"stone_knife", 0), 1)
	assert_eq(_definitions.get_definition(&"r_arrow").materials[&"wood"], 2)


func test_two_brews_reserve_total_clean_water_and_keep_pot() -> void:
	_add(&"herb", 4)
	_add(&"wood", 2)
	var pot := _add(&"clay_pot")
	var liquids := LiquidService.new(_inventory)
	assert_true(liquids.fill(pot.instance_id, &"clean_water", 1.5).ok)
	var result := _crafting.start(&"r_tea", &"", &"unit_fire", &"", &"", &"", 2)
	assert_true(result.ok)
	if not result.ok:
		return
	var id := result.changed_ids[0]
	assert_true(_locks.advance_action(id, 0.0, 16.0).ok)
	assert_true(_locks.complete_outputs(id, _crafting.outputs_for(_locks.get_action(id))).ok)
	assert_eq(_crafting.ingredient_counts(&"").get(&"herbal_tea", 0), 4)
	assert_eq(_inventory.get_item(&"pack", pot.instance_id).liquid_volume_l, 0.5)
	assert_eq(_crafting.ingredient_counts(&"").get(&"clay_pot", 0), 1)


func test_one_pot_and_one_repair_target_are_explicit_single_batch_operations() -> void:
	var before := _locks.to_snapshot()
	assert_eq(_crafting.start(&"r_boil", &"", &"fire", &"", &"", &"", 2).code, &"single_batch_only")
	assert_eq(
		_crafting.start(&"r_repair_light", &"", &"", &"", &"", &"bench", 2).code,
		&"single_batch_only"
	)
	assert_eq(_locks.to_snapshot(), before)
