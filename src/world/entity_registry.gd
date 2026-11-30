class_name EntityRegistry
extends RefCounted

var _entities: Dictionary[StringName, WorldEntityState] = {}


func register(entity: WorldEntityState) -> OperationResult:
	if (
		entity == null
		or String(entity.instance_id).strip_edges().is_empty()
		or not entity.position.is_finite()
	):
		return OperationResult.failure(&"invalid_instance")
	if _entities.has(entity.instance_id):
		return OperationResult.failure(&"duplicate_instance")
	_entities[entity.instance_id] = entity
	return OperationResult.success([entity.instance_id])


func unregister(id: StringName) -> OperationResult:
	if not _entities.has(id):
		return OperationResult.failure(&"unknown_instance")
	_entities.erase(id)
	return OperationResult.success([id])


func get_entity(id: StringName) -> WorldEntityState:
	return _entities.get(id)


func get_all() -> Array[WorldEntityState]:
	return _entities.values()
