extends "res://addons/gut/test.gd"

const F := preload("res://tests/fixtures/inventory_fixture.gd")
const SMOKER_PATH := "res://src/building/smoker_state.gd"
var smoker: Variant
var inventory: InventoryService
var locks: ReservationService


func before_each() -> void:
	smoker = null
	assert_true(FileAccess.file_exists(SMOKER_PATH), "烟熏队列规则尚未实现")
	if not FileAccess.file_exists(SMOKER_PATH):
		return
	inventory = F.service()
	for id: StringName in [&"raw_fish", &"raw_meat", &"salt", &"smoked_fish", &"smoked_meat"]:
		var item := ItemDefinition.new()
		item.definition_id = id
		item.unit_weight = 0.2
		item.stack_limit = 10
		if id in [&"raw_fish", &"raw_meat"]:
			item.shelf_life_game_minutes = 1440.0
		elif id != &"salt":
			item.shelf_life_game_minutes = 7200.0
		assert_true(inventory._registry.register(item).ok)
	for kind: String in ["fish", "meat"]:
		var recipe := RecipeDefinition.new()
		recipe.definition_id = StringName("r_smoke_" + kind)
		recipe.materials = {StringName("raw_" + kind): 2, &"salt": 1, &"wood": 2}
		recipe.output_definition_id = StringName("smoked_" + kind)
		recipe.output_quantity = 2
		recipe.duration_game_minutes = 60.0
		assert_true(inventory._registry.register(recipe).ok)
	locks = ReservationService.new(inventory)
	smoker = load(SMOKER_PATH).new(&"facility_smoker", inventory, locks)
	assert_true(smoker.register_containers().ok)


func _stock(id: StringName, quantity: int, freshness: float = 1440.0) -> void:
	var stack := F.stack(id, id, quantity)
	if id in [&"raw_fish", &"raw_meat"]:
		stack.freshness_remaining_game_minutes = freshness
	assert_true(inventory.add(&"pack", stack).ok)
	assert_true(smoker.deposit(id, quantity).ok)


func _supply(fish: int = 2, meat: int = 0, salt: int = 3, wood: int = 6) -> void:
	for row: Array in [[&"raw_fish", fish], [&"raw_meat", meat], [&"salt", salt], [&"wood", wood]]:
		if row[1] > 0:
			_stock(row[0], row[1])


func test_enqueue_reserves_exact_station_materials_and_limits_total_batches() -> void:
	if smoker == null:
		return
	assert_true(inventory.add(&"pack", F.stack(&"wood", &"wood", 6)).ok)
	assert_eq(smoker.enqueue(&"r_smoke_fish").code, &"insufficient_items")
	assert_true(smoker.deposit(&"wood", 6).ok)
	_stock(&"raw_fish", 4)
	_stock(&"raw_meat", 2)
	_stock(&"salt", 3)
	for recipe: StringName in [&"r_smoke_fish", &"r_smoke_meat", &"r_smoke_fish"]:
		assert_true(smoker.enqueue(recipe).ok)
	assert_eq(smoker.queue.size(), 3)
	for id: StringName in [&"raw_fish", &"raw_meat", &"salt", &"wood"]:
		assert_eq(inventory.available_quantity(smoker.input_id, id), 0)
		assert_eq(smoker.withdraw_input(id, 1).code, &"reserved_items")
	var before := locks.to_snapshot()
	assert_eq(smoker.enqueue(&"r_smoke_fish").code, &"queue_full")
	assert_eq(locks.to_snapshot(), before)


func test_insufficient_batch_and_invalid_recipe_leave_no_partial_locks() -> void:
	if smoker == null:
		return
	_supply(2, 0, 1, 1)
	var before := locks.to_snapshot()
	assert_eq(smoker.enqueue(&"r_smoke_fish").code, &"insufficient_items")
	assert_eq(smoker.enqueue(&"r_charcoal").code, &"unknown_recipe")
	assert_eq(locks.to_snapshot(), before)
	assert_true(smoker.queue.is_empty())


func test_batches_finish_in_order_with_fresh_outputs_and_no_duplicate_settlement() -> void:
	if smoker == null:
		return
	_supply(4, 2)
	for recipe: StringName in [&"r_smoke_fish", &"r_smoke_meat", &"r_smoke_fish"]:
		assert_true(smoker.enqueue(recipe).ok)
	var ids: Array = smoker.queue.duplicate()
	assert_true(smoker.advance(59.0).ok)
	assert_eq(locks.remaining(ids[0]), 1.0)
	assert_eq(locks.remaining(ids[1]), 60.0)
	assert_true(inventory.get_inventory(smoker.output_id).stacks.is_empty())
	assert_true(smoker.advance(2.0).ok)
	assert_eq(smoker.queue.size(), 2)
	assert_eq(locks.remaining(ids[1]), 59.0)
	var output: ItemStack = inventory.get_inventory(smoker.output_id).stacks[0]
	assert_eq(output.definition_id, &"smoked_fish")
	assert_eq(output.quantity, 2)
	assert_eq(output.freshness_remaining_game_minutes, 7200.0)
	assert_true(smoker.advance(119.0).ok)
	assert_true(smoker.queue.is_empty())
	assert_true(inventory.get_inventory(smoker.input_id).stacks.is_empty())
	assert_eq(inventory.get_inventory(smoker.output_id).stacks[0].quantity, 4)
	assert_eq(inventory.get_inventory(smoker.output_id).stacks[1].definition_id, &"smoked_meat")
	var before := inventory.to_snapshot()
	assert_true(locks.complete_outputs(ids[0], [], smoker.output_id).ok)
	assert_true(smoker.advance(500.0).ok)
	assert_eq(inventory.to_snapshot(), before)
	assert_true(smoker.collect(output.instance_id, 4).ok)
	assert_eq(inventory.get_item(&"pack", output.instance_id).quantity, 4)


func test_single_large_advance_matches_split_advances() -> void:
	if smoker == null:
		return
	_supply(4, 2)
	for recipe: StringName in [&"r_smoke_fish", &"r_smoke_meat", &"r_smoke_fish"]:
		smoker.enqueue(recipe)
	var other_inventory := InventoryService.new(inventory._registry)
	var other_locks := ReservationService.new(other_inventory)
	assert_true(other_locks.restore(locks.to_snapshot()).ok)
	var other: Variant = load(SMOKER_PATH).new(&"facility_smoker", other_inventory, other_locks)
	assert_true(other.restore(smoker.to_snapshot()))
	smoker.advance(135.0)
	for step: float in [17.0, 43.0, 1.0, 74.0]:
		other.advance(step)
	assert_eq(smoker.to_snapshot(), other.to_snapshot())
	assert_eq(locks.remaining(smoker.queue[0]), 45.0)
	assert_eq(other_locks.remaining(other.queue[0]), 45.0)
	assert_eq(
		inventory.get_inventory(smoker.input_id).to_snapshot(),
		other_inventory.get_inventory(other.input_id).to_snapshot()
	)
	var left: Array[ItemStack] = inventory.get_inventory(smoker.output_id).stacks
	var right: Array[ItemStack] = other_inventory.get_inventory(other.output_id).stacks
	assert_eq(left.size(), right.size())
	for i: int in left.size():
		assert_eq(left[i].definition_id, right[i].definition_id)
		assert_eq(left[i].quantity, right[i].quantity)
		assert_eq(
			left[i].freshness_remaining_game_minutes, right[i].freshness_remaining_game_minutes
		)


func test_cancel_middle_and_active_batches_release_only_their_materials() -> void:
	if smoker == null:
		return
	_supply(4, 2)
	for recipe: StringName in [&"r_smoke_fish", &"r_smoke_meat", &"r_smoke_fish"]:
		smoker.enqueue(recipe)
	var ids: Array = smoker.queue.duplicate()
	smoker.advance(20.0)
	assert_true(smoker.cancel(1).ok)
	assert_eq(smoker.queue, [ids[0], ids[2]])
	assert_eq(inventory.available_quantity(smoker.input_id, &"raw_meat"), 2)
	assert_eq(inventory.available_quantity(smoker.input_id, &"salt"), 1)
	assert_eq(locks.remaining(ids[0]), 40.0)
	assert_true(smoker.cancel(0).ok)
	assert_eq(smoker.queue, [ids[2]])
	assert_eq(locks.remaining(ids[2]), 60.0)
	assert_eq(inventory.available_quantity(smoker.input_id, &"raw_fish"), 2)
	var before := locks.to_snapshot()
	assert_false(smoker.cancel(-1).ok)
	assert_false(smoker.cancel(1).ok)
	assert_eq(locks.to_snapshot(), before)
	assert_true(smoker.advance(60.0).ok)
	assert_eq(inventory.get_inventory(smoker.output_id).stacks[0].quantity, 2)


func test_full_output_retains_materials_and_retries_after_json_reload() -> void:
	if smoker == null:
		return
	for i: int in 10:
		var stack := F.stack(StringName("out_%d" % i), &"smoked_fish", 10)
		stack.freshness_remaining_game_minutes = 7200.0
		assert_true(inventory.add(smoker.output_id, stack).ok)
	_supply(4, 0, 2, 4)
	smoker.enqueue(&"r_smoke_fish")
	smoker.enqueue(&"r_smoke_fish")
	var ids: Array = smoker.queue.duplicate()
	assert_eq(smoker.advance(120.0).code, &"no_capacity")
	assert_eq(smoker.queue, ids)
	assert_eq(locks.remaining(ids[0]), 0.0)
	assert_eq(locks.remaining(ids[1]), 60.0)
	assert_eq(inventory.get_item(smoker.input_id, &"raw_fish").quantity, 4)
	assert_eq(inventory.available_quantity(smoker.input_id, &"raw_fish"), 0)
	var restored_inventory := InventoryService.new(inventory._registry)
	var restored_locks := ReservationService.new(restored_inventory)
	assert_true(restored_locks.restore(JSON.parse_string(JSON.stringify(locks.to_snapshot()))).ok)
	var resumed: Variant = load(SMOKER_PATH).new(
		&"facility_smoker", restored_inventory, restored_locks
	)
	assert_true(resumed.restore(JSON.parse_string(JSON.stringify(smoker.to_snapshot()))))
	assert_true(resumed.collect(&"out_0", 2).ok)
	assert_true(resumed.advance(0.0).ok)
	assert_eq(resumed.queue, [ids[1]])
	assert_eq(restored_locks.remaining(ids[1]), 60.0)
	assert_eq(restored_inventory.get_item(resumed.input_id, &"raw_fish").quantity, 2)
	assert_eq(restored_inventory.get_item(resumed.output_id, &"out_0").quantity, 10)


func test_spoiled_reserved_batch_is_cancelled_and_next_valid_batch_continues() -> void:
	if smoker == null:
		return
	_stock(&"raw_fish", 2, 1.0)
	_stock(&"raw_meat", 2)
	_stock(&"salt", 2)
	_stock(&"wood", 4)
	smoker.enqueue(&"r_smoke_fish")
	smoker.enqueue(&"r_smoke_meat")
	var failed: StringName = smoker.queue[0]
	FoodDecayService.new(inventory).advance(1.0)
	assert_true(smoker.advance(0.0).ok)
	assert_true(smoker.advance(60.0).ok)
	assert_eq(smoker.last_failure, &"materials_changed")
	assert_true(smoker.queue.is_empty())
	assert_false(inventory._reservations.has(String(failed)))
	assert_eq(inventory.available_quantity(smoker.input_id, &"salt"), 1)
	assert_eq(inventory.available_quantity(smoker.input_id, &"wood"), 2)
	assert_eq(inventory.get_item(smoker.input_id, &"raw_fish").definition_id, &"spoiled_food")
	assert_eq(inventory.get_inventory(smoker.output_id).stacks[0].definition_id, &"smoked_meat")
	assert_true(smoker.withdraw_input(&"raw_fish", 2).ok)
	assert_eq(smoker.deposit(&"raw_fish", 2).code, &"wrong_material")


func test_spoilage_at_step_end_does_not_advance_the_following_batch() -> void:
	if smoker == null:
		return
	_stock(&"raw_fish", 2, 0.5)
	_stock(&"raw_meat", 2)
	_stock(&"salt", 2)
	_stock(&"wood", 4)
	assert_true(smoker.enqueue(&"r_smoke_fish").ok)
	assert_true(smoker.enqueue(&"r_smoke_meat").ok)
	var next: StringName = smoker.queue[1]
	FoodDecayService.new(inventory).advance(0.5)
	assert_true(smoker.advance(0.5).ok)
	assert_eq(smoker.last_failure, &"materials_changed")
	assert_eq(smoker.queue, [next])
	assert_eq(locks.remaining(next), 60.0)
	assert_true(inventory.get_inventory(smoker.output_id).stacks.is_empty())
	assert_true(smoker.advance(60.0).ok)
	assert_eq(smoker.last_failure, &"materials_changed")
	assert_eq(inventory.get_inventory(smoker.output_id).stacks[0].definition_id, &"smoked_meat")


func test_next_event_queries_completion_and_expiry_without_mutation() -> void:
	if smoker == null:
		return
	assert_true(smoker.has_method("next_event_minutes"), "需要纯查询烟熏事件边界")
	if not smoker.has_method("next_event_minutes"):
		return
	assert_eq(smoker.next_event_minutes(), INF)
	_supply()
	assert_true(smoker.enqueue(&"r_smoke_fish").ok)
	assert_eq(smoker.next_event_minutes(), 60.0)
	assert_true(smoker.advance(20.0).ok)
	assert_eq(smoker.next_event_minutes(), 40.0)
	FoodDecayService.new(inventory).advance(1439.5)
	var before := locks.to_snapshot()
	var state: Dictionary = smoker.to_snapshot()
	assert_eq(smoker.next_event_minutes(), 0.5)
	assert_eq(locks.to_snapshot(), before)
	assert_eq(smoker.to_snapshot(), state)
	FoodDecayService.new(inventory).advance(0.5)
	before = locks.to_snapshot()
	assert_eq(smoker.next_event_minutes(), 40.0)
	assert_eq(locks.to_snapshot(), before, "查询不能取消已经腐坏的批次")
	assert_eq(smoker.to_snapshot(), state)


func test_next_event_queries_ready_batch_expiry_without_settling_it() -> void:
	if smoker == null:
		return
	assert_true(smoker.has_method("next_event_minutes"), "需要纯查询烟熏事件边界")
	if not smoker.has_method("next_event_minutes"):
		return
	_supply()
	assert_true(smoker.enqueue(&"r_smoke_fish").ok)
	assert_true(locks.advance_action(smoker.queue[0], 0.0, 60.0).ok)
	var before := locks.to_snapshot()
	assert_eq(smoker.next_event_minutes(), 1440.0)
	assert_eq(locks.to_snapshot(), before, "查询不能结算已经完成的批次")
	FoodDecayService.new(inventory).advance(1440.0)
	before = locks.to_snapshot()
	assert_eq(smoker.next_event_minutes(), INF)
	assert_eq(locks.to_snapshot(), before)


func test_only_successful_enqueue_clears_previous_failure() -> void:
	if smoker == null:
		return
	_stock(&"raw_fish", 2, 1.0)
	_stock(&"salt", 1)
	_stock(&"wood", 2)
	assert_true(smoker.enqueue(&"r_smoke_fish").ok)
	FoodDecayService.new(inventory).advance(1.0)
	assert_true(smoker.advance(0.0).ok)
	assert_eq(smoker.last_failure, &"materials_changed")
	assert_eq(smoker.enqueue(&"r_smoke_fish").code, &"insufficient_items")
	assert_eq(smoker.last_failure, &"materials_changed")
	_stock(&"raw_meat", 2)
	assert_true(smoker.enqueue(&"r_smoke_meat").ok)
	assert_eq(smoker.last_failure, &"")


func test_spoiled_pending_materials_can_restore_then_cancel_without_outputs() -> void:
	if smoker == null:
		return
	_stock(&"raw_fish", 2, 1.0)
	_stock(&"salt", 1)
	_stock(&"wood", 2)
	smoker.enqueue(&"r_smoke_fish")
	smoker.advance(20.0)
	FoodDecayService.new(inventory).advance(1.0)
	assert_true(locks.restore(JSON.parse_string(JSON.stringify(locks.to_snapshot()))).ok)
	var resumed: Variant = load(SMOKER_PATH).new(&"facility_smoker", inventory, locks)
	assert_true(resumed.restore(JSON.parse_string(JSON.stringify(smoker.to_snapshot()))))
	assert_true(resumed.advance(0.0).ok)
	assert_true(resumed.queue.is_empty())
	assert_eq(resumed.last_failure, &"materials_changed")
	assert_true(inventory.get_inventory(resumed.output_id).stacks.is_empty())
	assert_eq(inventory.available_quantity(resumed.input_id, &"salt"), 1)


func test_spoiled_output_restores_and_can_be_collected() -> void:
	if smoker == null:
		return
	_supply()
	smoker.enqueue(&"r_smoke_fish")
	smoker.advance(60.0)
	FoodDecayService.new(inventory).advance(7200.0)
	assert_true(smoker.restore(smoker.to_snapshot()))
	var output: ItemStack = inventory.get_inventory(smoker.output_id).stacks[0]
	assert_eq(output.definition_id, &"spoiled_food")
	assert_true(smoker.collect(output.instance_id, 2).ok)


func test_restore_rejects_bad_queue_and_preserves_previous_state() -> void:
	if smoker == null:
		return
	_supply()
	smoker.enqueue(&"r_smoke_fish")
	var before: Dictionary = smoker.to_snapshot()
	var id := String(smoker.queue[0])
	for bad: Variant in [
		[],
		{},
		{"queue": [1]},
		{"queue": [""]},
		{"queue": [id, id]},
		{"queue": [id, "b", "c", "d"]},
		{"queue": ["unknown"]},
		{"queue": []}
	]:
		assert_false(smoker.restore(bad))
		assert_eq(smoker.to_snapshot(), before)


func test_restore_rejects_wrong_action_owner_clock_recipe_duration_and_materials() -> void:
	if smoker == null:
		return
	_supply()
	smoker.enqueue(&"r_smoke_fish")
	var state: Dictionary = smoker.to_snapshot()
	var action: PersonalActionState = locks._actions[smoker.queue[0]]
	for row: Array in [
		["target_instance_id", &"other"],
		["actor_id", &"other"],
		["action_type", &"craft"],
		["clock_unit", &"real_seconds"],
		["remaining_duration", 61.0],
		["remaining_duration", -1.0],
		["remaining_duration", INF],
		["settled", true]
	]:
		var original: Variant = action.get(row[0])
		action.set(row[0], row[1])
		assert_false(smoker.restore(state), String(row[0]))
		action.set(row[0], original)
	action.parameters.recipe = "r_smoke_meat"
	assert_false(smoker.restore(state))
	action.parameters.recipe = "r_smoke_fish"
	action.parameters.extra = true
	assert_false(smoker.restore(state))
	action.parameters.erase("extra")
	action.reservations[0].quantity = 1
	assert_false(smoker.restore(state))
	action.reservations[0].quantity = 2
	var lines: Array = inventory._reservations[String(action.action_id)]
	inventory._reservations.erase(String(action.action_id))
	assert_false(smoker.restore(state))
	inventory._reservations[String(action.action_id)] = lines
	assert_true(smoker.restore(state))


func test_invalid_duration_and_illegal_transfers_do_not_mutate_inventory() -> void:
	if smoker == null:
		return
	_supply()
	smoker.enqueue(&"r_smoke_fish")
	var before := locks.to_snapshot()
	for minutes: float in [-1.0, INF, NAN]:
		assert_eq(smoker.advance(minutes).code, &"invalid_duration")
	assert_eq(locks.to_snapshot(), before)
	assert_true(inventory.add(&"pack", F.stack(&"stone", &"stone", 1)).ok)
	assert_eq(smoker.deposit(&"stone", 1).code, &"wrong_material")
	assert_eq(smoker.deposit(&"missing", 1).code, &"unknown_instance")
	smoker.advance(60.0)
	inventory._inventories[&"pack"].slot_limit = 1
	before = inventory.to_snapshot()
	var output: ItemStack = inventory.get_inventory(smoker.output_id).stacks[0]
	assert_eq(smoker.collect(output.instance_id, 2).code, &"no_capacity")
	assert_eq(inventory.to_snapshot(), before)


func test_registration_failure_rolls_back_only_new_input() -> void:
	if smoker == null:
		return
	var other: Variant = load(SMOKER_PATH).new(&"occupied", inventory, locks)
	assert_true(inventory.register_inventory(F.container(other.output_id, 10, 0.0)).ok)
	var before := inventory.to_snapshot()
	assert_false(other.register_containers().ok)
	assert_null(inventory.get_inventory(other.input_id))
	assert_false(smoker.register_containers().ok)
	assert_eq(inventory.to_snapshot(), before)
