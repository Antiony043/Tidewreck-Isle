class_name IslandChart
extends Control

signal selection_changed(details: Dictionary)
signal view_changed

const INK := Color("334839")
const CLUE := Color("ad6d2d")
const PAPER := Color("d8cdb0")
const SEA := Color("799c9e")
const TERRAIN_COLORS := [
	SEA, Color("9bb7b4"), Color("cdbd91"), Color("93a17a"), Color("b28c60"), Color("7f8270")
]
var show_food := false
var logbook: ExpeditionLog
var grid: WorldGrid
var surveyed_tiles: Dictionary[Vector2i, ImageTexture] = {}
var layout: IslandLayout
var player_cell: Vector2i
var camps: Array[Vector2i] = []
var waters: Array[Vector2i] = []
var ground_marker_provider: Callable
var map_minutes := 0.0
var zoom := 1.0
var shift := Vector2.ZERO
var view_center := Vector2(256, 237)
var _span := Vector2(64, 64)
var _view_log: ExpeditionLog
var _view_space: StringName = &""
var _selected_id: StringName = &""
var _dragging := false
var _press_at := Vector2.ZERO


func _ready() -> void:
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_default_cursor_shape = Control.CURSOR_DRAG
	resized.connect(queue_redraw)


func open_view() -> void:
	if (
		_view_log != logbook
		or _view_space != layout.space_at(player_cell)
		or not Rect2(Vector2.ZERO, size).grow(-24).has_point(_screen(player_cell))
	):
		_view_log = logbook
		_view_space = layout.space_at(player_cell)
		_selected_id = &""
		focus_player()
	queue_redraw()


func focus_player() -> void:
	view_center = player_cell
	if not layout.cave_at(player_cell).is_empty():
		_span = Vector2(24, 20)
		zoom = 1.0
		shift = Vector2.ZERO
		queue_redraw()
		view_changed.emit()
		return
	var nearby := Rect2(Vector2(player_cell) - Vector2(16, 16), Vector2(32, 32))
	for block: Vector2i in logbook.explored:
		var middle := Vector2(block * 16) + Vector2(8, 8)
		if middle.distance_to(player_cell) <= 40.0:
			nearby = nearby.merge(Rect2(Vector2(block * 16), Vector2(16, 16)))
	_span = nearby.size.max(Vector2(32, 32))
	zoom = 1.0
	shift = Vector2.ZERO
	queue_redraw()
	view_changed.emit()


func fit_explored() -> void:
	var bounds := Rect2(Vector2(player_cell), Vector2.ONE)
	var cave := layout.cave_at(player_cell)
	if not cave.is_empty():
		for cell: Vector2i in logbook.cave_explored.get(StringName(cave.id), {}):
			bounds = bounds.merge(Rect2(Vector2(cell + cave.bounds.position), Vector2.ONE))
	else:
		for block: Vector2i in logbook.explored:
			bounds = bounds.merge(Rect2(Vector2(block * 16), Vector2(16, 16)))
	bounds = bounds.grow(8.0)
	view_center = bounds.get_center()
	_span = bounds.size.max(Vector2(32, 32))
	zoom = 1.0
	shift = Vector2.ZERO
	queue_redraw()
	view_changed.emit()


func fit_chart() -> void:
	var cave := layout.cave_at(player_cell)
	if not cave.is_empty():
		view_center = Vector2(cave.bounds.get_center())
		_span = Vector2(cave.bounds.size) + Vector2(4, 4)
		zoom = 1.0
		shift = Vector2.ZERO
		queue_redraw()
		view_changed.emit()
		return
	if &"note_z01_b" not in logbook.read_notes:
		return
	var bounds := Rect2(layout.land_polygon[0], Vector2.ONE)
	for point: Vector2 in layout.land_polygon:
		bounds = bounds.expand(point)
	view_center = bounds.get_center()
	_span = bounds.grow(16).size
	zoom = 1.0
	shift = Vector2.ZERO
	queue_redraw()
	view_changed.emit()


func _scale() -> float:
	return maxf(0.01, minf(size.x / _span.x, size.y / _span.y) * 0.86 * zoom)


func _screen(cell: Vector2) -> Vector2:
	return size * 0.5 + shift + (cell - view_center) * _scale()


func cell_at(point: Vector2) -> Vector2:
	return view_center + (point - size * 0.5 - shift) / _scale()


func zoom_at(factor: float, point: Vector2) -> void:
	var before := cell_at(point)
	zoom = clampf(zoom * factor, 0.15, 8.0)
	shift = point - size * 0.5 - (before - view_center) * _scale()
	queue_redraw()
	view_changed.emit()


func _gui_input(event: InputEvent) -> void:
	if logbook == null or layout == null:
		return
	if event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_dragging = _dragging or event.position.distance_to(_press_at) > 4.0
			shift += event.relative
			queue_redraw()
		else:
			var nearest := _marker_at(event.position)
			tooltip_text = nearest.get("description", "")
		accept_event()
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press_at = event.position
				_dragging = false
			elif not _dragging:
				var nearest := _marker_at(event.position)
				if not nearest.is_empty():
					_selected_id = nearest.id
					selection_changed.emit(nearest.duplicate(true))
					queue_redraw()
		elif event.pressed:
			match event.button_index:
				MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
					zoom_at(
						1.3 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.3,
						event.position
					)
				MOUSE_BUTTON_RIGHT:
					_mark_cell(Vector2i(cell_at(event.position).floor()))
		accept_event()


func _mark_cell(cell: Vector2i) -> void:
	var cave := layout.cave_at(player_cell)
	var local := cell
	var previous := logbook.pin
	if cave.is_empty():
		if not Rect2i(Vector2i.ZERO, layout.map_size).has_point(cell):
			return
	else:
		local -= cave.bounds.position
		var id := StringName(cave.id)
		if not logbook.cave_explored.get(id, {}).has(local):
			return
		previous = logbook.cave_pins.get(id, Vector2i(-1, -1))
	var marker := Vector2i(-1, -1) if previous.distance_to(local) * _scale() < 14 else local
	if cave.is_empty():
		logbook.pin = marker
	else:
		logbook.cave_pins[StringName(cave.id)] = marker
	_selected_id = &"pin" if marker.x >= 0 else &""
	selection_changed.emit(
		{
			"id": &"pin",
			"title": "个人标记",
			"description":
			"已设标：%d 东 / %d 南。右键再次点击可移除。" % [local.x, local.y] if marker.x >= 0 else "已移除个人标记。"
		}
	)
	queue_redraw()


func _make_custom_tooltip(for_text: String) -> Object:
	var panel := PanelContainer.new()
	var description := Label.new()
	description.text = for_text
	description.custom_minimum_size.x = minf(440.0, get_viewport_rect().size.x - 48.0)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.add_theme_font_override("font", get_theme_default_font())
	description.add_theme_font_size_override("font_size", _font_size())
	panel.add_child(description)
	return panel


func _entry(
	id: StringName,
	cell: Vector2,
	title: String,
	kind: StringName,
	priority: int,
	description: String = ""
) -> Dictionary:
	return {
		"id": id,
		"cell": cell,
		"title": title,
		"kind": kind,
		"priority": priority,
		"description": title + "\n" + description if not description.is_empty() else title,
		"members": [id]
	}


func map_markers() -> Array[Dictionary]:
	var markers: Array[Dictionary] = []
	if layout == null or logbook == null:
		return markers
	var cave := layout.cave_at(player_cell)
	if not cave.is_empty():
		return _cave_markers(cave)
	markers.append(
		_entry(
			&"player",
			player_cell,
			"你",
			&"player",
			300,
			"当前位置 %d 东 / %d 南" % [player_cell.x, player_cell.y]
		)
	)
	if logbook.pin.x >= 0:
		markers.append(
			_entry(
				&"pin",
				logbook.pin,
				"个人标记",
				&"pin",
				260,
				"%d 东 / %d 南" % [logbook.pin.x, logbook.pin.y]
			)
		)
	for index: int in camps.size():
		markers.append(
			_entry(
				StringName("camp_%d" % index),
				camps[index],
				"营地",
				&"camp",
				140,
				"已建立设施 · %d 东 / %d 南" % [camps[index].x, camps[index].y]
			)
		)
	for cell: Vector2i in waters:
		if _explored(cell):
			markers.append(
				_entry(
					StringName("water_%d_%d" % [cell.x, cell.y]),
					cell,
					"淡水",
					&"water",
					70,
					"已探明的淡水源，水质仍须在现场确认。"
				)
			)
	for site: Dictionary in layout.points_of_interest:
		if StringName(site.id) not in logbook.visited_pois:
			continue
		var row := _entry(
			StringName(site.id),
			Vector2(site.position) / WorldGrid.CELL_SIZE,
			site.name,
			&"site",
			100,
			site.description
		)
		for room: Dictionary in layout.interiors:
			if room.poi == site.id:
				row.kind = &"building"
				row["bounds"] = room.bounds
				row["doors"] = room.doors
		markers.append(row)
	var named_belts: Dictionary[String, bool] = {}
	for item: Dictionary in layout.entities:
		var id := StringName(item.id)
		var cell := Vector2(item.position) / WorldGrid.CELL_SIZE
		if layout.space_at(Vector2i(cell)) != &"surface":
			continue
		var clue := _known_clue(item)
		if not clue.is_empty():
			markers.append(_entry(id, cell, clue, &"clue", 180, "记录中标出的搜寻线索，仍需到场调查。"))
		elif id in logbook.surveyed_landmarks:
			markers.append(
				_entry(
					id, cell, String(item.name).get_slice(" · ", 0), &"survey", 90, "远望地标轮廓，未到场调查。"
				)
			)
		if not _explored(Vector2i(cell)):
			continue
		if String(id).begins_with("drift_"):
			var belt := String(id).get_slice("_", 1)
			if not named_belts.has(belt):
				markers.append(
					_entry(id, cell, "南岸潮漂" if belt == "south" else "东岸潮漂", &"clue", 120)
				)
				named_belts[belt] = true
		var kind := _gather_kind(item)
		if show_food and kind != &"":
			markers.append(
				_entry(
					id,
					cell,
					(
						"硫质矿"
						if kind == &"sulfur"
						else ("矿石" if kind == &"mineral" else String(item.name).get_slice(" · ", 0))
					),
					kind,
					40,
					"已探采集点，实际余量以现场为准。"
				)
			)
	for region: String in layout.region_centers:
		var cell: Vector2i = layout.region_centers[region]
		if _explored(cell) and _scale() < 5.0:
			markers.append(_entry(StringName("region_" + region), cell, region, &"region", 30))
	markers.append_array(_ground_markers())
	for row: Dictionary in markers:
		if row.id == _selected_id:
			row.priority = 290
	markers.sort_custom(_higher_priority)
	return markers


func _cave_markers(cave: Dictionary) -> Array[Dictionary]:
	var local: Vector2i = player_cell - cave.bounds.position
	var markers: Array[Dictionary] = [
		_entry(&"player", player_cell, "你", &"player", 300, "洞内位置 %d 东 / %d 南" % [local.x, local.y])
	]
	var id := StringName(cave.id)
	var pin: Vector2i = logbook.cave_pins.get(id, Vector2i(-1, -1))
	if pin.x >= 0:
		markers.append(
			_entry(
				&"pin",
				pin + cave.bounds.position,
				"个人标记",
				&"pin",
				260,
				"%d 东 / %d 南" % [pin.x, pin.y]
			)
		)
	for portal: Dictionary in cave.portals:
		if not _explored(portal.inside_cell):
			continue
		var destination: Dictionary = layout.point_of_interest(StringName(portal.surface_anchor))
		var title := "海湾后坡" if portal.surface_anchor == "poi_z08_04" else String(destination.name)
		if portal.surface_anchor == "poi_z07_03":
			title = "采石坑北侧岩口"
		markers.append(
			_entry(
				StringName(portal.inside_exit),
				portal.inside_cell,
				title,
				&"exit",
				220,
				"可原路往返的地表出口。"
			)
		)
	markers.append_array(_ground_markers())
	markers.sort_custom(_higher_priority)
	return markers


func _ground_markers() -> Array[Dictionary]:
	var markers: Array[Dictionary] = []
	if not ground_marker_provider.is_valid():
		return markers
	var space := layout.space_at(player_cell)
	var rows: Array[Dictionary] = ground_marker_provider.call(space, map_minutes)
	var cave := layout.cave_at(player_cell)
	for row: Dictionary in rows:
		if layout.space_at(Vector2i(row.cell)) != space:
			continue
		var local: Vector2i = row.cell if cave.is_empty() else row.cell - cave.bounds.position
		markers.append(
			_entry(
				row.id,
				row.cell,
				row.title,
				&"ground_bag",
				160,
				"%s\n%d 东 / %d 南" % [row.description, local.x, local.y]
			)
		)
	return markers


func _higher_priority(a: Dictionary, b: Dictionary) -> bool:
	return a.priority > b.priority


func _explored(cell: Vector2i) -> bool:
	var cave := layout.cave_at(player_cell)
	if not cave.is_empty():
		return logbook.cave_explored.get(StringName(cave.id), {}).has(cell - cave.bounds.position)
	if layout.space_at(cell) != &"surface":
		return false
	return logbook.explored.has(Vector2i(Vector2(cell) / 16.0))


func _known_clue(item: Dictionary) -> String:
	if not logbook.done(&"m_01"):
		return ""
	var title := ""
	match String(item.id):
		"relay_console":
			title = "岬灯中继站"
		"rescue_buoy":
			title = "接应海湾" if logbook.done(&"m_07") or &"bay_survey" in logbook.read_notes else ""
		"quarry_toolroom", "marsh_monitor", "observation_table":
			var titles := {
				"quarry_toolroom": "外洞", "marsh_monitor": "监测小屋", "observation_table": "冲毁观察站"
			}
			title = titles[String(item.id)] if logbook.done(&"m_02") else ""
		"fishing_manual":
			title = (
				"渔具铺"
				if (
					logbook.done(&"m_02")
					and (logbook.has_plan(&"bp_battery") or logbook.has_plan(&"bp_repair"))
				)
				else ""
			)
		"charcoal_shed":
			title = "旧炭场" if logbook.done(&"m_02") and logbook.has_plan(&"bp_repair") else ""
	return title


func _gather_kind(item: Dictionary) -> StringName:
	var resource: Dictionary = NewGameFactory.LOADOUT.gather_points.get(String(item.id), {})
	if resource.has("required_tool"):
		return &"sulfur" if resource.item == "sulfur_ore" else &"mineral"
	if String(item.id).begins_with("forest_berry_"):
		return &"berries"
	if String(item.id).begins_with("forest_grass_"):
		return &"fiber"
	if String(item.id).begins_with("forest_herb_"):
		return &"herbs"
	if item.kind == "fish_anchor" or item.id in ["coast_shellfish_01", "estuary_shellfish"]:
		return &"fishing"
	return &""


func annotations() -> Dictionary:
	var markers: Array[Dictionary] = []
	var bounds := Rect2(Vector2.ZERO, size).grow(-8)
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return {"markers": markers, "labels": []}
	for original: Dictionary in map_markers():
		var row := original.duplicate(true)
		row["point"] = _screen(row.cell)
		if not bounds.has_point(row.point):
			continue
		var joined := false
		if row.kind not in [&"player", &"pin", &"region"] and row.id != _selected_id:
			for cluster: Dictionary in markers:
				if cluster.kind in [&"player", &"pin", &"region"] or cluster.id == _selected_id:
					continue
				if (row.kind == &"ground_bag") != (cluster.kind == &"ground_bag"):
					continue
				if cluster.point.distance_to(row.point) < 22.0 * _symbol_scale():
					cluster.members.append(row.id)
					cluster.description += "\n\n" + row.description
					joined = true
					break
		if not joined:
			markers.append(row)
	var labels: Array[Dictionary] = []
	var occupied: Array[Rect2] = [Rect2(6, 6, 60, 70), Rect2(10, size.y - 36, 170, 30)]
	for row: Dictionary in markers:
		occupied.append(
			Rect2(
				row.point - Vector2.ONE * 10 * _symbol_scale(), Vector2.ONE * 20 * _symbol_scale()
			)
		)
	for row: Dictionary in markers:
		if row.kind in [&"berries", &"fiber", &"herbs", &"fishing"] and row.id != _selected_id:
			continue
		var title: String = row.title
		if row.members.size() > 1:
			title += " 等%d处" % row.members.size()
		if title.length() > 12:
			title = title.substr(0, 11) + "…"
		var extent := (
			get_theme_default_font().get_string_size(
				title, HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size()
			)
			+ Vector2(12, 8)
		)
		var gap := 14.0 * _symbol_scale()
		for offset: Vector2 in [
			Vector2(gap, -extent.y),
			Vector2(-extent.x - gap, -extent.y),
			Vector2(gap, 6),
			Vector2(-extent.x - gap, 6),
			Vector2(-extent.x / 2, -extent.y - gap),
			Vector2(-extent.x / 2, gap),
			Vector2(-extent.x / 2, -extent.y - gap * 4),
			Vector2(-extent.x / 2, gap * 4)
		]:
			var area := Rect2(row.point + offset, extent)
			var collides := not bounds.encloses(area)
			for reserved: Rect2 in occupied:
				collides = collides or area.grow(3).intersects(reserved)
			if not collides:
				labels.append({"id": row.id, "rect": area, "title": title, "kind": row.kind})
				occupied.append(area)
				break
	return {"markers": markers, "labels": labels}


func _marker_at(point: Vector2) -> Dictionary:
	var closest := 18.0 * _symbol_scale()
	var found: Dictionary = {}
	for row: Dictionary in annotations().markers:
		var distance: float = row.point.distance_to(point)
		if distance < closest:
			closest = distance
			found = row
	return found


func _font_size() -> int:
	return maxi(16, roundi(get_theme_default_font_size() * 0.75))


func _symbol_scale() -> float:
	return clampf(get_theme_default_font_size() / 24.0, 1.0, 2.2)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), PAPER)
	for x: int in range(-int(size.y), int(size.x), 36):
		draw_line(Vector2(x, 0), Vector2(x + size.y, size.y), Color("c9bea4"), 1)
	if logbook != null and layout != null and grid != null:
		_draw_terrain()
		var notes := annotations()
		for index: int in range(notes.markers.size() - 1, -1, -1):
			_draw_marker(notes.markers[index])
		for label: Dictionary in notes.labels:
			var area: Rect2 = label.rect
			draw_rect(area, Color(0.88, 0.84, 0.72, 0.94))
			draw_string(
				get_theme_default_font(),
				area.position + Vector2(6, 4 + get_theme_default_font().get_ascent(_font_size())),
				label.title,
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				_font_size(),
				CLUE if label.kind == &"clue" else INK
			)
		_draw_furniture()
	_draw_map_frame()


func _draw_map_frame() -> void:
	if size.x < 24.0 or size.y < 24.0:
		return
	draw_rect(Rect2(Vector2(7, 7), size - Vector2(14, 14)), Color("425748"), false, 2.0)
	draw_rect(Rect2(Vector2(11, 11), size - Vector2(22, 22)), Color("b49c69"), false, 1.0)


func _draw_terrain() -> void:
	var cave := layout.cave_at(player_cell)
	if not cave.is_empty():
		_draw_cave_terrain(cave)
		return
	if &"note_z01_b" in logbook.read_notes:
		_draw_known_overview()
	for block: Vector2i in logbook.explored:
		if not surveyed_tiles.has(block):
			var tile := Image.create_empty(16, 16, false, Image.FORMAT_RGB8)
			for y: int in 16:
				for x: int in 16:
					var cell := block * 16 + Vector2i(x, y)
					var kind := (
						grid.terrain_at(cell)
						if layout.space_at(cell) == &"surface"
						else WorldGrid.Terrain.DEEP_WATER
					)
					tile.set_pixel(x, y, TERRAIN_COLORS[kind])
			surveyed_tiles[block] = ImageTexture.create_from_image(tile)
		var area := Rect2(_screen(block * 16), Vector2.ONE * 16 * _scale())
		draw_texture_rect(surveyed_tiles[block], area, false)
	for room: Dictionary in layout.interiors:
		if StringName(room.poi) not in logbook.visited_pois:
			continue
		var area := Rect2(_screen(room.bounds.position), Vector2(room.bounds.size) * _scale())
		draw_rect(area, Color("b9a77c"))
		draw_rect(area, INK, false, 1.5)
		if _scale() >= 3.0:
			for door: Vector2i in room.doors:
				draw_rect(Rect2(_screen(door), Vector2.ONE * _scale()), Color("e9ddbc"))


func _draw_known_overview() -> void:
	var shallow := PackedVector2Array()
	for point: Vector2 in layout.shallow_polygon:
		shallow.append(_screen(point))
	var land := PackedVector2Array()
	for point: Vector2 in layout.land_polygon:
		land.append(_screen(point))
	if shallow.size() < 3 or land.size() < 3:
		return
	draw_colored_polygon(shallow, Color("aec3b7"))
	draw_colored_polygon(land, Color("d4cfad"))
	_draw_unexplored_hatching(land)
	_draw_sea_marks(shallow, land)
	var shallow_edge := shallow.duplicate()
	shallow_edge.append(shallow[0])
	draw_polyline(shallow_edge, Color("6f8d84"), 1.5)
	var land_edge := land.duplicate()
	land_edge.append(land[0])
	draw_polyline(land_edge, INK, 2.0)
	_draw_known_routes()


func _draw_unexplored_hatching(land: PackedVector2Array) -> void:
	var start := -size.y
	while start < size.x:
		var line := PackedVector2Array([Vector2(start, 0), Vector2(start + size.y, size.y)])
		var clipped: Array[PackedVector2Array] = Geometry2D.clip_polyline_with_polygon(line, land)
		for segment: PackedVector2Array in clipped:
			if segment.size() > 1:
				draw_polyline(segment, Color(0.34, 0.38, 0.3, 0.17), 1.0)
		start += 28.0


func _draw_sea_marks(shallow: PackedVector2Array, land: PackedVector2Array) -> void:
	for row: int in range(0, int(size.y / 34.0) + 1):
		for column: int in range(0, int(size.x / 42.0) + 1):
			var at := Vector2(column * 42 + (18 if row % 2 == 0 else 38), row * 34 + 20)
			if not Geometry2D.is_point_in_polygon(at, shallow):
				continue
			if Geometry2D.is_point_in_polygon(at, land):
				continue
			var tint := Color(0.25, 0.43, 0.45, 0.38)
			draw_line(at - Vector2(7, 0), at + Vector2(1, 0), tint, 1.0)
			draw_line(at + Vector2(5, 4), at + Vector2(11, 4), tint, 1.0)


func _draw_known_routes() -> void:
	var ink := Color("9b7f51")
	for path: Rect2i in layout.paths:
		var middle := Vector2(path.position) + Vector2(path.size) * 0.5
		if path.size.x >= path.size.y:
			_draw_dashed_segment(
				_screen(Vector2(path.position.x, middle.y)),
				_screen(Vector2(path.end.x, middle.y)),
				ink
			)
		else:
			_draw_dashed_segment(
				_screen(Vector2(middle.x, path.position.y)),
				_screen(Vector2(middle.x, path.end.y)),
				ink
			)
	for trail: PackedVector2Array in [layout.forest_trail, layout.relay_trail]:
		for index: int in range(trail.size() - 1):
			_draw_dashed_segment(
				_screen(trail[index] + Vector2.ONE * 0.5),
				_screen(trail[index + 1] + Vector2.ONE * 0.5),
				ink
			)


func _draw_dashed_segment(from: Vector2, to: Vector2, tint: Color) -> void:
	var distance := from.distance_to(to)
	if distance <= 0.0:
		return
	var direction := (to - from) / distance
	var travelled := 0.0
	while travelled < distance:
		var finish := minf(travelled + 5.0, distance)
		draw_line(from + direction * travelled, from + direction * finish, tint, 1.5)
		travelled += 10.0


func _draw_cave_terrain(cave: Dictionary) -> void:
	var known: Dictionary = logbook.cave_explored.get(StringName(cave.id), {})
	for local: Vector2i in known:
		var cell: Vector2i = local + cave.bounds.position
		draw_rect(Rect2(_screen(cell), Vector2.ONE * _scale()), Color("9ba59c"))
		for side: Vector2i in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
			if grid.terrain_at(cell + side) != WorldGrid.Terrain.ROCK:
				continue
			var edge := Vector2(cell) + Vector2.ONE * 0.5 + Vector2(side) * 0.5
			var along := Vector2(side).orthogonal() * 0.5
			draw_line(_screen(edge - along), _screen(edge + along), INK, 2.0)


func _draw_marker(row: Dictionary) -> void:
	var at: Vector2 = row.point
	var unit := _symbol_scale()
	var tint := CLUE if row.kind == &"clue" else INK
	if row.members.size() > 1:
		if row.kind == &"ground_bag":
			_draw_ground_bag(at, unit * 1.4)
		else:
			draw_circle(at, 12 * unit, tint)
		draw_string(
			get_theme_default_font(),
			at + Vector2(-5, 6) * unit,
			str(row.members.size()),
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			roundi(16 * unit),
			PAPER
		)
		return
	match row.kind:
		&"ground_bag":
			_draw_ground_bag(at, unit)
		&"sulfur", &"mineral":
			draw_colored_polygon(
				PackedVector2Array(
					[
						at + Vector2(-6, 5) * unit,
						at + Vector2(-3, -4) * unit,
						at + Vector2(3, -7) * unit,
						at + Vector2(7, 5) * unit
					]
				),
				Color("b59c48") if row.kind == &"sulfur" else Color("727b70")
			)
		&"exit":
			draw_rect(Rect2(at - Vector2(6, 7) * unit, Vector2(12, 14) * unit), INK, false, 2)
			draw_line(at + Vector2(-3, 0) * unit, at + Vector2(3, 0) * unit, INK, 2)
			draw_line(at + Vector2(-3, 4) * unit, at + Vector2(3, 4) * unit, INK, 2)
		&"player":
			draw_circle(at, 8 * unit, INK)
			draw_circle(at, 4 * unit, Color("fff4d1"))
		&"pin":
			draw_line(at, at + Vector2(0, -17) * unit, Color("994d38"), 2)
			draw_colored_polygon(
				PackedVector2Array(
					[
						at + Vector2(0, -17) * unit,
						at + Vector2(12, -13) * unit,
						at + Vector2(0, -9) * unit
					]
				),
				Color("994d38")
			)
		&"camp":
			draw_polyline(
				PackedVector2Array(
					[
						at + Vector2(-8, 6) * unit,
						at + Vector2(0, -7) * unit,
						at + Vector2(8, 6) * unit,
						at + Vector2(-8, 6) * unit
					]
				),
				INK,
				2
			)
			draw_line(at + Vector2(0, -7) * unit, at + Vector2(0, 6) * unit, INK, 1.5)
		&"building":
			draw_rect(Rect2(at - Vector2(6, 3) * unit, Vector2(12, 10) * unit), INK, false, 2)
			draw_polyline(
				PackedVector2Array(
					[
						at + Vector2(-8, -3) * unit,
						at + Vector2(0, -9) * unit,
						at + Vector2(8, -3) * unit
					]
				),
				INK,
				2
			)
		&"clue":
			draw_arc(at, 9 * unit, 0, TAU, 24, CLUE, 2, true)
			draw_circle(at, 2 * unit, CLUE)
		&"survey":
			draw_rect(
				Rect2(at - Vector2.ONE * 6 * unit, Vector2.ONE * 12 * unit),
				Color("5c7567"),
				false,
				2
			)
		&"water", &"fishing":
			draw_colored_polygon(
				PackedVector2Array(
					[
						at + Vector2(0, -7) * unit,
						at + Vector2(5, 2) * unit,
						at + Vector2(0, 6) * unit,
						at + Vector2(-5, 2) * unit
					]
				),
				Color("366e86")
			)
		&"berries", &"herbs", &"fiber":
			draw_circle(
				at,
				4 * unit,
				{&"berries": Color("a35e4c"), &"herbs": Color("816285"), &"fiber": Color("4e7148")}[
					row.kind
				]
			)
		&"region":
			pass
		_:
			draw_rect(Rect2(at - Vector2.ONE * 3 * unit, Vector2.ONE * 6 * unit), INK)
	if row.id == _selected_id:
		draw_arc(at, 16 * unit, 0, TAU, 28, Color("993d28"), 2, true)


func _draw_ground_bag(at: Vector2, unit: float) -> void:
	var points := PackedVector2Array(
		[
			at + Vector2(-4, -6) * unit,
			at + Vector2(4, -6) * unit,
			at + Vector2(8, 4) * unit,
			at + Vector2(5, 8) * unit,
			at + Vector2(-5, 8) * unit,
			at + Vector2(-8, 4) * unit
		]
	)
	draw_colored_polygon(points, Color("88613f"))
	points.append(points[0])
	draw_polyline(points, INK, 1.5 * unit)
	draw_line(at + Vector2(-5, -5) * unit, at + Vector2(5, -5) * unit, PAPER, 2 * unit)


func _draw_furniture() -> void:
	var font := get_theme_default_font()
	var font_size := _font_size()
	draw_line(Vector2(30, 52), Vector2(30, 22), INK, 2)
	draw_polyline(PackedVector2Array([Vector2(22, 31), Vector2(30, 20), Vector2(38, 31)]), INK, 2)
	draw_string(font, Vector2(23, 18), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, INK)
	var metres := 16 if _scale() >= 3 else 64
	var length := metres * _scale()
	while length > size.x * 0.3:
		metres /= 2
		length = metres * _scale()
	var start := Vector2(14, size.y - 14)
	draw_line(start, start + Vector2(length, 0), INK, 2)
	draw_string(
		font, start + Vector2(0, -7), "%d 米" % metres, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, INK
	)
