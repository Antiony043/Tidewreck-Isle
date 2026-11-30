class_name BuildingService
extends RefCounted

signal placed(facility: BuildingState)
signal destroyed(facility: BuildingState)
signal removed(facility: BuildingState)

const BED_TYPES: Array[StringName] = [&"b_lean_to", &"b_hut", &"b_medical_cot"]

var knows_plan: Callable
var is_in_use: Callable
var rules: PlacementRules
var contents: FacilityContents
var facilities: Dictionary[StringName, BuildingState] = {}
var bed_entrances: Dictionary[Vector2i, StringName] = {}
var indoor_interactions: Dictionary[StringName, Vector2] = {}
var _registry: DefinitionRegistry
var _inventory: InventoryService
var _locks: ReservationService
var _player_radius: float


func _init(
	placement: PlacementRules,
	registry: DefinitionRegistry,
	inventory: InventoryService,
	locks: ReservationService,
	player_radius: float
) -> void:
	rules = placement
	rules.definitions = registry
	rules.facilities = facilities
	_registry = registry
	_inventory = inventory
	_locks = locks
	_player_radius = player_radius
	contents = FacilityContents.new(registry, inventory, locks)


func evaluate_reach(id: StringName, position: Vector2) -> OperationResult:
	var point := rules.world.entities.get_entity(id).position
	var indoor: Vector2 = indoor_interactions.get(id, point)
	if position.distance_squared_to(indoor) < position.distance_squared_to(point):
		point = indoor
	if position.distance_to(point) > WorldGrid.INTERACTION_RANGE:
		return OperationResult.failure(&"out_of_range")
	if not rules.grid.has_line_of_sight(position, point):
		return OperationResult.failure(&"occluded")
	return OperationResult.success()


func at_crafting_bench(id: StringName, position: Vector2, kind: StringName) -> bool:
	var bench: BuildingState = facilities.get(id)
	return (
		bench != null
		and bench.definition_id == kind
		and bench.health > 0
		and evaluate_reach(id, position).ok
	)


func can_cook(id: StringName, position: Vector2) -> bool:
	var fire: BuildingState = facilities.get(id)
	return (
		fire != null
		and fire.definition_id == &"b_firepit"
		and fire.lit
		and evaluate_reach(id, position).ok
	)


func evaluate_repair(id: StringName, player_position: Vector2) -> OperationResult:
	var facility: BuildingState = facilities.get(id)
	if facility == null:
		return OperationResult.failure(&"unknown_facility")
	if facility.health <= 0.0:
		return OperationResult.failure(&"facility_ruined")
	var definition: BuildingDefinition = _registry.get_definition(facility.definition_id)
	if facility.health >= definition.max_health:
		return OperationResult.failure(&"facility_full")
	return evaluate_reach(id, player_position)


func start_repair(id: StringName, player_position: Vector2) -> OperationResult:
	var result := evaluate_repair(id, player_position)
	if not result.ok:
		return result
	var action := PersonalActionState.new(&"repair_facility", &"player_1", id, 10.0)
	var lines := _inventory.material_lines(action.action_id, {&"wood": 2, &"scrap": 1})
	if lines.is_empty():
		return OperationResult.failure(&"insufficient_items")
	return _locks.start(action, lines)


func finish_repair(action: PersonalActionState, player_position: Vector2) -> OperationResult:
	var owned := _locks.get_action(action.action_id)
	if owned != null and owned.settled:
		return OperationResult.success()
	var result := evaluate_repair(action.target_instance_id, player_position)
	if not result.ok:
		return result
	result = _locks.complete(action.action_id)
	if result.ok and action.action_id in result.changed_ids:
		var facility: BuildingState = facilities[action.target_instance_id]
		var definition: BuildingDefinition = _registry.get_definition(facility.definition_id)
		facility.health = minf(definition.max_health, facility.health + 100.0)
	return result


func evaluate_dismantle(
	id: StringName, player_position: Vector2, ignore_action: StringName = &""
) -> OperationResult:
	var facility: BuildingState = facilities.get(id)
	if facility == null:
		return OperationResult.failure(&"unknown_facility")
	var reach := evaluate_reach(id, player_position)
	if not reach.ok:
		return reach
	if not contents.is_empty(facility):
		return OperationResult.failure(&"facility_not_empty")
	var busy: bool = is_in_use.is_valid() and is_in_use.call(id)
	for action: PersonalActionState in _locks._actions.values():
		if action.settled or action.action_id == ignore_action or action.reservations.is_empty():
			continue
		busy = (
			busy
			or action.target_instance_id == id
			or StringName(action.parameters.get("bench", "")) == id
			or StringName(action.parameters.get("fire", "")) == id
		)
	return OperationResult.failure(&"facility_in_use") if busy else OperationResult.success()


func refund_for(id: StringName) -> Array[ItemStack]:
	var result: Array[ItemStack] = []
	var facility: BuildingState = facilities.get(id)
	if facility == null or facility.health <= 0.0:
		return result
	var definition: BuildingDefinition = _registry.get_definition(facility.definition_id)
	for material: StringName in definition.materials:
		var quantity := floori(definition.materials[material] * 0.75)
		if quantity == 0:
			continue
		var item: ItemDefinition = _registry.get_definition(material)
		var part := 0
		while quantity > 0:
			var stack := ItemStack.new()
			stack.instance_id = StringName(
				"dismantled_%s_%s%s" % [id, material, "" if part == 0 else "_" + str(part)]
			)
			stack.definition_id = material
			stack.quantity = mini(quantity, item.stack_limit)
			stack.durability = item.max_durability
			result.append(stack)
			quantity -= stack.quantity
			part += 1
	return result


func start_dismantle(id: StringName, player_position: Vector2) -> OperationResult:
	var result := evaluate_dismantle(id, player_position)
	if not result.ok:
		return result
	var action := PersonalActionState.new(&"dismantle", &"player_1", id, 10.0)
	return _locks.start(action, [])


func finish_dismantle(action: PersonalActionState, player_position: Vector2) -> OperationResult:
	var owned := _locks.get_action(action.action_id)
	if owned != null and owned.settled:
		return OperationResult.success()
	var id := action.target_instance_id
	var result := evaluate_dismantle(id, player_position, action.action_id)
	if not result.ok:
		return result
	result = _locks.complete_outputs(action.action_id, refund_for(id))
	if result.ok and action.action_id in result.changed_ids:
		var facility: BuildingState = facilities[id]
		var definition: BuildingDefinition = _registry.get_definition(facility.definition_id)
		var area := PlacementRules.footprint(definition, facility.origin, facility.facing)
		for container_id: StringName in contents.inventory_ids(facility):
			_inventory.remove_empty_container(container_id)
		rules.world.entities.unregister(id)
		var door := PlacementRules.entrance(area, facility.facing, definition)
		if bed_entrances.get(door) == id:
			bed_entrances.erase(door)
		if indoor_interactions.has(id):
			bed_entrances.erase(rules.grid.world_to_cell(indoor_interactions[id]))
			indoor_interactions.erase(id)
		for cell: Vector2i in PlacementRules.floor_cells(
			definition, facility.origin, facility.facing
		):
			if rules.grid.floor_owners.get(cell) == id:
				rules.grid.floor_owners.erase(cell)
		if definition.walkable_floor.has_area():
			for cell: Vector2i in PlacementRules.door_cells(
				definition, facility.origin, facility.facing
			):
				rules.grid.shelter_doors[cell].erase(id)
				if rules.grid.shelter_doors[cell].is_empty():
					rules.grid.shelter_doors.erase(cell)
		facilities.erase(id)
		_set_geometry(facility, definition, false)
		_set_ruins(area, false)
		removed.emit(facility)
	return result


func damage(id: StringName, amount: float) -> OperationResult:
	if not is_finite(amount) or amount <= 0.0:
		return OperationResult.failure(&"invalid_damage")
	var facility: BuildingState = facilities.get(id)
	if facility == null:
		return OperationResult.failure(&"unknown_facility")
	if facility.health <= 0.0:
		return OperationResult.success()
	facility.health = maxf(0.0, facility.health - amount)
	if facility.health == 0.0:
		contents.stop(facility)
		var definition: BuildingDefinition = _registry.get_definition(facility.definition_id)
		var area := PlacementRules.footprint(definition, facility.origin, facility.facing)
		_set_geometry(facility, definition, false)
		var door := PlacementRules.entrance(area, facility.facing, definition)
		if bed_entrances.get(door) == id:
			bed_entrances.erase(door)
		if indoor_interactions.has(id):
			bed_entrances.erase(rules.grid.world_to_cell(indoor_interactions[id]))
			indoor_interactions.erase(id)
		_set_ruins(area, true)
		rules.world.entities.get_entity(id).display_name = definition.resource_name + "残骸"
		destroyed.emit(facility)
	return OperationResult.success([id])


func evaluate(
	id: StringName, cell: Vector2i, facing: int, player_position: Vector2
) -> OperationResult:
	var definition := _registry.get_definition(id) as BuildingDefinition
	if definition == null:
		return OperationResult.failure(&"unknown_building")
	if definition.required_plan != &"" and not knows_plan.call(definition.required_plan):
		return OperationResult.failure(&"missing_blueprint")
	var grid := rules.grid
	var player_cell := grid.world_to_cell(player_position)
	if cell.distance_squared_to(player_cell) > 9 and not definition.walkable_floor.has_area():
		return OperationResult.failure(&"out_of_reach")
	var area := PlacementRules.footprint(definition, cell, facing)
	var closest := player_position.clamp(
		Vector2(area.position * WorldGrid.CELL_SIZE), Vector2(area.end * WorldGrid.CELL_SIZE)
	)
	if closest.distance_squared_to(player_position) > 9 * WorldGrid.CELL_SIZE * WorldGrid.CELL_SIZE:
		return OperationResult.failure(&"out_of_reach")
	if closest.distance_squared_to(player_position) < _player_radius * _player_radius:
		return OperationResult.failure(&"player_space")
	return rules.evaluate(definition, cell, facing, player_cell)


func start(
	id: StringName, cell: Vector2i, facing: int, player_position: Vector2
) -> OperationResult:
	var result := evaluate(id, cell, facing, player_position)
	if not result.ok:
		return result
	var definition: BuildingDefinition = _registry.get_definition(id)
	var action := PersonalActionState.new(
		&"build", &"player_1", &"", definition.duration_game_minutes
	)
	action.target_instance_id = StringName("facility_" + String(action.action_id))
	action.parameters = {"definition": String(id), "x": cell.x, "y": cell.y, "facing": facing}
	var lines := _inventory.material_lines(action.action_id, definition.materials)
	if lines.is_empty():
		return OperationResult.failure(&"insufficient_items")
	return _locks.start(action, lines)


func finish(action: PersonalActionState, player_position: Vector2) -> OperationResult:
	var owned := _locks.get_action(action.action_id)
	if (owned != null and owned.settled) or facilities.has(action.target_instance_id):
		return OperationResult.success()
	var data := action.parameters
	var definition: BuildingDefinition = _registry.get_definition(StringName(data.definition))
	var cell := Vector2i(data.x, data.y)
	var result := evaluate(definition.definition_id, cell, data.facing, player_position)
	if not result.ok:
		return result
	var area := PlacementRules.footprint(definition, cell, int(data.facing))
	var entity := WorldEntityState.new()
	entity.instance_id = action.target_instance_id
	entity.kind = &"facility"
	entity.display_name = definition.resource_name
	entity.position = rules.grid.cell_to_world(
		PlacementRules.entrance(area, data.facing, definition)
	)
	result = rules.world.entities.register(entity)
	if not result.ok:
		return result
	var kiln: KilnState
	var trap: FishTrapState
	var snare: SnareState
	var smoker: SmokerState
	if definition.storage_slots > 0:
		var chest := InventoryState.new()
		chest.container_id = entity.instance_id
		chest.slot_limit = definition.storage_slots
		chest.soft_weight_limit_kg = 0
		result = _inventory.register_inventory(chest)
	elif definition.definition_id == &"b_kiln":
		kiln = KilnState.new(entity.instance_id, _inventory, _locks)
		result = kiln.register_containers()
	elif definition.definition_id == &"b_smoker":
		smoker = SmokerState.new(entity.instance_id, _inventory, _locks)
		result = smoker.register_containers()
	elif definition.definition_id == &"b_snare":
		snare = SnareState.new(entity.instance_id, _inventory, _locks)
		result = snare.register_containers()
	elif definition.definition_id == &"b_fish_trap":
		trap = FishTrapState.new(entity.instance_id, _inventory, _locks)
		result = trap.register_output()
	if not result.ok:
		rules.world.entities.unregister(entity.instance_id)
		return result
	result = _locks.complete(action.action_id)
	if not result.ok:
		if definition.storage_slots > 0:
			_inventory.remove_empty_container(entity.instance_id)
		if kiln != null:
			_inventory.remove_empty_container(kiln.input_id)
			_inventory.remove_empty_container(kiln.output_id)
		if smoker != null:
			_inventory.remove_empty_container(smoker.input_id)
			_inventory.remove_empty_container(smoker.output_id)
		if snare != null:
			_inventory.remove_empty_container(snare.bait_id)
			_inventory.remove_empty_container(snare.output_id)
		if trap != null:
			_inventory.remove_empty_container(trap.output_id)
		rules.world.entities.unregister(entity.instance_id)
		return result
	var facility := BuildingState.new()
	facility.instance_id = entity.instance_id
	facility.definition_id = definition.definition_id
	facility.origin = cell
	facility.facing = data.facing
	facility.health = definition.max_health
	facility.kiln = kiln
	facility.fish_trap = trap
	facility.smoker = smoker
	facility.snare = snare
	if definition.definition_id == &"b_garden":
		facility.garden = GardenBed.new()
	elif definition.definition_id == &"b_rain_barrel":
		facility.barrel = RainBarrel.new()
	elif definition.definition_id == &"b_distiller":
		facility.distiller = DistillerState.new()
	install(facility, area)
	return result


func install(facility: BuildingState, area: Rect2i) -> void:
	facilities[facility.instance_id] = facility
	var definition: BuildingDefinition = _registry.get_definition(facility.definition_id)
	if facility.health > 0.0 and facility.definition_id in [&"b_lean_to", &"b_hut"]:
		bed_entrances[PlacementRules.entrance(area, facility.facing, definition)] = (
			facility.instance_id
		)
	if facility.health > 0.0 and facility.definition_id == &"b_hut":
		var bed := PlacementRules.bed_cell(definition, facility.origin, facility.facing)
		bed_entrances[bed] = facility.instance_id
		indoor_interactions[facility.instance_id] = rules.grid.cell_to_world(bed)
	_set_geometry(facility, definition, facility.health > 0.0)
	# Keep floor provenance after roof destruction so surviving furniture restores legally.
	for cell: Vector2i in PlacementRules.floor_cells(definition, facility.origin, facility.facing):
		rules.grid.floor_owners[cell] = facility.instance_id
	for cell: Vector2i in PlacementRules.door_cells(definition, facility.origin, facility.facing):
		if definition.walkable_floor.has_area():
			if not rules.grid.shelter_doors.has(cell):
				rules.grid.shelter_doors[cell] = []
			rules.grid.shelter_doors[cell].append(facility.instance_id)
	if facility.health <= 0.0:
		_set_ruins(area, true)
		rules.world.entities.get_entity(facility.instance_id).display_name = (
			definition.resource_name + "残骸"
		)
	placed.emit(facility)


func _set_geometry(facility: BuildingState, definition: BuildingDefinition, solid: bool) -> void:
	rules.navigation.set_cells(
		PlacementRules.solid_cells(definition, facility.origin, facility.facing), solid
	)


func bed_position(id: StringName) -> Vector2:
	return indoor_interactions.get(id, rules.world.entities.get_entity(id).position)


func bed_available(id: StringName, position: Vector2) -> bool:
	if facilities[id].definition_id == &"b_medical_cot" and bed_cover(id) == &"":
		return false
	return evaluate_reach(id, position).ok


func bed_cover(id: StringName, storm := false) -> StringName:
	var facility: BuildingState = facilities[id]
	if facility.health > 0.0 and rules.grid.fixed_floor_cover.has(facility.origin):
		return &"hut"
	if facility.definition_id == &"b_medical_cot":
		var host: StringName = rules.grid.floor_owners.get(facility.origin, &"")
		if host == &"":
			return &""
		facility = facilities[host]
	if facility.health <= 0.0:
		return &""
	return &"hut" if facility.definition_id == &"b_hut" else (&"" if storm else &"shelter")


func shelter_at(position: Vector2, storm := false) -> StringName:
	var cell := rules.grid.world_to_cell(position)
	if rules.grid.fixed_floor_cover.has(cell):
		return &"hut"
	var id: StringName = rules.grid.floor_owners.get(cell, bed_entrances.get(cell, &""))
	if id == &"":
		return &""
	return bed_cover(id, storm)


func _set_ruins(area: Rect2i, present: bool) -> void:
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			var cell := Vector2i(x, y)
			if present:
				rules.grid.ruins[cell] = true
			else:
				var still_ruined := false
				for other: BuildingState in facilities.values():
					var definition: BuildingDefinition = _registry.get_definition(
						other.definition_id
					)
					if (
						other.health <= 0
						and (
							PlacementRules
							. footprint(definition, other.origin, other.facing)
							. has_point(cell)
						)
					):
						still_ruined = true
						break
				if not still_ruined:
					rules.grid.ruins.erase(cell)
