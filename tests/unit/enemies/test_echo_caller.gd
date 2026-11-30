extends "res://addons/gut/test.gd"


func _caller() -> EchoCaller:
	var grid := WorldGrid.new()
	grid.map_size = Vector2i(80, 80)
	grid._layout = IslandLayout.new()
	grid._layout.map_size = grid.map_size
	grid._terrain.resize(80 * 80)
	grid._terrain.fill(WorldGrid.Terrain.GRASS)
	var entity := WorldEntityState.new()
	entity.instance_id = &"unit_echo_01"
	entity.kind = &"caller"
	entity.position = Vector2(400, 400)
	var species := EnemyDefinition.new()
	species.definition_id = &"e_caller"
	species.max_health = 60.0
	var actor: EchoCaller = autofree(EchoCaller.new())
	add_child(actor)
	actor.setup(entity, species, NavigationService.new(grid), entity.position)
	watch_signals(actor)
	return actor


func test_real_visual_confirmation_then_one_call_after_full_warning_with_cooldown_precommitted(
) -> void:
	var actor: EchoCaller = _caller()
	var target := Vector2(400, 480)
	actor.advance(0.39, target, false, false)
	assert_eq(actor.phase, &"rest")
	actor.advance(0.02, target, false, false)
	assert_eq(actor.phase, &"call_warning")
	assert_signal_emit_count(actor, "called", 0)
	var warning_origin: Vector2 = actor.position
	actor.advance(1.4, target, false, false)
	assert_eq(actor.position, warning_origin, "1.5秒蓄鸣期间必须站定")
	assert_signal_emit_count(actor, "called", 0)
	var emitted: Array = []
	actor.called.connect(
		func(who: Variant, at: Vector2, radius: float) -> void:
			emitted.append([who.call_cooldown, at, radius, who.position])
	)
	actor.advance(0.11, target, false, false)
	assert_signal_emit_count(actor, "called", 1)
	assert_eq(emitted[0][0], 8.0, "信号回调看到的冷却必须已置8秒，保存不能复制叫声")
	assert_eq(emitted[0][1], emitted[0][3])
	assert_eq(emitted[0][2], 24.0)
	assert_signal_emit_count(actor, "melee_strike", 0)
	actor.advance(3.0, target, false, false)
	assert_signal_emit_count(actor, "called", 1)
	assert_gt(actor.call_cooldown, 4.8)


func test_noise_and_invisible_hit_only_provide_search_memory_without_chain_call() -> void:
	var actor: EchoCaller = _caller()
	actor.hear_noise(Vector2(400, 560), 24.0)
	assert_eq(actor.phase, &"search")
	actor.advance(2.0, Vector2(1000, 1000), false, false)
	assert_signal_emit_count(actor, "called", 0)
	assert_eq(actor.last_known, Vector2(400, 560))
	actor.receive_hit(1.0, Vector2(400, 560))
	actor.advance(2.0, Vector2(1000, 1000), false, false)
	assert_signal_emit_count(actor, "called", 0, "受到伤害仍不能用不可见玩家全局位置起鸣")


func test_close_melee_locks_eight_damage_with_windup_and_recovery_and_can_be_dodged() -> void:
	var actor: EchoCaller = _caller()
	var target := Vector2(400, 416)
	actor.advance(0.01, target, false, false)
	assert_eq(actor.phase, &"melee_warning")
	actor.advance(0.79, target, false, false)
	assert_signal_emit_count(actor, "melee_strike", 0)
	actor.advance(0.02, target, false, false)
	assert_signal_emit_count(actor, "melee_strike", 1)
	assert_eq(get_signal_parameters(actor, "melee_strike")[2], 8.0)
	assert_eq(actor.phase, &"recover")
	actor.advance(2.2, target, false, false)
	assert_signal_emit_count(actor, "melee_strike", 1)
	assert_eq(actor.phase, &"recover")
	assert_signal_emit_count(actor, "called", 0)
	var dodged: EchoCaller = _caller()
	dodged.advance(0.01, target, false, false)
	dodged.advance(0.81, target + Vector2.RIGHT * 64.0, false, false)
	assert_signal_emit_count(dodged, "melee_strike", 0)


func test_ungranted_close_melee_waits_but_call_is_not_a_ranged_or_melee_damage_slot() -> void:
	var actor: EchoCaller = _caller()
	actor.attack_allowed = false
	actor.waiting_at = actor.home + Vector2.LEFT * 48.0
	actor.advance(0.4, Vector2(400, 416), false, false)
	assert_ne(actor.phase, &"melee_warning")
	assert_eq(actor.last_known, Vector2(400, 416))
	assert_lt(actor.position.x, actor.home.x)
	var far: EchoCaller = _caller()
	far.attack_allowed = false
	far.advance(2.0, Vector2(400, 480), false, false)
	assert_signal_emit_count(far, "called", 1)
	assert_signal_emit_count(far, "melee_strike", 0)


func test_hit_does_not_cancel_call_but_death_cancels_it_once_without_owning_loot() -> void:
	var actor: EchoCaller = _caller()
	actor.advance(0.41, Vector2(400, 480), false, false)
	actor.receive_hit(8.0, Vector2(400, 480))
	assert_eq(actor.phase, &"call_warning")
	actor.advance(1.51, Vector2(400, 480), false, false)
	assert_signal_emit_count(actor, "called", 1)
	assert_eq(actor.health, 52.0)
	var dead: EchoCaller = _caller()
	dead.advance(0.41, Vector2(400, 480), false, false)
	dead.receive_hit(100.0, Vector2(400, 480))
	dead.receive_hit(100.0, Vector2(400, 480))
	dead.advance(10.0, Vector2(400, 480), false, false)
	assert_signal_emit_count(dead, "called", 0)
	assert_signal_emit_count(dead, "died", 1)
	assert_eq(dead.entity.kind, &"container")


func test_call_warning_restore_preserves_one_pending_call_and_independent_cooldown() -> void:
	var actor: EchoCaller = _caller()
	actor.advance(0.41, Vector2(400, 480), false, false)
	actor.advance(0.6, Vector2(400, 480), false, false)
	var data: Dictionary = actor.to_snapshot()
	var clone: EchoCaller = _caller()
	clone.entity.position = actor.position
	assert_true(clone.restore(data).ok)
	assert_eq(clone.to_snapshot(), data)
	clone.advance(1.0, Vector2(1000, 1000), false, false)
	assert_signal_emit_count(clone, "called", 1)
	var cooling: Dictionary = clone.to_snapshot()
	var resumed: EchoCaller = _caller()
	resumed.entity.position = clone.position
	assert_true(resumed.restore(cooling).ok)
	resumed.advance(3.0, Vector2(1000, 1000), false, false)
	assert_almost_eq(resumed.call_cooldown, cooling.call_cooldown - 3.0, 0.00001)
	assert_signal_emit_count(resumed, "called", 0)


func test_prior_invisible_damage_does_not_bypass_fresh_visual_confirmation_before_call() -> void:
	var actor: EchoCaller = _caller()
	actor.receive_hit(1.0, Vector2(400, 480))
	actor.advance(0.1, Vector2(400, 480), false, false)
	assert_ne(actor.phase, &"call_warning", "chase来自伤害记忆时，远处真实视认仍需满0.4秒")
	actor.advance(0.31, Vector2(400, 480), false, false)
	assert_eq(actor.phase, &"call_warning")


func test_cave_uses_own_constant_darkness_and_surface_keeps_common_sight_without_listener_traits(
) -> void:
	var cave: EchoCaller = _caller()
	var caves: Array[Dictionary] = [{"id": "cave_test", "bounds": Rect2i(0, 0, 80, 80)}]
	cave._nav.grid._layout.caves = caves
	cave.advance(0.5, Vector2(400, 560), false, false)
	assert_eq(cave.phase, &"rest", "玩家/地表白天不能把自身恒暗洞域变14米")
	cave.advance(0.41, Vector2(400, 480), false, false)
	assert_eq(cave.phase, &"call_warning", "洞内7米，应看见5米外玩家而非复制听行者4米")
	var day: EchoCaller = _caller()
	day.advance(0.41, Vector2(400, 560), false, false)
	assert_eq(day.phase, &"call_warning")
	var night: EchoCaller = _caller()
	night.advance(0.5, Vector2(400, 560), true, false)
	assert_eq(night.phase, &"rest")
	var sneak: EchoCaller = _caller()
	sneak.advance(0.5, Vector2(400, 560), false, true)
	assert_eq(sneak.phase, &"rest")
	sneak._nav.grid._terrain[35 * 80 + 25] = WorldGrid.Terrain.PATH
	sneak.advance(0.41, Vector2(400, 560), false, true)
	assert_eq(sneak.phase, &"call_warning", "草潜倍率不误套PATH")


func test_cooldown_ticks_while_resting_and_far_or_portal_loss_keeps_four_twelve_memory() -> void:
	var rest: EchoCaller = _caller()
	rest.call_cooldown = 8.0
	rest.advance(3.0, Vector2(1100, 1100), false, false)
	assert_almost_eq(rest.call_cooldown, 5.0, 0.00001)
	assert_eq(rest.phase, &"rest")
	for portal: bool in [false, true]:
		var actor: EchoCaller = _caller()
		actor.call_cooldown = 8.0
		var seen := Vector2(400, 480)
		actor.advance(0.45, seen, false, false)
		assert_eq(actor.phase, &"chase")
		var hidden := Vector2(1100, 400)
		if portal:
			var spaces: Array[Dictionary] = [{"id": "remote", "bounds": Rect2i(50, 20, 15, 15)}]
			actor._nav.grid._layout.caves = spaces
			hidden = Vector2(900, 400)
		actor.advance(1.0, hidden, false, false)
		assert_eq(actor.phase, &"chase")
		assert_eq(actor.last_known, seen)
		actor.advance(3.05, hidden, false, false)
		assert_eq(actor.phase, &"search")
		assert_gt(actor.remaining, 11.8)
		actor.advance(12.1, hidden, false, false)
		assert_true(actor.phase in [&"return", &"rest"])
		assert_eq(actor.last_known, seen)
		assert_eq(actor.call_cooldown, 0.0)
		assert_signal_emit_count(actor, "called", 0)


func test_hidden_target_waiting_slot_does_not_leak_and_sounds_do_not_double_their_radius() -> void:
	var actor: EchoCaller = _caller()
	actor.hear_noise(Vector2(400, 900), 24.0)
	assert_eq(actor.phase, &"rest", "鸣囊者听觉不复制听行者×2")
	actor.call_cooldown = 8.0
	actor.attack_allowed = false
	actor.waiting_at = Vector2(352, 400)
	actor.advance(0.45, Vector2(400, 480), false, false)
	var cells: Array[Vector2i] = []
	for y: int in 80:
		cells.append(Vector2i(30, y))
	actor._nav.set_cells(cells, true)
	actor.waiting_at = Vector2(560, 400)
	var before: Vector2 = actor.position
	actor.advance(0.2, Vector2(700, 400), false, false)
	assert_gt(actor.position.y, before.y + 3.0)
	assert_eq(actor.last_known, Vector2(400, 480))
	assert_signal_emit_count(actor, "called", 0)
	assert_signal_emit_count(actor, "structure_strike", 0)


func test_zero_pending_call_restores_once_then_cooling_snapshot_cannot_repeat_it() -> void:
	var actor: EchoCaller = _caller()
	actor.advance(0.41, Vector2(400, 480), false, false)
	var pending: Dictionary = actor.to_snapshot()
	pending.remaining = 0.0
	var clone: EchoCaller = _caller()
	assert_true(clone.restore(pending).ok)
	clone.advance(0.01, Vector2(1000, 1000), false, false)
	assert_signal_emit_count(clone, "called", 1)
	assert_eq(get_signal_parameters(clone, "called")[1], Vector2(400, 400), "已起鸣后目标进别处，只发自身声源")
	var emitted: Dictionary = clone.to_snapshot()
	var restored: EchoCaller = _caller()
	assert_true(restored.restore(emitted).ok)
	restored.advance(0.5, Vector2(1000, 1000), false, false)
	assert_signal_emit_count(restored, "called", 0)


func test_strict_restore_rejects_inconsistent_call_phase_timers_direction_and_space() -> void:
	var actor: EchoCaller = _caller()
	actor.advance(0.41, Vector2(400, 480), false, false)
	var original: Dictionary = actor.to_snapshot()
	for field: String in ["home", "awake", "anger", "attack_allowed", "waiting_at"]:
		assert_false(original.has(field))
	var bad := original.duplicate(true)
	bad.call_cooldown = 1.0
	assert_false(actor.restore(bad).ok)
	bad = original.duplicate(true)
	bad.remaining = 1.51
	assert_false(actor.restore(bad).ok)
	bad = original.duplicate(true)
	bad.call_cooldown = NAN
	assert_false(actor.restore(bad).ok)
	bad = original.duplicate(true)
	bad.facing = [0.0, 2.0]
	assert_false(actor.restore(bad).ok)
	var caves: Array[Dictionary] = [{"id": "other", "bounds": Rect2i(35, 20, 8, 10)}]
	actor._nav.grid._layout.caves = caves
	bad = original.duplicate(true)
	bad.last_known = [600.0, 400.0]
	assert_false(actor.restore(bad).ok)
	assert_eq(actor.to_snapshot(), original, "拒绝坏档不能部分写入演员")


func test_real_navigation_avoids_tree_and_only_unavoidable_owned_blocker_gets_warned_strike(
) -> void:
	var walking: EchoCaller = _caller()
	var tree := WorldEntityState.new()
	tree.kind = &"tree"
	tree.position = Vector2(448, 400)
	walking.trees.append(tree)
	walking.hear_noise(Vector2(560, 400), 24.0)
	var nearest := INF
	for i: int in 90:
		walking.advance(0.1, Vector2(1100, 1100), false, false)
		nearest = minf(nearest, walking.position.distance_to(tree.position))
	assert_gte(nearest, 8.99)
	assert_gt(walking.position.x, 500.0)
	var blocked: EchoCaller = _caller()
	blocked.phase = &"chase"
	blocked.position = Vector2(463, 400)
	blocked.entity.position = blocked.position
	blocked.last_known = Vector2(560, 400)
	var cells: Array[Vector2i] = []
	for y: int in 80:
		cells.append(Vector2i(30, y))
	blocked._nav.set_cells(cells, true)
	blocked.obstacles[&"caller_unit_wall"] = [Rect2(480, 0, 16, 1280)]
	blocked.advance(0.01, Vector2(560, 400), false, false)
	assert_eq(blocked.phase, &"melee_warning")
	blocked.advance(0.81, Vector2(560, 400), false, false)
	assert_signal_emit_count(blocked, "structure_strike", 1)
	assert_signal_emit_count(blocked, "melee_strike", 0)
	assert_signal_emit_count(blocked, "called", 0)


func test_original_atlas_voice_lengths_world_depth_and_remains_are_real_resources() -> void:
	var actor: EchoCaller = _caller()
	assert_eq(actor.TEXTURE.get_size(), Vector2(168, 1280))
	assert_almost_eq(actor.CALL_WARNING.get_length(), 1.5, 0.00001)
	assert_almost_eq(actor.MELEE.get_length(), 0.8, 0.00001)
	assert_false(actor.z_as_relative)
	assert_eq(actor.z_index, 2)
	actor.receive_hit(100.0, actor.position)
	var id: StringName = actor.entity.instance_id
	actor.show_remains()
	assert_eq(actor.entity.instance_id, id)
	assert_eq(actor.entity.kind, &"container")
	assert_eq(actor.health, 0.0)


func _resonance_caller() -> EchoCaller:
	var grid := WorldGrid.new()
	assert_true(grid.initialize(load("res://data/world/island_layout.tres")).ok)
	var source := grid.cell_to_world(Vector2i(51, 26))
	var entity := WorldEntityState.new()
	entity.instance_id = &"unit_caller_resonance_01"
	entity.kind = &"caller"
	entity.position = source
	var species := EnemyDefinition.new()
	species.definition_id = &"e_caller"
	species.max_health = 60.0
	var actor: EchoCaller = autofree(EchoCaller.new())
	add_child(actor)
	actor.setup(entity, species, NavigationService.new(grid), source)
	return actor


func test_restore_rejects_same_cave_beyond_source_territory_without_partial_actor_mutation(
) -> void:
	for field: String in ["entity", "last_known", "strike"]:
		var actor := _resonance_caller()
		var far := actor._nav.grid.cell_to_world(Vector2i(86, 30))
		assert_true(actor._nav.grid.is_walkable(Vector2i(86, 30)))
		assert_eq(actor._nav.grid.space_at(Vector2i(86, 30)), &"cave_resonance")
		assert_gt(far.distance_to(actor.home), actor.TERRITORY + 24.0)
		var original := actor.to_snapshot()
		var position_before := actor.position
		var bad := original.duplicate(true)
		if field == "entity":
			actor.entity.position = far
		else:
			bad[field] = SnapshotCodec.encode_position(far)
		var result := actor.restore(bad)
		assert_false(result.ok, "%s在同洞可走但超出来源领地，仍须拒绝" % field)
		assert_eq(result.code, &"invalid_caller")
		assert_eq(actor.to_snapshot(), original)
		assert_eq(actor.position, position_before, "坏候选不能部分安装实体坐标")


func test_restore_keeps_exact_thirty_two_metre_boundary_for_entity_and_known_position() -> void:
	var actor := _resonance_caller()
	var edge := actor.home + Vector2.RIGHT * actor.TERRITORY
	assert_true(actor._nav.grid.is_walkable(actor._nav.grid.world_to_cell(edge)))
	var data := actor.to_snapshot()
	data.phase = "chase"
	data.last_known = SnapshotCodec.encode_position(edge)
	data.strike = SnapshotCodec.encode_position(edge)
	actor.entity.position = edge
	assert_true(actor.restore(data).ok, "合法32米边界不能被严格小于或粗略格距拒绝")
	assert_eq(actor.position, edge)
	assert_eq(actor.to_snapshot(), data)
	var outside := data.duplicate(true)
	outside.last_known = SnapshotCodec.encode_position(edge + Vector2.RIGHT)
	assert_false(actor.restore(outside).ok, "最后已知点没有设施接触余量")
	assert_eq(actor.to_snapshot(), data)
	outside = data.duplicate(true)
	outside.strike = SnapshotCodec.encode_position(edge + Vector2.RIGHT * 25.0)
	assert_false(actor.restore(outside).ok, "锁点不能超过从32米内演员发出的24像素接触上界")
	assert_eq(actor.to_snapshot(), data)


func test_restore_keeps_legitimate_structure_contact_outside_home_ring_during_and_after_melee(
) -> void:
	var actor := _caller()
	actor.position = actor.home + Vector2(360, 360)
	actor.entity.position = actor.position
	var goal := actor.home + Vector2(380, 300)
	var wall := Rect2(768, 688, 16, 96)
	actor.obstacles[&"caller_boundary_wall"] = [wall]
	actor._nav.set_footprint(Rect2i(48, 43, 1, 6), true)
	assert_lte(actor.position.distance_to(actor.home), actor.TERRITORY)
	assert_lte(goal.distance_to(actor.home), actor.TERRITORY)
	actor.receive_hit(0.01, goal)
	actor.advance(0.01, Vector2(1100, 1100), false, false)
	assert_eq(actor.phase, &"melee_warning", "真实最后已知路线被新墙切断后锁定设施近侧接触点")
	var pending := actor.to_snapshot()
	var contact := SnapshotCodec.decode_position(pending.strike).position
	assert_gt(contact.distance_to(actor.home), actor.TERRITORY, "矩形投影可把合法锁点留在32米外")
	assert_lte(contact.distance_to(actor.position), 24.0)
	assert_eq(pending.strike_structure, "caller_boundary_wall")
	var resumed := _caller()
	resumed.entity.position = actor.entity.position
	resumed.obstacles = actor.obstacles
	resumed._nav.set_footprint(Rect2i(48, 43, 1, 6), true)
	assert_true(resumed.restore(pending).ok, "前摇中的合法设施接触不能按32米硬裁切")
	resumed.advance(0.81, Vector2(1100, 1100), false, false)
	var cooling := resumed.to_snapshot()
	assert_eq(cooling.phase, "recover")
	assert_eq(cooling.strike_structure, "")
	assert_eq(cooling.strike, pending.strike, "动作完成只清设施引用，锁点会合法留在后续状态")
	var again := _caller()
	again.entity.position = resumed.entity.position
	assert_true(again.restore(cooling).ok, "不能只给仍有设施ID的前摇开余量")
	var zero := _caller()
	zero.entity.position = actor.entity.position
	zero.obstacles = actor.obstacles
	zero._nav.set_footprint(Rect2i(48, 43, 1, 6), true)
	pending.remaining = 0.0
	assert_true(zero.restore(pending).ok, "合法圈外接触锁点的零剩余前摇仍可恢复")
	zero.advance(0.01, Vector2(1100, 1100), false, false)
	assert_signal_emit_count(zero, "structure_strike", 1)
	assert_eq(zero.phase, &"recover")
	zero.advance(0.1, Vector2(1100, 1100), false, false)
	assert_signal_emit_count(zero, "structure_strike", 1, "合法临界存档只完成一次")
