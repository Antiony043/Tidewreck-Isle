extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const AT := Vector2(2000, 5000)


func _start() -> GameSession:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	s._wildlife.advance()
	s.grid._terrain.fill(WorldGrid.Terrain.GRASS)
	s.player.position = AT
	s.world_clock.game_minutes = 1200.0
	return s


func _bay(s: GameSession) -> void:
	var fire := BuildingState.new()
	fire.instance_id = &"budget_fixture_fire"
	fire.definition_id = &"b_signal_brazier"
	fire.health = 300.0
	var entity := WorldEntityState.new()
	entity.instance_id = fire.instance_id
	entity.kind = &"facility"
	entity.position = AT + Vector2.LEFT * 160
	assert_true(s.world_state.entities.register(entity).ok)
	s.bay.fire = fire
	s.bay.seconds = 1.0
	s.expedition.rescue.status = &"signaling"


func test_all_real_melee_types_share_four_slots_and_others_walk_apart() -> void:
	var s := _start()
	_bay(s)
	var enemies: Array = [
		s.combat.boars[0],
		s.combat.listeners[0],
		s.combat.humans[0],
		s.combat.humans[1],
		s.combat.dogs[0]
	]
	for index: int in enemies.size():
		var actor: Variant = enemies[index]
		actor.position = AT + Vector2.from_angle(index * TAU / 7.0) * 16
		actor.entity.position = actor.position
		actor.home = actor.position
		actor.last_known = AT
		actor.phase = &"chase"
		actor.facing = actor.position.direction_to(AT)
	for index: int in 2:
		var actor := BayRaider.new()
		s.bay.add_child(actor)
		actor.setup(
			false,
			AT + Vector2.from_angle((index + 5) * TAU / 7.0) * 16,
			s.buildings.rules.navigation
		)
		s.bay.raiders.append(actor)
		enemies.append(actor)
	s.advance_simulation(0.05)
	var started := 0
	for actor: Variant in enemies:
		started += int(actor.windup > 0.0 if actor is BayRaider else actor.phase == &"warning")
	assert_eq(started, 4, "犬/人/猪/听行者/守湾必须共用四近战，不能只吞第五次伤害")
	var waiting: Array = enemies.filter(
		func(actor: Node2D) -> bool: return actor.get("attack_allowed") == false
	)
	assert_eq(waiting.size(), 3)
	s.advance_simulation(1.2)
	var cells := {}
	for actor: Node2D in waiting:
		assert_gt(actor.position.distance_to(AT), 32.0, "等待者实际退到圈外，不贴身冻结")
		var cell := s.grid.world_to_cell(actor.position)
		assert_false(cells.has(cell), "等待者位置彼此分开")
		assert_true(s.grid.is_walkable(cell))
		cells[cell] = true


func test_three_real_archers_allow_only_two_aims_while_waiter_keeps_memory() -> void:
	var s := _start()
	var archers: Array[HumanScavenger] = []
	for actor: HumanScavenger in s.combat.humans:
		if actor.definition.definition_id == &"e_archer":
			archers.append(actor)
	var entity := WorldEntityState.new()
	entity.instance_id = &"human_budget_extra_archer"
	entity.kind = &"human"
	entity.position = AT + Vector2.LEFT * 96
	assert_true(s.world_state.entities.register(entity).ok)
	var extra := HumanScavenger.new()
	s._island.add_child(extra)
	extra.setup(entity, archers[0].definition, s.buildings.rules.navigation, entity.position)
	s.combat.humans.append(extra)
	archers.append(extra)
	for index: int in archers.size():
		var actor := archers[index]
		actor.position = AT + Vector2.from_angle(index * TAU / 3.0) * 96
		actor.entity.position = actor.position
		actor.home = actor.position
		actor.last_known = AT
		actor.phase = &"chase"
		actor.facing = actor.position.direction_to(AT)
	s.advance_simulation(0.05)
	assert_eq(
		(
			archers
			. filter(func(actor: HumanScavenger) -> bool: return actor.phase == &"warning")
			. size()
		),
		2
	)
	var waiting: Array = archers.filter(
		func(actor: HumanScavenger) -> bool: return actor.get("attack_allowed") == false
	)
	assert_eq(waiting.size(), 1)
	if not waiting.is_empty():
		assert_eq(waiting[0].last_known, AT, "没资格也不伪造玩家位置或删记忆")


func test_waiting_on_player_position_keeps_valid_facing_for_snapshot() -> void:
	var s := _start()
	var human := s.combat.humans[0]
	human.position = AT
	human.home = AT
	human.phase = &"chase"
	human.waiting_at = AT
	human.attack_allowed = false
	human.advance(0.05, AT, false, false, false)
	assert_almost_eq(human.facing.length_squared(), 1.0, 0.00001)
	var boar := s.combat.boars[0]
	boar.position = AT
	boar.home = AT
	boar.phase = &"chase"
	boar.waiting_at = AT
	boar.attack_allowed = false
	boar.advance(0.05, AT, false, false)
	assert_almost_eq(boar.facing.length_squared(), 1.0, 0.00001)
	var listener := s.combat.listeners[0]
	listener.position = AT
	listener.home = AT
	listener.awake = true
	listener.phase = &"chase"
	listener.waiting_at = AT
	listener.attack_allowed = false
	listener.advance(0.05, AT, false, [])
	assert_almost_eq(listener.facing.length_squared(), 1.0, 0.00001)
