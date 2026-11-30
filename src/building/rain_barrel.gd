class_name RainBarrel
extends RefCounted

signal contents_changed

const EPSILON := 0.000000001
var salt_mode := false
var water_l := 0.0
var sunny_minutes := 0.0
var salt_ready := false


func advance(minutes: float, weather: StringName, daylight := true) -> void:
	if not salt_mode:
		var was_empty := water_l == 0.0
		var rate := 4.0 if weather == &"storm" else (2.0 if weather == &"rain" else 0.0)
		water_l = minf(20.0, water_l + rate * minutes / 60.0)
		if was_empty and water_l > 0.0:
			contents_changed.emit()
	elif not salt_ready and water_l == 2.0 and weather == &"clear" and daylight:
		sunny_minutes += minutes
		if sunny_minutes + EPSILON >= 360.0:
			sunny_minutes = 360.0
			water_l = 0.0
			salt_ready = true
			contents_changed.emit()


func draw(
	vessel: StringName, litres: float, inventory: InventoryService, liquids: LiquidService
) -> OperationResult:
	if inventory.get_item(&"pack", vessel) == null:
		return OperationResult.failure(&"unknown_instance")
	if water_l + EPSILON < litres:
		return OperationResult.failure(&"insufficient_liquid")
	var result := liquids.fill(vessel, &"sea_water" if salt_mode else &"clean_water", litres)
	if result.ok:
		water_l = maxf(0.0, water_l - litres)
		if salt_mode:
			sunny_minutes = 0.0
		contents_changed.emit()
	return result


func pour(vessel: StringName, litres: float, locks: ReservationService) -> OperationResult:
	if not salt_mode:
		return OperationResult.failure(&"needs_salt_mode")
	if salt_ready:
		return OperationResult.failure(&"barrel_not_empty")
	if water_l + litres > 2.0:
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
		water_l += litres
		contents_changed.emit()
	else:
		locks.release_unsettled(action.action_id)
	return result


func switch_mode() -> OperationResult:
	if water_l > 0.0 or salt_ready:
		return OperationResult.failure(&"barrel_not_empty")
	salt_mode = not salt_mode
	contents_changed.emit()
	return OperationResult.success()


func collect_salt(inventory: InventoryService) -> OperationResult:
	if not salt_ready:
		return OperationResult.failure(&"salt_not_ready")
	var salt := ItemStack.new()
	salt.instance_id = inventory._new_instance_id()
	salt.definition_id = &"salt"
	salt.quantity = 4
	var result := inventory.add(&"pack", salt)
	if result.ok:
		salt_ready = false
		sunny_minutes = 0.0
		contents_changed.emit()
	return result


func empty(confirmed: bool) -> OperationResult:
	if not confirmed:
		return OperationResult.failure(&"confirmation_required")
	if water_l == 0.0:
		return OperationResult.failure(&"insufficient_liquid")
	water_l = 0.0
	sunny_minutes = 0.0
	contents_changed.emit()
	return OperationResult.success()


func to_snapshot() -> Dictionary:
	return {
		"salt_mode": salt_mode,
		"water_l": water_l,
		"sunny_minutes": sunny_minutes,
		"salt_ready": salt_ready
	}


func restore(data: Variant) -> bool:
	if (
		not data is Dictionary
		or not data.get("salt_mode") is bool
		or not data.get("salt_ready") is bool
		or not ItemStack.finite_number(data.get("water_l"))
		or not ItemStack.finite_number(data.get("sunny_minutes"))
	):
		return false
	var amount := float(data.water_l)
	var progress := float(data.sunny_minutes)
	if amount < 0.0 or amount > (2.0 if data.salt_mode else 20.0) or progress < 0.0:
		return false
	if data.salt_ready:
		if not data.salt_mode or amount != 0.0 or progress != 360.0:
			return false
	elif progress >= 360.0 or (progress > 0.0 and (not data.salt_mode or amount != 2.0)):
		return false
	salt_mode = data.salt_mode
	water_l = amount
	sunny_minutes = progress
	salt_ready = data.salt_ready
	return true
