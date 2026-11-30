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
	assert_eq(s.combat.callers.size(), 2)
	assert_eq(s.combat.wardens.size(), 1)
	return s


# Explicit encounter placement/activation only; identities, definitions and combat stay real.
func _place(actor: Node2D, at: Vector2, player_at: Vector2) -> void:
	actor.position = at
	actor.entity.position = at
	if not actor is CaveWarden:
		actor.home = at
	actor.last_known = player_at
	actor.phase = &"chase"
	actor.facing = at.direction_to(player_at)
	if actor is EchoCaller:
		actor.call_cooldown = 8.0
	if actor is MarshListener:
		actor.awake = true


func test_real_player_spear_hits_each_new_species_once_and_solid_blocks_the_next_swing() -> void:
	for caller: bool in [true, false]:
		var s := _start()
		var enemy: Node2D = s.combat.callers[0] if caller else s.combat.wardens[0]
		# Native spawn points, with an explicit nearby player/tool fixture.
		s.player.position = enemy.position + Vector2.LEFT * 28.0
		assert_true(s.grid.has_line_of_sight(s.player.position, enemy.position))
		var spear := F.stack(&"unknown_combat_spear", &"spear")
		spear.durability = 60.0
		assert_true(s.supplies.inventory.add(&"pack", spear).ok)
		var before: float = enemy.health
		assert_true(s.combat.start_swing(spear.instance_id, enemy.position).ok)
		s.combat.advance(0.25, true, spear.instance_id)
		assert_eq(enemy.health, before, "真实木矛前摇尚未命中")
		s.combat.advance(0.15, true, spear.instance_id)
		assert_eq(enemy.health, before - 20.0, "两类未知均通过真实近战候选与伤害入口")
		assert_eq(s.supplies.inventory.get_item(&"pack", spear.instance_id).durability, 59.0)
		s.combat.advance(0.1, true, spear.instance_id)
		assert_eq(enemy.health, before - 20.0, "同次挥击不能重复伤敌")
		s.combat.advance(0.45, true, spear.instance_id)
		var middle := s.grid.world_to_cell((s.player.position + enemy.position) * 0.5)
		s.buildings.rules.navigation.set_cells([middle], true)
		assert_true(s.grid.is_walkable(s.grid.world_to_cell(s.player.position)))
		assert_true(s.grid.is_walkable(s.grid.world_to_cell(enemy.position)))
		assert_false(s.grid.has_line_of_sight(s.player.position, enemy.position))
		assert_true(s.combat.start_swing(spear.instance_id, enemy.position).ok)
		s.combat.advance(0.4, true, spear.instance_id)
		assert_eq(enemy.health, before - 20.0, "真实solid挡住木矛，不能隔墙伤敌")
		assert_eq(s.supplies.inventory.get_item(&"pack", spear.instance_id).durability, 59.0)


func test_real_wooden_bow_flies_before_hitting_each_new_species_and_stops_at_solid() -> void:
	for caller: bool in [true, false]:
		var s := _start()
		var enemy: Node2D = s.combat.callers[0] if caller else s.combat.wardens[0]
		s.player.position = enemy.position + Vector2.DOWN * 96.0
		assert_true(s.grid.has_line_of_sight(s.player.position, enemy.position))
		var bow := F.stack(&"unknown_combat_bow", &"bow")
		bow.durability = 100.0
		assert_true(s.supplies.inventory.add(&"pack", bow).ok)
		assert_true(
			s.supplies.inventory.add(&"pack", F.stack(&"unknown_combat_arrows", &"arrow", 4)).ok
		)
		var before: float = enemy.health
		assert_true(s.combat.ranged.press(bow.instance_id, enemy.position).ok)
		s.combat.ranged.advance(0.6, bow.instance_id)
		assert_true(s.combat.ranged.release(enemy.position).ok)
		assert_eq(s.combat.ranged.shots.size(), 1)
		assert_eq(enemy.health, before, "松弦只生成真实木箭，不能即时扣血")
		s.combat.ranged.advance(0.1, bow.instance_id)
		assert_eq(s.combat.ranged.shots.size(), 1)
		assert_gt(s.combat.ranged.shots[0].travelled, 0.0)
		assert_eq(enemy.health, before, "木箭实际还在途中")
		s.combat.ranged.advance(0.3, bow.instance_id)
		assert_true(s.combat.ranged.shots.is_empty())
		assert_eq(enemy.health, before - 26.0)
		var middle := s.grid.world_to_cell((s.player.position + enemy.position) * 0.5)
		s.buildings.rules.navigation.set_cells([middle], true)
		assert_false(s.grid.has_line_of_sight(s.player.position, enemy.position))
		assert_true(s.combat.ranged.press(bow.instance_id, enemy.position).ok)
		s.combat.ranged.advance(0.6, bow.instance_id)
		assert_true(s.combat.ranged.release(enemy.position).ok)
		s.combat.ranged.advance(0.4, bow.instance_id)
		assert_true(s.combat.ranged.shots.is_empty())
		assert_eq(enemy.health, before - 26.0, "飞箭在solid落下，不能穿过遮挡命中未知生物")
		assert_eq(s.supplies.inventory.get_item(&"pack", bow.instance_id).durability, 98.0)
		assert_eq(s.supplies.inventory.get_item(&"pack", &"unknown_combat_arrows").quantity, 2)


func test_six_real_melee_types_start_only_four_attacks_and_include_both_new_species() -> void:
	var s := _start()
	var at := s.combat.wardens[0].home
	s.player.position = at
	var enemies: Array[Node2D] = [
		s.combat.callers[0],
		s.combat.wardens[0],
		s.combat.boars[0],
		s.combat.listeners[0],
		s.combat.humans[0],
		s.combat.dogs[0]
	]
	for i: int in enemies.size():
		_place(enemies[i], at + Vector2.from_angle(i * TAU / 6.0) * (12.0 + i * 2.0), at)
	s.combat.advance(0.05, true, &"")
	var starting := 0
	var granted := 0
	for actor: Node2D in enemies:
		starting += int(actor.phase in [&"warning", &"melee_warning"])
		granted += int(actor.attack_allowed)
	assert_eq(starting, 4, "限制实际起手，不能靠共享受伤宽限吞掉多余伤害")
	assert_eq(granted, 4)
	assert_eq(s.combat.callers[0].phase, &"melee_warning")
	assert_eq(s.combat.wardens[0].phase, &"warning")
	assert_false(s.combat.humans[0].attack_allowed)
	assert_false(s.combat.dogs[0].attack_allowed)
	assert_eq(s.combat.humans[0].last_known, at)
	assert_eq(s.combat.dogs[0].last_known, at)


func test_busy_caller_warden_and_old_melee_slots_survive_new_closer_chasers() -> void:
	var s := _start()
	var at := s.combat.wardens[0].home
	s.player.position = at
	var busy: Array[Node2D] = [
		s.combat.callers[0], s.combat.wardens[0], s.combat.humans[0], s.combat.dogs[0]
	]
	for i: int in busy.size():
		_place(busy[i], at + Vector2.from_angle(i * TAU / 4.0) * 18.0, at)
	s.combat.advance(0.05, true, &"")
	for actor: Node2D in busy:
		assert_true(actor.phase in [&"warning", &"melee_warning"])
	var joiners: Array[Node2D] = [s.combat.boars[0], s.combat.listeners[0]]
	for i: int in joiners.size():
		_place(joiners[i], at + Vector2.RIGHT * (4.0 + i * 2.0), at)
	s.combat.refresh_engagements()
	for actor: Node2D in busy:
		assert_true(actor.attack_allowed, "已预警的两类新演员与旧演员都须继续占真实忙碌席")
	for actor: Node2D in joiners:
		assert_false(actor.attack_allowed, "更近追逐者不能抢走既有忙碌名额")
	s.combat.advance(0.05, true, &"")
	for actor: Node2D in joiners:
		assert_ne(actor.phase, &"warning")
		assert_ne(actor.waiting_at, at)


func test_real_call_warning_leaves_all_four_melee_and_two_archer_slots_available() -> void:
	var s := _start()
	var caller := s.combat.callers[0]
	var original_player_at := s.combat.wardens[0].home
	caller.position = original_player_at + Vector2.RIGHT * 80.0
	caller.entity.position = caller.position
	caller.facing = Vector2.LEFT
	s.player.position = original_player_at
	caller.advance(0.41, s.player.position, true, false)
	assert_eq(caller.phase, &"call_warning", "实际识认与蓄鸣，不能直接伪造warning阶段")
	# Move into the still-running caller warning so it is the closest actor if wrongly enlisted.
	var at := caller.position + Vector2.LEFT * 16.0
	s.player.position = at
	var melee: Array[Node2D] = [
		s.combat.wardens[0], s.combat.boars[0], s.combat.listeners[0], s.combat.dogs[0]
	]
	for i: int in melee.size():
		_place(melee[i], at + Vector2.from_angle(i * TAU / 4.0) * 18.0, at)
	var archers: Array[HumanScavenger] = []
	for actor: HumanScavenger in s.combat.humans:
		if actor.definition.definition_id == &"e_archer":
			archers.append(actor)
	assert_eq(archers.size(), 2)
	for i: int in archers.size():
		_place(archers[i], at + (Vector2.RIGHT if i == 0 else Vector2.DOWN) * 96.0, at)
	s.combat.advance(0.05, true, &"")
	assert_eq(caller.phase, &"call_warning")
	assert_false(caller.attack_allowed, "蓄鸣不登记为伤害席，演员仍按原蓄鸣计时继续")
	for actor: Node2D in melee:
		assert_eq(
			actor.phase,
			&"warning",
			"鸣叫不能挤掉四个近战的实际起手：%s，距离%.8f" % [actor.entity.instance_id, actor.position.distance_to(at)]
		)
		assert_true(actor.attack_allowed)
	for actor: HumanScavenger in archers:
		assert_eq(actor.phase, &"warning", "鸣叫也不占两个真实弓手的瞄准席")
		assert_true(actor.attack_allowed)
