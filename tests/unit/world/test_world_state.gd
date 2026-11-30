extends "res://addons/gut/test.gd"


func test_snapshot_uses_json_values_and_restores_independent_entity_changes() -> void:
	var world := WorldState.new()
	var chest := WorldEntityState.new()
	chest.instance_id = &"箱子_01"
	chest.position = Vector2(10.5, -12.25)
	chest.display_name = "漂流箱"
	chest.opened = true
	assert_true(world.entities.register(chest).ok)
	var snapshot := world.to_snapshot()
	assert_true(snapshot.has("entities"))
	if not snapshot.has("entities"):
		return
	assert_typeof(snapshot.entities[0].id, TYPE_STRING)
	assert_typeof(snapshot.entities[0].position, TYPE_ARRAY)
	var restored := WorldState.new()
	assert_true(restored.restore_snapshot(JSON.parse_string(JSON.stringify(snapshot))).ok)
	var restored_chest := restored.entities.get_entity(chest.instance_id)
	assert_not_null(restored_chest)
	if restored_chest == null:
		return
	assert_eq(restored_chest.position, chest.position)
	assert_true(restored_chest.opened)
	restored_chest.depleted = true
	assert_false(chest.depleted)


func test_failed_restore_preserves_previous_state() -> void:
	var world := WorldState.new()
	var entity := WorldEntityState.new()
	entity.instance_id = &"retained"
	assert_true(world.entities.register(entity).ok)
	var before := world.to_snapshot()
	for bad: Dictionary in [
		{}, {"version": 1, "entities": [{"id": "bad"}]}, {"version": 1, "entities": [null]}
	]:
		assert_false(world.restore_snapshot(bad).ok)
		assert_eq(world.to_snapshot(), before)
		assert_same(world.entities.get_entity(&"retained"), entity)


func test_invalid_versions_return_failure_and_preserve_previous_world() -> void:
	var world := WorldState.new()
	var entity := WorldEntityState.new()
	entity.instance_id = &"retained"
	entity.position = Vector2(10.5, -12.25)
	entity.kind = &"supply_crate"
	entity.display_name = "已搜刮的漂流箱"
	entity.opened = true
	entity.depleted = true
	assert_true(world.entities.register(entity).ok)
	var before := world.to_snapshot()
	var invalid_snapshots: Array[Dictionary] = [{"entities": []}]
	for version: Variant in [false, true, [], {}, "1", null, NAN, INF, -INF, 0, 2, 1.5]:
		invalid_snapshots.append({"version": version, "entities": []})
	for snapshot: Dictionary in invalid_snapshots:
		var result: OperationResult = world.restore_snapshot(snapshot)
		assert_not_null(result, "Invalid version must return OperationResult: %s" % [snapshot])
		if result != null:
			assert_false(result.ok)
			assert_eq(result.code, &"invalid_world_snapshot")
		assert_eq(world.to_snapshot(), before)
		assert_same(world.entities.get_entity(entity.instance_id), entity)
		assert_eq(entity.instance_id, &"retained")


func test_integer_and_json_float_versions_restore_entity_identity() -> void:
	var world := WorldState.new()
	var entity := WorldEntityState.new()
	entity.instance_id = &"箱子_01"
	entity.position = Vector2(10.5, -12.25)
	assert_true(world.entities.register(entity).ok)
	var snapshot := world.to_snapshot()
	var json_snapshot: Dictionary = JSON.parse_string(JSON.stringify(snapshot))
	assert_typeof(snapshot.version, TYPE_INT)
	assert_typeof(json_snapshot.version, TYPE_FLOAT)
	assert_eq(json_snapshot.version, 1.0)
	for encoded: Dictionary in [snapshot, json_snapshot]:
		var restored := WorldState.new()
		var result: OperationResult = restored.restore_snapshot(encoded)
		assert_not_null(result)
		if result != null:
			assert_true(result.ok)
		assert_eq(restored.to_snapshot(), snapshot)
		var restored_entity := restored.entities.get_entity(entity.instance_id)
		assert_not_null(restored_entity)
		if restored_entity != null:
			assert_eq(restored_entity.instance_id, entity.instance_id)
			assert_ne(restored_entity, entity)


func test_restore_rejects_duplicate_identity_and_malformed_values_atomically() -> void:
	var world := WorldState.new()
	var entity := WorldEntityState.new()
	entity.instance_id = &"keep"
	entity.depleted = true
	assert_true(world.entities.register(entity).ok)
	var before := world.to_snapshot()
	var encoded: Dictionary = before.entities[0]
	var duplicate: Dictionary = before.duplicate(true)
	duplicate.entities.append(encoded.duplicate(true))
	assert_eq(world.restore_snapshot(duplicate).code, &"duplicate_instance")
	assert_eq(world.to_snapshot(), before)
	for malformed: Dictionary in [
		{"id": &"not_string"},
		{"id": ""},
		{"position": [1, INF]},
		{"position": [1]},
		{"opened": 1},
		{"depleted": "true"}
	]:
		var corrupted: Dictionary = before.duplicate(true)
		corrupted.entities[0].merge(malformed, true)
		assert_false(world.restore_snapshot(corrupted).ok)
		assert_eq(world.to_snapshot(), before)
		assert_same(world.entities.get_entity(&"keep"), entity)


func test_regrowth_deadline_survives_world_roundtrip_without_resetting_an_open_bag() -> void:
	var world := WorldState.new()
	var wood := WorldEntityState.new()
	wood.instance_id = &"wood_site"
	wood.kind = &"gather"
	world.entities.register(wood)
	var bag := WorldEntityState.new()
	bag.instance_id = &"bag"
	bag.opened = true
	world.entities.register(bag)
	world.mark_harvested(wood, 500.5)
	var snapshot: Dictionary = JSON.parse_string(JSON.stringify(world.to_snapshot()))
	assert_true(world.restore_snapshot(snapshot, 1910).ok)
	world.regrow_due(1940.0)
	assert_true(world.entities.get_entity(&"wood_site").depleted)
	world.regrow_due(1940.5)
	assert_false(world.entities.get_entity(&"wood_site").depleted)
	assert_true(world.entities.get_entity(&"bag").opened)
	var settled := world.to_snapshot()
	snapshot.entities[0].regrow_at = "tomorrow"
	assert_false(world.restore_snapshot(snapshot).ok)
	assert_eq(world.to_snapshot(), settled)
	snapshot.entities[0].erase("regrow_at")
	assert_true(world.restore_snapshot(snapshot, 2000).ok)
	world.regrow_due(3439.0)
	assert_true(world.entities.get_entity(&"wood_site").depleted)
	world.regrow_due(3440.0)
	assert_false(world.entities.get_entity(&"wood_site").depleted)
