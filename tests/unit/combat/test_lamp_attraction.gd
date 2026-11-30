extends "res://addons/gut/test.gd"


func _actor(dog := false) -> BayRaider:
	var grid := WorldGrid.new()
	grid.map_size = Vector2i(32, 20)
	grid._terrain.resize(640)
	grid._terrain.fill(WorldGrid.Terrain.GRASS)
	var actor: BayRaider = autofree(BayRaider.new())
	actor.setup(dog, Vector2(40, 80), NavigationService.new(grid))
	return actor


func test_visible_lamp_draws_humans_but_not_dogs_and_switching_off_releases_them() -> void:
	for dog: bool in [false, true]:
		var actor := _actor(dog)
		assert_true(actor.get("lamps") is Dictionary, "感知须实际读取活灯架，不能只显示光晕")
		if not actor.get("lamps") is Dictionary:
			return
		var lights: Dictionary[StringName, Vector2] = {&"lamp_1": Vector2(40, 176)}
		actor.set("lamps", lights)
		var fire := Vector2(216, 80)
		for tick: int in 30:
			actor.step(0.1, Vector2(900, 900), fire)
		if dog:
			assert_gt(actor.position.x, 100.0)
			continue
		assert_gt(actor.position.y, 110.0)
		assert_almost_eq(actor.position.x, 40.0, 1.0)
		assert_eq(actor.windup, 0.0, "围观灯光不向远处火盆隔空挥击")
		lights.clear()
		for tick: int in 20:
			actor.step(0.1, Vector2(900, 900), fire)
		assert_gt(actor.position.x, 65.0, "熄灯后恢复原目标，不永久锁定空灯架")


func test_walls_distance_player_and_heard_noise_take_precedence() -> void:
	var actor := _actor()
	if not actor.get("lamps") is Dictionary:
		assert_true(false, "灯架感知尚未实现")
		return
	var lights: Dictionary[StringName, Vector2] = {&"lamp_1": Vector2(40, 176)}
	actor.set("lamps", lights)
	actor.hear(Vector2(160, 80), 24.0)
	actor.step(0.1, Vector2(900, 900), Vector2(216, 80))
	assert_gt(actor.position.x, 40.0, "已听见的近处声源优先于光源")
	actor.attention = 0.0
	var previous_x := actor.position.x
	for tick: int in 10:
		actor.step(0.1, Vector2(160, 80), Vector2(216, 80))
	assert_gt(actor.position.x, previous_x, "看见玩家时继续追逐玩家")
	actor.position = Vector2(40, 80)
	actor._nav.set_footprint(Rect2i(1, 7, 4, 1), true)
	actor.step(0.1, Vector2(900, 900), Vector2(216, 80))
	assert_gt(actor.position.x, 40.0, "岩墙挡住的灯不会隔墙泄露位置")
	actor._nav.set_footprint(Rect2i(1, 7, 4, 1), false)
	actor.position = Vector2(40, 80)
	lights[&"lamp_1"] = Vector2(40, 400)
	actor.step(0.1, Vector2(900, 900), Vector2(216, 80))
	assert_gt(actor.position.x, 40.0, "远处灯架不能全岛吸怪")
