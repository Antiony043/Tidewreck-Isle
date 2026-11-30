extends "res://addons/gut/test.gd"

const F := preload("res://tests/fixtures/inventory_fixture.gd")
const OLD_EXHAUSTED_FUEL := 2.3408119886880735e-10
var registry: DefinitionRegistry
var inventory: InventoryService
var locks: ReservationService
var fire: BuildingState
var service: FacilityService


func before_each() -> void:
	registry = DefinitionRegistry.new()
	assert_true(registry.load_catalog(load("res://data/catalog.tres")).ok)
	inventory = InventoryService.new(registry)
	assert_true(inventory.register_inventory(F.container(&"pack", 24, 0.0)).ok)
	locks = ReservationService.new(inventory)
	# Supply valid placement ownership without loading an island for these fuel rules.
	var placement := PlacementRules.new(WorldGrid.new(), WorldState.new(), Vector2i.ZERO)
	var buildings := BuildingService.new(placement, registry, inventory, locks, 4.0)
	fire = BuildingState.new()
	fire.instance_id = &"fire_fixture"
	fire.definition_id = &"b_firepit"
	fire.health = 180.0
	buildings.facilities[fire.instance_id] = fire
	service = FacilityService.new(buildings, inventory, locks)


func _stock(item: StringName) -> ItemStack:
	var stack := F.stack(StringName("fixture_" + String(item)), item)
	var definition: ItemDefinition = registry.get_definition(item)
	stack.durability = definition.max_durability
	assert_true(inventory.add(&"pack", stack).ok)
	return stack


func test_fractional_final_slice_exhausts_to_exact_zero() -> void:
	fire.fuel_minutes = 1.0
	fire.lit = true
	service.advance(1.0 - OLD_EXHAUSTED_FUEL, -1.0)
	assert_false(fire.lit)
	assert_eq(fire.fuel_minutes, 0.0)


func test_matches_refuel_a_real_old_exhausted_residual_and_stay_lit() -> void:
	fire.fuel_minutes = OLD_EXHAUSTED_FUEL
	_stock(&"wood")
	_stock(&"match")
	assert_true(service.tend_fire(fire, -1.0).ok)
	assert_null(inventory.get_item(&"pack", &"fixture_wood"))
	assert_null(inventory.get_item(&"pack", &"fixture_match"))
	assert_eq(fire.fuel_minutes, 60.0)
	service.advance(1.0, -1.0)
	assert_true(fire.lit)
	assert_eq(fire.fuel_minutes, 59.0)


func test_drilling_an_old_exhausted_fire_requires_real_firewood() -> void:
	fire.fuel_minutes = OLD_EXHAUSTED_FUEL
	_stock(&"drill")
	assert_eq(service.start_drill(fire, false).code, &"needs_firewood")
	assert_eq(inventory._reservations.size(), 0)
	assert_eq(inventory.get_item(&"pack", &"fixture_drill").durability, 30.0)


func test_drill_completion_consumes_wood_and_adds_an_actual_hour() -> void:
	fire.fuel_minutes = OLD_EXHAUSTED_FUEL
	_stock(&"wood")
	_stock(&"drill")
	var started := service.start_drill(fire, false)
	assert_true(started.ok)
	var action_id: StringName = started.changed_ids[0]
	assert_true(locks.advance_action(action_id, 0.0, 10.0).ok)
	assert_true(service.finish_drill(locks.get_action(action_id)).ok)
	assert_null(inventory.get_item(&"pack", &"fixture_wood"))
	assert_eq(inventory.get_item(&"pack", &"fixture_drill").durability, 29.0)
	assert_eq(fire.fuel_minutes, 60.0)
	service.advance(1.0, -1.0)
	assert_true(fire.lit)


func test_storm_extinction_keeps_unburned_fuel_for_match_only_relighting() -> void:
	fire.fuel_minutes = 5.0
	fire.lit = true
	service.advance(1.0, 9.0)
	assert_false(fire.lit)
	assert_eq(fire.fuel_minutes, 4.0)
	_stock(&"match")
	assert_true(service.tend_fire(fire, -1.0).ok)
	assert_eq(fire.fuel_minutes, 4.0)
	assert_true(fire.lit)
	assert_null(inventory.get_item(&"pack", &"fixture_match"))


func test_legacy_drill_without_reserved_wood_cannot_create_free_fuel() -> void:
	fire.fuel_minutes = OLD_EXHAUSTED_FUEL
	var drill := _stock(&"drill")
	var action := PersonalActionState.new(&"tend_fire", &"player_1", fire.instance_id, 10.0)
	var lines: Array[Dictionary] = [
		{
			"action_id": String(action.action_id),
			"source_container_id": "pack",
			"material_instance_id": String(drill.instance_id),
			"quantity": 1,
			"wear_tool": true
		}
	]
	assert_true(locks.start(action, lines).ok)
	assert_true(locks.advance_action(action.action_id, 0.0, 10.0).ok)
	assert_eq(service.finish_drill(locks.get_action(action.action_id)).code, &"needs_firewood")
	assert_false(fire.lit)
	assert_eq(inventory.get_item(&"pack", drill.instance_id).durability, 30.0)
