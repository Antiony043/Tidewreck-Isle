extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _stock(s: GameSession, id: StringName, quantity: int) -> StringName:
	var stack := ItemStack.new()
	stack.instance_id = s.supplies.inventory._new_instance_id()
	stack.definition_id = id
	stack.quantity = quantity
	assert_true(s.supplies.inventory.add(&"pack", stack).ok)
	return stack.instance_id


func _fire(s: GameSession) -> void:
	_stock(s, &"wood", 6)
	_stock(s, &"stone", 6)
	_stock(s, &"match", 1)
	s.player.position = s.grid.cell_to_world(Vector2i(250, 414))
	assert_true(s.start_building(&"b_firepit", Vector2i(250, 413), 0).ok)
	s.advance_simulation(7.6)
	var id: StringName = s.buildings.facilities.keys()[0]
	assert_true(s.inspect_target(id).ok)
	assert_true(s.tend_campfire(id).ok)
	assert_true(s.inspect_target(id).ok)
	s.open_camp_kitchen()


func _reject(
	app: Node, s: GameSession, broken: Dictionary, before: Dictionary, label: String
) -> void:
	assert_true(app.saves.write_slot(1, "quick", broken).ok)
	var result: OperationResult = app.load_game("quick")
	assert_false(result.ok, label)
	assert_same(app.active_session, s, label)
	if not result.ok:
		assert_eq(SessionRestorer.capture(s), before)


func test_handcraft_restore_rejects_wrong_cost_recipe_clock_and_side_effect() -> void:
	for defect: String in ["quantity", "facility_recipe", "water_effect", "clock", "duration"]:
		var app := _start()
		var s: GameSession = app.active_session
		_stock(s, &"fiber", 4)
		s.open_crafting()
		assert_true(s.start_crafting(&"r_rope").ok)
		var before := SessionRestorer.capture(s)
		var broken := before.duplicate(true)
		for action: Dictionary in broken.supplies.actions:
			if action.action_id != broken.active:
				continue
			match defect:
				"quantity":
					action.reservations[0].quantity = 1
				"facility_recipe":
					action.parameters.recipe = "r_charcoal"
				"water_effect":
					action.parameters.clean_water_target = "start_canteen"
				"clock":
					action.clock_unit = "real_seconds"
				"duration":
					action.remaining_duration = 999.0
			broken.supplies.inventory.reservations[broken.active] = action.reservations.duplicate(
				true
			)
		_reject(app, s, broken, before, defect)
		await get_tree().process_frame


func test_cooking_restore_requires_stove_and_exact_recipe_materials() -> void:
	for defect: String in ["stove", "quantity"]:
		var app := _start()
		var s: GameSession = app.active_session
		_fire(s)
		_stock(s, &"clay", 3)
		_stock(s, &"stone", 1)
		_stock(s, &"wood", 1)
		assert_true(s.start_crafting(&"r_pot").ok)
		var before := SessionRestorer.capture(s)
		var broken := before.duplicate(true)
		for action: Dictionary in broken.supplies.actions:
			if action.action_id != broken.active:
				continue
			if defect == "stove":
				action.parameters.erase("fire")
			else:
				for line: Dictionary in action.reservations:
					if line.expected_definition_id == "clay":
						line.quantity = 1
			broken.supplies.inventory.reservations[broken.active] = action.reservations.duplicate(
				true
			)
		_reject(app, s, broken, before, defect)
		await get_tree().process_frame


func test_boil_restore_requires_the_reserved_litre_of_raw_water() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	_fire(s)
	var pot := _stock(s, &"clay_pot", 1)
	assert_true(s.supplies.liquids.fill(pot, &"raw_water", 1.0).ok)
	# Refresh the panel so its actual water vessels are registered.
	s.close_crafting()
	var fire: StringName = s.buildings.facilities.keys()[0]
	assert_true(s.inspect_target(fire).ok)
	s.open_camp_kitchen()
	assert_true(s.start_crafting(&"r_boil", pot, pot).ok)
	var before := SessionRestorer.capture(s)
	var broken := before.duplicate(true)
	for action: Dictionary in broken.supplies.actions:
		if action.action_id == broken.active:
			action.reservations = action.reservations.filter(
				func(line: Dictionary) -> bool: return not line.has("volume_l")
			)
			broken.supplies.inventory.reservations[broken.active] = action.reservations.duplicate(
				true
			)
	_reject(app, s, broken, before, "missing raw water")
	var wrong_vessel := before.duplicate(true)
	for action: Dictionary in wrong_vessel.supplies.actions:
		if action.action_id == wrong_vessel.active:
			action.parameters.clean_water_target = "start_biscuit"
	_reject(app, s, wrong_vessel, before, "output is not a vessel")
	await get_tree().process_frame
