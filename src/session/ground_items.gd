class_name GroundItems
extends Node2D

const TEXTURE: Texture2D = preload("res://assets/sprites/tiles/ground_bag.svg")
const MARKER_MINUTES := 1440.0
const MERGE_DISTANCE := 32.0
var _session: GameSession
var _created: Dictionary[StringName, float] = {}
var _sprites: Dictionary[StringName, Sprite2D] = {}


func attach(session: GameSession) -> OperationResult:
	if session == null or session.supplies == null:
		return OperationResult.failure(&"not_started")
	_session = session
	z_index = 1
	z_as_relative = false
	return OperationResult.success()


func drop_from_pack(item_id: StringName, quantity: int) -> OperationResult:
	var permitted := _can_manage()
	if (
		not permitted
		or not _session.grid.is_walkable(_session.grid.world_to_cell(_session.player.position))
	):
		return OperationResult.failure(&"blocked_position" if permitted else &"input_blocked")
	var inventory := _session.supplies.inventory
	var id := StringName("ground_bag_" + Crypto.new().generate_random_bytes(16).hex_encode())
	var bag := InventoryState.new()
	bag.container_id = id
	bag.soft_weight_limit_kg = 0.0
	var result := inventory.register_inventory(bag)
	if not result.ok:
		return result
	var entity := WorldEntityState.new()
	entity.instance_id = id
	entity.kind = &"ground_bag"
	entity.display_name = "地面袋"
	entity.position = _session.player.position
	entity.opened = true
	result = _session.world_state.entities.register(entity)
	if not result.ok:
		inventory.remove_empty_container(id)
		return result
	result = inventory.transfer(&"pack", id, item_id, quantity)
	if not result.ok:
		_session.world_state.entities.unregister(id)
		inventory.remove_empty_container(id)
		return result
	_created[id] = _session.world_clock.game_minutes
	_show(entity)
	_session.interaction.clear_focus()
	result.changed_ids.push_front(id)
	return result


func merge_available(source_id: StringName, target_id: StringName) -> OperationResult:
	if not _can_manage():
		return OperationResult.failure(&"input_blocked")
	if source_id == target_id:
		return OperationResult.failure(&"self_transfer")
	if not _created.has(source_id) or not _created.has(target_id):
		return OperationResult.failure(&"unknown_instance")
	var source := _session.world_state.entities.get_entity(source_id)
	var target := _session.world_state.entities.get_entity(target_id)
	for entity: WorldEntityState in [source, target]:
		var access := _reach(entity)
		if not access.ok:
			return access
	if source.position.distance_to(target.position) > MERGE_DISTANCE:
		return OperationResult.failure(&"out_of_range")
	var result := _session.supplies.inventory.transfer_all(source_id, target_id)
	if result.ok:
		reclaim_empty(source_id)
		result.changed_ids.push_front(target_id)
		result.changed_ids.append(source_id)
	return result


func reclaim_empty(id: StringName) -> bool:
	if not _created.has(id):
		return false
	var inventory := _session.supplies.inventory
	if not inventory.get_inventory(id).stacks.is_empty() or _referenced(id):
		return false
	var result := inventory.remove_empty_container(id)
	if not result.ok:
		return false
	_session.world_state.entities.unregister(id)
	_created.erase(id)
	var sprite: Sprite2D = _sprites[id]
	sprite.free()
	_sprites.erase(id)
	_session.interaction.clear_focus()
	if _session.selected_target == id:
		_session.selected_target = &""
	return true


func to_snapshot() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for id: StringName in _created:
		rows.append({"id": String(id), "created_at": _created[id]})
	return rows


func restore(rows: Variant, game_minute: float) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_ground_bags")
	if not rows is Array or not is_finite(game_minute) or game_minute < 0.0:
		return invalid
	var candidate: Dictionary[StringName, float] = {}
	var pattern := RegEx.create_from_string("^ground_bag_[0-9a-f]{32}$")
	for row: Variant in rows:
		if (
			not row is Dictionary
			or row.size() != 2
			or not row.get("id") is String
			or pattern.search(row.id) == null
			or candidate.has(StringName(row.id))
			or not ItemStack.finite_number(row.get("created_at"))
			or row.created_at < 0.0
			or row.created_at > game_minute
		):
			return invalid
		var id := StringName(row.id)
		var entity := _session.world_state.entities.get_entity(id)
		var inventory := _session.supplies.inventory.get_inventory(id)
		if (
			entity == null
			or entity.kind != &"ground_bag"
			or not entity.opened
			or entity.depleted
			or entity.regrow_at != -1.0
			or not entity.position.is_finite()
			or inventory == null
			or inventory.slot_limit != 24
			or inventory.soft_weight_limit_kg != 0.0
		):
			return invalid
		candidate[id] = float(row.created_at)
	for entity: WorldEntityState in _session.world_state.entities.get_all():
		if entity.kind == &"ground_bag" and not candidate.has(entity.instance_id):
			return invalid
	for inventory: Dictionary in _session.supplies.inventory.to_snapshot().inventories:
		if (
			String(inventory.container_id).begins_with("ground_bag_")
			and not candidate.has(StringName(inventory.container_id))
		):
			return invalid
	_created = candidate
	for sprite: Sprite2D in _sprites.values():
		sprite.free()
	_sprites.clear()
	for entity: WorldEntityState in references():
		_show(entity)
	return OperationResult.success()


func references() -> Array[WorldEntityState]:
	var entities: Array[WorldEntityState] = []
	for id: StringName in _created:
		entities.append(_session.world_state.entities.get_entity(id))
	return entities


func validate_positions() -> bool:
	for entity: WorldEntityState in references():
		if not _session.grid.is_walkable(_session.grid.world_to_cell(entity.position)):
			return false
	return true


func marker_entries(space: StringName, now: float) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for entity: WorldEntityState in references():
		var cell := _session.grid.world_to_cell(entity.position)
		if (
			_session.grid.space_at(cell) == space
			and now < _created[entity.instance_id] + MARKER_MINUTES
		):
			entries.append(
				{
					"id": entity.instance_id,
					"cell": cell,
					"title": "地面袋",
					"description": "物品保留在原地 · 24小时后仅隐藏地图标记"
				}
			)
	return entries


func nearby_entries(target_id: StringName) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	if not _created.has(target_id):
		return entries
	var target := _session.world_state.entities.get_entity(target_id)
	if not _reach(target).ok:
		return entries
	for entity: WorldEntityState in references():
		if (
			entity.instance_id == target_id
			or entity.position.distance_to(target.position) > MERGE_DISTANCE
			or not _reach(entity).ok
		):
			continue
		entries.append(
			{
				"id": entity.instance_id,
				"name": entity.display_name,
				"slots":
				_session.supplies.inventory.get_inventory(entity.instance_id).stacks.size(),
				"distance_m": entity.position.distance_to(target.position) / WorldGrid.CELL_SIZE
			}
		)
	return entries


func _can_manage() -> bool:
	return (
		_session._inventory_panel.visible
		and not _session.manual_paused
		and not _session.focus_paused
		and not _session.external_input_blocked
		and not _session._closing
		and _session.survival_state.health > 0.0
	)


func _reach(entity: WorldEntityState) -> OperationResult:
	var grid := _session.grid
	if (
		_session.player.position.distance_to(entity.position) > InteractionController.RANGE
		or (
			grid.space_at(grid.world_to_cell(_session.player.position))
			!= grid.space_at(grid.world_to_cell(entity.position))
		)
	):
		return OperationResult.failure(&"out_of_range")
	return (
		OperationResult.success()
		if grid.has_line_of_sight(_session.player.position, entity.position)
		else OperationResult.failure(&"occluded")
	)


func _referenced(id: StringName) -> bool:
	var active := _session.supplies.active
	if active != null and not active.settled and _action_references(active.to_snapshot(), id):
		return true
	var snapshot := _session.supplies.locks.to_snapshot()
	for action: Dictionary in snapshot.actions:
		if (
			not action.settled
			and snapshot.inventory.reservations.has(action.action_id)
			and _action_references(action, id)
		):
			return true
	return false


func _action_references(action: Dictionary, id: StringName) -> bool:
	if action.target_instance_id == String(id) or String(id) in action.parameters.values():
		return true
	for line: Dictionary in action.reservations:
		if line.source_container_id == String(id):
			return true
	return false


func _show(entity: WorldEntityState) -> void:
	var sprite := Sprite2D.new()
	sprite.name = String(entity.instance_id)
	sprite.texture = TEXTURE
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.position = entity.position + Vector2(0, -5)
	add_child(sprite)
	_sprites[entity.instance_id] = sprite
