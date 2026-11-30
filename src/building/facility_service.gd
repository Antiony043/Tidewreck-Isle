class_name FacilityService
extends RefCounted

signal flame_changed(id: StringName, lit: bool)
const FUEL_EPSILON_MINUTES := 0.000000001
var lights: Dictionary[StringName, Vector2] = {}
var lamp_lures: Dictionary[StringName, Vector2] = {}
var _buildings: BuildingService
var _inventory: InventoryService
var _locks: ReservationService


func _init(
	buildings: BuildingService, inventory: InventoryService, locks: ReservationService
) -> void:
	_buildings = buildings
	_inventory = inventory
	_locks = locks
	buildings.placed.connect(_track_light)
	buildings.contents.changed.connect(_track_light)
	buildings.destroyed.connect(_forget_light)
	buildings.removed.connect(_forget_light)
	flame_changed.connect(_refresh_light)


func _track_light(facility: BuildingState) -> void:
	if facility.definition_id not in [&"b_firepit", &"b_signal_brazier", &"b_lamp_post"]:
		return
	if not facility.lit or facility.health <= 0.0:
		_forget_light(facility)
		return
	var definition: BuildingDefinition = _inventory._registry.get_definition(facility.definition_id)
	var area := PlacementRules.footprint(definition, facility.origin, facility.facing)
	lights[facility.instance_id] = (Vector2(area.position) + Vector2(area.size) * 0.5) * 16.0
	if facility.definition_id == &"b_lamp_post":
		lamp_lures[facility.instance_id] = (
			_buildings.rules.world.entities.get_entity(facility.instance_id).position
		)


func _forget_light(facility: BuildingState) -> void:
	lights.erase(facility.instance_id)
	lamp_lures.erase(facility.instance_id)


func _refresh_light(id: StringName, _lit: bool) -> void:
	_track_light(_buildings.facilities[id])


func set_carried_light(lit: bool, at: Vector2) -> void:
	if lit:
		lights[&"carried_light"] = at
	else:
		lights.erase(&"carried_light")


func tend_fire(fire: BuildingState, storm_minutes: float) -> OperationResult:
	if storm_minutes >= 10.0:
		return OperationResult.failure(&"exposed_storm")
	var costs: Dictionary[StringName, int] = {}
	if not fire.lit:
		costs[&"match"] = 1
	var needs_wood := fire.lit or fire.fuel_minutes <= FUEL_EPSILON_MINUTES
	if needs_wood:
		if fire.fuel_minutes + 60.0 > 600.0:
			return OperationResult.failure(&"fuel_full")
		costs[&"wood"] = 1
	var action := PersonalActionState.new(&"tend_fire", &"player_1", fire.instance_id, 0.0)
	var lines := _inventory.material_lines(action.action_id, costs)
	if lines.is_empty():
		return OperationResult.failure(&"missing_fuel")
	var result := _locks.start(action, lines)
	if result.ok:
		result = _locks.complete(action.action_id)
	if result.ok:
		_light(fire, needs_wood)
	return result


func start_drill(fire: BuildingState, raining: bool) -> OperationResult:
	if fire.lit:
		return OperationResult.failure(&"already_lit")
	if raining:
		return OperationResult.failure(&"wet_tinder")
	var action := PersonalActionState.new(&"tend_fire", &"player_1", fire.instance_id, 10.0)
	var lines: Array[Dictionary] = []
	if fire.fuel_minutes <= FUEL_EPSILON_MINUTES:
		var costs: Dictionary[StringName, int] = {&"wood": 1}
		lines = _inventory.material_lines(action.action_id, costs)
		if lines.is_empty():
			return OperationResult.failure(&"needs_firewood")
	for stack: ItemStack in _inventory.get_inventory(&"pack").stacks:
		if (
			stack.definition_id == &"drill"
			and stack.durability >= 1
			and _inventory.available_quantity(&"pack", stack.instance_id) > 0
		):
			lines.append(
				{
					"source_container_id": "pack",
					"material_instance_id": String(stack.instance_id),
					"action_id": String(action.action_id),
					"quantity": 1,
					"wear_tool": true
				}
			)
			return _locks.start(action, lines)
	return OperationResult.failure(&"needs_drill")


func finish_drill(action: PersonalActionState) -> OperationResult:
	var fire: BuildingState = _buildings.facilities.get(action.target_instance_id)
	if fire == null or fire.health <= 0 or fire.lit:
		return OperationResult.failure(&"fire_unavailable")
	var add_wood := fire.fuel_minutes <= FUEL_EPSILON_MINUTES
	if (
		add_wood
		and not action.reservations.any(
			func(line: Dictionary) -> bool: return line.get("expected_definition_id", "") == "wood"
		)
	):
		return OperationResult.failure(&"needs_firewood")
	var result := _locks.complete(action.action_id)
	if result.ok and result.changed_ids.has(action.action_id):
		_light(fire, add_wood)
	return result


func _light(fire: BuildingState, add_wood: bool) -> void:
	if fire.fuel_minutes <= FUEL_EPSILON_MINUTES:
		fire.fuel_minutes = 0.0
	if add_wood:
		fire.fuel_minutes += 60.0
	fire.lit = true
	flame_changed.emit(fire.instance_id, true)


func switch_lamp(lamp: BuildingState, storm_minutes: float) -> OperationResult:
	if lamp.definition_id != &"b_lamp_post" or lamp.health <= 0.0:
		return OperationResult.failure(&"facility_ruined")
	if lamp.lit:
		lamp.lit = false
		flame_changed.emit(lamp.instance_id, false)
		return OperationResult.success([lamp.instance_id])
	if storm_minutes >= 10.0:
		return OperationResult.failure(&"exposed_storm")
	if lamp.fuel_minutes <= FUEL_EPSILON_MINUTES:
		var action := PersonalActionState.new(&"tend_fire", &"player_1", lamp.instance_id)
		var costs: Dictionary[StringName, int] = {&"charcoal": 1}
		var lines := _inventory.material_lines(action.action_id, costs)
		if lines.is_empty():
			return OperationResult.failure(&"needs_charcoal")
		var result := _locks.start(action, lines)
		if result.ok:
			result = _locks.complete(action.action_id)
		if not result.ok:
			return result
		lamp.fuel_minutes = 360.0
	lamp.lit = true
	flame_changed.emit(lamp.instance_id, true)
	return OperationResult.success([lamp.instance_id])


func advance(
	elapsed: float,
	storm_at_start: float,
	cooking_fire: StringName = &"",
	environment: Dictionary = {}
) -> void:
	for fire: BuildingState in _buildings.facilities.values():
		if fire.kiln != null and fire.health > 0:
			fire.kiln.advance(elapsed)
		if fire.distiller != null and fire.health > 0:
			fire.distiller.advance(elapsed)
		if fire.garden != null and fire.health > 0:
			fire.garden.advance(elapsed, environment.get("rain", false))
		if fire.barrel != null and fire.health > 0:
			fire.barrel.advance(
				elapsed,
				(
					&"storm"
					if storm_at_start >= 0
					else (&"rain" if environment.get("rain", false) else &"clear")
				),
				environment.get("daylight", true)
			)
		if not fire.lit:
			continue
		var burn := elapsed if storm_at_start < 0.0 else clampf(10.0 - storm_at_start, 0.0, elapsed)
		if fire.instance_id != cooking_fire:
			fire.fuel_minutes = maxf(0.0, fire.fuel_minutes - burn)
		var exhausted := fire.fuel_minutes <= FUEL_EPSILON_MINUTES
		if exhausted:
			fire.fuel_minutes = 0.0
		if exhausted or (storm_at_start >= 0 and storm_at_start + elapsed >= 10.0):
			fire.lit = false
			flame_changed.emit(fire.instance_id, false)


func advance_smoking(elapsed: float) -> void:
	for facility: BuildingState in _buildings.facilities.values():
		if facility.smoker != null and facility.health > 0:
			facility.smoker.advance(elapsed)


func production_step_limit(limit: float) -> float:
	for facility: BuildingState in _buildings.facilities.values():
		if facility.smoker != null and facility.health > 0:
			limit = minf(limit, facility.smoker.next_event_minutes())
		if facility.snare != null and facility.health > 0:
			limit = minf(limit, facility.snare.next_event_minutes())
	return limit


func advance_snares(elapsed: float, start_minute: float) -> void:
	var snares: Array[BuildingState] = []
	for facility: BuildingState in _buildings.facilities.values():
		if facility.snare != null and facility.health > 0:
			snares.append(facility)
	var cursor := start_minute
	var until := start_minute + elapsed
	if elapsed == 0.0:
		for facility: BuildingState in snares:
			facility.snare.advance(
				0.0,
				cursor,
				_buildings.rules.world,
				_buildings.rules.grid.snare_region(facility.origin),
				cursor
			)
	while cursor < until:
		var step := minf(until - cursor, (floorf(cursor / 1440.0) + 1.0) * 1440.0 - cursor)
		for facility: BuildingState in snares:
			if facility.snare.action_id != &"":
				var left := _locks.remaining(facility.snare.action_id)
				if left > 0:
					step = minf(step, left)
		for facility: BuildingState in snares:
			facility.snare.advance(
				step,
				cursor,
				_buildings.rules.world,
				_buildings.rules.grid.snare_region(facility.origin),
				until
			)
		cursor += step


func advance_fishing(elapsed: float, start_minute: float) -> void:
	var traps: Array[BuildingState] = []
	for facility: BuildingState in _buildings.facilities.values():
		if facility.fish_trap != null and facility.health > 0:
			traps.append(facility)
	if traps.is_empty():
		return
	var until := start_minute + elapsed
	var cursor := start_minute
	while cursor < until:
		var step := minf(until - cursor, (floorf(cursor / 1440.0) + 1.0) * 1440.0 - cursor)
		for facility: BuildingState in traps:
			var region: StringName = _buildings.rules.grid.fishing_anchors[facility.origin]
			var trap := facility.fish_trap
			trap.advance(0.0, cursor, _buildings.rules.world, region, until)
			if trap.running and trap.bait > 0 and trap.catch_count() < 4 and trap.remaining > 0:
				step = minf(step, trap.remaining)
		for facility: BuildingState in traps:
			facility.fish_trap.advance(
				step,
				cursor,
				_buildings.rules.world,
				_buildings.rules.grid.fishing_anchors[facility.origin],
				until
			)
		cursor += step


func near_fire(position: Vector2) -> bool:
	for fire: BuildingState in _buildings.facilities.values():
		if (
			fire.lit
			and fire.definition_id in [&"b_firepit", &"b_signal_brazier"]
			and (
				position.distance_squared_to(_buildings.rules.grid.cell_to_world(fire.origin))
				<= 48.0 * 48.0
			)
		):
			return true
	return false
