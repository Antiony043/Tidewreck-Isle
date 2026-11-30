class_name CaveView
extends Node2D

const SURFACES: Texture2D = preload("res://assets/sprites/environment/cave_surfaces.svg")
const ENTRANCES: Texture2D = preload("res://assets/sprites/environment/cave_entrances.svg")
const OUTLINE: Texture2D = preload("res://assets/sprites/environment/cave_outline.tres")
const RESONANCE: AudioStreamWAV = preload("res://assets/audio/cave_resonance.wav")
const TIDAL: AudioStreamWAV = preload("res://assets/audio/cave_tidal.wav")
const DARK := Color(0.13, 0.18, 0.20)
const METRE := WorldGrid.CELL_SIZE
var darkness := CanvasModulate.new()
var outline := PointLight2D.new()
var ambient := AudioStreamPlayer.new()
var _grid: WorldGrid
var _viewer: Node2D
var _space: StringName = &""
var _exit_captions: Dictionary[Label, Vector2] = {}


func initialize(grid: WorldGrid, viewer: Node2D) -> void:
	_grid = grid
	_viewer = viewer
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	darkness.name = "Darkness"
	add_child(darkness)
	outline.name = "NearOutline"
	outline.texture = OUTLINE
	outline.texture_scale = 1.0
	outline.energy = 0.62
	add_child(outline)
	ambient.name = "CaveAmbient"
	ambient.volume_db = -22.0
	if AudioServer.get_bus_index(&"Ambient") < 0:
		AudioServer.bus_count += 1
		var index := AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, &"Ambient")
		AudioServer.set_bus_send(
			index, &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master"
		)
	ambient.bus = &"Ambient"
	add_child(ambient)
	var doors := Node2D.new()
	doors.name = "Entrances"
	doors.z_index = 1
	add_child(doors)
	var tiles := TileSet.new()
	tiles.tile_size = Vector2i(16, 16)
	var atlas := TileSetAtlasSource.new()
	atlas.texture = SURFACES
	atlas.texture_region_size = Vector2i(16, 16)
	for y: int in 2:
		for x: int in 16:
			atlas.create_tile(Vector2i(x, y))
	tiles.add_source(atlas, 0)
	var navigation := NavigationService.new(grid)
	for cave: Dictionary in grid._layout.caves:
		_paint_cave(cave, tiles, navigation)
		for portal: Dictionary in cave.portals:
			_add_entrance(cave, portal, doors)
	sync_view()
	queue_redraw()


func _paint_cave(cave: Dictionary, tiles: TileSet, navigation: NavigationService) -> void:
	var layer := TileMapLayer.new()
	layer.name = cave.id
	layer.tile_set = tiles
	add_child(layer)
	move_child(layer, 0)
	var row := 0 if cave.id == "cave_resonance" else 1
	var bounds: Rect2i = cave.bounds
	for y: int in range(bounds.position.y, bounds.end.y):
		for x: int in range(bounds.position.x, bounds.end.x):
			var cell := Vector2i(x, y)
			var choice := absi((x * 73856093) ^ (y * 19349663))
			var frame := choice % 4
			if _grid.terrain_at(cell) == WorldGrid.Terrain.ROCK:
				frame = 9 if choice % 97 == 0 else 8
				for direction: int in 4:
					var side: Vector2i = [Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP, Vector2i.RIGHT][direction]
					if _grid.is_walkable(cell + side):
						frame = 4 + direction
						break
			layer.set_cell(cell, 0, Vector2i(frame, row))
	var route := navigation.get_path(cave.portals[0].inside_cell, cave.portals[1].inside_cell)
	var marks := Node2D.new()
	marks.name = cave.id + "_Route"
	add_child(marks)
	for index: int in range(3, route.size() - 2, 5):
		var sign := Sprite2D.new()
		sign.texture = SURFACES
		sign.region_enabled = true
		sign.region_rect = Rect2((10 + index % 2) * 16, row * 16, 16, 16)
		sign.position = _grid.cell_to_world(route[index])
		var direction := route[index + 1] - route[index - 1]
		sign.rotation = Vector2(direction).angle() + (PI if index % 2 == 0 else 0.0)
		marks.add_child(sign)
	for floor_area: Rect2i in cave.floors:
		if floor_area.size.x < 8 or floor_area.size.y < 8:
			continue
		var detail := Sprite2D.new()
		detail.texture = SURFACES
		detail.region_enabled = true
		detail.region_rect = Rect2((14 if row == 0 else 13) * 16, row * 16, 16, 16)
		detail.position = _grid.cell_to_world(floor_area.position + Vector2i(1, 1))
		marks.add_child(detail)


func _add_entrance(cave: Dictionary, portal: Dictionary, doors: Node2D) -> void:
	var anchor := _grid._layout.point_of_interest(StringName(portal.surface_anchor))
	var indoors := false
	for room: Dictionary in _grid._layout.interiors:
		indoors = indoors or room.poi == portal.surface_anchor
	for inside: bool in [false, true]:
		var sprite := Sprite2D.new()
		sprite.name = portal.inside_exit if inside else portal.surface_anchor
		sprite.texture = ENTRANCES
		sprite.region_enabled = true
		var frame := 3 if inside else (2 if indoors else (1 if cave.id == "cave_tidal" else 0))
		sprite.region_rect = Rect2(frame * 32, 0, 32, 48)
		sprite.offset.y = -8
		sprite.position = _grid.cell_to_world(portal.inside_cell) if inside else anchor.position
		doors.add_child(sprite)
		if inside:
			var caption := Label.new()
			caption.name = "Destination"
			for entry: Dictionary in _grid._layout.entities:
				if entry.id == portal.inside_exit:
					caption.text = entry.name
			caption.position = Vector2(-84, -46)
			caption.size = Vector2(168, 20)
			caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			caption.add_theme_font_size_override("font_size", 12)
			caption.add_theme_color_override("font_color", Color("c4c7a9"))
			caption.add_theme_color_override("font_outline_color", Color("192a2d"))
			caption.add_theme_constant_override("outline_size", 3)
			var ink := CanvasItemMaterial.new()
			ink.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
			caption.material = ink
			sprite.add_child(caption)
			_exit_captions[caption] = sprite.position


func sync_view() -> void:
	if _viewer == null:
		outline.enabled = false
		darkness.color = Color.WHITE
		return
	outline.position = (_viewer.global_position * 2.0).round() * 0.5
	var space := _grid.space_at(_grid.world_to_cell(_viewer.global_position))
	outline.enabled = space != &"surface"
	darkness.color = DARK if outline.enabled else Color.WHITE
	for caption: Label in _exit_captions:
		var at: Vector2 = _exit_captions[caption]
		caption.visible = (
			outline.enabled
			and _viewer.global_position.distance_to(at) <= 3.0 * METRE
			and _grid.has_line_of_sight(_viewer.global_position, at)
		)
	if space == _space:
		return
	_space = space
	ambient.stop()
	if outline.enabled:
		var stream: AudioStreamWAV = (
			(RESONANCE if space == &"cave_resonance" else TIDAL).duplicate()
		)
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_end = roundi(stream.get_length() * stream.mix_rate)
		ambient.stream = stream
		ambient.play()


func _process(_delta: float) -> void:
	sync_view()


func _draw() -> void:
	if _grid == null:
		return
	for cave: Dictionary in _grid._layout.caves:
		var bounds: Rect2i = cave.bounds.grow(32)
		draw_rect(
			Rect2(Vector2(bounds.position * METRE), Vector2(bounds.size * METRE)), Color("152225")
		)
