extends "res://addons/gut/test.gd"

const CONTENTS_PATH := "res://src/building/facility_contents.gd"
const F := preload("res://tests/fixtures/inventory_fixture.gd")
var registry: DefinitionRegistry
var inventory: InventoryService
var locks: ReservationService
var contents: Variant


func before_each() -> void:
	contents = null
	assert_true(FileAccess.file_exists(CONTENTS_PATH), "设施清空与回收服务尚未实现")
	if not FileAccess.file_exists(CONTENTS_PATH):
		return
	registry = DefinitionRegistry.new()
	assert_true(registry.load_catalog(load("res://data/catalog.tres")).ok)
	inventory = InventoryService.new(registry)
	assert_true(inventory.register_inventory(F.container(&"pack", 24, 0.0)).ok)
	locks = ReservationService.new(inventory)
	contents = load(CONTENTS_PATH).new(registry, inventory, locks)


func test_all_nineteen_facilities_start_empty_and_expose_only_owned_containers() -> void:
	if contents == null:
		return
	var count := 0
	for definition: Resource in registry._definitions.values():
		if not definition is BuildingDefinition:
			continue
		count += 1
		var facility := _facility(definition.definition_id)
		assert_true(contents.is_empty(facility), String(definition.definition_id))
		assert_eq(contents.items(facility), [])
		assert_eq(contents.liquids(facility), [])
		var expected := 0
		if definition.storage_slots > 0 or facility.fish_trap != null:
			expected = 1
		if facility.kiln != null or facility.smoker != null or facility.snare != null:
			expected = 2
		assert_eq(contents.inventory_ids(facility).size(), expected)
	assert_eq(count, 19)


func test_chest_and_all_producer_stores_recover_on_ruins_without_other_container_access() -> void:
	if contents == null:
		return
	assert_true(inventory.register_inventory(F.container(&"other")).ok)
	assert_true(inventory.add(&"other", F.stack(&"outsider", &"wood")).ok)
	for kind: StringName in [&"b_chest", &"b_kiln", &"b_smoker", &"b_fish_trap", &"b_snare"]:
		var facility := _facility(kind)
		facility.health = 0.0
		for id: StringName in contents.inventory_ids(facility):
			var material := &"wood"
			if facility.kiln != null and id == facility.kiln.output_id:
				material = &"charcoal"
			if facility.smoker != null and id == facility.smoker.output_id:
				material = &"smoked_fish"
			if facility.fish_trap != null:
				material = &"raw_fish"
			if facility.snare != null:
				material = &"berry" if id == facility.snare.bait_id else &"raw_meat"
			var stack := F.stack(StringName(String(id) + "_stack"), material, 2)
			var definition: ItemDefinition = registry.get_definition(material)
			if definition.shelf_life_game_minutes > 0.0:
				stack.freshness_remaining_game_minutes = 120.0
			assert_true(inventory.add(id, stack).ok)
		assert_false(contents.is_empty(facility))
		var before := inventory.to_snapshot()
		var rows: Array[Dictionary] = contents.items(facility)
		assert_eq(inventory.to_snapshot(), before, "查询不增删实体库存")
		for row: Dictionary in rows:
			assert_eq(row.kind, &"inventory")
			assert_eq(row.available, 2)
			assert_false(row.batch)
			var original := inventory.get_item(row.source, row.instance).to_snapshot()
			assert_true(contents.recover(facility, row.kind, row.source, row.instance, 2).ok)
			if row.definition in [&"smoked_fish", &"raw_fish", &"raw_meat", &"berry"]:
				assert_eq(inventory.get_item(&"pack", row.instance).to_snapshot(), original)
		assert_true(contents.is_empty(facility))
		assert_false(contents.recover(facility, &"inventory", &"other", &"outsider", 1).ok)
	assert_eq(inventory.get_item(&"other", &"outsider").quantity, 1)


func test_stop_releases_kiln_and_entire_smoker_queue_without_consuming_inputs() -> void:
	if contents == null:
		return
	var kiln := _facility(&"b_kiln")
	assert_true(inventory.add(kiln.kiln.input_id, F.stack(&"logs", &"wood", 6)).ok)
	assert_true(kiln.kiln.start(&"r_charcoal").ok)
	assert_eq(contents.items(kiln)[0].available, 0)
	assert_true(contents.stop(kiln).ok)
	assert_eq(kiln.kiln.action_id, &"")
	assert_eq(inventory.available_quantity(kiln.kiln.input_id, &"logs"), 6)
	var smoker := _facility(&"b_smoker")
	for spec: Array in [[&"raw_fish", 6], [&"salt", 3], [&"wood", 6]]:
		var stack := F.stack(spec[0], spec[0], spec[1])
		if spec[0] == &"raw_fish":
			stack.freshness_remaining_game_minutes = 720.0
		assert_true(inventory.add(smoker.smoker.input_id, stack).ok)
	for index: int in 3:
		assert_true(smoker.smoker.enqueue(&"r_smoke_fish").ok)
	smoker.health = 0.0
	assert_true(contents.stop(smoker).ok)
	assert_eq(smoker.smoker.queue.size(), 0)
	assert_eq(inventory.available_quantity(smoker.smoker.input_id, &"raw_fish"), 6)
	assert_eq(inventory.available_quantity(smoker.smoker.input_id, &"salt"), 3)
	assert_eq(inventory.available_quantity(smoker.smoker.input_id, &"wood"), 6)
	assert_true(inventory._reservations.is_empty())


func test_fire_recovers_only_whole_unburned_wood_once_and_requires_extinguishing() -> void:
	if contents == null:
		return
	var fire := _facility(&"b_firepit")
	fire.fuel_minutes = 150.0
	fire.lit = true
	assert_eq(contents.items(fire)[0].quantity, 2)
	assert_eq(contents.items(fire)[0].available, 0)
	assert_false(contents.recover(fire, &"firewood", &"", &"", 2).ok)
	assert_true(contents.stop(fire).ok)
	assert_eq(fire.fuel_minutes, 150.0)
	assert_true(contents.recover(fire, &"firewood", &"", &"", 2).ok)
	assert_eq(fire.fuel_minutes, 30.0)
	assert_eq(_pack_count(&"wood"), 2)
	assert_eq(contents.items(fire), [])
	assert_false(contents.recover(fire, &"firewood", &"", &"", 1).ok)
	assert_false(contents.is_empty(fire))
	assert_eq(contents.discard_remainders(fire, false).code, &"confirmation_required")
	assert_eq(fire.fuel_minutes, 30.0)
	assert_true(contents.discard_remainders(fire, true).ok)
	assert_true(contents.is_empty(fire))
	assert_eq(_pack_count(&"wood"), 2)
	assert_eq(contents.discard_remainders(fire, true).code, &"nothing_to_discard")


func test_distiller_and_trap_stop_preserve_resources_and_release_reserved_last_units() -> void:
	if contents == null:
		return
	var distiller := _facility(&"b_distiller")
	distiller.distiller.input_l = 2.0
	distiller.distiller.fuel = 1
	assert_true(distiller.distiller.start().ok)
	assert_eq(contents.items(distiller)[0].available, 0)
	assert_false(contents.recover(distiller, &"charcoal", &"", &"", 1).ok)
	assert_true(contents.stop(distiller).ok)
	assert_eq(distiller.distiller.input_l, 2.0)
	assert_eq(distiller.distiller.fuel, 1)
	assert_eq(distiller.distiller.remaining, 0.0)
	assert_true(contents.recover(distiller, &"charcoal", &"", &"", 1).ok)
	var trap := _facility(&"b_fish_trap")
	trap.fish_trap.bait = 3
	assert_true(trap.fish_trap.start().ok)
	assert_eq(contents.items(trap)[0].available, 2)
	assert_false(contents.recover(trap, &"bait", &"", &"", 3).ok)
	assert_true(contents.recover(trap, &"bait", &"", &"", 2).ok)
	assert_true(contents.stop(trap).ok)
	assert_eq(trap.fish_trap.bait, 1)
	assert_eq(trap.fish_trap.remaining, FishTrapState.BATCH_MINUTES)
	assert_true(contents.recover(trap, &"bait", &"", &"", 1).ok)
	assert_true(contents.is_empty(trap))
	assert_eq(_pack_count(&"bait"), 3)


func test_full_pack_preserves_every_recoverable_resource() -> void:
	if contents == null:
		return
	inventory._inventories[&"pack"].slot_limit = 1
	assert_true(inventory.add(&"pack", F.stack(&"blocker", &"stone")).ok)
	var chest := _facility(&"b_chest")
	assert_true(inventory.add(chest.instance_id, F.stack(&"wood", &"wood", 2)).ok)
	var fire := _facility(&"b_firepit")
	fire.fuel_minutes = 120.0
	var distiller := _facility(&"b_distiller")
	distiller.distiller.fuel = 2
	var trap := _facility(&"b_fish_trap")
	trap.fish_trap.bait = 2
	var barrel := _facility(&"b_rain_barrel")
	barrel.barrel.salt_ready = true
	for facility: BuildingState in [chest, fire, distiller, trap, barrel]:
		var row: Dictionary = contents.items(facility)[0]
		var before: Array[Dictionary] = contents.items(facility)
		assert_eq(
			contents.recover(facility, row.kind, row.source, row.instance, row.quantity).code,
			&"no_capacity"
		)
		assert_eq(contents.items(facility), before)
	assert_eq(inventory.get_inventory(&"pack").stacks.size(), 1)


func test_mature_and_rotten_crops_are_atomic_batches_including_seeds_on_ruins() -> void:
	if contents == null:
		return
	var garden := _facility(&"b_garden")
	garden.health = 0.0
	garden.garden.age[0] = GardenBed.RIPE_AT
	garden.garden.watered[0] = 1
	garden.garden.age[1] = GardenBed.ROTTEN_AT
	garden.garden.watered[1] = 1
	garden.garden.age[2] = 0.0
	var rows: Array[Dictionary] = contents.items(garden)
	assert_eq(rows.size(), 2)
	assert_eq(rows[0].definition, &"root_crop")
	assert_eq(rows[1].definition, &"spoiled_food")
	assert_true(rows[0].batch)
	assert_false(contents.recover(garden, &"crop", &"", &"0", 1).ok)
	assert_false(contents.recover(garden, &"crop", &"", &"2", 4).ok)
	assert_false(contents.recover(garden, &"crop", &"", &"3", 4).ok)
	assert_false(contents.recover(garden, &"crop", &"", &"bad", 4).ok)
	inventory._inventories[&"pack"].slot_limit = 1
	assert_eq(contents.recover(garden, &"crop", &"", &"0", 4).code, &"no_capacity")
	assert_eq(_pack_count(&"seed"), 0)
	assert_eq(garden.garden.stage(0), GardenBed.Stage.RIPE)
	inventory._inventories[&"pack"].slot_limit = 24
	assert_true(contents.recover(garden, &"crop", &"", &"0", 4).ok)
	assert_true(contents.recover(garden, &"crop", &"", &"1", 2).ok)
	assert_eq(_pack_count(&"seed"), 3)
	assert_eq(_pack_count(&"root_crop"), 4)
	assert_eq(_pack_count(&"spoiled_food"), 2)
	assert_false(contents.is_empty(garden))
	assert_true(contents.discard_remainders(garden, true).ok)
	assert_true(contents.is_empty(garden))
	assert_eq(_pack_count(&"seed"), 3, "未成熟种子不能凭空回收")


func test_salt_requires_all_four_units_and_discard_never_destroys_whole_items() -> void:
	if contents == null:
		return
	var barrel := _facility(&"b_rain_barrel")
	barrel.barrel.salt_mode = true
	barrel.barrel.salt_ready = true
	barrel.barrel.sunny_minutes = 360.0
	assert_false(contents.is_empty(barrel))
	assert_eq(contents.discard_remainders(barrel, true).code, &"recover_items_first")
	assert_false(contents.recover(barrel, &"salt", &"", &"", 1).ok)
	assert_true(contents.recover(barrel, &"salt", &"", &"", 4).ok)
	assert_eq(_pack_count(&"salt"), 4)
	assert_true(contents.is_empty(barrel))
	var fire := _facility(&"b_firepit")
	fire.fuel_minutes = 90.0
	assert_eq(contents.discard_remainders(fire, true).code, &"recover_items_first")
	assert_eq(fire.fuel_minutes, 90.0)
	var chest := _facility(&"b_chest")
	assert_true(inventory.add(chest.instance_id, F.stack(&"wood", &"wood")).ok)
	assert_eq(contents.discard_remainders(chest, true).code, &"recover_items_first")
	assert_eq(inventory.get_item(chest.instance_id, &"wood").quantity, 1)


func test_liquid_queries_and_failed_draws_preserve_water_and_vessels() -> void:
	if contents == null:
		return
	assert_true(inventory.add(&"pack", F.stack(&"pot", &"clay_pot")).ok)
	var barrel := _facility(&"b_rain_barrel")
	barrel.health = 0.0
	barrel.barrel.water_l = 1.0
	assert_eq(contents.liquids(barrel)[0].definition, &"clean_water")
	assert_eq(contents.draw(barrel, &"barrel", &"pot", 1.25).code, &"insufficient_liquid")
	assert_eq(contents.draw(barrel, &"barrel", &"pot", 0.1).code, &"invalid_volume")
	assert_eq(barrel.barrel.water_l, 1.0)
	assert_true(contents.draw(barrel, &"barrel", &"pot", 0.25).ok)
	assert_eq(barrel.barrel.water_l, 0.75)
	var distiller := _facility(&"b_distiller")
	distiller.distiller.input_l = 3.0
	distiller.distiller.output_l = 1.0
	distiller.distiller.fuel = 1
	assert_true(distiller.distiller.start().ok)
	assert_eq(contents.liquids(distiller).size(), 2)
	assert_eq(contents.draw(distiller, &"input", &"pot", 1.0).code, &"mixed_liquids")
	assert_eq(contents.draw(distiller, &"input", &"pot", 1.25).code, &"reserved_items")
	assert_eq(distiller.distiller.input_l, 3.0)
	assert_true(contents.draw(distiller, &"output", &"pot", 1.0).ok)
	assert_eq(distiller.distiller.output_l, 0.0)
	assert_eq(contents.draw(barrel, &"barrel", &"pot", 1.0).code, &"insufficient_liquid")
	barrel.barrel.water_l = 2.0
	assert_eq(contents.draw(barrel, &"barrel", &"pot", 1.0).code, &"no_capacity")
	assert_eq(barrel.barrel.water_l, 2.0)


func test_discard_requires_stopped_production_and_clears_only_confirmed_remainders() -> void:
	if contents == null:
		return
	var distiller := _facility(&"b_distiller")
	distiller.distiller.input_l = 2.0
	distiller.distiller.fuel = 1
	assert_true(distiller.distiller.start().ok)
	assert_eq(contents.discard_remainders(distiller, true).code, &"production_running")
	assert_eq(distiller.distiller.input_l, 2.0)
	assert_true(contents.stop(distiller).ok)
	assert_eq(contents.discard_remainders(distiller, true).code, &"recover_items_first")
	assert_true(contents.recover(distiller, &"charcoal", &"", &"", 1).ok)
	assert_true(contents.discard_remainders(distiller, true).ok)
	assert_true(contents.is_empty(distiller))
	var barrel := _facility(&"b_rain_barrel")
	barrel.barrel.salt_mode = true
	barrel.barrel.water_l = 2.0
	barrel.barrel.sunny_minutes = 123.0
	assert_true(contents.discard_remainders(barrel, true).ok)
	assert_eq(barrel.barrel.sunny_minutes, 0.0)
	assert_true(contents.is_empty(barrel))


func test_queries_and_failures_emit_no_changes_and_success_refreshes_only_target() -> void:
	if contents == null:
		return
	watch_signals(contents)
	var garden := _facility(&"b_garden")
	watch_signals(garden.garden)
	garden.garden.age[0] = 1.0
	contents.is_empty(garden)
	contents.items(garden)
	contents.liquids(garden)
	contents.inventory_ids(garden)
	assert_signal_not_emitted(contents, "changed")
	assert_false(contents.recover(garden, &"crop", &"", &"0", 4).ok)
	assert_false(contents.discard_remainders(garden, false).ok)
	assert_signal_not_emitted(contents, "changed")
	assert_true(contents.stop(garden).ok)
	assert_signal_emit_count(contents, "changed", 1)
	assert_eq(garden.garden.age[0], 1.0, "停止作业保留未成熟植物")
	assert_true(contents.discard_remainders(garden, true).ok)
	assert_signal_emit_count(contents, "changed", 2)
	assert_signal_emitted_with_parameters(contents, "changed", [garden])
	assert_signal_emitted_with_parameters(
		garden.garden, "stage_changed", [0, GardenBed.Stage.EMPTY]
	)


func test_saltwater_barrel_and_distiller_can_recover_water_after_stop_on_ruins() -> void:
	if contents == null:
		return
	assert_true(inventory.add(&"pack", F.stack(&"pot", &"clay_pot")).ok)
	var barrel := _facility(&"b_rain_barrel")
	barrel.health = 0.0
	barrel.barrel.salt_mode = true
	barrel.barrel.water_l = 2.0
	barrel.barrel.sunny_minutes = 60.0
	assert_eq(contents.liquids(barrel)[0].definition, &"sea_water")
	assert_true(contents.draw(barrel, &"barrel", &"pot", 1.0).ok)
	assert_eq(barrel.barrel.sunny_minutes, 0.0)
	var distiller := _facility(&"b_distiller")
	distiller.health = 0.0
	distiller.distiller.input_l = 2.0
	distiller.distiller.fuel = 1
	assert_true(distiller.distiller.start().ok)
	assert_eq(contents.draw(distiller, &"input", &"pot", 1.0).code, &"reserved_items")
	assert_true(contents.stop(distiller).ok)
	assert_true(contents.draw(distiller, &"input", &"pot", 1.0).ok)
	assert_eq(distiller.distiller.input_l, 1.0)
	assert_eq(inventory.get_item(&"pack", &"pot").liquid_volume_l, 2.0)


func test_working_query_distinguishes_stored_resources_from_live_production() -> void:
	if contents == null:
		return
	assert_true(contents.has_method("is_working"), "UI 与恢复校验需要统一的纯作业查询")
	if not contents.has_method("is_working"):
		return
	var fire := _facility(&"b_firepit")
	fire.fuel_minutes = 30.0
	assert_false(contents.is_working(fire))
	fire.lit = true
	assert_true(contents.is_working(fire))
	var kiln := _facility(&"b_kiln")
	assert_true(inventory.add(kiln.kiln.input_id, F.stack(&"logs", &"wood", 6)).ok)
	assert_false(contents.is_working(kiln))
	assert_true(kiln.kiln.start(&"r_charcoal").ok)
	assert_true(contents.is_working(kiln))
	var smoker := _facility(&"b_smoker")
	assert_false(contents.is_working(smoker))
	smoker.smoker.queue.append(&"queued_action")
	assert_true(contents.is_working(smoker))
	var distiller := _facility(&"b_distiller")
	distiller.distiller.input_l = 1.0
	distiller.distiller.fuel = 1
	assert_false(contents.is_working(distiller))
	distiller.distiller.remaining = 1.0
	assert_true(contents.is_working(distiller))
	distiller.distiller.remaining = 0.0
	distiller.distiller.running = true
	assert_true(contents.is_working(distiller))
	var trap := _facility(&"b_fish_trap")
	trap.fish_trap.bait = 1
	assert_false(contents.is_working(trap))
	assert_true(trap.fish_trap.start().ok)
	assert_true(contents.is_working(trap))


func _facility(kind: StringName) -> BuildingState:
	var facility := BuildingState.new()
	facility.definition_id = kind
	facility.instance_id = StringName("test_" + String(kind))
	facility.health = 100.0
	var definition: BuildingDefinition = registry.get_definition(kind)
	if definition.storage_slots > 0:
		assert_true(inventory.register_inventory(F.container(facility.instance_id)).ok)
	match kind:
		&"b_kiln":
			facility.kiln = KilnState.new(facility.instance_id, inventory, locks)
			assert_true(facility.kiln.register_containers().ok)
		&"b_smoker":
			facility.smoker = SmokerState.new(facility.instance_id, inventory, locks)
			assert_true(facility.smoker.register_containers().ok)
		&"b_snare":
			facility.snare = SnareState.new(facility.instance_id, inventory, locks)
			assert_true(facility.snare.register_containers().ok)
		&"b_fish_trap":
			facility.fish_trap = FishTrapState.new(facility.instance_id, inventory, locks)
			assert_true(facility.fish_trap.register_output().ok)
		&"b_distiller":
			facility.distiller = DistillerState.new()
		&"b_rain_barrel":
			facility.barrel = RainBarrel.new()
		&"b_garden":
			facility.garden = GardenBed.new()
	return facility


func _pack_count(id: StringName) -> int:
	var count := 0
	for stack: ItemStack in inventory.get_inventory(&"pack").stacks:
		if stack.definition_id == id:
			count += stack.quantity
	return count
