extends "res://addons/gut/test.gd"

const TARGET := &"facility_camp_unit"
const HIDDEN := Vector2(1800, 1800)
var worlds: Dictionary[int, WorldState] = {}


func _actor(dog: bool, species := &"e_scavenger") -> Variant:
	var grid := WorldGrid.new()
	grid.map_size = Vector2i(128, 128)
	grid._layout = IslandLayout.new()
	grid._layout.map_size = grid.map_size
	grid._terrain.resize(128 * 128)
	grid._terrain.fill(WorldGrid.Terrain.GRASS)
	var world := WorldState.new()
	var entity := WorldEntityState.new()
	entity.instance_id = &"camp_dog_unit" if dog else &"camp_human_unit"
	entity.kind = &"dog" if dog else &"human"
	entity.position = Vector2(408, 408)
	assert_true(world.entities.register(entity).ok)
	var definition := EnemyDefinition.new()
	definition.definition_id = &"e_dog" if dog else species
	definition.max_health = (
		45.0 if dog else {&"e_scavenger": 65.0, &"e_archer": 55.0, &"e_brute": 110.0}[species]
	)
	var actor: Variant = autofree(WildDog.new() if dog else HumanScavenger.new())
	add_child(actor)
	var nav := NavigationService.new(grid)
	if dog:
		actor.setup(entity, definition, nav, world)
	else:
		actor.setup(entity, definition, nav, entity.position)
	worlds[actor.get_instance_id()] = world
	watch_signals(actor)
	return actor


func _order(actor: Variant, goal: Vector2, facility_id: StringName = TARGET) -> bool:
	assert_true(actor.has_method("begin_camp_order"), "演员须有真实持久营地订单入口")
	if not actor.has_method("begin_camp_order"):
		return false
	var result: OperationResult = actor.begin_camp_order(goal, facility_id)
	assert_true(result.ok, String(result.code))
	return result.ok


func _advance(actor: Variant, seconds: float, target := HIDDEN) -> void:
	if actor is WildDog:
		actor.advance(seconds, target, false, false)
	else:
		actor.advance(seconds, target, false, false, false)


func _facility(actor: Variant) -> void:
	actor.obstacles[TARGET] = [Rect2(640, 384, 32, 48)]
	var cells: Array[Vector2i] = []
	for y: int in range(24, 27):
		for x: int in range(40, 42):
			cells.append(Vector2i(x, y))
	actor._nav.set_cells(cells, true)


func _reach_warning(actor: Variant) -> void:
	for i: int in 300:
		if actor.phase == &"warning":
			break
		_advance(actor, 0.05)
	assert_eq(actor.phase, &"warning")
	assert_eq(actor.to_snapshot().strike_structure, String(TARGET))


func test_orders_walk_real_routes_keep_home_identity_and_wait_without_authority() -> void:
	for dog: bool in [false, true]:
		var actor: Variant = _actor(dog)
		_facility(actor)
		var home: Vector2 = actor.home
		var health: float = actor.health
		var id: StringName = actor.entity.instance_id
		if not _order(actor, Vector2(648, 408)):
			return
		_advance(actor, 1.0)
		assert_eq(actor.position, home, "未获现场授权不向营地偷走")
		actor.set_camp_authority(true, func() -> bool: return true)
		_advance(actor, 2.0)
		assert_gt(actor.position.distance_to(home), 40.0)
		assert_lt(actor.position.distance_to(home), 100.0)
		assert_eq(actor.home, home)
		assert_eq(actor.entity.instance_id, id)
		assert_eq(actor.health, health)
		assert_eq(actor.last_known, home, "订单不借隐藏玩家坐标作目标")
		assert_true(actor.visible)


func test_facility_windup_requires_current_callback_at_impact_and_never_replays_missed_hit(
) -> void:
	for dog: bool in [false, true]:
		var actor: Variant = _actor(dog)
		_facility(actor)
		if not _order(actor, Vector2(648, 408)):
			return
		var permit := {"allow": true, "calls": 0}
		actor.set_camp_authority(
			true,
			func() -> bool:
				permit.calls += 1
				return permit.allow
		)
		_reach_warning(actor)
		assert_signal_emit_count(actor, "structure_strike", 0)
		assert_eq(permit.calls, 0, "前摇不是命中授权")
		permit.allow = false
		_advance(actor, 1.2)
		assert_signal_emit_count(actor, "structure_strike", 0)
		assert_gt(permit.calls, 0)
		assert_eq(actor.phase, &"recover")
		var cooling: float = actor.remaining
		permit.allow = true
		_advance(actor, 0.2)
		assert_lt(actor.remaining, cooling)
		assert_signal_emit_count(actor, "structure_strike", 0, "授权恢复不能补结算错过的一击")


func test_authorized_order_has_a_real_preannounced_single_facility_hit() -> void:
	for dog: bool in [false, true]:
		var actor: Variant = _actor(dog)
		_facility(actor)
		if not _order(actor, Vector2(648, 408)):
			return
		actor.set_camp_authority(true, func() -> bool: return true)
		_reach_warning(actor)
		_advance(actor, 1.2)
		assert_signal_emit_count(actor, "structure_strike", 1)
		assert_eq(actor.phase, &"recover")
		_advance(actor, 0.3)
		assert_signal_emit_count(actor, "structure_strike", 1)


func test_paused_order_still_expires_loss_search_and_recovery_without_camp_motion() -> void:
	for dog: bool in [false, true]:
		var actor: Variant = _actor(dog)
		if not _order(actor, Vector2(648, 408)):
			return
		actor.set_camp_authority(false, func() -> bool: return false)
		actor.phase = &"chase"
		actor.last_known = Vector2(440, 408)
		var before: Vector2 = actor.position
		_advance(actor, 4.05)
		assert_eq(actor.phase, &"search")
		_advance(actor, 12.1)
		assert_eq(actor.phase, &"return")
		assert_eq(actor.position, before)
		actor.phase = &"recover"
		actor.remaining = 0.7
		_advance(actor, 0.8)
		assert_ne(actor.phase, &"recover")
		assert_eq(actor.position, before)


func test_withdraw_cancels_pending_hit_and_forces_original_home_despite_all_new_cues() -> void:
	for dog: bool in [false, true]:
		var actor: Variant = _actor(dog)
		_facility(actor)
		var home: Vector2 = actor.home
		if not _order(actor, Vector2(648, 408)):
			return
		actor.set_camp_authority(true, func() -> bool: return true)
		_reach_warning(actor)
		actor.withdraw_camp_order()
		assert_eq(actor.camp_order.phase, "return")
		assert_eq(actor.to_snapshot().strike_structure, "")
		for i: int in 150:
			if actor.camp_order.is_empty():
				break
			var cue: Vector2 = actor.position + Vector2.UP * 16
			actor.hear_noise(cue, 24.0)
			if dog:
				actor.notice_scent(cue)
			actor.receive_hit(0.01, cue)
			_advance(actor, 0.1, cue)
			if not actor.camp_order.is_empty():
				assert_true(actor.phase in [&"return", &"recover", &"retreat"])
		assert_true(actor.camp_order.is_empty())
		assert_almost_eq(actor.position.distance_to(home), 0.0, 0.001)
		assert_signal_emit_count(actor, "structure_strike", 0)
		assert_true(actor.visible)
		assert_gt(actor.health, 0.0)
		assert_lt(actor.health, 45.0 if dog else 65.0)


func test_returning_order_restores_without_old_facility_and_cannot_reacquire_before_home() -> void:
	for dog: bool in [false, true]:
		var actor: Variant = _actor(dog)
		_facility(actor)
		if not _order(actor, Vector2(648, 408)):
			return
		actor.set_camp_authority(true, func() -> bool: return true)
		_advance(actor, 2.0)
		actor.withdraw_camp_order()
		_advance(actor, 0.2)
		var saved: Dictionary = actor.to_snapshot()
		var resumed: Variant = _actor(dog)
		resumed.entity.position = actor.entity.position
		var result: OperationResult = (
			resumed.restore(saved, worlds[resumed.get_instance_id()])
			if dog
			else resumed.restore(saved)
		)
		assert_true(result.ok, String(result.code))
		assert_eq(resumed.camp_order, actor.camp_order)
		_advance(resumed, 0.2, resumed.position + Vector2.UP * 16)
		assert_ne(resumed.phase, &"chase")
		assert_ne(resumed.phase, &"warning")
		_advance(resumed, 10.0, HIDDEN)
		assert_true(resumed.camp_order.is_empty())
		assert_almost_eq(resumed.position.distance_to(resumed.home), 0.0, 0.001)


func test_pack_can_investigate_carcass_without_facility_or_inventory_side_effect() -> void:
	var dog: Variant = _actor(true)
	if not _order(dog, Vector2(568, 408), &""):
		return
	dog.set_camp_authority(true, func() -> bool: return true)
	_advance(dog, 5.0)
	assert_almost_eq(dog.position.distance_to(Vector2(568, 408)), 0.0, 0.001)
	assert_signal_emit_count(dog, "structure_strike", 0)
	assert_eq(dog.entity.kind, &"dog")
	assert_eq(dog.health, 45.0)


func test_order_snapshot_is_required_and_bad_shape_cannot_replace_valid_state() -> void:
	for dog: bool in [false, true]:
		var actor: Variant = _actor(dog)
		if not _order(actor, Vector2(648, 408)):
			return
		var original: Dictionary = actor.to_snapshot()
		for defect: String in ["missing", "phase", "space", "extra", "facility"]:
			var bad := original.duplicate(true)
			match defect:
				"missing":
					bad.erase("camp_order")
				"phase":
					bad.camp_order.phase = "teleport"
				"space":
					bad.camp_order.goal = [-500, 408]
				"extra":
					bad.camp_order.present = true
				"facility":
					bad.camp_order.facility_id = 7
			var result: OperationResult = (
				actor.restore(bad, worlds[actor.get_instance_id()]) if dog else actor.restore(bad)
			)
			assert_false(result.ok, defect)
			assert_eq(actor.to_snapshot(), original)


func test_order_boundary_return_cannot_restore_a_leftover_facility_attack() -> void:
	for dog: bool in [false, true]:
		var actor: Variant = _actor(dog)
		_facility(actor)
		if not _order(actor, Vector2(648, 408)):
			return
		actor.set_camp_authority(true, func() -> bool: return true)
		_reach_warning(actor)
		var original: Dictionary = actor.to_snapshot()
		var bad := original.duplicate(true)
		bad.camp_order.phase = "return"
		bad.phase = "recover"
		bad.remaining = 0.1
		var result: OperationResult = (
			actor.restore(bad, worlds[actor.get_instance_id()]) if dog else actor.restore(bad)
		)
		assert_false(result.ok, "返程不能残留一个原流程不会留下的设施攻击引用")
		assert_eq(actor.to_snapshot(), original)


func test_order_boundary_mid_windup_restore_defaults_to_no_authority_and_settles_once() -> void:
	for dog: bool in [false, true]:
		var actor: Variant = _actor(dog)
		_facility(actor)
		if not _order(actor, Vector2(648, 408)):
			return
		actor.set_camp_authority(true, func() -> bool: return true)
		_reach_warning(actor)
		_advance(actor, 0.2)
		var saved: Dictionary = actor.to_snapshot()
		for authorized: bool in [false, true]:
			var resumed: Variant = _actor(dog)
			_facility(resumed)
			resumed.entity.position = actor.entity.position
			var result: OperationResult = (
				resumed.restore(saved, worlds[resumed.get_instance_id()])
				if dog
				else resumed.restore(saved)
			)
			assert_true(result.ok, String(result.code))
			if authorized:
				resumed.set_camp_authority(true, func() -> bool: return true)
			_advance(resumed, 1.0)
			assert_signal_emit_count(resumed, "structure_strike", 1 if authorized else 0)
			assert_eq(resumed.phase, &"recover")
			_advance(resumed, 0.2)
			assert_signal_emit_count(resumed, "structure_strike", 1 if authorized else 0)


func test_order_boundary_low_health_and_death_keep_original_actor_and_cancel_camp_hit() -> void:
	for dog: bool in [false, true]:
		var actor: Variant = _actor(dog)
		_facility(actor)
		if not _order(actor, Vector2(648, 408)):
			return
		actor.set_camp_authority(true, func() -> bool: return true)
		_reach_warning(actor)
		actor.receive_hit(37.0 if dog else 53.0, actor.position + Vector2.UP * 16)
		assert_eq(actor.phase, &"retreat")
		assert_eq(actor.camp_order.phase, "return")
		var hurt: float = actor.health
		var original_id: StringName = actor.entity.instance_id
		_advance(actor, 10.0)
		assert_true(actor.camp_order.is_empty())
		assert_eq(actor.phase, &"retreat")
		assert_eq(actor.health, hurt)
		assert_eq(actor.entity.instance_id, original_id)
		assert_signal_emit_count(actor, "structure_strike", 0)
		actor.receive_hit(1000.0, HIDDEN)
		actor.receive_hit(1000.0, HIDDEN)
		assert_eq(actor.phase, &"dead")
		assert_true(actor.camp_order.is_empty())
		assert_signal_emit_count(actor, "died", 1)
		assert_eq(actor.entity.instance_id, original_id)
		assert_eq(actor.entity.kind, &"carcass" if dog else &"container")


func test_order_boundary_archer_waits_at_camp_and_keeps_real_player_arrow_intent() -> void:
	var actor: Variant = _actor(false, &"e_archer")
	_facility(actor)
	if not _order(actor, Vector2(648, 408)):
		return
	actor.set_camp_authority(true, func() -> bool: return true)
	_advance(actor, 10.0)
	assert_signal_emit_count(actor, "structure_strike", 0)
	assert_signal_emit_count(actor, "arrow_released", 0)
	var seen: Vector2 = actor.position + Vector2.UP * 80
	actor.facing = actor.position.direction_to(seen)
	_advance(actor, 0.45, seen)
	assert_eq(actor.phase, &"warning")
	_advance(actor, 0.91, seen)
	assert_signal_emit_count(actor, "arrow_released", 1)
	actor.withdraw_camp_order()
	_advance(actor, 0.3, seen)
	assert_signal_emit_count(actor, "arrow_released", 1)
	assert_signal_emit_count(actor, "structure_strike", 0)


func test_order_boundary_existing_detour_does_not_create_collateral_structure_attack() -> void:
	for dog: bool in [false, true]:
		var actor: Variant = _actor(dog)
		_facility(actor)
		actor.obstacles[&"facility_detour_wall"] = [Rect2(480, 384, 16, 64)]
		var cells: Array[Vector2i] = []
		for y: int in range(24, 28):
			cells.append(Vector2i(30, y))
		actor._nav.set_cells(cells, true)
		if not _order(actor, Vector2(648, 408)):
			return
		actor.set_camp_authority(true, func() -> bool: return true)
		var targets: Array[StringName] = []
		actor.structure_strike.connect(
			func(_who: Node2D, id: StringName, _damage: float) -> void: targets.append(id)
		)
		_advance(actor, 2.0)
		assert_ne(actor.position.y, 408.0, "演员确实绕开阻挡墙而非穿墙")
		_advance(actor, 10.0)
		assert_false(targets.is_empty())
		assert_true(targets.all(func(id: StringName) -> bool: return id == TARGET))


func test_order_boundary_route_cannot_leave_original_species_territory() -> void:
	for dog: bool in [false, true]:
		var actor: Variant = _actor(dog)
		var radius := (32.0 if dog else 48.0) * WorldGrid.CELL_SIZE
		var goal: Vector2 = actor.home + Vector2.RIGHT * (radius - 8.0)
		var wall_x: int = actor._nav.grid.world_to_cell(goal - Vector2.RIGHT * 32).x
		var cells: Array[Vector2i] = []
		for y: int in 60:
			cells.append(Vector2i(wall_x, y))
		actor._nav.set_cells(cells, true)
		if not _order(actor, goal):
			return
		actor.set_camp_authority(true, func() -> bool: return true)
		var farthest := 0.0
		for i: int in 120:
			_advance(actor, 0.25)
			farthest = maxf(farthest, actor.position.distance_to(actor.home))
		assert_lte(farthest, radius + 0.001, "营地订单也不能借全图绕路冲出原领地")


func test_order_boundary_archer_hidden_player_cannot_cancel_locked_draw_or_steer_backoff() -> void:
	var actor: Variant = _actor(false, &"e_archer")
	if not _order(actor, Vector2(648, 408)):
		return
	actor.set_camp_authority(true, func() -> bool: return true)
	actor.facing = Vector2.DOWN
	var seen: Vector2 = actor.position + Vector2.DOWN * 80
	_advance(actor, 0.41, seen)
	assert_eq(actor.phase, &"warning")
	var before: Vector2 = actor.position
	var remaining: float = actor.remaining
	_advance(actor, 0.1, before + Vector2.UP * 40)
	assert_eq(actor.phase, &"warning", "营地订单不能用背后未见的2.5米玩家取消原瞄准")
	assert_eq(actor.position, before)
	assert_lt(actor.remaining, remaining)


func test_absence_during_camp_attack_stops_dog_pounce_motion_but_finishes_cooldown() -> void:
	for dog: bool in [false, true]:
		var actor: Variant = _actor(dog)
		_facility(actor)
		if not _order(actor, Vector2(648, 408)):
			return
		actor.set_camp_authority(true, func() -> bool: return true)
		_reach_warning(actor)
		_advance(actor, 0.61 if dog else 0.2)
		var before: Vector2 = actor.position
		actor.set_camp_authority(false, func() -> bool: return false)
		_advance(actor, 1.2)
		assert_eq(actor.position, before)
		assert_signal_emit_count(actor, "structure_strike", 0)
		assert_eq(actor.phase, &"recover")
		var cooling: float = actor.remaining
		_advance(actor, 0.1)
		assert_lt(actor.remaining, cooling)
		assert_eq(actor.position, before)


func test_withdraw_during_real_short_pounce_cancels_intent_and_walks_back() -> void:
	var actor: Variant = _actor(true)
	_facility(actor)
	if not _order(actor, Vector2(648, 408)):
		return
	actor.set_camp_authority(true, func() -> bool: return true)
	_reach_warning(actor)
	_advance(actor, 0.65)
	assert_eq(actor.phase, &"pounce")
	var before: float = actor.position.distance_to(actor.home)
	actor.withdraw_camp_order()
	_advance(actor, 0.1)
	assert_lt(actor.position.distance_to(actor.home), before)
	assert_signal_emit_count(actor, "structure_strike", 0)
	assert_eq(actor.to_snapshot().strike_structure, "")


func test_new_order_does_not_restart_current_player_attack_or_reset_existing_recovery() -> void:
	for dog: bool in [false, true]:
		var actor: Variant = _actor(dog)
		var player: Vector2 = actor.position + Vector2.RIGHT * 16
		_advance(actor, 0.01, player)
		assert_eq(actor.phase, &"warning")
		var remaining: float = actor.remaining
		if not _order(actor, Vector2(648, 408)):
			return
		assert_eq(actor.remaining, remaining)
		actor.set_camp_authority(true, func() -> bool: return true)
		_advance(actor, 1.3, player)
		var signal_name := "bite" if dog else "melee_strike"
		assert_signal_emit_count(actor, signal_name, 1)
		assert_eq(actor.phase, &"recover")
		var cooling: float = actor.remaining
		actor.withdraw_camp_order()
		_advance(actor, 0.1, player)
		assert_almost_eq(actor.remaining, cooling - 0.1, 0.000001)
		assert_signal_emit_count(actor, signal_name, 1)
