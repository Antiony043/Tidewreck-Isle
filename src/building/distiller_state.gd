class_name DistillerState
extends RefCounted

signal contents_changed

const BATCH_MINUTES := 10.0
const EPSILON := 0.000000001
var input_l := 0.0
var output_l := 0.0
var fuel := 0
var remaining := 0.0
var running := false


func start() -> OperationResult:
	if running:
		return OperationResult.failure(&"already_running")
	if input_l < 2.0:
		return OperationResult.failure(&"needs_sea_water")
	if fuel == 0:
		return OperationResult.failure(&"needs_charcoal")
	if output_l > 3.0:
		return OperationResult.failure(&"output_full")
	running = true
	remaining = BATCH_MINUTES
	contents_changed.emit()
	return OperationResult.success()


func stop() -> OperationResult:
	running = false
	remaining = 0.0
	contents_changed.emit()
	return OperationResult.success()


func advance(minutes: float) -> void:
	if not running:
		return
	var was_working := remaining > 0.0
	var previous_output := output_l
	while minutes > EPSILON:
		if remaining == 0.0:
			if input_l < 2.0 or fuel == 0 or output_l > 3.0:
				break
			remaining = BATCH_MINUTES
		var step := minf(minutes, remaining)
		remaining -= step
		minutes -= step
		if remaining <= EPSILON:
			input_l -= 2.0
			fuel -= 1
			output_l += 1.0
			remaining = 0.0
	if was_working != (remaining > 0.0) or previous_output != output_l:
		contents_changed.emit()


func pour(vessel: StringName, litres: float, locks: ReservationService) -> OperationResult:
	if input_l + litres > 4.0:
		return OperationResult.failure(&"no_capacity")
	var action := PersonalActionState.new(&"transfer_water", &"player_1", vessel)
	var lines: Array[Dictionary] = [
		{
			"source_container_id": "pack",
			"material_instance_id": String(vessel),
			"action_id": String(action.action_id),
			"quantity": 1,
			"liquid_definition_id": "sea_water",
			"volume_l": litres
		}
	]
	var result := locks.start(action, lines)
	if not result.ok:
		var reasons := {
			&"invalid_reservation": &"invalid_volume",
			&"materials_changed": &"needs_sea_water",
			&"insufficient_items": &"reserved_items"
		}
		return OperationResult.failure(reasons.get(result.code, result.code))
	result = locks.complete(action.action_id)
	if result.ok:
		input_l += litres
	else:
		locks.release_unsettled(action.action_id)
	return result


func take_input(
	vessel: StringName, litres: float, inventory: InventoryService, liquids: LiquidService
) -> OperationResult:
	if inventory.get_item(&"pack", vessel) == null:
		return OperationResult.failure(&"unknown_instance")
	if input_l < litres:
		return OperationResult.failure(&"insufficient_liquid")
	if remaining > 0.0 and input_l - 2.0 < litres:
		return OperationResult.failure(&"reserved_items")
	var result := liquids.fill(vessel, &"sea_water", litres)
	if result.ok:
		input_l -= litres
	return result


func draw(
	vessel: StringName, litres: float, inventory: InventoryService, liquids: LiquidService
) -> OperationResult:
	if inventory.get_item(&"pack", vessel) == null:
		return OperationResult.failure(&"unknown_instance")
	if output_l < litres:
		return OperationResult.failure(&"insufficient_liquid")
	var result := liquids.fill(vessel, &"clean_water", litres)
	if result.ok:
		output_l -= litres
		contents_changed.emit()
	return result


func add_fuel(
	amount: int, inventory: InventoryService, locks: ReservationService
) -> OperationResult:
	if amount <= 0:
		return OperationResult.failure(&"invalid_quantity")
	if fuel + amount > 10:
		return OperationResult.failure(&"no_capacity")
	var action := PersonalActionState.new(&"load_fuel", &"player_1")
	var costs: Dictionary[StringName, int] = {&"charcoal": amount}
	var lines := inventory.material_lines(action.action_id, costs)
	if lines.is_empty():
		return OperationResult.failure(&"needs_charcoal")
	var result := locks.start(action, lines)
	if result.ok:
		result = locks.complete(action.action_id)
		if not result.ok:
			locks.release_unsettled(action.action_id)
	if result.ok:
		fuel += amount
	return result


func take_fuel(amount: int, inventory: InventoryService) -> OperationResult:
	if amount <= 0:
		return OperationResult.failure(&"invalid_quantity")
	if amount > fuel:
		return OperationResult.failure(&"needs_charcoal")
	if remaining > 0.0 and amount > fuel - 1:
		return OperationResult.failure(&"reserved_items")
	var charcoal := ItemStack.new()
	charcoal.instance_id = inventory._new_instance_id()
	charcoal.definition_id = &"charcoal"
	charcoal.quantity = amount
	var result := inventory.add(&"pack", charcoal)
	if result.ok:
		fuel -= amount
	return result


func to_snapshot() -> Dictionary:
	return {
		"input_l": input_l,
		"output_l": output_l,
		"fuel": fuel,
		"remaining": remaining,
		"running": running
	}


func restore(data: Variant) -> bool:
	if not data is Dictionary or not data.get("running") is bool:
		return false
	for key: String in ["input_l", "output_l", "fuel", "remaining"]:
		if not ItemStack.finite_number(data.get(key)) or data[key] < 0.0:
			return false
	for key: String in ["input_l", "output_l"]:
		if data[key] > 4.0 or fmod(float(data[key]), LiquidService.SIP_L) != 0.0:
			return false
	if data.fuel > 10 or data.fuel != int(data.fuel) or data.remaining > BATCH_MINUTES:
		return false
	if (
		data.remaining > 0.0
		and (not data.running or data.input_l < 2.0 or data.fuel < 1 or data.output_l > 3.0)
	):
		return false
	input_l = data.input_l
	output_l = data.output_l
	fuel = int(data.fuel)
	remaining = data.remaining
	running = data.running
	return true
