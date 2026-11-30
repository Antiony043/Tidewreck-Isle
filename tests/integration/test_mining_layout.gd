extends "res://addons/gut/test.gd"

const LAYOUT: IslandLayout = preload("res://data/world/island_layout.tres")
const LOADOUT: NewGameLoadout = preload("res://data/new_game.tres")


func test_twelve_ore_sites_are_reachable_land_off_paths_in_their_regions() -> void:
	var grid := WorldGrid.new()
	assert_true(grid.initialize(LAYOUT).ok)
	var navigation := NavigationService.new(grid)
	for entity: Dictionary in LAYOUT.entities:
		if entity.kind == "tree":
			navigation.set_footprint(
				Rect2i(grid.world_to_cell(entity.position), Vector2i.ONE), true
			)
	var found := 0
	for prefix: String in ["ridge", "quarry"]:
		for index: int in range(1, 7):
			var id := "%s_ore_%02d" % [prefix, index]
			var matches := LAYOUT.entities.filter(func(e: Dictionary) -> bool: return e.id == id)
			assert_eq(matches.size(), 1, id)
			if matches.size() != 1:
				continue
			found += 1
			var entity: Dictionary = matches[0]
			var cell := grid.world_to_cell(entity.position)
			assert_eq(entity.kind, "gather")
			assert_eq(entity.position, grid.cell_to_world(cell), id + " uses tile center")
			assert_true(grid.is_walkable(cell), id + " is reachable land")
			assert_true(grid.terrain_at(cell) in [WorldGrid.Terrain.GRASS, WorldGrid.Terrain.SAND])
			assert_eq(LAYOUT.region_at(cell), "赤石山脊" if prefix == "ridge" else "废采石场")
			var occupied := LAYOUT.entities.filter(
				func(e: Dictionary) -> bool: return grid.world_to_cell(e.position) == cell
			)
			assert_eq(occupied.size(), 1, id + " does not overlap another site")
			var path := navigation.get_path(LAYOUT.spawn_cell, cell)
			assert_false(path.is_empty(), id + " has a route from spawn around trunks")
			if not path.is_empty():
				assert_eq(path.back(), cell)
			var source: Dictionary = LOADOUT.gather_points.get(id, {})
			var expected_item := "sulfur_ore" if id in ["ridge_ore_05", "ridge_ore_06"] else "ore"
			assert_eq(source.get("item"), expected_item)
			assert_eq(source.get("quantity"), 3)
			assert_eq(source.get("regrow_minutes"), 5760)
			assert_eq(source.get("required_tool"), "pickaxe")
			assert_eq(source.get("action_minutes"), 4.0)
	assert_eq(found, 12)
	var ore_sources := LOADOUT.gather_points.values().filter(
		func(source: Dictionary) -> bool: return source.get("item") in ["ore", "sulfur_ore"]
	)
	assert_eq(ore_sources.size(), 12, "exactly twelve renewable ore sources")
	assert_eq(
		(
			ore_sources
			. filter(func(source: Dictionary) -> bool: return source.get("item") == "sulfur_ore")
			. size()
		),
		2,
		"ridge outcrops 5-6 are sulfur"
	)


func test_ore_sprite_changes_to_depleted_frame_and_returns_when_regrown() -> void:
	var entries := LAYOUT.entities.filter(
		func(e: Dictionary) -> bool: return e.id == "ridge_ore_01"
	)
	assert_eq(entries.size(), 1)
	if entries.is_empty():
		return
	var state := WorldState.new()
	var ore := WorldEntityState.new()
	ore.instance_id = &"ridge_ore_01"
	ore.kind = &"gather"
	ore.position = entries[0].position
	ore.display_name = "赤石山脊 · 露出矿脉"
	assert_true(state.entities.register(ore).ok)
	var grid := WorldGrid.new()
	assert_true(grid.initialize(LAYOUT).ok)
	var view: WorldView = autofree(preload("res://scenes/world/island.tscn").instantiate())
	add_child(view)
	view.initialize(grid, state)
	var sprite: Sprite2D = view.get_node("Objects/ridge_ore_01")
	assert_eq(sprite.texture.resource_path, "res://assets/sprites/tiles/ore_vein.svg")
	assert_eq(sprite.hframes, 2)
	assert_eq(sprite.frame, 0)
	state.mark_harvested(ore, 480.0, 5760.0)
	assert_eq(sprite.frame, 1)
	state.regrow_due(6240.0)
	assert_eq(sprite.frame, 0)
	await get_tree().process_frame
