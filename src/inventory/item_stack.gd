class_name ItemStack
extends RefCounted

var instance_id: StringName = &""
var definition_id: StringName = &""
var quantity: int = 1
var durability: float = 0.0
## -1 for nonperishable items; otherwise remaining game minutes in [0, shelf life].
var freshness_remaining_game_minutes: float = -1.0
var liquid_definition_id: StringName = &""
var liquid_volume_l: float = 0.0
## Historical definition IDs; they may outlive a catalog entry after food converts.
var origin_definition_ids: Array[StringName] = []


func to_snapshot() -> Dictionary:
	var origins: Array[String] = []
	for id: StringName in origin_definition_ids:
		origins.append(String(id))
	return {
		"instance_id": String(instance_id),
		"definition_id": String(definition_id),
		"quantity": quantity,
		"durability": durability,
		"freshness_remaining_game_minutes": freshness_remaining_game_minutes,
		"liquid_definition_id": String(liquid_definition_id),
		"liquid_volume_l": liquid_volume_l,
		"origin_definition_ids": origins
	}


## Caller must validate the complete snapshot before constructing runtime state.
static func from_snapshot(snapshot: Dictionary) -> ItemStack:
	var result := ItemStack.new()
	result.instance_id = StringName(snapshot.instance_id)
	result.definition_id = StringName(snapshot.definition_id)
	result.quantity = int(snapshot.quantity)
	result.durability = float(snapshot.durability)
	result.freshness_remaining_game_minutes = float(snapshot.freshness_remaining_game_minutes)
	result.liquid_definition_id = StringName(snapshot.liquid_definition_id)
	result.liquid_volume_l = float(snapshot.liquid_volume_l)
	for id: String in snapshot.origin_definition_ids:
		result.origin_definition_ids.append(StringName(id))
	return result


func copy() -> ItemStack:
	return from_snapshot(to_snapshot())


## The inventory owner validates the draw before settling the transaction.
func draw_liquid(litres: float) -> void:
	liquid_volume_l -= litres
	if liquid_volume_l == 0.0:
		liquid_definition_id = &""


func freshness_stage(registry: DefinitionRegistry) -> StringName:
	var definition: ItemDefinition = registry.get_definition(definition_id) as ItemDefinition
	if definition.shelf_life_game_minutes == 0.0:
		return &"stable"
	if freshness_remaining_game_minutes == 0.0:
		return &"expired"
	if freshness_remaining_game_minutes <= definition.shelf_life_game_minutes * 0.25:
		return &"stale"
	return &"fresh"


func can_merge(other: ItemStack, registry: DefinitionRegistry) -> bool:
	return (
		definition_id == other.definition_id
		and durability == other.durability
		and freshness_stage(registry) == other.freshness_stage(registry)
		and liquid_definition_id == other.liquid_definition_id
		and liquid_volume_l == other.liquid_volume_l
	)


## Preserve the earliest expiry and every source when compatible stacks merge.
func merge_metadata(other: ItemStack) -> void:
	freshness_remaining_game_minutes = minf(
		freshness_remaining_game_minutes, other.freshness_remaining_game_minutes
	)
	for id: StringName in other.origin_definition_ids:
		if id not in origin_definition_ids:
			origin_definition_ids.append(id)


static func validate_snapshot(
	snapshot: Dictionary, registry: DefinitionRegistry
) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_item_snapshot")
	if not valid_id(snapshot.get("instance_id")) or not valid_id(snapshot.get("definition_id")):
		return invalid
	var resource: Resource = registry.get_definition(StringName(snapshot.definition_id))
	if resource == null:
		return OperationResult.failure(&"unknown_definition")
	if not resource is ItemDefinition:
		return OperationResult.failure(&"invalid_reference_type")
	var definition := resource as ItemDefinition
	if not positive_integer(snapshot.get("quantity")) or snapshot.quantity > definition.stack_limit:
		return OperationResult.failure(&"invalid_quantity")
	if (
		not finite_number(snapshot.get("durability"))
		or snapshot.durability < 0.0
		or snapshot.durability > definition.max_durability
	):
		return invalid
	if not finite_number(snapshot.get("freshness_remaining_game_minutes")):
		return invalid
	var remaining: float = float(snapshot.freshness_remaining_game_minutes)
	if definition.shelf_life_game_minutes == 0.0:
		if remaining != -1.0:
			return invalid
	elif remaining < 0.0 or remaining > definition.shelf_life_game_minutes:
		return invalid
	var liquid_result: OperationResult = _validate_liquid(snapshot, definition, registry)
	if not liquid_result.ok:
		return liquid_result
	if not snapshot.get("origin_definition_ids") is Array:
		return invalid
	var seen: Dictionary = {}
	for id: Variant in snapshot.origin_definition_ids:
		if not valid_id(id) or seen.has(id):
			return invalid
		seen[id] = true
	return OperationResult.success()


static func _validate_liquid(
	snapshot: Dictionary, definition: ItemDefinition, registry: DefinitionRegistry
) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_liquid_state")
	if (
		not snapshot.get("liquid_definition_id") is String
		or not finite_number(snapshot.get("liquid_volume_l"))
	):
		return invalid
	var volume: float = float(snapshot.liquid_volume_l)
	if volume < 0.0 or volume > definition.liquid_capacity_l:
		return invalid
	if volume == 0.0:
		return OperationResult.success() if snapshot.liquid_definition_id == "" else invalid
	if not valid_id(snapshot.liquid_definition_id):
		return invalid
	var liquid: Resource = registry.get_definition(StringName(snapshot.liquid_definition_id))
	if liquid == null:
		return OperationResult.failure(&"unknown_definition")
	if not liquid is LiquidDefinition:
		return OperationResult.failure(&"invalid_reference_type")
	return OperationResult.success()


static func valid_id(value: Variant) -> bool:
	return value is String and not value.strip_edges().is_empty()


static func finite_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


static func positive_integer(value: Variant) -> bool:
	return (
		finite_number(value)
		and float(value) > 0.0
		and float(value) <= float(9007199254740991)
		and float(value) == floorf(float(value))
	)
