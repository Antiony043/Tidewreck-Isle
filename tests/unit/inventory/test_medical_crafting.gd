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
	crafting.knows_plan = func(_id: StringName) -> bool: return true


func test_catalog_records_real_costs_outputs_durations_and_workbench() -> void:
	var cloth := registry.get_definition(&"r_cloth") as RecipeDefinition
	var salve := registry.get_definition(&"r_salve") as RecipeDefinition
	assert_not_null(cloth)
	assert_not_null(salve)
	if cloth == null or salve == null:
		return
	assert_eq(cloth.materials, {&"fiber": 8})
	assert_eq(cloth.output_definition_id, &"cloth")
	assert_eq(cloth.output_quantity, 1)
	assert_eq(cloth.duration_game_minutes, 10.0)
	assert_eq(salve.materials, {&"herb": 4, &"resin": 1})
	assert_eq(salve.output_definition_id, &"salve")
	assert_eq(salve.output_quantity, 2)
	assert_eq(salve.duration_game_minutes, 12.0)
	for id: StringName in [&"r_cloth", &"r_salve", &"r_pickaxe"]:
		assert_eq(CraftingService.bench_for(id), &"b_workbench")
	for id: StringName in [&"salve", &"antibiotic"]:
		var item := registry.get_definition(id) as ItemDefinition
		assert_not_null(item)
		if item == null:
			continue
		assert_eq(item.unit_weight, 0.1 if id == &"salve" else 0.05)
		assert_eq(item.stack_limit, 10)
		assert_eq(item.shelf_life_game_minutes, 0.0)


func test_workbench_and_blueprint_gate_before_reserving_materials() -> void:
	_materials()
	_water()
	var before := locks.to_snapshot()
	assert_false(crafting.start(&"r_salve", &"").ok)
	assert_false(crafting.start(&"r_salve", &"", &"fire").ok)
	crafting.knows_plan = func(id: StringName) -> bool:
		assert_eq(id, &"bp_salve")
		return false
	assert_eq(_start().code, &"missing_blueprint")
	assert_eq(locks.to_snapshot(), before)


func test_fiber_weaves_cloth_then_supplies_existing_bandage_recipe_without_blueprint() -> void:
	_add(&"fiber", &"fiber", 8)
	crafting.knows_plan = func(_id: StringName) -> bool: return false
	assert_false(crafting.start(&"r_cloth", &"").ok)
	var started := _start(&"r_cloth")
	assert_true(started.ok, String(started.code))
	if not started.ok:
		return
	var id: StringName = started.changed_ids[0]
	assert_eq(locks.get_action(id).remaining_duration, 10.0)
	assert_eq(inventory.available_quantity(&"pack", &"fiber"), 0)
	_complete(id)
	assert_null(inventory.get_item(&"pack", &"fiber"))
	assert_eq(crafting.ingredient_counts(&"").get(&"cloth", 0), 1)
	started = crafting.start(&"r_bandage", &"")
	assert_true(started.ok, String(started.code))
	if started.ok:
		_complete(started.changed_ids[0])
	assert_eq(crafting.ingredient_counts(&"").get(&"cloth", 0), 0)
	assert_eq(crafting.ingredient_counts(&"").get(&"bandage", 0), 2)


func test_salve_consumes_quarter_litre_and_preserves_canteen_without_a_pot() -> void:
	_materials()
	_water()
	var started := _start()
	assert_true(started.ok, String(started.code))
	if not started.ok:
		return
	var id: StringName = started.changed_ids[0]
	assert_eq(locks.get_action(id).remaining_duration, 12.0)
	assert_eq(locks.get_action(id).parameters.bench, "bench")
	assert_eq(inventory.get_item(&"pack", &"water").liquid_volume_l, 0.5)
	_complete(id)
	assert_eq(inventory.get_item(&"pack", &"water").liquid_volume_l, 0.25)
	assert_eq(inventory.get_item(&"pack", &"water").liquid_definition_id, &"clean_water")
	assert_eq(inventory.get_item(&"pack", &"water").quantity, 1)
	assert_eq(inventory.get_item(&"pack", &"herb").quantity, 4)
	assert_eq(inventory.get_item(&"pack", &"resin").quantity, 1)
	assert_eq(crafting.ingredient_counts(&"").get(&"salve", 0), 2)
	var settled := locks.to_snapshot()
	assert_true(locks.complete(id, crafting.output_for(locks.get_action(id))).ok)
	assert_eq(locks.to_snapshot(), settled)


func test_exact_water_volume_empties_but_preserves_vessel() -> void:
	_materials()
	_water(&"water", &"clean_water", 0.25)
	var started := _start()
	assert_true(started.ok, String(started.code))
	if not started.ok:
		return
	_complete(started.changed_ids[0])
	var vessel := inventory.get_item(&"pack", &"water")
	assert_not_null(vessel)
	assert_eq(vessel.liquid_volume_l, 0.0)
	assert_eq(vessel.liquid_definition_id, &"")


func test_missing_polluted_and_insufficient_water_leave_materials_unchanged() -> void:
	_materials()
	var before := locks.to_snapshot()
	assert_eq(_start().code, &"needs_clean_water")
	assert_eq(locks.to_snapshot(), before)
	_water(&"raw", &"raw_water", 1.0)
	before = locks.to_snapshot()
	assert_eq(_start().code, &"needs_clean_water")
	assert_eq(locks.to_snapshot(), before)
	_water(&"water", &"clean_water", 0.125)
	before = locks.to_snapshot()
	assert_eq(_start().code, &"needs_clean_water")
	assert_eq(locks.to_snapshot(), before)


func test_materials_and_vessel_share_reservation_and_cancel_preserves_everything() -> void:
	_materials(&"box")
	_water()
	var before := inventory.to_snapshot()
	var started := _start(&"r_salve", &"box")
	assert_true(started.ok, String(started.code))
	if not started.ok:
		return
	var id: StringName = started.changed_ids[0]
	assert_eq(inventory.available_quantity(&"pack", &"water"), 0)
	assert_eq(inventory.available_quantity(&"box", &"herb"), 4)
	assert_eq(inventory.available_quantity(&"box", &"resin"), 1)
	assert_eq(locks.get_action(id).reservations.size(), 3)
	assert_false(inventory.transfer(&"pack", &"box", &"water", 1).ok)
	assert_false(LiquidService.new(inventory).drink(&"water").ok)
	assert_eq(_start(&"r_salve", &"box").code, &"needs_clean_water")
	assert_true(locks.release_unsettled(id).ok)
	assert_eq(inventory.to_snapshot(), before)


func test_missing_materials_and_full_pack_reject_without_spending_any_inputs() -> void:
	_water()
	var before := locks.to_snapshot()
	assert_eq(_start().code, &"insufficient_items")
	assert_eq(locks.to_snapshot(), before)
	_materials(&"box")
	var snapshot := inventory.to_snapshot()
	snapshot.inventories[0].slot_limit = 1
	assert_true(inventory.restore(snapshot).ok)
	before = locks.to_snapshot()
	assert_eq(_start(&"r_salve", &"box").code, &"no_capacity")
	assert_eq(locks.to_snapshot(), before)


func test_capacity_changes_while_crafting_do_not_spend_inputs_on_completion_failure() -> void:
	_materials(&"box")
	_water()
	var started := _start(&"r_salve", &"box")
	assert_true(started.ok, String(started.code))
	if not started.ok:
		return
	var id: StringName = started.changed_ids[0]
	var snapshot := inventory.to_snapshot()
	snapshot.inventories[0].slot_limit = 1
	assert_true(inventory.restore(snapshot).ok)
	assert_true(locks.advance_action(id, 0.0, 12.0).ok)
	var before := locks.to_snapshot()
	assert_eq(locks.complete(id, crafting.output_for(locks.get_action(id))).code, &"no_capacity")
	assert_eq(locks.to_snapshot(), before)
	assert_true(locks.release_unsettled(id).ok)
	assert_eq(inventory.get_item(&"pack", &"water").liquid_volume_l, 0.5)


func _start(recipe: StringName = &"r_salve", other: StringName = &"") -> OperationResult:
	return crafting.start(recipe, other, &"", &"", &"", &"bench")


func _complete(id: StringName) -> void:
	var action := locks.get_action(id)
	assert_true(locks.advance_action(id, 0.0, action.remaining_duration).ok)
	assert_true(locks.complete(id, crafting.output_for(locks.get_action(id))).ok)


func _materials(container: StringName = &"pack") -> void:
	_add(&"herb", &"herb", 8, container)
	_add(&"resin", &"resin", 2, container)


func _water(
	id: StringName = &"water", liquid: StringName = &"clean_water", litres: float = 0.5
) -> void:
	var stack := ItemStack.new()
	stack.instance_id = id
	stack.definition_id = &"canteen"
	stack.liquid_definition_id = liquid
	stack.liquid_volume_l = litres
	assert_true(inventory.add(&"pack", stack).ok)


func _add(
	id: StringName, definition: StringName, quantity: int, container: StringName = &"pack"
) -> void:
	var stack := ItemStack.new()
	stack.instance_id = id
	stack.definition_id = definition
	stack.quantity = quantity
	assert_true(inventory.add(container, stack).ok)
