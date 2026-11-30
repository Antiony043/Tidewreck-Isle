# gdlint: disable=max-public-methods
# Independent behavior cases belong to this facility's single test file.
extends "res://addons/gut/test.gd"

const F := preload("res://tests/fixtures/inventory_fixture.gd")
const SNARE_PATH := "res://src/building/snare_state.gd"
var snare: Variant
var inventory: InventoryService
var locks: ReservationService
var world: WorldState


func before_each() -> void:
	snare = null
	assert_true(FileAccess.file_exists(SNARE_PATH), "套索规则尚未实现")
	if not FileAccess.file_exists(SNARE_PATH):
		return
	inventory = F.service()
	for row: Array in [[&"berry", 1440.0], [&"raw_meat", 720.0]]:
		var item := ItemDefinition.new()
		item.definition_id = row[0]
		item.unit_weight = 0.1
		item.stack_limit = 10
		item.shelf_life_game_minutes = row[1]
		assert_true(inventory._registry.register(item).ok)
	locks = ReservationService.new(inventory)
	world = WorldState.new()
	snare = load(SNARE_PATH).new(&"snare_1", inventory, locks)
	assert_true(snare.register_containers().ok)


func test_bait_moves_from_pack_and_start_reserves_one_without_consuming_it() -> void:
	if snare == null:
		return
	var berry := F.stack(&"berry_a", &"berry", 1)
	berry.freshness_remaining_game_minutes = 900.0
	assert_true(inventory.add(&"pack", berry).ok)
	assert_true(snare.load_bait(&"berry_a").ok)
	assert_null(inventory.get_item(&"pack", &"berry_a"))
	assert_eq(inventory.get_item(snare.bait_id, &"berry_a").freshness_remaining_game_minutes, 900.0)
	assert_true(snare.start().ok)
	assert_true(snare.running)
	assert_eq(inventory.available_quantity(snare.bait_id, &"berry_a"), 0)
	assert_eq(inventory.get_item(snare.bait_id, &"berry_a").quantity, 1)
	assert_eq(locks.remaining(snare.action_id), 720.0)
	assert_eq(snare.take_bait(&"berry_a", 1).code, &"reserved_items")


func _bait(id: StringName, freshness: float = 1440.0) -> void:
	var berry := F.stack(id, &"berry", 1)
	berry.freshness_remaining_game_minutes = freshness
	assert_true(inventory.add(&"pack", berry).ok)
	assert_true(snare.load_bait(id).ok)


func _tick(minutes: float, start: float) -> void:
	FoodDecayService.new(inventory).advance(minutes)
	snare.advance(minutes, start, world, &"forest", start + minutes)


func test_two_bait_capacity_preserves_distinct_freshness_and_rejects_third() -> void:
	if snare == null:
		return
	_bait(&"fresh", 1440.0)
	_bait(&"stale", 200.0)
	var container := inventory.get_inventory(snare.bait_id)
	assert_eq(container.slot_limit, 2)
	assert_eq(container.soft_weight_limit_kg, 0.0)
	assert_eq(container.stacks.size(), 2)
	var third := F.stack(&"third", &"berry", 1)
	third.freshness_remaining_game_minutes = 1440.0
	assert_true(inventory.add(&"pack", third).ok)
	var before := locks.to_snapshot()
	assert_eq(snare.load_bait(&"third").code, &"no_capacity")
	assert_eq(locks.to_snapshot(), before)
	assert_eq(container.stacks[0].freshness_remaining_game_minutes, 1440.0)
	assert_eq(container.stacks[1].freshness_remaining_game_minutes, 200.0)


func test_start_requires_fresh_berry_and_rejects_other_pack_materials() -> void:
	if snare == null:
		return
	assert_eq(snare.start().code, &"needs_bait")
	assert_false(snare.running)
	assert_true(inventory.add(&"pack", F.stack(&"wood", &"wood")).ok)
	assert_eq(snare.load_bait(&"wood").code, &"wrong_material")
	assert_eq(snare.load_bait(&"missing").code, &"unknown_instance")
	var expired := F.stack(&"expired", &"berry")
	expired.freshness_remaining_game_minutes = 0.0
	assert_true(inventory.add(&"pack", expired).ok)
	assert_eq(snare.load_bait(&"expired").code, &"wrong_material")
	assert_true(inventory.transfer(&"pack", snare.bait_id, &"expired", 1).ok)
	var before := locks.to_snapshot()
	assert_eq(snare.start().code, &"needs_bait")
	assert_eq(locks.to_snapshot(), before)


func test_stop_releases_only_reserved_portion_without_refreshing_food() -> void:
	if snare == null:
		return
	_bait(&"berry_a")
	_bait(&"berry_b")
	assert_true(snare.start().ok)
	assert_eq(snare.start().code, &"already_running")
	var active: StringName = snare.action_id
	assert_true(snare.take_bait(&"berry_a", 1).ok)
	assert_eq(inventory.get_item(snare.bait_id, &"berry_a").quantity, 1)
	var meat := F.stack(&"old_meat", &"raw_meat")
	meat.freshness_remaining_game_minutes = 500.0
	assert_true(inventory.add(snare.output_id, meat).ok)
	_tick(100.0, 0.0)
	assert_true(snare.stop().ok)
	assert_true(snare.stop().ok)
	assert_false(snare.running)
	assert_eq(snare.action_id, &"")
	assert_false(inventory._reservations.has(String(active)))
	assert_eq(inventory.available_quantity(snare.bait_id, &"berry_a"), 1)
	assert_eq(
		inventory.get_item(snare.bait_id, &"berry_a").freshness_remaining_game_minutes, 1340.0
	)
	assert_eq(
		inventory.get_item(snare.output_id, &"old_meat").freshness_remaining_game_minutes, 400.0
	)
	assert_true(snare.start().ok)
	assert_eq(locks.remaining(snare.action_id), 720.0)
	assert_eq(
		inventory.get_item(snare.bait_id, &"berry_a").freshness_remaining_game_minutes, 1340.0
	)


func test_full_pack_keeps_bait_and_catch_unchanged() -> void:
	if snare == null:
		return
	_bait(&"berry_a")
	assert_true(inventory.add(&"pack", F.stack(&"wood", &"wood")).ok)
	inventory._inventories[&"pack"].slot_limit = 1
	var meat := F.stack(&"meat", &"raw_meat")
	meat.freshness_remaining_game_minutes = 500.0
	assert_true(inventory.add(snare.output_id, meat).ok)
	var before := inventory.to_snapshot()
	assert_eq(snare.take_bait(&"berry_a", 1).code, &"no_capacity")
	assert_eq(snare.collect(&"meat", 1).code, &"no_capacity")
	assert_eq(inventory.to_snapshot(), before)


func test_spoiled_catches_count_towards_two_item_capacity() -> void:
	if snare == null:
		return
	_bait(&"berry_a")
	assert_true(inventory.add(snare.output_id, F.stack(&"old", &"spoiled_food", 2)).ok)
	var before := locks.to_snapshot()
	assert_eq(snare.start().code, &"output_full")
	assert_eq(locks.to_snapshot(), before)
	assert_true(snare.collect(&"old", 1).ok)
	assert_true(snare.start().ok)
	_tick(720.0, 0.0)
	assert_true(snare.running)
	assert_eq(snare.action_id, &"")
	assert_eq(snare.last_failure, &"output_full")
	assert_eq(inventory.get_inventory(snare.output_id).stacks.size(), 2)
	assert_eq(world.snare_available(&"forest", 720.0), 3)


func test_batches_run_sequentially_and_age_new_catch_from_completion() -> void:
	if snare == null:
		return
	_bait(&"berry_a")
	_bait(&"berry_b")
	assert_true(snare.start().ok)
	var first: StringName = snare.action_id
	snare.advance(800.0, 0.0, world, &"forest", 800.0)
	assert_ne(snare.action_id, first)
	assert_eq(locks.remaining(snare.action_id), 640.0)
	var catches := inventory.get_inventory(snare.output_id).stacks
	assert_eq(catches.size(), 1)
	assert_eq(catches[0].definition_id, &"raw_meat")
	assert_eq(catches[0].freshness_remaining_game_minutes, 640.0)
	assert_eq(world.snare_available(&"forest", 800.0), 3)
	var before := locks.to_snapshot()
	assert_true(locks.complete_outputs(first, [], snare.output_id).ok)
	snare.advance(0.0, 800.0, world, &"forest", 800.0)
	assert_eq(locks.to_snapshot(), before)
	assert_eq(world.snare_available(&"forest", 800.0), 3)


func test_large_advance_creates_only_two_catches_with_expired_meat_origin() -> void:
	if snare == null:
		return
	_bait(&"berry_a")
	_bait(&"berry_b")
	assert_true(snare.start().ok)
	snare.advance(1440.0, 0.0, world, &"forest", 1440.0)
	var catches := inventory.get_inventory(snare.output_id).stacks
	assert_eq(catches.size(), 2)
	assert_eq(catches[0].definition_id, &"spoiled_food")
	assert_eq(catches[0].origin_definition_ids, [&"raw_meat"])
	assert_eq(catches[1].definition_id, &"raw_meat")
	assert_eq(catches[1].freshness_remaining_game_minutes, 720.0)
	assert_eq(world.snare_available(&"forest", 1000.0), 3)
	assert_eq(world.snare_available(&"forest", 1440.0), 3)
	assert_eq(snare.action_id, &"")
	assert_true(snare.running)


func test_daily_limit_keeps_ready_bait_reserved_until_midnight() -> void:
	if snare == null:
		return
	for i: int in 4:
		world.record_snare(&"forest", 600.0)
	_bait(&"berry_a")
	assert_true(snare.start().ok)
	var active: StringName = snare.action_id
	_tick(720.0, 600.0)
	assert_eq(locks.remaining(active), 0.0)
	assert_eq(snare.last_failure, &"daily_limit")
	assert_eq(inventory.available_quantity(snare.bait_id, &"berry_a"), 0)
	assert_true(inventory.get_inventory(snare.output_id).stacks.is_empty())
	_tick(119.0, 1320.0)
	assert_eq(snare.action_id, active)
	_tick(1.0, 1439.0)
	assert_eq(snare.action_id, &"")
	assert_null(inventory.get_item(snare.bait_id, &"berry_a"))
	assert_eq(world.snare_available(&"forest", 1439.0), 0)
	assert_eq(world.snare_available(&"forest", 1440.0), 3)
	assert_eq(
		inventory.get_inventory(snare.output_id).stacks[0].freshness_remaining_game_minutes, 720.0
	)


func test_spoilage_at_step_end_cancels_only_current_batch_without_reusing_elapsed_time() -> void:
	if snare == null:
		return
	_bait(&"old", 1.0)
	_bait(&"fresh", 1440.0)
	assert_true(snare.start().ok)
	var spoiled_action: StringName = snare.action_id
	_tick(1.0, 0.0)
	assert_eq(snare.action_id, &"")
	assert_eq(snare.last_failure, &"materials_changed")
	assert_false(inventory._reservations.has(String(spoiled_action)))
	assert_eq(inventory.get_item(snare.bait_id, &"old").definition_id, &"spoiled_food")
	assert_eq(world.snare_available(&"forest", 1.0), 4)
	snare.advance(0.0, 1.0, world, &"forest", 1.0)
	assert_eq(locks.remaining(snare.action_id), 720.0)
	_tick(719.0, 1.0)
	assert_eq(locks.remaining(snare.action_id), 1.0)
	assert_true(inventory.get_inventory(snare.output_id).stacks.is_empty())
	_tick(1.0, 720.0)
	assert_eq(world.snare_available(&"forest", 721.0), 3)
	assert_eq(inventory.get_inventory(snare.output_id).stacks[0].definition_id, &"raw_meat")


func test_ready_bait_can_spoil_while_waiting_for_daily_budget() -> void:
	if snare == null:
		return
	for i: int in 4:
		world.record_snare(&"forest", 0.0)
	_bait(&"old", 721.0)
	assert_true(snare.start().ok)
	_tick(720.0, 0.0)
	assert_eq(snare.next_event_minutes(), 1.0)
	_tick(1.0, 720.0)
	assert_eq(snare.action_id, &"")
	assert_eq(snare.last_failure, &"materials_changed")
	assert_eq(world.snare_available(&"forest", 721.0), 0)
	assert_true(inventory.get_inventory(snare.output_id).stacks.is_empty())


func test_next_event_is_pure_and_does_not_cancel_or_settle_ready_batches() -> void:
	if snare == null:
		return
	assert_eq(snare.next_event_minutes(), INF)
	_bait(&"old", 50.0)
	assert_true(snare.start().ok)
	var before := locks.to_snapshot()
	var state: Dictionary = snare.to_snapshot()
	assert_eq(snare.next_event_minutes(), 50.0)
	assert_eq(locks.to_snapshot(), before)
	assert_eq(snare.to_snapshot(), state)
	assert_true(locks.advance_action(snare.action_id, 0.0, 720.0).ok)
	before = locks.to_snapshot()
	assert_eq(snare.next_event_minutes(), 50.0)
	assert_eq(locks.to_snapshot(), before)
	FoodDecayService.new(inventory).advance(50.0)
	before = locks.to_snapshot()
	assert_eq(snare.next_event_minutes(), INF)
	assert_eq(locks.to_snapshot(), before)


func test_json_restore_keeps_progress_and_original_freshness() -> void:
	if snare == null:
		return
	_bait(&"berry_a")
	assert_true(snare.start().ok)
	_tick(123.0, 0.0)
	assert_true(locks.restore(JSON.parse_string(JSON.stringify(locks.to_snapshot()))).ok)
	var resumed: Variant = load(SNARE_PATH).new(&"snare_1", inventory, locks)
	assert_true(resumed.restore(JSON.parse_string(JSON.stringify(snare.to_snapshot()))))
	assert_true(resumed.running)
	assert_eq(resumed.action_id, snare.action_id)
	assert_eq(locks.remaining(resumed.action_id), 597.0)
	assert_eq(
		inventory.get_item(resumed.bait_id, &"berry_a").freshness_remaining_game_minutes, 1317.0
	)
	resumed.advance(597.0, 123.0, world, &"forest", 720.0)
	assert_eq(world.snare_available(&"forest", 720.0), 3)


func test_spoiled_reserved_bait_restores_then_cancels_without_catch() -> void:
	if snare == null:
		return
	_bait(&"old", 1.0)
	assert_true(snare.start().ok)
	FoodDecayService.new(inventory).advance(1.0)
	assert_true(locks.restore(JSON.parse_string(JSON.stringify(locks.to_snapshot()))).ok)
	var resumed: Variant = load(SNARE_PATH).new(&"snare_1", inventory, locks)
	assert_true(resumed.restore(snare.to_snapshot()))
	resumed.advance(0.0, 1.0, world, &"forest", 1.0)
	assert_eq(resumed.action_id, &"")
	assert_eq(resumed.last_failure, &"materials_changed")
	assert_true(inventory.get_inventory(resumed.output_id).stacks.is_empty())
	assert_eq(world.snare_available(&"forest", 1.0), 4)


func test_running_snare_waits_for_new_bait_without_creating_empty_actions() -> void:
	if snare == null:
		return
	_bait(&"first")
	assert_true(snare.start().ok)
	_tick(720.0, 0.0)
	assert_true(snare.running)
	assert_eq(snare.action_id, &"")
	assert_eq(snare.last_failure, &"needs_bait")
	var before := locks.to_snapshot()
	for i: int in 5:
		snare.advance(0.0, 720.0, world, &"forest", 720.0)
	assert_eq(locks.to_snapshot(), before)
	_bait(&"second")
	snare.advance(0.0, 720.0, world, &"forest", 720.0)
	assert_ne(snare.action_id, &"")
	assert_eq(locks.remaining(snare.action_id), 720.0)
	assert_eq(snare.last_failure, &"")


func test_output_filled_during_active_batch_does_not_consume_bait_or_budget() -> void:
	if snare == null:
		return
	_bait(&"berry_a")
	assert_true(snare.start().ok)
	assert_true(inventory.add(snare.output_id, F.stack(&"old", &"spoiled_food", 2)).ok)
	snare.advance(720.0, 0.0, world, &"forest", 720.0)
	assert_eq(locks.remaining(snare.action_id), 0.0)
	assert_eq(snare.last_failure, &"output_full")
	assert_eq(inventory.get_item(snare.bait_id, &"berry_a").quantity, 1)
	assert_eq(inventory.available_quantity(snare.bait_id, &"berry_a"), 0)
	assert_eq(world.snare_available(&"forest", 720.0), 4)
	assert_true(snare.collect(&"old", 1).ok)
	snare.advance(0.0, 800.0, world, &"forest", 800.0)
	assert_null(inventory.get_item(snare.bait_id, &"berry_a"))
	assert_eq(world.snare_available(&"forest", 800.0), 3)
	assert_eq(
		inventory.get_inventory(snare.output_id).stacks[1].freshness_remaining_game_minutes, 720.0
	)


func test_already_settled_action_never_records_a_second_budget_use() -> void:
	if snare == null:
		return
	_bait(&"berry_a")
	assert_true(snare.start().ok)
	var active: StringName = snare.action_id
	snare.advance(720.0, 0.0, world, &"forest", 720.0)
	var before := inventory.to_snapshot()
	assert_true(locks.complete_outputs(active, [], snare.output_id).ok)
	snare.action_id = active
	snare.advance(0.0, 720.0, world, &"forest", 720.0)
	assert_eq(snare.action_id, &"")
	assert_eq(world.snare_available(&"forest", 720.0), 3)
	assert_eq(inventory.to_snapshot(), before)


func test_restore_rejects_invalid_state_and_orphaned_current_hunt_atomically() -> void:
	if snare == null:
		return
	_bait(&"berry_a")
	assert_true(snare.start().ok)
	var state: Dictionary = snare.to_snapshot()
	for bad: Variant in [
		[],
		{},
		{"running": 1, "active": String(snare.action_id)},
		{"running": false, "active": String(snare.action_id)},
		{"running": true, "active": 1},
		{"running": true, "active": " "},
		{"running": true, "active": "unknown"},
		{"running": true, "active": ""}
	]:
		assert_false(snare.restore(bad))
		assert_eq(snare.to_snapshot(), state)
	assert_true(snare.stop().ok)
	assert_true(snare.restore(snare.to_snapshot()), "已取消且释放的旧动作不能挡住恢复")


func test_restore_ignores_repair_and_dismantle_actions_for_the_same_facility() -> void:
	if snare == null:
		return
	for kind: StringName in [&"repair_facility", &"dismantle"]:
		var action := PersonalActionState.new(kind, &"player_1", &"snare_1", 2.0)
		assert_true(locks.start(action, []).ok)
	assert_true(snare.restore({"running": false, "active": ""}))


func test_restore_rejects_wrong_action_owner_clock_duration_and_reservation() -> void:
	if snare == null:
		return
	_bait(&"berry_a")
	assert_true(snare.start().ok)
	var state: Dictionary = snare.to_snapshot()
	var action: PersonalActionState = locks._actions[snare.action_id]
	for row: Array in [
		["action_id", &"other"],
		["target_instance_id", &"other"],
		["actor_id", &"other"],
		["action_type", &"craft"],
		["clock_unit", &"real_seconds"],
		["remaining_duration", 721.0],
		["remaining_duration", -1.0],
		["remaining_duration", INF],
		["settled", true]
	]:
		var original: Variant = action.get(row[0])
		action.set(row[0], row[1])
		assert_false(snare.restore(state), String(row[0]))
		action.set(row[0], original)
	action.parameters.extra = true
	assert_false(snare.restore(state))
	action.parameters.clear()
	for row: Array in [
		["source_container_id", "pack"],
		["quantity", 2],
		["expected_definition_id", "wood"],
		["action_id", "other"],
		["material_instance_id", "missing"]
	]:
		var original: Variant = action.reservations[0][row[0]]
		action.reservations[0][row[0]] = row[1]
		assert_false(snare.restore(state), String(row[0]))
		action.reservations[0][row[0]] = original
	var line: Dictionary = action.reservations[0].duplicate(true)
	action.reservations.append(line)
	assert_false(snare.restore(state))
	action.reservations.remove_at(1)
	var lines: Array = inventory._reservations[String(snare.action_id)]
	inventory._reservations.erase(String(snare.action_id))
	assert_false(snare.restore(state))
	inventory._reservations[String(snare.action_id)] = lines
	assert_true(snare.restore(state))


func test_restore_rejects_bad_container_contract_and_preserves_running_state() -> void:
	if snare == null:
		return
	_bait(&"berry_a")
	assert_true(snare.start().ok)
	var state: Dictionary = snare.to_snapshot()
	for id: StringName in [snare.bait_id, snare.output_id]:
		var container: InventoryState = inventory._inventories[id]
		for row: Array in [["slot_limit", 3], ["soft_weight_limit_kg", 1.0]]:
			var original: Variant = container.get(row[0])
			container.set(row[0], row[1])
			assert_false(snare.restore(state))
			assert_eq(snare.to_snapshot(), state)
			container.set(row[0], original)
		container.stacks.append(F.stack(&"wrong", &"wood"))
		assert_false(snare.restore(state))
		container.stacks.pop_back()
		container.stacks.append(F.stack(&"too_many", &"spoiled_food", 3))
		assert_false(snare.restore(state))
		container.stacks.pop_back()
	assert_true(snare.restore(state))
	var bait := inventory._inventories[snare.bait_id].stacks[0]
	bait.definition_id = &"spoiled_food"
	bait.freshness_remaining_game_minutes = -1.0
	assert_false(snare.restore(state), "腐食预留必须保有浆果来源")
	bait.origin_definition_ids.append(&"berry")
	assert_true(snare.restore(state))


func test_registration_failure_rolls_back_only_its_new_bait_container() -> void:
	if snare == null:
		return
	var other: Variant = load(SNARE_PATH).new(&"occupied", inventory, locks)
	assert_true(inventory.register_inventory(F.container(other.output_id, 2, 0.0)).ok)
	var before := inventory.to_snapshot()
	assert_false(other.register_containers().ok)
	assert_null(inventory.get_inventory(other.bait_id))
	assert_false(snare.register_containers().ok)
	assert_eq(inventory.to_snapshot(), before)


func test_visual_frame_tracks_idle_armed_and_catch_without_extra_rule_work() -> void:
	if snare == null:
		return
	var facility := BuildingState.new()
	facility.instance_id = &"snare_1"
	facility.snare = snare
	assert_eq(WorldView.facility_frame(facility), 0, "idle snare uses the empty rack frame")
	_bait(&"frame_berry")
	assert_eq(
		WorldView.facility_frame(facility), 0, "loaded bait alone does not imply an active snare"
	)
	assert_true(snare.start().ok)
	assert_eq(WorldView.facility_frame(facility), 1, "running snare uses the armed frame")
	var caught := F.stack(&"frame_catch", &"raw_meat", 1)
	caught.freshness_remaining_game_minutes = 720.0
	assert_true(inventory.add(snare.output_id, caught).ok)
	assert_eq(WorldView.facility_frame(facility), 2, "stored catch uses the ready-to-collect frame")
	assert_true(snare.collect(&"frame_catch", 1).ok)
	assert_eq(
		WorldView.facility_frame(facility),
		1,
		"collecting the only catch returns to the armed frame"
	)
	assert_true(snare.stop().ok)
	assert_eq(WorldView.facility_frame(facility), 0, "stopping returns to the idle frame")
