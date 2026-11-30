class_name KilnState
extends RefCounted

signal contents_changed

const RECIPES: Array[StringName] = [&"r_charcoal", &"r_refine"]
const INPUTS: Array[StringName] = [&"wood", &"ore", &"charcoal"]
var input_id: StringName
var output_id: StringName
var action_id: StringName = &""
var _id: StringName
var _inventory: InventoryService
var _locks: ReservationService


func _init(id: StringName, inventory: InventoryService, locks: ReservationService) -> void:
	_id = id
	input_id = StringName(String(id) + "_input")
	output_id = StringName(String(id) + "_output")
	_inventory = inventory
	_locks = locks


func register_containers() -> OperationResult:
	for id: StringName in [input_id, output_id]:
		var state := InventoryState.new()
		state.container_id = id
		state.slot_limit = 10
		state.soft_weight_limit_kg = 0
		var result := _inventory.register_inventory(state)
		if not result.ok:
			if id == output_id:
				_inventory.remove_empty_container(input_id)
			return result
	return OperationResult.success([input_id, output_id])


func deposit(stack_id: StringName, quantity: int) -> OperationResult:
	var item := _inventory.get_item(&"pack", stack_id)
	if item == null:
		return OperationResult.failure(&"unknown_instance")
	if item.definition_id not in INPUTS:
		return OperationResult.failure(&"wrong_material")
	return _inventory.transfer(&"pack", input_id, stack_id, quantity)


func withdraw_input(stack_id: StringName, quantity: int) -> OperationResult:
	return _inventory.transfer(input_id, &"pack", stack_id, quantity)


func collect(stack_id: StringName, quantity: int) -> OperationResult:
	var result := _inventory.transfer(output_id, &"pack", stack_id, quantity)
	if result.ok:
		contents_changed.emit()
	return result


func is_working() -> bool:
	return action_id != &"" and _locks.remaining(action_id) > 0.0


func has_output() -> bool:
	return not _inventory.get_inventory(output_id).stacks.is_empty()


func start(recipe_id: StringName) -> OperationResult:
	if action_id != &"":
		return OperationResult.failure(&"action_busy")
	var recipe := _inventory._registry.get_definition(recipe_id) as RecipeDefinition
	if recipe_id not in RECIPES or recipe == null:
		return OperationResult.failure(&"unknown_recipe")
	var action := PersonalActionState.new(
		&"facility_craft", &"player_1", _id, recipe.duration_game_minutes
	)
	action.parameters = {"recipe": String(recipe_id)}
	var lines: Array[Dictionary] = []
	var stacks := _inventory.get_inventory(input_id).stacks
	for material: StringName in recipe.materials:
		var needed: int = recipe.materials[material]
		for stack: ItemStack in stacks:
			if stack.definition_id != material:
				continue
			var amount := mini(needed, _inventory.available_quantity(input_id, stack.instance_id))
			if amount > 0:
				lines.append(
					{
						"source_container_id": String(input_id),
						"material_instance_id": String(stack.instance_id),
						"action_id": String(action.action_id),
						"quantity": amount
					}
				)
				needed -= amount
			if needed == 0:
				break
		if needed > 0:
			return OperationResult.failure(&"insufficient_items")
	var result := _locks.start(action, lines)
	if result.ok:
		action_id = action.action_id
		contents_changed.emit()
	return result


func advance(minutes: float) -> OperationResult:
	if action_id == &"":
		return OperationResult.success()
	var was_working := is_working()
	var advanced := _locks.advance_action(action_id, 0.0, minutes)
	if not advanced.ok or _locks.remaining(action_id) > 0.0:
		return advanced
	var action := _locks.get_action(action_id)
	var recipe: RecipeDefinition = _inventory._registry.get_definition(
		StringName(action.parameters.recipe)
	)
	var output := ItemStack.new()
	output.instance_id = _inventory._new_instance_id()
	output.definition_id = recipe.output_definition_id
	output.quantity = recipe.output_quantity
	var result := _locks.complete_outputs(action_id, [output], output_id)
	if result.ok:
		action_id = &""
	if was_working or result.ok:
		contents_changed.emit()
	return result


func cancel() -> OperationResult:
	if action_id == &"":
		return OperationResult.success()
	var result := _locks.release_unsettled(action_id)
	if result.ok:
		action_id = &""
		contents_changed.emit()
	return result


func to_snapshot() -> Dictionary:
	return {"active": String(action_id)}


func restore(data: Variant) -> bool:
	if not data is Dictionary or not data.get("active") is String:
		return false
	var active := StringName(data.active)
	var valid := true
	for id: StringName in [input_id, output_id]:
		var container := _inventory.get_inventory(id)
		if container == null or container.slot_limit != 10 or container.soft_weight_limit_kg != 0:
			return false
		for stack: ItemStack in container.stacks:
			valid = (
				valid
				and (
					stack.definition_id in INPUTS
					if id == input_id
					else stack.definition_id in [&"charcoal", &"scrap"]
				)
			)
	for other: PersonalActionState in _locks._actions.values():
		if (
			other.target_instance_id == _id
			and other.action_type == &"facility_craft"
			and not other.settled
			and _inventory._reservations.has(String(other.action_id))
			and other.action_id != active
		):
			return false
	if active != &"":
		var action := _locks.get_action(active)
		if (
			action == null
			or action.settled
			or action.actor_id != &"player_1"
			or action.action_type != &"facility_craft"
			or action.target_instance_id != _id
			or action.clock_unit != &"game_minutes"
			or action.parameters.size() != 1
			or action.parameters.get("recipe") not in ["r_charcoal", "r_refine"]
			or not _inventory._reservations.has(String(active))
		):
			return false
		var recipe: RecipeDefinition = _inventory._registry.get_definition(
			StringName(action.parameters.recipe)
		)
		var reserved: Dictionary[StringName, int] = {}
		for line: Dictionary in action.reservations:
			valid = valid and line.source_container_id == String(input_id) and line.size() == 5
			var material := StringName(line.expected_definition_id)
			reserved[material] = reserved.get(material, 0) + int(line.quantity)
		valid = (
			valid
			and recipe != null
			and action.remaining_duration <= recipe.duration_game_minutes
			and reserved == recipe.materials
		)
	if valid:
		action_id = active
	return valid
