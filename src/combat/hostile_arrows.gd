class_name HostileArrows
extends Node2D

const RANGE := 12.0 * WorldGrid.CELL_SIZE
const SPEED := 18.0 * WorldGrid.CELL_SIZE
var shots: Array[Dictionary] = []
var _combat: IslandCombat


func setup(combat: IslandCombat) -> void:
	_combat = combat


func release(actor: HumanScavenger, origin: Vector2, target: Vector2) -> void:
	if _combat.ecology.settling_old_time:
		return
	var direction := origin.direction_to(target)
	if direction == Vector2.ZERO:
		return
	var token := Crypto.new().generate_random_bytes(16)
	shots.append(
		{
			"id": StringName("arrow_hostile_" + token.hex_encode()),
			"owner": actor.entity.instance_id,
			"origin": origin,
			"direction": direction,
			"travelled": 0.0,
			"recoverable": token[0] % 2 == 0
		}
	)
	queue_redraw()


func advance(seconds: float) -> void:
	for index: int in range(shots.size() - 1, -1, -1):
		if _fly(shots[index], seconds):
			shots.remove_at(index)
	queue_redraw()


func _fly(shot: Dictionary, seconds: float) -> bool:
	var start: Vector2 = shot.origin + shot.direction * shot.travelled
	var distance := minf(SPEED * seconds, RANGE - shot.travelled)
	var end: Vector2 = start + shot.direction * distance
	var contact := BowCombat.Contact.new()
	if _combat._same_space(start, _combat._player.position):
		_combat.ranged._consider(
			contact,
			start,
			end,
			_combat._player.position,
			_combat._injuries.state.health,
			_combat.receive_hostile_arrow
		)
	distance = minf(distance, contact.distance)
	var previous := start
	for step: int in range(1, maxi(1, ceili(distance / 2.0)) + 1):
		var point: Vector2 = start + shot.direction * minf(step * 2.0, distance)
		var blocked := not _combat._nav.grid.has_line_of_sight(previous, point)
		for entity: WorldEntityState in _combat._world.entities.get_all():
			if (
				entity.kind == &"tree"
				and not entity.depleted
				and entity.position.distance_to(point) <= 4.0
			):
				blocked = true
				break
		if blocked:
			_combat.ranged._land(shot, previous)
			return true
		previous = point
	shot.travelled += distance
	if contact.hit.is_valid():
		contact.hit.call(16.0, shot.origin)
		_combat.ranged._land(shot, previous)
		return true
	if shot.travelled >= RANGE - 0.000001:
		_combat.ranged._land(shot, previous, false)
		return true
	return false


func to_snapshot() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for shot: Dictionary in shots:
		result.append(
			{
				"id": String(shot.id),
				"owner": String(shot.owner),
				"origin": SnapshotCodec.encode_position(shot.origin),
				"direction": SnapshotCodec.encode_position(shot.direction),
				"travelled": shot.travelled,
				"recoverable": shot.recoverable
			}
		)
	return result


# Only called on the candidate, after player arrows and all human identities are restored.
# gdlint: disable=max-returns
func restore(data: Variant) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_hostile_arrows")
	if not data is Array:
		return invalid
	var owners := {}
	for actor: HumanScavenger in _combat.humans:
		if actor.definition.definition_id == &"e_archer":
			owners[String(actor.entity.instance_id)] = true
	var seen := {}
	for shot: Dictionary in _combat.ranged.shots:
		seen[String(shot.id)] = true
	for row: Variant in data:
		if (
			not row is Dictionary
			or not ItemStack.valid_id(row.get("id"))
			or not String(row.id).begins_with("arrow_hostile_")
			or not row.get("owner") is String
			or not owners.has(row.owner)
			or seen.has(row.id)
			or _combat._inventory._has_instance(StringName(row.id))
			or _combat._world.entities.get_entity(StringName(row.id)) != null
			or not SurvivalState.finite_nonnegative(row.get("travelled"))
			or row.travelled >= RANGE
			or not row.get("recoverable") is bool
		):
			return invalid
		var origin := SnapshotCodec.decode_position(row.get("origin"))
		var direction := SnapshotCodec.decode_position(row.get("direction"))
		if (
			not origin.ok
			or not direction.ok
			or not is_equal_approx(direction.position.length_squared(), 1.0)
		):
			return invalid
		var at: Vector2 = origin.position + direction.position * row.travelled
		for point: Vector2 in [origin.position, at]:
			var cell := _combat._nav.grid.world_to_cell(point)
			if (
				not _combat._nav.grid.contains(cell)
				or _combat._nav.grid.space_at(cell) != &"surface"
			):
				return invalid
		seen[row.id] = true
		shots.append(
			{
				"id": StringName(row.id),
				"owner": StringName(row.owner),
				"origin": origin.position,
				"direction": direction.position,
				"travelled": float(row.travelled),
				"recoverable": row.recoverable
			}
		)
	queue_redraw()
	return OperationResult.success()


# gdlint: enable=max-returns


func _draw() -> void:
	for shot: Dictionary in shots:
		var point: Vector2 = shot.origin + shot.direction * shot.travelled
		draw_line(point - shot.direction * 6.0, point + shot.direction * 3.0, Color("#edbb84"), 1.0)
