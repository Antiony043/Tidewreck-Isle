extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func test_twelve_fixed_interiors_have_real_walls_doors_and_walkable_floors() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	var rooms: Variant = s.island_layout.get("interiors")
	assert_not_null(rooms, "固定室内需要真正的地板、墙与门道")
	if not rooms is Array:
		return
	assert_eq(rooms.size(), 12)
	var required: Array[String] = [
		"林务小屋", "渔具铺", "诊所", "调度屋", "泵房", "监测小屋", "山腰仓", "机房", "维修宿舍", "外洞工具间", "封存库", "冲毁观察站"
	]
	var occupied := {}
	var navigation := NavigationService.new(s.grid)
	for room: Dictionary in rooms:
		assert_true(room.name in required, room.name)
		required.erase(room.name)
		var bounds: Rect2i = room.bounds
		assert_false(room.doors.is_empty(), room.id)
		for y: int in range(bounds.position.y, bounds.end.y):
			for x: int in range(bounds.position.x, bounds.end.x):
				var cell := Vector2i(x, y)
				assert_false(occupied.has(cell), "固定建筑不能互相重叠")
				occupied[cell] = true
				var boundary := (
					x in [bounds.position.x, bounds.end.x - 1]
					or y in [bounds.position.y, bounds.end.y - 1]
				)
				assert_eq(
					s.grid.is_walkable(cell),
					not boundary or cell in room.doors,
					"%s %s" % [room.id, cell]
				)
		var anchor := s.world_state.entities.get_entity(StringName(room.anchor))
		assert_not_null(anchor)
		assert_true(bounds.grow(-1).has_point(s.grid.world_to_cell(anchor.position)))
		assert_false(
			(
				navigation
				. get_path(s.island_layout.spawn_cell, s.grid.world_to_cell(anchor.position))
				. is_empty()
			),
			room.id
		)
		for door: Vector2i in room.doors:
			assert_false(navigation.get_path(s.island_layout.spawn_cell, door).is_empty(), room.id)

	assert_true(required.is_empty(), "GDD的12处室内必须逐项齐全")


func test_fixed_interior_roof_fades_and_provides_actual_storm_shelter() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	var rooms: Variant = s.island_layout.get("interiors")
	assert_not_null(rooms)
	if not rooms is Array or rooms.is_empty():
		return
	var room: Dictionary = rooms[0]
	var inside := s.grid.cell_to_world(room.bounds.position + Vector2i(2, 2))
	var outside := s.grid.cell_to_world(room.bounds.position - Vector2i(2, 2))
	assert_eq(s.buildings.shelter_at(inside, true), &"hut", "固定室内遮风挡雨，与自建木屋同级")
	assert_eq(s.buildings.shelter_at(outside, true), &"")
	var view: Node = s._island.get_node_or_null("FixedInteriors")
	assert_not_null(view)
	if view == null:
		return
	view.update_roofs(inside)
	var roof: CanvasItem = view.get_node(String(room.id) + "/Roof")
	assert_true(roof.modulate.a < 0.5)
	view.update_roofs(outside)
	assert_eq(roof.modulate.a, 1.0)


func _boar_distance(s: GameSession, cell: Vector2i) -> float:
	var at := s.grid.cell_to_world(cell)
	var nearest := INF
	for boar: ForestBoar in s.combat.boars:
		if boar.health > 0.0:
			nearest = minf(nearest, at.distance_to(boar.position))
	return nearest


func test_legacy_camp_on_a_new_wall_keeps_building_stock_player_and_permanent_passage() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)

	var rooms: FixedInteriors = s._island.fixed_interiors
	rooms.clear_geometry()
	s.buildings.rules.navigation._paths = null
	for pair: Array in [[&"wood", 6], [&"rope", 1]]:
		var stack := ItemStack.new()
		stack.instance_id = StringName("legacy_room_" + String(pair[0]))
		stack.definition_id = pair[0]
		stack.quantity = pair[1]
		assert_true(s.supplies.inventory.add(&"pack", stack).ok)
	var origin := Vector2i.ZERO
	var candidates: Array[Vector2i] = []
	for cell: Vector2i in rooms._walls:
		candidates.append(cell)
	candidates.sort_custom(
		func(a: Vector2i, b: Vector2i) -> bool: return _boar_distance(s, a) > _boar_distance(s, b)
	)
	for cell: Vector2i in candidates:
		s.player.position = s.grid.cell_to_world(cell + Vector2i.DOWN * 2)
		if s.start_building(&"b_chest", cell, 0).ok:
			origin = cell
			break
	assert_ne(origin, Vector2i.ZERO, "夹具在旧几何中合法建箱")
	if origin == Vector2i.ZERO:
		return
	# This migration test isolates placement/passage recovery without actors moving over 15 minutes.
	var action := s.supplies.active
	assert_not_null(action)
	if action == null:
		return
	var remaining := s.supplies.locks.remaining(action.action_id)
	assert_true(s.supplies.locks.advance_action(action.action_id, 0.0, remaining).ok)
	var built := s.buildings.finish(action, s.player.position)
	assert_true(built.ok, String(built.code))
	if built.ok:
		s.supplies.active = null
	assert_eq(
		s.buildings.facilities.size(),
		1,
		(
			"message %s health %.1f active %s"
			% [
				s._message.text,
				s.survival_state.health,
				"none" if s.supplies.active == null else String(s.supplies.active.action_type)
			]
		)
	)
	if s.buildings.facilities.is_empty():
		return
	var chest: StringName = s.buildings.facilities.keys()[0]
	s.player.position = s.world_state.entities.get_entity(chest).position
	var expected := s.supplies.inventory.to_snapshot()
	var data: Dictionary = SnapshotCodec.json_copy(SessionRestorer.capture(s))
	data.erase("interiors")
	var loaded_app: Node = autofree(APP.instantiate())
	add_child(loaded_app)
	assert_true(loaded_app.start_game().ok)
	var loaded: GameSession = loaded_app.active_session
	loaded.set_process(false)
	var result := SessionRestorer.restore(loaded, data, 27)
	assert_true(result.ok, String(result.code))
	if not result.ok:
		return
	assert_eq(loaded.buildings.facilities[chest].origin, origin)
	assert_eq(loaded.supplies.inventory.to_snapshot(), expected)
	assert_true(origin in loaded._island.fixed_interiors.passages)
	assert_eq(loaded.player.position, s.player.position)
	var passages := loaded._island.fixed_interiors.passages.duplicate()
	assert_true(loaded_app.save_game("quick").ok)
	assert_true(loaded_app.load_game("quick").ok)
	assert_eq(loaded_app.active_session._island.fixed_interiors.passages, passages)
	assert_eq(loaded_app.active_session.supplies.inventory.to_snapshot(), expected)
	await wait_process_frames(2)


func test_invalid_saved_passages_are_rejected_without_carving_terrain() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	var rooms: FixedInteriors = s._island.fixed_interiors
	var before := s.grid._terrain.duplicate()
	var wall: Vector2i = rooms._walls.keys()[0]
	for bad: Variant in [
		null,
		{},
		{"passages": [[9999, 9999]]},
		{"passages": [[wall.x, wall.y], [wall.x, wall.y]]},
		{"passages": [[wall.x + 0.5, wall.y]]}
	]:
		assert_false(rooms.restore(bad, false, []).ok)
		assert_eq(s.grid._terrain, before)
	assert_false(rooms.restore({"passages": []}, false, [wall]).ok, "新档不能让玩家或设施穿进未保存的墙面")
	assert_eq(s.grid._terrain, before)


func test_fixed_rooms_allow_furniture_keep_routes_and_reject_open_fire() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	var room: Dictionary = s.island_layout.interiors[8]
	var floor_area: Rect2i = room.bounds.grow(-1)
	for kind: StringName in [&"b_chest", &"b_medical_cot"]:
		var definition: BuildingDefinition = s.definitions.get_definition(kind)
		var found := false
		for y: int in range(floor_area.position.y, floor_area.end.y):
			for x: int in range(floor_area.position.x, floor_area.end.x):
				var origin := Vector2i(x, y)
				for facing: int in 4:
					var area := PlacementRules.footprint(definition, origin, facing)
					var entrance := PlacementRules.entrance(area, facing, definition)
					if s.buildings.rules.evaluate(definition, origin, facing, entrance).ok:
						found = true
						break
				if found:
					break
			if found:
				break
		assert_true(found, "固定室内可摆放家具：" + String(kind))
	var fire: BuildingDefinition = s.definitions.get_definition(&"b_firepit")
	assert_eq(
		s.buildings.rules.evaluate(fire, floor_area.position, 0, floor_area.end).code,
		&"indoor_only_furniture"
	)
