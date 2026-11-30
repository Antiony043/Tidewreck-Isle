extends "res://addons/gut/test.gd"

const HIDDEN := Vector2(1800, 1800)


class CountedNavigation:
	extends NavigationService
	var requests := 0

	func get_path(start: Vector2i, end: Vector2i) -> Array[Vector2i]:
		requests += 1
		return super.get_path(start, end)


class CountedBayRaider:
	extends BayRaider
	var calls := 0
	var attention_at_release := -1.0

	func step(
		dt: float, player_at: Vector2, fire_door: Vector2, low_frequency := false
	) -> StringName:
		calls += 1
		var winding_up := windup > 0.000000001
		var hit := super.step(dt, player_at, fire_door, low_frequency)
		if winding_up and windup <= 0.000000001:
			attention_at_release = attention
		return hit


func _actor(kind: String) -> Variant:
	var grid := WorldGrid.new()
	grid.map_size = Vector2i(128, 128)
	grid._terrain.resize(128 * 128)
	grid._terrain.fill(WorldGrid.Terrain.GRASS)
	var nav := CountedNavigation.new(grid)
	var entity := WorldEntityState.new()
	entity.instance_id = StringName("ecology_motion_" + kind)
	entity.kind = StringName(kind)
	entity.position = grid.cell_to_world(Vector2i(40, 40))
	var world := WorldState.new()
	assert_true(world.entities.register(entity).ok)
	var definition := EnemyDefinition.new()
	definition.definition_id = StringName("e_" + ("scavenger" if kind == "human" else kind))
	definition.max_health = 100.0
	var actor: Variant
	match kind:
		"human":
			actor = HumanScavenger.new()
		"dog":
			actor = WildDog.new()
		"caller":
			actor = EchoCaller.new()
		"deer":
			actor = ForestDeer.new()
		"listener":
			actor = MarshListener.new()
		"boar":
			actor = ForestBoar.new()
	autofree(actor)
	add_child(actor)
	if kind in ["human", "caller", "listener"]:
		actor.setup(entity, definition, nav, entity.position)
	else:
		actor.setup(entity, definition, nav, world)
	return actor


func _advance(actor: Variant, kind: String, seconds: float) -> void:
	if kind == "human":
		actor.advance(seconds, HIDDEN, false, false, false, true)
	elif kind == "listener":
		var lights: Array[Vector2] = []
		actor.advance(seconds, HIDDEN, false, lights, true)
	else:
		actor.advance(seconds, HIDDEN, false, false, true)


func test_far_multi_node_travel_keeps_species_speed_without_replaying_fine_ai() -> void:
	for kind: String in ["human", "dog", "caller", "listener", "boar", "deer"]:
		var actor: Variant = _actor(kind)
		var start: Vector2 = actor.position
		if kind == "deer":
			actor.phase = &"flee"
			actor.flee_goal = start + Vector2.RIGHT * 320.0
		else:
			actor.position += Vector2.RIGHT * 320.0
			start = actor.position
			actor.phase = &"return"
		_advance(actor, kind, 1.0)
		var speed: float = {
			"human": 2.2, "dog": 2.8, "caller": 1.8, "listener": 2.6, "boar": 2.0, "deer": 3.4
		}[kind]
		assert_almost_eq(actor.position.distance_to(start), speed * 16.0, 0.001, kind)
		assert_lte(actor._nav.requests, 1, "每秒可消费多个已有路径节点，但不能重做逐细步寻路：" + kind)


func test_far_camp_order_consumes_full_route_budget_and_pauses_on_lost_authority() -> void:
	for kind: String in ["human", "dog"]:
		var actor: Variant = _actor(kind)
		var start: Vector2 = actor.position
		assert_true(actor.begin_camp_order(start + Vector2.RIGHT * 320.0, &"facility_motion").ok)
		actor.set_camp_authority(true, func() -> bool: return true)
		for second: int in 3:
			_advance(actor, kind, 1.0)
		var speed: float = 2.8 if kind == "dog" else 2.2
		assert_almost_eq(actor.position.distance_to(start), speed * 16.0 * 3.0, 0.001, kind)
		assert_eq(actor.camp_order.phase, "approach")
		var before: Vector2 = actor.position
		actor.set_camp_authority(false, func() -> bool: return false)
		_advance(actor, kind, 1.0)
		assert_eq(actor.position, before)


func test_far_boar_chase_uses_old_pursuit_and_keeps_its_own_territory_limit() -> void:
	var actor: ForestBoar = _actor("boar")
	var start := actor.position
	actor.phase = &"chase"
	actor.last_known = start + Vector2.LEFT * 96.0
	actor.advance(1.0, HIDDEN, false, false, true)
	assert_eq(actor.phase, &"chase", "旧低频余量不读取新玩家位置来取消追逐")
	assert_almost_eq(actor._lost, 1.0, 0.000001)
	assert_almost_eq(actor.position.distance_to(start), 32.0, 0.001)
	assert_eq(actor.last_known, start + Vector2.LEFT * 96.0)
	actor.position = actor.home + Vector2.RIGHT * 33.0 * 16.0
	actor.advance(1.0, HIDDEN, false, false, true)
	assert_eq(actor.phase, &"return", "演员自身越出领地仍按正式规则返程")


func test_far_boar_charge_does_not_use_new_player_contact_to_finish_old_time() -> void:
	var actor: ForestBoar = _actor("boar")
	watch_signals(actor)
	actor.phase = &"charge"
	actor.remaining = 1.8
	actor._charge_direction = Vector2.RIGHT
	var target := actor.position + Vector2.RIGHT * 64.0
	actor.advance(1.0, target, false, false, true)
	assert_eq(actor.phase, &"charge", "新玩家恰到冲刺终点不能改变过去批次的物理阶段")
	assert_almost_eq(actor.remaining, 0.8, 0.000001)
	assert_signal_not_emitted(actor, "charged_player")


func test_far_boar_charge_collides_with_a_trunk_between_coarse_endpoints() -> void:
	var actor: ForestBoar = _actor("boar")
	var start := actor.position
	var tree := WorldEntityState.new()
	tree.instance_id = &"ecology_charge_tree"
	tree.kind = &"tree"
	tree.position = start + Vector2.RIGHT * 32.0
	actor._trees.append(tree)
	actor.phase = &"charge"
	actor.remaining = 1.8
	actor._charge_direction = Vector2.RIGHT
	actor.advance(1.0, HIDDEN, false, false, true)
	assert_eq(actor.phase, &"stunned", "粗步冲锋不能跨过中间树干")
	assert_lt(actor.position.distance_to(start), 24.0)
	var fine: ForestBoar = _actor("boar")
	fine._trees.append(tree)
	fine.phase = &"charge"
	fine.remaining = 1.8
	fine._charge_direction = Vector2.RIGHT
	fine.advance(1.0, HIDDEN, false, false)
	assert_eq(fine.phase, &"stunned")
	assert_almost_eq(
		actor.remaining, fine.remaining, 8.0 / (4.0 * 16.0), "撞击后的批次剩余时间仍要消费，误差不能超过一个环境段"
	)


func test_bay_coarse_step_does_not_split_at_attention_frozen_during_windup() -> void:
	for retreating: bool in [false, true]:
		var grid := WorldGrid.new()
		grid.map_size = Vector2i(128, 128)
		grid._terrain.resize(128 * 128)
		grid._terrain.fill(WorldGrid.Terrain.GRASS)
		var nav := CountedNavigation.new(grid)
		var bay: BaySignal = autofree(BaySignal.new())
		add_child(bay)
		# Own the two visual/audio nodes normally installed by setup, without a full app fixture.
		bay.add_child(bay.get("_sound"))
		bay.add_child(bay.get("_boat"))
		var actor := CountedBayRaider.new()
		bay.add_child(actor)
		actor.setup(false, grid.cell_to_world(Vector2i(40, 40)), nav)
		actor.windup = 0.9
		actor.attention = 0.01
		actor.aimed_at_player = true
		actor.strike_at = HIDDEN
		if retreating:
			actor.health = 12.0
			actor.position += Vector2.RIGHT * 320.0
		var before := actor.position
		assert_true(bay._advance_raider(actor, 1.0, HIDDEN, before + Vector2.RIGHT * 320.0, true))
		assert_lte(actor.calls, 4, "前摇或撤退不消耗attention，不能反复切成.01秒")
		assert_almost_eq(actor.attention_at_release, 0.01, 0.000000001, "前摇期间注意力按原规则冻结")
		assert_eq(actor.windup, 0.0)
		assert_eq(actor.attention, 0.01 if retreating else 0.0)
		assert_almost_eq(actor.cooldown, 0.0 if retreating else 2.9, 0.000000001)
		assert_almost_eq(
			actor.position.distance_to(before), 2.2 * 16.0 * (1.0 if retreating else 0.1), 0.001
		)
		assert_eq(nav.requests, 1)
