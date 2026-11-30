class_name SnareState
extends RefCounted

signal changed

const BATCH_MINUTES := 720.0
const CAPACITY := 2
var bait_id: StringName
var output_id: StringName
var running := false
var action_id: StringName = &""
var last_failure: StringName = &""
var _id: StringName
var _inventory: InventoryService
var _locks: ReservationService


func _init(id: StringName, inventory: InventoryService, locks: ReservationService) -> void:
	_id = id
	bait_id = StringName(String(id) + "_bait")
	output_id = StringName(String(id) + "_catch")
	_inventory = inventory
	_locks = locks


func register_containers() -> OperationResult:
	for id: StringName in [bait_id, output_id]:
		var state := InventoryState.new()
		state.container_id = id
		state.slot_limit = CAPACITY
		state.soft_weight_limit_kg = 0.0
		var result := _inventory.register_inventory(state)
		if not result.ok:
			if id == output_id:
				_inventory.remove_empty_container(bait_id)
			return result
	return OperationResult.success([bait_id, output_id])


func load_bait(stack_id: StringName) -> OperationResult:
	var stack := _inventory.get_item(&"pack", stack_id)
	if stack == null:
		return OperationResult.failure(&"unknown_instance")
	if stack.definition_id != &"berry" or stack.freshness_remaining_game_minutes <= 0.0:
		return OperationResult.failure(&"wrong_material")
	if _stored_quantity(bait_id) >= CAPACITY:
		return OperationResult.failure(&"no_capacity")
	return _inventory.transfer(&"pack", bait_id, stack_id, 1)


func take_bait(stack_id: StringName, quantity: int) -> OperationResult:
	return _inventory.transfer(bait_id, &"pack", stack_id, quantity)


func collect(stack_id: StringName, quantity: int) -> OperationResult:
	var result := _inventory.transfer(output_id, &"pack", stack_id, quantity)
	if result.ok:
		changed.emit()
	return result


func start() -> OperationResult:
	if running:
		return OperationResult.failure(&"already_running")
	var result := _start_batch()
	if result.ok:
		running = true
		last_failure = &""
		changed.emit()
	return result


func stop() -> OperationResult:
	var was_active := running or action_id != &""
	if action_id != &"":
		var result := _locks.release_unsettled(action_id)
		if not result.ok:
			return result
	running = false
	action_id = &""
	last_failure = &""
	if was_active:
		changed.emit()
	return OperationResult.success()


## Query only. The session resolves ready and expired batches with advance(0).
func next_event_minutes() -> float:
	if action_id == &"":
		return INF
	var action := _locks.get_action(action_id)
	var next := action.remaining_duration if action.remaining_duration > 0.0 else INF
	for line: Dictionary in action.reservations:
		var stack := _inventory.get_item(bait_id, StringName(line.material_instance_id))
		if stack != null and stack.freshness_remaining_game_minutes > 0.0:
			next = minf(next, stack.freshness_remaining_game_minutes)
	return next


## Existing food is aged by the session before this production slice. Only new
## catches are aged here, from their completion minute to age_until.
func advance(
	minutes: float, start_minute: float, world: WorldState, region: StringName, age_until: float
) -> void:
	if not running or not is_finite(minutes) or minutes < 0.0:
		return
	var was_running := running
	var was_action := action_id
	var was_output := _stored_quantity(output_id)
	var left := minutes
	var cursor := start_minute
	while running:
		if action_id == &"":
			var started := _start_batch()
			if not started.ok:
				if last_failure != &"materials_changed":
					last_failure = started.code
				break
			last_failure = &""
		var action := _locks.get_action(action_id)
		if action.settled:
			action_id = &""
			continue
		if _bait_changed(action):
			_locks.release_unsettled(action_id)
			action_id = &""
			last_failure = &"materials_changed"
			if minutes > 0.0:
				break
			continue
		var step := minf(left, action.remaining_duration)
		_locks.advance_action(action_id, 0.0, step)
		left -= step
		cursor += step
		if _locks.remaining(action_id) > 0.0:
			break
		if _stored_quantity(output_id) >= CAPACITY:
			last_failure = &"output_full"
			break
		if world.snare_available(region, cursor) <= 0:
			last_failure = &"daily_limit"
			var until_midnight := (floorf(cursor / 1440.0) + 1.0) * 1440.0 - cursor
			if until_midnight > left:
				break
			cursor += until_midnight
			left -= until_midnight
			continue
		var output := ItemStack.new()
		output.instance_id = _inventory._new_instance_id()
		output.definition_id = &"raw_meat"
		output.freshness_remaining_game_minutes = BATCH_MINUTES - maxf(0.0, age_until - cursor)
		if output.freshness_remaining_game_minutes <= 0.0:
			output.definition_id = &"spoiled_food"
			output.freshness_remaining_game_minutes = -1.0
			output.origin_definition_ids.append(&"raw_meat")
		var completed := _locks.complete_outputs(action_id, [output], output_id)
		if not completed.ok:
			last_failure = completed.code
			break
		if action_id in completed.changed_ids:
			world.record_snare(region, cursor)
		action_id = &""
		last_failure = &""
	if (
		running != was_running
		or action_id != was_action
		or _stored_quantity(output_id) != was_output
	):
		changed.emit()


func output_quantity() -> int:
	return _stored_quantity(output_id)


func to_snapshot() -> Dictionary:
	return {"running": running, "active": String(action_id)}


func restore(data: Variant) -> bool:
	if (
		not data is Dictionary
		or not data.get("running") is bool
		or not data.get("active") is String
	):
		return false
	var active := StringName(data.active)
	if active != &"" and (not data.running or not ItemStack.valid_id(data.active)):
		return false
	var valid := true
	for id: StringName in [bait_id, output_id]:
		var container := _inventory.get_inventory(id)
		if (
			container == null
			or container.slot_limit != CAPACITY
			or container.soft_weight_limit_kg != 0.0
			or _stored_quantity(id) > CAPACITY
		):
			return false
		for stack: ItemStack in container.stacks:
			if (
				stack.definition_id
				not in (
					[&"berry", &"spoiled_food"] if id == bait_id else [&"raw_meat", &"spoiled_food"]
				)
			):
				valid = false
	for other: PersonalActionState in _locks._actions.values():
		if (
			other.target_instance_id == _id
			and other.action_type == &"snare_hunt"
			and not other.settled
			and _inventory._reservations.has(String(other.action_id))
			and other.action_id != active
		):
			return false
	if not valid or (active != &"" and not _valid_action(active)):
		return false
	running = data.running
	action_id = active
	last_failure = &""
	changed.emit()
	return true


func _start_batch() -> OperationResult:
	if _stored_quantity(output_id) >= CAPACITY:
		return OperationResult.failure(&"output_full")
	for stack: ItemStack in _inventory.get_inventory(bait_id).stacks:
		if (
			stack.definition_id != &"berry"
			or stack.freshness_remaining_game_minutes <= 0.0
			or _inventory.available_quantity(bait_id, stack.instance_id) == 0
		):
			continue
		var action := PersonalActionState.new(&"snare_hunt", &"player_1", _id, BATCH_MINUTES)
		var lines: Array[Dictionary] = [
			{
				"source_container_id": String(bait_id),
				"material_instance_id": String(stack.instance_id),
				"action_id": String(action.action_id),
				"quantity": 1
			}
		]
		var result := _locks.start(action, lines)
		if result.ok:
			action_id = action.action_id
		return result
	return OperationResult.failure(&"needs_bait")


func _stored_quantity(container_id: StringName) -> int:
	var quantity := 0
	for stack: ItemStack in _inventory.get_inventory(container_id).stacks:
		quantity += stack.quantity
	return quantity


func _bait_changed(action: PersonalActionState) -> bool:
	var stack := _inventory.get_item(
		bait_id, StringName(action.reservations[0].material_instance_id)
	)
	return (
		stack == null
		or stack.definition_id != &"berry"
		or stack.freshness_remaining_game_minutes <= 0.0
	)


## ReservationService has validated the generic action and lock structure.
func _valid_action(id: StringName) -> bool:
	var action := _locks.get_action(id)
	if (
		action == null
		or action.settled
		or action.actor_id != &"player_1"
		or action.action_type != &"snare_hunt"
		or action.target_instance_id != _id
		or action.clock_unit != &"game_minutes"
		or not action.parameters.is_empty()
		or not is_finite(action.remaining_duration)
		or action.remaining_duration < 0.0
		or action.remaining_duration > BATCH_MINUTES
		or action.reservations.size() != 1
		or not _inventory._reservations.has(String(id))
	):
		return false
	var line: Dictionary = action.reservations[0]
	if (
		line.size() != 5
		or line.source_container_id != String(bait_id)
		or line.expected_definition_id != "berry"
		or line.quantity != 1
	):
		return false
	var stack := _inventory.get_item(bait_id, StringName(line.material_instance_id))
	return (
		stack != null
		and (
			stack.definition_id == &"berry"
			or (stack.definition_id == &"spoiled_food" and &"berry" in stack.origin_definition_ids)
		)
	)
