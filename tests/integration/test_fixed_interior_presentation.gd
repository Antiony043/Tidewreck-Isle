extends "res://addons/gut/test.gd"

const LAYOUT: IslandLayout = preload("res://data/world/island_layout.tres")


func _view() -> FixedInteriors:
	var grid := WorldGrid.new()
	assert_true(grid.initialize(LAYOUT).ok)
	var view := FixedInteriors.new()
	add_child(autofree(view))
	view.initialize(grid, LAYOUT)
	return view


func test_all_twelve_rooms_have_full_size_floor_structure_and_distinct_roof_art() -> void:
	var view := _view()
	var roofs: Array[Texture2D] = []
	for room: Dictionary in LAYOUT.interiors:
		var building := view.get_node(String(room.id))
		assert_not_null(building.get_node_or_null("Shadow"), "建筑体块需要落地投影")
		var floor_art := building.get_node_or_null("Floor") as Sprite2D
		assert_not_null(floor_art, "%s需要完整地板素材" % room.name)
		if floor_art == null:
			continue
		var structure := building.get_node_or_null("Structure") as Polygon2D
		var roof := building.get_node_or_null("Roof/Art") as Polygon2D
		assert_not_null(structure)
		assert_not_null(roof)
		if structure == null or roof == null:
			continue
		var size := Vector2(room.bounds.size * 16)
		assert_eq(floor_art.texture.get_size(), size)
		assert_eq(structure.texture.get_size(), size)
		assert_eq(roof.texture.get_size(), size)
		assert_false(roof.texture in roofs, "各建筑用途拥有各自屋顶资源")
		roofs.append(roof.texture)
		var wall_pixels := structure.texture.get_image()
		var roof_pixels := roof.texture.get_image()
		var face_x := 8
		for x: int in range(1, room.bounds.size.x - 1):
			var wall := Vector2i(room.bounds.position.x + x, room.bounds.end.y - 1)
			if wall not in room.doors:
				face_x = x * 16 + 8
				break
		assert_eq(roof_pixels.get_pixel(face_x, int(size.y) - 8).a, 1.0, "屋外遮挡层要包含可见外墙，不能只有平板屋顶")
		for door: Vector2i in room.doors:
			var point: Vector2i = (door - room.bounds.position) * 16 + Vector2i(8, 8)
			assert_eq(wall_pixels.get_pixelv(point).a, 0.0, "外墙不能画回真实门道")
			assert_eq(roof_pixels.get_pixelv(point).a, 0.0, "门口必须在屋外可见")


func test_cutaway_starts_at_real_door_and_restores_on_exit_without_changing_rules() -> void:
	var view := _view()
	var room: Dictionary = LAYOUT.interiors[0]
	var terrain := view._grid._terrain.duplicate()
	var cover := view._grid.fixed_floor_cover.duplicate()
	var door: Vector2i = room.doors[0]
	var roof: Node2D = view.get_node(String(room.id) + "/Roof")
	view.update_roofs(view._grid.cell_to_world(door + Vector2i.RIGHT))
	assert_eq(roof.modulate.a, 1.0, "尚在墙外时完整显示建筑")
	view.update_roofs(view._grid.cell_to_world(door))
	assert_gt(roof.modulate.a, 0.1, "入门切换应保留短暂过渡，不能整块瞬间闪掉")
	assert_lt(roof.modulate.a, 0.5)
	await wait_seconds(0.2)
	assert_lt(roof.modulate.a, 0.1, "踏入真实门道后看清室内")
	view.update_roofs(view._grid.cell_to_world(door + Vector2i.RIGHT))
	assert_eq(roof.modulate.a, 1.0)
	assert_eq(view._grid._terrain, terrain)
	assert_eq(view._grid.fixed_floor_cover, cover)


func test_legacy_passage_removes_painted_wall_and_roof_without_replacing_geometry() -> void:
	var view := _view()
	var room: Dictionary = LAYOUT.interiors[0]
	var wall: Vector2i = room.bounds.position + Vector2i(0, 2)
	view.install([wall])
	assert_true(view._grid.is_walkable(wall))
	var structure := view.get_node_or_null(String(room.id) + "/Structure") as Polygon2D
	var roof := view.get_node_or_null(String(room.id) + "/Roof/Art") as Polygon2D
	assert_not_null(structure)
	assert_not_null(roof)
	if structure == null or roof == null:
		return
	var point := Vector2((wall - room.bounds.position) * 16 + Vector2i(8, 8))
	assert_false(Geometry2D.is_point_in_polygon(point, structure.polygon))
	assert_false(Geometry2D.is_point_in_polygon(point, roof.polygon))
	assert_eq(view.to_snapshot(), {"passages": [[wall.x, wall.y]]})
