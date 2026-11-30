extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const F := preload("res://tests/fixtures/inventory_fixture.gd")


func _start() -> GameSession:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	s._wildlife.advance()
	return s


func _events(s: GameSession) -> Variant:
	var events: Variant = s._wildlife.get("camp_events")
	assert_not_null(events, "真实世界须接入营地事件，而非只有独立时钟")
	return events


func _fire(s: GameSession, cell: Vector2i) -> BuildingState:
	var b := BuildingState.new()
	b.instance_id = &"facility_camp_world_fire"
	b.definition_id = &"b_firepit"
	b.origin = cell
	b.health = 180.0
	b.fuel_minutes = 600.0
	b.lit = true
	var e := WorldEntityState.new()
	e.instance_id = b.instance_id
	e.kind = &"facility"
	e.display_name = "篝火"
	e.position = s.grid.cell_to_world(cell + Vector2i.DOWN)
	assert_true(s.world_state.entities.register(e).ok)
	s.buildings.install(b, Rect2i(cell, Vector2i.ONE))
	return b


func test_actual_lit_camp_requires_existing_human_facing_and_real_line_of_sight() -> void:
	var s := _start()
	var events: Variant = _events(s)
	if events == null:
		return
	var human := s._wildlife.humans.actors[0]
	var cell := s.grid.world_to_cell(human.home) + Vector2i(-5, 0)
	var b := _fire(s, cell)
	var at := s.grid.cell_to_world(cell)
	human.facing = human.position.direction_to(at) * -1.0
	events.advance_live()
	assert_eq(events.phase, &"idle", "背后有火不等于看见")
	human.facing *= -1.0
	s.world_clock.game_minutes += 5.0
	events.advance_live()
	assert_eq(events.phase, &"warned")
	var event: Dictionary = events.to_snapshot().event
	assert_eq(event.anchor_id, String(b.instance_id))
	assert_false("\n" in s._message.text, "底部只放简短通知，完整地点和阶段留在日记")
	assert_string_contains(events.journal_line(), "篝火")
	assert_string_contains(events.journal_line(), s.island_layout.region_at(cell))
	assert_string_contains(events.journal_line(), "%d东 / %d南" % [cell.x, cell.y])
	assert_eq(event.ready_at - event.warn_at, 240.0)
	assert_between(event.participants.size(), 1, 4)
	assert_eq(s._wildlife.humans.actors.size(), 7, "只用现有人类，不刷新袭击者")
	assert_false(events.can_damage())


func test_outdoor_hunted_meat_needs_no_built_camp_and_keeps_personal_scent_separate() -> void:
	var s := _start()
	var events: Variant = _events(s)
	if events == null:
		return
	var dog := s._wildlife.fauna.dogs[0]
	var boar := s.combat.boars[0]
	boar.position = dog.home + Vector2(64, 0)
	boar.entity.position = boar.position
	boar.receive_hit(1000.0, boar.position)
	s.survival_state.scent_minutes = 240.0
	s.world_clock.game_minutes += 5.0
	events.advance_live()
	assert_eq(events.phase, &"warned", "个人驱味不能抹掉真实猎物的食味")
	if events.phase != &"warned":
		return
	var event: Dictionary = events.to_snapshot().event
	assert_eq(event.kind, "pack")
	assert_eq(event.anchor_id, String(boar.entity.instance_id))
	assert_eq(event.participants.size(), 3)
	assert_true(s.buildings.facilities.is_empty())
	assert_eq(s._wildlife.fauna.dogs.size(), 6)


func test_warning_then_real_orders_and_dynamic_presence_gate_each_structure_hit() -> void:
	var s := _start()
	var events: Variant = _events(s)
	if events == null:
		return
	var human := s._wildlife.humans.actors[0]
	var cell := s.grid.world_to_cell(human.home) + Vector2i(-5, 0)
	var b := _fire(s, cell)
	var at := s.grid.cell_to_world(cell)
	human.facing = human.position.direction_to(at)
	s.player.position = at + Vector2(0, 100)
	s.world_clock.game_minutes += 5.0
	events.advance_live()
	assert_eq(events.phase, &"warned")
	events.advance_live()
	s.world_clock.game_minutes += 240.0
	events.advance_live()
	assert_eq(events.phase, &"active")
	if events.phase != &"active":
		return
	assert_false("\n" in s._message.text, "开始出征的通知不能把底栏顶进快捷栏")
	assert_false(human.camp_order.is_empty())
	var before := b.health
	s._wildlife.humans._damage_structure(human, b.instance_id, 14.0)
	assert_eq(b.health, before - 14.0, "最终伤害仍由BuildingService处理")
	s.player.position = at + Vector2(81.0 * WorldGrid.CELL_SIZE, 0)
	s._wildlife.humans._damage_structure(human, b.instance_id, 14.0)
	assert_eq(b.health, before - 14.0, "离开后即使尚未下一步采样也不能沿用旧授权")
	s.world_clock.game_minutes += 180.0
	events.advance_live()
	assert_eq(events.phase, &"idle")
	if human.camp_order.is_empty():
		return
	assert_eq(human.camp_order.phase, "return")
	assert_gt(events.to_snapshot().cooldown_until, s.world_clock.game_minutes)


func test_destroyed_anchor_withdraws_synchronously_preserves_inventory_and_return_order() -> void:
	var s := _start()
	var events: Variant = _events(s)
	if events == null:
		return
	var human := s._wildlife.humans.actors[0]
	var cell := s.grid.world_to_cell(human.home) + Vector2i(-5, 0)
	var b := _fire(s, cell)
	var at := s.grid.cell_to_world(cell)
	human.facing = human.position.direction_to(at)
	s.player.position = at + Vector2(0, 100)
	s.world_clock.game_minutes += 5.0
	events.advance_live()
	events.advance_live()
	s.world_clock.game_minutes += 240.0
	events.advance_live()
	assert_eq(events.phase, &"active")
	if events.phase != &"active":
		return
	var pack := s.supplies.inventory.get_inventory(&"pack").to_snapshot()
	assert_true(s.buildings.damage(b.instance_id, 1000.0).ok)
	assert_eq(events.phase, &"idle", "不得留下同帧不能读回的活动锚点")
	if human.camp_order.is_empty():
		return
	assert_eq(human.camp_order.phase, "return")
	assert_eq(s.supplies.inventory.get_inventory(&"pack").to_snapshot(), pack)
	assert_true(events.validate_world().ok, "合法返程不能要求目标仍完好")


func test_existing_party_walks_and_hits_actual_facility_then_really_returns_home() -> void:
	var s := _start()
	var events: Variant = _events(s)
	if events == null:
		return
	var human := s._wildlife.humans.actors[0]
	var home := human.home
	var cell := s.grid.world_to_cell(home) + Vector2i(-5, 0)
	var b := _fire(s, cell)
	var at := s.grid.cell_to_world(cell)
	human.facing = human.position.direction_to(at)
	s.player.position = at + Vector2(0, 60.0 * WorldGrid.CELL_SIZE)
	s.world_clock.game_minutes += 5.0
	events.advance_live()
	events.advance_live()
	s.world_clock.game_minutes += 240.0
	events.advance_live()
	assert_eq(events.phase, &"active")
	if events.phase != &"active":
		return
	for frame: int in 240:
		s.combat.advance(0.05, false, &"")
		if b.health < 180.0:
			break
	assert_lt(b.health, 180.0, "真实路线、前摇与原BuildingService伤害链必须走通")
	assert_ne(human.position, home)
	assert_eq(human.home, home)
	var before_return := human.position
	events.finish(&"test_withdrawal")
	assert_eq(human.position, before_return, "撤回只下令，不能瞬移")
	assert_eq(human.camp_order.phase, "return")
	for frame: int in 400:
		s.combat.advance(0.05, false, &"")
		if human.camp_order.is_empty():
			break
	assert_almost_eq(human.position.distance_to(home), 0.0, 0.001)
	assert_true(human.camp_order.is_empty())
	assert_gt(human.health, 0.0)
	assert_eq(s._wildlife.humans.actors.size(), 7)


func test_closed_chest_food_does_not_create_odor_and_distant_camp_waits_one_day() -> void:
	var s := _start()
	var events: Variant = _events(s)
	if events == null:
		return
	var dog := s._wildlife.fauna.dogs[0]
	var bag := InventoryState.new()
	bag.container_id = &"closed_camp_food"
	var meat := ItemStack.new()
	meat.instance_id = &"closed_camp_meat"
	meat.definition_id = &"raw_meat"
	meat.quantity = 2
	meat.freshness_remaining_game_minutes = 200.0
	bag.stacks.append(meat)
	assert_true(s.supplies.inventory.register_inventory(bag).ok)
	var box := WorldEntityState.new()
	box.instance_id = bag.container_id
	box.kind = &"container"
	box.position = dog.home + Vector2(32, 0)
	assert_true(s.world_state.entities.register(box).ok)
	s.world_clock.game_minutes += 5.0
	events.advance_live()
	assert_eq(events.phase, &"idle")
	var human := s._wildlife.humans.actors[0]
	var cell := s.grid.world_to_cell(human.home) + Vector2i(-5, 0)
	var b := _fire(s, cell)
	human.facing = human.position.direction_to(s.grid.cell_to_world(cell))
	s.world_clock.game_minutes += 5.0
	events.advance_live()
	assert_eq(events.phase, &"warned")
	if events.phase != &"warned":
		return
	s.world_clock.game_minutes += 240.0 + 1439.0
	events.advance_live()
	assert_eq(events.phase, &"warned")
	assert_eq(b.health, 180.0)
	assert_true(human.camp_order.is_empty())
	s.world_clock.game_minutes += 1.0
	events.advance_live()
	assert_eq(events.phase, &"idle")
	assert_eq(b.health, 180.0)
	assert_true(human.camp_order.is_empty())
	assert_eq(s.supplies.inventory.get_inventory(bag.container_id).stacks[0].quantity, 2)


func _smoker(s: GameSession, cell: Vector2i) -> BuildingState:
	var b := BuildingState.new()
	b.instance_id = &"facility_camp_smoker"
	b.definition_id = &"b_smoker"
	b.origin = cell
	b.health = 180.0
	b.smoker = SmokerState.new(b.instance_id, s.supplies.inventory, s.supplies.locks)
	assert_true(b.smoker.register_containers().ok)
	var entity := WorldEntityState.new()
	entity.instance_id = b.instance_id
	entity.kind = &"facility"
	entity.position = s.grid.cell_to_world(cell + Vector2i.DOWN)
	assert_true(s.world_state.entities.register(entity).ok)
	s.buildings.install(b, Rect2i(cell, Vector2i(2, 1)))
	for row: Array in [[&"raw_meat", 2], [&"salt", 1], [&"wood", 2]]:
		var item := F.stack(StringName("smoker_" + String(row[0])), row[0], row[1])
		if row[0] == &"raw_meat":
			item.freshness_remaining_game_minutes = (
				s.definitions.get_definition(row[0]).shelf_life_game_minutes
			)
		assert_true(s.supplies.inventory.add(&"pack", item).ok)
		assert_true(b.smoker.deposit(item.instance_id, row[1]).ok)
	assert_true(b.smoker.enqueue(&"r_smoke_meat").ok)
	return b


func test_smoking_finishes_before_warning_but_observed_food_memory_still_starts_party() -> void:
	var s := _start()
	var events: Variant = _events(s)
	if events == null:
		return
	var dog := s._wildlife.fauna.dogs[0]
	var cell := s.grid.world_to_cell(dog.home) + Vector2i(-6, 0)
	var b := _smoker(s, cell)
	for member: WildDog in s._wildlife.fauna.dogs:
		if member.pack_id == dog.pack_id:
			member.position += Vector2(19.0 * 16.0, 0)
			member.entity.position = member.position
	var at := (Vector2(cell) + Vector2(1, 0.5)) * 16.0
	assert_gt(dog.position.distance_to(at), 24.0 * 16.0)
	s.world_clock.game_minutes += 5.0
	events.advance_live()
	assert_eq(events.phase, &"idle", "食味按来源中心24米，不能借设施近侧边缘扩大半径")
	if events.phase != &"idle":
		return
	for member: WildDog in s._wildlife.fauna.dogs:
		if member.pack_id == dog.pack_id:
			member.position -= Vector2(19.0 * 16.0, 0)
			member.entity.position = member.position
	s.world_clock.game_minutes += 5.0
	events.advance_live()
	assert_eq(events.phase, &"warned")
	if events.phase != &"warned":
		return
	assert_eq(events.to_snapshot().event.anchor_id, String(b.instance_id))
	assert_true(b.smoker.advance(60.0).ok)
	assert_true(b.smoker.queue.is_empty())
	assert_eq(s.supplies.inventory.get_inventory(b.smoker.output_id).stacks[0].quantity, 2)
	s.player.position = at + Vector2(0, 70.0 * 16.0)
	events.advance_live()
	s.world_clock.game_minutes += 240.0
	events.advance_live()
	assert_eq(events.phase, &"active", "4小时前实际闻到的地点记忆不依赖60分钟作业仍在燃烧")
	assert_eq(dog.camp_order.facility_id, String(b.instance_id))
	assert_true(events.validate_world().ok)


func test_completed_smoker_waiting_for_output_room_emits_no_new_food_source() -> void:
	var s := _start()
	var events: Variant = _events(s)
	if events == null:
		return
	var dog := s._wildlife.fauna.dogs[0]
	var cell := s.grid.world_to_cell(dog.home) + Vector2i(-6, 0)
	var b := _smoker(s, cell)
	for i: int in 10:
		var item := F.stack(
			StringName("full_smoker_%d" % i),
			&"smoked_meat",
			s.definitions.get_definition(&"smoked_meat").stack_limit
		)
		item.freshness_remaining_game_minutes = (
			s.definitions.get_definition(&"smoked_meat").shelf_life_game_minutes
		)
		assert_true(s.supplies.inventory.add(b.smoker.output_id, item).ok)
	var complete := b.smoker.advance(60.0)
	assert_false(complete.ok, "成品格满，正式队列仍保留等待取货")
	assert_eq(b.smoker.queue.size(), 1)
	if b.smoker.queue.is_empty():
		return
	assert_eq(s.supplies.locks.remaining(b.smoker.queue[0]), 0.0)
	s.world_clock.game_minutes += 60.0
	events.advance_live()
	assert_eq(events.phase, &"idle", "保留队列记录不等于仍在实际熏制")


func test_opaque_wall_blocks_camp_discovery_until_real_line_is_clear() -> void:
	var s := _start()
	var events: Variant = _events(s)
	if events == null:
		return
	var human := s._wildlife.humans.actors[0]
	var home_cell := s.grid.world_to_cell(human.home)
	var cell := home_cell + Vector2i(-5, 0)
	_fire(s, cell)
	human.facing = Vector2.LEFT
	var wall := home_cell + Vector2i(-2, 0)
	s.buildings.rules.navigation.set_cells([wall], true)
	s.world_clock.game_minutes += 5.0
	events.advance_live()
	assert_eq(events.phase, &"idle")
	s.buildings.rules.navigation.set_cells([wall], false)
	s.world_clock.game_minutes += 5.0
	events.advance_live()
	assert_eq(events.phase, &"warned")


func test_bay_signal_cancels_existing_party_before_any_further_structure_damage() -> void:
	var s := _start()
	var events: Variant = _events(s)
	if events == null:
		return
	var human := s._wildlife.humans.actors[0]
	var cell := s.grid.world_to_cell(human.home) + Vector2i(-5, 0)
	var b := _fire(s, cell)
	var at := s.grid.cell_to_world(cell)
	human.facing = human.position.direction_to(at)
	s.player.position = at + Vector2(0, 100)
	s.world_clock.game_minutes += 5.0
	events.advance_live()
	events.advance_live()
	s.world_clock.game_minutes += 240.0
	events.advance_live()
	assert_eq(events.phase, &"active")
	if events.phase != &"active":
		return
	s.expedition.rescue.status = &"signaling"
	s.bay.defense_started.emit()
	assert_eq(events.phase, &"idle")
	assert_eq(human.camp_order.phase, "return")
	s._wildlife.humans._damage_structure(human, b.instance_id, 14.0)
	assert_eq(b.health, 180.0)
