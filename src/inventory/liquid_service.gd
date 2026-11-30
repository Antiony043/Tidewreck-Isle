class_name LiquidService
extends RefCounted

const SIP_L := 0.25
var _inventory: InventoryService


func _init(inventory: InventoryService) -> void:
	_inventory = inventory


## External sources supply water; the receiving vessel and carrier must both have room.
func fill(id: StringName, liquid: StringName, litres: float) -> OperationResult:
	var target := _inventory._owned_item(id)
	if target == null:
		return OperationResult.failure(&"unknown_instance")
	var result := _accept(target, liquid, litres, true)
	if result.ok:
		target.liquid_definition_id = liquid
		target.liquid_volume_l += litres
	return result


func transfer(source_id: StringName, target_id: StringName, litres: float) -> OperationResult:
	if source_id == target_id:
		return OperationResult.failure(&"self_transfer")
	var source := _inventory._owned_item(source_id)
	return _pour(source, target_id, litres, source.liquid_definition_id if source != null else &"")


## P5 owns fuel, fire and elapsed time. This transaction settles the liquid portion.
func boil(pot_id: StringName, target_id: StringName) -> OperationResult:
	var pot := _inventory._owned_item(pot_id)
	if pot == null or pot.definition_id != &"clay_pot" or pot.liquid_definition_id != &"raw_water":
		return OperationResult.failure(&"requires_raw_water_pot")
	if pot_id != target_id:
		return _pour(pot, target_id, 1.0, &"clean_water")
	if _locked(pot):
		return OperationResult.failure(&"reserved_items")
	if pot.liquid_volume_l != 1.0:
		return OperationResult.failure(&"requires_exact_litre")
	if not _inventory._registry.get_definition(&"clean_water") is LiquidDefinition:
		return OperationResult.failure(&"unknown_definition")
	pot.liquid_definition_id = &"clean_water"
	return OperationResult.success([pot_id])


func can_drink(id: StringName, confirm_raw: bool = false) -> OperationResult:
	var vessel := _inventory._owned_item(id)
	if vessel == null or vessel.liquid_volume_l < SIP_L:
		return OperationResult.failure(&"insufficient_liquid")
	if _locked(vessel):
		return OperationResult.failure(&"reserved_items")
	if vessel.liquid_definition_id == &"raw_water":
		if not confirm_raw:
			return OperationResult.failure(&"confirm_raw_water")
	elif vessel.liquid_definition_id != &"clean_water":
		return OperationResult.failure(&"undrinkable")
	return OperationResult.success([id])


func drink(id: StringName, confirm_raw: bool = false) -> OperationResult:
	var result := can_drink(id, confirm_raw)
	if result.ok:
		_inventory._owned_item(id).draw_liquid(SIP_L)
	return result


func empty(id: StringName, confirmed: bool) -> OperationResult:
	if not confirmed:
		return OperationResult.failure(&"confirmation_required")
	var vessel := _inventory._owned_item(id)
	if vessel == null or vessel.liquid_volume_l == 0.0:
		return OperationResult.failure(&"insufficient_liquid")
	if _locked(vessel):
		return OperationResult.failure(&"reserved_items")
	vessel.draw_liquid(vessel.liquid_volume_l)
	return OperationResult.success([id])


func _pour(
	source: ItemStack, target_id: StringName, litres: float, liquid: StringName
) -> OperationResult:
	var target := _inventory._owned_item(target_id)
	if source == null or target == null:
		return OperationResult.failure(&"unknown_instance")
	if _locked(source):
		return OperationResult.failure(&"reserved_items")
	if source.liquid_volume_l < litres:
		return OperationResult.failure(&"insufficient_liquid")
	var changes_carrier := (
		_inventory._owner_of(source.instance_id) != _inventory._owner_of(target_id)
	)
	var result := _accept(target, liquid, litres, changes_carrier)
	if result.ok:
		source.draw_liquid(litres)
		target.liquid_definition_id = liquid
		target.liquid_volume_l += litres
		result.changed_ids.append(source.instance_id)
	return result


func _accept(
	target: ItemStack, liquid: StringName, litres: float, gains_weight: bool
) -> OperationResult:
	if not is_finite(litres) or litres <= 0.0 or fmod(litres, SIP_L) != 0.0:
		return OperationResult.failure(&"invalid_volume")
	if not _inventory._registry.get_definition(liquid) is LiquidDefinition:
		return OperationResult.failure(&"unknown_definition")
	if _locked(target):
		return OperationResult.failure(&"reserved_items")
	if target.liquid_volume_l > 0.0 and target.liquid_definition_id != liquid:
		return OperationResult.failure(&"mixed_liquids")
	var definition: ItemDefinition = _inventory._registry.get_definition(target.definition_id)
	var owner := _inventory._owner_of(target.instance_id)
	if (
		target.liquid_volume_l + litres > definition.liquid_capacity_l
		or (gains_weight and not owner.can_gain_weight(_inventory._registry, litres))
	):
		return OperationResult.failure(&"no_capacity")
	return OperationResult.success([target.instance_id])


func _locked(stack: ItemStack) -> bool:
	var owner := _inventory._owner_of(stack.instance_id)
	return _inventory.available_quantity(owner.container_id, stack.instance_id) == 0
