extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const LEGACY_WORLD := preload("res://tests/fixtures/legacy_world.gd")
const SOUTH: Array[Vector2i] = [Vector2i(264, 423), Vector2i(268, 423), Vector2i(280, 422)]


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _available(s: GameSession) -> bool:
	var definition := s.definitions.get_definition(&"b_fish_trap")
	assert_not_null(definition, "需要可在浅水锚点建造的捕鱼笼")
	return definition != null


func _stock(s: GameSession, id: StringName, amount: int) -> StringName:
	var stack := ItemStack.new()
	stack.instance_id = s.supplies.inventory._new_instance_id()
	stack.definition_id = id
	stack.quantity = amount
	var definition: ItemDefinition = s.definitions.get_definition(id)
	if definition.shelf_life_game_minutes > 0:
		stack.freshness_remaining_game_minutes = definition.shelf_life_game_minutes
	assert_true(s.supplies.inventory.add(&"pack", stack).ok)
	return stack.instance_id


func _build(s: GameSession, cell: Vector2i, facing := 2, kind := &"b_fish_trap") -> StringName:
	var definition: BuildingDefinition = s.definitions.get_definition(kind)
	for material: StringName in definition.materials:
		_stock(s, material, definition.materials[material])
	var door := PlacementRules.entrance(PlacementRules.footprint(definition, cell, facing), facing)
	s.player.position = s.grid.cell_to_world(door)
	var result := s.start_building(kind, cell, facing)
	assert_true(result.ok, String(result.code))
	if not result.ok:
		return &""
	s.advance_simulation(definition.duration_game_minutes * 1.5 + 0.1)
	return s.buildings.facilities.keys().back()


func test_fish_traps_use_real_shallow_anchors_and_other_buildings_stay_on_land() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _available(s):
		return
	var anchors := s.world_state.entities.get_all().filter(
		func(e: WorldEntityState) -> bool: return e.kind == &"fish_anchor"
	)
	assert_eq(anchors.size(), 8)
	for anchor: WorldEntityState in anchors:
		var cell := s.grid.world_to_cell(anchor.position)
		assert_eq(s.grid.terrain_at(cell), WorldGrid.Terrain.SHALLOW_WATER)
		assert_false(
			s.buildings.rules.navigation.get_path(s.island_layout.spawn_cell, cell).is_empty()
		)
	var def: BuildingDefinition = s.definitions.get_definition(&"b_fish_trap")
	assert_eq(
		s.buildings.rules.evaluate(def, Vector2i(250, 412), 2, Vector2i(250, 411)).code,
		&"needs_fishing_anchor"
	)
	assert_false(
		(
			s
			. buildings
			. rules
			. evaluate(
				s.definitions.get_definition(&"b_firepit"), SOUTH[0], 2, SOUTH[0] + Vector2i.UP
			)
			. ok
		)
	)
	var id := _build(s, SOUTH[0])
	if id == &"":
		return
	assert_false(s.buildings.rules.evaluate(def, SOUTH[0], 2, SOUTH[0] + Vector2i.UP).ok)
	var target := s.interaction.nearest_target(s.grid.cell_to_world(SOUTH[0]))
	assert_eq(target.instance_id, id, "建好的笼子必须接到交互，锚点不能抢占")
	assert_true(s.inspect_target(id).ok)
	assert_true(s.get_node("%CampControls").visible)
	await get_tree().process_frame


func test_bait_catching_capacity_and_regional_midnight_budget() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _available(s):
		return
	var traps: Array = []
	for cell: Vector2i in SOUTH:
		var id := _build(s, cell)
		if id == &"":
			return
		var trap: Variant = s.buildings.facilities[id].get("fish_trap")
		_stock(s, &"bait", 4)
		for index: int in 4:
			assert_true(trap.add_bait().ok)
		assert_true(trap.start().ok)
		traps.append(trap)
	s.facilities.call("advance_fishing", 1200.0, 0.0)
	var counts := 0
	for trap: Variant in traps:
		counts += trap.catch_count()
	assert_eq(counts, 8, "三座笼子不能绕过每日区域总量")
	assert_eq(s.world_state.call("fish_available", &"潮白湾", 1200.0), 0)
	s.facilities.call("advance_fishing", 240.0, 1200.0)
	counts = 0
	for trap: Variant in traps:
		counts += trap.catch_count()
		assert_lte(trap.catch_count(), 4)
	assert_eq(counts, 11, "跨午夜只记新日期的产出，不重发昨天的鱼")
	assert_eq(s.world_state.call("fish_available", &"潮白湾", 1440.0), 5)
	assert_eq(s.world_state.call("fish_available", &"黑潮入海口", 1440.0), 8)


func test_fishing_buttons_pause_mid_batch_reload_collect_and_cook() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _available(s):
		return
	var id := _build(s, SOUTH[0])
	if id == &"":
		return
	_stock(s, &"shellfish", 1)
	s.open_crafting()
	assert_true(s.start_crafting(&"r_bait").ok)
	s.advance_simulation(3.1)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"bait", 0), 3)
	assert_true(s.inspect_target(id).ok)
	var panel: Control = s.get_node("%CampControls").find_child("FishTrapPanel", true, false)
	assert_not_null(panel)
	var art: Sprite2D = s._island.get_node("Objects/" + String(id) + "/Visual")
	panel.get_node("Bait/Add").pressed.emit()
	assert_eq(art.frame, 0, "放饵后仍未布笼")
	panel.get_node("Work/Start").pressed.emit()
	assert_eq(art.frame, 1, "开始捕鱼后应显示已布笼")
	var preview: TextureRect = s._camp.get_node("%Preview")
	assert_true(preview.is_visible_in_tree())
	assert_eq((preview.texture as AtlasTexture).region.position.x, 32.0)
	var trap: Variant = s.buildings.facilities[id].get("fish_trap")
	assert_eq(trap.bait, 1)
	s.advance_simulation(540.0)
	assert_eq(trap.remaining, 360.0, "面板暂停时不能捕鱼")
	s._camp.dismiss()
	s.advance_simulation(270.0)
	assert_almost_eq(trap.remaining, 180.0, 0.00001)
	assert_true(app.save_game("quick").ok)
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, String(loaded.code))
	if not loaded.ok:
		return
	s = app.active_session
	s.set_process(false)
	trap = s.buildings.facilities[id].get("fish_trap")
	art = s._island.get_node("Objects/" + String(id) + "/Visual")
	assert_eq(art.frame, 1, "恢复半程捕鱼后应立即显示布笼")
	assert_almost_eq(trap.remaining, 180.0, 0.00001)
	s.advance_simulation(270.0)
	assert_eq(trap.bait, 0)
	assert_eq(trap.catch_count(), 1)
	assert_eq(art.frame, 2, "可取渔获优先于继续运行的标记")
	var caught: ItemStack = s.supplies.inventory.get_inventory(trap.output_id).stacks[0]
	assert_almost_eq(caught.freshness_remaining_game_minutes, 720.0, 0.00001)
	assert_true(s.inspect_target(id).ok)
	panel = s.get_node("%CampControls").find_child("FishTrapPanel", true, false)
	panel.get_node("Collect/All").pressed.emit()
	assert_eq(art.frame, 0, "取完且无剩饵后回到待饵状态")
	preview = s._camp.get_node("%Preview")
	assert_eq((preview.texture as AtlasTexture).region.position.x, 0.0, "收空时已打开的工位也应刷新")
	assert_eq(trap.catch_count(), 0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"raw_fish", 0), 1)
	s._camp.dismiss()
	s.open_inventory()
	assert_eq(s.use_item(caught.instance_id).code, &"confirm_unsafe_food")
	s.close_inventory()
	var fire_id := _build(s, Vector2i(250, 412), 0, &"b_firepit")
	_stock(s, &"wood", 2)
	_stock(s, &"match", 1)
	assert_true(s.inspect_target(fire_id).ok)
	assert_true(s.tend_campfire(fire_id).ok)
	assert_true(s.inspect_target(fire_id).ok)
	s.open_camp_kitchen()
	assert_true(s.start_crafting(&"r_fish").ok)
	s.advance_simulation(7.6)
	var fish: ItemStack
	for stack: ItemStack in s.supplies.inventory.get_inventory(&"pack").stacks:
		if stack.definition_id == &"cooked_fish":
			fish = stack
	assert_not_null(fish)
	if fish == null:
		return
	var food := s.survival_state.satiety
	var water := s.survival_state.hydration
	s.open_inventory()
	assert_true(s.use_item(fish.instance_id).ok)
	s.advance_simulation(1.6)
	assert_gt(s.survival_state.satiety, food + 23.8)
	assert_gt(s.survival_state.hydration, water + 1.8)
	assert_eq(s.survival_state.poison_minutes, 0.0)
	await get_tree().process_frame


func test_collecting_one_keeps_the_selected_catch_for_the_next_click() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build(s, SOUTH[0])
	var trap: FishTrapState = s.buildings.facilities[id].fish_trap
	for freshness: float in [120.0, 720.0]:
		var fish := ItemStack.new()
		fish.instance_id = s.supplies.inventory._new_instance_id()
		fish.definition_id = &"raw_fish"
		fish.freshness_remaining_game_minutes = freshness
		fish.quantity = 2
		assert_true(s.supplies.inventory.add(trap.output_id, fish).ok)
	assert_true(s.inspect_target(id).ok)
	var panel := s._camp.find_child("FishTrapPanel", true, false)
	var choice: OptionButton = panel.get_node("Items")
	assert_eq(choice.item_count, 2)
	choice.select(1)
	var selected: StringName = choice.get_item_metadata(1)
	panel.get_node("Collect/One").pressed.emit()
	assert_eq(choice.get_item_metadata(choice.selected), selected)
	assert_eq(s.supplies.inventory.get_item(trap.output_id, selected).quantity, 1)
	panel.get_node("Collect/All").pressed.emit()
	assert_null(s.supplies.inventory.get_item(trap.output_id, selected))
	assert_eq(trap.catch_count(), 2, "连续收取只拿选中的一组")


func test_full_pack_and_rotten_catch_keep_capacity_and_bait_can_be_recovered() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _available(s):
		return
	var id := _build(s, SOUTH[0])
	if id == &"":
		return
	var trap: Variant = s.buildings.facilities[id].get("fish_trap")
	_stock(s, &"bait", 2)
	assert_true(trap.add_bait().ok)
	assert_true(trap.add_bait().ok)
	assert_true(trap.start().ok)
	assert_true(trap.take_bait().ok)
	assert_eq(trap.take_bait().code, &"reserved_items")
	s.facilities.advance_fishing(120.0, 480.0)
	assert_eq(trap.remaining, 240.0)
	assert_true(trap.stop().ok)
	assert_eq(trap.remaining, 360.0)
	assert_true(trap.take_bait().ok)
	assert_eq(trap.bait, 0)
	assert_true(trap.add_bait().ok)
	assert_true(trap.start().ok)
	s.facilities.advance_fishing(360.0, 480.0)
	var fish: ItemStack = s.supplies.inventory.get_inventory(trap.output_id).stacks[0]
	var snapshot := s.supplies.inventory.to_snapshot()
	for container: Dictionary in snapshot.inventories:
		if container.container_id == "pack":
			container.slot_limit = container.stacks.size()
	assert_true(s.supplies.inventory.restore(snapshot).ok)
	assert_eq(trap.collect(fish.instance_id, 1).code, &"no_capacity")
	assert_eq(trap.catch_count(), 1)
	s.supplies.decay.advance(720.0)
	assert_eq(
		s.supplies.inventory.get_item(trap.output_id, fish.instance_id).definition_id,
		&"spoiled_food"
	)
	assert_eq(trap.catch_count(), 1, "腐食仍占笼内容量")
	assert_true(s.supplies.inventory.remove(&"pack", &"start_whistle", 1).ok)
	assert_true(trap.collect(fish.instance_id, 1).ok)
	s.open_crafting()
	assert_true(s.start_crafting(&"r_bait_spoiled").ok)
	s.advance_simulation(3.1)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"spoiled_food", 0), 0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"bait", 0), 4)
	await get_tree().process_frame


func test_v12_adds_anchors_and_current_bad_fishing_snapshots_preserve_session() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _available(s):
		return
	var source := s.world_state.entities.get_entity(&"coast_wood_01")
	s.player.position = source.position
	assert_true(s.inspect_target(source.instance_id).ok)
	var legacy := SessionRestorer.capture(s)
	legacy.world.erase("fish_catches")
	legacy.world.entities = legacy.world.entities.filter(
		func(e: Dictionary) -> bool:
			return e.kind != "fish_anchor" and e.id not in ["charcoal_toolboard", "east_dock_box"]
	)
	LEGACY_WORLD.remove_medical_caches(legacy)
	LEGACY_WORLD.remove_post_v19_world_content(legacy)
	var inventory_before: Dictionary = legacy.supplies.inventory.duplicate(true)
	var expected_ids := LEGACY_WORLD.expected_entity_ids(legacy, s.island_layout)
	assert_true(SessionRestorer.restore(s, legacy, 12).ok)
	for old: Dictionary in inventory_before.inventories:
		assert_eq(
			s.supplies.inventory.get_inventory(StringName(old.container_id)).to_snapshot(),
			old,
			old.container_id
		)
	assert_eq(s.supplies.inventory.to_snapshot().reservations, inventory_before.reservations)
	assert_true(s.world_state.entities.get_entity(source.instance_id).depleted)
	assert_eq(LEGACY_WORLD.entity_ids(SessionRestorer.capture(s)), expected_ids)
	var id := _build(s, SOUTH[0])
	if id == &"":
		return
	_stock(s, &"bait", 1)
	var trap: FishTrapState = s.buildings.facilities[id].fish_trap
	assert_true(trap.add_bait().ok)
	assert_true(trap.start().ok)
	s.advance_simulation(30.0)
	var before := SessionRestorer.capture(s)
	for defect: String in [
		"missing",
		"over_quota",
		"future",
		"unknown_region",
		"no_bait",
		"bad_timer",
		"wrong_capacity"
	]:
		var broken := before.duplicate(true)
		match defect:
			"missing":
				broken.world.erase("fish_catches")
			"over_quota":
				broken.world.fish_catches = {"0|潮白湾": 9}
			"future":
				broken.world.fish_catches = {"99|潮白湾": 1}
			"unknown_region":
				broken.world.fish_catches = {"0|不存在": 1}
			"no_bait":
				broken.facilities[0].fish_trap.bait = 0
			"bad_timer":
				broken.facilities[0].fish_trap.remaining = 361.0
			"wrong_capacity":
				for bag: Dictionary in broken.supplies.inventory.inventories:
					if bag.container_id == String(trap.output_id):
						bag.slot_limit = 5
		assert_true(app.saves.write_slot(1, "quick", broken).ok)
		assert_false(app.load_game("quick").ok, defect)
		assert_same(app.active_session, s)
		assert_eq(SessionRestorer.capture(s), before)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	await get_tree().process_frame


func test_bulk_and_minute_steps_agree_on_spoilage_capacity_and_daily_claims() -> void:
	var results: Array[Dictionary] = []
	for bulk: bool in [true, false]:
		var app := _start()
		var s: GameSession = app.active_session
		if not _available(s):
			return
		for cell: Vector2i in SOUTH:
			var id := _build(s, cell)
			if id == &"":
				return
			var trap: FishTrapState = s.buildings.facilities[id].fish_trap
			_stock(s, &"bait", 4)
			for index: int in 4:
				assert_true(trap.add_bait().ok)
			assert_true(trap.start().ok)
		if bulk:
			s.supplies.decay.advance(1440.0)
			s.facilities.advance_fishing(1440.0, 0.0)
		else:
			for minute: int in 1440:
				s.supplies.decay.advance(1.0)
				s.facilities.advance_fishing(1.0, float(minute))
		var catches: Array = []
		for facility: BuildingState in s.buildings.facilities.values():
			var entries: Dictionary[String, int] = {}
			for fish: ItemStack in (
				s.supplies.inventory.get_inventory(facility.fish_trap.output_id).stacks
			):
				var key := "%s|%.6f" % [fish.definition_id, fish.freshness_remaining_game_minutes]
				entries[key] = entries.get(key, 0) + fish.quantity
			catches.append({"trap": facility.fish_trap.to_snapshot(), "items": entries})
		results.append({"catches": catches, "budget": s.world_state.fish_catches.duplicate()})
	assert_eq(results[0], results[1])


func test_bait_movement_cancel_and_spoiled_reserved_food_survive_reload() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _available(s):
		return
	var shell := _stock(s, &"shellfish", 1)
	var snapshot := s.supplies.inventory.to_snapshot()
	for container: Dictionary in snapshot.inventories:
		for item: Dictionary in container.stacks:
			if item.instance_id == String(shell):
				item.freshness_remaining_game_minutes = 1.0
	assert_true(s.supplies.inventory.restore(snapshot).ok)
	s.open_crafting()
	assert_true(s.start_crafting(&"r_bait").ok)
	s.advance_simulation(0.75)
	s.player.position += Vector2.RIGHT
	s.advance_simulation(0.1)
	assert_null(s.supplies.active)
	assert_eq(s.supplies.inventory.get_item(&"pack", shell).quantity, 1)
	s.open_crafting()
	assert_true(s.start_crafting(&"r_bait").ok)
	s.advance_simulation(0.75)
	assert_eq(s.supplies.inventory.get_item(&"pack", shell).definition_id, &"spoiled_food")
	assert_true(app.save_game("quick").ok)
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, String(loaded.code))
	if not loaded.ok:
		return
	s = app.active_session
	s.set_process(false)
	s.advance_simulation(2.3)
	assert_null(s.supplies.active)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"bait", 0), 0)
	assert_eq(s.supplies.inventory.get_item(&"pack", shell).quantity, 1)
	s.open_crafting()
	assert_true(s.start_crafting(&"r_bait_spoiled").ok)
	s.advance_simulation(3.1)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"bait", 0), 3)
	assert_null(s.supplies.inventory.get_item(&"pack", shell))
	await get_tree().process_frame
