class_name BayRaider
extends Sprite2D

const HUMAN_TEXTURE := preload("res://assets/sprites/characters/human_scavenger.svg")
const DOG_TEXTURE := preload("res://assets/sprites/animals/wild_dog.svg")

var dog := false
var health := 65.0
var attack_allowed := true
var waiting_at: Vector2
var cooldown := 0.0
var windup := 0.0
var aimed_at_player := false
var strike_at := Vector2.ZERO
var interest := Vector2.ZERO
var attention := 0.0
## Shared live geometry owned by BaySignal; enemies never mutate facility state.
var barricades: Dictionary[StringName, Rect2] = {}
## Lit lamp entrances, shared by BaySignal and rebuilt from actual facilities on load.
var lamps: Dictionary[StringName, Vector2] = {}
var strike_barricade: StringName = &""
var _nav: NavigationService
var _spawn: Vector2
var _path: Array[Vector2i] = []
var _goal := Vector2i.MAX
var _path_age := 0.0
var _moving := false
var _walk_distance := 0.0
var _visual_facing := Vector2.DOWN
var _hurt_left := 0.0


func setup(is_dog: bool, at: Vector2, nav: NavigationService) -> void:
	dog = is_dog
	health = 45.0 if dog else 65.0
	texture = DOG_TEXTURE if dog else HUMAN_TEXTURE
	hframes = 6
	vframes = 36
	offset = Vector2(0, -9 if dog else -12)
	flip_h = false
	_moving = false
	_walk_distance = 0.0
	_visual_facing = Vector2.DOWN
	_hurt_left = 0.0
	position = at
	_spawn = at
	waiting_at = at
	_nav = nav
	_update_visual()


func hear(at: Vector2, radius: float) -> void:
	if position.distance_to(at) <= radius * WorldGrid.CELL_SIZE:
		interest = at
		attention = 4.0


func receive_hit(amount: float, _origin: Vector2) -> void:
	health = maxf(0, health - amount)
	_hurt_left = 0.18
	if health <= 0:
		hide()
	_update_visual()


func can_see_player(at: Vector2) -> bool:
	return (
		position.distance_squared_to(at) <= pow(16.0 * WorldGrid.CELL_SIZE, 2)
		and _nav.grid.has_line_of_sight(position, at)
	)


## Returns the target struck after the visible wind-up; a moving player can dodge.
func step(dt: float, player_at: Vector2, fire_door: Vector2, low_frequency := false) -> StringName:
	_moving = false
	var struck := _step_rules(dt, player_at, fire_door, low_frequency)
	_hurt_left = maxf(0.0, _hurt_left - dt)
	_update_visual()
	return struck


# gdlint: disable=max-returns
func _step_rules(
	dt: float, player_at: Vector2, fire_door: Vector2, low_frequency: bool
) -> StringName:
	if health <= 0.0 or not visible:
		return &""
	cooldown = maxf(0, cooldown - dt)
	if cooldown < 0.000000001:
		cooldown = 0.0
	if health < (9.0 if dog else 13.0):
		windup = 0.0
		strike_barricade = &""
		_walk(_spawn, dt)
		if position.distance_to(_spawn) < 8:
			hide()
		return &""
	var sees_player := not low_frequency and can_see_player(player_at)
	if windup > 0.0:
		windup = maxf(0, windup - dt)
		if windup > 0.000000001:
			return &""
		windup = 0.0
		return _finish_strike(player_at, fire_door)
	attention = maxf(0.0, attention - dt)
	var goal := player_at if sees_player else (interest if attention > 0 else fire_door)
	if not attack_allowed and sees_player:
		_walk(waiting_at, dt)
		return &""
	var watching_lamp := false
	if not dog and not sees_player and attention <= 0.0:
		var nearest := pow(16.0 * WorldGrid.CELL_SIZE, 2)
		for at: Vector2 in lamps.values():
			var distance := position.distance_squared_to(at)
			if distance <= nearest and _nav.grid.has_line_of_sight(position, at):
				nearest = distance
				goal = at
				watching_lamp = true
	var barrier := _blocking_barricade(goal)
	if barrier != &"":
		if cooldown <= 0.0:
			strike_barricade = barrier
			aimed_at_player = false
			strike_at = _barricade_point(barricades[barrier])
			windup = 0.6 if dog else 0.9
			queue_redraw()
		return &""
	if position.distance_to(goal) > (3 * WorldGrid.CELL_SIZE if watching_lamp else 17):
		_walk(goal, dt)
	elif not watching_lamp and cooldown <= 0 and (sees_player or attention <= 0):
		aimed_at_player = sees_player
		strike_at = goal
		windup = 0.6 if dog else 0.9
		queue_redraw()
	return &""


func _finish_strike(player_at: Vector2, fire_door: Vector2) -> StringName:
	queue_redraw()
	cooldown = 2.0 if dog else 3.0
	var id := strike_barricade
	strike_barricade = &""
	if id != &"" and not barricades.has(id):
		return &""
	var target := (
		_barricade_point(barricades[id])
		if id != &""
		else (player_at if aimed_at_player else fire_door)
	)
	if (
		target.distance_to(strike_at) <= 11.0
		and position.distance_to(target) <= 24.0
		and _nav.grid.has_line_of_sight(position, target)
	):
		return id if id != &"" else (&"player" if aimed_at_player else &"fire")
	return &""


func _blocking_barricade(goal: Vector2) -> StringName:
	if barricades.is_empty():
		return &""
	if not _path.is_empty() and _nav.grid.is_walkable(_path.front()):
		return &""
	var direction := position.direction_to(goal)
	for distance: int in range(2, mini(40, ceili(position.distance_to(goal))) + 1, 2):
		var point := position + direction * distance
		if _nav.grid.is_walkable(_nav.grid.world_to_cell(point)):
			continue
		# Only the first solid tile matters; a rock face cannot be attacked through.
		for id: StringName in barricades:
			if barricades[id].has_point(point):
				var surface := _barricade_point(barricades[id])
				return (
					id
					if (
						position.distance_to(surface) <= 24
						and _nav.grid.has_line_of_sight(position, surface)
					)
					else &""
				)
		return &""
	return &""


func _barricade_point(area: Rect2) -> Vector2:
	var surface := position.clamp(area.position, area.end)
	return surface + surface.direction_to(position) * 0.1


func _walk(target: Vector2, dt: float) -> void:
	var end := _nav.grid.world_to_cell(target)
	_path_age -= dt
	if _path_age <= 0 or _goal != end:
		_goal = end
		_path_age = 0.8
		_path = _nav.get_path(_nav.grid.world_to_cell(position), end)
		if not _path.is_empty():
			_path.pop_front()
	var distance := (2.8 if dog else 2.2) * WorldGrid.CELL_SIZE * dt
	while distance > 0.001:
		if _path.is_empty() and _nav.grid.world_to_cell(position) != end:
			return
		var point := target if _path.is_empty() else _nav.grid.cell_to_world(_path.front())
		if not _nav.grid.is_walkable(_nav.grid.world_to_cell(point)):
			_path.clear()
			_path_age = 0.0
			return
		var delta := point - position
		var before := position
		position = position.move_toward(point, distance)
		var moved := position - before
		if moved != Vector2.ZERO:
			_moving = true
			_walk_distance += moved.length()
			_visual_facing = moved.normalized()
		distance -= delta.length()
		if not position.is_equal_approx(point) or _path.is_empty():
			return
		_path.pop_front()


func to_snapshot() -> Dictionary:
	return {
		"dog": dog,
		"at": SnapshotCodec.encode_position(position),
		"spawn": SnapshotCodec.encode_position(_spawn),
		"interest": SnapshotCodec.encode_position(interest),
		"attention": attention,
		"hp": health,
		"cooldown": cooldown,
		"windup": windup,
		"barricade": String(strike_barricade),
		"player": aimed_at_player,
		"strike": SnapshotCodec.encode_position(strike_at),
		"visible": visible
	}


func restore(row: Variant, is_dog: bool, nav: NavigationService) -> bool:
	if (
		not row is Dictionary
		or row.get("dog") != is_dog
		or not row.get("player") is bool
		or not row.get("visible") is bool
	):
		return false
	var at := SnapshotCodec.decode_position(row.get("at"))
	var spawn := SnapshotCodec.decode_position(row.get("spawn"))
	var heard := SnapshotCodec.decode_position(row.get("interest"))
	var strike := SnapshotCodec.decode_position(row.get("strike"))
	var barrier: Variant = row.get("barricade", "")
	if (
		not strike.ok
		or not barrier is String
		or (barrier != "" and (not ItemStack.valid_id(barrier) or row.player))
		or not heard.ok
		or not SurvivalState.finite_nonnegative(row.get("attention"))
		or row.attention > 4.0
		or not at.ok
		or not spawn.ok
		or not nav.grid.is_walkable(nav.grid.world_to_cell(at.position))
		or not nav.grid.contains(nav.grid.world_to_cell(spawn.position))
	):
		return false
	if (
		not SurvivalState.finite_nonnegative(row.get("hp"))
		or row.hp > (45 if is_dog else 65)
		or not SurvivalState.finite_nonnegative(row.get("cooldown"))
		or row.cooldown > 3.0
		or not SurvivalState.finite_nonnegative(row.get("windup"))
		or row.windup > 0.9
		or (barrier != "" and row.windup <= 0.0)
	):
		return false
	setup(is_dog, spawn.position, nav)
	position = at.position
	interest = heard.position
	attention = row.attention
	health = row.hp
	cooldown = row.cooldown
	windup = row.windup
	aimed_at_player = row.player
	strike_at = strike.position
	strike_barricade = StringName(barrier)
	visible = row.visible
	_update_visual()
	return true


func _update_visual() -> void:
	var row := 1 if _moving else 0
	var column := int(_walk_distance / 4.0) % 6 if _moving else 0
	var facing := _visual_facing
	if windup > 0.0 or (cooldown > 0.0 and not _moving):
		# A locked strike is presentation input, never a new perception direction.
		facing = position.direction_to(strike_at)
	if _hurt_left > 0.0:
		row = 6
		column = clampi(int((0.18 - _hurt_left) / 0.18 * 6.0), 0, 5)
	elif windup > 0.0:
		var duration := 0.6 if dog else 0.9
		row = 3
		column = clampi(int((duration - windup) / duration * 6.0), 0, 5)
	elif cooldown > 0.0 and not _moving:
		var duration := 2.0 if dog else 3.0
		var elapsed := maxf(0.0, duration - cooldown)
		row = 4 if elapsed < 0.15 else 5
		column = mini(5, int(elapsed / (0.15 if row == 4 else duration) * 6.0))
	var direction := (
		(1 if facing.x < 0.0 else 2)
		if absf(facing.x) > absf(facing.y)
		else (3 if facing.y < 0.0 else 0)
	)
	flip_h = false
	frame_coords = Vector2i(column, row * 4 + direction)
	queue_redraw()


func _draw() -> void:
	var sprite_top := get_rect().position.y
	if windup > 0:
		var target := strike_at - position
		draw_arc(target, 10, 0, TAU, 14, Color("#e7a260"), 1)
		draw_line(Vector2.ZERO, target, Color("#e7a260"), 1)
		draw_rect(Rect2(-1, sprite_top - 12, 2, 5), Color("#ffd774"))
		draw_rect(Rect2(-1, sprite_top - 6, 2, 1), Color("#ffd774"))
	if health < (45.0 if dog else 65.0):
		draw_rect(Rect2(-7, sprite_top - 4, 14, 2), Color("#413c33"))
		draw_rect(
			Rect2(-7, sprite_top - 4, 14 * health / (45.0 if dog else 65.0), 2), Color("#e38b60")
		)
