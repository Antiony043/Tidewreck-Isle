extends "res://addons/gut/test.gd"

const F = preload("res://tests/fixtures/inventory_fixture.gd")
const BARREL_PATH := "res://src/building/rain_barrel.gd"
var barrel: Variant
var inventory: InventoryService
var liquids: LiquidService
var locks: ReservationService


func before_each() -> void:
	barrel = null
	assert_true(FileAccess.file_exists(BARREL_PATH), "集雨桶规则尚未实现")
	if not FileAccess.file_exists(BARREL_PATH):
		return
	barrel = load(BARREL_PATH).new()
	inventory = F.service()
	var salt := ItemDefinition.new()
	salt.definition_id = &"salt"
	salt.unit_weight = 0.05
	salt.stack_limit = 20
	assert_true(inventory._registry.register(salt).ok)
	assert_true(inventory.add(&"pack", F.stack(&"pot", &"clay_pot")).ok)
	assert_true(inventory.add(&"box", F.stack(&"remote_pot", &"clay_pot")).ok)
	liquids = LiquidService.new(inventory)
	locks = ReservationService.new(inventory)


func test_rain_rates_capacity_and_subminute_water_can_all_be_drawn() -> void:
	if barrel == null:
		return
	barrel.advance(60.0, &"clear")
	assert_eq(barrel.water_l, 0.0)
	for i: int in 1080:
		barrel.advance(1.0 / 18.0, &"rain", false)
	assert_almost_eq(barrel.water_l, 2.0, 0.000000001)
	assert_true(barrel.draw(&"pot", 2.0, inventory, liquids).ok)
	assert_almost_eq(barrel.water_l, 0.0, 0.000000001)
	assert_eq(inventory.get_item(&"pack", &"pot").liquid_volume_l, 2.0)
	barrel.advance(60.0, &"storm", false)
	assert_eq(barrel.water_l, 4.0)
	barrel.advance(600.0, &"rain")
	assert_eq(barrel.water_l, 20.0)
	barrel.advance(600.0, &"storm")
	assert_eq(barrel.water_l, 20.0)


func test_failed_draw_keeps_both_water_stores_and_respects_pack_ownership() -> void:
	if barrel == null:
		return
	barrel.advance(60.0, &"rain")
	assert_true(liquids.fill(&"pot", &"raw_water", 0.5).ok)
	var before := inventory.to_snapshot()
	assert_eq(barrel.draw(&"pot", 0.25, inventory, liquids).code, &"mixed_liquids")
	assert_false(barrel.draw(&"remote_pot", 0.25, inventory, liquids).ok)
	for amount: float in [0.0, -0.25, 0.1, 2.25, INF, NAN]:
		assert_false(barrel.draw(&"pot", amount, inventory, liquids).ok)
	assert_eq(inventory.to_snapshot(), before)
	assert_eq(barrel.water_l, 2.0)
	assert_true(liquids.empty(&"pot", true).ok)
	assert_true(liquids.fill(&"pot", &"clean_water", 2.0).ok)
	before = inventory.to_snapshot()
	assert_eq(barrel.draw(&"pot", 0.25, inventory, liquids).code, &"no_capacity")
	assert_eq(inventory.to_snapshot(), before)
	assert_eq(barrel.water_l, 2.0)
	assert_true(liquids.empty(&"pot", true).ok)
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
	assert_eq(barrel.draw(&"pot", 0.25, inventory, liquids).code, &"reserved_items")
	assert_eq(barrel.water_l, 2.0)


func test_seawater_input_checks_mode_capacity_liquid_and_reservation() -> void:
	if barrel == null:
		return
	assert_true(liquids.fill(&"pot", &"sea_water", 2.0).ok)
	assert_false(barrel.pour(&"pot", 1.0, locks).ok)
	assert_true(barrel.switch_mode().ok)
	var before := inventory.to_snapshot()
	for amount: float in [0.0, -0.25, 0.1, 2.25, INF, NAN]:
		assert_false(barrel.pour(&"pot", amount, locks).ok)
	assert_false(barrel.pour(&"remote_pot", 0.25, locks).ok)
	assert_eq(inventory.to_snapshot(), before)
	assert_eq(barrel.water_l, 0.0)
	var action := PersonalActionState.new(&"drink", &"player_1", &"pot", 1.0)
	var lines: Array[Dictionary] = [
		{
			"source_container_id": "pack",
			"material_instance_id": "pot",
			"action_id": String(action.action_id),
			"quantity": 1,
			"liquid_definition_id": "sea_water",
			"volume_l": 0.25
		}
	]
	assert_true(locks.start(action, lines).ok)
	assert_eq(barrel.pour(&"pot", 1.0, locks).code, &"reserved_items")
	assert_true(locks.release_unsettled(action.action_id).ok)
	assert_true(barrel.pour(&"pot", 1.0, locks).ok)
	assert_eq(barrel.water_l, 1.0)
	assert_eq(inventory.get_item(&"pack", &"pot").liquid_volume_l, 1.0)
	assert_true(barrel.pour(&"pot", 1.0, locks).ok)
	assert_eq(barrel.water_l, 2.0)
	assert_eq(inventory.get_item(&"pack", &"pot").liquid_volume_l, 0.0)
	assert_true(liquids.fill(&"pot", &"sea_water", 0.25).ok)
	assert_eq(barrel.pour(&"pot", 0.25, locks).code, &"no_capacity")
	assert_eq(inventory.get_item(&"pack", &"pot").liquid_volume_l, 0.25)
	assert_true(barrel.empty(true).ok)
	assert_true(liquids.empty(&"pot", true).ok)
	assert_true(liquids.fill(&"pot", &"clean_water", 0.25).ok)
	assert_eq(barrel.pour(&"pot", 0.25, locks).code, &"needs_sea_water")


func test_salt_waits_for_full_input_and_six_sunny_daytime_hours_across_reload() -> void:
	if barrel == null:
		return
	assert_true(barrel.switch_mode().ok)
	assert_true(liquids.fill(&"pot", &"sea_water", 2.0).ok)
	assert_true(barrel.pour(&"pot", 1.0, locks).ok)
	barrel.advance(600.0, &"clear")
	assert_eq(barrel.sunny_minutes, 0.0)
	assert_true(barrel.pour(&"pot", 1.0, locks).ok)
	barrel.advance(180.0, &"clear")
	barrel.advance(600.0, &"rain")
	barrel.advance(600.0, &"storm")
	barrel.advance(600.0, &"clear", false)
	assert_eq(barrel.water_l, 2.0)
	assert_eq(barrel.sunny_minutes, 180.0)
	var resumed: Variant = load(BARREL_PATH).new()
	assert_true(resumed.restore(JSON.parse_string(JSON.stringify(barrel.to_snapshot()))))
	resumed.advance(179.0, &"clear")
	assert_false(resumed.salt_ready)
	for i: int in 18:
		resumed.advance(1.0 / 18.0, &"clear")
	assert_true(resumed.salt_ready)
	assert_eq(resumed.water_l, 0.0)
	assert_eq(resumed.sunny_minutes, 360.0)
	resumed.advance(600.0, &"rain")
	assert_eq(resumed.water_l, 0.0, "晒盐模式不能接雨或混入清水")
	assert_false(resumed.switch_mode().ok)
	assert_true(liquids.fill(&"pot", &"sea_water", 0.25).ok)
	assert_false(resumed.pour(&"pot", 0.25, locks).ok)


func test_unfinished_input_can_be_returned_without_creating_free_progress() -> void:
	if barrel == null:
		return
	assert_true(barrel.switch_mode().ok)
	assert_true(liquids.fill(&"pot", &"sea_water", 2.0).ok)
	assert_true(barrel.pour(&"pot", 2.0, locks).ok)
	barrel.advance(200.0, &"clear")
	assert_true(barrel.draw(&"pot", 0.25, inventory, liquids).ok)
	assert_eq(barrel.water_l, 1.75)
	assert_eq(barrel.sunny_minutes, 0.0)
	assert_eq(inventory.get_item(&"pack", &"pot").liquid_definition_id, &"sea_water")
	assert_true(barrel.pour(&"pot", 0.25, locks).ok)
	barrel.advance(160.0, &"clear")
	assert_false(barrel.salt_ready)
	assert_eq(barrel.sunny_minutes, 160.0)


func test_full_pack_keeps_finished_salt_and_repeated_collection_cannot_duplicate() -> void:
	if barrel == null:
		return
	assert_true(
		barrel.restore(
			{"salt_mode": true, "water_l": 0.0, "sunny_minutes": 360.0, "salt_ready": true}
		)
	)
	inventory._inventories[&"pack"].slot_limit = 1
	assert_eq(barrel.collect_salt(inventory).code, &"no_capacity")
	assert_true(barrel.salt_ready)
	assert_true(inventory.transfer(&"pack", &"box", &"pot", 1).ok)
	assert_true(barrel.collect_salt(inventory).ok)
	assert_false(barrel.salt_ready)
	assert_eq(barrel.sunny_minutes, 0.0)
	assert_eq(inventory.get_inventory(&"pack").stacks[0].definition_id, &"salt")
	assert_eq(inventory.get_inventory(&"pack").stacks[0].quantity, 4)
	assert_false(barrel.collect_salt(inventory).ok)
	assert_eq(inventory.get_inventory(&"pack").stacks[0].quantity, 4)
	assert_true(barrel.switch_mode().ok)
	assert_false(barrel.salt_mode)


func test_empty_requires_confirmation_and_releases_fractional_rain_before_switch() -> void:
	if barrel == null:
		return
	barrel.advance(1.0, &"rain")
	var before: Dictionary = barrel.to_snapshot()
	assert_false(barrel.switch_mode().ok)
	assert_eq(barrel.empty(false).code, &"confirmation_required")
	assert_eq(barrel.to_snapshot(), before)
	assert_true(barrel.empty(true).ok)
	assert_true(barrel.switch_mode().ok)
	assert_eq(barrel.water_l, 0.0)
	assert_true(barrel.salt_mode)
	assert_eq(barrel.empty(true).code, &"insufficient_liquid")


func test_invalid_snapshot_never_replaces_existing_barrel_state() -> void:
	if barrel == null:
		return
	barrel.advance(60.0, &"rain")
	var before: Dictionary = barrel.to_snapshot()
	for values: Array in [
		[false, 20.1, 0.0, false],
		[false, -1.0, 0.0, false],
		[false, INF, 0.0, false],
		[false, NAN, 0.0, false],
		[false, 0.0, 1.0, false],
		[false, 0.0, 360.0, true],
		[true, 2.1, 0.0, false],
		[true, 1.0, 10.0, false],
		[true, 2.0, 360.0, false],
		[true, 0.0, 0.0, true],
		[true, 1.0, 360.0, true],
		[true, 0.0, -1.0, false],
		[true, 0.0, NAN, false],
		[1, 0.0, 0.0, false],
		[false, 0.0, 0.0, 0]
	]:
		assert_false(
			barrel.restore(
				{
					"salt_mode": values[0],
					"water_l": values[1],
					"sunny_minutes": values[2],
					"salt_ready": values[3]
				}
			)
		)
		assert_eq(barrel.to_snapshot(), before)
	assert_false(barrel.restore({}))
	assert_false(barrel.restore([]))
