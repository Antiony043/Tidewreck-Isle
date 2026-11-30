class_name GardenBed
extends RefCounted

signal stage_changed(plot: int, stage: int)

enum Stage { EMPTY, SPROUT, DRY, LEAVES, RIPE, ROTTEN }
const DAY := 1440.0
const RIPE_AT := 2 * DAY
const ROTTEN_AT := RIPE_AT + 3 * DAY
var age := PackedFloat64Array([-1, -1, -1, -1])
var watered := PackedByteArray([0, 0, 0, 0])


func stage(plot: int) -> Stage:
	if age[plot] < 0:
		return Stage.EMPTY
	if age[plot] < DAY:
		return Stage.SPROUT
	if watered[plot] == 0:
		return Stage.DRY
	if age[plot] < RIPE_AT:
		return Stage.LEAVES
	return Stage.RIPE if age[plot] < ROTTEN_AT else Stage.ROTTEN


func advance(minutes: float, raining: bool) -> void:
	for i: int in 4:
		var before := stage(i)
		if before in [Stage.EMPTY, Stage.ROTTEN]:
			continue
		var end := age[i] + minutes
		if end > DAY and watered[i] == 0:
			if raining:
				watered[i] = 1
			else:
				end = DAY
		age[i] = minf(end, ROTTEN_AT)
		var after := stage(i)
		if after != before:
			stage_changed.emit(i, after)


func tend(plot: int, inventory: InventoryService, locks: ReservationService) -> OperationResult:
	var before := stage(plot)
	if before in [Stage.RIPE, Stage.ROTTEN]:
		var harvest: Array[ItemStack] = []
		var yields := (
			{&"seed": 2, &"root_crop": 4}
			if before == Stage.RIPE
			else {&"seed": 1, &"spoiled_food": 2}
		)
		for id: StringName in yields:
			var stack := ItemStack.new()
			stack.instance_id = inventory._new_instance_id()
			stack.definition_id = id
			stack.quantity = yields[id]
			if id == &"spoiled_food":
				stack.origin_definition_ids.append(&"root_crop")
			if id == &"root_crop":
				stack.freshness_remaining_game_minutes = (
					inventory._registry.get_definition(id).shelf_life_game_minutes
				)
			harvest.append(stack)
		var collected := inventory.add_many(&"pack", harvest)
		if collected.ok:
			age[plot] = -1
			watered[plot] = 0
			stage_changed.emit(plot, Stage.EMPTY)
		return collected
	if before not in [Stage.EMPTY, Stage.DRY]:
		return OperationResult.failure(&"growing")
	var action := PersonalActionState.new(&"garden", &"player_1")
	var lines := inventory.clean_water_lines(
		action.action_id, 0.5 if before == Stage.EMPTY else 0.25
	)
	if lines.is_empty():
		return OperationResult.failure(&"needs_clean_water")
	if before == Stage.EMPTY:
		var cost: Dictionary[StringName, int] = {&"seed": 1}
		var seeds := inventory.material_lines(action.action_id, cost)
		if seeds.is_empty():
			return OperationResult.failure(&"needs_seed")
		lines.append_array(seeds)
	var result := locks.start(action, lines)
	if result.ok:
		result = locks.complete(action.action_id)
		if not result.ok:
			locks.release_unsettled(action.action_id)
	if result.ok:
		if before == Stage.EMPTY:
			age[plot] = 0
		else:
			watered[plot] = 1
		stage_changed.emit(plot, stage(plot))
	return result


func to_snapshot() -> Array:
	var rows: Array = []
	for i: int in 4:
		rows.append([age[i], watered[i] == 1])
	return rows


func restore(rows: Variant) -> bool:
	if not rows is Array or rows.size() != 4:
		return false
	for row: Variant in rows:
		if (
			not row is Array
			or row.size() != 2
			or not ItemStack.finite_number(row[0])
			or not row[1] is bool
		):
			return false
		var value := float(row[0])
		if (
			(value != -1 and value < 0)
			or value > ROTTEN_AT
			or (value < DAY and row[1])
			or (value > DAY and not row[1])
		):
			return false
	for i: int in 4:
		age[i] = rows[i][0]
		watered[i] = int(rows[i][1])
	return true
