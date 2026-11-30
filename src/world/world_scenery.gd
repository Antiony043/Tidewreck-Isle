class_name WorldScenery
extends RefCounted

## Static presentation only: no world state, collision, interactables or timers.
const GROUND = preload("res://assets/sprites/environment/ground_surfaces.svg")
const DETAILS = preload("res://assets/sprites/environment/ground_details.svg")
const REGIONS: Array[String] = ["潮白湾", "棕榈林", "旧渔村", "芦苇湿地", "赤石山脊", "岬灯中继站", "废采石场", "黑潮入海口"]
const BIOME_DETAILS: Array[Vector2i] = [
	Vector2i(0, 1),
	Vector2i(2, 3),
	Vector2i(11, 12),
	Vector2i(9, 10),
	Vector2i(4, 13),
	Vector2i(4, 11),
	Vector2i(4, 13),
	Vector2i(0, 9)
]
## Static route edges and shared approaches of the 32 existing sites; layout-cell coordinates.
const ROUTE_COMPOSITIONS: Array[Vector3i] = [
	Vector3i(247, 418, 0),
	Vector3i(250, 421, 8),
	Vector3i(266, 421, 0),
	Vector3i(246, 413, 7),
	Vector3i(268, 410, 5),
	Vector3i(250, 402, 1),
	Vector3i(260, 405, 1),
	Vector3i(244, 405, 3),
	Vector3i(260, 398, 4),
	Vector3i(238, 397, 5),
	Vector3i(247, 390, 2),
	Vector3i(236, 391, 6),
	Vector3i(238, 381, 2),
	Vector3i(227, 378, 5),
	Vector3i(228, 368, 3),
	Vector3i(218, 373, 2),
	Vector3i(213, 363, 5),
	Vector3i(220, 355, 2),
	Vector3i(208, 351, 3),
	Vector3i(211, 345, 6),
	Vector3i(201, 339, 5),
	Vector3i(194, 339, 2),
	Vector3i(187, 334, 2),
	Vector3i(198, 323, 4),
	Vector3i(243, 419, 0),
	Vector3i(265, 416, 8),
	Vector3i(254, 396, 6),
	# 潮白湾 · 搁浅船首：船首外侧残肋与海漂。
	Vector3i(242, 399, 7),
	# 潮白湾 · 救生滩：救生滩陆侧盐生草。
	Vector3i(263, 409, 1),
	# 潮白湾 · 破堤水洼：堤外浅洼与破绳。
	Vector3i(272, 413, 10),
	Vector3i(277, 415, 8),
	# 潮白湾 · 南岸漂流带：南岸漂积边线。
	Vector3i(285, 415, 8),
	Vector3i(280, 411, 1),
	# 棕榈林 · 淡水溪：溪侧蕨丛。
	Vector3i(179, 331, 2),
	# 棕榈林 · 林务小屋：屋外枯木。
	Vector3i(176, 320, 5),
	# 棕榈林 · 倒木坡：倒木坡侧翼。
	Vector3i(177, 314, 5),
	Vector3i(176, 324, 2),
	Vector3i(188, 311, 6),
	# 棕榈林 · 旧炭场：炭场外圈遗迹。
	Vector3i(211, 330, 11),
	Vector3i(212, 337, 4),
	Vector3i(196, 344, 5),
	# 旧渔村 · 渔具铺：渔具铺外旧铺面。
	Vector3i(350, 335, 11),
	Vector3i(351, 342, 12),
	Vector3i(357, 330, 8),
	# 旧渔村 · 诊所：诊所陆侧碎铺面。
	Vector3i(352, 349, 11),
	Vector3i(359, 356, 3),
	Vector3i(348, 346, 4),
	# 旧渔村 · 调度屋 / 东码头共用的陆侧进路：旧铺面和锈片。
	Vector3i(362, 331, 12),
	Vector3i(369, 332, 11),
	# 芦苇湿地 · 泵房：泵房陆侧泥洼。
	Vector3i(131, 227, 10),
	Vector3i(132, 235, 9),
	# 芦苇湿地 · 芦苇栈道：栈道两侧芦苇。
	Vector3i(105, 235, 9),
	Vector3i(127, 239, 9),
	Vector3i(121, 245, 10),
	# 芦苇湿地 · 监测小屋：监测屋外湿地边缘。
	Vector3i(111, 215, 9),
	Vector3i(122, 216, 10),
	Vector3i(126, 223, 6),
	# 芦苇湿地 · 淤泥渡口：渡口泥迹与枯枝。
	Vector3i(105, 239, 6),
	Vector3i(105, 247, 9),
	Vector3i(121, 249, 0),
	# 赤石山脊 · 崩落公路：断路两翼碎岩。
	Vector3i(251, 233, 13),
	Vector3i(266, 239, 4),
	Vector3i(253, 244, 11),
	# 赤石山脊 · 石脊眺台：眺台外沿页岩。
	Vector3i(272, 207, 13),
	Vector3i(284, 210, 4),
	Vector3i(288, 220, 13),
	# 赤石山脊 · 巡线营：巡线营路肩旧痕。
	Vector3i(277, 200, 11),
	Vector3i(293, 201, 13),
	Vector3i(287, 188, 4),
	# 赤石山脊 · 山腰仓：仓外碎岩与锈片。
	Vector3i(264, 221, 4),
	Vector3i(286, 227, 12),
	Vector3i(286, 214, 13),
	# 岬灯中继站 · 中继塔：塔台外围维护铺面。
	Vector3i(343, 110, 11),
	# 岬灯中继站 · 机房：机房陆侧残铺面。
	Vector3i(354, 125, 11),
	Vector3i(346, 127, 12),
	# 岬灯中继站 · 维修宿舍：宿舍外维修痕迹。
	Vector3i(334, 121, 11),
	Vector3i(335, 115, 12),
	Vector3i(350, 128, 3),
	# 岬灯中继站 · 北坡缆道：缆道下坡锈片。
	Vector3i(330, 101, 12),
	Vector3i(333, 111, 11),
	# 废采石场 · 采石坑 / 封存库共用外圈：废石、残铺面，坑口留空。
	Vector3i(162, 121, 11),
	Vector3i(174, 134, 4),
	Vector3i(169, 114, 13),
	# 废采石场 · 外洞工具间：工具间外旧料。
	Vector3i(154, 145, 12),
	Vector3i(165, 143, 4),
	# 废采石场 · 共振洞道：岩口两翼页岩。
	Vector3i(165, 115, 13),
	Vector3i(177, 115, 4),
	Vector3i(179, 126, 13),
	# 黑潮入海口 · 冲毁观察站：观察站冲刷遗留。
	Vector3i(399, 223, 12),
	Vector3i(399, 229, 0),
	Vector3i(404, 219, 9),
	# 黑潮入海口 · 搁浅浮台：浮台陆侧漂积。
	Vector3i(395, 227, 0),
	Vector3i(403, 240, 8),
	# 黑潮入海口 · 接应海湾：接应滩外侧盐草漂枝。
	Vector3i(401, 246, 1),
	Vector3i(396, 252, 0),
	# 黑潮入海口 · 潮声洞道：后坡岩口漂积与芦苇。
	Vector3i(397, 244, 0),
	Vector3i(407, 260, 9),
]

var route_stamps := 0
var _reserved: Dictionary[Vector2i, bool] = {}
var _biome_noise := FastNoiseLite.new()


func _init() -> void:
	_biome_noise.seed = 374
	_biome_noise.frequency = 0.07


func paint(
	grid: WorldGrid, terrain: TileMapLayer, cover: TileMapLayer, blocking: TileMapLayer
) -> void:
	var ground := _tiles(GROUND, Vector2i(16, 16), Vector2i(40, 8))
	for layer: TileMapLayer in [terrain, blocking]:
		layer.tile_set = ground
	cover.tile_set = _tiles(DETAILS, Vector2i(64, 64), Vector2i(16, 1))
	_reserve_anchors(grid._layout)
	for y: int in grid.map_size.y:
		for x: int in grid.map_size.x:
			var cell := Vector2i(x, y)
			var kind := grid.terrain_at(cell)
			if kind == WorldGrid.Terrain.DEEP_WATER or grid.space_at(cell) != &"surface":
				continue
			var coords := ground_cell(cell, kind, grid._layout)
			if kind == WorldGrid.Terrain.SAND:
				coords.x = kind * 4 + _hash(cell) % 2
				for direction: Vector2i in [
					Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT
				]:
					if grid.terrain_at(cell + direction) <= WorldGrid.Terrain.SHALLOW_WATER:
						coords.x = kind * 4 + 3
						break
					if grid.terrain_at(cell + direction * 2) <= WorldGrid.Terrain.SHALLOW_WATER:
						coords.x = kind * 4 + 2
			if kind == WorldGrid.Terrain.PATH:
				var mask := 0
				for direction: int in 4:
					var adjacent: Vector2i = [
						Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT
					][direction]
					if grid.terrain_at(cell + adjacent) == kind:
						mask |= 1 << direction
				coords.x = 24 + mask
			if kind == WorldGrid.Terrain.ROCK:
				terrain.set_cell(cell, 0, ground_cell(cell, WorldGrid.Terrain.GRASS, grid._layout))
				blocking.set_cell(cell, 0, coords)
			else:
				terrain.set_cell(cell, 0, coords)
			if kind == WorldGrid.Terrain.SHALLOW_WATER:
				_shore_foam(cell, grid, cover)
	# Coarse ecological patches: several details around a hub, with wide clear gaps.
	for y: int in range(12, grid.map_size.y, 20):
		for x: int in range(12, grid.map_size.x, 20):
			var hub := Vector2i(x, y)
			var choice := _hash(hub)
			hub += Vector2i(choice % 11 - 5, (choice / 13) % 11 - 5)
			var biome := maxi(0, REGIONS.find(grid._layout.region_at(hub)))
			var frames := BIOME_DETAILS[biome]
			for offset: Vector2i in [
				Vector2i(-3, 0), Vector2i(2, 2), Vector2i(0, -4), Vector2i(5, -2)
			]:
				_stamp(hub + offset, frames.x if _hash(hub + offset) % 3 else frames.y, grid, cover)
	for pocket: Vector3i in [
		Vector3i(245, 417, 1),
		Vector3i(270, 416, 1),
		Vector3i(244, 404, 1),
		Vector3i(262, 399, 1),
		Vector3i(237, 394, 3),
		Vector3i(232, 384, 2),
		Vector3i(223, 376, 3),
		Vector3i(217, 364, 2),
		Vector3i(208, 352, 3),
		Vector3i(202, 342, 2),
		Vector3i(193, 336, 2),
		Vector3i(196, 323, 3)
	]:
		for offset: Vector2i in [
			Vector2i(-4, 0),
			Vector2i(-2, -3),
			Vector2i(1, -4),
			Vector2i(4, -2),
			Vector2i(3, 2),
			Vector2i(0, 3),
			Vector2i(-3, 2)
		]:
			_stamp(Vector2i(pocket.x, pocket.y) + offset, pocket.z, grid, cover)
	for composition: Vector3i in ROUTE_COMPOSITIONS:
		if _stamp(Vector2i(composition.x, composition.y), composition.z, grid, cover):
			route_stamps += 1


func ground_cell(cell: Vector2i, kind: int, layout: IslandLayout) -> Vector2i:
	var visual_cell := (
		cell
		+ Vector2i(
			(
				Vector2(
					_biome_noise.get_noise_2d(cell.x, cell.y),
					_biome_noise.get_noise_2d(cell.x + 151, cell.y + 43)
				)
				* 10.0
			)
		)
	)
	var biome := maxi(0, REGIONS.find(layout.region_at(visual_cell)))
	return Vector2i(kind * 4 + _hash(cell) % 4, biome)


func _stamp(cell: Vector2i, frame: int, grid: WorldGrid, cover: TileMapLayer) -> bool:
	for y: int in range(cell.y - 2, cell.y + 2):
		for x: int in range(cell.x - 2, cell.x + 2):
			var at := Vector2i(x, y)
			if (
				_reserved.has(at)
				or grid.terrain_at(at) not in [WorldGrid.Terrain.GRASS, WorldGrid.Terrain.SAND]
			):
				return false
	cover.set_cell(cell, 0, Vector2i(frame, 0))
	return true


func _shore_foam(cell: Vector2i, grid: WorldGrid, cover: TileMapLayer) -> void:
	if (cell.x + cell.y) % 4 != 0 or _reserved.has(cell):
		return
	for y: int in range(cell.y - 2, cell.y + 2):
		for x: int in range(cell.x - 2, cell.x + 2):
			if _reserved.has(Vector2i(x, y)):
				return
	for direction: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		if grid.terrain_at(cell + direction) == WorldGrid.Terrain.SAND:
			cover.set_cell(cell, 0, Vector2i(14 if direction.x == 0 else 15, 0))
			return


func _reserve_anchors(layout: IslandLayout) -> void:
	for entity: Dictionary in layout.entities:
		var cell := Vector2i(Vector2(entity.position) / WorldGrid.CELL_SIZE)
		_reserve(Rect2i(cell - Vector2i(2, 2), Vector2i(5, 5)))
	for room: Dictionary in layout.interiors:
		_reserve(room.bounds.grow(2))


func _reserve(area: Rect2i) -> void:
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			_reserved[Vector2i(x, y)] = true


func _tiles(texture: Texture2D, region: Vector2i, count: Vector2i) -> TileSet:
	var tiles := TileSet.new()
	tiles.tile_size = Vector2i(16, 16)
	var atlas := TileSetAtlasSource.new()
	atlas.texture = texture
	atlas.texture_region_size = region
	for y: int in count.y:
		for x: int in count.x:
			atlas.create_tile(Vector2i(x, y))
	tiles.add_source(atlas, 0)
	return tiles


func _hash(cell: Vector2i) -> int:
	return absi((cell.x * 73856093) ^ (cell.y * 19349663))
