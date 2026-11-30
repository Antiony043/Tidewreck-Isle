class_name FoodDecayService
extends RefCounted

signal spoiled

var _inventory: InventoryService


func _init(inventory: InventoryService) -> void:
	_inventory = inventory


## Age the original stacks, including locked portions. Never merge away a reservation's ID.
func advance(game_minutes_delta: float) -> void:
	if not is_finite(game_minutes_delta) or game_minutes_delta <= 0.0:
		return
	for container: InventoryState in _inventory._inventories.values():
		for stack: ItemStack in container.stacks:
			if stack.freshness_remaining_game_minutes < 0.0:
				continue
			stack.freshness_remaining_game_minutes = maxf(
				0.0, stack.freshness_remaining_game_minutes - game_minutes_delta
			)
			if stack.freshness_remaining_game_minutes == 0.0:
				if stack.definition_id not in stack.origin_definition_ids:
					stack.origin_definition_ids.append(stack.definition_id)
				stack.definition_id = &"spoiled_food"
				stack.freshness_remaining_game_minutes = -1.0
				spoiled.emit()
