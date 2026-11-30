extends "res://addons/gut/test.gd"

const F := preload("res://tests/fixtures/inventory_fixture.gd")
const SCRIPT := "res://src/inventory/equipment_service.gd"
var registry: DefinitionRegistry
var inventory: InventoryService
var equipment: Variant


func before_each() -> void:
	registry = DefinitionRegistry.new()
	assert_true(registry.load_catalog(load("res://data/catalog.tres")).ok)
	inventory = InventoryService.new(registry)
	assert_true(inventory.register_inventory(F.container(&"pack", 24, 24.0)).ok)
	assert_true(inventory.register_inventory(F.container(&"box", 24, 0.0)).ok)
	assert_true(FileAccess.file_exists(SCRIPT), "穿戴须有实际库存、防护与容量结算")
	if FileAccess.file_exists(SCRIPT):
		equipment = load(SCRIPT).new(inventory)


func _give(item: StringName, id: StringName, durability := -1.0, quantity := 1) -> ItemStack:
	var definition: ItemDefinition = registry.get_definition(item)
	assert_not_null(definition)
	if definition == null:
		return null
	var stack := F.stack(id, item, quantity)
	stack.durability = definition.max_durability if durability < 0.0 else durability
	assert_true(inventory.add(&"pack", stack).ok)
	return stack


func test_cloak_and_vest_stack_protection_wear_once_and_broken_cloak_loses_function() -> void:
	if equipment == null:
		return
	_give(&"rain_cloak", &"cloak", 1.0)
	_give(&"hide_vest", &"vest")
	assert_true(equipment.toggle(&"cloak").ok)
	assert_true(equipment.toggle(&"vest").ok)
	assert_almost_eq(equipment.armor(), 0.30, 0.00001)
	assert_eq(equipment.clothing(), &"poncho")
	assert_almost_eq(equipment.absorb_hit(20.0), 14.0, 0.00001)
	assert_eq(inventory.get_item(&"pack", &"cloak").durability, 0.0)
	assert_eq(inventory.get_item(&"pack", &"vest").durability, 119.0)
	assert_true(equipment.is_equipped(&"cloak"), "破损保留实例与穿戴位置")
	assert_eq(equipment.clothing(), &"ordinary")
	assert_eq(equipment.absorb_hit(20.0), 15.0)
	assert_eq(equipment.absorb_hit(0.0), 0.0)
	assert_eq(inventory.get_item(&"pack", &"vest").durability, 118.0)


func test_equipped_item_cannot_move_or_disappear_and_reserved_item_cannot_change_slot() -> void:
	if equipment == null:
		return
	_give(&"rain_cloak", &"cloak")
	_give(&"rain_cloak", &"other_cloak")
	var locks := ReservationService.new(inventory)
	var action := PersonalActionState.new(&"craft", &"player_1", &"", 12.0)
	var lines: Array[Dictionary] = [
		{
			"source_container_id": "pack",
			"material_instance_id": "cloak",
			"quantity": 1,
			"action_id": String(action.action_id)
		}
	]
	assert_true(locks.start(action, lines).ok)
	assert_eq(equipment.toggle(&"cloak").code, &"reserved_items")
	locks.release_unsettled(action.action_id)
	assert_true(equipment.toggle(&"cloak").ok)
	var before := inventory.to_snapshot()
	assert_eq(inventory.transfer(&"pack", &"box", &"cloak", 1).code, &"equipped_item")
	assert_eq(inventory.remove(&"pack", &"cloak", 1).code, &"equipped_item")
	assert_eq(inventory.to_snapshot(), before)
	assert_true(equipment.toggle(&"other_cloak").ok)
	assert_false(equipment.is_equipped(&"cloak"))
	assert_true(equipment.is_equipped(&"other_cloak"))
	assert_true(inventory.transfer(&"pack", &"box", &"cloak", 1).ok)


func test_pack_expansion_counts_its_weight_and_cannot_shrink_away_excess_slots() -> void:
	if equipment == null:
		return
	_give(&"reinforced_pack", &"pack_upgrade")
	assert_true(equipment.toggle(&"pack_upgrade").ok)
	assert_eq(inventory.get_inventory(&"pack").slot_limit, 32)
	assert_eq(inventory.get_inventory(&"pack").soft_weight_limit_kg, 32.0)
	assert_eq(inventory.get_inventory(&"pack").total_weight_kg(registry), 0.8)
	for n: int in 25:
		_give(&"fiber", StringName("fiber_%d" % n), -1.0, 20)
	var before := inventory.to_snapshot()
	assert_eq(equipment.toggle(&"pack_upgrade").code, &"pack_slots_full")
	assert_eq(inventory.to_snapshot(), before)
	assert_true(equipment.is_equipped(&"pack_upgrade"))
	assert_true(inventory.transfer(&"pack", &"box", &"fiber_0", 20).ok)
	assert_true(inventory.transfer(&"pack", &"box", &"fiber_1", 20).ok)
	assert_true(equipment.toggle(&"pack_upgrade").ok)
	assert_eq(inventory.get_inventory(&"pack").slot_limit, 24)


func test_heavy_pack_requires_reducing_to_hard_carry_limit_before_removal() -> void:
	if equipment == null:
		return
	_give(&"reinforced_pack", &"pack_upgrade")
	assert_true(equipment.toggle(&"pack_upgrade").ok)
	_give(&"ore", &"ore_1", -1.0, 20)
	_give(&"ore", &"ore_2", -1.0, 20)
	assert_eq(equipment.toggle(&"pack_upgrade").code, &"pack_too_heavy")
	assert_true(equipment.is_equipped(&"pack_upgrade"))
	assert_true(inventory.transfer(&"pack", &"box", &"ore_1", 20).ok)
	assert_true(equipment.toggle(&"pack_upgrade").ok)
	assert_eq(inventory.get_inventory(&"pack").soft_weight_limit_kg, 24.0)


func test_restore_resolves_owned_instances_and_rejects_wrong_slot_without_replacing_refs() -> void:
	if equipment == null:
		return
	_give(&"rain_cloak", &"cloak")
	_give(&"hide_vest", &"vest")
	_give(&"reinforced_pack", &"pack_upgrade")
	for id: StringName in [&"cloak", &"vest", &"pack_upgrade"]:
		assert_true(equipment.toggle(id).ok)
	var snapshot: Dictionary = equipment.to_snapshot()
	assert_true(equipment.restore(snapshot).ok)
	assert_almost_eq(equipment.armor(), 0.3, 0.00001)
	var invalid := snapshot.duplicate(true)
	invalid["body"] = "cloak"
	assert_false(equipment.restore(invalid).ok)
	assert_eq(equipment.to_snapshot(), snapshot)
	invalid = snapshot.duplicate(true)
	invalid["outer"] = "not_owned"
	assert_false(equipment.restore(invalid).ok)
	assert_eq(equipment.to_snapshot(), snapshot)


func test_direct_hits_apply_armor_before_injury_thresholds_but_continuous_damage_does_not_wear(
) -> void:
	if equipment == null:
		return
	_give(&"hide_vest", &"vest")
	assert_true(equipment.toggle(&"vest").ok)
	var state := SurvivalState.new()
	var injuries := InjuryService.new(state)
	injuries.set("equipment", equipment)
	assert_true(injuries.receive_hit(18.0, false, true).ok)
	assert_eq(state.health, 86.5)
	assert_eq(state.sprain_minutes, 0.0, "护甲后的伤害未达扭伤门槛")
	assert_eq(inventory.get_item(&"pack", &"vest").durability, 119.0)
	assert_true(injuries.receive_hit(14.0, true).ok)
	assert_eq(state.bleeding_layers(), 0)
	state.hydration = 0.0
	var survival := SurvivalSystem.new(state, SurvivalRules.new())
	survival.advance(0.0, 10.0, &"idle", {"temperature": 26.0, "clothing": &"ordinary"})
	assert_eq(inventory.get_item(&"pack", &"vest").durability, 118.0)


func test_restore_rejects_missing_player_inventory_even_with_empty_equipment() -> void:
	if equipment == null:
		return
	var empty_inventory := InventoryService.new(registry)
	var empty_gear: Variant = load(SCRIPT).new(empty_inventory)
	var result: OperationResult = empty_gear.restore({"body": "", "outer": "", "pack": ""})
	assert_not_null(result, "坏档缺少背包应返回失败，不得中断恢复入口")
	if result != null:
		assert_false(result.ok)


func test_hit_wears_worn_armor_even_while_a_repair_reserves_the_instance() -> void:
	if equipment == null:
		return
	_give(&"rain_cloak", &"cloak", 30.0)
	assert_true(equipment.toggle(&"cloak").ok)
	var locks := ReservationService.new(inventory)
	var action := PersonalActionState.new(&"craft", &"player_1", &"", 12.0)
	var lines: Array[Dictionary] = [
		{
			"source_container_id": "pack",
			"material_instance_id": "cloak",
			"quantity": 1,
			"action_id": String(action.action_id)
		}
	]
	assert_true(locks.start(action, lines).ok)
	assert_eq(inventory.available_quantity(&"pack", &"cloak"), 0)
	assert_eq(equipment.absorb_hit(20.0), 19.0)
	assert_eq(inventory.get_item(&"pack", &"cloak").durability, 29.0)
	locks.release_unsettled(action.action_id)
	assert_eq(inventory.available_quantity(&"pack", &"cloak"), 1)
	assert_true(equipment.is_equipped(&"cloak"))
