extends "res://addons/gut/test.gd"

const F := preload("res://tests/fixtures/inventory_fixture.gd")


func _start() -> Node:
	var app: Node = autofree(preload("res://tests/fixtures/isolated_app.gd").instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _bow(s: GameSession) -> Variant:
	var bow: Variant = s.combat.get("ranged")
	assert_not_null(bow, "木弓必须有实际蓄力、弹道与落箭系统")
	return bow


func _stock(s: GameSession) -> void:
	var bow := F.stack(&"test_bow", &"bow")
	bow.durability = 100.0
	assert_true(s.supplies.inventory.add(&"pack", bow).ok)
	assert_true(s.supplies.inventory.add(&"pack", F.stack(&"test_arrows", &"arrow", 6)).ok)
	s._quickbar.bind_item(2, &"test_bow")
	s._quickbar.select_slot(2)


func test_draw_cancel_partial_full_and_duplicate_release_settle_once() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var bow: Variant = _bow(s)
	if bow == null:
		return
	_stock(s)
	var target := s.player.position + Vector2(150, 0)
	assert_true(bow.press(&"test_bow", target).ok)
	bow.advance(0.24, &"test_bow")
	assert_eq(bow.release(target).code, &"short_draw")
	assert_eq(s.supplies.inventory.get_item(&"pack", &"test_arrows").quantity, 6)
	assert_eq(s.survival_state.stamina, 100.0)
	for duration: float in [0.25, 0.6]:
		assert_true(bow.press(&"test_bow", target).ok)
		bow.advance(duration, &"test_bow")
		assert_true(bow.release(target).ok)
		assert_eq(bow.shots.back().damage, 13.0 if duration == 0.25 else 26.0)
		assert_false(bow.release(target).ok)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"test_arrows").quantity, 4)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"test_bow").durability, 98.0)
	assert_eq(s.survival_state.stamina, 84.0)


func test_pause_cancels_hardware_draw_but_saved_draw_waits_for_a_new_press() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var bow: Variant = _bow(s)
	_stock(s)
	var target := s.player.position + Vector2.LEFT * 100
	assert_true(bow.press(&"test_bow", target).ok)
	bow.advance(0.4, &"test_bow")
	assert_true(app.save_game("quick").ok)
	s.set_paused(true)
	assert_eq(bow.release(target).code, &"not_ready")
	assert_eq(s.supplies.inventory.get_item(&"pack", &"test_arrows").quantity, 6)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	bow = _bow(s)
	assert_almost_eq(bow.charge, 0.4, 0.00001)
	assert_false(bow.drawing)
	assert_eq(bow.release(target).code, &"not_ready")
	assert_true(bow.press(&"test_bow", target).ok)
	assert_true(bow.release(target).ok)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"test_arrows").quantity, 5)
	await wait_process_frames(2)


func test_max_range_has_no_homing_and_intact_miss_can_be_recovered() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var bow: Variant = _bow(s)
	_stock(s)
	# Explicit open-ground fixture isolates flight range from terrain and animal movement.
	s.grid._terrain.fill(WorldGrid.Terrain.GRASS)
	s.player.position = Vector2(2000, 5000)
	var pig := s.combat.boars[0]
	pig.position = s.player.position + Vector2(300, 0)
	var health := pig.health
	assert_true(bow.press(&"test_bow", pig.position).ok)
	bow.advance(0.6, &"test_bow")
	assert_true(bow.release(pig.position).ok)
	bow.shots[0].recoverable = false
	bow.advance(2.0, &"test_bow")
	assert_eq(pig.health, health)
	assert_true(bow.shots.is_empty())
	assert_eq(bow.drops.size(), 1)
	var arrow: WorldEntityState = bow.drops.values()[0]
	assert_eq(arrow.position, s.player.position + Vector2(256, 0))


func test_corrupt_flight_is_rejected_without_replacing_live_session_or_file() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var bow: Variant = _bow(s)
	_stock(s)
	var target := s.player.position + Vector2.LEFT * 100
	assert_true(bow.press(&"test_bow", target).ok)
	bow.advance(0.6, &"test_bow")
	assert_true(bow.release(target).ok)
	var snapshot := SessionRestorer.capture(s)
	snapshot.ranged.shots[0].travelled = 257.0
	assert_true(app.saves.write_slot(1, "quick", snapshot).ok)
	var path: String = app.saves.slot_path(1, "quick")
	var hash_before := FileAccess.get_sha256(path)
	assert_eq(app.load_game("quick").code, &"invalid_ranged")
	assert_same(app.active_session, s)
	assert_eq(FileAccess.get_sha256(path), hash_before)
	await wait_process_frames(2)


func test_projectile_hits_nearest_animal_and_tree_blocks_the_next_shot() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var bow: Variant = _bow(s)
	if bow == null:
		return
	_stock(s)
	var pig := s.combat.boars[0]
	var initial_health := pig.health
	pig.position = s.player.position + Vector2(-80, 0)
	assert_true(bow.press(&"test_bow", pig.position).ok)
	bow.advance(0.6, &"test_bow")
	assert_true(bow.release(pig.position).ok)
	assert_eq(pig.health, initial_health, "射出时不能瞬间命中")
	bow.advance(0.4, &"test_bow")
	assert_eq(pig.health, initial_health - 26.0)
	var trunk := WorldEntityState.new()
	trunk.instance_id = &"test_trunk"
	trunk.kind = &"tree"
	trunk.position = s.player.position + Vector2(-40, 0)
	assert_true(s.world_state.entities.register(trunk).ok)
	assert_true(bow.press(&"test_bow", pig.position).ok)
	bow.advance(0.6, &"test_bow")
	assert_true(bow.release(pig.position).ok)
	bow.advance(0.4, &"test_bow")
	assert_eq(pig.health, initial_health - 26.0, "箭不能穿过活树干")
	s.world_state.entities.unregister(trunk.instance_id)
	var bag := WorldEntityState.new()
	bag.instance_id = &"test_bag"
	bag.position = trunk.position
	bag.kind = &"container"
	assert_true(s.world_state.entities.register(bag).ok)
	assert_true(bow.press(&"test_bow", pig.position).ok)
	bow.advance(0.6, &"test_bow")
	assert_true(bow.release(pig.position).ok)
	bow.advance(0.4, &"test_bow")
	assert_eq(pig.health, initial_health - 52.0, "地面容器不挡箭")
	pig.position = s.player.position + Vector2(150, 0)
	assert_true(bow.press(&"test_bow", pig.position).ok)
	bow.advance(0.6, &"test_bow")
	assert_true(bow.release(pig.position).ok)
	bow.advance(0.7, &"test_bow")
	assert_eq(pig.health, initial_health - 52.0, "海岸实际岩墙阻挡木箭")


func test_flight_and_recovery_result_survive_disk_restore_and_pickup_is_once() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var bow: Variant = _bow(s)
	if bow == null:
		return
	_stock(s)
	var target := s.player.position + Vector2(150, 0)
	assert_true(bow.press(&"test_bow", target).ok)
	bow.advance(0.6, &"test_bow")
	assert_true(bow.release(target).ok)
	bow.shots[0].recoverable = true  # Explicit fixture: exercise the recoverable branch.
	bow.advance(0.05, &"test_bow")
	var shot: Dictionary = bow.to_snapshot().shots[0]
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	bow = _bow(s)
	assert_eq(bow.to_snapshot().shots[0], shot)
	bow.advance(2.0, &"test_bow")
	assert_eq(bow.shots.size(), 0)
	assert_eq(bow.drops.size(), 1)
	var id: StringName = bow.drops.keys()[0]
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	bow = _bow(s)
	assert_true(bow.pickup(id).ok)
	assert_false(bow.pickup(id).ok)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"arrow"), 6)
	await wait_process_frames(2)


func test_missing_ammo_and_low_stamina_preserve_bow_and_pack() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var bow: Variant = _bow(s)
	if bow == null:
		return
	_stock(s)
	var target := s.player.position + Vector2.LEFT * 100
	s.survival_state.stamina = 7.0
	assert_true(bow.press(&"test_bow", target).ok)
	bow.advance(0.6, &"test_bow")
	var before := s.supplies.inventory.to_snapshot()
	assert_eq(bow.release(target).code, &"no_stamina")
	assert_eq(s.supplies.inventory.to_snapshot(), before)
	s.survival_state.stamina = 100.0
	assert_true(bow.press(&"test_bow", target).ok)
	bow.advance(0.6, &"test_bow")
	assert_true(s.supplies.inventory.remove(&"pack", &"test_arrows", 6).ok)
	before = s.supplies.inventory.to_snapshot()
	assert_eq(bow.release(target).code, &"no_arrows")
	assert_eq(s.supplies.inventory.to_snapshot(), before)
	assert_eq(s.survival_state.stamina, 100.0)


func test_full_pack_preserves_recoverable_arrow_until_space_is_available() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var bow: Variant = _bow(s)
	_stock(s)
	var target := s.player.position + Vector2(150, 0)
	assert_true(bow.press(&"test_bow", target).ok)
	bow.advance(0.6, &"test_bow")
	assert_true(bow.release(target).ok)
	bow.shots[0].recoverable = true  # Explicit fixture for capacity failure at an intact arrow.
	bow.advance(1.0, &"test_bow")
	assert_eq(bow.drops.size(), 1)
	var id: StringName = bow.drops.keys()[0]
	assert_true(s.supplies.inventory.remove(&"pack", &"test_arrows", 5).ok)
	for index: int in 24 - s.supplies.inventory.get_inventory(&"pack").stacks.size():
		assert_true(
			(
				s
				. supplies
				. inventory
				. add(&"pack", F.stack(StringName("filler_%d" % index), &"whistle"))
				. ok
			)
		)
	var before := s.supplies.inventory.to_snapshot()
	assert_eq(bow.pickup(id).code, &"no_capacity")
	assert_eq(s.supplies.inventory.to_snapshot(), before)
	assert_true(bow.drops.has(id))
	assert_not_null(s.world_state.entities.get_entity(id))
	assert_true(s.supplies.inventory.remove(&"pack", &"filler_0", 1).ok)
	assert_true(bow.pickup(id).ok)
	assert_false(bow.pickup(id).ok)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"arrow"), 1)


func test_right_aim_slows_movement_and_pause_releases_the_held_input() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	_stock(s)
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = true
	event.position = Vector2(900, 350)
	assert_true(s.held_items.world_mouse(event))
	assert_true(s.player.bow_aiming)
	Input.action_press(&"move_right")
	Input.action_press(&"sprint")
	s.player._physics_process(1.0 / 60.0)
	Input.action_release(&"move_right")
	Input.action_release(&"sprint")
	assert_almost_eq(s.player.velocity.length(), 28.8, 0.001)
	assert_eq(s.player.activity, &"walk")
	s.set_paused(true)
	assert_false(s.player.bow_aiming)
