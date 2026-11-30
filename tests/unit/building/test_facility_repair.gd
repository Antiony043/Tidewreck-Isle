extends "res://addons/gut/test.gd"

const F = preload("res://tests/fixtures/inventory_fixture.gd")
const WORLD = preload("res://tests/fixtures/world_fixture.gd")
const FIRE: BuildingDefinition = preload("res://data/buildings/firepit.tres")
var building: BuildingService
var inventory: InventoryService
var locks: ReservationService
var facility: BuildingState
var door: Vector2
var repair_available: bool


func before_each() -> void:
	inventory = F.service()
	assert_true(inventory._registry.register(load("res://data/items/scrap.tres")).ok)
	assert_true(inventory._registry.register(FIRE).ok)
	assert_true(inventory.add(&"pack", F.stack(&"wood_stack", &"wood", 4)).ok)
	assert_true(inventory.add(&"pack", F.stack(&"scrap_stack", &"scrap", 2)).ok)
	locks = ReservationService.new(inventory)
	var layout: IslandLayout = WORLD.layout()
	layout.walls = []
	var grid := WorldGrid.new()
	assert_true(grid.initialize(layout).ok)
	var world := WorldState.new()
	var rules := PlacementRules.new(grid, world, layout.spawn_cell)
	building = BuildingService.new(rules, inventory._registry, inventory, locks, 4.0)
	facility = BuildingState.new()
	facility.instance_id = &"facility_fire"
	facility.definition_id = FIRE.definition_id
	facility.origin = Vector2i(6, 7)
	facility.health = 50.0
	var area := PlacementRules.footprint(FIRE, facility.origin, facility.facing)
	door = grid.cell_to_world(PlacementRules.entrance(area, facility.facing))
	var entity := WorldEntityState.new()
	entity.instance_id = facility.instance_id
	entity.kind = &"facility"
	entity.position = door
	assert_true(world.entities.register(entity).ok)
	building.install(facility, area)
	repair_available = true
	for method: StringName in [&"evaluate_repair", &"start_repair", &"finish_repair"]:
		assert_true(building.has_method(method), "缺少设施维修入口：%s" % method)
		repair_available = repair_available and building.has_method(method)


func test_start_reserves_pack_cost_and_records_ten_game_minutes() -> void:
	if not repair_available:
		return
	var action := _start()
	assert_not_null(action)
	if action == null:
		return
	assert_eq(action.action_type, &"repair_facility")
	assert_eq(action.actor_id, &"player_1")
	assert_eq(action.target_instance_id, facility.instance_id)
	assert_eq(action.remaining_duration, 10.0)
	assert_eq(action.clock_unit, &"game_minutes")
	assert_eq(action.parameters, {})
	assert_eq(action.reservations.size(), 2)
	assert_eq(inventory.available_quantity(&"pack", &"wood_stack"), 2)
	assert_eq(inventory.available_quantity(&"pack", &"scrap_stack"), 1)
	assert_eq(inventory.get_item(&"pack", &"wood_stack").quantity, 4)
	assert_eq(inventory.get_item(&"pack", &"scrap_stack").quantity, 2)
	assert_eq(facility.health, 50.0)


func test_finish_consumes_cost_and_restores_one_hundred_health() -> void:
	if not repair_available:
		return
	var action := _start()
	if action == null:
		return
	assert_eq(_finish(action, door).code, &"action_not_ready")
	assert_eq(facility.health, 50.0)
	assert_true(locks.advance_action(action.action_id, 0.0, 10.0).ok)
	var result := _finish(action, door)
	assert_true(result.ok)
	assert_has(result.changed_ids, action.action_id)
	assert_eq(facility.health, 150.0)
	assert_eq(inventory.get_item(&"pack", &"wood_stack").quantity, 2)
	assert_eq(inventory.get_item(&"pack", &"scrap_stack").quantity, 1)
	assert_true(locks.get_action(action.action_id).settled)


func test_finish_caps_health_at_definition_maximum() -> void:
	if not repair_available:
		return
	facility.health = FIRE.max_health - 10.0
	var action := _ready_action()
	if action == null:
		return
	assert_true(_finish(action, door).ok)
	assert_eq(facility.health, FIRE.max_health)
	assert_eq(inventory.get_item(&"pack", &"wood_stack").quantity, 2)


func test_repeated_finish_with_stale_action_is_noop_even_after_target_removed() -> void:
	if not repair_available:
		return
	var action := _ready_action()
	if action == null:
		return
	assert_true(_finish(action, door).ok)
	var before := locks.to_snapshot()
	assert_true(_finish(action, door).ok)
	assert_eq(facility.health, 150.0)
	building.facilities.erase(facility.instance_id)
	building.rules.world.entities.unregister(facility.instance_id)
	var repeated := _finish(action, Vector2.ZERO)
	assert_true(repeated.ok)
	assert_eq(repeated.changed_ids, [])
	assert_eq(locks.to_snapshot(), before)


func test_full_and_ruined_facilities_reject_start_without_reservations() -> void:
	if not repair_available:
		return
	for state: Array in [[0.0, &"facility_ruined"], [FIRE.max_health, &"facility_full"]]:
		facility.health = state[0]
		var before := locks.to_snapshot()
		var result: OperationResult = building.start_repair(facility.instance_id, door)
		assert_eq(result.code, state[1])
		assert_eq(facility.health, state[0])
		assert_eq(locks.to_snapshot(), before)


func test_world_entity_without_player_built_state_cannot_be_repaired() -> void:
	if not repair_available:
		return
	building.facilities.erase(facility.instance_id)
	var before := locks.to_snapshot()
	var result: OperationResult = building.start_repair(facility.instance_id, door)
	assert_eq(result.code, &"unknown_facility")
	assert_eq(locks.to_snapshot(), before)


func test_range_is_measured_from_entrance_with_inclusive_two_and_half_cells() -> void:
	if not repair_available:
		return
	var edge := door + Vector2.DOWN * 2.5 * WorldGrid.CELL_SIZE
	var before := locks.to_snapshot()
	var valid: OperationResult = building.evaluate_repair(facility.instance_id, edge)
	assert_true(valid.ok)
	var far := building.start_repair(facility.instance_id, edge + Vector2.DOWN)
	assert_eq(far.code, &"out_of_range")
	assert_eq(locks.to_snapshot(), before)
	assert_eq(facility.health, 50.0)


func test_blocked_sight_rejects_start_without_reserving_materials() -> void:
	if not repair_available:
		return
	var blocked := building.rules.grid.world_to_cell(door) + Vector2i.RIGHT
	building.rules.navigation.set_footprint(Rect2i(blocked, Vector2i.ONE), true)
	var before := locks.to_snapshot()
	var position := door + Vector2.ONE * WorldGrid.CELL_SIZE
	var result: OperationResult = building.start_repair(facility.instance_id, position)
	assert_eq(result.code, &"occluded")
	assert_eq(locks.to_snapshot(), before)


func test_missing_pack_material_cannot_use_chest_or_leave_partial_reservations() -> void:
	if not repair_available:
		return
	assert_true(inventory.transfer(&"pack", &"box", &"scrap_stack", 2).ok)
	var before := locks.to_snapshot()
	var result: OperationResult = building.start_repair(facility.instance_id, door)
	assert_eq(result.code, &"insufficient_items")
	assert_eq(locks.to_snapshot(), before)
	assert_eq(facility.health, 50.0)


func test_reserved_materials_are_unavailable_to_another_repair() -> void:
	if not repair_available:
		return
	assert_true(inventory.transfer(&"pack", &"box", &"wood_stack", 2).ok)
	var action := _start()
	if action == null:
		return
	var before := locks.to_snapshot()
	var result: OperationResult = building.start_repair(facility.instance_id, door)
	assert_eq(result.code, &"insufficient_items")
	assert_eq(locks.to_snapshot(), before)
	assert_true(locks.release_unsettled(action.action_id).ok)
	assert_eq(inventory.available_quantity(&"pack", &"wood_stack"), 2)
	assert_eq(inventory.available_quantity(&"pack", &"scrap_stack"), 2)
	assert_eq(facility.health, 50.0)


func test_move_out_of_range_at_finish_keeps_materials_and_health() -> void:
	if not repair_available:
		return
	var action := _ready_action()
	if action == null:
		return
	_assert_failed_finish(action, door + Vector2.DOWN * 41.0, &"out_of_range")


func test_blocked_sight_at_finish_keeps_materials_and_health() -> void:
	if not repair_available:
		return
	var action := _ready_action()
	if action == null:
		return
	var blocked := building.rules.grid.world_to_cell(door) + Vector2i.RIGHT
	building.rules.navigation.set_footprint(Rect2i(blocked, Vector2i.ONE), true)
	_assert_failed_finish(action, door + Vector2.ONE * WorldGrid.CELL_SIZE, &"occluded")


func test_facility_destroyed_during_repair_cannot_revive_or_consume_materials() -> void:
	if not repair_available:
		return
	var action := _ready_action()
	if action == null:
		return
	facility.health = 0.0
	_assert_failed_finish(action, door, &"facility_ruined")


func test_facility_removed_during_repair_cannot_consume_materials() -> void:
	if not repair_available:
		return
	var action := _ready_action()
	if action == null:
		return
	building.facilities.erase(facility.instance_id)
	building.rules.world.entities.unregister(facility.instance_id)
	_assert_failed_finish(action, door, &"unknown_facility")


func test_facility_fully_restored_before_finish_does_not_consume_materials() -> void:
	if not repair_available:
		return
	var action := _ready_action()
	if action == null:
		return
	facility.health = FIRE.max_health
	_assert_failed_finish(action, door, &"facility_full")


func test_nonfatal_damage_during_repair_uses_current_health() -> void:
	if not repair_available:
		return
	var action := _ready_action()
	if action == null:
		return
	facility.health = 10.0
	assert_true(_finish(action, door).ok)
	assert_eq(facility.health, 110.0)


func _start() -> PersonalActionState:
	var result: OperationResult = building.start_repair(facility.instance_id, door)
	assert_true(result.ok, String(result.code))
	return locks.get_action(result.changed_ids[0]) if result.ok else null


func _ready_action() -> PersonalActionState:
	var action := _start()
	if action != null:
		assert_true(locks.advance_action(action.action_id, 0.0, 10.0).ok)
	return action


func _finish(action: PersonalActionState, position: Vector2) -> OperationResult:
	return building.finish_repair(action, position)


func _assert_failed_finish(
	action: PersonalActionState, position: Vector2, code: StringName
) -> void:
	var before := locks.to_snapshot()
	var health := facility.health
	assert_eq(_finish(action, position).code, code)
	assert_eq(locks.to_snapshot(), before)
	assert_eq(facility.health, health)
