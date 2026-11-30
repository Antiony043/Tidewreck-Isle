extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _humans(s: GameSession) -> Variant:
	var controls: Variant = s._wildlife.get("humans")
	assert_not_null(controls, "常态人类必须有真实来源、世代和尸体控制器")
	return controls


func test_outpost_spawns_persistent_scavenger_with_stable_loot_and_reference() -> void:
	var s: GameSession = _start().active_session
	var controls: Variant = _humans(s)
	if controls == null:
		return
	controls.advance()
	assert_eq(controls.actors.size(), 7)
	var actor: HumanScavenger = controls.actors[0]
	assert_eq(actor.entity.instance_id, &"human_village_1_s01")
	assert_eq(actor.entity.kind, &"human")
	assert_eq(actor.definition.definition_id, &"e_scavenger")
	assert_eq(actor.health, 65.0)
	assert_eq(s.grid.world_to_cell(actor.position), Vector2i(348, 345))
	assert_has(controls.references(), actor.entity)
	var before: Dictionary = controls.to_snapshot()
	assert_has(["biscuit", "bandage"], before.bodies[0].loot_choice)
	controls.advance()
	assert_eq(controls.actors.size(), 7, "重复推进不重复生成")
	assert_eq(controls.to_snapshot().bodies[0].loot_choice, before.bodies[0].loot_choice)


func test_whole_outpost_clear_warns_then_reinforces_from_real_entry_after_five_days() -> void:
	var s: GameSession = _start().active_session
	var controls: Variant = _humans(s)
	if controls == null:
		return
	controls.advance()
	var actor: HumanScavenger = controls.actors[0]
	var original_id := actor.entity.instance_id
	actor.receive_hit(100.0, actor.position)
	assert_eq(controls.to_snapshot().outposts.village.cleared_at, -1.0, "单人死亡不补齐据点")
	for other: HumanScavenger in controls.actors:
		if String(other.entity.instance_id).begins_with("human_village_") and other.health > 0.0:
			other.receive_hit(100.0, other.position)
	var cleared := s.world_clock.game_minutes
	var data: Dictionary = controls.to_snapshot()
	assert_eq(data.outposts.village.generation, 1)
	assert_eq(data.outposts.village.cleared_at, cleared)
	assert_eq(data.outposts.village.reinforce_at, cleared + 7200.0)
	s.world_clock.game_minutes = cleared + 7199.0
	controls.advance()
	assert_eq(controls.actors.size(), 7, "五日前不能偷偷补一个人")
	assert_true(controls.to_snapshot().outposts.village.warned, "来船或烟迹必须先于增援")
	s.world_clock.game_minutes = cleared + 7205.0
	controls.advance()
	assert_eq(controls.actors.size(), 10, "整组三人增援，旧尸体保留")
	var arrival: HumanScavenger = controls.actors[7]
	assert_ne(arrival.entity.instance_id, original_id)
	assert_eq(s.grid.world_to_cell(arrival.position), Vector2i(371, 334))
	assert_ne(arrival.position, arrival.home, "增援必须实际从入口走回据点")
	assert_eq(arrival.phase, &"return")
	var before := arrival.position
	arrival.advance(1.0, s.player.position, false, false, false)
	assert_ne(arrival.position, before)
	assert_gt(arrival.position.distance_to(arrival.home), 16.0, "一秒不能瞬移回据点")
	assert_not_null(s.supplies.inventory.get_inventory(original_id))


func test_live_retreat_keeps_original_identity_and_does_not_mark_group_cleared() -> void:
	var s: GameSession = _start().active_session
	var controls: Variant = _humans(s)
	if controls == null:
		return
	controls.advance()
	var actor: HumanScavenger = controls.actors[0]
	actor.receive_hit(53.0, actor.position)
	actor.advance(1.0, s.player.position, false, false, false)
	controls.advance()
	assert_eq(actor.health, 12.0)
	assert_eq(actor.entity.kind, &"human")
	assert_true(actor.visible)
	assert_eq(controls.to_snapshot().outposts.village.cleared_at, -1.0)
	assert_eq(controls.actors.size(), 7)


func test_any_visible_home_defers_whole_initial_party_without_moving_player_or_camp() -> void:
	var s: GameSession = _start().active_session
	var home := s.grid.cell_to_world(Vector2i(365, 357))
	s.player.position = home
	s._wildlife.humans.advance()
	assert_eq(s._wildlife.humans.actors.size(), 4, "其中一出生点靠近玩家时整组延后")
	assert_eq(s._wildlife.humans.to_snapshot().outposts.village.generation, 0)
	assert_eq(s.player.position, home)
	s.player.position = s.grid.cell_to_world(s.island_layout.spawn_cell)
	s.world_clock.game_minutes += 5.0
	s._wildlife.humans.advance()
	assert_eq(s._wildlife.humans.actors.size(), 7)
	assert_eq(s._wildlife.humans.to_snapshot().outposts.village.generation, 1)


func test_actual_carried_light_key_extends_night_detection_without_cross_space_vision() -> void:
	var s: GameSession = _start().active_session
	var controls: Variant = _humans(s)
	if controls == null:
		return
	controls.advance()
	var actor: HumanScavenger = controls.actors[0]
	actor.facing = Vector2.LEFT
	s.player.position = actor.position + Vector2.LEFT * 16.0 * WorldGrid.CELL_SIZE
	assert_true(s.grid.has_line_of_sight(actor.position, s.player.position))
	s.combat.lights[&"carried_light"] = s.player.position
	s.combat.advance(0.45, true, &"")
	assert_eq(actor.phase, &"chase", "持灯玩家夜间16米可被识别，不能用错灯具键")
	s.player.position = s.grid.cell_to_world(Vector2i(24, 64))
	s.combat.advance(4.1, true, &"")
	assert_eq(actor.phase, &"search")
