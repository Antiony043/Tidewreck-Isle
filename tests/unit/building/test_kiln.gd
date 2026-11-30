extends "res://addons/gut/test.gd"

const F := preload("res://tests/fixtures/inventory_fixture.gd")
const KILN_PATH := "res://src/building/kiln_state.gd"
var kiln: Variant
var inventory: InventoryService
var locks: ReservationService


func before_each() -> void:
	kiln = null
	assert_true(FileAccess.file_exists(KILN_PATH), "炭窑作业规则尚未实现")
	if not FileAccess.file_exists(KILN_PATH):
		return
	inventory = F.service()
	for id: StringName in [&"ore", &"charcoal", &"scrap"]:
		var item := ItemDefinition.new()
		item.definition_id = id
		item.unit_weight = 0.2
		item.stack_limit = 20
		assert_true(inventory._registry.register(item).ok)
	for spec: Array in [
		[&"r_charcoal", {&"wood": 6}, &"charcoal", 4, 120.0],
		[&"r_refine", {&"ore": 3, &"charcoal": 2}, &"scrap", 3, 180.0]
	]:
		var recipe := RecipeDefinition.new()
		recipe.definition_id = spec[0]
		recipe.materials.assign(spec[1])
		recipe.output_definition_id = spec[2]
		recipe.output_quantity = spec[3]
		recipe.duration_game_minutes = spec[4]
		assert_true(inventory._registry.register(recipe).ok)
	locks = ReservationService.new(inventory)
	kiln = load(KILN_PATH).new(&"facility_kiln", inventory, locks)
	assert_true(kiln.register_containers().ok)


func test_charcoal_reserves_only_station_input_and_outputs_to_station() -> void:
	if kiln == null:
		return
	assert_true(inventory.add(&"pack", F.stack(&"wood_stock", &"wood", 12)).ok)
	assert_false(kiln.start(&"r_charcoal").ok, "背包木料不能隔空烧制")
	assert_true(kiln.deposit(&"wood_stock", 12).ok)
	assert_true(kiln.start(&"r_charcoal").ok)
	var action: StringName = kiln.action_id
	assert_eq(inventory.available_quantity(kiln.input_id, &"wood_stock"), 6)
	assert_eq(kiln.withdraw_input(&"wood_stock", 7).code, &"reserved_items")
	assert_true(kiln.withdraw_input(&"wood_stock", 6).ok)
	assert_false(kiln.start(&"r_refine").ok)
	kiln.advance(119.0)
	assert_eq(inventory.get_inventory(kiln.output_id).stacks.size(), 0)
	kiln.advance(1.0)
	assert_eq(kiln.action_id, &"")
	assert_eq(inventory.get_inventory(kiln.input_id).stacks.size(), 0)
	var output: ItemStack = inventory.get_inventory(kiln.output_id).stacks[0]
	assert_eq(output.definition_id, &"charcoal")
	assert_eq(output.quantity, 4)
	assert_eq(inventory.get_inventory(&"pack").stacks.size(), 1)
	assert_true(locks.complete_outputs(action, [], kiln.output_id).ok)
	kiln.advance(500)
	assert_eq(inventory.get_inventory(kiln.output_id).stacks[0].quantity, 4)
	assert_true(kiln.collect(output.instance_id, 4).ok)
	assert_eq(inventory.get_item(&"pack", output.instance_id).quantity, 4)


func test_cancel_releases_both_refining_inputs_without_consuming_them() -> void:
	if kiln == null:
		return
	for id: StringName in [&"ore", &"charcoal"]:
		var amount := 3 if id == &"ore" else 2
		assert_true(inventory.add(&"pack", F.stack(id, id, amount)).ok)
		assert_true(kiln.deposit(id, amount).ok)
	assert_true(kiln.start(&"r_refine").ok)
	var first: StringName = kiln.action_id
	kiln.advance(90.0)
	assert_true(kiln.cancel().ok)
	assert_true(kiln.cancel().ok)
	assert_eq(inventory.available_quantity(kiln.input_id, &"ore"), 3)
	assert_eq(inventory.available_quantity(kiln.input_id, &"charcoal"), 2)
	assert_true(kiln.start(&"r_refine").ok)
	assert_ne(kiln.action_id, first)
	kiln.advance(180.0)
	assert_eq(inventory.get_inventory(kiln.input_id).stacks.size(), 0)
	assert_eq(inventory.get_inventory(kiln.output_id).stacks[0].definition_id, &"scrap")
	assert_eq(inventory.get_inventory(kiln.output_id).stacks[0].quantity, 3)


func test_full_output_waits_with_materials_locked_then_commits_once_after_reload() -> void:
	if kiln == null:
		return
	for i: int in 10:
		assert_true(
			inventory.add(kiln.output_id, F.stack(StringName("out_%d" % i), &"charcoal", 20)).ok
		)
	assert_true(inventory.add(&"pack", F.stack(&"wood", &"wood", 6)).ok)
	assert_true(kiln.deposit(&"wood", 6).ok)
	assert_true(kiln.start(&"r_charcoal").ok)
	kiln.advance(120.0)
	assert_ne(kiln.action_id, &"")
	assert_eq(locks.remaining(kiln.action_id), 0.0)
	assert_eq(inventory.get_item(kiln.input_id, &"wood").quantity, 6)
	assert_eq(inventory.available_quantity(kiln.input_id, &"wood"), 0)
	var snapshot: Dictionary = JSON.parse_string(JSON.stringify(locks.to_snapshot()))
	var state: Dictionary = JSON.parse_string(JSON.stringify(kiln.to_snapshot()))
	var restored_inventory := InventoryService.new(inventory._registry)
	var restored_locks := ReservationService.new(restored_inventory)
	assert_true(restored_locks.restore(snapshot).ok)
	var resumed: Variant = load(KILN_PATH).new(&"facility_kiln", restored_inventory, restored_locks)
	assert_true(resumed.restore(state))
	assert_true(resumed.collect(&"out_0", 4).ok)
	resumed.advance(0.0)
	assert_eq(resumed.action_id, &"")
	assert_eq(restored_inventory.get_inventory(resumed.input_id).stacks.size(), 0)
	assert_eq(restored_inventory.get_item(resumed.output_id, &"out_0").quantity, 20)
	assert_eq(restored_inventory.get_inventory(&"pack").stacks[0].quantity, 4)
	resumed.advance(120.0)
	assert_eq(restored_inventory.get_item(resumed.output_id, &"out_0").quantity, 20)


func test_registration_failure_rolls_back_new_input_and_preserves_existing_output() -> void:
	if kiln == null:
		return
	var other: Variant = load(KILN_PATH).new(&"occupied", inventory, locks)
	assert_true(inventory.register_inventory(F.container(other.output_id, 10, 0.0)).ok)
	var before := inventory.to_snapshot()
	assert_false(other.register_containers().ok)
	assert_eq(inventory.to_snapshot(), before)
	assert_null(inventory.get_inventory(other.input_id))
	assert_false(kiln.register_containers().ok)
	assert_eq(inventory.to_snapshot(), before)


func test_illegal_deposits_and_full_pack_collection_do_not_move_items() -> void:
	if kiln == null:
		return
	assert_true(inventory.add(&"pack", F.stack(&"stone", &"stone", 1)).ok)
	assert_false(kiln.deposit(&"stone", 1).ok)
	assert_false(kiln.deposit(&"missing", 1).ok)
	assert_false(kiln.start(&"r_unknown").ok)
	assert_true(inventory.add(kiln.output_id, F.stack(&"coal", &"charcoal", 4)).ok)
	inventory._inventories[&"pack"].slot_limit = 1
	assert_false(kiln.collect(&"coal", 4).ok)
	assert_eq(inventory.get_item(kiln.output_id, &"coal").quantity, 4)


func test_restore_rejects_wrong_facility_recipe_cost_and_missing_active_link() -> void:
	if kiln == null:
		return
	assert_true(inventory.add(&"pack", F.stack(&"wood", &"wood", 6)).ok)
	assert_true(kiln.deposit(&"wood", 6).ok)
	assert_true(kiln.start(&"r_charcoal").ok)
	kiln.advance(50.0)
	var state: Dictionary = kiln.to_snapshot()
	var resumed: Variant = load(KILN_PATH).new(&"facility_kiln", inventory, locks)
	assert_true(resumed.restore(state))
	assert_eq(locks.remaining(resumed.action_id), 70.0)
	assert_false(resumed.restore({"active": ""}), "不得留下无主的设施预留")
	assert_eq(resumed.to_snapshot(), state)
	assert_false(resumed.restore({"active": "unknown"}))
	assert_false(resumed.restore([]))
	var action: PersonalActionState = locks._actions[kiln.action_id]
	action.target_instance_id = &"other_kiln"
	assert_false(resumed.restore(state))
	action.target_instance_id = &"facility_kiln"
	action.parameters.recipe = "r_refine"
	assert_false(resumed.restore(state))
	action.parameters.recipe = "r_charcoal"
	action.parameters.clean_water_target = "unrelated_pot"
	assert_false(resumed.restore(state))
	action.parameters.erase("clean_water_target")
	action.remaining_duration = 121.0
	assert_false(resumed.restore(state))
	action.remaining_duration = 70.0
	action.reservations[0].quantity = 5
	assert_false(resumed.restore(state))
	action.reservations[0].quantity = 6
	assert_true(resumed.restore(state))
	resumed.advance(70)
	assert_eq(inventory.get_inventory(kiln.output_id).stacks[0].quantity, 4)
