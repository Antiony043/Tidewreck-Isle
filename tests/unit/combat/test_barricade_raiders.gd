extends "res://addons/gut/test.gd"


func _navigation() -> NavigationService:
	var grid := WorldGrid.new()
	grid.map_size = Vector2i(20, 12)
	grid._terrain.resize(240)
	grid._terrain.fill(WorldGrid.Terrain.GRASS)
	return NavigationService.new(grid)


func _raider(
	nav: NavigationService, at: Vector2, barriers: Dictionary[StringName, Rect2]
) -> BayRaider:
	var actor: BayRaider = autofree(BayRaider.new())
	actor.setup(false, at, nav)
	if actor.get("barricades") is Dictionary:
		actor.set("barricades", barriers)
	return actor


func test_newly_built_barricade_cannot_be_crossed_using_a_cached_path() -> void:
	var nav := _navigation()
	var actor := _raider(nav, nav.grid.cell_to_world(Vector2i(2, 4)), {})
	var fire := nav.grid.cell_to_world(Vector2i(10, 4))
	actor.step(0.1, Vector2(10000, 10000), fire)
	var footprint := Rect2i(3, 4, 2, 1)
	nav.set_footprint(footprint, true)
	var crossed := false
	for tick: int in 5:
		actor.step(0.1, Vector2(10000, 10000), fire)
		crossed = crossed or footprint.has_point(nav.grid.world_to_cell(actor.position))
	assert_false(crossed, "敌人不能沿旧路径进入刚建成的拒马")


func test_close_barricade_is_hit_only_after_a_visible_windup_without_contact_damage() -> void:
	var nav := _navigation()
	nav.set_footprint(Rect2i(4, 4, 2, 1), true)
	var barriers: Dictionary[StringName, Rect2] = {&"barrier_1": Rect2(64, 64, 32, 16)}
	var actor := _raider(nav, Vector2(54, 72), barriers)
	assert_eq(actor.step(0.1, Vector2(10000, 10000), Vector2(200, 72)), &"")
	assert_gt(actor.windup, 0.0, "近处挡住目标方向的拒马应触发挥击前摇")
	assert_eq(actor.health, 65.0, "接触拒马不会免费反伤")
	assert_eq(actor.step(1.0, Vector2(10000, 10000), Vector2(200, 72)), &"barrier_1")
	assert_eq(actor.cooldown, 3.0)
	assert_eq(actor.health, 65.0)


func test_distant_patrol_goes_around_without_taking_contact_damage() -> void:
	var nav := _navigation()
	var footprint := Rect2i(4, 4, 2, 1)
	nav.set_footprint(footprint, true)
	var barriers: Dictionary[StringName, Rect2] = {&"barrier_1": Rect2(64, 64, 32, 16)}
	var actor := _raider(nav, Vector2(24, 72), barriers)
	var crossed := false
	var hit_barrier := false
	for tick: int in 60:
		hit_barrier = (
			actor.step(0.1, Vector2(10000, 10000), Vector2(200, 72)) == &"barrier_1" or hit_barrier
		)
		crossed = crossed or footprint.has_point(nav.grid.world_to_cell(actor.position))
	assert_gt(actor.position.x, 110.0, "有合法绕行路线时能继续接近原目标")
	assert_false(crossed)
	assert_false(hit_barrier, "绕过拒马不应自动造成攻击")
	assert_eq(actor.health, 65.0)


func test_first_solid_rock_prevents_attacking_a_barricade_behind_it() -> void:
	var nav := _navigation()
	nav.grid._terrain[4 * 20 + 3] = WorldGrid.Terrain.ROCK
	nav.set_footprint(Rect2i(4, 4, 2, 1), true)
	var barriers: Dictionary[StringName, Rect2] = {&"barrier_1": Rect2(64, 64, 32, 16)}
	var actor := _raider(nav, Vector2(44, 72), barriers)
	actor.step(0.1, Vector2(10000, 10000), Vector2(200, 72))
	assert_eq(actor.get("strike_barricade"), &"")
	assert_eq(actor.windup, 0.0)


func test_diagonal_rock_corner_does_not_cause_an_endless_missed_barricade_attack() -> void:
	var nav := _navigation()
	nav.grid._terrain[3 * 20 + 4] = WorldGrid.Terrain.ROCK
	nav.set_footprint(Rect2i(5, 4, 1, 2), true)
	var barriers: Dictionary[StringName, Rect2] = {&"barrier_1": Rect2(80, 64, 16, 32)}
	var actor := _raider(nav, Vector2(62, 62), barriers)
	actor.step(0.1, Vector2(10000, 10000), Vector2(168, 168))
	assert_eq(actor.windup, 0.0, "无法命中表面时应绕行，而不是反复挥空")
	for tick: int in 100:
		actor.step(0.1, Vector2(10000, 10000), Vector2(168, 168))
	assert_gt(actor.position.distance_to(Vector2(62, 62)), 32.0)


func test_removed_target_makes_pending_attack_miss_and_path_resumes() -> void:
	var nav := _navigation()
	var footprint := Rect2i(4, 4, 2, 1)
	nav.set_footprint(footprint, true)
	var barriers: Dictionary[StringName, Rect2] = {&"barrier_1": Rect2(64, 64, 32, 16)}
	var actor := _raider(nav, Vector2(54, 72), barriers)
	actor.step(0.1, Vector2(10000, 10000), Vector2(200, 72))
	assert_gt(actor.windup, 0.0)
	barriers.clear()
	nav.set_footprint(footprint, false)
	assert_eq(actor.step(1.0, Vector2(10000, 10000), Vector2(200, 72)), &"")
	assert_eq(actor.get("strike_barricade"), &"")
	actor.step(0.5, Vector2(10000, 10000), Vector2(200, 72))
	assert_gt(actor.position.x, 64.0)


func test_attack_snapshot_resumes_same_target_once_and_old_fire_target_stays_fire() -> void:
	var nav := _navigation()
	nav.set_footprint(Rect2i(4, 4, 2, 1), true)
	var barriers: Dictionary[StringName, Rect2] = {&"barrier_1": Rect2(64, 64, 32, 16)}
	var actor := _raider(nav, Vector2(54, 72), barriers)
	actor.step(0.1, Vector2(10000, 10000), Vector2(200, 72))
	var restored := _raider(nav, Vector2(1, 1), barriers)
	assert_true(restored.restore(actor.to_snapshot(), false, nav))
	assert_eq(restored.step(1.0, Vector2(10000, 10000), Vector2(200, 72)), &"barrier_1")
	assert_eq(restored.step(0.1, Vector2(10000, 10000), Vector2(200, 72)), &"")
	var old := actor.to_snapshot()
	old.erase("barricade")
	old.strike = [54.0, 72.0]
	assert_true(restored.restore(old, false, nav), "旧版风up没有新目标字段仍可读取")
	assert_eq(restored.step(1.0, Vector2(10000, 10000), Vector2(54, 72)), &"fire")
	old.player = true
	assert_true(restored.restore(old, false, nav))
	assert_eq(restored.step(1.0, Vector2(54, 72), Vector2(200, 72)), &"player")


func test_dog_uses_its_existing_windup_and_cooldown_when_biting_barricades() -> void:
	var nav := _navigation()
	nav.set_footprint(Rect2i(4, 4, 2, 1), true)
	var barriers: Dictionary[StringName, Rect2] = {&"barrier_1": Rect2(64, 64, 32, 16)}
	var actor := _raider(nav, Vector2(54, 72), barriers)
	actor.setup(true, Vector2(54, 72), nav)
	actor.step(0.1, Vector2(10000, 10000), Vector2(200, 72))
	assert_eq(actor.windup, 0.6)
	assert_eq(actor.step(0.7, Vector2(10000, 10000), Vector2(200, 72)), &"barrier_1")
	assert_eq(actor.cooldown, 2.0)
	assert_eq(actor.health, 45.0)


func test_invalid_attack_target_combinations_are_rejected() -> void:
	var nav := _navigation()
	var actor := _raider(nav, Vector2(54, 72), {})
	for value: Variant in [12, [], null, " "]:
		var row := actor.to_snapshot()
		row.barricade = value
		row.windup = 0.4
		assert_false(actor.restore(row, false, nav))
	var row := actor.to_snapshot()
	row.barricade = "barrier_1"
	row.windup = 0.0
	assert_false(actor.restore(row, false, nav))
	row.windup = 0.4
	row.player = true
	assert_false(actor.restore(row, false, nav))
