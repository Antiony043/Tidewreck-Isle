extends "res://addons/gut/test.gd"


func _start() -> Node:
	var app: Node = autofree(preload("res://tests/fixtures/isolated_app.gd").instantiate())
	add_child(app)
	var result: OperationResult = app.start_game()
	assert_true(result.ok, String(result.code))
	app.active_session.set_process(false)
	return app


func _points(s: GameSession) -> Array:
	var rows: Variant = s.island_layout.get("points_of_interest")
	assert_not_null(rows, "岛上需要32个真实兴趣点和96只可搜索容器")
	if rows is Array:
		assert_false(rows.is_empty())
	return rows if rows is Array else []


func test_32_sites_and_96_containers_have_unique_ownership_and_walkable_routes() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var points := _points(s)
	if points.is_empty():
		return
	assert_eq(points.size(), 32)
	var boxes := {}
	for entity: WorldEntityState in s.world_state.entities.get_all():
		if entity.kind == &"container":
			boxes[String(entity.instance_id)] = entity
	assert_eq(boxes.size(), 96)
	var seen := {}
	var regions := {}
	var region_boxes := {}
	var nav := NavigationService.new(s.grid)
	for point: Dictionary in points:
		assert_false(seen.has(point.id))
		seen[point.id] = true
		regions[point.region] = regions.get(point.region, 0) + 1
		assert_true(point.containers.size() >= 2 and point.containers.size() <= 6)
		region_boxes[point.region] = region_boxes.get(point.region, 0) + point.containers.size()
		assert_false(
			(
				nav
				. get_path(s.island_layout.spawn_cell, s.grid.world_to_cell(point.position))
				. is_empty()
			),
			point.name
		)
		for id: String in point.containers:
			assert_true(boxes.has(id), id)
			assert_false(seen.has(id), "同一个箱子不能充当多个兴趣点")
			seen[id] = true
			var box: WorldEntityState = boxes[id]
			assert_false(
				(
					nav
					. get_path(s.island_layout.spawn_cell, s.grid.world_to_cell(box.position))
					. is_empty()
				),
				id
			)
	for region: String in s.island_layout.region_centers:
		assert_eq(regions.get(region, 0), 4, region)
		assert_eq(region_boxes.get(region, 0), 12, region)


func test_regular_loot_is_seeded_once_and_reopening_or_loading_does_not_reroll() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var points := _points(s)
	if points.is_empty():
		return
	var first := InventoryService.new(s.definitions)
	var second := InventoryService.new(s.definitions)
	var other := InventoryService.new(s.definitions)
	var factory: Variant = NewGameFactory.new()
	assert_true(factory.stock(first, s.world_state, 23).ok)
	assert_true(factory.stock(second, s.world_state, 23).ok)
	assert_true(factory.stock(other, s.world_state, 91).ok)
	assert_eq(first.to_snapshot(), second.to_snapshot())
	assert_ne(first.to_snapshot(), other.to_snapshot(), "不同种子应有普通补给差异")
	var id := StringName(points[0].containers[1])
	var state := s.supplies.inventory.get_inventory(id)
	assert_false(state.stacks.is_empty(), "新增箱子要有实际补给")
	var item := state.stacks[0]
	assert_true(s.supplies.inventory.transfer(id, &"pack", item.instance_id, 1).ok)
	var expected := s.supplies.inventory.get_inventory(id).to_snapshot()
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	assert_eq(s.supplies.inventory.get_inventory(id).to_snapshot(), expected)
	await wait_process_frames(2)


func test_site_discovery_is_unique_and_inspection_gives_actual_route_information() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var points := _points(s)
	if points.is_empty():
		return
	var point: Dictionary = points[0]
	s.player.position = point.position
	s.expedition.observe(
		s.grid.world_to_cell(point.position), point.position, s.relay_position, s.island_layout
	)
	s.expedition.observe(
		s.grid.world_to_cell(point.position), point.position, s.relay_position, s.island_layout
	)
	assert_eq(s.expedition.get("visited_pois").count(StringName(point.id)), 1)
	assert_true(s.inspect_target(StringName(point.id)).ok)
	assert_eq(s._message.text, point.description)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	assert_eq(app.active_session.expedition.get("visited_pois").count(StringName(point.id)), 1)
	await wait_process_frames(2)


func test_v26_upgrade_adds_only_new_sites_and_preserves_old_boxes_and_world() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var expected_entity_count := s.world_state.entities.get_all().size()
	var old_box := s.world_state.entities.get_entity(&"coast_crate_01")
	old_box.opened = true
	assert_true(s.supplies.inventory.transfer(&"coast_crate_01", &"pack", &"start_match", 1).ok)
	var data: Dictionary = SnapshotCodec.json_copy(SessionRestorer.capture(s))
	data.world.entities = data.world.entities.filter(
		func(row: Dictionary) -> bool:
			return not row.id.begins_with("poi_") and not row.id.begins_with("supply_")
	)
	data.supplies.inventory.inventories = data.supplies.inventory.inventories.filter(
		func(row: Dictionary) -> bool: return not row.container_id.begins_with("supply_")
	)
	data.expedition.erase("pois")
	var before: Dictionary = data.duplicate(true)
	var loaded: GameSession = _start().active_session
	var result := SessionRestorer.restore(loaded, data, 26)
	assert_true(result.ok, String(result.code))
	if not result.ok:
		return
	assert_eq(loaded.world_id, before.world_id)
	assert_eq(loaded.player.position, Vector2(before.position[0], before.position[1]))
	assert_eq(loaded.survival_state.to_snapshot(), s.survival_state.to_snapshot())
	for box: Dictionary in before.supplies.inventory.inventories:
		assert_eq(
			loaded.supplies.inventory.get_inventory(StringName(box.container_id)).to_snapshot(),
			s.supplies.inventory.get_inventory(StringName(box.container_id)).to_snapshot(),
			box.container_id
		)
	assert_true(loaded.world_state.entities.get_entity(&"coast_crate_01").opened)
	assert_true(loaded.supplies.inventory.get_inventory(&"coast_wall_crate_01").stacks.is_empty())
	assert_eq(loaded.world_state.entities.get_all().size(), expected_entity_count)
	for point: Dictionary in loaded.island_layout.points_of_interest:
		for id: String in point.containers:
			assert_not_null(loaded.supplies.inventory.get_inventory(StringName(id)), id)
	var saved := SessionRestorer.capture(loaded)
	assert_true(SessionRestorer.restore(s, SnapshotCodec.json_copy(saved)).ok)
	assert_eq(s.supplies.inventory.to_snapshot(), loaded.supplies.inventory.to_snapshot())
	assert_eq(data, before, "迁移不改写传入的旧档")


func test_current_archive_rejects_missing_site_or_container_instead_of_refilling() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var data: Dictionary = SnapshotCodec.json_copy(SessionRestorer.capture(s))
	data.world.entities = data.world.entities.filter(
		func(row: Dictionary) -> bool: return row.id != "poi_z01_01"
	)
	var loaded: GameSession = _start().active_session
	assert_false(SessionRestorer.restore(loaded, data).ok)
	data = SnapshotCodec.json_copy(SessionRestorer.capture(s))
	data.supplies.inventory.inventories = data.supplies.inventory.inventories.filter(
		func(row: Dictionary) -> bool: return row.container_id != "supply_z01_01_01"
	)
	assert_false(SessionRestorer.restore(loaded, data).ok)


func test_discovery_snapshot_rejects_unknown_duplicate_and_wrong_type_sites() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	for ids: Variant in [["not_a_site"], ["poi_z01_01", "poi_z01_01"], [1], "poi_z01_01"]:
		var data := s.expedition.to_snapshot()
		data.pois = ids
		assert_false(ExpeditionLog.new().restore(data, s.island_layout).ok)
	var legacy := s.expedition.to_snapshot()
	legacy.erase("pois")
	var logbook := ExpeditionLog.new()
	assert_true(logbook.restore(legacy, s.island_layout).ok)
	assert_true(logbook.visited_pois.is_empty())


func test_sites_and_container_roles_have_actual_distinct_render_frames() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	for point: Dictionary in s.island_layout.points_of_interest:
		var sprite := s._island.get_node("Objects/" + point.id) as Sprite2D
		assert_not_null(sprite)
		var indoor := s.island_layout.interiors.any(
			func(room: Dictionary) -> bool: return room.poi == point.id
		)
		if point.id in ["poi_z01_01", "poi_z01_02"]:
			assert_eq(
				sprite.texture.resource_path, "res://assets/sprites/environment/coast_wrecks.svg"
			)
			assert_eq(sprite.region_rect, Rect2(0 if point.id == "poi_z01_01" else 128, 0, 128, 96))
			assert_eq(sprite.texture.get_width(), 256)
		elif indoor:
			assert_false(sprite.visible)
			assert_eq(sprite.region_rect, Rect2(point.style * 64, 0, 64, 64))
			assert_eq(sprite.texture.get_width(), 2048)
		else:
			assert_eq(sprite.region_rect, Rect2(point.style * 64, 0, 64, 64))
			assert_eq(sprite.texture.get_width(), 2048)
	for index: int in range(1, 4):
		var sprite := s._island.get_node("Objects/supply_z01_01_0%d" % index) as Sprite2D
		assert_eq(sprite.region_rect, Rect2((index - 1) * 16, 0, 16, 24))
