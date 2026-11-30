class_name FishTrapState
extends RefCounted

signal contents_changed

const BATCH_MINUTES := 360.0
var output_id: StringName
var bait := 0
var remaining := BATCH_MINUTES
var running := false
var _inventory: InventoryService
var _locks: ReservationService


func _init(id: StringName, inventory: InventoryService, locks: ReservationService) -> void:
	output_id = StringName(String(id) + "_catch")
	_inventory = inventory
	_locks = locks


func register_output() -> OperationResult:
	var container := InventoryState.new()
	container.container_id = output_id
	container.slot_limit = 4
	container.soft_weight_limit_kg = 0
	return _inventory.register_inventory(container)


func catch_count() -> int:
	var count := 0
	for stack: ItemStack in _inventory.get_inventory(output_id).stacks:
		count += stack.quantity
	return count


func add_bait() -> OperationResult:
	if bait >= 4:
		return OperationResult.failure(&"no_capacity")
	var action := PersonalActionState.new(&"load_bait", &"player_1")
	var costs: Dictionary[StringName, int] = {&"bait": 1}
	var lines := _inventory.material_lines(action.action_id, costs)
	if lines.is_empty():
		return OperationResult.failure(&"needs_bait")
	var result := _locks.start(action, lines)
	if result.ok:
		result = _locks.complete(action.action_id)
		if not result.ok:
			_locks.release_unsettled(action.action_id)
	if result.ok:
		bait += 1
		contents_changed.emit()
	return result


func take_bait() -> OperationResult:
	if bait == 0:
		return OperationResult.failure(&"needs_bait")
	if running and bait == 1:
		return OperationResult.failure(&"reserved_items")
	var stack := ItemStack.new()
	stack.instance_id = _inventory._new_instance_id()
	stack.definition_id = &"bait"
	var result := _inventory.add(&"pack", stack)
	if result.ok:
		bait -= 1
		contents_changed.emit()
	return result


func start() -> OperationResult:
	if running:
		return OperationResult.failure(&"action_busy")
	if bait == 0:
		return OperationResult.failure(&"needs_bait")
	if catch_count() >= 4:
		return OperationResult.failure(&"catch_full")
	running = true
	contents_changed.emit()
	return OperationResult.success()


func stop() -> OperationResult:
	running = false
	remaining = BATCH_MINUTES
	contents_changed.emit()
	return OperationResult.success()


func collect(id: StringName, quantity: int) -> OperationResult:
	var result := _inventory.transfer(output_id, &"pack", id, quantity)
	if result.ok:
		contents_changed.emit()
	return result


func advance(
	minutes: float, start_minute: float, world: WorldState, region: StringName, age_until: float
) -> void:
	var until := start_minute + minutes
	var cursor := start_minute
	while running and (cursor < until or remaining == 0.0):
		if bait == 0 or catch_count() >= 4:
			return
		var step := minf(until - cursor, remaining)
		remaining -= step
		cursor += step
		if remaining > 0.000000001:
			return
		remaining = 0.0
		if world.fish_available(region, cursor) == 0:
			var midnight := (floorf(cursor / 1440.0) + 1.0) * 1440.0
			if midnight > until:
				return
			cursor = midnight
			continue
		var fish := ItemStack.new()
		fish.instance_id = _inventory._new_instance_id()
		fish.definition_id = &"raw_fish"
		fish.freshness_remaining_game_minutes = 720.0 - (age_until - cursor)
		if fish.freshness_remaining_game_minutes <= 0.0:
			fish.definition_id = &"spoiled_food"
			fish.origin_definition_ids = [&"raw_fish"]
			fish.freshness_remaining_game_minutes = -1.0
		var result := _inventory.add(output_id, fish)
		if not result.ok:
			return
		bait -= 1
		world.record_fish(region, cursor)
		remaining = BATCH_MINUTES
		contents_changed.emit()


func to_snapshot() -> Dictionary:
	return {"bait": bait, "remaining": remaining, "running": running}


func restore(data: Variant) -> bool:
	if not data is Dictionary or not data.get("running") is bool:
		return false
	if (
		not ItemStack.finite_number(data.get("bait"))
		or data.bait < 0
		or data.bait > 4
		or data.bait != int(data.bait)
		or not ItemStack.finite_number(data.get("remaining"))
		or data.remaining < 0
		or data.remaining > BATCH_MINUTES
		or (data.remaining < BATCH_MINUTES and (not data.running or data.bait == 0))
	):
		return false
	var container := _inventory.get_inventory(output_id)
	if container == null or container.slot_limit != 4 or container.soft_weight_limit_kg != 0:
		return false
	for stack: ItemStack in container.stacks:
		if stack.definition_id not in [&"raw_fish", &"spoiled_food"]:
			return false
	if catch_count() > 4:
		return false
	bait = int(data.bait)
	remaining = data.remaining
	running = data.running
	return true
