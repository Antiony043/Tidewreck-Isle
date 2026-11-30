extends "res://addons/gut/test.gd"


func test_duplicate_ids_are_rejected_and_unregister_releases_identity() -> void:
	var registry := EntityRegistry.new()
	var first := WorldEntityState.new()
	first.instance_id = &"chest_01"
	var duplicate := WorldEntityState.new()
	duplicate.instance_id = first.instance_id
	assert_true(registry.register(first).ok)
	assert_eq(registry.register(duplicate).code, &"duplicate_instance")
	assert_same(registry.get_entity(first.instance_id), first)
	assert_eq(registry.get_all().size(), 1)
	assert_true(registry.unregister(first.instance_id).ok)
	assert_null(registry.get_entity(first.instance_id))
	assert_eq(registry.unregister(first.instance_id).code, &"unknown_instance")
	assert_true(registry.register(duplicate).ok)


func test_invalid_entities_do_not_register() -> void:
	var registry := EntityRegistry.new()
	assert_eq(registry.register(null).code, &"invalid_instance")
	assert_eq(registry.register(WorldEntityState.new()).code, &"invalid_instance")
	assert_eq(registry.get_all().size(), 0)
