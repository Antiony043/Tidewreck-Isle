class_name PortableLights
extends RefCounted

signal changed

const CAPACITY := {&"torch": 120.0, &"lantern": 360.0}
const INITIAL := {&"torch": 120.0, &"lantern": 0.0}
const RADIUS := {&"torch": 12.0, &"lantern": 10.0}
var lit := false
var _fuel: Dictionary[StringName, float] = {}
var _carried: StringName = &""
var _inventory: InventoryService
var _equipment: EquipmentService


func _init(inventory: InventoryService, equipment: EquipmentService) -> void:
	_inventory = inventory
	_equipment = equipment


func current_item() -> ItemStack:
	var item := _equipment.equipped_item(&"light")
	return item if item != null and CAPACITY.has(item.definition_id) else null


func fuel(id: StringName) -> float:
	var item := _inventory._owned_item(id)
	return (
		_fuel.get(id, INITIAL[item.definition_id])
		if item != null and INITIAL.has(item.definition_id)
		else 0.0
	)


func equipment_changed() -> void:
	var id: StringName = _equipment._slots[&"light"]
	if id != _carried:
		_carried = id
		lit = false
		changed.emit()


func charcoal_count() -> int:
	var amount := 0
	for item: ItemStack in _inventory.get_inventory(&"pack").stacks:
		if item.definition_id == &"charcoal":
			amount += _inventory.available_quantity(&"pack", item.instance_id)
	return amount


## Called only after a fresh crafting settlement consumed its charcoal.
func initialize_lantern(id: StringName) -> void:
	_fuel[id] = CAPACITY[&"lantern"]


func toggle(exposed_storm := false) -> OperationResult:
	equipment_changed()
	var item := current_item()
	if item == null:
		return OperationResult.failure(&"no_portable_light")
	if lit:
		lit = false
		changed.emit()
		return OperationResult.success([item.instance_id])
	var denied: StringName = &""
	if exposed_storm:
		denied = &"exposed_storm"
	elif _inventory.available_quantity(&"pack", item.instance_id) != 1:
		denied = &"reserved_items"
	elif item.definition_id == &"torch" and fuel(item.instance_id) <= 0.0:
		denied = &"spent_torch"
	if denied != &"":
		return OperationResult.failure(denied)
	var ids: Array[StringName] = [item.instance_id]
	if fuel(item.instance_id) <= 0.0:
		var coal: ItemStack
		for stack: ItemStack in _inventory.get_inventory(&"pack").stacks:
			if (
				stack.definition_id == &"charcoal"
				and _inventory.available_quantity(&"pack", stack.instance_id) > 0
			):
				coal = stack
				break
		if coal == null:
			return OperationResult.failure(&"needs_charcoal")
		var result := _inventory.remove(&"pack", coal.instance_id, 1)
		if not result.ok:
			return result
		ids.append_array(result.changed_ids)
		_fuel[item.instance_id] = CAPACITY[&"lantern"]
	lit = true
	changed.emit()
	return OperationResult.success(ids)


func advance(minutes: float, exposed_storm: bool) -> void:
	equipment_changed()
	if not lit:
		return
	var item := current_item()
	_fuel[item.instance_id] = maxf(0.0, fuel(item.instance_id) - minutes)
	if exposed_storm or _fuel[item.instance_id] <= 0.000000001:
		if _fuel[item.instance_id] <= 0.000000001:
			_fuel[item.instance_id] = 0.0
		lit = false
		changed.emit()


func to_snapshot() -> Dictionary:
	var records := {}
	for state: InventoryState in _inventory._inventories.values():
		for item: ItemStack in state.stacks:
			if INITIAL.has(item.definition_id):
				records[String(item.instance_id)] = _fuel.get(
					item.instance_id, INITIAL[item.definition_id]
				)
	return {"lit": lit and _carried == _equipment._slots[&"light"], "fuel": records}


func restore(data: Variant) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_portable_lights")
	if not data is Dictionary or not data.get("lit") is bool or not data.get("fuel") is Dictionary:
		return invalid
	var capacities := {}
	for state: InventoryState in _inventory._inventories.values():
		for item: ItemStack in state.stacks:
			if CAPACITY.has(item.definition_id):
				capacities[String(item.instance_id)] = CAPACITY[item.definition_id]
	if data.fuel.size() != capacities.size():
		return invalid
	var decoded: Dictionary[StringName, float] = {}
	for id: Variant in data.fuel:
		var value: Variant = data.fuel[id]
		if (
			not id is String
			or not capacities.has(id)
			or not ItemStack.finite_number(value)
			or value < 0.0
			or value > capacities[id]
		):
			return invalid
		decoded[StringName(id)] = float(value)
	var carried := current_item()
	if data.lit and (carried == null or decoded.get(carried.instance_id, 0.0) <= 0.0):
		return invalid
	_fuel = decoded
	_carried = _equipment._slots[&"light"]
	lit = data.lit
	changed.emit()
	return OperationResult.success()
