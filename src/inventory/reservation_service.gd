class_name ReservationService
extends RefCounted

var _inventory: InventoryService
var _actions: Dictionary[StringName, PersonalActionState] = {}
## Persists one-shot start even after cancellation clears the action's material rows.
var _started_actions: Dictionary[StringName, bool] = {}


func _init(inventory: InventoryService) -> void:
	_inventory = inventory


## This service owns action copies. Coordinators advance them through advance_action.
func register_action(action: PersonalActionState) -> OperationResult:
	if action == null:
		return OperationResult.failure(&"invalid_personal_action")
	var snapshot: Dictionary = action.to_snapshot()
	var result: OperationResult = PersonalActionState.validate_snapshot(snapshot)
	if not result.ok:
		return result
	if action.settled or not action.reservations.is_empty():
		return OperationResult.failure(&"invalid_personal_action")
	if _actions.has(action.action_id):
		return OperationResult.failure(&"duplicate_action")
	var owned := PersonalActionState.new()
	owned.restore(snapshot)
	_actions[action.action_id] = owned
	return OperationResult.success([action.action_id])


func get_action(action_id: StringName) -> PersonalActionState:
	if not _actions.has(action_id):
		return null
	var copy := PersonalActionState.new()
	copy.restore(_actions[action_id].to_snapshot())
	return copy


func start(action: PersonalActionState, lines: Array[Dictionary]) -> OperationResult:
	var result := register_action(action)
	if result.ok:
		result = reserve(action.action_id, lines)
		if not result.ok:
			_actions.erase(action.action_id)
	return result


func advance_action(
	action_id: StringName, real_seconds: float, game_minutes: float
) -> OperationResult:
	if not _actions.has(action_id):
		return OperationResult.failure(&"unknown_action")
	if not _inventory._reservations.has(String(action_id)):
		return OperationResult.failure(&"action_not_reserved")
	if (
		not is_finite(real_seconds)
		or not is_finite(game_minutes)
		or real_seconds < 0.0
		or game_minutes < 0.0
	):
		return OperationResult.failure(&"invalid_duration")
	_actions[action_id].advance(real_seconds, game_minutes)
	return OperationResult.success([action_id])


func remaining(action_id: StringName) -> float:
	return _actions[action_id].remaining_duration


func reserve(action_id: StringName, lines: Array[Dictionary]) -> OperationResult:
	var result: OperationResult = _validate_start(action_id, lines)
	if not result.ok:
		return result
	var normalized: Array[Dictionary] = []
	for line: Dictionary in lines:
		var owned: Dictionary = line.duplicate(true)
		var stack: ItemStack = _inventory.get_item(
			StringName(line.get("source_container_id", "")),
			StringName(line.get("material_instance_id", ""))
		)
		if stack == null:
			return OperationResult.failure(&"unknown_instance")
		var expected: Variant = owned.get("expected_definition_id", String(stack.definition_id))
		if not ItemStack.valid_id(expected):
			return OperationResult.failure(&"invalid_reservation")
		if expected != String(stack.definition_id):
			return OperationResult.failure(&"materials_changed")
		owned["expected_definition_id"] = String(stack.definition_id)
		normalized.append(owned)
	var candidate: Dictionary = _inventory._reservations.duplicate(true)
	candidate[String(action_id)] = normalized
	result = _inventory._replace_reservations(candidate)
	if not result.ok:
		return result
	_actions[action_id].reservations = normalized.duplicate(true)
	_started_actions[action_id] = true
	return OperationResult.success([action_id])


## Unknown IDs fail without side effects. Settled and repeated cancellations are no-ops.
func release_unsettled(action_id: StringName) -> OperationResult:
	if not _actions.has(action_id):
		return OperationResult.failure(&"unknown_action")
	if _actions[action_id].settled:
		return OperationResult.success()
	_inventory._reservations.erase(String(action_id))
	_actions[action_id].reservations.clear()
	return OperationResult.success([action_id])


## Item consumption only; effect/output coordinators must prevalidate their work first.
func complete(action_id: StringName, output: ItemStack = null) -> OperationResult:
	var outputs: Array[ItemStack] = []
	if output != null:
		outputs.append(output)
	return complete_outputs(action_id, outputs)


func complete_outputs(
	action_id: StringName, outputs: Array[ItemStack], output_container: StringName = &"pack"
) -> OperationResult:
	if not _actions.has(action_id):
		return OperationResult.failure(&"unknown_action")
	var action: PersonalActionState = _actions[action_id]
	if action.settled:
		return OperationResult.success()
	if action.remaining_duration > 0.0:
		return OperationResult.failure(&"action_not_ready")
	var water_target := StringName(action.parameters.get("clean_water_target", ""))
	var result: OperationResult = (
		_inventory._consume_reservation(action_id)
		if outputs.is_empty() and water_target == &""
		else _inventory._craft_exchange(
			action_id, action.reservations, outputs, true, water_target, output_container
		)
	)
	if not result.ok:
		return result
	action.settled = true
	result.changed_ids.append(action_id)
	return result


## One persistence boundary includes inventory, actions, and the inventory-owned lock table.
func to_snapshot() -> Dictionary:
	var actions: Array[Dictionary] = []
	var started: Array[String] = []
	for action: PersonalActionState in _actions.values():
		actions.append(action.to_snapshot())
	for id: StringName in _started_actions:
		started.append(String(id))
	return {
		"schema_version": 1,
		"inventory": _inventory.to_snapshot(),
		"actions": actions,
		"started_action_ids": started
	}


## Build and validate detached candidates before replacing either live service's state.
func restore(snapshot: Dictionary) -> OperationResult:
	if (
		not ItemStack.finite_number(snapshot.get("schema_version"))
		or float(snapshot.schema_version) != 1.0
		or not snapshot.get("inventory") is Dictionary
		or not snapshot.get("actions") is Array
		or not snapshot.get("started_action_ids") is Array
	):
		return OperationResult.failure(&"invalid_reservation_snapshot")
	var inventory_snapshot: Dictionary = snapshot.inventory.duplicate(true)
	var locks: Variant = inventory_snapshot.get("reservations", {})
	if not locks is Dictionary:
		return OperationResult.failure(&"invalid_reservation_snapshot")
	inventory_snapshot["reservations"] = {}
	var candidate_inventory := InventoryService.new(_inventory._registry)
	var result: OperationResult = candidate_inventory.restore(inventory_snapshot)
	if not result.ok:
		return result
	result = candidate_inventory._replace_reservations(locks)
	if not result.ok:
		return result
	var candidate := ReservationService.new(candidate_inventory)
	result = candidate._restore_actions(snapshot.actions, snapshot.started_action_ids)
	if not result.ok:
		return result
	_inventory._inventories = candidate_inventory._inventories
	_inventory._reservations = candidate_inventory._reservations
	_actions = candidate._actions
	_started_actions = candidate._started_actions
	return OperationResult.success()


func _validate_start(action_id: StringName, lines: Array[Dictionary]) -> OperationResult:
	if not _actions.has(action_id):
		return OperationResult.failure(&"unknown_action")
	if _actions[action_id].settled:
		return OperationResult.failure(&"action_settled")
	if _started_actions.has(action_id):
		return OperationResult.failure(&"action_already_reserved")
	if not SnapshotCodec.is_json_value(lines):
		return OperationResult.failure(&"invalid_reservation")
	for line: Dictionary in lines:
		if (
			not ItemStack.valid_id(line.get("action_id"))
			or line.action_id != String(action_id)
			or not ItemStack.valid_id(line.get("source_container_id"))
			or not ItemStack.valid_id(line.get("material_instance_id"))
		):
			return OperationResult.failure(&"invalid_reservation")
	return OperationResult.success()


func _restore_actions(encoded_actions: Array, started_ids: Array) -> OperationResult:
	for encoded: Variant in encoded_actions:
		if not encoded is Dictionary:
			return OperationResult.failure(&"invalid_personal_action")
		var action := PersonalActionState.new()
		var result: OperationResult = action.restore(encoded)
		if not result.ok:
			return result
		if _actions.has(action.action_id):
			return OperationResult.failure(&"duplicate_action")
		for line: Dictionary in action.reservations:
			if not ItemStack.positive_integer(line.quantity):
				return OperationResult.failure(&"invalid_reservation")
			line.quantity = int(line.quantity)
		_actions[action.action_id] = action
	for id: Variant in started_ids:
		if (
			not ItemStack.valid_id(id)
			or not _actions.has(StringName(id))
			or _started_actions.has(StringName(id))
		):
			return OperationResult.failure(&"invalid_personal_action")
		_started_actions[StringName(id)] = true
	return _validate_action_locks()


func _validate_action_locks() -> OperationResult:
	var invalid := OperationResult.failure(&"reservation_mismatch")
	for id: String in _inventory._reservations:
		if not _started_actions.has(StringName(id)) or _actions[StringName(id)].settled:
			return invalid
	for action: PersonalActionState in _actions.values():
		var id: String = String(action.action_id)
		if action.settled and not _started_actions.has(action.action_id):
			return invalid
		if not action.settled:
			if action.reservations != _inventory._reservations.get(id, []):
				return invalid
		else:
			for line: Dictionary in action.reservations:
				if (
					not ItemStack.positive_integer(line.quantity)
					or not ItemStack.valid_id(line.get("expected_definition_id"))
					or not (
						_inventory._registry.get_definition(StringName(line.expected_definition_id))
						is ItemDefinition
					)
				):
					return invalid
	return OperationResult.success()
