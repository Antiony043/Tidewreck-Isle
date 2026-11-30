extends RefCounted


static func registry() -> DefinitionRegistry:
	var result := DefinitionRegistry.new()
	for spec: Array in [
		[&"wood", 0.5, 20, 0.0, 0.0, 0.0],
		[&"stone", 1.0, 20, 0.0, 0.0, 0.0],
		[&"food", 0.2, 10, 0.0, 100.0, 0.0],
		[&"knife", 0.4, 1, 80.0, 0.0, 0.0],
		[&"vessel", 0.3, 1, 0.0, 0.0, 2.0],
		[&"clay_pot", 0.8, 1, 0.0, 0.0, 2.0],
		[&"spoiled_food", 0.2, 10, 0.0, 0.0, 0.0],
		[&"durable_material", 0.1, 20, 10.0, 0.0, 0.0]
	]:
		var item := ItemDefinition.new()
		item.definition_id = spec[0]
		item.unit_weight = spec[1]
		item.stack_limit = spec[2]
		item.max_durability = spec[3]
		item.shelf_life_game_minutes = spec[4]
		item.liquid_capacity_l = spec[5]
		result.register(item)
	for id: StringName in [&"clean_water", &"raw_water", &"sea_water"]:
		var liquid := LiquidDefinition.new()
		liquid.definition_id = id
		result.register(liquid)
	return result


static func stack(id: StringName, definition_id: StringName, quantity: int = 1) -> ItemStack:
	var result := ItemStack.new()
	result.instance_id = id
	result.definition_id = definition_id
	result.quantity = quantity
	if definition_id == &"food":
		result.freshness_remaining_game_minutes = 100.0
	if definition_id == &"knife":
		result.durability = 40.0
	return result


static func container(id: StringName, slots: int = 24, weight: float = 24.0) -> InventoryState:
	var result := InventoryState.new()
	result.container_id = id
	result.slot_limit = slots
	result.soft_weight_limit_kg = weight
	return result


static func service() -> InventoryService:
	var result := InventoryService.new(registry())
	for id: StringName in [&"pack", &"box", &"bag"]:
		result.register_inventory(container(id, 24, 24.0 if id == &"pack" else 0.0))
	return result
