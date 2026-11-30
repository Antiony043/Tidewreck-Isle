class_name NewGameFactory
extends RefCounted

const LOADOUT: NewGameLoadout = preload("res://data/new_game.tres")


static func stock(
	inventory: InventoryService, world: WorldState, seed_value := 2
) -> OperationResult:
	var ids: Array[StringName] = [&"pack"]
	for entity: WorldEntityState in world.entities.get_all():
		if entity.kind == &"container":
			ids.append(entity.instance_id)
	for id: StringName in ids:
		var container := make_container(inventory, id, seed_value)
		if container == null:
			return OperationResult.failure(&"invalid_initial_loot")
		var result := inventory.register_inventory(container)
		if not result.ok:
			return result
	return OperationResult.success()


static func make_container(
	inventory: InventoryService, id: StringName, seed_value: int
) -> InventoryState:
	var container := InventoryState.new()
	container.container_id = id
	container.soft_weight_limit_kg = 24.0 if id == &"pack" else 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ String(id).hash()
	for row: Dictionary in LOADOUT.containers.get(String(id), []):
		var definition := (
			inventory._registry.get_definition(StringName(row.get("item", ""))) as ItemDefinition
		)
		var lower: Variant = row.get("min_quantity", row.get("quantity", 1))
		var upper: Variant = row.get("max_quantity", lower)
		if (
			definition == null
			or not ItemStack.positive_integer(lower)
			or not ItemStack.positive_integer(upper)
			or lower > upper
			or upper > definition.stack_limit
		):
			return null
		var stack := ItemStack.new()
		var prefix := "start_" if id in [&"pack", &"coast_crate_01"] else String(id) + "_"
		stack.instance_id = StringName(prefix + String(row.item))
		stack.definition_id = StringName(row.item)
		stack.quantity = rng.randi_range(int(lower), int(upper))
		stack.durability = row.get("durability", 0.0)
		stack.liquid_definition_id = StringName(row.get("liquid", ""))
		stack.liquid_volume_l = row.get("litres", 0.0)
		if definition.shelf_life_game_minutes > 0.0:
			stack.freshness_remaining_game_minutes = definition.shelf_life_game_minutes
		container.stacks.append(stack)
	return container


static func create_entities(
	world_state: WorldState, grid: WorldGrid, island_layout: IslandLayout
) -> OperationResult:
	for entry: Dictionary in island_layout.entities:
		if (
			not entry.get("id") is String
			or not entry.get("position") is Vector2
			or not entry.get("kind") is String
			or not entry.get("name") is String
		):
			return OperationResult.failure(&"invalid_layout_entity")
		var entity := WorldEntityState.new()
		entity.instance_id = StringName(entry.id)
		entity.position = entry.position
		entity.kind = StringName(entry.kind)
		entity.display_name = entry.name
		if not grid.is_walkable(grid.world_to_cell(entity.position)):
			return OperationResult.failure(&"blocked_entity")
		var result := world_state.entities.register(entity)
		if not result.ok:
			return result
	return OperationResult.success()
