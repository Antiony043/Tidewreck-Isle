# gdlint: disable=max-public-methods
# Bulk and exact transfers share the same inventory owner and settlement rules.
class_name InventoryService
extends RefCounted

## Read-only alias of EquipmentService's reference data; it is not another inventory.
var equipped_refs: Dictionary[StringName, StringName] = {}
var _registry: DefinitionRegistry
var _inventories: Dictionary[StringName, InventoryState] = {}
## Pure data owned here so every inventory operation observes the same quantity locks.
var _reservations: Dictionary = {}


func _init(registry: DefinitionRegistry) -> void:
	_registry = registry


## Service owns copies; callers cannot bypass global identity checks by mutating a state.
func register_inventory(state: InventoryState) -> OperationResult:
	if state == null:
		return OperationResult.failure(&"invalid_inventory_snapshot")
	var result: OperationResult = state.validate(_registry)
	if not result.ok:
		return result
	if _inventories.has(state.container_id):
		return OperationResult.failure(&"duplicate_container")
	for stack: ItemStack in state.stacks:
		if _has_instance(stack.instance_id):
			return OperationResult.failure(&"duplicate_instance")
	_inventories[state.container_id] = state.copy()
	return OperationResult.success([state.container_id])


func wear_tool(id: StringName) -> OperationResult:
	var stack := _owned_item(id)
	if stack == null or stack.durability < 1 or available_quantity(&"pack", id) < 1:
		return OperationResult.failure(&"tool_unusable")
	stack.durability -= 1.0
	return OperationResult.success([id])


## Settle the bow and one available arrow together; failure changes neither stack.
func shoot_bow(id: StringName) -> OperationResult:
	if bow_is_blocked():
		return OperationResult.failure(&"offhand_occupied")
	var bow := get_item(&"pack", id)
	if (
		bow == null
		or bow.definition_id != &"bow"
		or bow.durability < 1
		or available_quantity(&"pack", id) != 1
	):
		return OperationResult.failure(&"tool_unusable")
	var pack: InventoryState = _inventories[&"pack"]
	for index: int in pack.stacks.size():
		var arrow := pack.stacks[index]
		if arrow.definition_id != &"arrow" or available_quantity(&"pack", arrow.instance_id) < 1:
			continue
		_owned_item(id).durability -= 1.0
		arrow.quantity -= 1
		if arrow.quantity == 0:
			pack.stacks.remove_at(index)
		return OperationResult.success([id, arrow.instance_id])
	return OperationResult.failure(&"no_arrows")


func bow_is_blocked() -> bool:
	var light := get_item(&"pack", equipped_refs.get(&"light", &""))
	return light != null and light.definition_id == &"torch"


func set_pack_expanded(expanded: bool) -> OperationResult:
	var pack: InventoryState = _inventories[&"pack"]
	var slots := 32 if expanded else 24
	var weight := 32.0 if expanded else 24.0
	if pack.stacks.size() > slots:
		return OperationResult.failure(&"pack_slots_full")
	if pack.total_weight_kg(_registry) > weight * 1.25 + InventoryState.WEIGHT_EPSILON_KG:
		return OperationResult.failure(&"pack_too_heavy")
	pack.slot_limit = slots
	pack.soft_weight_limit_kg = weight
	return OperationResult.success([&"pack"])


## Incoming hits wear armor even if a repair action currently reserves it.
func _wear_armor() -> void:
	for id: StringName in equipped_refs.values():
		if id == &"":
			continue
		var item := _owned_item(id)
		var definition: ItemDefinition = _registry.get_definition(item.definition_id)
		if definition.armor > 0.0 and item.durability > 0.0:
			item.durability = maxf(0.0, item.durability - 1.0)


func remove_empty_container(id: StringName) -> OperationResult:
	var state: InventoryState = _inventories.get(id)
	if state == null or id == &"pack" or not state.stacks.is_empty():
		return OperationResult.failure(&"cannot_remove_container")
	_inventories.erase(id)
	return OperationResult.success([id])


## Isolated query copy. Publish changes through service operations or whole-service restore.
func get_inventory(container_id: StringName) -> InventoryState:
	if not _inventories.has(container_id):
		return null
	return _inventories[container_id].copy()


func get_item(container_id: StringName, instance_id: StringName) -> ItemStack:
	if not _inventories.has(container_id):
		return null
	var state: InventoryState = _inventories[container_id]
	var index: int = _find_stack(state, instance_id)
	return state.stacks[index].copy() if index >= 0 else null


func available_quantity(container_id: StringName, instance_id: StringName) -> int:
	var stack: ItemStack = get_item(container_id, instance_id)
	if stack == null:
		return 0
	var reserved: int = 0
	for lines: Array in _reservations.values():
		for line: Dictionary in lines:
			if line.material_instance_id == String(instance_id):
				reserved += int(line.quantity)
	return stack.quantity - reserved


## Collect available quantities from the pack and at most one open container.
func material_lines(
	action_id: StringName, materials: Dictionary[StringName, int], other: StringName = &""
) -> Array[Dictionary]:
	var lines: Array[Dictionary] = []
	var stacks := get_inventory(&"pack").stacks
	if other != &"" and other != &"pack":
		stacks.append_array(get_inventory(other).stacks)
	for ingredient: StringName in materials:
		var needed: int = materials[ingredient]
		for stack: ItemStack in stacks:
			if stack.definition_id != ingredient:
				continue
			var source := _owner_of(stack.instance_id).container_id
			var amount := mini(needed, available_quantity(source, stack.instance_id))
			if amount > 0:
				lines.append(
					{
						"action_id": String(action_id),
						"material_instance_id": String(stack.instance_id),
						"source_container_id": String(source),
						"quantity": amount,
						"expected_definition_id": String(ingredient)
					}
				)
				needed -= amount
			if needed == 0:
				break
		if needed > 0:
			return []
	return lines


func clean_water_lines(action_id: StringName, litres: float) -> Array[Dictionary]:
	var lines: Array[Dictionary] = []
	for stack: ItemStack in get_inventory(&"pack").stacks:
		if (
			stack.liquid_definition_id != &"clean_water"
			or available_quantity(&"pack", stack.instance_id) == 0
		):
			continue
		var draw := minf(litres, stack.liquid_volume_l)
		lines.append(
			{
				"source_container_id": "pack",
				"material_instance_id": String(stack.instance_id),
				"action_id": String(action_id),
				"expected_definition_id": String(stack.definition_id),
				"quantity": 1,
				"liquid_definition_id": "clean_water",
				"volume_l": draw
			}
		)
		litres -= draw
		if litres <= 0:
			return lines
	return []


## Accept exactly one valid stack; quantities above its definition's limit are rejected.
func add(container_id: StringName, stack: ItemStack) -> OperationResult:
	return add_many(container_id, [stack])


func add_many(container_id: StringName, stacks: Array[ItemStack]) -> OperationResult:
	if not _inventories.has(container_id):
		return OperationResult.failure(&"unknown_container")
	var candidate: InventoryState = _inventories[container_id].copy()
	var changed: Array[StringName] = []
	var seen: Array[StringName] = []
	for stack: ItemStack in stacks:
		if stack == null:
			return OperationResult.failure(&"invalid_item_snapshot")
		var result := ItemStack.validate_snapshot(stack.to_snapshot(), _registry)
		if not result.ok:
			return result
		if _has_instance(stack.instance_id) or stack.instance_id in seen:
			return OperationResult.failure(&"duplicate_instance")
		seen.append(stack.instance_id)
		result = _insert(candidate, stack.copy())
		if not result.ok:
			return result
		changed.append_array(result.changed_ids)
	_inventories[container_id] = candidate
	return OperationResult.success(changed)


func remove(container_id: StringName, instance_id: StringName, quantity: int) -> OperationResult:
	var result: OperationResult = _validate_quantity(container_id, instance_id, quantity)
	if not result.ok:
		return result
	var state: InventoryState = _inventories[container_id]
	var index: int = _find_stack(state, instance_id)
	state.stacks[index].quantity -= quantity
	if state.stacks[index].quantity == 0:
		state.stacks.remove_at(index)
	return OperationResult.success([instance_id])


func transfer(
	source_id: StringName, target_id: StringName, instance_id: StringName, quantity: int
) -> OperationResult:
	if not _inventories.has(source_id) or not _inventories.has(target_id):
		return OperationResult.failure(&"unknown_container")
	if source_id == target_id:
		return OperationResult.failure(&"self_transfer")
	var validation: OperationResult = _validate_quantity(source_id, instance_id, quantity)
	if not validation.ok:
		return validation
	var source: InventoryState = _inventories[source_id].copy()
	var target: InventoryState = _inventories[target_id].copy()
	var index: int = _find_stack(source, instance_id)
	var moved: ItemStack = source.stacks[index].copy()
	moved.quantity = quantity
	if quantity < source.stacks[index].quantity:
		moved.instance_id = _new_instance_id()
	var result: OperationResult = _insert(target, moved)
	if not result.ok:
		return result
	source.stacks[index].quantity -= quantity
	if source.stacks[index].quantity == 0:
		source.stacks.remove_at(index)
	_inventories[source_id] = source
	_inventories[target_id] = target
	if instance_id not in result.changed_ids:
		result.changed_ids.append(instance_id)
	return result


## Take what fits, preserving the exact-transfer operation as the only settlement path.
func transfer_available(
	source_id: StringName, target_id: StringName, instance_id: StringName, quantity: int
) -> OperationResult:
	var stack := get_item(source_id, instance_id)
	var error: StringName = &""
	if not _inventories.has(source_id) or not _inventories.has(target_id):
		error = &"unknown_container"
	elif source_id == target_id:
		error = &"self_transfer"
	elif stack == null:
		error = &"unknown_instance"
	elif quantity <= 0:
		error = &"invalid_quantity"
	elif quantity > stack.quantity:
		error = &"insufficient_items"
	elif equipped_refs.values().has(instance_id):
		error = &"equipped_item"
	if error != &"":
		return OperationResult.failure(error)
	var amount := mini(quantity, available_quantity(source_id, instance_id))
	if amount == 0:
		return OperationResult.failure(&"reserved_items")
	var target: InventoryState = _inventories[target_id]
	var definition: ItemDefinition = _registry.get_definition(stack.definition_id)
	if target.stacks.size() >= target.slot_limit:
		var room := 0
		for existing: ItemStack in target.stacks:
			if existing.can_merge(stack, _registry):
				room += definition.stack_limit - existing.quantity
		amount = mini(amount, room)
	if target.soft_weight_limit_kg > 0.0:
		var free_weight := (
			target.soft_weight_limit_kg * 1.25
			- target.total_weight_kg(_registry)
			+ InventoryState.WEIGHT_EPSILON_KG
		)
		if definition.liquid_capacity_l > 0.0:
			if definition.unit_weight + stack.liquid_volume_l > free_weight:
				amount = 0
		elif definition.unit_weight > 0.0:
			amount = mini(amount, maxi(0, floori(free_weight / definition.unit_weight)))
	if amount == 0:
		return OperationResult.failure(&"no_capacity")
	var result := transfer(source_id, target_id, instance_id, amount)
	if result.ok and amount < quantity:
		result.code = &"partial_transfer"
	return result


## Source stack order is stable. A blocked stack does not block later mergeable items.
func transfer_all(source_id: StringName, target_id: StringName) -> OperationResult:
	if not _inventories.has(source_id) or not _inventories.has(target_id):
		return OperationResult.failure(&"unknown_container")
	if source_id == target_id:
		return OperationResult.failure(&"self_transfer")
	var source := get_inventory(source_id)
	if source.stacks.is_empty():
		return OperationResult.failure(&"nothing_to_take")
	var changed: Array[StringName] = []
	var first_failure: StringName = &""
	for stack: ItemStack in source.stacks:
		var result := transfer_available(source_id, target_id, stack.instance_id, stack.quantity)
		if result.ok:
			for id: StringName in result.changed_ids:
				if id not in changed:
					changed.append(id)
		elif first_failure == &"":
			first_failure = result.code
	if changed.is_empty():
		return OperationResult.failure(first_failure)
	var result := OperationResult.success(changed)
	if not get_inventory(source_id).stacks.is_empty():
		result.code = &"partial_transfer"
	return result


## Internal rearrangement, so overweight inventories may split if a slot is free.
func split(container_id: StringName, instance_id: StringName, quantity: int) -> OperationResult:
	var validation: OperationResult = _validate_quantity(container_id, instance_id, quantity)
	if not validation.ok:
		return validation
	var state: InventoryState = _inventories[container_id]
	var original: ItemStack = state.stacks[_find_stack(state, instance_id)]
	if original.quantity == quantity:
		return OperationResult.failure(&"invalid_quantity")
	if state.stacks.size() >= state.slot_limit:
		return OperationResult.failure(&"no_capacity")
	var separated: ItemStack = original.copy()
	separated.instance_id = _new_instance_id()
	separated.quantity = quantity
	original.quantity -= quantity
	state.stacks.append(separated)
	return OperationResult.success([original.instance_id, separated.instance_id])


## Sort only reorders; compatible split stacks remain separate with their IDs intact.
func sort(container_id: StringName) -> OperationResult:
	if not _inventories.has(container_id):
		return OperationResult.failure(&"unknown_container")
	var state: InventoryState = _inventories[container_id]
	state.stacks.sort_custom(
		func(first: ItemStack, second: ItemStack) -> bool:
			if first.definition_id == second.definition_id:
				return String(first.instance_id) < String(second.instance_id)
			return String(first.definition_id) < String(second.definition_id)
	)
	var ids: Array[StringName] = []
	for stack: ItemStack in state.stacks:
		ids.append(stack.instance_id)
	return OperationResult.success(ids)


func to_snapshot() -> Dictionary:
	var inventories: Array[Dictionary] = []
	for state: InventoryState in _inventories.values():
		inventories.append(state.to_snapshot())
	return {
		"schema_version": 1,
		"inventories": inventories,
		"reservations": _reservations.duplicate(true)
	}


## Validate the entire replacement including IDs across containers before publishing.
func restore(snapshot: Dictionary) -> OperationResult:
	if (
		not ItemStack.finite_number(snapshot.get("schema_version"))
		or float(snapshot.schema_version) != 1.0
		or not snapshot.get("inventories") is Array
		or not snapshot.get("reservations", {}) is Dictionary
	):
		return OperationResult.failure(&"invalid_inventory_snapshot")
	var candidate := InventoryService.new(_registry)
	var result: OperationResult = candidate._restore_inventories(snapshot.inventories)
	if not result.ok:
		return result
	result = candidate._replace_reservations(snapshot.get("reservations", {}))
	if not result.ok:
		return result
	# Only the action owner may replace locks, through its joint restore boundary.
	if candidate._reservations != _reservations:
		return OperationResult.failure(&"reservation_mismatch")
	_inventories = candidate._inventories
	var ids: Array[StringName] = []
	ids.assign(_inventories.keys())
	return OperationResult.success(ids)


func _restore_inventories(inventories: Array) -> OperationResult:
	for encoded: Variant in inventories:
		if not encoded is Dictionary:
			return OperationResult.failure(&"invalid_inventory_snapshot")
		var state := InventoryState.new()
		var result: OperationResult = state.restore(encoded, _registry)
		if not result.ok:
			return result
		result = register_inventory(state)
		if not result.ok:
			return result
	return OperationResult.success()


func _has_instance(instance_id: StringName) -> bool:
	return _owner_of(instance_id) != null


func _owner_of(instance_id: StringName) -> InventoryState:
	for state: InventoryState in _inventories.values():
		if _find_stack(state, instance_id) >= 0:
			return state
	return null


func _owned_item(instance_id: StringName) -> ItemStack:
	var owner := _owner_of(instance_id)
	return owner.stacks[_find_stack(owner, instance_id)] if owner != null else null


func _find_stack(state: InventoryState, instance_id: StringName) -> int:
	for index: int in range(state.stacks.size()):
		if state.stacks[index].instance_id == instance_id:
			return index
	return -1


func _validate_quantity(
	container_id: StringName, instance_id: StringName, quantity: int
) -> OperationResult:
	if not _inventories.has(container_id):
		return OperationResult.failure(&"unknown_container")
	if quantity <= 0:
		return OperationResult.failure(&"invalid_quantity")
	var state: InventoryState = _inventories[container_id]
	var index: int = _find_stack(state, instance_id)
	if index < 0:
		return OperationResult.failure(&"unknown_instance")
	if quantity > state.stacks[index].quantity:
		return OperationResult.failure(&"insufficient_items")
	if quantity > available_quantity(container_id, instance_id):
		return OperationResult.failure(&"reserved_items")
	return (
		OperationResult.failure(&"equipped_item")
		if equipped_refs.values().has(instance_id)
		else OperationResult.success()
	)


## ReservationService supplies validated action ownership; this checks physical lock integrity.
func _replace_reservations(reservations: Dictionary) -> OperationResult:
	if not SnapshotCodec.is_json_value(reservations):
		return OperationResult.failure(&"invalid_reservation")
	var totals: Dictionary = {}
	for action_id: String in reservations:
		if not ItemStack.valid_id(action_id) or not reservations[action_id] is Array:
			return OperationResult.failure(&"invalid_reservation")
		var seen: Dictionary = {}
		for line: Variant in reservations[action_id]:
			var result: OperationResult = _validate_reservation_line(action_id, line)
			if not result.ok:
				return result
			var id: String = line.material_instance_id
			var stack: ItemStack = get_item(StringName(line.source_container_id), StringName(id))
			var used: int = totals.get(id, 0)
			if seen.has(id) or int(line.quantity) > stack.quantity - used:
				return OperationResult.failure(&"insufficient_items")
			seen[id] = true
			totals[id] = used + int(line.quantity)
	_reservations = reservations.duplicate(true)
	for lines: Array in _reservations.values():
		for line: Dictionary in lines:
			line.quantity = int(line.quantity)
	return OperationResult.success()


func _validate_reservation_line(action_id: String, line: Variant) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_reservation")
	if (
		not line is Dictionary
		or not line.get("action_id") is String
		or line.action_id != action_id
		or not ItemStack.valid_id(line.get("material_instance_id"))
		or not ItemStack.valid_id(line.get("source_container_id"))
		or not ItemStack.valid_id(line.get("expected_definition_id"))
		or not ItemStack.positive_integer(line.get("quantity"))
		or not _registry.get_definition(StringName(line.expected_definition_id)) is ItemDefinition
	):
		return invalid
	var stack: ItemStack = get_item(
		StringName(line.source_container_id), StringName(line.material_instance_id)
	)
	if stack == null:
		return OperationResult.failure(&"unknown_instance")
	if line.has("keep_pot") or line.has("keep_tool"):
		var flag := "keep_tool" if line.has("keep_tool") else "keep_pot"
		return (
			OperationResult.success()
			if (
				line[flag] is bool
				and line[flag]
				and (
					(
						stack.definition_id in [&"stone_knife", &"salvage_knife"]
						and stack.durability >= 1
					)
					if flag == "keep_tool"
					else stack.definition_id == &"clay_pot"
				)
				and not (line.has("keep_pot") and line.has("keep_tool"))
				and line.quantity == 1
				and not line.has("volume_l")
				and not line.has("liquid_definition_id")
				and not line.has("wear_tool")
			)
			else invalid
		)
	if line.has("wear_tool"):
		return _validate_tool_wear(line, stack)
	if line.has("liquid_definition_id") or line.has("volume_l"):
		return _validate_liquid_draw(line, stack)
	return OperationResult.success()


func _validate_tool_wear(line: Dictionary, stack: ItemStack) -> OperationResult:
	var definition: ItemDefinition = _registry.get_definition(stack.definition_id)
	if (
		not line.wear_tool is bool
		or not line.wear_tool
		or line.quantity != 1
		or line.has("liquid_definition_id")
		or line.has("volume_l")
		or definition.stack_limit != 1
		or definition.max_durability <= 0
	):
		return OperationResult.failure(&"invalid_reservation")
	if stack.durability < 1:
		return OperationResult.failure(&"tool_unusable")
	return OperationResult.success()


func _validate_liquid_draw(line: Dictionary, stack: ItemStack) -> OperationResult:
	var volume: Variant = line.get("volume_l")
	if (
		not ItemStack.valid_id(line.get("liquid_definition_id"))
		or not ItemStack.finite_number(volume)
		or volume <= 0.0
		or fmod(float(volume), LiquidService.SIP_L) != 0.0
		or line.quantity != 1
	):
		return OperationResult.failure(&"invalid_reservation")
	if (
		String(stack.liquid_definition_id) != line.liquid_definition_id
		or volume > stack.liquid_volume_l
	):
		return OperationResult.failure(&"materials_changed")
	return OperationResult.success()


## Stage consumption and the output together so freed slots count toward capacity.
func _craft_exchange(
	action_id: StringName,
	lines: Array[Dictionary],
	outputs: Array[ItemStack],
	publish: bool,
	clean_water_target: StringName = &"",
	output_container: StringName = &"pack"
) -> OperationResult:
	if not _inventories.has(output_container):
		return OperationResult.failure(&"unknown_container")
	if clean_water_target != &"" and get_item(&"pack", clean_water_target) == null:
		return OperationResult.failure(&"requires_output_vessel")
	var batch := InventoryService.new(_registry)
	batch._inventories = _inventories.duplicate()
	var affected: Dictionary[StringName, bool] = {output_container: true}
	if clean_water_target != &"":
		affected[&"pack"] = true
	for line: Dictionary in lines:
		affected[StringName(line.source_container_id)] = true
	for id: StringName in affected:
		batch._inventories[id] = _inventories[id].copy()
	batch._reservations = _reservations.duplicate()
	if not publish:
		batch._reservations[String(action_id)] = lines
	var result := batch._consume_reservation(action_id)
	if not result.ok:
		return result
	for output: ItemStack in outputs:
		var added := batch.add(output_container, output)
		if not added.ok:
			return added
		result.changed_ids.append_array(added.changed_ids)
	if clean_water_target != &"":
		var filled := LiquidService.new(batch).fill(clean_water_target, &"clean_water", 1.0)
		if not filled.ok:
			return filled
		result.changed_ids.append_array(filled.changed_ids)
	if publish:
		_inventories = batch._inventories
		_reservations = batch._reservations
	return result


## Validate every material before mutating; other actions' lock shares remain in place.
func _consume_reservation(action_id: StringName) -> OperationResult:
	if not _reservations.has(String(action_id)):
		return OperationResult.failure(&"action_not_reserved")
	var lines: Array = _reservations[String(action_id)]
	for line: Dictionary in lines:
		var stack: ItemStack = get_item(
			StringName(line.source_container_id), StringName(line.material_instance_id)
		)
		if (
			stack == null
			or String(stack.definition_id) != line.expected_definition_id
			or stack.quantity < int(line.quantity)
			or ((line.has("wear_tool") or line.has("keep_tool")) and stack.durability < 1.0)
		):
			return OperationResult.failure(&"materials_changed")
	var ids: Array[StringName] = []
	for line: Dictionary in lines:
		var state: InventoryState = _inventories[StringName(line.source_container_id)]
		var id: StringName = StringName(line.material_instance_id)
		var index: int = _find_stack(state, id)
		if line.has("keep_pot") or line.has("keep_tool"):
			continue
		if line.has("wear_tool"):
			state.stacks[index].durability -= 1.0
		elif line.has("volume_l"):
			state.stacks[index].draw_liquid(float(line.volume_l))
		else:
			state.stacks[index].quantity -= int(line.quantity)
			if state.stacks[index].quantity == 0:
				state.stacks.remove_at(index)
		ids.append(id)
	_reservations.erase(String(action_id))
	return OperationResult.success(ids)


## Mutates only a private candidate; failure never publishes partial merges.
func _insert(target: InventoryState, incoming: ItemStack) -> OperationResult:
	var definition: ItemDefinition = _registry.get_definition(incoming.definition_id)
	var gain := definition.unit_weight * incoming.quantity + incoming.liquid_volume_l
	if not target.can_gain_weight(_registry, gain):
		return OperationResult.failure(&"no_capacity")
	var ids: Array[StringName] = [incoming.instance_id]
	var remaining: int = incoming.quantity
	for existing: ItemStack in target.stacks:
		if not existing.can_merge(incoming, _registry):
			continue
		var moved: int = mini(remaining, definition.stack_limit - existing.quantity)
		if moved <= 0:
			continue
		existing.quantity += moved
		existing.merge_metadata(incoming)
		ids.append(existing.instance_id)
		remaining -= moved
		if remaining == 0:
			return OperationResult.success(ids)
	if target.stacks.size() >= target.slot_limit:
		return OperationResult.failure(&"no_capacity")
	incoming.quantity = remaining
	target.stacks.append(incoming)
	return OperationResult.success(ids)


func _new_instance_id() -> StringName:
	var id: StringName = StringName("item_" + Crypto.new().generate_random_bytes(16).hex_encode())
	while _has_instance(id):
		id = StringName("item_" + Crypto.new().generate_random_bytes(16).hex_encode())
	return id
