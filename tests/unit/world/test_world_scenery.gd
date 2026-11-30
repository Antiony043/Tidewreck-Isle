extends "res://addons/gut/test.gd"

const LAYOUT = preload("res://data/world/island_layout.tres")
const SCENERY = "res://src/world/world_scenery.gd"


func test_scenery_is_static_and_preserves_the_entire_gameplay_grid() -> void:
	assert_true(ResourceLoader.exists(SCENERY), "静态环境表现须有独立实现")
	if not ResourceLoader.exists(SCENERY):
		return
	var grid := WorldGrid.new()
	assert_true(grid.initialize(LAYOUT).ok)
	grid.occupied[Vector2i(248, 413)] = true
	grid.floor_owners[Vector2i(248, 413)] = &"old_camp"
	var before := grid._terrain.duplicate()
	var scenery: RefCounted = load(SCENERY).new()
	var layers: Array[TileMapLayer] = []
	for index: int in 3:
		var layer: TileMapLayer = autofree(TileMapLayer.new())
		add_child(layer)
		layers.append(layer)
	scenery.paint(grid, layers[0], layers[1], layers[2])
	assert_eq(
		layers[0].tile_set.get_source(0).texture.get_size(), Vector2(640, 128), "引擎实际导入尺寸须覆盖40列地表格"
	)
	assert_eq(layers[0].tile_set.get_source(0).get_atlas_grid_size(), Vector2i(40, 8))
	assert_eq(grid._terrain, before, "美术不改地形或任何碰撞")
	assert_true(grid.occupied[Vector2i(248, 413)])
	assert_eq(grid.floor_owners[Vector2i(248, 413)], &"old_camp")
	assert_gt(layers[1].get_used_cells().size(), 100, "全岛按地貌组织静态小景")
	for cell: Vector2i in layers[1].get_used_cells():
		for room: Dictionary in LAYOUT.interiors:
			assert_false(
				Rect2i(cell - Vector2i(2, 2), Vector2i(4, 4)).intersects(room.bounds.grow(1))
			)


func test_eight_biomes_and_representative_route_have_distinct_ground_and_compositions() -> void:
	assert_true(ResourceLoader.exists(SCENERY))
	if not ResourceLoader.exists(SCENERY):
		return
	var scenery: RefCounted = load(SCENERY).new()
	var ground_rows: Dictionary = {}
	for region: String in LAYOUT.region_centers:
		var cell: Vector2i = LAYOUT.region_centers[region]
		var atlas: Vector2i = scenery.ground_cell(cell, WorldGrid.Terrain.GRASS, LAYOUT)
		ground_rows[atlas.y] = true
	assert_eq(ground_rows.size(), 8, "八区使用独立地表材质")
	assert_gte(scenery.ROUTE_COMPOSITIONS.size(), 20, "代表路线有手工组织的小景，不依赖均匀撒点")
