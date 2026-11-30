extends "res://addons/gut/test.gd"

const F = preload("res://tests/fixtures/inventory_fixture.gd")
const WORLD = preload("res://tests/fixtures/world_fixture.gd")
const FIRE: BuildingDefinition = preload("res://data/buildings/firepit.tres")
const BED: BuildingDefinition = preload("res://data/buildings/lean_to.tres")
var building: BuildingService
var inventory: InventoryService
var locks: ReservationService
var facility: BuildingState
var door: Vector2
var available: bool


func before_each() -> void:
	inventory = F.service()
	assert_true(inventory._registry.register(FIRE).ok)
	assert_true(inventory._registry.register(load("res://data/items/scrap.tres")).ok)
	for id: String in ["fiber", "rope", "charcoal"]:
		assert_true(inventory._registry.register(load("res://data/items/%s.tres" % id)).ok)
	locks = ReservationService.new(inventory)
	var layout: IslandLayout = WORLD.layout()
	layout.walls = []
	var grid := WorldGrid.new()
	assert_true(grid.initialize(layout).ok)
	var rules := PlacementRules.new(grid, WorldState.new(), layout.spawn_cell)
	building = BuildingService.new(rules, inventory._registry, inventory, locks, 4.0)
	building.knows_plan = func(_id: StringName) -> bool: return true
	facility = BuildingState.new()
	facility.instance_id = &"facility_fire"
	facility.definition_id = FIRE.definition_id
	facility.origin = Vector2i(6, 7)
	facility.health = FIRE.max_health
	var area := PlacementRules.footprint(FIRE, facility.origin, facility.facing)
	door = grid.cell_to_world(PlacementRules.entrance(area, facility.facing))
	var entity := WorldEntityState.new()
	entity.instance_id = facility.instance_id
	entity.kind = &"facility"
	entity.display_name = FIRE.resource_name
	entity.position = door
	assert_true(rules.world.entities.register(entity).ok)
	building.install(facility, area)
	available = true
	for method: StringName in [
		&"evaluate_dismantle", &"refund_for", &"start_dismantle", &"finish_dismantle", &"damage"
	]:
		assert_true(building.has_method(method), "缺少设施生命周期入口：%s" % method)
		available = available and building.has_method(method)


func test_refund_floors_original_cost_and_excludes_zero() -> void:
	if not available:
		return
	var definition := BuildingDefinition.new()
	definition.definition_id = &"b_refund_test"
	definition.materials = {&"wood": 1, &"stone": 3, &"durable_material": 4}
	assert_true(inventory._registry.register(definition).ok)
	facility.definition_id = definition.definition_id
	var refunds: Array[ItemStack] = building.call("refund_for", facility.instance_id)
	assert_eq(refunds.size(), 2)
	assert_eq(refunds[0].definition_id, &"stone")
	assert_eq(refunds[0].quantity, 2)
	assert_eq(refunds[1].quantity, 3)
	assert_eq(refunds[1].durability, 10.0)
	assert_eq(refunds[1].freshness_remaining_game_minutes, -1.0)
	var repeated: Array[ItemStack] = building.call("refund_for", facility.instance_id)
	assert_eq(refunds[1].instance_id, repeated[1].instance_id)
	facility.health = 0.0
	assert_eq(building.call("refund_for", facility.instance_id), [])


func test_start_reserves_nothing_and_finish_once_refunds_to_pack() -> void:
	if not available:
		return
	watch_signals(building)
	var action := _start()
	assert_eq(action.action_type, &"dismantle")
	assert_eq(action.actor_id, &"player_1")
	assert_eq(action.target_instance_id, facility.instance_id)
	assert_eq(action.remaining_duration, 10.0)
	assert_eq(action.parameters, {})
	assert_eq(action.reservations, [])
	assert_eq(_finish(action).code, &"action_not_ready")
	assert_true(locks.advance_action(action.action_id, 0.0, 10.0).ok)
	assert_true(_finish(action).ok)
	assert_eq(_quantity(&"wood"), 3)
	assert_eq(_quantity(&"stone"), 4)
	assert_false(building.facilities.has(facility.instance_id))
	assert_null(building.rules.world.entities.get_entity(facility.instance_id))
	assert_true(building.rules.grid.is_walkable(facility.origin))
	assert_signal_emit_count(building, "removed", 1)
	var before := locks.to_snapshot()
	assert_true(_finish(action).ok)
	assert_eq(locks.to_snapshot(), before)
	assert_signal_emit_count(building, "removed", 1)


func test_full_pack_keeps_whole_refund_facility_and_occupancy_then_can_retry() -> void:
	if not available:
		return
	inventory._inventories[&"pack"].slot_limit = 1
	var action := _ready_action()
	var before := locks.to_snapshot()
	assert_eq(_finish(action).code, &"no_capacity")
	assert_eq(locks.to_snapshot(), before)
	assert_true(building.facilities.has(facility.instance_id))
	assert_not_null(building.rules.world.entities.get_entity(facility.instance_id))
	assert_false(building.rules.grid.is_walkable(facility.origin))
	inventory._inventories[&"pack"].slot_limit = 2
	assert_true(_finish(action).ok)
	assert_eq(_quantity(&"wood"), 3)
	assert_eq(_quantity(&"stone"), 4)


func test_dismantling_adjacent_facility_preserves_shared_shelter_entrance() -> void:
	if not available:
		return
	_install_shared_entrance_bed()
	assert_true(_finish(_ready_action()).ok)
	assert_eq(building.bed_entrances.get(building.rules.grid.world_to_cell(door)), &"other_shelter")


func test_destroying_adjacent_facility_preserves_shared_shelter_entrance() -> void:
	if not available:
		return
	_install_shared_entrance_bed()
	assert_true(_damage(500.0).ok)
	assert_eq(building.bed_entrances.get(building.rules.grid.world_to_cell(door)), &"other_shelter")


func test_repair_then_dismantle_does_not_refund_repair_materials() -> void:
	if not available:
		return
	assert_true(inventory.add(&"pack", F.stack(&"wood_stock", &"wood", 2)).ok)
	assert_true(inventory.add(&"pack", F.stack(&"scrap_stock", &"scrap", 1)).ok)
	facility.health = 50.0
	var result := building.start_repair(facility.instance_id, door)
	assert_true(result.ok)
	var action := locks.get_action(result.changed_ids[0])
	assert_true(locks.advance_action(action.action_id, 0.0, 10.0).ok)
	assert_true(building.finish_repair(action, door).ok)
	assert_true(_finish(_ready_action()).ok)
	assert_eq(_quantity(&"wood"), 3)
	assert_eq(_quantity(&"stone"), 4)
	assert_eq(_quantity(&"scrap"), 0)


func test_old_build_completion_after_dismantling_cannot_recreate_facility() -> void:
	if not available:
		return
	assert_true(inventory.add(&"pack", F.stack(&"build_wood", &"wood", 4)).ok)
	assert_true(inventory.add(&"pack", F.stack(&"build_stone", &"stone", 6)).ok)
	var origin := facility.origin + Vector2i.RIGHT * 2
	var started := building.start(FIRE.definition_id, origin, 0, door)
	assert_true(started.ok)
	var action := locks.get_action(started.changed_ids[0])
	assert_true(locks.advance_action(action.action_id, 0.0, 5.0).ok)
	assert_true(building.finish(action, door).ok)
	facility = building.facilities[action.target_instance_id]
	door = building.rules.world.entities.get_entity(facility.instance_id).position
	assert_true(_finish(_ready_action()).ok)
	var before := locks.to_snapshot()
	assert_true(building.finish(action, door).ok)
	assert_eq(locks.to_snapshot(), before)
	assert_false(building.facilities.has(action.target_instance_id))
	assert_null(building.rules.world.entities.get_entity(action.target_instance_id))
	assert_true(building.rules.grid.is_walkable(origin))


func test_only_built_facilities_with_entrance_range_and_sight_can_be_dismantled() -> void:
	if not available:
		return
	var edge := door + Vector2.DOWN * 2.5 * WorldGrid.CELL_SIZE
	assert_true(_evaluate(edge).ok)
	assert_eq(_evaluate(edge + Vector2.DOWN).code, &"out_of_range")
	var blocked := building.rules.grid.world_to_cell(door) + Vector2i.RIGHT
	building.rules.navigation.set_footprint(Rect2i(blocked, Vector2i.ONE), true)
	assert_eq(_evaluate(door + Vector2.ONE * WorldGrid.CELL_SIZE).code, &"occluded")
	building.facilities.erase(facility.instance_id)
	assert_eq(_evaluate(door).code, &"unknown_facility")


func test_finish_rechecks_range_sight_and_contents_without_mutation() -> void:
	if not available:
		return
	var action := _ready_action()
	var before := locks.to_snapshot()
	var far: OperationResult = building.call("finish_dismantle", action, door + Vector2.DOWN * 41)
	assert_eq(far.code, &"out_of_range")
	var blocked := building.rules.grid.world_to_cell(door) + Vector2i.RIGHT
	building.rules.navigation.set_footprint(Rect2i(blocked, Vector2i.ONE), true)
	var hidden: OperationResult = building.call(
		"finish_dismantle", action, door + Vector2.ONE * WorldGrid.CELL_SIZE
	)
	assert_eq(hidden.code, &"occluded")
	facility.fuel_minutes = 1.0
	assert_eq(_finish(action).code, &"facility_not_empty")
	assert_eq(locks.to_snapshot(), before)
	assert_true(building.facilities.has(facility.instance_id))


func test_active_references_block_dismantling_but_released_actions_do_not() -> void:
	if not available:
		return
	assert_true(inventory.add(&"pack", F.stack(&"wood_stock", &"wood", 6)).ok)
	for field: String in ["target", "bench", "fire"]:
		var action := PersonalActionState.new(&"craft", &"player_1", &"", 10.0)
		if field == "target":
			action.target_instance_id = facility.instance_id
		else:
			action.parameters[field] = String(facility.instance_id)
		assert_true(
			locks.start(action, inventory.material_lines(action.action_id, {&"wood": 1})).ok
		)
		assert_eq(_evaluate(door).code, &"facility_in_use")
		assert_true(locks.release_unsettled(action.action_id).ok)
		assert_true(_evaluate(door).ok)
	building.set("is_in_use", func(_id: StringName) -> bool: return true)
	assert_eq(_evaluate(door).code, &"facility_in_use")


func test_all_liquid_fuel_crop_and_salt_contents_block_dismantling() -> void:
	if not available:
		return
	facility.fuel_minutes = 1.0
	assert_eq(_evaluate(door).code, &"facility_not_empty")
	facility.fuel_minutes = 0.0
	facility.barrel = RainBarrel.new()
	facility.barrel.water_l = 0.5
	assert_eq(_evaluate(door).code, &"facility_not_empty")
	facility.barrel.water_l = 0.0
	facility.barrel.salt_ready = true
	assert_eq(_evaluate(door).code, &"facility_not_empty")
	facility.barrel.salt_ready = false
	facility.garden = GardenBed.new()
	facility.garden.age[0] = 0.0
	assert_eq(_evaluate(door).code, &"facility_not_empty")
	facility.garden.age[0] = -1.0
	facility.distiller = DistillerState.new()
	for property: String in ["input_l", "output_l", "fuel"]:
		facility.distiller.set(property, 1)
		assert_eq(_evaluate(door).code, &"facility_not_empty")
		facility.distiller.set(property, 0)
	facility.distiller.running = true
	assert_eq(_evaluate(door).code, &"facility_not_empty")
	facility.distiller.running = false
	assert_true(_evaluate(door).ok)


func test_storage_contents_survive_damage_and_empty_container_is_removed_on_clear() -> void:
	if not available:
		return
	var chest: BuildingDefinition = load("res://data/buildings/chest.tres")
	assert_true(inventory._registry.register(chest).ok)
	facility.definition_id = chest.definition_id
	assert_true(inventory.register_inventory(F.container(facility.instance_id)).ok)
	assert_true(inventory.add(facility.instance_id, F.stack(&"stored_wood", &"wood", 4)).ok)
	assert_eq(_evaluate(door).code, &"facility_not_empty")
	assert_true(_damage(500.0).ok)
	assert_eq(inventory.get_item(facility.instance_id, &"stored_wood").quantity, 4)
	assert_eq(_evaluate(door).code, &"facility_not_empty")
	assert_true(inventory.transfer(facility.instance_id, &"pack", &"stored_wood", 4).ok)
	assert_true(_finish(_ready_action()).ok)
	assert_null(inventory.get_inventory(facility.instance_id))
	assert_eq(_quantity(&"wood"), 4)


func test_damage_stops_kiln_releases_locks_and_keeps_inputs_and_outputs() -> void:
	if not available:
		return
	assert_true(inventory._registry.register(load("res://data/recipes/charcoal.tres")).ok)
	facility.kiln = KilnState.new(facility.instance_id, inventory, locks)
	assert_true(facility.kiln.register_containers().ok)
	assert_true(inventory.add(facility.kiln.input_id, F.stack(&"wood_input", &"wood", 6)).ok)
	assert_true(inventory.add(facility.kiln.output_id, F.stack(&"wood_output", &"wood", 1)).ok)
	assert_true(facility.kiln.start(&"r_charcoal").ok)
	var action_id := facility.kiln.action_id
	assert_eq(inventory.available_quantity(facility.kiln.input_id, &"wood_input"), 0)
	assert_true(_damage(500.0).ok)
	assert_eq(facility.kiln.action_id, &"")
	assert_eq(inventory.available_quantity(facility.kiln.input_id, &"wood_input"), 6)
	assert_eq(inventory.get_item(facility.kiln.output_id, &"wood_output").quantity, 1)
	assert_false(locks.get_action(action_id).settled)
	assert_true(locks.get_action(action_id).reservations.is_empty())
	assert_eq(_evaluate(door).code, &"facility_not_empty")


func test_damage_preserves_fuel_liquids_and_crops_while_stopping_distiller() -> void:
	if not available:
		return
	facility.fuel_minutes = 15.0
	facility.lit = true
	facility.distiller = DistillerState.new()
	facility.distiller.input_l = 2.0
	facility.distiller.output_l = 1.0
	facility.distiller.fuel = 2
	assert_true(facility.distiller.start().ok)
	facility.garden = GardenBed.new()
	facility.garden.age[0] = 100.0
	assert_true(_damage(500.0).ok)
	assert_false(facility.lit)
	assert_eq(facility.fuel_minutes, 15.0)
	assert_false(facility.distiller.running)
	assert_eq(facility.distiller.remaining, 0.0)
	assert_eq(facility.distiller.input_l, 2.0)
	assert_eq(facility.distiller.output_l, 1.0)
	assert_eq(facility.distiller.fuel, 2)
	assert_eq(facility.garden.age[0], 100.0)


func test_fatal_damage_releases_bed_navigation_but_ruins_prevent_building_until_cleared() -> void:
	if not available:
		return
	var bed: BuildingDefinition = BED
	assert_true(inventory._registry.register(bed).ok)
	# This fixture replaces the already installed fire with a shelter, not a runtime upgrade.
	building.rules.navigation.set_footprint(
		PlacementRules.footprint(FIRE, facility.origin, 0), false
	)
	facility.definition_id = bed.definition_id
	var area := PlacementRules.footprint(bed, facility.origin, facility.facing)
	var entrance := PlacementRules.entrance(area, facility.facing)
	door = building.rules.grid.cell_to_world(entrance)
	building.rules.world.entities.get_entity(facility.instance_id).position = door
	building.install(facility, area)
	assert_true(building.bed_entrances.has(entrance))
	assert_false(building.rules.navigation.get_path(entrance, entrance + Vector2i.DOWN).is_empty())
	assert_false(building.rules.navigation.get_path(entrance, facility.origin).is_empty())
	watch_signals(building)
	assert_true(_damage(500.0).ok)
	assert_eq(facility.health, 0.0)
	assert_false(building.bed_entrances.has(entrance))
	assert_false(building.rules.navigation.get_path(entrance, facility.origin).is_empty())
	assert_signal_emit_count(building, "destroyed", 1)
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			assert_true(building.rules.grid.is_walkable(Vector2i(x, y)))
	assert_true(
		building.rules.world.entities.get_entity(facility.instance_id).display_name.contains("残骸")
	)
	assert_eq(
		building.evaluate(bed.definition_id, facility.origin, 0, door).code, &"uncleared_ruins"
	)
	assert_true(_damage(1.0).ok)
	assert_signal_emit_count(building, "destroyed", 1)
	assert_true(_finish(_ready_action()).ok)
	assert_eq(inventory.get_inventory(&"pack").stacks.size(), 0)
	assert_true(building.evaluate(bed.definition_id, facility.origin, 0, door).ok)


func test_install_zero_health_restores_walkable_ruins_without_bed_or_damage_signal() -> void:
	if not available:
		return
	var bed: BuildingDefinition = BED
	assert_true(inventory._registry.register(bed).ok)
	building.rules.navigation.set_footprint(Rect2i(facility.origin, FIRE.footprint), false)
	facility.definition_id = bed.definition_id
	facility.health = 0.0
	var area := PlacementRules.footprint(bed, facility.origin, facility.facing)
	watch_signals(building)
	building.install(facility, area)
	assert_eq(building.bed_entrances.size(), 0)
	assert_true(building.rules.grid.is_walkable(facility.origin))
	assert_eq(building.rules._terrain_error(facility.origin, bed.definition_id), &"uncleared_ruins")
	assert_signal_emit_count(building, "placed", 1)
	assert_signal_not_emitted(building, "destroyed")
	var layout: IslandLayout = WORLD.layout()
	assert_true(building.rules.grid.initialize(layout).ok)
	assert_ne(building.rules._terrain_error(facility.origin, bed.definition_id), &"uncleared_ruins")


func test_invalid_damage_is_rejected_and_nonfatal_damage_keeps_occupancy() -> void:
	if not available:
		return
	for amount: float in [-1.0, 0.0, INF, NAN]:
		assert_eq(_damage(amount).code, &"invalid_damage")
		assert_eq(facility.health, FIRE.max_health)
	assert_true(_damage(20.0).ok)
	assert_eq(facility.health, FIRE.max_health - 20.0)
	assert_false(building.rules.grid.is_walkable(facility.origin))
	building.facilities.erase(facility.instance_id)
	assert_eq(_damage(1.0).code, &"unknown_facility")


func _evaluate(position: Vector2) -> OperationResult:
	return building.call("evaluate_dismantle", facility.instance_id, position)


func _install_shared_entrance_bed() -> void:
	assert_true(inventory._registry.register(BED).ok)
	var shelter := BuildingState.new()
	shelter.instance_id = &"other_shelter"
	shelter.definition_id = BED.definition_id
	shelter.origin = Vector2i(7, 8)
	shelter.facing = 3
	shelter.health = BED.max_health
	var area := PlacementRules.footprint(BED, shelter.origin, shelter.facing)
	var entry := PlacementRules.entrance(area, shelter.facing)
	assert_eq(building.rules.grid.cell_to_world(entry), door)
	var entity := WorldEntityState.new()
	entity.instance_id = shelter.instance_id
	entity.kind = &"facility"
	entity.position = door
	assert_true(building.rules.world.entities.register(entity).ok)
	building.install(shelter, area)
	assert_eq(building.bed_entrances.get(entry), shelter.instance_id)


func _start() -> PersonalActionState:
	var result: OperationResult = building.call("start_dismantle", facility.instance_id, door)
	assert_true(result.ok, String(result.code))
	return locks.get_action(result.changed_ids[0]) if result.ok else null


func _ready_action() -> PersonalActionState:
	var action := _start()
	if action != null:
		assert_true(locks.advance_action(action.action_id, 0.0, 10.0).ok)
	return action


func _finish(action: PersonalActionState) -> OperationResult:
	return building.call("finish_dismantle", action, door)


func _damage(amount: float) -> OperationResult:
	return building.call("damage", facility.instance_id, amount)


func _quantity(id: StringName) -> int:
	var total := 0
	for stack: ItemStack in inventory.get_inventory(&"pack").stacks:
		if stack.definition_id == id:
			total += stack.quantity
	return total
