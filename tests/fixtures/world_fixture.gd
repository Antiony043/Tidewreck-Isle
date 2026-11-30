extends RefCounted


static func layout() -> IslandLayout:
	var result := IslandLayout.new()
	result.map_size = Vector2i(24, 20)
	result.spawn_cell = Vector2i(6, 10)
	result.land_polygon = PackedVector2Array(
		[Vector2(2, 2), Vector2(22, 2), Vector2(22, 18), Vector2(2, 18)]
	)
	result.shallow_polygon = PackedVector2Array(
		[Vector2(1, 1), Vector2(23, 1), Vector2(23, 19), Vector2(1, 19)]
	)
	result.walls = [Rect2i(8, 8, 1, 6)]
	result.entities = [
		{"id": "crate_01", "position": Vector2(120, 168), "kind": "container", "name": "漂流箱"},
		{"id": "wood_01", "position": Vector2(104, 152), "kind": "gather", "name": "枯木"},
		{"id": "hidden_01", "position": Vector2(146, 168), "kind": "container", "name": "墙后箱子"},
		{"id": "far_01", "position": Vector2(200, 168), "kind": "gather", "name": "远处物资"}
	]
	return result
