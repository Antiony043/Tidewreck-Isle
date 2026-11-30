class_name HumanScavenger
extends Node2D

signal melee_strike(actor: HumanScavenger, target_at: Vector2, damage: float)
signal structure_strike(actor: HumanScavenger, facility_id: StringName, damage: float)
signal arrow_released(actor: HumanScavenger, origin: Vector2, aim_at: Vector2)
signal died(actor: HumanScavenger)
signal warned(actor: HumanScavenger, text: String)

const METRE := WorldGrid.CELL_SIZE
const TEXTURES := {
	&"e_scavenger": preload("res://assets/sprites/characters/human_scavenger.svg"),
	&"e_archer": preload("res://assets/sprites/characters/human_archer.svg"),
	&"e_brute": preload("res://assets/sprites/characters/human_brute.svg")
}
const NAMES := {&"e_scavenger": "拾荒者", &"e_archer": "拾荒弓手", &"e_brute": "重装拾荒者"}
const ALERT: AudioStream = preload("res://assets/audio/human_alert.wav")
const MELEE: AudioStream = preload("res://assets/audio/human_melee.wav")
const BOW: AudioStream = preload("res://assets/audio/human_bow_draw.wav")
const HEAVY: AudioStream = preload("res://assets/audio/human_brute.wav")
var entity: WorldEntityState
var definition: EnemyDefinition
var health := 65.0
var phase: StringName = &"rest"
var facing := Vector2.DOWN
var home: Vector2
var last_known: Vector2
var remaining := 0.0
var attack_allowed := true
var waiting_at: Vector2
var camp_order: Dictionary = {}
var trees: Array[WorldEntityState] = []
var obstacles: Dictionary[StringName, Array] = {}
var _camp_active := false
var _camp_permit: Callable
var _recognition := 0.0
var _lost := 0.0
var _strike_at := Vector2.ZERO
var _strike_structure: StringName = &""
var _low_frequency := false
var _nav: NavigationService
var _path: Array[Vector2i] = []
var _goal := Vector2i.MAX
var _path_age := 0.0
var _moving := false
var _animation_time := 0.0
var _hurt_left := 0.0
var _remains := false
var _speed := 2.2
var _damage := 14.0
var _windup := 0.9
var _recovery := 2.0
var _sprite := Sprite2D.new()
var _sound := AudioStreamPlayer2D.new()
var _caption := Label.new()


func setup(
	source: WorldEntityState, species: EnemyDefinition, nav: NavigationService, origin: Vector2
) -> void:
	entity = source
	definition = species
	match species.definition_id:
		&"e_archer":
			_speed = 2.1
			_damage = 16.0
			_recovery = 1.5
		&"e_brute":
			_speed = 1.7
			_damage = 24.0
			_windup = 1.1
			_recovery = 1.0
	health = species.max_health
	position = source.position
	home = origin
	last_known = origin
	waiting_at = position
	_strike_at = position
	_nav = nav
	phase = &"rest" if position.is_equal_approx(home) else &"return"
	z_index = 2
	z_as_relative = false
	_sprite.name = "Visual"
	_sprite.texture = TEXTURES[species.definition_id]
	_sprite.hframes = 6
	_sprite.vframes = 36
	_sprite.position.y = -12
	add_child(_sprite)
	_sound.name = "Warning"
	_sound.max_distance = 24.0 * METRE
	_sound.bus = &"Effects"
	add_child(_sound)
	_caption.position = Vector2(-90, -46)
	_caption.size = Vector2(180, 20)
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.add_theme_font_size_override("font_size", 12)
	_caption.add_theme_constant_override("outline_size", 3)
	_caption.add_theme_color_override("font_outline_color", Color("202827"))
	add_child(_caption)
	_update_visual()


func begin_camp_order(goal: Vector2, facility_id: StringName) -> OperationResult:
	if not camp_order.is_empty():
		return OperationResult.failure(&"camp_order_busy")
	var order := {
		"phase": "approach",
		"goal": SnapshotCodec.encode_position(goal),
		"facility_id": String(facility_id)
	}
	if not _valid_camp_order(order, String(phase), health):
		return OperationResult.failure(&"invalid_camp_order")
	camp_order = order
	_camp_active = false
	_camp_permit = Callable()
	_path_age = 0.0
	return OperationResult.success([entity.instance_id])


func set_camp_authority(present: bool, can_damage: Callable) -> void:
	_camp_active = present
	_camp_permit = can_damage


func withdraw_camp_order() -> void:
	if camp_order.is_empty() or _camp_returning():
		return
	camp_order.phase = "return"
	_camp_active = false
	_camp_permit = Callable()
	_strike_structure = &""
	if phase not in [&"recover", &"retreat"]:
		phase = &"return"
		remaining = 0.0
	_sound.stop()
	_path_age = 0.0


func _camp_returning() -> bool:
	return not camp_order.is_empty() and camp_order.phase == "return"


func _camp_return(dt: float) -> void:
	if phase == &"recover":
		remaining = maxf(0.0, remaining - dt)
		if remaining <= 0.0000001:
			phase = &"return"
	_walk(home, dt)
	if position.distance_to(home) <= 0.001:
		camp_order.clear()
		_camp_active = false
		_camp_permit = Callable()
		last_known = home
		_recognition = 0.0
		_lost = 0.0
		if phase not in [&"recover", &"retreat"]:
			phase = &"rest"


func _camp_step(dt: float) -> void:
	if phase == &"chase":
		_lost = minf(4.0, _lost + dt)
		if _lost >= 3.999999:
			phase = &"search"
			remaining = 12.0
	elif phase == &"search":
		remaining = maxf(0.0, remaining - dt)
		if remaining <= 0.0000001:
			phase = &"return"
	if not _camp_active:
		return
	var goal := Vector2(camp_order.goal[0], camp_order.goal[1])
	var facility_id := StringName(camp_order.facility_id)
	if facility_id == &"" or not obstacles.has(facility_id):
		_walk(goal, dt)
		return
	var contact := Vector2.INF
	var nearest := INF
	for area: Rect2 in obstacles[facility_id]:
		var at := position.clamp(area.position, area.end)
		at += at.direction_to(position) * 0.1
		var distance := position.distance_to(at)
		if (
			distance < nearest
			and _nav.grid.is_walkable(_nav.grid.world_to_cell(at))
			and not (
				_nav
				. get_path(_nav.grid.world_to_cell(position), _nav.grid.world_to_cell(at))
				. is_empty()
			)
		):
			contact = at
			nearest = distance
	if contact == Vector2.INF:
		return
	if nearest <= 24.0 and _nav.grid.has_line_of_sight(position, contact):
		if definition.definition_id != &"e_archer":
			_begin_warning(contact, facility_id)
	else:
		_walk(contact, dt)


func _camp_hit_allowed() -> bool:
	return (
		camp_order.is_empty()
		or (
			not _camp_returning()
			and _camp_active
			and _camp_permit.is_valid()
			and _camp_permit.call()
		)
	)


func _valid_camp_order(order: Variant, actor_phase: String, actor_health: float) -> bool:
	if not order is Dictionary:
		return false
	if order.is_empty():
		return true
	if (
		order.size() != 3
		or order.get("phase") not in ["approach", "return"]
		or not order.get("facility_id") is String
		or not ItemStack.valid_id(order.facility_id)
		or actor_health <= 0.0
		or (
			order.phase == "approach"
			and (
				(definition.definition_id == &"e_scavenger" and actor_health < 13.0)
				or actor_phase == "retreat"
			)
		)
		or (order.phase == "return" and actor_phase not in ["return", "recover", "retreat"])
	):
		return false
	var goal := SnapshotCodec.decode_position(order.get("goal"))
	return (
		goal.ok
		and _nav.grid.contains(_nav.grid.world_to_cell(goal.position))
		and _same_space(goal.position)
		and home.distance_to(goal.position) <= 48.0 * METRE
	)


func hear_noise(at: Vector2, radius_m: float) -> void:
	if (
		phase in [&"rest", &"search", &"return"]
		and not _camp_returning()
		and _same_space(at)
		and position.distance_to(at) <= radius_m * METRE
		and home.distance_to(at) <= 48.0 * METRE
	):
		last_known = at
		phase = &"search"
		remaining = 12.0


func receive_hit(amount: float, origin: Vector2) -> void:
	if health <= 0.0:
		return
	health = maxf(0.0, health - amount * (0.8 if definition.definition_id == &"e_brute" else 1.0))
	_hurt_left = 0.18
	if health <= 0.0:
		phase = &"dead"
		camp_order.clear()
		_camp_active = false
		_camp_permit = Callable()
		remaining = 0.0
		entity.kind = &"container"
		entity.display_name = NAMES[definition.definition_id] + "遗体"
		_sound.stop()
		died.emit(self)
	elif definition.definition_id == &"e_scavenger" and health < 13.0:
		phase = &"retreat"
		remaining = 0.0
		withdraw_camp_order()
	elif not _camp_returning() and _same_space(origin) and home.distance_to(origin) <= 48.0 * METRE:
		last_known = origin
		_lost = 0.0
		if phase in [&"rest", &"search", &"return"]:
			phase = &"chase"
	_update_visual()


func advance(
	seconds: float,
	target: Vector2,
	night: bool,
	sneaking: bool,
	player_lit: bool,
	low_frequency := false
) -> void:
	if phase == &"dead":
		return
	_moving = false
	_low_frequency = low_frequency
	var left := seconds
	while left > 0.0000001:
		var step := minf(left, 1.0 if low_frequency else 0.05)
		if low_frequency and phase in [&"warning", &"recover", &"search"]:
			step = minf(step, maxf(0.0, remaining))
		if low_frequency and phase == &"chase" and _lost < 4.0:
			step = minf(step, 4.0 - _lost)
		_step(step, target, night, sneaking, player_lit)
		_hurt_left = maxf(0.0, _hurt_left - step)
		_animation_time += step
		left -= step
	entity.position = position
	_update_visual()

	_low_frequency = false


func _step(dt: float, target: Vector2, night: bool, sneaking: bool, player_lit: bool) -> void:
	if _camp_returning():
		_camp_return(dt)
		return
	if phase == &"retreat":
		_walk(home, dt)
		return
	if phase == &"warning":
		if not _low_frequency and _close_to_archer(target):
			phase = &"chase"
			remaining = 0.0
			_backoff(target, dt)
			return
		remaining = maxf(0.0, remaining - dt)
		if remaining <= 0.0000001:
			_finish_strike(target)
		return
	if phase == &"recover":
		remaining = maxf(0.0, remaining - dt)
		if not _low_frequency and _close_to_archer(target):
			_backoff(target, dt)
		if remaining <= 0.0000001:
			phase = &"chase"
		return
	var offset := target - position
	var distance := offset.length()
	var sight := (18.0 if player_lit else (7.0 if night else 14.0)) * METRE
	if (
		sneaking
		and _nav.grid.terrain_at(_nav.grid.world_to_cell(target)) == WorldGrid.Terrain.GRASS
	):
		sight *= 0.6
	var visible_now := (
		not _low_frequency
		and _same_space(target)
		and home.distance_to(target) <= 48.0 * METRE
		and _nav.grid.has_line_of_sight(position, target)
		and (
			distance <= 2.0 * METRE
			or (distance <= sight and facing.dot(offset.normalized()) >= cos(deg_to_rad(55.0)))
		)
	)
	_recognition = minf(0.4, _recognition + dt) if visible_now else 0.0
	if visible_now and (distance <= 2.0 * METRE or _recognition >= 0.399999):
		if phase != &"chase":
			_sound.stream = ALERT
			_sound.play()
			warned.emit(self, "别靠近！")
		last_known = target
		_lost = 0.0
		phase = &"chase"
	if not visible_now and not camp_order.is_empty():
		_camp_step(dt)
		return
	if phase == &"chase":
		if position.distance_to(home) > 48.0 * METRE:
			phase = &"return"
		elif not visible_now:
			_lost = minf(4.0, _lost + dt)
			if _lost >= 3.999999:
				phase = &"search"
				remaining = 12.0
			else:
				if not _walk(last_known, dt) and attack_allowed:
					_try_structure(last_known)
		elif not attack_allowed:
			_walk(waiting_at, dt)
			if position != target:
				facing = position.direction_to(target)
		elif definition.definition_id == &"e_archer":
			if distance <= 3.0 * METRE:
				_backoff(target, dt)
			elif distance <= 12.0 * METRE:
				_begin_warning(target)
			else:
				_walk(last_known, dt)
		elif distance <= 22.0:
			_begin_warning(target)
		elif not _walk(last_known, dt):
			_try_structure(last_known)
	elif phase == &"search":
		remaining = maxf(0.0, remaining - dt)
		if remaining <= 0.0000001:
			phase = &"return"
		else:
			_walk(last_known, dt)
	elif phase == &"return":
		if position.distance_to(home) <= 0.001:
			phase = &"rest"
		else:
			_walk(home, dt)


func _begin_warning(at: Vector2, structure: StringName = &"") -> void:
	phase = &"warning"
	remaining = _windup
	_strike_at = at
	_strike_structure = structure
	if position != at:
		facing = position.direction_to(at)
	_sound.stream = _warning_sound()
	_sound.play()
	warned.emit(self, _warning_text())


func _finish_strike(target: Vector2) -> void:
	phase = &"recover"
	remaining = _recovery
	if definition.definition_id == &"e_archer":
		if (
			position.distance_to(_strike_at) <= 12.0 * METRE
			and _nav.grid.has_line_of_sight(position, _strike_at)
		):
			arrow_released.emit(self, position, _strike_at)
	elif _strike_structure != &"":
		if (
			obstacles.has(_strike_structure)
			and _camp_hit_allowed()
			and position.distance_to(_strike_at) <= 24.0
			and _nav.grid.has_line_of_sight(position, _strike_at)
		):
			structure_strike.emit(self, _strike_structure, _damage)
	elif (
		_same_space(target)
		and target.distance_to(_strike_at) <= 11.0
		and position.distance_to(target) <= 24.0
		and _nav.grid.has_line_of_sight(position, target)
	):
		melee_strike.emit(self, _strike_at, _damage)
	_strike_structure = &""


func _walk(destination: Vector2, dt: float) -> bool:
	if position.distance_to(destination) < 0.001:
		return true
	var end := _nav.grid.world_to_cell(destination)
	_path_age -= dt
	if _goal != end or _path_age <= 0.0:
		_goal = end
		_path_age = 0.8
		_path = _nav.get_path(_nav.grid.world_to_cell(position), end)
		if not _path.is_empty():
			_path.pop_front()
	var distance_left := _speed * METRE * dt
	while distance_left > 0.0000001:
		if _path.is_empty() and _nav.grid.world_to_cell(position) != end:
			return false
		var at := destination if _path.is_empty() else _nav.grid.cell_to_world(_path.front())
		var next := position.move_toward(
			at, minf(distance_left, 8.0) if _low_frequency else distance_left
		)
		next = _nav.avoid_trunks(position, next, at, trees)
		if (
			not camp_order.is_empty()
			and camp_order.phase == "approach"
			and home.distance_to(next) > 48.0 * METRE
		):
			_path_age = 0.0
			return false
		if not _nav.grid.has_line_of_sight(position, next):
			_path_age = 0.0
			return false
		var travelled := position.distance_to(next)
		distance_left -= travelled
		if next != position:
			facing = position.direction_to(next)
			position = next
			_moving = true
		if not _path.is_empty() and position.distance_to(at) < 0.001:
			_path.pop_front()
		if (
			not _low_frequency
			or travelled <= 0.0000001
			or position.distance_to(destination) < 0.001
		):
			break
	return true


func _try_structure(goal: Vector2) -> void:
	if definition.definition_id == &"e_archer":
		return
	if not (
		_nav.get_path(_nav.grid.world_to_cell(position), _nav.grid.world_to_cell(goal)).is_empty()
	):
		_path_age = 0.0
		return
	var direction := position.direction_to(goal)
	for distance: int in range(2, mini(40, ceili(position.distance_to(goal))) + 1, 2):
		var at := position + direction * distance
		if _nav.grid.is_walkable(_nav.grid.world_to_cell(at)):
			continue
		for id: StringName in obstacles:
			for area: Rect2 in obstacles[id]:
				if not area.has_point(at):
					continue
				var contact := position.clamp(area.position, area.end)
				contact += contact.direction_to(position) * 0.1
				if (
					position.distance_to(contact) <= 24.0
					and _nav.grid.has_line_of_sight(position, contact)
				):
					_begin_warning(contact, id)
				return
		return


func _close_to_archer(target: Vector2) -> bool:
	return (
		definition.definition_id == &"e_archer"
		and _same_space(target)
		and position.distance_to(target) <= 3.0 * METRE
		and _nav.grid.has_line_of_sight(position, target)
		and (
			camp_order.is_empty()
			or (
				home.distance_to(target) <= 48.0 * METRE
				and (
					position.distance_to(target) <= 2.0 * METRE
					or facing.dot(position.direction_to(target)) >= cos(deg_to_rad(55.0))
				)
			)
		)
	)


func _backoff(target: Vector2, dt: float) -> void:
	var away := target.direction_to(position) if position != target else -facing
	for angle: float in [0.0, PI / 4.0, -PI / 4.0, PI / 2.0, -PI / 2.0]:
		var destination := position + away.rotated(angle) * (3.0 * METRE)
		if (
			home.distance_to(destination) <= 48.0 * METRE
			and not (
				_nav
				. get_path(_nav.grid.world_to_cell(position), _nav.grid.world_to_cell(destination))
				. is_empty()
			)
		):
			_walk(destination, dt)
			facing = position.direction_to(target)
			return


func _same_space(at: Vector2) -> bool:
	return (
		_nav.grid.space_at(_nav.grid.world_to_cell(at))
		== _nav.grid.space_at(_nav.grid.world_to_cell(home))
	)


func to_snapshot() -> Dictionary:
	return {
		"id": String(entity.instance_id),
		"species": String(definition.definition_id),
		"health": health,
		"phase": String(phase),
		"remaining": remaining,
		"recognition": _recognition,
		"lost": _lost,
		"facing": SnapshotCodec.encode_position(facing),
		"last_known": SnapshotCodec.encode_position(last_known),
		"strike": SnapshotCodec.encode_position(_strike_at),
		"strike_structure": String(_strike_structure),
		"camp_order": camp_order.duplicate(true)
	}


func restore(data: Dictionary) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_human_actor")
	if (
		data.get("id") != String(entity.instance_id)
		or data.get("species") != String(definition.definition_id)
		or (
			data.get("phase")
			not in ["rest", "search", "chase", "warning", "recover", "retreat", "return", "dead"]
		)
		or not data.get("strike_structure") is String
		or (data.strike_structure != "" and not ItemStack.valid_id(data.strike_structure))
	):
		return invalid
	for field: String in ["health", "remaining", "recognition", "lost"]:
		if not SurvivalState.finite_nonnegative(data.get(field)):
			return invalid
	var dir := SnapshotCodec.decode_position(data.get("facing"))
	var known := SnapshotCodec.decode_position(data.get("last_known"))
	var strike := SnapshotCodec.decode_position(data.get("strike"))
	if (
		not _valid_camp_order(data.get("camp_order"), String(data.phase), data.health)
		or (
			not data.camp_order.is_empty()
			and data.camp_order.phase == "return"
			and data.strike_structure != ""
		)
		or not dir.ok
		or not known.ok
		or not strike.ok
		or not is_equal_approx(dir.position.length_squared(), 1.0)
		or not _nav.grid.contains(_nav.grid.world_to_cell(known.position))
		or not _nav.grid.contains(_nav.grid.world_to_cell(strike.position))
		or data.health > definition.max_health
		or data.remaining > 12.0
		or (data.phase == "warning" and data.remaining > _windup)
		or (data.phase == "recover" and data.remaining > _recovery)
		or data.recognition > 0.4
		or data.lost > 4.0
		or (data.phase == "dead") != (data.health == 0.0)
		or not _same_space(entity.position)
		or not _same_space(known.position)
		or not _same_space(strike.position)
		or not _nav.grid.is_walkable(_nav.grid.world_to_cell(entity.position))
	):
		return invalid
	health = data.health
	camp_order = data.camp_order.duplicate(true)
	_camp_active = false
	_camp_permit = Callable()
	phase = StringName(data.phase)
	remaining = data.remaining
	_recognition = data.recognition
	_lost = data.lost
	facing = dir.position
	last_known = known.position
	_strike_at = strike.position
	_strike_structure = StringName(data.strike_structure)
	position = entity.position
	_path.clear()
	_path_age = 0.0
	if phase == &"warning" and remaining > 0.0:
		_sound.stream = _warning_sound()
		_sound.play(_windup - remaining)
	_update_visual()
	return OperationResult.success()


func show_remains() -> void:
	_remains = true
	entity.display_name = NAMES[definition.definition_id] + "残骸"
	_update_visual()


func _update_visual() -> void:
	var row := 1 if _moving else 0
	var column := int(_animation_time * (8.0 if _moving else 2.0)) % 6
	if phase == &"dead":
		row = 8 if _remains else 7
		column = 0
	elif _hurt_left > 0.0:
		row = 6
		column = mini(5, int((0.18 - _hurt_left) / 0.18 * 6.0))
	elif phase == &"warning":
		row = 3
		column = mini(5, int((_windup - remaining) / _windup * 6.0))
	elif phase == &"recover" and not _moving:
		var elapsed := _recovery - remaining
		row = 4 if elapsed < 0.15 else 5
		column = mini(5, int(elapsed / (0.15 if row == 4 else _recovery) * 6.0))
	elif _recognition > 0.0 and phase == &"rest":
		row = 2
	var direction := (
		(1 if facing.x < 0.0 else 2)
		if absf(facing.x) > absf(facing.y)
		else (3 if facing.y < 0.0 else 0)
	)
	_sprite.frame_coords = Vector2i(column, row * 4 + direction)
	_caption.text = (
		_warning_text()
		if phase == &"warning"
		else ("撤退" if phase == &"retreat" else ("搜索" if phase == &"search" else ""))
	)
	queue_redraw()


func _warning_text() -> String:
	return (
		"拉弓 · 即将射击"
		if definition.definition_id == &"e_archer"
		else ("蓄力重击！" if definition.definition_id == &"e_brute" else "挥棍！")
	)


func _warning_sound() -> AudioStream:
	return (
		BOW
		if definition.definition_id == &"e_archer"
		else (HEAVY if definition.definition_id == &"e_brute" else MELEE)
	)


func _draw() -> void:
	if phase == &"warning":
		var at := _strike_at - position
		draw_arc(at, 11.0, 0.0, TAU, 16, Color("e7b275"), 1.5)
		draw_line(Vector2.ZERO, at, Color("e7b275"), 1.0)
