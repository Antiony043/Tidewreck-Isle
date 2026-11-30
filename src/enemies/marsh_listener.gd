class_name MarshListener
extends Node2D

signal struck_player(listener: MarshListener)
signal died(listener: MarshListener)

const METRE := WorldGrid.CELL_SIZE
const LIGHT_DISTANCE := 6.0 * METRE
const TEXTURE := preload("res://assets/sprites/unknown/marsh_listener.svg")
const WARNING := preload("res://assets/audio/listener_warning.wav")
var entity: WorldEntityState
var definition: EnemyDefinition
var health := 70.0
var awake := true
var phase: StringName = &"rest"
var facing := Vector2.DOWN
var home: Vector2
var last_known: Vector2
var remaining := 0.0
var attack_allowed := true
var waiting_at: Vector2
var _recognition := 0.0
var _lost := 0.0
var _anger := 0.0
var _strike_at := Vector2.ZERO
var _low_frequency := false
var _moving := false
var _stride_distance := 0.0
var _hurt_left := 0.0
var _nav: NavigationService
var _path: Array[Vector2i] = []
var _goal := Vector2i.MAX
var _path_age := 0.0
var _sprite := Sprite2D.new()
var _warning := AudioStreamPlayer2D.new()
var _caption := Label.new()


func setup(
	source: WorldEntityState, species: EnemyDefinition, nav: NavigationService, origin: Vector2
) -> void:
	entity = source
	definition = species
	health = species.max_health
	position = source.position
	home = origin
	last_known = origin
	waiting_at = position
	_nav = nav
	z_index = 2
	_sprite.texture = TEXTURE
	_sprite.hframes = 6
	_sprite.vframes = 36
	_sprite.position.y = -11
	add_child(_sprite)
	_warning.name = "Warning"
	_warning.stream = WARNING
	_warning.max_distance = 24.0 * METRE
	add_child(_warning)
	_caption.position = Vector2(-54, -40)
	_caption.size = Vector2(108, 18)
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.add_theme_font_size_override("font_size", 12)
	_caption.add_theme_constant_override("outline_size", 3)
	_caption.add_theme_color_override("font_outline_color", Color("#202827"))
	add_child(_caption)
	_refresh_visual()


func hear_noise(at: Vector2, radius_m: float) -> void:
	if (
		phase in [&"rest", &"return", &"search"]
		and (awake or _anger > 0.0)
		and position.distance_to(at) <= radius_m * 2.0 * METRE
		and home.distance_to(at) <= 32.0 * METRE
	):
		last_known = at
		phase = &"search"
		remaining = 12.0


func receive_hit(amount: float, origin: Vector2) -> void:
	if health <= 0.0:
		return
	health = maxf(0.0, health - amount)
	_hurt_left = 0.18
	if health == 0.0:
		phase = &"dead"
		entity.kind = &"container"
		entity.display_name = "听行者遗体"
		_refresh_visual()
		_caption.text = ""
		_warning.stop()
		died.emit(self)
	else:
		_anger = 6.0
		last_known = origin
		_lost = 0.0
		if phase in [&"rest", &"search", &"return"]:
			phase = &"chase"
	_refresh_visual()


func advance(
	seconds: float, target: Vector2, sneaking: bool, lights: Array[Vector2], low_frequency := false
) -> void:
	if seconds <= 0.0 or phase == &"dead":
		return
	_low_frequency = low_frequency
	var left := seconds
	while left > 0.0000001:
		var step := minf(left, 1.0 if low_frequency else 0.05)
		if low_frequency and phase in [&"warning", &"recover", &"search"]:
			step = minf(step, maxf(0.0, remaining))
		if low_frequency and phase == &"chase" and _lost < 4.0:
			step = minf(step, 4.0 - _lost)
		_moving = false
		_step(step, target, sneaking, lights)
		_hurt_left = maxf(0.0, _hurt_left - step)
		left -= step
	entity.position = position
	_refresh_visual()

	_low_frequency = false


func _step(dt: float, target: Vector2, sneaking: bool, lights: Array[Vector2]) -> void:
	_anger = maxf(0.0, _anger - dt)
	if phase == &"warning":
		remaining = maxf(0.0, remaining - dt)
		if remaining <= 0.0000001:
			if (
				target.distance_to(_strike_at) <= 11.0
				and position.distance_to(target) <= 24.0
				and _nav.grid.has_line_of_sight(position, target)
			):
				struck_player.emit(self)
			phase = &"recover"
			remaining = 2.4
		return
	if phase == &"recover":
		remaining = maxf(0.0, remaining - dt)
		if remaining <= 0.0000001:
			phase = &"chase"
		return
	var offset := target - position
	var distance := offset.length()
	var visible_now := (
		not _low_frequency
		and (awake or _anger > 0.0)
		and distance <= (4.0 * METRE * (0.6 if sneaking else 1.0))
		and (distance <= 2.0 * METRE or facing.dot(offset.normalized()) >= cos(deg_to_rad(55.0)))
		and _nav.grid.has_line_of_sight(position, target)
		and home.distance_to(target) <= 32.0 * METRE
	)
	_recognition = minf(0.4, _recognition + dt) if visible_now else 0.0
	if visible_now and (distance <= 2.0 * METRE or _recognition >= 0.399999):
		last_known = target
		_lost = 0.0
		phase = &"chase"
	if phase == &"chase":
		if home.distance_to(position) > 32.0 * METRE:
			phase = &"return"
			return
		if not visible_now:
			_lost = minf(4.0, _lost + dt)
			if _lost >= 3.999999:
				phase = &"search"
				remaining = 12.0
				return
		if not attack_allowed and visible_now:
			_walk(waiting_at, dt, lights)
			if position != target:
				facing = position.direction_to(target)
		elif visible_now and distance <= 20.0:
			phase = &"warning"
			remaining = 0.8
			_strike_at = target
			_warning.play()
		else:
			_walk(last_known, dt, lights)
	elif phase == &"search":
		remaining = maxf(0.0, remaining - dt)
		if remaining <= 0.0000001 or position.distance_to(home) >= 32.0 * METRE:
			phase = &"return"
		elif position.distance_to(last_known) > 3.0:
			_walk(last_known, dt, lights)
	elif phase == &"return":
		if position.distance_to(home) <= 3.0:
			phase = &"rest"
		else:
			_walk(home, dt, lights)


func _walk(goal: Vector2, dt: float, lights: Array[Vector2]) -> void:
	var destination := goal
	if _anger <= 0.0:
		for light: Vector2 in lights:
			var away := position - light
			var distance := away.length()
			if distance < LIGHT_DISTANCE:
				destination = light + (away.normalized() if distance > 0.0 else facing) * 104.0
				break
			var nearest := Geometry2D.get_closest_point_to_segment(light, position, destination)
			if nearest.distance_to(light) < LIGHT_DISTANCE:
				var side := signf((destination - position).cross(light - position))
				if side == 0.0:
					side = 1.0
				destination = light + away.normalized().rotated(side * 0.25) * 104.0
				break
	var end := _nav.grid.world_to_cell(destination)
	_path_age -= dt
	if _path_age <= 0.0 or _goal != end:
		_goal = end
		_path_age = 0.8
		_path = _nav.get_path(_nav.grid.world_to_cell(position), end)
		if not _path.is_empty():
			_path.pop_front()
	var distance_left := 2.6 * METRE * dt
	while distance_left > 0.0000001:
		var at := destination if _path.is_empty() else _nav.grid.cell_to_world(_path.front())
		var next := position.move_toward(at, distance_left)
		if _anger <= 0.0:
			for light: Vector2 in lights:
				if (
					position.distance_to(light) >= LIGHT_DISTANCE
					and next.distance_to(light) < LIGHT_DISTANCE
				):
					return
		if not _nav.grid.has_line_of_sight(position, next):
			_path_age = 0.0
			return
		var travelled := position.distance_to(next)
		distance_left -= travelled
		if next != position:
			facing = position.direction_to(next)
			position = next
			_moving = true
			_stride_distance += travelled
		if not _path.is_empty() and position.distance_to(at) < 2.0:
			_path.pop_front()
		if (
			not _low_frequency
			or travelled <= 0.0000001
			or position.distance_to(destination) < 0.001
		):
			break


func to_snapshot() -> Dictionary:
	return {
		"id": String(entity.instance_id),
		"health": health,
		"phase": String(phase),
		"remaining": remaining,
		"recognition": _recognition,
		"lost": _lost,
		"anger": _anger,
		"facing": SnapshotCodec.encode_position(facing),
		"last_known": SnapshotCodec.encode_position(last_known),
		"strike": SnapshotCodec.encode_position(_strike_at)
	}


func restore(data: Dictionary) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_listener")
	if (
		data.get("id") != String(entity.instance_id)
		or (
			data.get("phase")
			not in ["rest", "chase", "search", "return", "warning", "recover", "dead"]
		)
	):
		return invalid
	for field: String in ["health", "remaining", "recognition", "lost", "anger"]:
		if not SurvivalState.finite_nonnegative(data.get(field)):
			return invalid
	var dir := SnapshotCodec.decode_position(data.get("facing"))
	var known := SnapshotCodec.decode_position(data.get("last_known"))
	var strike := SnapshotCodec.decode_position(data.get("strike"))
	if (
		not dir.ok
		or not known.ok
		or not strike.ok
		or data.health > definition.max_health
		or data.remaining > 12.0
		or data.recognition > 0.4
		or data.lost > 4.0
		or data.anger > 6.0
		or (data.phase == "dead") != (data.health == 0.0)
		or (data.phase == "dead") != (entity.kind == &"container")
		or (data.phase != "dead" and entity.kind != &"listener")
		or not _nav.grid.is_walkable(_nav.grid.world_to_cell(entity.position))
		or (
			_nav.grid.space_at(_nav.grid.world_to_cell(entity.position))
			!= _nav.grid.space_at(_nav.grid.world_to_cell(home))
		)
	):
		return invalid
	health = data.health
	phase = StringName(data.phase)
	remaining = data.remaining
	_recognition = data.recognition
	_lost = data.lost
	_anger = data.anger
	facing = dir.position
	last_known = known.position
	_strike_at = strike.position
	position = entity.position
	_moving = false
	_stride_distance = 0.0
	_hurt_left = 0.0
	_refresh_visual()
	return OperationResult.success()


func _refresh_visual() -> void:
	var row := 1 if _moving else 0
	var column := int(_stride_distance / 5.0) % 6 if _moving else 0
	if phase == &"dead":
		row = 8 if entity.display_name == "听行者残骸" else 7
		column = 0
	elif _hurt_left > 0.0:
		row = 6
		column = mini(5, int((0.18 - _hurt_left) / 0.18 * 6.0))
	elif phase == &"warning":
		row = 3
		column = mini(5, int(clampf(1.0 - remaining / 0.8, 0.0, 1.0) * 6.0))
	elif phase == &"recover":
		var elapsed := clampf(2.4 - remaining, 0.0, 2.4)
		if elapsed < 0.18:
			row = 4
			column = mini(5, int(elapsed / 0.18 * 6.0))
		else:
			row = 5
			column = mini(5, int((elapsed - 0.18) / 2.22 * 6.0))
	elif not _moving and phase == &"search":
		row = 2
		column = mini(5, int(clampf(1.0 - remaining / 12.0, 0.0, 1.0) * 6.0))
	elif not _moving and _recognition > 0.0:
		row = 2
		column = mini(5, int(_recognition / 0.4 * 6.0))
	var visual_facing := facing
	if phase in [&"warning", &"recover"] and _hurt_left <= 0.0 and _strike_at != position:
		visual_facing = _strike_at - position
	var direction := (
		(1 if visual_facing.x < 0.0 else 2)
		if absf(visual_facing.x) > absf(visual_facing.y)
		else (3 if visual_facing.y < 0.0 else 0)
	)
	_sprite.frame_coords = Vector2i(column, row * 4 + direction)
	_sprite.modulate = Color("#ffc388") if phase == &"warning" else Color.WHITE
	var phrases := {&"warning": "挥爪！", &"search": "侧耳搜寻", &"chase": "听行者"}
	_caption.text = "%s %d" % [phrases[phase], ceili(health)] if phrases.has(phase) else ""
	queue_redraw()


func _draw() -> void:
	if phase == &"warning":
		draw_circle(_strike_at - position, 11.0, Color(1.0, 0.55, 0.28, 0.25))
		draw_arc(_strike_at - position, 11.0, 0.0, TAU, 16, Color("#ffbe78"), 1.5)


func show_remains() -> void:
	entity.display_name = "听行者残骸"
	_refresh_visual()
