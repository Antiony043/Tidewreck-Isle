extends "res://addons/gut/test.gd"

const F := preload("res://tests/fixtures/inventory_fixture.gd")


func _start() -> Node:
	var app: Node = autofree(preload("res://tests/fixtures/isolated_app.gd").instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _stock(s: GameSession, id: StringName, count := 1, durability := 0.0) -> StringName:
	var item := F.stack(StringName("test_" + String(id)), id, count)
	item.durability = durability
	assert_true(s.supplies.inventory.add(&"pack", item).ok)
	return item.instance_id


func _stand_near(s: GameSession, at: Vector2, distance := 27.0) -> bool:
	for direction: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var candidate := at + direction * distance
		if s.grid.is_walkable(s.grid.world_to_cell(candidate)):
			s.player.position = candidate
			return true
	return false


func test_weapon_specs_include_distinct_windup_recovery_and_reach() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	for spec: Array in [
		[&"metal_axe", 1.8, 120.0, 24.0, 1.55, 16.0, 0.2, 0.45],
		[&"spear", 1.2, 60.0, 20.0, 1.8, 12.0, 0.3, 0.5],
		[&"machete", 1.0, 100.0, 28.0, 1.2, 14.0, 0.25, 0.45]
	]:
		var item: Resource = s.definitions.get_definition(spec[0])
		assert_not_null(item, "需要实际武器定义：" + String(spec[0]))
		if item == null:
			return
		for index: int in 7:
			assert_eq(
				item.get(
					[
						"unit_weight",
						"max_durability",
						"melee_damage",
						"melee_reach_m",
						"melee_stamina",
						"melee_windup_seconds",
						"melee_recovery_seconds"
					][index]
				),
				spec[index + 1]
			)


func test_spear_windup_and_spent_hit_restore_without_replaying_damage() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _has_weapons(s):
		return
	var id := _stock(s, &"spear", 1, 60.0)
	var boar := s.combat.boars[0]
	boar.phase = &"stunned"
	boar.remaining = 20.0
	assert_true(_stand_near(s, boar.position), "boar needs a walkable standing cell")
	s._quickbar.bind_item(2, id)
	assert_true(s.combat.start_swing(id, boar.position).ok)
	assert_almost_eq(s.combat.swing_left, 0.9, 0.000001)
	assert_eq(s.survival_state.stamina, 88.0)
	assert_true(app.save_game("quick").ok)
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, "0.9秒木矛起手不能沿用0.75秒上限拒绝：" + String(loaded.code))
	if not loaded.ok:
		return
	s = app.active_session
	s.set_process(false)
	boar = s.combat.boars[0]
	s.combat.advance(0.29, false, id)
	assert_eq(boar.health, 80.0)
	s.combat.advance(0.02, false, id)
	assert_eq(boar.health, 60.0)
	assert_eq(s.supplies.inventory.get_item(&"pack", id).durability, 59.0)
	assert_true(app.save_game("quick").ok)
	var reloaded: OperationResult = app.load_game("quick")
	assert_true(reloaded.ok, String(reloaded.code))
	if not reloaded.ok:
		return
	s = app.active_session
	s.set_process(false)
	s.combat.advance(1.0, false, id)
	assert_eq(s.combat.boars[0].health, 60.0)
	assert_eq(s.supplies.inventory.get_item(&"pack", id).durability, 59.0)
	await wait_process_frames(2)


func test_machete_has_shorter_range_and_a_quarter_second_windup() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _has_weapons(s):
		return
	var id := _stock(s, &"machete", 1, 100.0)
	var boar := s.combat.boars[0]
	boar.phase = &"stunned"
	boar.remaining = 30.0
	s.player.position = boar.position + Vector2(-27, 0)
	assert_true(s.combat.start_swing(id, boar.position).ok)
	s.combat.advance(0.8, false, id)
	assert_eq(boar.health, 80.0, "木矛可及的27像素处超出砍刀距离")
	assert_eq(s.supplies.inventory.get_item(&"pack", id).durability, 100.0)
	s.player.position = boar.position + Vector2(-18, 0)
	assert_true(s.combat.start_swing(id, boar.position).ok)
	s.combat.advance(0.24, false, id)
	assert_eq(boar.health, 80.0)
	s.combat.advance(0.02, false, id)
	assert_eq(boar.health, 52.0)
	s.combat.advance(0.54, false, id)
	assert_eq(boar.health, 52.0)
	assert_eq(s.supplies.inventory.get_item(&"pack", id).durability, 99.0)
	assert_eq(s.survival_state.stamina, 72.0)


func test_iron_axe_is_selected_for_double_speed_felling_and_restores_mid_action() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _has_weapons(s):
		return
	_stock(s, &"stone_axe", 1, 60.0)
	var id := _stock(s, &"metal_axe", 1, 120.0)
	var tree := s.world_state.entities.get_entity(&"palm_tree_04")
	s.player.position = tree.position
	assert_true(s.inspect_target(tree.instance_id).ok)
	assert_eq(s.supplies.active.remaining_duration, 2.0)
	assert_eq(
		(
			s
			. supplies
			. locks
			. get_action(s.supplies.active.action_id)
			. reservations[0]
			. material_instance_id
		),
		String(id)
	)
	s.advance_simulation(1.5)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	s.advance_simulation(1.6)
	assert_true(s.world_state.entities.get_entity(&"palm_tree_04").depleted)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"wood", 0), 6)
	assert_eq(s.supplies.inventory.get_item(&"pack", id).durability, 119.0)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"test_stone_axe").durability, 60.0)
	await wait_process_frames(2)


func _has_weapons(s: GameSession) -> bool:
	var found := s.definitions.get_definition(&"spear") != null
	assert_true(found, "需要实际武器、制作与战斗流程")
	return found


func test_new_weapon_visuals_are_distinct_and_leave_basic_tools_unchanged() -> void:
	var player: PlayerController = autofree(
		preload("res://scenes/player/player.tscn").instantiate()
	)
	add_child(player)
	player.set_physics_process(false)
	var hand: Sprite2D = player.get_node("Visual/Hand")
	for index: int in 3:
		player.show_held_tool([&"metal_axe", &"spear", &"machete"][index])
		assert_true(hand.visible)
		assert_eq(hand.hframes, 3)
		assert_eq(hand.frame, index)
		assert_eq(hand.get_rect().size, Vector2(24, 24))
	player.show_held_tool(&"pickaxe")
	assert_eq(hand.hframes, 4)
	assert_eq(hand.get_rect().size, Vector2(12, 12))


func test_snapshot_rejects_a_weapon_specific_cooldown_overrun() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _stock(s, &"metal_axe", 1, 120.0)
	assert_true(s.combat.start_swing(id, s.player.position + Vector2.RIGHT * 30).ok)
	var snapshot := SessionRestorer.capture(s)
	snapshot.combat.swing_left = 0.8
	assert_true(app.saves.write_slot(1, "quick", snapshot).ok)
	assert_eq(app.load_game("quick").code, &"invalid_combat", "铁斧不能借用木矛0.9秒上限")
	assert_same(app.active_session, s)
	await wait_process_frames(2)


func test_felling_snapshot_cannot_substitute_a_spear_for_the_reserved_axe() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	_stock(s, &"metal_axe", 1, 120.0)
	_stock(s, &"spear", 1, 60.0)
	var tree := s.world_state.entities.get_entity(&"palm_tree_04")
	s.player.position = tree.position
	assert_true(s.inspect_target(tree.instance_id).ok)
	var snapshot := SessionRestorer.capture(s)
	var id: String = snapshot.active
	for row: Dictionary in snapshot.supplies.actions:
		if row.action_id == id:
			row.reservations[0].material_instance_id = "test_spear"
			row.reservations[0].expected_definition_id = "spear"
	snapshot.supplies.inventory.reservations[id][0].material_instance_id = "test_spear"
	snapshot.supplies.inventory.reservations[id][0].expected_definition_id = "spear"
	assert_true(app.saves.write_slot(1, "quick", snapshot).ok)
	assert_false(app.load_game("quick").ok)
	assert_same(app.active_session, s)
	assert_false(tree.depleted)
	await wait_process_frames(2)
