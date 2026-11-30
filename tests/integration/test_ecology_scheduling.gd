extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const CLOCK := preload("res://src/world/world_clock.gd")
const F := preload("res://tests/fixtures/inventory_fixture.gd")


class CountedHuman:
	extends HumanScavenger
	var decisions := 0

	func _step(dt: float, target: Vector2, night: bool, sneaking: bool, player_lit: bool) -> void:
		decisions += 1
		super._step(dt, target, night, sneaking, player_lit)


func _start(populate := true) -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	if populate:
		app.active_session._wildlife.advance()
	return app


func test_far_deer_waits_for_full_second_then_consumes_all_elapsed_time() -> void:
	var s: GameSession = _start().active_session
	var actor := s.combat.deer[0]
	s.player.position = s.grid.cell_to_world(Vector2i(256, 416))
	assert_gt(actor.position.distance_to(s.player.position), 48.0 * WorldGrid.CELL_SIZE)
	actor.phase = &"graze"
	actor.remaining = 8.0
	s.combat.advance(0.75, false, &"")
	assert_eq(actor.remaining, 8.0, "远体未满1秒不运行AI")
	s.combat.advance(0.25, false, &"")
	assert_almost_eq(actor.remaining, 7.0, 0.000001, "满1秒消费全部累计时间")


func test_far_actor_reduces_real_state_decisions_without_resetting_pursuit() -> void:
	var s: GameSession = _start().active_session
	var original := s.combat.humans[0]
	var actor: CountedHuman = autofree(CountedHuman.new())
	s.add_child(actor)
	actor.setup(original.entity, original.definition, s.buildings.rules.navigation, original.home)
	s.combat.humans.erase(original)
	s.combat.humans.append(actor)
	s.player.position = s.grid.cell_to_world(Vector2i(256, 416))
	actor.health = 40.0
	actor.phase = &"search"
	actor.remaining = 8.0
	actor.last_known = actor.home
	for tick: int in 20:
		s.combat.advance(0.05, false, &"")
	assert_eq(actor.decisions, 1, "低频不能在一次advance内重放20个0.05秒AI步")
	assert_almost_eq(actor.remaining, 7.0, 0.000001)
	assert_eq(actor.health, 40.0)
	assert_eq(actor.last_known, actor.home)


func test_unfinished_far_time_survives_real_save_and_load() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var actor := s.combat.deer[0]
	s.player.position = s.grid.cell_to_world(Vector2i(256, 416))
	actor.phase = &"graze"
	actor.remaining = 8.0
	actor.health = 25.0
	s.combat.advance(0.75, false, &"")
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	actor = s.combat.deer[0]
	assert_eq(actor.remaining, 8.0)
	assert_eq(actor.health, 25.0)
	s.combat.advance(0.25, false, &"")
	assert_almost_eq(actor.remaining, 7.0, 0.000001)


func test_returning_to_near_does_not_replay_old_time_as_a_player_attack() -> void:
	var s: GameSession = _start().active_session
	var actor := s.combat.humans[0]
	s.player.position = s.grid.cell_to_world(Vector2i(256, 416))
	actor.phase = &"warning"
	actor.remaining = 0.3
	actor._strike_at = actor.position + Vector2.DOWN * 16.0
	s.combat.advance(0.75, false, &"")
	s.player.position = actor._strike_at
	var health := s.survival_state.health
	s.combat.advance(0.05, false, &"")
	assert_eq(s.survival_state.health, health, "重回近距不能拿过去0.75秒补打玩家")
	assert_eq(actor.phase, &"recover")
	assert_almost_eq(actor.remaining, actor._recovery - 0.5, 0.000001)


func test_32_near_slots_include_bay_and_do_not_grant_overflow_attack_slots() -> void:
	var s: GameSession = _start().active_session
	var original := s.combat.humans[0]
	s.player.position = original.home
	# Synthetic actor fixture checks scheduling capacity, not original-map population/performance.
	for population: Array in [
		s.combat.boars,
		s.combat.deer,
		s.combat.humans,
		s.combat.dogs,
		s.combat.listeners,
		s.combat.callers,
		s.combat.wardens
	]:
		population.clear()
	var actors: Array[CountedHuman] = []
	for index: int in 33:
		var entity := WorldEntityState.new()
		entity.instance_id = StringName("ecology_fixture_%02d" % index)
		entity.kind = &"human"
		entity.position = s.player.position + Vector2.RIGHT * (index + 2) * 8.0
		var actor: CountedHuman = autofree(CountedHuman.new())
		s.add_child(actor)
		actor.setup(entity, original.definition, s.buildings.rules.navigation, entity.position)
		actor.phase = &"chase"
		s.combat.humans.append(actor)
		actors.append(actor)
	for index: int in 2:
		var patrol := BayRaider.new()
		s.bay.add_child(patrol)
		patrol.setup(false, s.player.position + Vector2.UP * index, s.buildings.rules.navigation)
		s.bay.raiders.append(patrol)
	s.combat.advance(0.05, false, &"")
	var precise := 0
	for actor: CountedHuman in actors:
		precise += int(actor.decisions > 0)
	assert_eq(precise, 30, "32名近活跃名额包含两个Bay事件体")
	for index: int in range(30, 33):
		assert_eq(actors[index].decisions, 0)
		assert_false(actors[index].attack_allowed, "第33个以后的低频体不能获玩家攻击资格")
	s.bay.raiders.clear()
	for actor: CountedHuman in actors:
		actor.position = s.player.position + Vector2.RIGHT * 32.0
	s.combat.humans.reverse()
	s.combat.refresh_engagements()
	var near: Dictionary = s.combat.ecology.near
	assert_eq(near.size(), 32)
	assert_true(near.has(actors[0].entity.instance_id), "距离相同按稳定ID选择，不跟数组顺序变化")
	assert_false(near.has(actors[32].entity.instance_id))
	for index: int in 32:
		actors[index].phase = &"recover"
		actors[index].remaining = actors[index]._recovery
	actors[32].phase = &"search"
	actors[32].remaining = 12.0
	s.player.activity = &"walk"
	for tick: int in 20:
		s.combat.advance(0.05, false, &"")
	assert_eq(actors[32].decisions, 1, "overflow持续脚步cue只在低频批次完成后采样")
	assert_eq(actors[32].remaining, 12.0, "本次新声源不能消耗批次过去的时间")


func test_37_requires_valid_pending_but_36_defaults_only_on_restore_copy() -> void:
	var s: GameSession = _start().active_session
	var data := SessionRestorer.capture(s)
	assert_eq(SaveRepository.CONTENT_VERSION, 37)
	assert_true(data.combat.has("ecology_pending"))
	if not data.combat.has("ecology_pending"):
		return
	for fault: Variant in [
		null,
		{"unknown_actor": 0.5},
		{"forest_boar_01": -0.1},
		{"forest_boar_01": 1.0},
		{"forest_boar_01": "0.5"}
	]:
		var invalid := data.duplicate(true)
		if fault == null:
			invalid.combat.erase("ecology_pending")
		else:
			invalid.combat.ecology_pending = fault
		var candidate: GameSession = _start(false).active_session
		var rejected := SessionRestorer.restore(candidate, invalid, 37)
		assert_eq(rejected.code, &"invalid_combat", "拒绝必须来自余量入口")
	data.combat.erase("ecology_pending")
	var original := data.duplicate(true)
	var candidate: GameSession = _start(false).active_session
	var migrated := SessionRestorer.restore(candidate, data, 36)
	assert_true(migrated.ok, String(migrated.code))
	assert_eq(data, original)
	assert_eq(candidate.combat.to_snapshot().ecology_pending, {})


func test_camp_presence_change_consumes_old_time_before_granting_new_authority() -> void:
	var s: GameSession = _start().active_session
	var actor := s.combat.humans[0]
	var events := s._wildlife.camp_events
	var fire := BuildingState.new()
	fire.instance_id = &"facility_ecology_camp"
	fire.definition_id = &"b_firepit"
	fire.origin = s.grid.world_to_cell(actor.home) + Vector2i(-5, 0)
	fire.health = 180.0
	var entity := WorldEntityState.new()
	entity.instance_id = fire.instance_id
	entity.kind = &"facility"
	entity.position = s.grid.cell_to_world(fire.origin)
	assert_true(s.world_state.entities.register(entity).ok)
	s.buildings.install(fire, Rect2i(fire.origin, Vector2i.ONE))
	assert_true(
		(
			events
			. offer(
				&"scout",
				fire.instance_id,
				entity.position,
				[actor.entity.instance_id],
				s.world_clock.game_minutes
			)
			. ok
		)
	)
	assert_true(events.advance_to(s.world_clock.game_minutes + 240.0, true).ok)
	events._bind_authority()
	assert_false(actor.camp_order.is_empty())
	s.player.position = entity.position + Vector2.RIGHT * 81.0 * WorldGrid.CELL_SIZE
	assert_true(events.advance_to(events.to_snapshot().now, false).ok)
	events._bind_authority()
	actor.phase = &"search"
	actor.remaining = 8.0
	var before := actor.position
	s.combat.advance(0.75, false, &"")
	s.player.position = entity.position + Vector2.UP * 64.0
	assert_true(events.advance_to(events.to_snapshot().now, true).ok)
	events._bind_authority()
	assert_eq(actor.position, before, "旧无授权余量不能借回场后的授权移动或打设施")
	assert_almost_eq(actor.remaining, 7.25, 0.000001)
	s.combat.advance(0.05, false, &"")
	assert_gt(actor.position.distance_to(before), 0.0, "新授权仅用于本次真实推进")


func test_48_metre_boundary_and_cave_space_are_separate_from_screen_visibility() -> void:
	var s: GameSession = _start().active_session
	var actor := s.combat.humans[0]
	s.player.position = actor.home
	actor.position = actor.home + Vector2.RIGHT * 48.0 * WorldGrid.CELL_SIZE
	s.combat.refresh_engagements()
	assert_true(s.combat.ecology.near.has(actor.entity.instance_id))
	actor.position.x += 0.5
	s.combat.refresh_engagements()
	assert_false(s.combat.ecology.near.has(actor.entity.instance_id))
	var warden := s.combat.wardens[0]
	# Synthetic distance/space boundary; this point is outside the cave's full bounds.
	s.player.position = s.grid.cell_to_world(Vector2i(15, 29))
	assert_lt(warden.position.distance_to(s.player.position), 48.0 * WorldGrid.CELL_SIZE)
	assert_ne(
		s.grid.space_at(s.grid.world_to_cell(warden.position)),
		s.grid.space_at(s.grid.world_to_cell(s.player.position))
	)
	s.combat.refresh_engagements()
	assert_false(s.combat.ecology.near.has(warden.entity.instance_id))


func test_far_chase_crosses_loss_boundary_then_consumes_remainder_as_search_time() -> void:
	var s: GameSession = _start().active_session
	var actor := s.combat.humans[0]
	s.player.position = s.grid.cell_to_world(Vector2i(256, 416))
	actor.phase = &"chase"
	actor._lost = 3.8
	actor.last_known = actor.home
	s.combat.advance(1.0, false, &"")
	assert_eq(actor.phase, &"search")
	assert_almost_eq(actor._lost, 4.0, 0.000001)
	assert_almost_eq(actor.remaining, 11.2, 0.000001, "过4秒丢失门槛后不能丢弃本批剩余时间")


func test_pending_for_an_actor_killed_before_next_tick_is_not_saved_as_living() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var actor := s.combat.deer[0]
	s.player.position = s.grid.cell_to_world(Vector2i(256, 416))
	s.combat.advance(0.75, false, &"")
	actor.receive_hit(1000.0, actor.position)
	assert_false(s.combat.to_snapshot().ecology_pending.has(String(actor.entity.instance_id)))
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)


func test_bay_far_clock_uses_real_seconds_and_its_pending_survives_json_codec() -> void:
	var s: GameSession = _start().active_session
	var buoy := s.world_state.entities.get_entity(&"rescue_buoy")
	s.player.position = buoy.position
	# Explicit signal fixture isolates AI seconds from event real seconds.
	var fire := BuildingState.new()
	fire.instance_id = &"ecology_bay_fixture"
	fire.definition_id = &"b_signal_brazier"
	fire.health = 300.0
	var entity := WorldEntityState.new()
	entity.instance_id = fire.instance_id
	entity.kind = &"facility"
	entity.position = buoy.position
	assert_true(s.world_state.entities.register(entity).ok)
	s.bay.fire = fire
	s.bay.seconds = 1.0
	s.expedition.rescue.status = &"signaling"
	var actor := BayRaider.new()
	s.bay.add_child(actor)
	actor.setup(
		false,
		buoy.position + Vector2.LEFT * 60.0 * WorldGrid.CELL_SIZE,
		s.buildings.rules.navigation
	)
	actor.cooldown = 3.0
	actor.health = 40.0
	s.bay.raiders.append(actor)
	s.combat.advance(4.0, false, &"", 0.75, 2.0)
	assert_almost_eq(s.bay.seconds, 1.75, 0.000001)
	assert_eq(actor.cooldown, 3.0)
	var encoded := SnapshotCodec.json_copy(s.combat.to_snapshot()) as Dictionary
	assert_almost_eq(encoded.ecology_pending.bay_0, 0.75, 0.000001)
	assert_true(s.combat.restore(encoded).ok, "Bay身份在恢复combat时已经存在")
	s.combat.advance(4.0, false, &"", 0.25, 2.0)
	assert_almost_eq(s.bay.seconds, 2.0, 0.000001)
	assert_almost_eq(actor.cooldown, 2.0, 0.000001, "4倍AI秒不能把Bay的0.25秒当4秒")
	assert_eq(actor.health, 40.0)
	actor.position = buoy.position + Vector2.LEFT * 3.0 * WorldGrid.CELL_SIZE
	actor.attention = 0.0
	actor.windup = 0.0
	var wall := s.grid.world_to_cell(buoy.position) + Vector2i.LEFT
	s.buildings.rules.navigation.set_footprint(Rect2i(wall, Vector2i.ONE), true)
	assert_false(actor.can_see_player(s.player.position), "墙遮住视线，回归只测脚步声")
	s.player.activity = &"walk"
	s.combat.advance(0.05, false, &"", 0.05, 0.05 / CLOCK.REAL_SECONDS_PER_GAME_MINUTE)
	assert_eq(actor.interest, s.player.position, "Bay事件体沿自身现实秒调度接收本次4米脚步")
	assert_almost_eq(actor.attention, 3.95, 0.000001)


func test_returning_near_settles_graze_time_before_sampling_new_player_scent() -> void:
	var s: GameSession = _start().active_session
	var actor := s.combat.deer[0]
	s.player.position = s.grid.cell_to_world(Vector2i(256, 416))
	actor.phase = &"graze"
	actor.remaining = 8.0
	s.combat.advance(0.75, false, &"")
	var before := actor.position
	s.player.position = before + Vector2.DOWN * 64.0
	s.combat.advance(0.05, false, &"")
	assert_eq(actor.phase, &"flee")
	assert_almost_eq(actor.remaining, 7.25, 0.000001, "旧.75秒先用于吃草，不能追溯成为惊奔")
	assert_lte(actor.position.distance_to(before), 2.73, "仅本次.05秒按3.4m/s惊奔")


func test_active_far_order_pending_has_same_motion_after_real_save_reload() -> void:
	for dog: bool in [false, true]:
		var app := _start()
		var s: GameSession = app.active_session
		var actor: Node2D = s.combat.dogs[0] if dog else s.combat.humans[0]
		var anchor: WorldEntityState
		if dog:
			var boar := s.combat.boars[0]
			boar.position = actor.home + Vector2.RIGHT * 64.0
			boar.entity.position = boar.position
			boar.receive_hit(1000.0, boar.position)
			anchor = boar.entity
		else:
			var definition: BuildingDefinition = s.definitions.get_definition(&"b_firepit")
			var site := s.grid.world_to_cell(actor.home) + Vector2i(-5, 0)
			var area := PlacementRules.footprint(definition, site, 0)
			s.player.position = s.grid.cell_to_world(site + Vector2i.DOWN * 2)
			var legal := s.buildings.evaluate(&"b_firepit", site, 0, s.player.position)
			assert_true(legal.ok, String(legal.code))
			var fire := BuildingState.new()
			fire.instance_id = &"facility_ecology_restore"
			fire.definition_id = &"b_firepit"
			fire.origin = site
			fire.health = 180.0
			anchor = WorldEntityState.new()
			anchor.instance_id = fire.instance_id
			anchor.kind = &"facility"
			anchor.position = s.grid.cell_to_world(PlacementRules.entrance(area, 0, definition))
			assert_true(s.world_state.entities.register(anchor).ok)
			s.buildings.install(fire, area)
		var id: StringName = actor.entity.instance_id
		var events := s._wildlife.camp_events
		var goal := (
			anchor.position
			if dog
			else s.grid.cell_to_world(s.buildings.facilities[anchor.instance_id].origin)
		)
		assert_true(
			(
				events
				. offer(
					&"pack" if dog else &"scout",
					anchor.instance_id,
					goal,
					[id],
					s.world_clock.game_minutes
				)
				. ok
			)
		)
		s.world_clock.game_minutes += CampEvents.WARNING
		assert_true(events.advance_to(s.world_clock.game_minutes, true).ok)
		for direction: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			var candidate := goal + direction * 60.0 * 16.0
			if (
				s.grid.is_walkable(s.grid.world_to_cell(candidate))
				and actor.position.distance_to(candidate) > 48.0 * 16.0
				and s.combat._same_space(candidate, goal)
			):
				s.player.position = candidate
				break
		assert_true(s.grid.is_walkable(s.grid.world_to_cell(s.player.position)))
		assert_gt(actor.position.distance_to(s.player.position), 48.0 * 16.0)
		events.advance_live()
		assert_true(actor.get("_camp_active"))
		s.combat.advance(0.75, false, &"")
		assert_true(app.save_game("quick").ok)
		s.advance_simulation(0.25)
		var expected := actor.position
		var loaded: OperationResult = app.load_game("quick")
		assert_true(loaded.ok, String(loaded.code))
		if not loaded.ok:
			return
		s = app.active_session
		s.set_process(false)
		actor = s.combat.dogs[0] if dog else s.combat.humans[0]
		assert_false(s._wildlife.camp_events.can_damage(), "恢复运动状态不恢复设施伤害许可")
		if not dog:
			var health: float = s.buildings.facilities[anchor.instance_id].health
			s._wildlife.humans._damage_structure(actor, anchor.instance_id, 14.0)
			assert_eq(s.buildings.facilities[anchor.instance_id].health, health)
		s.advance_simulation(0.25)
		assert_almost_eq(actor.position.x, expected.x, 0.001, "合法.75秒不能因派生授权默认false而吞掉")
		assert_almost_eq(actor.position.y, expected.y, 0.001)
		assert_eq(actor.entity.instance_id, id)


func test_discrete_caller_noise_settles_receiver_time_before_creating_new_search() -> void:
	var s: GameSession = _start().active_session
	var caller := s.combat.callers[0]
	var warden := s.combat.wardens[0]
	s.player.position = s.grid.cell_to_world(Vector2i(256, 416))
	assert_lt(warden.position.distance_to(caller.position), 24.0 * 16.0)
	assert_true(s.combat._same_space(caller.position, warden.position))
	warden.phase = &"rest"
	s.combat.advance(0.75, false, &"")
	var before := warden.position
	# A real connected call signal; the caller's telegraph is covered by its combat tests.
	caller.called.emit(caller, caller.position, 24.0)
	assert_eq(warden.phase, &"search")
	assert_eq(warden.last_known, caller.position)
	s.combat.advance(0.25, false, &"")
	assert_eq(warden.position, before, "新鸣叫不能把接收者过去.75秒当作追声移动")
	assert_eq(warden.remaining, 12.0)


func _crowded_deer(s: GameSession) -> ForestDeer:
	var target := s.combat.deer[0]
	for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		var candidate := target.position + direction * 28.0
		var end := candidate + candidate.direction_to(target.position) * BowCombat.SPEED * 0.2
		var clear := s.grid.has_line_of_sight(candidate, end)
		for entity: WorldEntityState in s.world_state.entities.get_all():
			if entity.kind == &"tree" and not entity.depleted:
				var nearest := Geometry2D.get_closest_point_to_segment(
					entity.position, candidate, end
				)
				clear = clear and nearest.distance_to(entity.position) > 4.0
		if clear:
			s.player.position = candidate
			break
	assert_almost_eq(s.player.position.distance_to(target.position), 28.0, 0.001)
	# Explicit 32-actor scheduler fixture; it does not represent original-map pressure.
	for index: int in 32:
		var entity := WorldEntityState.new()
		entity.instance_id = StringName("ecology_hit_crowd_%d" % index)
		entity.kind = &"human"
		entity.position = (
			s.player.position + s.player.position.direction_to(target.position).orthogonal() * 16.0
		)
		assert_true(s.world_state.entities.register(entity).ok)
		var actor := HumanScavenger.new()
		s.add_child(actor)
		actor.setup(
			entity,
			s.definitions.get_definition(&"e_scavenger"),
			s.buildings.rules.navigation,
			entity.position
		)
		actor.phase = &"recover"
		actor.remaining = 2.0
		s.combat.humans.append(actor)
	return target


func test_actual_melee_and_arrow_hit_settle_only_the_struck_overflow_actor() -> void:
	for arrow: bool in [false, true]:
		var s: GameSession = _start().active_session
		var target := _crowded_deer(s)
		target.phase = &"graze"
		target.remaining = 8.0
		s.combat.advance(0.75, false, &"")
		assert_false(s.combat.ecology.near.has(target.entity.instance_id))
		var before := target.position
		if arrow:
			# A real projectile/contact path; bow windup and inventory costs have separate tests.
			var shot := {
				"id": &"ecology_hit_arrow",
				"origin": s.player.position,
				"direction": s.player.position.direction_to(target.position),
				"travelled": 0.0,
				"damage": 10.0,
				"recoverable": false
			}
			assert_true(s.combat.ranged._fly(shot, 0.2))
			assert_eq(target.health, 25.0)
		else:
			var spear := F.stack(&"ecology_hit_spear", &"spear")
			spear.durability = 60.0
			assert_true(s.supplies.inventory.add(&"pack", spear).ok)
			assert_true(s.combat.start_swing(spear.instance_id, target.position).ok)
			s.combat._strike()
			assert_eq(target.health, 15.0)
		assert_eq(target.phase, &"flee")
		assert_almost_eq(target.remaining, 7.25, 0.000001, "真命中前先结清目标旧吃草时间")
		s.combat.advance(0.25, false, &"")
		assert_eq(target.position, before, "未满下一低频秒，命中新生成的惊奔不能追溯移动")


func test_old_hit_candidate_that_moves_out_after_sync_is_not_hit_or_worn() -> void:
	for arrow: bool in [false, true]:
		var s: GameSession = _start().active_session
		var target := _crowded_deer(s)
		target._flee(s.player.position)
		assert_eq(target.phase, &"flee")
		s.combat.advance(0.75, false, &"")
		var before := target.position
		if arrow:
			var shot := {
				"id": &"ecology_moving_arrow",
				"origin": s.player.position,
				"direction": s.player.position.direction_to(target.position),
				"travelled": 0.0,
				"damage": 10.0,
				"recoverable": false
			}
			assert_false(s.combat.ranged._fly(shot, 0.2), "目标同步后已移出本段，箭继续飞")
		else:
			var spear := F.stack(&"ecology_moving_spear", &"spear")
			spear.durability = 60.0
			assert_true(s.supplies.inventory.add(&"pack", spear).ok)
			assert_true(s.combat.start_swing(spear.instance_id, target.position).ok)
			s.combat._strike()
			assert_eq(
				s.supplies.inventory.get_item(&"pack", spear.instance_id).durability,
				60.0,
				"正式重查未命中，不磨损武器"
			)
		assert_gt(target.position.distance_to(before), 30.0)
		assert_eq(target.health, 35.0, "不能凭同步前的旧位置命中")
