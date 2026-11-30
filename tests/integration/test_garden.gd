extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const LEGACY_WORLD := preload("res://tests/fixtures/legacy_world.gd")
const SITE := Vector2i(250, 412)


func _visit(s: GameSession, id: StringName) -> void:
	var entity := s.world_state.entities.get_entity(id)
	s.player.position = entity.position
	assert_true(s.inspect_target(id).ok, String(id))


func test_ranger_cache_cancel_resume_and_partial_loot_keep_bow_reward_once() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	_visit(s, &"archive_z02_a")
	s._journal.dismiss()
	assert_false(s.expedition.has_plan(&"bp_bow"))
	# Fill real pack slots; cached cloth can merge, but its seeds need a free slot.
	var inv := s.supplies.inventory
	var pack := inv.get_inventory(&"pack")
	for index: int in range(pack.slot_limit - pack.stacks.size()):
		var knife := ItemStack.new()
		knife.instance_id = StringName("ranger_capacity_%d" % index)
		knife.definition_id = &"stone_knife"
		knife.durability = s.definitions.get_definition(&"stone_knife").max_durability
		assert_true(inv.add(&"pack", knife).ok)
	var before: Array = inv.to_snapshot().inventories
	_visit(s, &"ranger_cache")
	s.advance_simulation(0.75)
	s.player.position += Vector2.RIGHT
	s.advance_simulation(0.1)
	assert_null(s.supplies.active, "移动取消不能提前结算埋箱")
	assert_false(s.world_state.entities.get_entity(&"ranger_cache").opened)
	assert_false(s.expedition.has_plan(&"bp_bow"))
	assert_false(s.expedition.done(&"s_01"))
	assert_eq(inv.to_snapshot().inventories, before)
	_visit(s, &"ranger_cache")
	s.advance_simulation(0.75)
	var action := s.supplies.active.action_id
	# 0.75现实秒=0.5游戏分钟；余1.5游戏分钟=2.25现实秒。
	assert_almost_eq(s.supplies.locks.get_action(action).remaining_duration, 1.5, 0.000001)
	assert_true(app.save_game("quick").ok)
	assert_eq(app.saves.read_slot(1, "quick").state.active, String(action))
	assert_true(app.load_game("quick").ok)
	assert_not_same(app.active_session, s)
	s = app.active_session
	s.set_process(false)
	inv = s.supplies.inventory
	assert_eq(s.supplies.active.action_id, action)
	assert_almost_eq(s.supplies.locks.get_action(action).remaining_duration, 1.5, 0.000001)
	s.advance_simulation(2.2)
	assert_false(s.world_state.entities.get_entity(&"ranger_cache").opened)
	assert_false(s.expedition.has_plan(&"bp_bow"))
	s.advance_simulation(0.1)
	assert_null(s.supplies.active)
	assert_true(s.world_state.entities.get_entity(&"ranger_cache").opened)
	assert_true(s.expedition.done(&"s_01"))
	assert_eq(s.expedition.read_notes.count(&"bp_bow"), 1)
	assert_eq(inv.get_item(&"ranger_cache", &"ranger_cache_seed").quantity, 4)
	assert_eq(s.held_items.take_all_items().code, &"partial_transfer")
	assert_eq(inv.get_item(&"ranger_cache", &"ranger_cache_seed").quantity, 4)
	assert_null(inv.get_item(&"ranger_cache", &"ranger_cache_cloth"))
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"cloth", 0), 6)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"seed", 0), 0)
	s.close_inventory()
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	inv = s.supplies.inventory
	assert_eq(inv.get_item(&"ranger_cache", &"ranger_cache_seed").quantity, 4)
	assert_true(s.inspect_target(&"ranger_cache").ok)
	assert_null(s.supplies.active, "已开缓存重看不重新计时或生成物资")
	assert_true(inv.remove(&"pack", &"ranger_capacity_0", 1).ok)
	assert_true(s.held_items.take_all_items().ok)
	assert_true(inv.get_inventory(&"ranger_cache").stacks.is_empty())
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"seed", 0), 4)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"cloth", 0), 6)
	s.close_inventory()
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	assert_true(s.inspect_target(&"ranger_cache").ok)
	assert_eq(s.held_items.take_all_items().code, &"nothing_to_take")
	assert_eq(s.expedition.read_notes.count(&"bp_bow"), 1)
	assert_true(s.expedition.done(&"s_01"))
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"seed", 0), 4)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"cloth", 0), 6)
	await get_tree().process_frame


func test_from_rangers_cache_to_watered_bed_harvest_meal_and_seeds() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	app.get_node("MainMenu/%StartButton").pressed.emit()
	var s: GameSession = app.active_session
	var plan := s.definitions.get_definition(&"b_garden") as BuildingDefinition
	assert_not_null(plan, "建造菜单需要有可用的四穴种植床")
	if plan == null:
		return
	for id: StringName in [&"coast_wood_01", &"coast_fiber_01", &"archive_z02_a"]:
		_visit(s, id)
	s._journal.dismiss()
	_visit(s, &"ranger_cache")
	s.advance_simulation(3.1)
	assert_true(s.expedition.done(&"s_01"))
	assert_true(s.expedition.has_plan(&"bp_bow"))
	assert_true(s.transfer_item(&"ranger_cache", &"ranger_cache_seed", 4).ok)
	s.close_inventory()
	s.player.position = s.grid.cell_to_world(SITE + Vector2i(0, 2))
	assert_true(s.start_building(&"b_garden", SITE, 0).ok)
	s.advance_simulation(22.6)
	assert_eq(s.buildings.facilities.size(), 1, s._message.text)
	if s.buildings.facilities.is_empty():
		return
	var bed: BuildingState = s.buildings.facilities.values()[0]
	var id := bed.instance_id
	var art: Sprite2D = s._island.get_node("Objects/" + String(id) + "/Visual")
	var plant: Sprite2D = art.get_child(0)
	_visit(s, id)
	var plots: Control = s.get_node("%CampControls/%Plots")
	assert_true(plots.is_visible_in_tree())
	assert_eq(plots.get_child_count(), 4)
	plots.get_child(0).pressed.emit()
	assert_eq(plant.frame, GardenBed.Stage.SPROUT)
	assert_eq(art.get_child(1).frame, GardenBed.Stage.EMPTY)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"ranger_cache_seed").quantity, 3)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"start_canteen").liquid_volume_l, 0.0)
	plots.get_child(1).pressed.emit()
	assert_eq(s.supplies.inventory.get_item(&"pack", &"ranger_cache_seed").quantity, 3, "缺水不可吞种子")
	assert_string_contains(s._camp.get_node("%Stock").text, "清水")
	s._camp.dismiss()
	s.facilities.advance(1600.0, -1)
	_visit(s, id)
	assert_string_contains(plots.get_child(0).text, "缺水")
	s._camp.dismiss()
	assert_true(app.save_game("quick").ok)
	var restored: OperationResult = app.load_game("quick")
	assert_true(restored.ok, String(restored.code))
	if not restored.ok:
		return
	s = app.active_session
	_visit(s, id)
	plots = s.get_node("%CampControls/%Plots")
	art = s._island.get_node("Objects/" + String(id) + "/Visual")
	plant = art.get_child(0)
	assert_eq(plant.frame, GardenBed.Stage.DRY)
	assert_true(s._camp.get_node("%Preview").is_visible_in_tree())
	assert_eq(s._camp.get_node("%Preview").texture, art.texture)
	assert_string_contains(plots.get_child(0).text, "缺水")
	assert_true(s.supplies.liquids.fill(&"start_canteen", &"clean_water", 0.25).ok)
	plots.get_child(0).pressed.emit()
	assert_eq(s.supplies.inventory.get_item(&"pack", &"start_canteen").liquid_volume_l, 0.0)
	s._camp.dismiss()
	s.facilities.advance(1439.0, -1)
	_visit(s, id)
	assert_false("成熟" in str(plots.get_child(0).text) and "收获" in str(plots.get_child(0).text))
	s._camp.dismiss()
	s.facilities.advance(1.0, -1)
	_visit(s, id)
	assert_string_contains(plots.get_child(0).text, "收获")
	assert_eq(plant.frame, GardenBed.Stage.RIPE)
	plots.get_child(0).pressed.emit()
	assert_eq(plant.frame, GardenBed.Stage.EMPTY)
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"seed"], 5)
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"root_crop"], 4)
	s._camp.dismiss()
	var root: ItemStack
	for stack: ItemStack in s.supplies.inventory.get_inventory(&"pack").stacks:
		if stack.definition_id == &"root_crop":
			root = stack
	assert_eq(root.freshness_remaining_game_minutes, 4320.0)
	s.survival_state.satiety = 20
	s.open_inventory()
	assert_true(s.use_item(root.instance_id).ok)
	s.advance_simulation(1.6)
	assert_gt(s.survival_state.satiety, 31.8)
	await get_tree().process_frame


func test_twelfth_successful_grass_patch_restores_seed_after_restart() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var patches: Array[StringName] = []
	for entity: WorldEntityState in s.world_state.entities.get_all():
		if String(entity.instance_id).begins_with("forest_grass_"):
			patches.append(entity.instance_id)
	assert_eq(patches.size(), 12, "十二处林草可在失种后重取种源")
	if patches.size() != 12:
		return
	for i: int in 11:
		_visit(s, patches[i])
		assert_eq(s.inspect_target(patches[i]).code, &"depleted")
	assert_false(s.supplies.crafting.ingredient_counts(&"").has(&"seed"))
	assert_true(app.save_game("quick").ok)
	var restored: OperationResult = app.load_game("quick")
	assert_true(restored.ok, String(restored.code))
	if not restored.ok:
		return
	s = app.active_session
	_visit(s, patches[11])
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"seed"], 1)
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"fiber"], 24)
	assert_eq(
		s.world_state.entities.get_entity(patches[11]).regrow_at,
		s.world_clock.game_minutes + 2880.0
	)
	await get_tree().process_frame


func test_rain_waters_only_the_due_day_and_rot_leaves_seed_to_replant() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var bed := GardenBed.new()
	assert_true(bed.restore([[0.0, false], [1439.5, false], [2880.0, true], [-1.0, false]]))
	bed.advance(0.5, true)
	assert_eq(bed.stage(1), GardenBed.Stage.DRY, "播种当日的雨不能预付次日")
	bed.advance(1440, false)
	assert_eq(bed.age[0], 1440.0)
	assert_eq(bed.age[1], 1440.0)
	bed.advance(1, true)
	bed.advance(1439, false)
	assert_eq(bed.stage(0), GardenBed.Stage.RIPE)
	assert_eq(bed.stage(1), GardenBed.Stage.RIPE)
	assert_eq(bed.stage(3), GardenBed.Stage.EMPTY)
	var resumed := GardenBed.new()
	assert_true(resumed.restore(bed.to_snapshot()))
	resumed.advance(1439.4, false)
	assert_eq(resumed.stage(2), GardenBed.Stage.RIPE)
	resumed.advance(0.1, false)
	assert_eq(resumed.stage(2), GardenBed.Stage.ROTTEN)
	var inv := s.supplies.inventory
	var pack: InventoryState = inv._inventories[&"pack"]
	pack.slot_limit = pack.stacks.size() + 1
	assert_false(resumed.tend(2, inv, s.supplies.locks).ok, "只够一个槽，腐食和种子都应留在地里")
	assert_eq(resumed.stage(2), GardenBed.Stage.ROTTEN)
	assert_false(s.supplies.crafting.ingredient_counts(&"").has(&"seed"))
	pack.slot_limit = 24
	assert_true(resumed.tend(2, inv, s.supplies.locks).ok)
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"spoiled_food"], 2)
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"seed"], 1)
	assert_true(resumed.tend(2, inv, s.supplies.locks).ok)
	assert_eq(resumed.stage(2), GardenBed.Stage.SPROUT)
	assert_false(resumed.restore([[1441, false], [-1, false], [-1, false], [-1, false]]))
	await get_tree().process_frame


func test_thirty_days_of_garden_harvest_and_replanting_with_a_metered_water_supply() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var inv := s.supplies.inventory
	var seed := ItemStack.new()
	seed.instance_id = &"garden_stock"
	seed.definition_id = &"seed"
	seed.quantity = 4
	assert_true(inv.add(&"pack", seed).ok)
	var bed := GardenBed.new()
	var roots_total := 0
	var water_total := 0.0
	for season: int in 15:
		for plot: int in 4:
			if not (season == 0 and plot == 0):
				assert_true(s.supplies.liquids.fill(&"start_canteen", &"clean_water", 0.5).ok)
			water_total += 0.5
			assert_true(bed.tend(plot, inv, s.supplies.locks).ok)
		bed.advance(1440, false)
		for plot: int in 4:
			assert_true(s.supplies.liquids.fill(&"start_canteen", &"clean_water", 0.25).ok)
			water_total += 0.25
			assert_true(bed.tend(plot, inv, s.supplies.locks).ok)
		bed.advance(1440, false)
		for plot: int in 4:
			assert_true(bed.tend(plot, inv, s.supplies.locks).ok)
		for stack: ItemStack in inv.get_inventory(&"pack").stacks:
			if stack.definition_id == &"root_crop":
				roots_total += stack.quantity
				assert_true(inv.remove(&"pack", stack.instance_id, stack.quantity).ok)
	assert_eq(roots_total, 240)
	assert_eq(water_total, 45.0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"seed"], 64)
	await get_tree().process_frame


func test_v7_disk_save_adds_plants_once_and_preserves_supplies_camp_and_journal() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	for id: StringName in [&"coast_wood_01", &"coast_fiber_01"]:
		_visit(s, id)
	s.player.position = s.grid.cell_to_world(SITE + Vector2i(0, 2))
	assert_true(s.start_building(&"b_lean_to", SITE, 0).ok)
	s.advance_simulation(22.6)
	assert_eq(s.buildings.facilities.size(), 1)
	_visit(s, &"coast_crate_01")
	s.advance_simulation(3.1)
	assert_true(s.transfer_item(&"coast_crate_01", &"start_match", 1).ok)
	s.close_inventory()
	_visit(s, &"archive_z02_a")
	s._journal.dismiss()
	s.player.position = s.grid.cell_to_world(SITE + Vector2i(0, 2))
	s.open_inventory()
	assert_true(s.use_item(&"start_canteen").ok)
	s.advance_simulation(1.6)
	var legacy := SessionRestorer.capture(s)
	legacy.world.erase("grass_since_seed")
	legacy.world.entities = legacy.world.entities.filter(
		func(e: Dictionary) -> bool:
			return (
				e.id != "ranger_cache"
				and not String(e.id).begins_with("forest_grass_")
				and not String(e.id).begins_with("forest_herb_")
				and e.id != "water_treatment_rack"
				and not String(e.id).begins_with("ridge_ore_")
				and not String(e.id).begins_with("quarry_ore_")
				and not String(e.id).begins_with("drift_")
				and e.kind != "fish_anchor"
				and e.id not in ["charcoal_toolboard", "east_dock_box"]
			)
	)
	legacy.supplies.inventory.inventories = legacy.supplies.inventory.inventories.filter(
		func(i: Dictionary) -> bool: return i.container_id != "ranger_cache"
	)
	LEGACY_WORLD.remove_medical_caches(legacy)
	LEGACY_WORLD.remove_post_v19_world_content(legacy)
	var expected_ids := LEGACY_WORLD.expected_entity_ids(legacy, s.island_layout)
	assert_true(app.saves.write_slot(1, "manual_1", legacy).ok)
	var path: String = app.saves.slot_path(1, "manual_1")
	var envelope: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var header: Dictionary = JSON.parse_string(envelope.body)
	header.content_version = 7
	var body := JSON.stringify(header, "", true, true)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"body": body, "sha256": body.sha256_text()}))
	file.close()
	assert_eq(app.saves.read_slot(1, "manual_1").content_version, 7)
	var loaded: OperationResult = app.load_game("manual_1")
	assert_true(loaded.ok, String(loaded.code))
	if not loaded.ok:
		return
	s = app.active_session
	var restored := SessionRestorer.capture(s)
	assert_eq(restored.world_id, legacy.world_id)
	assert_eq(restored.minutes, legacy.minutes)
	assert_eq(restored.facilities, legacy.facilities)
	for key: String in legacy.expedition:
		assert_eq(restored.expedition[key], legacy.expedition[key], key)
	assert_eq(restored.survival, legacy.survival)
	for old: Dictionary in legacy.supplies.inventory.inventories:
		assert_eq(
			s.supplies.inventory.get_inventory(StringName(old.container_id)).to_snapshot(), old
		)
	for old: Dictionary in legacy.world.entities:
		assert_has(restored.world.entities, old, "旧采集冷却、已搜索容器与手记均保留")
	assert_eq(LEGACY_WORLD.entity_ids(restored), expected_ids)
	assert_eq(s.world_state.grass_since_seed, 0)
	assert_eq(s.supplies.inventory.get_item(&"ranger_cache", &"ranger_cache_seed").quantity, 4)
	assert_eq(s.supplies.inventory.get_item(&"ranger_cache", &"ranger_cache_cloth").quantity, 4)
	_visit(s, &"ranger_cache")
	s.advance_simulation(3.1)
	assert_true(s.transfer_item(&"ranger_cache", &"ranger_cache_seed", 1).ok)
	s.close_inventory()
	var before_save := LEGACY_WORLD.entity_ids(SessionRestorer.capture(s))
	assert_true(app.save_game("manual_1").ok)
	assert_eq(app.saves.read_slot(1, "manual_1").content_version, SaveRepository.CONTENT_VERSION)
	assert_eq(app.saves.read_slot(1, "manual_1", true).content_version, 7)
	loaded = app.load_game("manual_1")
	assert_true(loaded.ok, String(loaded.code))
	if not loaded.ok:
		return
	s = app.active_session
	var final := SessionRestorer.capture(s)
	assert_eq(LEGACY_WORLD.entity_ids(final), before_save, "当前格式二次读回须保留采集期间新增的演员")
	assert_eq(s.supplies.inventory.get_item(&"ranger_cache", &"ranger_cache_seed").quantity, 3)
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"seed"], 1)
	assert_true(s.expedition.done(&"s_01"))
	await get_tree().process_frame


func test_full_pack_keeps_twelfth_grass_seed_available_after_reload() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	for number: int in range(1, 12):
		_visit(s, StringName("forest_grass_%02d" % number))
	var inv := s.supplies.inventory
	var capacity := inv.get_inventory(&"pack").slot_limit
	var first_knife := StringName("capacity_knife_%d" % inv.get_inventory(&"pack").stacks.size())
	while inv.get_inventory(&"pack").stacks.size() < capacity:
		var knife := ItemStack.new()
		knife.definition_id = &"stone_knife"
		knife.instance_id = StringName(
			"capacity_knife_%d" % inv.get_inventory(&"pack").stacks.size()
		)
		knife.durability = s.definitions.get_definition(&"stone_knife").max_durability
		var added := inv.add(&"pack", knife)
		assert_true(added.ok, String(added.code))
		if not added.ok:
			return
	var before := inv.to_snapshot()
	var last := s.world_state.entities.get_entity(&"forest_grass_12")
	s.player.position = last.position
	assert_eq(s.inspect_target(last.instance_id).code, &"no_capacity")
	assert_eq(inv.to_snapshot(), before, "纤维虽可叠入，种子无空格时整批都不能取走")
	assert_eq(s.world_state.grass_since_seed, 11)
	assert_false(last.depleted)
	assert_eq(last.regrow_at, -1.0)
	assert_true(app.save_game("quick").ok)
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, String(loaded.code))
	if not loaded.ok:
		return
	s = app.active_session
	inv = s.supplies.inventory
	assert_eq(s.world_state.grass_since_seed, 11)
	assert_eq(s.inspect_target(&"forest_grass_12").code, &"no_capacity")
	assert_eq(inv.to_snapshot(), before)
	assert_true(inv.remove(&"pack", first_knife, 1).ok)
	assert_true(s.inspect_target(&"forest_grass_12").ok)
	assert_eq(s.world_state.grass_since_seed, 0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"fiber"], 24)
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"seed"], 1)
	last = s.world_state.entities.get_entity(&"forest_grass_12")
	assert_true(last.depleted)
	assert_eq(last.regrow_at, s.world_clock.game_minutes + 2880.0)
	assert_eq(s.inspect_target(last.instance_id).code, &"depleted")
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"seed"], 1)
	await get_tree().process_frame
