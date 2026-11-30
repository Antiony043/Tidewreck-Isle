extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _stock(s: GameSession, item: StringName, amount: int) -> StringName:
	var stack := ItemStack.new()
	stack.instance_id = s.supplies.inventory._new_instance_id()
	stack.definition_id = item
	stack.quantity = amount
	assert_true(s.supplies.inventory.add(&"pack", stack).ok)
	return stack.instance_id


func _bench(s: GameSession) -> StringName:
	for row: Array in [[&"wood", 10], [&"stone", 4], [&"rope", 2]]:
		_stock(s, row[0], row[1])
	s.player.position = s.grid.cell_to_world(Vector2i(250, 414))
	assert_true(s.start_building(&"b_workbench", Vector2i(250, 413), 0).ok)
	s.advance_simulation(30.1)
	return s.buildings.facilities.keys().back()


func _select(s: GameSession, recipe: StringName) -> void:
	var list: ItemList = s._craft_panel.get_node("%Recipes")
	for index: int in list.item_count:
		if list.get_item_metadata(index) == recipe:
			list.select(index)
			list.item_selected.emit(index)
			return
	fail_test("工作台缺少配方 " + String(recipe))


func test_weaving_remembers_recipe_and_salve_reserves_clean_water_across_disk() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var bench := _bench(s)
	_stock(s, &"fiber", 8)
	assert_true(s.inspect_target(bench).ok)
	_select(s, &"r_cloth")
	assert_true(s.start_crafting(&"r_cloth").ok)
	s.advance_simulation(15.1)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"cloth", 0), 3)
	assert_true(s.inspect_target(bench).ok)
	var list: ItemList = s._craft_panel.get_node("%Recipes")
	assert_eq(list.get_item_metadata(list.get_selected_items()[0]), &"r_cloth")
	_select(s, &"r_salve")
	assert_string_contains(s._craft_panel.get_node("%Notice").text, "图纸")
	assert_false(s.start_crafting(&"r_salve").ok)
	s.close_crafting()
	s.expedition.read_note(&"bp_salve")
	_stock(s, &"herb", 4)
	_stock(s, &"resin", 1)
	assert_true(s.inspect_target(bench).ok)
	_select(s, &"r_salve")
	assert_false(s._craft_panel.get_node("%Make").disabled)
	assert_true(s.start_crafting(&"r_salve").ok)
	s.advance_simulation(6.0)
	var action := s.supplies.active.action_id
	assert_eq(s.supplies.inventory.get_item(&"pack", &"start_canteen").liquid_volume_l, 0.5)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	assert_eq(s.supplies.active.action_id, action)
	s.advance_simulation(12.1)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"salve", 0), 2)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"start_canteen").liquid_volume_l, 0.25)
	await get_tree().process_frame


func test_ointment_medication_cancels_then_restores_cures_and_heals_without_stacking() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var salve := _stock(s, &"salve", 2)
	s.survival_state.health = 50.0
	s.survival_state.infected = true
	var started := s.supplies.use(salve, &"", false, s.player.position)
	assert_true(started.ok, String(started.code))
	if not started.ok:
		return
	s.advance_simulation(1.5)
	s.player.position += Vector2.RIGHT
	s.advance_simulation(0.1)
	assert_null(s.supplies.active)
	assert_true(s.survival_state.infected)
	assert_eq(s.supplies.inventory.get_item(&"pack", salve).quantity, 2)
	assert_true(s.supplies.use(salve, &"", false, s.player.position).ok)
	s.advance_simulation(1.5)
	var action := s.supplies.active.action_id
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	assert_eq(s.supplies.active.action_id, action)
	s.advance_simulation(4.5)
	assert_null(s.supplies.active)
	assert_false(s.survival_state.infected)
	assert_almost_eq(s.survival_state.ointment_minutes, 240.0, 0.001)
	assert_lt(s.survival_state.health, 50.0, "敷药没有瞬间大回血")
	assert_eq(s.supplies.inventory.get_item(&"pack", salve).quantity, 1)
	assert_false(s.supplies.use(salve, &"", false, s.player.position).ok)
	var health := s.survival_state.health
	s.advance_simulation(180.0)
	assert_almost_eq(s.survival_state.health, health + 6.0, 0.001)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	health = s.survival_state.health
	s.advance_simulation(180.0)
	assert_almost_eq(s.survival_state.health, health + 6.0, 0.001)
	assert_almost_eq(s.survival_state.ointment_minutes, 0.0, 0.001)
	await get_tree().process_frame


func test_antibiotic_and_splint_use_real_materials_and_reject_unneeded_treatment() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var drug := _stock(s, &"antibiotic", 2)
	var splint := _stock(s, &"splint", 1)
	assert_false(s.supplies.use(drug, &"", false, s.player.position).ok)
	s.survival_state.infected = true
	s.survival_state.health = 50.0
	var result := s.supplies.use(drug, &"", false, s.player.position)
	assert_true(result.ok, String(result.code))
	if not result.ok:
		return
	s.advance_simulation(1.5)
	assert_false(s.survival_state.infected)
	assert_lt(s.survival_state.health, 50.0)
	assert_eq(s.supplies.inventory.get_item(&"pack", drug).quantity, 1)
	assert_false(s.supplies.use(splint, &"", false, s.player.position).ok)
	s.survival_state.sprain_minutes = 60.0
	assert_true(s.supplies.use(splint, &"", false, s.player.position).ok)
	s.advance_simulation(7.6)
	assert_eq(s.survival_state.sprain_minutes, 0.0)
	assert_null(s.supplies.inventory.get_item(&"pack", splint))
	await get_tree().process_frame


func test_splint_handcraft_cost_cancel_and_disk_resume_settle_one_product() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	s.open_crafting()
	assert_false(s.start_crafting(&"r_splint").ok)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"cloth", 0), 2)
	# Explicit material fixture; production and restoration use the real services.
	var wood := _stock(s, &"wood", 2)
	assert_true(s.start_crafting(&"r_splint").ok)
	s.advance_simulation(3.0)
	assert_not_null(s.supplies.active)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"splint", 0), 0)
	s.supplies.cancel()
	assert_eq(s.supplies.inventory.get_item(&"pack", wood).quantity, 2)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"cloth", 0), 2)
	s.open_crafting()
	assert_true(s.start_crafting(&"r_splint").ok)
	s.advance_simulation(3.0)
	var action := s.supplies.active.action_id
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	assert_eq(s.supplies.active.action_id, action)
	s.advance_simulation(5.0)
	assert_null(s.supplies.active)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"splint", 0), 1)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"cloth", 0), 1)
	assert_null(s.supplies.inventory.get_item(&"pack", wood))
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	s.advance_simulation(1.0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"splint", 0), 1)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"cloth", 0), 1)
	await get_tree().process_frame


func test_two_blueprint_sources_and_six_fixed_drugs_do_not_duplicate() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var reward := s.world_state.entities.get_entity(&"clinic_reward_cache")
	assert_not_null(reward)
	if reward == null:
		return
	s.player.position = reward.position
	assert_eq(s.inspect_target(reward.instance_id).code, &"needs_medical_records")
	assert_string_contains(s.get_node("%Message").text, "医护")
	assert_false(reward.opened)
	for note: StringName in [&"archive_z03_b", &"archive_z05_b"]:
		s.player.position = s.world_state.entities.get_entity(note).position
		assert_true(s.inspect_target(note).ok)
		s._journal.dismiss()
	s.player.position = reward.position
	assert_true(s.inspect_target(reward.instance_id).ok)
	s.advance_simulation(3.1)
	assert_true(s.expedition.has_plan(&"bp_salve"))
	assert_true(s.expedition.done(&"s_02"))
	var drug := s.supplies.inventory.get_inventory(reward.instance_id).stacks[0]
	assert_true(s.transfer_item(reward.instance_id, drug.instance_id, 2).ok)
	s.close_inventory()
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	s.player.position = s.world_state.entities.get_entity(reward.instance_id).position
	assert_true(s.inspect_target(reward.instance_id).ok)
	assert_true(s.supplies.inventory.get_inventory(reward.instance_id).stacks.is_empty())
	assert_eq(s.supplies.inventory.get_item(&"pack", drug.instance_id).quantity, 2)
	assert_eq(s.expedition.read_notes.count(&"clinic_handoff"), 1)
	s.close_inventory()
	var backup_app := _start()
	s = backup_app.active_session
	var shelf := s.world_state.entities.get_entity(&"sealed_medicine_shelf")
	s.player.position = shelf.position
	assert_true(s.inspect_target(shelf.instance_id).ok)
	s.advance_simulation(3.1)
	assert_true(s.expedition.has_plan(&"bp_salve"))
	assert_false(s.expedition.done(&"s_02"), "备用图纸不冒充诊所任务完成")
	var total := 0
	for id: StringName in [&"clinic_cabinet", &"clinic_reward_cache", &"sealed_medicine_shelf"]:
		for stack: ItemStack in s.supplies.inventory.get_inventory(id).stacks:
			if stack.definition_id == &"antibiotic":
				total += stack.quantity
	assert_eq(total, 6)
	await get_tree().process_frame


func test_clinic_cache_cancel_resume_and_full_pack_preserve_one_reward() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	for id: StringName in [&"archive_z03_b", &"archive_z05_b"]:
		s.player.position = s.world_state.entities.get_entity(id).position
		assert_true(s.inspect_target(id).ok)
		s._journal.dismiss()
	assert_false(s.expedition.has_plan(&"bp_salve"))
	assert_false(s.expedition.done(&"s_02"))
	# Real slot pressure: no antibiotic stack is present to merge with the reward.
	var inv := s.supplies.inventory
	var pack := inv.get_inventory(&"pack")
	for index: int in range(pack.slot_limit - pack.stacks.size()):
		var knife := ItemStack.new()
		knife.instance_id = StringName("clinic_capacity_%d" % index)
		knife.definition_id = &"stone_knife"
		knife.durability = s.definitions.get_definition(&"stone_knife").max_durability
		assert_true(inv.add(&"pack", knife).ok)
	var before: Array = inv.to_snapshot().inventories
	var cache := s.world_state.entities.get_entity(&"clinic_reward_cache")
	s.player.position = cache.position
	assert_true(s.inspect_target(cache.instance_id).ok)
	s.advance_simulation(0.75)
	s.player.position += Vector2.RIGHT
	s.advance_simulation(0.1)
	assert_null(s.supplies.active)
	assert_false(cache.opened)
	assert_false(s.expedition.has_plan(&"bp_salve"))
	assert_false(s.expedition.done(&"s_02"))
	assert_eq(inv.to_snapshot().inventories, before)
	s.player.position = cache.position
	assert_true(s.inspect_target(cache.instance_id).ok)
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
	cache = s.world_state.entities.get_entity(&"clinic_reward_cache")
	assert_eq(s.supplies.active.action_id, action)
	assert_almost_eq(s.supplies.locks.get_action(action).remaining_duration, 1.5, 0.000001)
	s.advance_simulation(2.2)
	assert_false(cache.opened)
	assert_false(s.expedition.has_plan(&"bp_salve"))
	assert_false(s.expedition.done(&"s_02"))
	s.advance_simulation(0.1)
	assert_null(s.supplies.active)
	assert_true(cache.opened)
	assert_eq(s.expedition.read_notes.count(&"bp_salve"), 1)
	assert_eq(s.expedition.read_notes.count(&"clinic_handoff"), 1)
	assert_true(s.expedition.done(&"s_02"), "知识结算不需要背包空格")
	var drug := inv.get_inventory(cache.instance_id).stacks[0]
	assert_eq(s.held_items.take_all_items().code, &"no_capacity")
	assert_eq(inv.get_item(cache.instance_id, drug.instance_id).quantity, 2)
	s.close_inventory()
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	inv = s.supplies.inventory
	assert_eq(inv.get_item(&"clinic_reward_cache", drug.instance_id).quantity, 2)
	assert_true(s.inspect_target(&"clinic_reward_cache").ok)
	assert_null(s.supplies.active)
	assert_true(inv.remove(&"pack", &"clinic_capacity_0", 1).ok)
	assert_true(s.transfer_item(&"clinic_reward_cache", drug.instance_id, 1).ok)
	assert_eq(inv.get_item(&"clinic_reward_cache", drug.instance_id).quantity, 1)
	assert_true(s.held_items.take_all_items().ok)
	assert_true(inv.get_inventory(&"clinic_reward_cache").stacks.is_empty())
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"antibiotic", 0), 2)
	s.close_inventory()
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	assert_true(s.inspect_target(&"clinic_reward_cache").ok)
	assert_eq(s.held_items.take_all_items().code, &"nothing_to_take")
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"antibiotic", 0), 2)
	assert_eq(s.expedition.read_notes.count(&"bp_salve"), 1)
	assert_eq(s.expedition.read_notes.count(&"clinic_handoff"), 1)
	assert_true(s.expedition.done(&"s_02"))
	await get_tree().process_frame


func test_bad_medication_snapshot_cannot_change_drug_effect_or_cost() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var salve := _stock(s, &"salve", 2)
	s.survival_state.infected = true
	assert_true(s.supplies.use(salve, &"", false, s.player.position).ok)
	var before := SessionRestorer.capture(s)
	for defect: String in ["effect", "duration", "quantity", "target", "extra"]:
		var bad := before.duplicate(true)
		for action: Dictionary in bad.supplies.actions:
			if action.action_id != bad.active:
				continue
			match defect:
				"effect":
					action.parameters.treatment = "splint"
				"duration":
					action.remaining_duration = 5.0
				"quantity":
					action.reservations[0].quantity = 2
				"target":
					action.target_instance_id = "start_biscuit"
				"extra":
					action.parameters.bonus = 100
			bad.supplies.inventory.reservations[bad.active] = action.reservations.duplicate(true)
		assert_true(app.saves.write_slot(1, "manual_1", bad).ok)
		assert_false(app.load_game("manual_1").ok, defect)
		assert_same(app.active_session, s)
		assert_eq(SessionRestorer.capture(s), before)
	await get_tree().process_frame
