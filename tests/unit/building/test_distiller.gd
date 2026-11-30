extends "res://addons/gut/test.gd"

const F = preload("res://tests/fixtures/inventory_fixture.gd")
const DISTILLER_PATH := "res://src/building/distiller_state.gd"
var distiller: Variant
var inventory: InventoryService
var liquids: LiquidService
var locks: ReservationService


func before_each() -> void:
	distiller = null
	assert_true(FileAccess.file_exists(DISTILLER_PATH), "蒸馏器规则尚未实现")
	if not FileAccess.file_exists(DISTILLER_PATH):
		return
	distiller = load(DISTILLER_PATH).new()
	inventory = F.service()
	var charcoal := ItemDefinition.new()
	charcoal.definition_id = &"charcoal"
	charcoal.unit_weight = 0.2
	charcoal.stack_limit = 20
	assert_true(inventory._registry.register(charcoal).ok)
	assert_true(inventory.add(&"pack", F.stack(&"pot", &"clay_pot")).ok)
	assert_true(inventory.add(&"box", F.stack(&"remote_pot", &"clay_pot")).ok)
	assert_true(inventory.add(&"pack", F.stack(&"coal", &"charcoal", 12)).ok)
	liquids = LiquidService.new(inventory)
	locks = ReservationService.new(inventory)


func test_two_litres_and_one_charcoal_become_one_litre_after_ten_minutes() -> void:
	if distiller == null:
		return
	assert_false(distiller.start().ok)
	assert_true(liquids.fill(&"pot", &"sea_water", 2.0).ok)
	assert_true(distiller.pour(&"pot", 2.0, locks).ok)
	assert_false(distiller.start().ok)
	assert_true(distiller.add_fuel(1, inventory, locks).ok)
	assert_true(distiller.start().ok)
	assert_false(distiller.start().ok)
	distiller.advance(9.0)
	assert_eq(distiller.input_l, 2.0)
	assert_eq(distiller.fuel, 1)
	assert_eq(distiller.output_l, 0.0)
	assert_eq(distiller.remaining, 1.0)
	for i: int in 18:
		distiller.advance(1.0 / 18.0)
	assert_eq(distiller.input_l, 0.0)
	assert_eq(distiller.fuel, 0)
	assert_eq(distiller.output_l, 1.0)
	assert_true(distiller.running)
	assert_eq(distiller.remaining, 0.0)
	distiller.advance(300.0)
	assert_eq(distiller.output_l, 1.0)
	assert_true(distiller.draw(&"pot", 1.0, inventory, liquids).ok)
	assert_eq(inventory.get_item(&"pack", &"pot").liquid_definition_id, &"clean_water")
	assert_eq(inventory.get_item(&"pack", &"pot").liquid_volume_l, 1.0)
	assert_eq(inventory.get_item(&"pack", &"coal").quantity, 11)
	assert_eq(distiller.output_l, 0.0)


func test_automatic_batches_wait_when_output_is_full_then_resume_without_new_start() -> void:
	if distiller == null:
		return
	assert_true(distiller.add_fuel(6, inventory, locks).ok)
	for batch: int in 2:
		for i: int in 2:
			assert_true(liquids.fill(&"pot", &"sea_water", 2.0).ok)
			assert_true(distiller.pour(&"pot", 2.0, locks).ok)
		if batch == 0:
			assert_true(distiller.start().ok)
		distiller.advance(20.0)
	assert_eq(distiller.output_l, 4.0)
	assert_eq(distiller.fuel, 2)
	assert_true(liquids.fill(&"pot", &"sea_water", 2.0).ok)
	assert_true(distiller.pour(&"pot", 2.0, locks).ok)
	distiller.advance(1000.0)
	assert_eq(distiller.input_l, 2.0)
	assert_eq(distiller.fuel, 2)
	assert_eq(distiller.remaining, 0.0)
	assert_true(distiller.draw(&"pot", 0.25, inventory, liquids).ok)
	distiller.advance(10.0)
	assert_eq(distiller.output_l, 3.75, "不足一整批空间时不耗料")
	assert_true(distiller.draw(&"pot", 0.75, inventory, liquids).ok)
	distiller.advance(10.0)
	assert_eq(distiller.output_l, 4.0)
	assert_eq(distiller.fuel, 1)
	assert_eq(distiller.input_l, 0.0)


func test_partial_batch_roundtrip_reserves_only_current_input_and_fuel() -> void:
	if distiller == null:
		return
	assert_true(distiller.add_fuel(3, inventory, locks).ok)
	for i: int in 2:
		assert_true(liquids.fill(&"pot", &"sea_water", 2.0).ok)
		assert_true(distiller.pour(&"pot", 2.0, locks).ok)
	assert_true(distiller.start().ok)
	distiller.advance(4.5)
	var resumed: Variant = load(DISTILLER_PATH).new()
	assert_true(resumed.restore(JSON.parse_string(JSON.stringify(distiller.to_snapshot()))))
	assert_true(resumed.take_input(&"pot", 2.0, inventory, liquids).ok)
	assert_eq(resumed.input_l, 2.0)
	assert_eq(resumed.take_input(&"pot", 0.25, inventory, liquids).code, &"reserved_items")
	assert_true(resumed.take_fuel(2, inventory).ok)
	assert_eq(resumed.fuel, 1)
	assert_eq(resumed.take_fuel(1, inventory).code, &"reserved_items")
	resumed.advance(5.4)
	assert_eq(resumed.output_l, 0.0)
	resumed.advance(0.1)
	assert_eq(resumed.output_l, 1.0)
	assert_eq(resumed.input_l, 0.0)
	assert_eq(resumed.fuel, 0)
	assert_eq(inventory.get_item(&"pack", &"pot").liquid_volume_l, 2.0)
	assert_eq(inventory.get_item(&"pack", &"coal").quantity, 11)


func test_stopping_releases_unfinished_input_without_refunding_completed_output() -> void:
	if distiller == null:
		return
	assert_true(distiller.add_fuel(2, inventory, locks).ok)
	for i: int in 2:
		assert_true(liquids.fill(&"pot", &"sea_water", 2.0).ok)
		assert_true(distiller.pour(&"pot", 2.0, locks).ok)
	assert_true(distiller.start().ok)
	distiller.advance(15.0)
	assert_true(distiller.stop().ok)
	assert_true(distiller.stop().ok)
	assert_false(distiller.running)
	assert_eq(distiller.remaining, 0.0)
	assert_eq(distiller.output_l, 1.0)
	assert_eq(distiller.input_l, 2.0)
	assert_eq(distiller.fuel, 1)
	distiller.advance(100)
	assert_eq(distiller.output_l, 1.0)
	assert_true(distiller.start().ok)
	distiller.advance(5.0)
	assert_eq(distiller.output_l, 1.0, "重开要重新完成十分钟，不沿用取消前进度")
	distiller.advance(5.0)
	assert_eq(distiller.output_l, 2.0)
	assert_eq(distiller.input_l, 0.0)
	assert_eq(distiller.fuel, 0)


func test_input_rejects_wrong_liquid_capacity_reserved_vessel_and_invalid_amounts() -> void:
	if distiller == null:
		return
	assert_true(liquids.fill(&"pot", &"clean_water", 2.0).ok)
	var before := inventory.to_snapshot()
	assert_false(distiller.pour(&"pot", 1.0, locks).ok)
	assert_false(distiller.pour(&"remote_pot", 0.25, locks).ok)
	for amount: float in [0.0, -0.25, 0.1, INF, NAN]:
		assert_false(distiller.pour(&"pot", amount, locks).ok)
	assert_eq(inventory.to_snapshot(), before)
	assert_eq(distiller.input_l, 0.0)
	assert_true(liquids.empty(&"pot", true).ok)
	assert_true(liquids.fill(&"pot", &"sea_water", 2.0).ok)
	var action := PersonalActionState.new(&"drink", &"player_1", &"pot", 1.0)
	var lines: Array[Dictionary] = [
		{
			"source_container_id": "pack",
			"material_instance_id": "pot",
			"action_id": String(action.action_id),
			"quantity": 1
		}
	]
	assert_true(locks.start(action, lines).ok)
	assert_false(distiller.pour(&"pot", 1.0, locks).ok)
	assert_true(locks.release_unsettled(action.action_id).ok)
	for i: int in 2:
		if i > 0:
			assert_true(liquids.fill(&"pot", &"sea_water", 2.0).ok)
		assert_true(distiller.pour(&"pot", 2.0, locks).ok)
	assert_eq(distiller.input_l, 4.0)
	assert_true(liquids.fill(&"pot", &"sea_water", 0.25).ok)
	assert_eq(distiller.pour(&"pot", 0.25, locks).code, &"no_capacity")
	assert_eq(inventory.get_item(&"pack", &"pot").liquid_volume_l, 0.25)


func test_draw_and_input_return_fail_without_losing_either_side() -> void:
	if distiller == null:
		return
	assert_true(
		distiller.restore(
			{"input_l": 2.0, "output_l": 2.0, "fuel": 0, "remaining": 0.0, "running": false}
		)
	)
	assert_true(liquids.fill(&"pot", &"raw_water", 0.25).ok)
	var before := inventory.to_snapshot()
	assert_eq(distiller.draw(&"pot", 0.25, inventory, liquids).code, &"mixed_liquids")
	assert_eq(distiller.take_input(&"pot", 0.25, inventory, liquids).code, &"mixed_liquids")
	assert_false(distiller.draw(&"remote_pot", 0.25, inventory, liquids).ok)
	assert_false(distiller.take_input(&"remote_pot", 0.25, inventory, liquids).ok)
	for amount: float in [0.0, -0.25, 0.1, 2.25, INF, NAN]:
		assert_false(distiller.draw(&"pot", amount, inventory, liquids).ok)
		assert_false(distiller.take_input(&"pot", amount, inventory, liquids).ok)
	assert_eq(inventory.to_snapshot(), before)
	assert_eq(distiller.input_l, 2.0)
	assert_eq(distiller.output_l, 2.0)
	assert_true(liquids.empty(&"pot", true).ok)
	assert_true(liquids.fill(&"pot", &"clean_water", 2.0).ok)
	assert_eq(distiller.draw(&"pot", 0.25, inventory, liquids).code, &"no_capacity")
	assert_eq(distiller.output_l, 2.0)


func test_fuel_capacity_and_full_pack_return_are_atomic() -> void:
	if distiller == null:
		return
	for amount: int in [0, -1, 11]:
		assert_false(distiller.add_fuel(amount, inventory, locks).ok)
	assert_true(distiller.add_fuel(10, inventory, locks).ok)
	assert_eq(distiller.fuel, 10)
	assert_eq(inventory.get_item(&"pack", &"coal").quantity, 2)
	assert_false(distiller.add_fuel(1, inventory, locks).ok)
	assert_true(inventory.transfer(&"pack", &"box", &"coal", 2).ok)
	inventory._inventories[&"pack"].slot_limit = 1
	assert_eq(distiller.take_fuel(1, inventory).code, &"no_capacity")
	assert_eq(distiller.fuel, 10)
	assert_true(inventory.transfer(&"pack", &"box", &"pot", 1).ok)
	assert_true(distiller.take_fuel(10, inventory).ok)
	assert_eq(distiller.fuel, 0)
	assert_eq(inventory.get_inventory(&"pack").stacks[0].quantity, 10)
	assert_false(distiller.take_fuel(1, inventory).ok)


func test_bad_snapshot_preserves_old_state_and_waiting_snapshot_is_valid() -> void:
	if distiller == null:
		return
	var valid := {"input_l": 2.0, "output_l": 3.0, "fuel": 1, "remaining": 5.0, "running": true}
	assert_true(distiller.restore(valid))
	var before: Dictionary = distiller.to_snapshot()
	for pair: Array in [
		["input_l", -0.25],
		["input_l", 4.25],
		["input_l", INF],
		["input_l", 2.1],
		["output_l", -0.25],
		["output_l", 4.25],
		["output_l", NAN],
		["output_l", 3.25],
		["fuel", 0],
		["fuel", 11],
		["fuel", 1.5],
		["fuel", INF],
		["remaining", -1.0],
		["remaining", 10.1],
		["remaining", NAN],
		["running", false],
		["running", 1],
		["input_l", 1.75]
	]:
		var invalid := valid.duplicate()
		invalid[pair[0]] = pair[1]
		assert_false(distiller.restore(invalid), str(pair))
		assert_eq(distiller.to_snapshot(), before)
	assert_false(distiller.restore({}))
	assert_false(distiller.restore([]))
	assert_true(
		distiller.restore(
			{"input_l": 0.0, "output_l": 4.0, "fuel": 0, "remaining": 0.0, "running": true}
		)
	)
	distiller.advance(100)
	assert_eq(distiller.output_l, 4.0)
	assert_eq(distiller.fuel, 0)
