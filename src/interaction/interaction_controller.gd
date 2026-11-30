class_name InteractionController
extends RefCounted

const RANGE: float = WorldGrid.INTERACTION_RANGE
const DISCOVERY_RANGE: float = 80.0
var world_state: WorldState
var grid: WorldGrid
var player: PlayerController
var input_blocked: bool = true
var completed_requests: int = 0
var extra_positions: Dictionary[StringName, Vector2] = {}
var cycled_id: StringName
var _cycle_cursor: Vector2
var _focused_id: StringName


func clear_focus() -> void:
	cycled_id = &""
	_focused_id = &""


func request_interact(target_id: StringName) -> OperationResult:
	if input_blocked:
		return OperationResult.failure(&"input_blocked")
	var target := world_state.entities.get_entity(target_id)
	if target == null:
		return OperationResult.failure(&"unknown_instance")
	if player.position.distance_to(_point(target)) > RANGE:
		return OperationResult.failure(&"out_of_range")
	if not grid.has_line_of_sight(player.position, _point(target)):
		return OperationResult.failure(&"occluded")
	completed_requests += 1
	# P2 inspects the real target; inventory and resource settlement are introduced by P4.
	return OperationResult.success()


func cycle_overlapping(direction: int, cursor_world: Vector2) -> bool:
	var candidates: Array[StringName] = []
	for entity: WorldEntityState in world_state.entities.get_all():
		if (
			entity.kind == &"fish_anchor"
			and (
				grid.occupied.has(grid.world_to_cell(entity.position))
				or grid.ruins.has(grid.world_to_cell(entity.position))
			)
		):
			continue
		if (
			_point(entity).distance_squared_to(cursor_world) <= 14.0 * 14.0
			and (
				_point(entity).distance_squared_to(player.position)
				<= DISCOVERY_RANGE * DISCOVERY_RANGE
			)
			and grid.has_line_of_sight(player.position, _point(entity))
		):
			candidates.append(entity.instance_id)
	if candidates.size() < 2:
		cycled_id = &""
		return false
	var current := nearest_target(cursor_world)
	var next := wrapi(candidates.find(current.instance_id) + direction, 0, candidates.size())
	cycled_id = candidates[next]
	_cycle_cursor = cursor_world
	return true


func nearest_target(cursor_world: Vector2) -> WorldEntityState:
	if cycled_id != &"":
		var held := world_state.entities.get_entity(cycled_id)
		if (
			held != null
			and cursor_world.distance_squared_to(_cycle_cursor) <= 16.0
			and player.position.distance_to(_point(held)) <= DISCOVERY_RANGE
			and grid.has_line_of_sight(player.position, _point(held))
		):
			return held
		cycled_id = &""
	var selected: WorldEntityState
	var nearest: float = INF
	for entity: WorldEntityState in world_state.entities.get_all():
		if (
			entity.kind == &"fish_anchor"
			and (
				grid.occupied.has(grid.world_to_cell(entity.position))
				or grid.ruins.has(grid.world_to_cell(entity.position))
			)
		):
			continue
		if (
			player.position.distance_to(_point(entity)) > DISCOVERY_RANGE
			or not grid.has_line_of_sight(player.position, _point(entity))
		):
			continue
		var cursor_distance := _point(entity).distance_to(cursor_world)
		# Deliberate pointing takes priority; otherwise retain the nearby focus.
		var distance := player.position.distance_to(_point(entity))
		if cursor_distance <= 14.0:
			distance = cursor_distance - DISCOVERY_RANGE * 2.0
		elif entity.instance_id == _focused_id:
			distance -= 12.0
		if (
			distance < nearest
			or (
				distance == nearest
				and entity.kind == &"ground_bag"
				and selected.kind in [&"interest", &"landmark"]
			)
		):
			nearest = distance
			selected = entity
	_focused_id = selected.instance_id if selected != null else &""
	return selected


func within_reach(entity: WorldEntityState) -> bool:
	return player.position.distance_to(_point(entity)) <= RANGE


func _point(entity: WorldEntityState) -> Vector2:
	var extra: Vector2 = extra_positions.get(entity.instance_id, entity.position)
	return (
		extra
		if (
			player.position.distance_squared_to(extra)
			< player.position.distance_squared_to(entity.position)
		)
		else entity.position
	)
