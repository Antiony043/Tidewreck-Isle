extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const F := preload("res://tests/fixtures/inventory_fixture.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func test_cave_listeners_spawn_and_stay_awake_by_their_own_space_in_daylight() -> void:
	var s: GameSession = _start().active_session
	s._wildlife.advance()
	assert_eq(s._wildlife.listeners.size(), 2, "白天只补两洞的听行者")
	for actor: MarshListener in s._wildlife.listeners:
		assert_ne(s.grid.space_at(s.grid.world_to_cell(actor.position)), &"surface")
		assert_true(actor.awake)
	s.world_clock.game_minutes = 1200.0
	s._wildlife.advance()
	assert_eq(s._wildlife.listeners.size(), 5, "湿地夜间仍补三只")
	s.player.position = s.grid.cell_to_world(Vector2i(24, 64))
	s.world_clock.game_minutes = 1920.0
	s._wildlife.advance()
	for actor: MarshListener in s._wildlife.listeners:
		var inside := s.grid.space_at(s.grid.world_to_cell(actor.position)) != &"surface"
		assert_eq(actor.awake, inside, "睡醒由敌人自己的空间决定")


func test_hurt_listener_partial_corpse_arrow_and_lantern_survive_travel_and_fresh_session() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	s._wildlife.advance()
	var hurt: MarshListener = s._wildlife.listeners[0]
	var corpse: MarshListener = s._wildlife.listeners[1]
	hurt.receive_hit(12.0, hurt.position + Vector2.DOWN * 16)
	corpse.receive_hit(100.0, corpse.position)
	var hurt_id := hurt.entity.instance_id
	var corpse_id := corpse.entity.instance_id
	s.player.position = corpse.position
	assert_true(s.inspect_target(corpse_id).ok)
	s.advance_simulation(3.1)
	var bag := s.supplies.inventory.get_inventory(corpse_id)
	assert_true(s.transfer_item(corpse_id, bag.stacks[0].instance_id, 1).ok)
	s.close_inventory()
	bag = s.supplies.inventory.get_inventory(corpse_id)
	var remainder := bag.to_snapshot()
	assert_true(s.supplies.inventory.add(&"pack", F.stack(&"cave_lantern", &"lantern")).ok)
	assert_true(s.supplies.inventory.add(&"pack", F.stack(&"cave_coal", &"charcoal")).ok)
	assert_true(s.supplies.equipment.toggle(&"cave_lantern").ok)
	s.supplies.lights.equipment_changed()
	assert_true(s.supplies.lights.toggle().ok)
	var bow := F.stack(&"cave_bow", &"bow")
	bow.durability = 100.0
	assert_true(s.supplies.inventory.add(&"pack", bow).ok)
	assert_true(s.supplies.inventory.add(&"pack", F.stack(&"cave_arrows", &"arrow", 3)).ok)
	s.player.position = s.grid.cell_to_world(Vector2i(24, 64))
	var target := s.player.position + Vector2.DOWN * 160
	assert_true(s.combat.ranged.press(bow.instance_id, target).ok)
	s.combat.ranged.advance(0.6, bow.instance_id)
	assert_true(s.combat.ranged.release(target).ok)
	s.combat.ranged.shots[0].recoverable = true
	s.combat.ranged.advance(2.0, bow.instance_id)
	assert_eq(s.combat.ranged.drops.size(), 1, "实际扣箭发射后的可回收落箭")
	var arrow_id: StringName = s.combat.ranged.drops.keys()[0]
	var arrow_at := s.combat.ranged.drops[arrow_id].position
	assert_true(s.inspect_target(&"cave_resonance_quarry_exit").ok)
	assert_true(s.inspect_target(&"poi_z07_03").ok)
	assert_eq(hurt.health, 58.0)
	assert_eq(bag.to_snapshot(), remainder)
	var fuel := s.supplies.lights.fuel(&"cave_lantern")
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	var loaded_hurt: MarshListener
	for actor: MarshListener in s._wildlife.listeners:
		if actor.entity.instance_id == hurt_id:
			loaded_hurt = actor
	assert_not_null(loaded_hurt)
	assert_eq(loaded_hurt.health, 58.0)
	assert_true(s.world_state.entities.get_entity(corpse_id).opened)
	assert_eq(s.supplies.inventory.get_inventory(corpse_id).to_snapshot(), remainder)
	assert_eq(s.combat.ranged.drops[arrow_id].position, arrow_at)
	assert_true(s.supplies.lights.lit)
	assert_eq(s.supplies.lights.fuel(&"cave_lantern"), fuel)
	assert_false(s.expedition.cave_explored[&"cave_resonance"].is_empty())
	await get_tree().process_frame


func test_surface_pursuer_keeps_searching_outside_after_player_enters_cave() -> void:
	var s: GameSession = _start().active_session
	var outside := s.world_state.entities.get_entity(&"poi_z07_03").position
	var entity := WorldEntityState.new()
	entity.instance_id = &"test_portal_pursuer"
	entity.kind = &"listener"
	entity.position = outside + Vector2.RIGHT * 32
	assert_true(s.world_state.entities.register(entity).ok)
	var actor := MarshListener.new()
	s._island.add_child(actor)
	actor.setup(
		entity,
		s.definitions.get_definition(&"e_listener"),
		s.buildings.rules.navigation,
		entity.position
	)
	actor.struck_player.connect(s.combat.receive_listener_hit)
	s.combat.listeners.append(actor)
	actor.receive_hit(12.0, outside)
	s.player.position = outside
	assert_true(s.inspect_target(&"poi_z07_03").ok)
	var health := s.survival_state.health
	s.combat.advance(2.0, false, &"")
	assert_eq(actor.phase, &"chase", "先沿旧最后位置继续追踪")
	s.combat.advance(2.1, false, &"")
	assert_eq(actor.phase, &"search", "失去视野四秒后自然搜索")
	s.combat.advance(12.1, false, &"")
	assert_has([&"return", &"rest"], actor.phase)
	assert_eq(actor.health, 58.0)
	assert_eq(s.grid.space_at(s.grid.world_to_cell(actor.position)), &"surface")
	assert_eq(s.survival_state.health, health)
	var boar: ForestBoar = s.combat.boars[0]
	boar.phase = &"rest"
	s.combat.hear(s.player.position, 1000.0)
	assert_eq(boar.phase, &"rest", "跨空间声音即使放大半径也不传播")
