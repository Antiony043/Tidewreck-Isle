extends "res://addons/gut/test.gd"

const F = preload("res://tests/fixtures/inventory_fixture.gd")

var inventory: InventoryService
var water: LiquidService


func before_each() -> void:
	inventory = F.service()
	inventory.add(&"pack", F.stack(&"flask", &"vessel"))
	inventory.add(&"box", F.stack(&"pot", &"clay_pot"))
	water = LiquidService.new(inventory)


func test_two_sips_keep_empty_flask_and_release_half_a_kilo() -> void:
	assert_true(water.fill(&"flask", &"clean_water", 0.5).ok)
	var full_weight := inventory.get_inventory(&"pack").total_weight_kg(inventory._registry)
	assert_true(water.drink(&"flask").ok)
	assert_eq(inventory.get_item(&"pack", &"flask").liquid_volume_l, 0.25)
	assert_true(water.drink(&"flask").ok)
	var empty := inventory.get_item(&"pack", &"flask")
	assert_eq(empty.liquid_definition_id, &"")
	assert_eq(empty.quantity, 1)
	assert_almost_eq(
		inventory.get_inventory(&"pack").total_weight_kg(inventory._registry),
		full_weight - 0.5,
		0.000001
	)
	assert_false(water.drink(&"flask").ok)


func test_transfer_between_inventories_and_boil_in_original_pot() -> void:
	assert_true(water.fill(&"pot", &"raw_water", 1.5).ok)
	var before := inventory.to_snapshot()
	assert_false(water.boil(&"pot", &"pot").ok)
	assert_eq(inventory.to_snapshot(), before)
	assert_true(water.transfer(&"pot", &"flask", 0.5).ok)
	assert_true(water.boil(&"pot", &"pot").ok)
	assert_eq(inventory.get_item(&"box", &"pot").liquid_definition_id, &"clean_water")
	assert_eq(inventory.get_item(&"box", &"pot").liquid_volume_l, 1.0)
	assert_eq(inventory.get_item(&"pack", &"flask").liquid_volume_l, 0.5)
	assert_false(water.transfer(&"pot", &"flask", 0.25).ok)


func test_separate_output_and_cross_container_weight_limit() -> void:
	assert_true(water.fill(&"pot", &"raw_water", 1.5).ok)
	var small := F.container(&"small", 1, 0.32)
	assert_true(inventory.register_inventory(small).ok)
	assert_true(inventory.transfer(&"pack", &"small", &"flask", 1).ok)
	var before := inventory.to_snapshot()
	assert_false(water.boil(&"pot", &"flask").ok)
	assert_false(water.transfer(&"pot", &"flask", 0.25).ok)
	assert_eq(inventory.to_snapshot(), before)
	assert_true(inventory.transfer(&"small", &"pack", &"flask", 1).ok)
	assert_true(water.boil(&"pot", &"flask").ok)
	assert_eq(inventory.get_item(&"box", &"pot").liquid_volume_l, 0.5)
	assert_eq(inventory.get_item(&"pack", &"flask").liquid_definition_id, &"clean_water")
	assert_eq(inventory.get_item(&"pack", &"flask").liquid_volume_l, 1.0)


func test_water_risks_and_emptying_require_explicit_choice() -> void:
	assert_true(water.fill(&"flask", &"sea_water", 0.5).ok)
	assert_false(water.drink(&"flask", true).ok)
	assert_false(water.empty(&"flask", false).ok)
	assert_false(water.fill(&"flask", &"raw_water", 0.25).ok)
	assert_eq(inventory.get_item(&"pack", &"flask").liquid_volume_l, 0.5)
	assert_true(water.empty(&"flask", true).ok)
	assert_true(water.fill(&"flask", &"raw_water", 0.5).ok)
	assert_false(water.drink(&"flask").ok)
	assert_true(water.drink(&"flask", true).ok)
	assert_eq(inventory.get_item(&"pack", &"flask").liquid_volume_l, 0.25)


func test_invalid_transfer_never_draws_from_source() -> void:
	assert_true(water.fill(&"pot", &"clean_water", 2.0).ok)
	var before := inventory.to_snapshot()
	for amount: float in [0.0, -0.25, 0.125, 2.25, INF, NAN]:
		assert_false(water.transfer(&"pot", &"flask", amount).ok)
	assert_false(water.transfer(&"pot", &"pot", 0.25).ok)
	assert_false(water.transfer(&"pot", &"missing", 0.25).ok)
	assert_false(water.fill(&"flask", &"stone", 0.25).ok)
	assert_eq(inventory.to_snapshot(), before)
