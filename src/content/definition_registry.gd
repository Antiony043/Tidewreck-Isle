class_name DefinitionRegistry
extends RefCounted

var _definitions: Dictionary[StringName, Resource] = {}


func register(definition: Resource) -> OperationResult:
	return _register_batch([definition])


## Validate against the complete batch before publishing any of its definitions.
func load_catalog(catalog: ContentCatalog) -> OperationResult:
	if catalog == null:
		return OperationResult.failure(&"invalid_catalog")
	return _register_batch(catalog.definitions)


func get_definition(id: StringName) -> Resource:
	return _definitions.get(id)


func _register_batch(definitions: Array[Resource]) -> OperationResult:
	var candidate: Dictionary[StringName, Resource] = _definitions.duplicate()
	var changed_ids: Array[StringName] = []
	for resource: Resource in definitions:
		if not _is_supported(resource):
			return OperationResult.failure(&"invalid_definition")
		var definition := resource as Definition
		if String(definition.definition_id).strip_edges().is_empty():
			return OperationResult.failure(&"invalid_definition_id")
		if candidate.has(definition.definition_id):
			return OperationResult.failure(&"duplicate_definition")
		candidate[definition.definition_id] = definition
		changed_ids.append(definition.definition_id)
	for definition: Resource in definitions:
		var result: OperationResult = _validate_definition(definition, candidate)
		if not result.ok:
			return result
	_definitions = candidate
	return OperationResult.success(changed_ids)


func _is_supported(definition: Resource) -> bool:
	return (
		definition is ItemDefinition
		or definition is LiquidDefinition
		or definition is RecipeDefinition
		or definition is BuildingDefinition
		or definition is EnemyDefinition
		or definition is QuestDefinition
	)


func _validate_definition(
	definition: Resource, candidate: Dictionary[StringName, Resource]
) -> OperationResult:
	if definition is ItemDefinition:
		return _validate_item(definition)
	if definition is RecipeDefinition:
		return _validate_recipe(definition, candidate)
	if definition is BuildingDefinition:
		return _validate_building(definition, candidate)
	if definition is EnemyDefinition:
		return _validate_enemy(definition, candidate)
	if definition is QuestDefinition:
		return _validate_quest(definition, candidate)
	return OperationResult.success()


func _validate_item(item: ItemDefinition) -> OperationResult:
	var equipment_error: StringName = &""
	if item.equipment_slot not in [&"", &"body", &"outer", &"pack", &"light"]:
		equipment_error = &"invalid_equipment_slot"
	elif (
		not is_finite(item.armor)
		or item.armor < 0.0
		or item.armor > 0.4
		or (
			item.armor > 0.0
			and (item.equipment_slot not in [&"body", &"outer"] or item.max_durability <= 0.0)
		)
	):
		equipment_error = &"invalid_armor"
	if equipment_error != &"":
		return OperationResult.failure(equipment_error)
	if not is_finite(item.unit_weight) or item.unit_weight < 0.0:
		return OperationResult.failure(&"invalid_weight")
	if item.stack_limit <= 0 or item.stack_limit > 9007199254740991:
		return OperationResult.failure(&"invalid_stack_limit")
	for value: float in [
		item.max_durability,
		item.shelf_life_game_minutes,
		item.liquid_capacity_l,
		item.melee_windup_seconds,
		item.melee_recovery_seconds
	]:
		if not is_finite(value) or value < 0.0:
			return OperationResult.failure(&"invalid_item_property")
	if (item.liquid_capacity_l > 0.0 or item.equipment_slot != &"") and item.stack_limit != 1:
		return OperationResult.failure(&"invalid_stack_limit")
	return OperationResult.success()


func _validate_enemy(
	enemy: EnemyDefinition, candidate: Dictionary[StringName, Resource]
) -> OperationResult:
	if not _is_positive_finite(enemy.max_health):
		return OperationResult.failure(&"invalid_health")
	return _validate_item_quantities(enemy.drops, candidate)


func _validate_quest(
	quest: QuestDefinition, candidate: Dictionary[StringName, Resource]
) -> OperationResult:
	for id: StringName in quest.prerequisite_ids:
		if not candidate.has(id):
			return OperationResult.failure(&"unknown_definition")
		if not candidate[id] is QuestDefinition:
			return OperationResult.failure(&"invalid_reference_type")
	return OperationResult.success()


func _validate_recipe(
	recipe: RecipeDefinition, candidate: Dictionary[StringName, Resource]
) -> OperationResult:
	if not _is_positive_finite(recipe.duration_game_minutes):
		return OperationResult.failure(&"invalid_duration")
	if recipe.output_quantity <= 0:
		return OperationResult.failure(&"invalid_quantity")
	var output_error: StringName = &""
	if recipe.restores_durability:
		if (
			recipe.output_definition_id != &""
			or recipe.output_quantity != 1
			or recipe.output_volume_l != 0.0
		):
			output_error = &"invalid_repair_output"
	elif not candidate.has(recipe.output_definition_id):
		output_error = &"unknown_definition"
	else:
		var output: Resource = candidate[recipe.output_definition_id]
		var valid_type := output is ItemDefinition
		if recipe.output_volume_l != 0.0:
			if (
				not _is_positive_finite(recipe.output_volume_l)
				or fmod(recipe.output_volume_l, 0.25) != 0
			):
				return OperationResult.failure(&"invalid_volume")
			valid_type = output is LiquidDefinition
		if not valid_type:
			output_error = &"invalid_reference_type"
	if output_error != &"":
		return OperationResult.failure(output_error)
	return _validate_item_quantities(recipe.materials, candidate)


func _validate_building(
	building: BuildingDefinition, candidate: Dictionary[StringName, Resource]
) -> OperationResult:
	if building.footprint.x <= 0 or building.footprint.y <= 0:
		return OperationResult.failure(&"invalid_footprint")
	var floor_area := building.walkable_floor
	if (
		floor_area.size.x < 0
		or floor_area.size.y < 0
		or (
			floor_area.has_area()
			and (
				not Rect2i(Vector2i.ZERO, building.footprint).encloses(floor_area)
				or building.roof_texture == null
			)
		)
	):
		return OperationResult.failure(&"invalid_floor")
	var invalid_door := (
		building.door_offset != Vector2i(-1, -1)
		and (
			building.door_offset.x < 0
			or building.door_offset.x >= building.footprint.x
			or building.door_offset.y != building.footprint.y
		)
	)
	for cell: Vector2i in building.doorway:
		invalid_door = (
			invalid_door
			or not Rect2i(Vector2i.ZERO, building.footprint).has_point(cell)
			or building.walkable_floor.has_point(cell)
			or building.doorway.count(cell) != 1
		)
	if invalid_door:
		return OperationResult.failure(&"invalid_doorway")
	if not _is_positive_finite(building.max_health):
		return OperationResult.failure(&"invalid_health")
	if not _is_positive_finite(building.duration_game_minutes):
		return OperationResult.failure(&"invalid_duration")
	return _validate_item_quantities(building.materials, candidate)


func _validate_item_quantities(
	quantities: Dictionary[StringName, int], candidate: Dictionary[StringName, Resource]
) -> OperationResult:
	for id: StringName in quantities:
		if quantities[id] <= 0:
			return OperationResult.failure(&"invalid_quantity")
		if not candidate.has(id):
			return OperationResult.failure(&"unknown_definition")
		if not candidate[id] is ItemDefinition:
			return OperationResult.failure(&"invalid_reference_type")
	return OperationResult.success()


func _is_positive_finite(value: float) -> bool:
	return is_finite(value) and value > 0.0
