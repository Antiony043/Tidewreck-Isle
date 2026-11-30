extends "res://addons/gut/test.gd"

const LAYOUT: IslandLayout = preload("res://data/world/island_layout.tres")
const ISLAND := preload("res://scenes/world/island.tscn")


func _world() -> Dictionary:
	var grid := WorldGrid.new()
	assert_true(grid.initialize(LAYOUT).ok)
	var state := WorldState.new()
	assert_true(NewGameFactory.create_entities(state, grid, LAYOUT).ok)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(640, 360)
	add_child(autofree(viewport))
	var viewer := Node2D.new()
	viewer.position = grid.cell_to_world(LAYOUT.spawn_cell)
	viewport.add_child(viewer)
	var view: WorldView = ISLAND.instantiate()
	viewport.add_child(view)
	view.initialize(grid, state, viewer)
	return {"grid": grid, "view": view, "viewer": viewer, "viewport": viewport}


func test_caves_have_their_own_terrain_without_outdoor_grass_or_coast_cover() -> void:
	var world := _world()
	var terrain: TileMapLayer = world.view.get_node("Terrain")
	var cover: TileMapLayer = world.view.get_node("Cover")
	for cave: Dictionary in LAYOUT.caves:
		for portal: Dictionary in cave.portals:
			assert_eq(terrain.get_cell_source_id(portal.inside_cell), -1, "不能把洞道画成原地表路径")
		for cell: Vector2i in cover.get_used_cells():
			assert_false(cave.bounds.has_point(cell), "地表植被/浪线不能进入洞域")
	assert_not_null(world.view.get_node_or_null("CaveView"), "必须有实际洞景与照明节点")


func test_all_four_surface_entrances_and_four_inside_exits_are_visible_objects() -> void:
	var world := _world()
	var caves: Node2D = world.view.get_node_or_null("CaveView")
	assert_not_null(caves)
	if caves == null:
		return
	for cave: Dictionary in LAYOUT.caves:
		for portal: Dictionary in cave.portals:
			var surface := caves.get_node_or_null("Entrances/" + portal.surface_anchor) as Sprite2D
			var inside := caves.get_node_or_null("Entrances/" + portal.inside_exit) as Sprite2D
			assert_not_null(surface, "地表建筑内也需要真正的舱口")
			assert_not_null(inside, "洞内出口需要可辨认的构件")
			if surface != null and inside != null:
				assert_true(surface.visible and inside.visible)
				assert_eq(
					surface.global_position,
					LAYOUT.point_of_interest(StringName(portal.surface_anchor)).position
				)
				assert_eq(inside.global_position, world.grid.cell_to_world(portal.inside_cell))


func test_darkness_is_inside_the_world_canvas_and_near_outline_does_not_change_rules() -> void:
	var world := _world()
	var caves: CaveView = world.view.cave_view
	var terrain: PackedByteArray = world.grid._terrain.duplicate()
	assert_eq(caves.darkness.get_viewport(), world.viewport)
	assert_eq(caves.darkness.color, Color.WHITE, "地表色调继续由既有显示层负责")
	assert_false(caves.outline.enabled)
	world.viewer.position = world.grid.cell_to_world(Vector2i(24, 64))
	caves.sync_view()
	assert_eq(caves.darkness.color, CaveView.DARK, "洞内恒暗作用于真实2D画布")
	assert_true(caves.outline.enabled)
	assert_eq(caves.outline.position, world.viewer.position)
	var exit_caption := caves.get_node("Entrances/cave_resonance_quarry_exit/Destination") as Label
	assert_true(exit_caption.visible)
	assert_not_null(exit_caption.material, "近身出口文字要在无灯时仍能读清")
	world.viewer.position = world.grid.cell_to_world(Vector2i(49, 46))
	caves.sync_view()
	assert_false(exit_caption.visible, "出口文字不能在远处穿岩壁显示")
	assert_eq(caves.outline.texture.get_size() * caves.outline.texture_scale, Vector2(96, 96))
	assert_true(caves.ambient.playing)
	assert_eq((caves.ambient.stream as AudioStreamWAV).loop_mode, AudioStreamWAV.LOOP_FORWARD)
	assert_gt(caves.get_node("cave_resonance_Route").get_child_count(), 10)
	for cave: Dictionary in LAYOUT.caves:
		var layer := caves.get_node(String(cave.id)) as TileMapLayer
		assert_eq(layer.get_used_cells().size(), cave.bounds.size.x * cave.bounds.size.y)
		assert_eq(layer.tile_set.get_source(0).texture, CaveView.SURFACES)
	world.viewer.position = world.grid.cell_to_world(LAYOUT.spawn_cell)
	caves.sync_view()
	assert_eq(caves.darkness.color, Color.WHITE)
	assert_false(caves.outline.enabled)
	assert_false(caves.ambient.playing)
	assert_eq(world.grid._terrain, terrain, "画景和近身轮廓都不改规则地形")
