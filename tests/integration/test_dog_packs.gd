extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	app.active_session._wildlife.advance()
	return app


func _first(s: GameSession) -> Variant:
	var dogs: Variant = s.combat.get("dogs")
	assert_not_null(dogs, "Fauna必须生成有稳定群ID和实体的真实犬")
	if dogs == null or dogs.is_empty():
		return null
	return dogs[0]


func test_first_dog_owns_real_source_identity_health_and_persistent_group() -> void:
	var s: GameSession = _start().active_session
	var dog: Variant = _first(s)
	if dog == null:
		return
	assert_eq(dog.entity.instance_id, &"wild_dog_forest_01_s01_1")
	assert_eq(dog.pack_id, &"dog_forest_01")
	assert_eq(dog.health, 45.0)
	assert_eq(dog.entity.kind, &"dog")
	assert_eq(s.grid.world_to_cell(dog.position), Vector2i(164, 350))
	assert_has(s._wildlife.references(), dog.entity)
	s._wildlife.advance()
	assert_eq(s.combat.dogs.size(), 6)
	var packs := {}
	for actor: WildDog in s.combat.dogs:
		packs[actor.pack_id] = packs.get(actor.pack_id, 0) + 1
	assert_eq(packs, {&"dog_forest_01": 3, &"dog_marsh_01": 3})


func test_dog_carcass_requires_real_knife_then_preserves_current_player_deposit_on_read() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var dog: Variant = _first(s)
	if dog == null:
		return
	var id: StringName = dog.entity.instance_id
	dog.receive_hit(100.0, dog.position)
	for other: WildDog in s.combat.dogs:
		if other != dog:
			other.receive_hit(1000.0, other.position)
	s.player.position = dog.position
	assert_eq(s.inspect_target(id).code, &"needs_knife")
	var knife := ItemStack.new()
	knife.instance_id = &"dog_test_knife"
	knife.definition_id = &"salvage_knife"
	knife.durability = s.definitions.get_definition(&"salvage_knife").max_durability
	assert_true(s.supplies.inventory.add(&"pack", knife).ok)
	assert_true(s.inspect_target(id).ok)
	assert_string_contains(s._message.text, "正在剥取")
	s.advance_simulation(7.6)
	assert_true(s._inventory_panel.visible)
	var bag := s.supplies.inventory.get_inventory(id)
	assert_eq(bag.stacks.size(), 1, "犬只掉肉，不能添皮/筋")
	assert_eq(bag.stacks[0].definition_id, &"raw_meat")
	assert_eq(bag.stacks[0].quantity, 1)
	assert_true(s.transfer_item(&"pack", &"start_canteen", 1).ok)
	s.close_inventory()
	var contents := s.supplies.inventory.get_inventory(id).to_snapshot()
	assert_true(app.save_game("quick").ok)
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, String(loaded.code))
	if loaded.ok:
		s = app.active_session
		s.set_process(false)
		assert_eq(s.supplies.inventory.get_inventory(id).to_snapshot(), contents)
		assert_eq(s.combat.dogs[0].health, 0.0)
		assert_true(s.world_state.entities.get_entity(id).opened)
	await get_tree().process_frame


func test_dead_member_renews_only_after_72_hours_with_new_id_and_old_remains_kept() -> void:
	var s: GameSession = _start().active_session
	var dog: Variant = _first(s)
	if dog == null:
		return
	var old_id: StringName = dog.entity.instance_id
	dog.receive_hit(100.0, dog.position)
	var died := s.world_clock.game_minutes
	var key := "dog_forest_01_s01"
	assert_eq(s._wildlife.fauna.to_snapshot().spawns[key].due, died + 4320.0)
	s.world_clock.game_minutes = died + 4319.0
	s._wildlife.fauna.advance()
	assert_eq(s.combat.dogs.size(), 6)
	assert_eq(dog.entity.kind, &"animal_remains")
	s.world_clock.game_minutes = died + 4325.0
	s._wildlife.fauna.advance()
	assert_eq(s.combat.dogs.size(), 7)
	assert_eq(s.combat.dogs[6].entity.instance_id, &"wild_dog_forest_01_s01_2")
	assert_eq(s.combat.dogs[6].pack_id, dog.pack_id)
	assert_not_null(s.supplies.inventory.get_inventory(old_id))


func test_first_pack_is_atomic_when_a_member_home_is_visible_then_births_all_three() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	s.player.position = s.grid.cell_to_world(Vector2i(166, 352))
	s._wildlife.advance()
	assert_eq(s.combat.dogs.size(), 3, "林地任一成员点不安全就整群延后，不搬玩家")
	assert_true(
		s.combat.dogs.all(func(actor: WildDog) -> bool: return actor.pack_id == &"dog_marsh_01")
	)
	s.player.position = s.grid.cell_to_world(s.island_layout.spawn_cell)
	s.world_clock.game_minutes += 5.0
	s._wildlife.advance()
	assert_eq(s.combat.dogs.size(), 6)
