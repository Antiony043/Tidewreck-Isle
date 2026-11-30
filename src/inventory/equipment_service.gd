class_name EquipmentService
extends RefCounted

const SLOTS: Array[StringName] = [&"body", &"outer", &"pack", &"light"]
var _slots: Dictionary[StringName, StringName] = {
	&"body": &"", &"outer": &"", &"pack": &"", &"light": &""
}
var _inventory: InventoryService


func _init(inventory: InventoryService) -> void:
	_inventory = inventory
	# Share only reference data, avoiding a RefCounted service ownership cycle.
	_inventory.equipped_refs = _slots


func toggle(id: StringName) -> OperationResult:
	var item := _inventory.get_item(&"pack", id)
	if item == null:
		return OperationResult.failure(&"unknown_instance")
	var definition: ItemDefinition = _inventory._registry.get_definition(item.definition_id)
	var slot := definition.equipment_slot
	if slot == &"":
		return OperationResult.failure(&"not_equipment")
	if _inventory.available_quantity(&"pack", id) != 1:
		return OperationResult.failure(&"reserved_items")
	var next: StringName = &"" if _slots[slot] == id else id
	if slot == &"pack":
		var result := _inventory.set_pack_expanded(next != &"")
		if not result.ok:
			return result
	_slots[slot] = next
	return OperationResult.success([id])


func is_equipped(id: StringName) -> bool:
	return id != &"" and _slots.values().has(id)


func equipped_item(slot: StringName) -> ItemStack:
	return _inventory.get_item(&"pack", _slots[slot]) if _slots[slot] != &"" else null


func armor() -> float:
	var protection := 0.0
	for slot: StringName in [&"body", &"outer"]:
		var item := equipped_item(slot)
		if item != null and item.durability > 0.0:
			var definition: ItemDefinition = _inventory._registry.get_definition(item.definition_id)
			protection += definition.armor
	return minf(0.4, protection)


func clothing() -> StringName:
	var outer := equipped_item(&"outer")
	return &"poncho" if outer != null and outer.durability > 0.0 else &"ordinary"


func absorb_hit(damage: float) -> float:
	if damage == 0.0:
		return 0.0
	var actual := maxf(1.0, damage * (1.0 - armor()))
	_inventory._wear_armor()
	return actual


func to_snapshot() -> Dictionary:
	var result := {}
	for slot: StringName in SLOTS:
		result[String(slot)] = String(_slots[slot])
	return result


func restore(data: Variant, legacy_light_slot := false) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_equipment")
	if legacy_light_slot and data is Dictionary and not data.has("light"):
		data = data.duplicate()
		data["light"] = ""
	if not data is Dictionary or data.size() != SLOTS.size():
		return invalid
	for slot: StringName in SLOTS:
		var id: Variant = data.get(String(slot))
		if not id is String:
			return invalid
		if id.is_empty():
			continue
		var item := _inventory.get_item(&"pack", StringName(id))
		if item == null:
			return invalid
		var definition: ItemDefinition = _inventory._registry.get_definition(item.definition_id)
		if definition.equipment_slot != slot:
			return invalid
	var expanded: bool = data.pack != ""
	var pack := _inventory.get_inventory(&"pack")
	if (
		pack == null
		or pack.slot_limit != (32 if expanded else 24)
		or pack.soft_weight_limit_kg != (32.0 if expanded else 24.0)
	):
		return invalid
	for slot: StringName in SLOTS:
		_slots[slot] = StringName(data[String(slot)])
	return OperationResult.success()
