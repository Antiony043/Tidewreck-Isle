class_name InventoryState
extends RefCounted

## Ignore accumulated binary rounding at decimal kilogram capacity boundaries.
const WEIGHT_EPSILON_KG: float = 0.000000001

var container_id: StringName = &""
var slot_limit: int = 24
## Zero means unlimited weight (boxes and ground bags).
var soft_weight_limit_kg: float = 24.0
var stacks: Array[ItemStack] = []


func total_weight_kg(registry: DefinitionRegistry) -> float:
	var total: float = 0.0
	for stack: ItemStack in stacks:
		var definition: ItemDefinition = (
			registry.get_definition(stack.definition_id) as ItemDefinition
		)
		total += definition.unit_weight * stack.quantity + stack.liquid_volume_l
	return total


func is_overburdened(registry: DefinitionRegistry) -> bool:
	return (
		soft_weight_limit_kg > 0.0
		and total_weight_kg(registry) > soft_weight_limit_kg + WEIGHT_EPSILON_KG
	)


func can_gain_weight(registry: DefinitionRegistry, gain_kg: float) -> bool:
	var weight := total_weight_kg(registry) + gain_kg
	return (
		is_finite(weight)
		and (
			soft_weight_limit_kg == 0.0 or weight <= soft_weight_limit_kg * 1.25 + WEIGHT_EPSILON_KG
		)
	)


func to_snapshot() -> Dictionary:
	var items: Array[Dictionary] = []
	for stack: ItemStack in stacks:
		items.append(stack.to_snapshot())
	return {
		"container_id": String(container_id),
		"slot_limit": slot_limit,
		"soft_weight_limit_kg": soft_weight_limit_kg,
		"stacks": items
	}


func restore(snapshot: Dictionary, registry: DefinitionRegistry) -> OperationResult:
	var result: OperationResult = validate_snapshot(snapshot, registry)
	if not result.ok:
		return result
	container_id = StringName(snapshot.container_id)
	slot_limit = int(snapshot.slot_limit)
	soft_weight_limit_kg = float(snapshot.soft_weight_limit_kg)
	stacks = []
	for item: Dictionary in snapshot.stacks:
		stacks.append(ItemStack.from_snapshot(item))
	return OperationResult.success([container_id])


func validate(registry: DefinitionRegistry) -> OperationResult:
	for stack: ItemStack in stacks:
		if stack == null:
			return OperationResult.failure(&"invalid_item_snapshot")
	return validate_snapshot(to_snapshot(), registry)


func copy() -> InventoryState:
	var result := InventoryState.new()
	result.container_id = container_id
	result.slot_limit = slot_limit
	result.soft_weight_limit_kg = soft_weight_limit_kg
	for stack: ItemStack in stacks:
		result.stacks.append(stack.copy())
	return result


## Existing overweight inventories are legal: acquisition limits apply in the service only.
static func validate_snapshot(
	snapshot: Dictionary, registry: DefinitionRegistry
) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_inventory_snapshot")
	if (
		not ItemStack.valid_id(snapshot.get("container_id"))
		or not ItemStack.positive_integer(snapshot.get("slot_limit"))
		or not ItemStack.finite_number(snapshot.get("soft_weight_limit_kg"))
		or snapshot.soft_weight_limit_kg < 0.0
		or not snapshot.get("stacks") is Array
	):
		return invalid
	if snapshot.stacks.size() > snapshot.slot_limit:
		return OperationResult.failure(&"no_capacity")
	var seen: Dictionary = {}
	var total_weight: float = 0.0
	for item: Variant in snapshot.stacks:
		if not item is Dictionary:
			return invalid
		var result: OperationResult = ItemStack.validate_snapshot(item, registry)
		if not result.ok:
			return result
		if seen.has(item.instance_id):
			return OperationResult.failure(&"duplicate_instance")
		seen[item.instance_id] = true
		var definition: ItemDefinition = registry.get_definition(StringName(item.definition_id))
		total_weight += definition.unit_weight * float(item.quantity) + float(item.liquid_volume_l)
	if not is_finite(total_weight):
		return invalid
	return OperationResult.success()
