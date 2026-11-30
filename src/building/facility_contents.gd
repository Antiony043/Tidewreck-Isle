class_name FacilityContents
extends RefCounted

signal changed(facility: BuildingState)

var _registry: DefinitionRegistry
var _inventory: InventoryService
var _locks: ReservationService


func _init(
	registry: DefinitionRegistry, inventory: InventoryService, locks: ReservationService
) -> void:
	_registry = registry
	_inventory = inventory
	_locks = locks


func inventory_ids(facility: BuildingState) -> Array[StringName]:
	var ids: Array[StringName] = []
	var definition: BuildingDefinition = _registry.get_definition(facility.definition_id)
	if definition.storage_slots > 0:
		ids.append(facility.instance_id)
	if facility.kiln != null:
		ids.append_array([facility.kiln.input_id, facility.kiln.output_id])
	if facility.smoker != null:
		ids.append_array([facility.smoker.input_id, facility.smoker.output_id])
	if facility.fish_trap != null:
		ids.append(facility.fish_trap.output_id)
	if facility.snare != null:
		ids.append_array([facility.snare.bait_id, facility.snare.output_id])
	return ids


func is_empty(facility: BuildingState) -> bool:
	if is_working(facility) or facility.fuel_minutes > 0.0 or facility.hut_water_l > 0.0:
		return false
	for id: StringName in inventory_ids(facility):
		if not _inventory.get_inventory(id).stacks.is_empty():
			return false
	if facility.garden != null:
		for plot: int in 4:
			if facility.garden.stage(plot) != GardenBed.Stage.EMPTY:
				return false
	return (
		(
			facility.barrel == null
			or (facility.barrel.water_l == 0.0 and not facility.barrel.salt_ready)
		)
		and (
			facility.distiller == null
			or (
				facility.distiller.input_l == 0.0
				and facility.distiller.output_l == 0.0
				and facility.distiller.fuel == 0
			)
		)
		and (facility.fish_trap == null or facility.fish_trap.bait == 0)
	)


func stop(facility: BuildingState) -> OperationResult:
	if facility.kiln != null:
		var result := facility.kiln.cancel()
		if not result.ok:
			return result
	if facility.smoker != null:
		while not facility.smoker.queue.is_empty():
			var result := facility.smoker.cancel(0)
			if not result.ok:
				return result
	if facility.distiller != null:
		facility.distiller.stop()
	if facility.fish_trap != null:
		facility.fish_trap.stop()
	if facility.snare != null:
		facility.snare.stop()
	facility.lit = false
	changed.emit(facility)
	return OperationResult.success([facility.instance_id])


func items(facility: BuildingState) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for id: StringName in inventory_ids(facility):
		for stack: ItemStack in _inventory.get_inventory(id).stacks:
			var row := _item(
				&"inventory",
				stack.definition_id,
				stack.quantity,
				_inventory.available_quantity(id, stack.instance_id)
			)
			row.source = id
			row.instance = stack.instance_id
			rows.append(row)
	var lamp := facility.definition_id == &"b_lamp_post"
	var fuel_unit := 360.0 if lamp else 60.0
	var whole_fuel := floori((facility.fuel_minutes + 0.000000001) / fuel_unit)
	if whole_fuel > 0:
		rows.append(
			_item(
				&"lamp_fuel" if lamp else &"firewood",
				&"charcoal" if lamp else &"wood",
				whole_fuel,
				0 if facility.lit else whole_fuel
			)
		)
	if facility.distiller != null and facility.distiller.fuel > 0:
		var fuel := facility.distiller.fuel
		rows.append(
			_item(&"charcoal", &"charcoal", fuel, fuel - int(facility.distiller.remaining > 0.0))
		)
	if facility.fish_trap != null and facility.fish_trap.bait > 0:
		var bait := facility.fish_trap.bait
		rows.append(_item(&"bait", &"bait", bait, bait - int(facility.fish_trap.running)))
	if facility.barrel != null and facility.barrel.salt_ready:
		rows.append(_item(&"salt", &"salt", 4, 4, true))
	if facility.garden != null:
		for plot: int in 4:
			var stage := facility.garden.stage(plot)
			if stage not in [GardenBed.Stage.RIPE, GardenBed.Stage.ROTTEN]:
				continue
			var ripe := stage == GardenBed.Stage.RIPE
			var quantity := 4 if ripe else 2
			var row := _item(
				&"crop", &"root_crop" if ripe else &"spoiled_food", quantity, quantity, true
			)
			row.instance = StringName(str(plot))
			rows.append(row)
	return rows


func recover(
	facility: BuildingState,
	kind: StringName,
	source: StringName,
	instance: StringName,
	quantity: int
) -> OperationResult:
	if quantity <= 0:
		return OperationResult.failure(&"invalid_quantity")
	var selected: Dictionary = {}
	for row: Dictionary in items(facility):
		if row.kind == kind and row.source == source and row.instance == instance:
			selected = row
			break
	if selected.is_empty():
		return OperationResult.failure(&"unknown_instance")
	if quantity > int(selected.quantity) or (selected.batch and quantity != int(selected.quantity)):
		return OperationResult.failure(&"invalid_quantity")
	if quantity > int(selected.available):
		return OperationResult.failure(&"reserved_items")
	var result: OperationResult
	match kind:
		&"inventory":
			result = _inventory.transfer(source, &"pack", instance, quantity)
		&"charcoal":
			result = facility.distiller.take_fuel(quantity, _inventory)
		&"salt":
			result = facility.barrel.collect_salt(_inventory)
		&"crop":
			result = facility.garden.tend(String(instance).to_int(), _inventory, _locks)
		_:
			var stack := ItemStack.new()
			stack.instance_id = _inventory._new_instance_id()
			stack.definition_id = selected.definition
			stack.quantity = quantity
			result = _inventory.add(&"pack", stack)
			if result.ok:
				if kind == &"firewood":
					facility.fuel_minutes = maxf(0.0, facility.fuel_minutes - quantity * 60.0)
				elif kind == &"lamp_fuel":
					facility.fuel_minutes = maxf(0.0, facility.fuel_minutes - quantity * 360.0)
				else:
					facility.fish_trap.bait -= quantity
	if result.ok:
		changed.emit(facility)
	return result


func liquids(facility: BuildingState) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if facility.hut_water_l > 0:
		rows.append({"kind": &"hut", "definition": &"clean_water", "volume": facility.hut_water_l})
	if facility.barrel != null and facility.barrel.water_l > 0.0:
		rows.append(
			{
				"kind": &"barrel",
				"definition": &"sea_water" if facility.barrel.salt_mode else &"clean_water",
				"volume": facility.barrel.water_l
			}
		)
	if facility.distiller != null:
		if facility.distiller.input_l > 0.0:
			rows.append(
				{"kind": &"input", "definition": &"sea_water", "volume": facility.distiller.input_l}
			)
		if facility.distiller.output_l > 0.0:
			rows.append(
				{
					"kind": &"output",
					"definition": &"clean_water",
					"volume": facility.distiller.output_l
				}
			)
	return rows


func draw(
	facility: BuildingState, kind: StringName, vessel: StringName, volume: float
) -> OperationResult:
	var liquid_service := LiquidService.new(_inventory)
	var result := OperationResult.failure(&"unknown_liquid_source")
	match kind:
		&"hut":
			if _inventory.get_item(&"pack", vessel) == null:
				return OperationResult.failure(&"unknown_instance")
			if facility.hut_water_l < volume:
				return OperationResult.failure(&"insufficient_liquid")
			result = liquid_service.fill(vessel, &"clean_water", volume)
			if result.ok:
				facility.hut_water_l -= volume
		&"barrel":
			if facility.barrel != null:
				result = facility.barrel.draw(vessel, volume, _inventory, liquid_service)
		&"input":
			if facility.distiller != null:
				result = facility.distiller.take_input(vessel, volume, _inventory, liquid_service)
		&"output":
			if facility.distiller != null:
				result = facility.distiller.draw(vessel, volume, _inventory, liquid_service)
	if result.ok:
		changed.emit(facility)
	return result


func discard_remainders(facility: BuildingState, confirmed: bool) -> OperationResult:
	if not confirmed:
		return OperationResult.failure(&"confirmation_required")
	if is_working(facility):
		return OperationResult.failure(&"production_running")
	if not items(facility).is_empty():
		return OperationResult.failure(&"recover_items_first")
	if is_empty(facility):
		return OperationResult.failure(&"nothing_to_discard")
	facility.fuel_minutes = 0.0
	facility.hut_water_l = 0.0
	if facility.barrel != null:
		facility.barrel.water_l = 0.0
		facility.barrel.sunny_minutes = 0.0
	if facility.distiller != null:
		facility.distiller.input_l = 0.0
		facility.distiller.output_l = 0.0
		facility.distiller.remaining = 0.0
	if facility.garden != null:
		for plot: int in 4:
			if facility.garden.stage(plot) != GardenBed.Stage.EMPTY:
				facility.garden.age[plot] = -1.0
				facility.garden.watered[plot] = 0
				facility.garden.stage_changed.emit(plot, GardenBed.Stage.EMPTY)
	changed.emit(facility)
	return OperationResult.success([facility.instance_id])


func is_working(facility: BuildingState) -> bool:
	return (
		facility.lit
		or (facility.kiln != null and facility.kiln.action_id != &"")
		or (facility.smoker != null and not facility.smoker.queue.is_empty())
		or (
			facility.distiller != null
			and (facility.distiller.running or facility.distiller.remaining > 0.0)
		)
		or (facility.fish_trap != null and facility.fish_trap.running)
		or (facility.snare != null and (facility.snare.running or facility.snare.action_id != &""))
	)


func _item(
	kind: StringName, definition: StringName, quantity: int, available: int, batch := false
) -> Dictionary:
	return {
		"kind": kind,
		"source": &"",
		"instance": &"",
		"definition": definition,
		"quantity": quantity,
		"available": available,
		"batch": batch
	}


func store_hut_water(facility: BuildingState, vessel: StringName, volume: float) -> OperationResult:
	if facility.definition_id != &"b_hut" or facility.health <= 0:
		return OperationResult.failure(&"facility_ruined")
	if not is_finite(volume) or volume <= 0 or fmod(volume, 0.25) != 0:
		return OperationResult.failure(&"invalid_volume")
	if facility.hut_water_l + volume > 20.0:
		return OperationResult.failure(&"no_capacity")
	var action := PersonalActionState.new(&"transfer_water", &"player_1", vessel)
	var lines: Array[Dictionary] = [
		{
			"source_container_id": "pack",
			"material_instance_id": String(vessel),
			"action_id": String(action.action_id),
			"quantity": 1,
			"liquid_definition_id": "clean_water",
			"volume_l": volume
		}
	]
	var result := _locks.start(action, lines)
	if result.ok:
		result = _locks.complete(action.action_id)
		if result.ok:
			facility.hut_water_l += volume
			changed.emit(facility)
		else:
			_locks.release_unsettled(action.action_id)
	return result
