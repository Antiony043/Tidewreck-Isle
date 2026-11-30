extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const F := preload("res://tests/fixtures/inventory_fixture.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	app.active_session._wildlife.humans.advance()
	return app


func _arrows(s: GameSession) -> Variant:
	var arrows: Variant = s.combat.get("hostile_arrows")
	assert_not_null(arrows, "弓手必须接真实敌箭飞行和保存")
	return arrows


func _archer(s: GameSession) -> HumanScavenger:
	for actor: HumanScavenger in s._wildlife.humans.actors:
		if actor.definition.definition_id == &"e_archer":
			return actor
	return null


func test_final_seven_humans_have_real_definitions_and_distinct_stable_sources() -> void:
	var s: GameSession = _start().active_session
	assert_eq(s._wildlife.humans.actors.size(), 7)
	var kinds := {}
	for actor: HumanScavenger in s._wildlife.humans.actors:
		kinds[actor.definition.definition_id] = kinds.get(actor.definition.definition_id, 0) + 1
	assert_eq(kinds.get(&"e_scavenger", 0), 4)
	assert_eq(kinds.get(&"e_archer", 0), 2)
	assert_eq(kinds.get(&"e_brute", 0), 1)
	assert_eq(s.island_layout.human_outposts.size(), 4)


func test_large_step_keeps_quarter_second_grace_between_real_human_strikes() -> void:
	var s: GameSession = _start().active_session
	if s.combat.humans.size() < 2:
		fail_test("需要两名真实攻击者")
		return
	var at := s.combat.humans[0].position
	s.player.position = at + Vector2.DOWN * 16
	for index: int in 2:
		var actor := s.combat.humans[index]
		actor.position = at + Vector2.RIGHT * index * 2
		actor.entity.position = actor.position
		actor.phase = &"warning"
		actor.remaining = 0.05 if index == 0 else 0.5
		actor._strike_at = s.player.position
	var before := s.survival_state.health
	s.combat.advance(1.0, false, &"")
	assert_almost_eq(s.survival_state.health, before - 28.0, 0.00001)
	assert_almost_eq(s.combat._hit_grace, 0.0, 0.00001)


func test_archer_warning_releases_visible_dodgeable_arrow_without_player_ammo() -> void:
	var s: GameSession = _start().active_session
	var arrows: Variant = _arrows(s)
	var archer := _archer(s)
	assert_not_null(archer)
	if arrows == null or archer == null:
		return
	# Explicit open-ground fixture isolates lock/flight from unrelated tree and terrain placement.
	s.grid._terrain.fill(WorldGrid.Terrain.GRASS)
	archer.position = Vector2(2000, 5000)
	archer.entity.position = archer.position
	archer.home = archer.position
	s.player.position = archer.position + Vector2.RIGHT * 96
	archer.phase = &"chase"
	archer.facing = Vector2.RIGHT
	var inventory := s.supplies.inventory.to_snapshot()
	var health := s.survival_state.health
	archer.advance(0.05, s.player.position, false, false, false)
	assert_eq(archer.phase, &"warning")
	archer.advance(0.85, s.player.position, false, false, false)
	assert_true(arrows.shots.is_empty(), "0.9秒瞄准完成前不能射出或扣血")
	archer.advance(0.06, s.player.position, false, false, false)
	assert_eq(arrows.shots.size(), 1)
	assert_eq(s.survival_state.health, health)
	assert_eq(s.supplies.inventory.to_snapshot(), inventory, "敌箭不扣玩家箭或工具")
	s.player.position += Vector2.DOWN * 48
	arrows.advance(1.0)
	assert_eq(s.survival_state.health, health, "离开锁定弹道可以躲开")
	assert_true(arrows.shots.is_empty())
	assert_eq(s.combat.ranged.drops.size(), 1, "12米未命中落箭沿既有回收结算")
	var drop: WorldEntityState = s.combat.ranged.drops.values()[0]
	assert_eq(drop.position, archer.position + Vector2.RIGHT * 192)


func test_enemy_arrow_hits_once_obeys_front_guard_and_survives_shooter_death() -> void:
	var s: GameSession = _start().active_session
	var arrows: Variant = _arrows(s)
	var archer := _archer(s)
	if arrows == null or archer == null:
		return
	s.grid._terrain.fill(WorldGrid.Terrain.GRASS)
	var origin := Vector2(2000, 5000)
	s.player.position = origin + Vector2.RIGHT * 96
	s.combat.guarding = true
	s.combat.aim = Vector2.LEFT
	var health := s.survival_state.health
	var stamina := s.survival_state.stamina
	arrows.release(archer, origin, s.player.position)
	archer.receive_hit(100.0, origin)
	arrows.advance(0.1)
	assert_eq(s.survival_state.health, health, "实体箭尚未飞抵玩家")
	arrows.advance(0.5)
	assert_almost_eq(s.survival_state.health, health - 8.8, 0.00001)
	assert_eq(s.survival_state.stamina, stamina - 8.0)
	arrows.advance(1.0)
	assert_almost_eq(s.survival_state.health, health - 8.8, 0.00001)
	assert_true(arrows.shots.is_empty())


func test_enemy_arrow_is_blocked_by_real_trunk_and_space_wall() -> void:
	var s: GameSession = _start().active_session
	var arrows: Variant = _arrows(s)
	var archer := _archer(s)
	if arrows == null or archer == null:
		return
	var origin := s._wildlife.humans.actors[0].position
	s.player.position = origin + Vector2.LEFT * 96
	var trunk := WorldEntityState.new()
	trunk.instance_id = &"hostile_test_trunk"
	trunk.kind = &"tree"
	trunk.position = origin + Vector2.LEFT * 40
	assert_true(s.world_state.entities.register(trunk).ok)
	var health := s.survival_state.health
	arrows.release(archer, origin, s.player.position)
	arrows.advance(1.0)
	assert_eq(s.survival_state.health, health)
	assert_true(arrows.shots.is_empty())
	s.player.position = s.grid.cell_to_world(Vector2i(24, 64))
	arrows.release(archer, origin, s.player.position)
	arrows.advance(1.0)
	assert_eq(s.survival_state.health, health)


func test_solid_terrain_blocks_flight_before_player_without_creating_contact_damage() -> void:
	var s: GameSession = _start().active_session
	s.grid._terrain.fill(WorldGrid.Terrain.GRASS)
	var origin := Vector2(2000, 5000)
	s.player.position = origin + Vector2.RIGHT * 96
	var wall := s.grid.world_to_cell(origin + Vector2.RIGHT * 40)
	s.grid._paint(Rect2i(wall, Vector2i.ONE), WorldGrid.Terrain.ROCK)
	var health := s.survival_state.health
	s.combat.hostile_arrows.release(_archer(s), origin, s.player.position)
	s.combat.hostile_arrows.advance(1.0)
	assert_eq(s.survival_state.health, health)
	assert_true(s.combat.hostile_arrows.shots.is_empty())


func test_brute_armor_affects_real_player_weapons_and_heavy_hit_remains_guardable() -> void:
	var s: GameSession = _start().active_session
	s.grid._terrain.fill(WorldGrid.Terrain.GRASS)
	var brute: HumanScavenger
	for actor: HumanScavenger in s.combat.humans:
		if actor.definition.definition_id == &"e_brute":
			brute = actor
	brute.position = Vector2(2000, 5000)
	brute.entity.position = brute.position
	brute.home = brute.position
	s.player.position = brute.position + Vector2.RIGHT * 16
	for spec: Array in [[&"human_test_spear", &"spear"], [&"human_test_bow", &"bow"]]:
		var stack := F.stack(spec[0], spec[1])
		stack.durability = s.definitions.get_definition(spec[1]).max_durability
		assert_true(s.supplies.inventory.add(&"pack", stack).ok)
	assert_true(s.supplies.inventory.add(&"pack", F.stack(&"human_test_arrows", &"arrow", 2)).ok)
	assert_true(s.combat.start_swing(&"human_test_spear", brute.position).ok)
	s.combat.advance(0.4, false, &"human_test_spear")
	assert_almost_eq(brute.health, 94.0, 0.00001, "木矛20伤经重装护甲变16")
	s.player.position = brute.position + Vector2.RIGHT * 96
	assert_true(s.combat.ranged.press(&"human_test_bow", brute.position).ok)
	s.combat.ranged.advance(0.6, &"human_test_bow")
	assert_true(s.combat.ranged.release(brute.position).ok)
	s.combat.ranged.advance(0.4, &"human_test_bow")
	assert_almost_eq(brute.health, 73.2, 0.00001, "满蓄26箭伤经同一护甲变20.8")
	s.combat.advance(0.51, false, &"human_test_spear")
	s.player.position = brute.position + Vector2.RIGHT * 16
	s.combat.set_guard(true, brute.position, &"human_test_spear")
	assert_true(s.combat.guarding, "等待原木矛收招后才允许格挡")
	var health := s.survival_state.health
	var stamina := s.survival_state.stamina
	s.combat.receive_human_hit(brute, s.player.position, 24.0)
	assert_almost_eq(s.survival_state.health, health - 13.2, 0.00001)
	assert_eq(s.survival_state.stamina, stamina - 8.0)
	assert_eq(s.survival_state.sprain_minutes, 0.0, "重装重击不擅自增加扭伤")
	s.combat.receive_hostile_arrow(16.0, brute.position)
	assert_almost_eq(s.survival_state.health, health - 13.2, 0.00001, "同帧敌箭共享受击宽限")
