class_name ForestBoar
extends Node2D

signal charged_player
signal died(boar: ForestBoar)
signal warned

const TEXTURE := preload("res://assets/sprites/animals/forest_boar.svg")
const GRUNT := preload("res://assets/audio/boar_warning.wav")
const METRE := WorldGrid.CELL_SIZE
var entity: WorldEntityState
var definition: EnemyDefinition
var health: float
var phase: StringName = &"rest"
var facing := Vector2.DOWN
var home: Vector2
var last_known: Vector2
var remaining := 0.0
var attack_allowed := true
var waiting_at: Vector2
var _recognition := 0.0
var _lost := 0.0
var _charge_direction: Vector2
var _low_frequency := false
var _moving := false
var _stride_distance := 0.0
var _hurt_left := 0.0
var _nav: NavigationService
var _trees: Array[WorldEntityState] = []
var _sprite := Sprite2D.new()
var _warning := AudioStreamPlayer2D.new()
var _caption := Label.new()


func setup(
	source: WorldEntityState, species: EnemyDefinition, nav: NavigationService, world: WorldState
) -> void:
	entity = source
	definition = species
	health = species.max_health
	home = source.position
	position = home
	last_known = home
	waiting_at = position
	_nav = nav
	for object: WorldEntityState in world.entities.get_all():
		if object.kind == &"tree":
			_trees.append(object)
	z_index = 2
	_sprite.texture = TEXTURE
	_sprite.hframes = 6
	_sprite.vframes = 36
	_sprite.position.y = -7
	add_child(_sprite)
	_warning.stream = GRUNT
	_warning.max_distance = 384
	_warning.attenuation = 1.1
	add_child(_warning)
	_caption.position = Vector2(-54, -38)
	_caption.size = Vector2(108, 18)
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.add_theme_font_size_override("font_size", 12)
	_caption.add_theme_constant_override("outline_size", 3)
	_caption.add_theme_color_override("font_outline_color", Color("#202827"))
	add_child(_caption)
	_refresh_visual()


func to_snapshot() -> Dictionary:
	return {
		"id": String(entity.instance_id),
		"health": health,
		"phase": String(phase),
		"remaining": remaining,
		"recognition": _recognition,
		"lost": _lost,
		"facing": SnapshotCodec.encode_position(facing),
		"last_known": SnapshotCodec.encode_position(last_known),
		"charge": SnapshotCodec.encode_position(_charge_direction)
	}


func restore(data: Dictionary, world: WorldState) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_enemy")
	if (
		data.get("phase")
		not in [
			"rest", "search", "return", "chase", "warning", "charge", "recover", "stunned", "dead"
		]
	):
		return invalid
	for field: String in ["health", "remaining", "recognition", "lost"]:
		if not ItemStack.finite_number(data.get(field)):
			return invalid
	var dir := SnapshotCodec.decode_position(data.get("facing"))
	var known := SnapshotCodec.decode_position(data.get("last_known"))
	var rush := SnapshotCodec.decode_position(data.get("charge"))
	if (
		not dir.ok
		or not known.ok
		or not rush.ok
		or data.health < 0
		or data.health > definition.max_health
	):
		return invalid
	entity = world.entities.get_entity(entity.instance_id)
	if (
		(data.phase == "dead") != (data.health == 0)
		or (data.phase == "dead") != (entity.kind in [&"carcass", &"animal_remains"])
		or not _nav.grid.contains(_nav.grid.world_to_cell(entity.position))
	):
		return invalid
	health = data.health
	phase = StringName(data.phase)
	remaining = data.remaining
	_recognition = data.recognition
	_lost = data.lost
	facing = dir.position
	last_known = known.position
	_charge_direction = rush.position
	position = entity.position
	_trees.clear()
	for tree: WorldEntityState in world.entities.get_all():
		if tree.kind == &"tree":
			_trees.append(tree)
	_moving = false
	_stride_distance = 0.0
	_hurt_left = 0.0
	_refresh_visual()
	return OperationResult.success()


func hear_noise(at: Vector2, radius_m: float) -> void:
	if phase in [&"rest", &"return", &"search"] and at.distance_to(position) <= radius_m * METRE:
		last_known = at
		phase = &"search"
		remaining = 12.0


func notice_scent(at: Vector2) -> void:
	if (
		health > 0.0
		and phase in [&"rest", &"return", &"search"]
		and home.distance_to(at) <= 32.0 * METRE
	):
		last_known = at
		phase = &"search"
		remaining = 12.0


func receive_hit(amount: float, origin: Vector2) -> void:
	if health <= 0.0:
		return
	health = maxf(0, health - amount)
	_hurt_left = 0.18
	if health <= 0:
		phase = &"dead"
		entity.kind = &"carcass"
		entity.display_name = "野猪尸体"
		_say("")
		died.emit(self)
	elif phase in [&"rest", &"search", &"return"]:
		last_known = origin
		phase = &"chase"
	_refresh_visual()


func advance(
	seconds: float, target: Vector2, night: bool, sneaking: bool, low_frequency := false
) -> void:
	if (
		seconds <= 0.0
		or phase == &"dead"
		or (phase == &"rest" and position.distance_to(target) > 32 * METRE)
	):
		return
	_low_frequency = low_frequency
	var left := seconds
	while left > 0.000001:
		var step := minf(left, 1.0 if low_frequency else 0.05)
		if low_frequency and phase in [&"warning", &"charge", &"recover", &"stunned", &"search"]:
			step = minf(step, maxf(0.0, remaining))
		if low_frequency and phase == &"chase" and _lost < 4.0:
			step = minf(step, 4.0 - _lost)
		_moving = false
		_step(step, target, night, sneaking)
		_hurt_left = maxf(0.0, _hurt_left - step)
		left -= step
	entity.position = position
	_refresh_visual()

	_low_frequency = false


func _step(dt: float, target: Vector2, night: bool, sneaking: bool) -> void:
	var offset := target - position
	var distance := offset.length()
	match phase:
		&"warning":
			remaining -= dt
			if remaining <= 0.000001:
				phase = &"charge"
				remaining = 1.8
		&"charge":
			_rush(dt, target)
		&"stunned", &"recover":
			remaining -= dt
			if remaining <= 0.000001:
				phase = &"chase"
		&"return":
			if position.distance_to(home) <= 3:
				phase = &"rest"
				_recognition = 0
			else:
				_walk(home, dt)
		_:
			var visible_now := (
				not _low_frequency
				and _nav.grid.has_line_of_sight(position, target)
				and (
					distance <= 2 * METRE
					or (
						distance <= (7 if night else 14) * METRE * (0.6 if sneaking else 1.0)
						and facing.dot(offset.normalized()) >= cos(deg_to_rad(55.0))
					)
				)
			)
			_recognition = _recognition + dt if visible_now else 0.0
			if (
				visible_now
				and (distance <= 2 * METRE or _recognition >= 0.39999 or phase == &"chase")
			):
				last_known = target
				_lost = 0
				phase = &"chase"
			if phase == &"chase":
				_chase(dt, target, visible_now)
			elif phase == &"search":
				remaining -= dt
				if remaining <= 0 or position.distance_to(home) >= 32 * METRE:
					phase = &"return"
				elif position.distance_to(last_known) > 5:
					_walk(last_known, dt)


func _chase(dt: float, target: Vector2, sees_target: bool) -> void:
	if (
		(not _low_frequency and home.distance_to(target) > 32 * METRE)
		or home.distance_to(position) > 32 * METRE
	):
		phase = &"return"
		return
	if not sees_target:
		_lost += dt
		if _lost >= 4.0:
			phase = &"search"
			remaining = 12.0
			return
	if not attack_allowed and sees_target:
		_walk(waiting_at, dt)
		if position != target:
			facing = position.direction_to(target)
		return
	if sees_target and position.distance_to(target) <= 6 * METRE:
		phase = &"warning"
		remaining = 0.9
		_charge_direction = position.direction_to(target)
		if _charge_direction == Vector2.ZERO:
			_charge_direction = facing
		facing = _charge_direction
		_warning.play()
		warned.emit()
		return
	_walk(last_known, dt)


func _walk(goal: Vector2, dt: float) -> void:
	var path: Array[Vector2i] = []
	if not _nav.grid.has_line_of_sight(position, goal):
		path = _nav.get_path(_nav.grid.world_to_cell(position), _nav.grid.world_to_cell(goal))
		if path.size() < 2:
			return
		path.pop_front()
	var distance_left := 2.0 * METRE * dt
	while distance_left > 0.0000001:
		var step_goal := goal if path.is_empty() else _nav.grid.cell_to_world(path.front())
		var distance := minf(distance_left, 8.0) if _low_frequency else distance_left
		var next := position.move_toward(step_goal, distance)
		next = _nav.avoid_trunks(position, next, goal, _trees)
		if not _nav.grid.has_line_of_sight(position, next):
			return
		var travelled := position.distance_to(next)
		distance_left -= travelled
		if next != position:
			facing = position.direction_to(next)
			position = next
			_moving = true
			_stride_distance += travelled
		if not path.is_empty() and position.distance_to(step_goal) < 0.001:
			path.pop_front()
		if not _low_frequency or travelled <= 0.0000001 or position.distance_to(goal) < 0.001:
			break


func _rush(dt: float, target: Vector2) -> void:
	var next := position + _charge_direction * 4.0 * METRE * dt
	var blocked := false
	var left_territory := false
	var contact_after := dt
	var start := position
	var travel := start.distance_to(next)
	var samples := ceili(travel / 8.0) if _low_frequency else 1
	for sample: int in range(1, samples + 1):
		var at := start + _charge_direction * minf(travel, sample * 8.0) if _low_frequency else next
		blocked = not _nav.grid.has_line_of_sight(position, at)
		if not blocked:
			for tree: WorldEntityState in _trees:
				if not tree.depleted and tree.position.distance_squared_to(at) <= 81:
					blocked = true
					break
		if _low_frequency:
			contact_after = minf(dt, start.distance_to(at) / (4.0 * METRE))
		if blocked:
			break
		if _low_frequency:
			position = at
			if position.distance_to(home) > 32.0 * METRE:
				left_territory = true
				break
	if blocked or left_territory:
		_moving = position != start
		_stride_distance += start.distance_to(position)
		phase = &"stunned" if blocked else &"recover"
		remaining = (1.2 if blocked else 1.3) - maxf(0.0, dt - contact_after)
		return
	position = next
	_moving = position != start
	_stride_distance += start.distance_to(position)
	remaining -= dt
	if not _low_frequency and position.distance_squared_to(target) <= 11 * 11:
		phase = &"recover"
		remaining = 1.3
		charged_player.emit()
	elif remaining <= 0.000001 or position.distance_to(home) > 32 * METRE:
		phase = &"recover"
		remaining = 1.3


func _refresh_visual() -> void:
	var row := 1 if _moving else 0
	var column := int(_stride_distance / 5.0) % 6 if _moving else 0
	if phase == &"dead":
		row = 8 if entity.kind == &"animal_remains" else 7
		column = 0
	elif _hurt_left > 0.0:
		row = 6
		column = mini(5, int((0.18 - _hurt_left) / 0.18 * 6.0))
	elif phase == &"warning":
		row = 3
		column = mini(5, int(clampf(1.0 - remaining / 0.9, 0.0, 1.0) * 6.0))
	elif phase == &"charge":
		row = 4
		column = int(clampf(1.8 - remaining, 0.0, 1.8) * 12.0) % 6
	elif phase == &"recover":
		row = 5
		column = mini(5, int(clampf(1.0 - remaining / 1.3, 0.0, 1.0) * 6.0))
	elif phase == &"stunned":
		row = 6
		column = mini(5, int(clampf(1.0 - remaining / 1.2, 0.0, 1.0) * 6.0))
	elif not _moving and (phase in [&"search", &"chase"] or _recognition > 0.0):
		row = 2
	var direction := (
		(1 if facing.x < 0.0 else 2)
		if absf(facing.x) > absf(facing.y)
		else (3 if facing.y < 0.0 else 0)
	)
	_sprite.frame_coords = Vector2i(column, row * 4 + direction)
	_sprite.modulate = Color("#ffe1a0") if phase == &"warning" else Color.WHITE
	var words := {
		&"chase": "岩背野猪",
		&"search": "侧耳倾听",
		&"warning": "低吼 · 即将冲撞",
		&"charge": "冲撞！",
		&"stunned": "撞晕",
		&"recover": "喘息"
	}
	_say(("%s  %d" % [words[phase], ceili(health)]) if words.has(phase) else "")
	queue_redraw()


func _say(words: String) -> void:
	_caption.text = words
	_caption.visible = not words.is_empty()


func _draw() -> void:
	if phase == &"warning":
		var end := _charge_direction * 44
		draw_dashed_line(Vector2.ZERO, end, Color("#eccc92"), 1.5, 5)
		draw_line(end, end - _charge_direction.rotated(0.6) * 7, Color("#fff1ce"), 1.5)
		draw_line(end, end - _charge_direction.rotated(-0.6) * 7, Color("#fff1ce"), 1.5)


func show_remains() -> void:
	entity.kind = &"animal_remains"
	entity.display_name = "野猪残骸"
	_refresh_visual()
