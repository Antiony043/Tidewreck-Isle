class_name SmokerState
extends RefCounted

signal contents_changed

const RECIPES: Array[StringName] = [&"r_smoke_fish", &"r_smoke_meat"]
const INPUTS: Array[StringName] = [&"raw_fish", &"raw_meat", &"salt", &"wood"]
var input_id: StringName
var output_id: StringName
var queue: Array[StringName] = []
var last_failure: StringName = &""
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
	return not queue.is_empty() and _locks.remaining(queue[0]) > 0.0


func has_output() -> bool:
	return not _inventory.get_inventory(output_id).stacks.is_empty()


func enqueue(recipe_id: StringName) -> OperationResult:
	if queue.size() >= 3:
		return OperationResult.failure(&"queue_full")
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
			if stack.definition_id != material or stack.freshness_remaining_game_minutes == 0.0:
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
		queue.append(action.action_id)
		last_failure = &""
		contents_changed.emit()
	return result


## Pure query: the session resolves ready/spoiled batches with advance(0) first.
func next_event_minutes() -> float:
	if queue.is_empty():
		return INF
	var action := _locks.get_action(queue[0])
	var remaining := action.remaining_duration if action.remaining_duration > 0.0 else INF
	for line: Dictionary in action.reservations:
		var stack := _inventory.get_item(input_id, StringName(line.material_instance_id))
		if stack.freshness_remaining_game_minutes > 0.0:
			remaining = minf(remaining, stack.freshness_remaining_game_minutes)
	return remaining


## Only advances production. The session resolves existing expired inputs at the
## slice start, then ages food before advancing to the next production/expiry event.
func advance(minutes: float) -> OperationResult:
	if not is_finite(minutes) or minutes < 0.0:
		return OperationResult.failure(&"invalid_duration")
	var left := minutes
	while not queue.is_empty():
		var action := _locks.get_action(queue[0])
		var was_working := action.remaining_duration > 0.0
		if _materials_changed(action):
			last_failure = &"materials_changed"
			cancel(0)
			if minutes > 0.0:
				return OperationResult.success()
			continue
		var step := minf(left, action.remaining_duration)
		var result := _locks.advance_action(action.action_id, 0.0, step)
		if not result.ok:
			return result
		left -= step
		if _locks.remaining(action.action_id) > 0.0:
			return OperationResult.success()
		var recipe: RecipeDefinition = _inventory._registry.get_definition(
			StringName(action.parameters.recipe)
		)
		var definition: ItemDefinition = _inventory._registry.get_definition(
			recipe.output_definition_id
		)
		var output := ItemStack.new()
		output.instance_id = _inventory._new_instance_id()
		output.definition_id = recipe.output_definition_id
		output.quantity = recipe.output_quantity
		output.freshness_remaining_game_minutes = definition.shelf_life_game_minutes
		result = _locks.complete_outputs(action.action_id, [output], output_id)
		if not result.ok:
			last_failure = result.code
			if was_working:
				contents_changed.emit()
			return result
		queue.remove_at(0)
		contents_changed.emit()
	return OperationResult.success()


func cancel(index: int) -> OperationResult:
	if index < 0 or index >= queue.size():
		return OperationResult.failure(&"invalid_queue_index")
	var result := _locks.release_unsettled(queue[index])
	if result.ok:
		queue.remove_at(index)
		contents_changed.emit()
	return result


func to_snapshot() -> Dictionary:
	var ids: Array[String] = []
	for id: StringName in queue:
		ids.append(String(id))
	return {"queue": ids}


func restore(data: Variant) -> bool:
	if not data is Dictionary or not data.get("queue") is Array or data.queue.size() > 3:
		return false
	var candidate: Array[StringName] = []
	for id: Variant in data.queue:
		if not ItemStack.valid_id(id) or StringName(id) in candidate:
			return false
		candidate.append(StringName(id))
	var valid := true
	for id: StringName in [input_id, output_id]:
		var container := _inventory.get_inventory(id)
		if container == null or container.slot_limit != 10 or container.soft_weight_limit_kg != 0:
			return false
		for stack: ItemStack in container.stacks:
			valid = (
				valid
				and (
					stack.definition_id in INPUTS or stack.definition_id == &"spoiled_food"
					if id == input_id
					else stack.definition_id in [&"smoked_fish", &"smoked_meat", &"spoiled_food"]
				)
			)
	for other: PersonalActionState in _locks._actions.values():
		if (
			other.target_instance_id == _id
			and other.action_type == &"facility_craft"
			and not other.settled
			and _inventory._reservations.has(String(other.action_id))
			and other.action_id not in candidate
		):
			return false
	for index: int in candidate.size():
		valid = valid and _valid_queued_action(candidate[index], index)
	if valid:
		queue = candidate
		last_failure = &""
	return valid


func _materials_changed(action: PersonalActionState) -> bool:
	for line: Dictionary in action.reservations:
		var stack := _inventory.get_item(input_id, StringName(line.material_instance_id))
		if (
			stack.definition_id != StringName(line.expected_definition_id)
			or stack.freshness_remaining_game_minutes == 0.0
		):
			return true
	return false


## Generic action/lock structure is already checked by ReservationService.restore.
## Here the facility checks its own recipe, container and serial-queue contract.
func _valid_queued_action(id: StringName, index: int) -> bool:
	var action: PersonalActionState = _locks._actions.get(id)
	if (
		action == null
		or action.settled
		or action.actor_id != &"player_1"
		or action.action_type != &"facility_craft"
		or action.target_instance_id != _id
		or action.clock_unit != &"game_minutes"
		or action.parameters.size() != 1
		or action.parameters.get("recipe") not in ["r_smoke_fish", "r_smoke_meat"]
		or not _inventory._reservations.has(String(id))
	):
		return false
	var recipe := (
		_inventory._registry.get_definition(StringName(action.parameters.recipe))
		as RecipeDefinition
	)
	if (
		recipe == null
		or not is_finite(action.remaining_duration)
		or action.remaining_duration < 0.0
		or action.remaining_duration > recipe.duration_game_minutes
		or (index > 0 and action.remaining_duration != recipe.duration_game_minutes)
	):
		return false
	var reserved: Dictionary[StringName, int] = {}
	for line: Dictionary in action.reservations:
		if line.source_container_id != String(input_id) or line.size() != 5:
			return false
		var material := StringName(line.expected_definition_id)
		var stack := _inventory.get_item(input_id, StringName(line.material_instance_id))
		if (
			stack == null
			or not (
				stack.definition_id == material
				or (
					stack.definition_id == &"spoiled_food"
					and material in stack.origin_definition_ids
				)
			)
		):
			return false
		reserved[material] = reserved.get(material, 0) + int(line.quantity)
	return reserved == recipe.materials
