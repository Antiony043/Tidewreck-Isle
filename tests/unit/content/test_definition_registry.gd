extends "res://addons/gut/test.gd"

const VALID_CATALOG: ContentCatalog = preload("res://tests/fixtures/content/valid_catalog.tres")
const BAD_RECIPE: RecipeDefinition = preload("res://tests/fixtures/content/bad_recipe.tres")


class RuntimeStack:
	extends RefCounted
	var definition: ItemDefinition
	var quantity: int


func test_duplicate_definition_id_is_rejected_without_replacement() -> void:
	var registry := DefinitionRegistry.new()
	var first: ItemDefinition = _item(&"wood")
	assert_true(registry.register(first).ok)
	var duplicate: ItemDefinition = first.duplicate()
	var result: OperationResult = registry.register(duplicate)
	assert_false(result.ok)
	assert_eq(result.code, &"duplicate_definition")
	assert_eq(result.changed_ids.size(), 0)
	assert_same(registry.get_definition(&"wood"), first)


func test_invalid_id_and_unsupported_resource_do_not_register() -> void:
	var registry := DefinitionRegistry.new()
	assert_eq(registry.register(_item(&"")).code, &"invalid_definition_id")
	assert_eq(registry.register(_item(&"  ")).code, &"invalid_definition_id")
	assert_eq(registry.register(Resource.new()).code, &"invalid_definition")
	assert_eq(registry.register(null).code, &"invalid_definition")
	assert_null(registry.get_definition(&""))
	assert_null(registry.get_definition(&"unknown"))


func test_weight_and_stack_limits_reject_invalid_numbers() -> void:
	var registry := DefinitionRegistry.new()
	for weight: float in [-1.0, INF, -INF, NAN]:
		var item: ItemDefinition = _item(&"bad_weight")
		item.unit_weight = weight
		assert_eq(registry.register(item).code, &"invalid_weight")
		assert_null(registry.get_definition(item.definition_id))
	for limit: int in [0, -1]:
		var item: ItemDefinition = _item(&"bad_stack")
		item.stack_limit = limit
		assert_eq(registry.register(item).code, &"invalid_stack_limit")
		assert_null(registry.get_definition(item.definition_id))
	var weightless: ItemDefinition = _item(&"weightless")
	weightless.unit_weight = 0.0
	assert_true(registry.register(weightless).ok)


func test_stack_limit_json_safe_integer_boundary_and_catalog_atomicity() -> void:
	var registry := DefinitionRegistry.new()
	var maximum: ItemDefinition = _item(&"maximum")
	maximum.stack_limit = 9007199254740991
	assert_true(registry.register(maximum).ok)
	assert_same(registry.get_definition(&"maximum"), maximum)
	var unsafe: ItemDefinition = _item(&"unsafe")
	unsafe.stack_limit = 9007199254740992
	var result: OperationResult = registry.register(unsafe)
	assert_eq(result.code, &"invalid_stack_limit")
	assert_eq(result.changed_ids.size(), 0)
	assert_null(registry.get_definition(&"unsafe"))
	var catalog_registry := DefinitionRegistry.new()
	assert_true(catalog_registry.register(maximum).ok)
	var catalog := ContentCatalog.new()
	catalog.definitions = [_item(&"unpublished"), unsafe]
	result = catalog_registry.load_catalog(catalog)
	assert_eq(result.code, &"invalid_stack_limit")
	assert_eq(result.changed_ids.size(), 0)
	assert_null(catalog_registry.get_definition(&"unpublished"))
	assert_null(catalog_registry.get_definition(&"unsafe"))
	assert_same(catalog_registry.get_definition(&"maximum"), maximum)


func test_catalog_resolves_forward_references() -> void:
	var registry := DefinitionRegistry.new()
	var result: OperationResult = registry.load_catalog(VALID_CATALOG)
	assert_true(result.ok)
	assert_eq(result.code, &"ok")
	assert_eq(result.changed_ids.size(), VALID_CATALOG.definitions.size())
	for definition: Definition in VALID_CATALOG.definitions:
		assert_same(registry.get_definition(definition.definition_id), definition)
	assert_true(registry.get_definition(&"clean_water") is LiquidDefinition)
	assert_false(registry.get_definition(&"clean_water") is ItemDefinition)


func test_unknown_recipe_does_not_change_existing_registry() -> void:
	var registry := DefinitionRegistry.new()
	var wood: ItemDefinition = _item(&"wood")
	assert_true(registry.register(wood).ok)
	var result: OperationResult = registry.register(BAD_RECIPE)
	assert_false(result.ok)
	assert_eq(result.code, &"unknown_definition")
	assert_eq(result.changed_ids.size(), 0)
	assert_same(registry.get_definition(&"wood"), wood)
	assert_null(registry.get_definition(BAD_RECIPE.definition_id))


func test_bad_catalog_is_atomic_even_after_valid_entries() -> void:
	var registry := DefinitionRegistry.new()
	var existing: ItemDefinition = _item(&"existing")
	assert_true(registry.register(existing).ok)
	var catalog := ContentCatalog.new()
	catalog.definitions = [_item(&"wood"), BAD_RECIPE]
	assert_eq(registry.load_catalog(catalog).code, &"unknown_definition")
	assert_same(registry.get_definition(&"existing"), existing)
	assert_null(registry.get_definition(&"wood"))
	assert_null(registry.get_definition(BAD_RECIPE.definition_id))


func test_catalog_duplicates_and_invalid_entries_leave_no_partial_load() -> void:
	var registry := DefinitionRegistry.new()
	var catalog := ContentCatalog.new()
	catalog.definitions = [_item(&"wood"), _item(&"wood")]
	assert_eq(registry.load_catalog(catalog).code, &"duplicate_definition")
	assert_null(registry.get_definition(&"wood"))
	catalog.definitions = [_item(&"wood"), Resource.new()]
	assert_eq(registry.load_catalog(catalog).code, &"invalid_definition")
	assert_null(registry.get_definition(&"wood"))
	assert_eq(registry.load_catalog(null).code, &"invalid_catalog")


func test_materials_and_output_must_reference_items() -> void:
	var registry := DefinitionRegistry.new()
	assert_true(registry.load_catalog(VALID_CATALOG).ok)
	var recipe: RecipeDefinition = _recipe()
	recipe.materials = {&"clean_water": 1}
	assert_eq(registry.register(recipe).code, &"invalid_reference_type")
	recipe.materials = {&"wood": 1}
	recipe.output_definition_id = &"clean_water"
	assert_eq(registry.register(recipe).code, &"invalid_reference_type")
	recipe.output_definition_id = &"missing"
	assert_eq(registry.register(recipe).code, &"unknown_definition")
	var building := BuildingDefinition.new()
	building.definition_id = &"bad_building"
	building.materials = {&"missing": 1}
	assert_eq(registry.register(building).code, &"unknown_definition")
	building.materials = {&"r_rope": 1}
	assert_eq(registry.register(building).code, &"invalid_reference_type")
	assert_null(registry.get_definition(&"new_recipe"))
	assert_null(registry.get_definition(&"bad_building"))


func test_recipe_requires_positive_quantities_and_finite_duration() -> void:
	var registry := DefinitionRegistry.new()
	assert_true(registry.load_catalog(VALID_CATALOG).ok)
	var recipe: RecipeDefinition = _recipe()
	for quantity: int in [0, -1]:
		recipe.materials = {&"wood": quantity}
		assert_eq(registry.register(recipe).code, &"invalid_quantity")
		recipe.materials = {&"wood": 1}
		recipe.output_quantity = quantity
		assert_eq(registry.register(recipe).code, &"invalid_quantity")
	recipe.output_quantity = 1
	for duration: float in [0.0, -1.0, INF, NAN]:
		recipe.duration_game_minutes = duration
		assert_eq(registry.register(recipe).code, &"invalid_duration")
	assert_null(registry.get_definition(recipe.definition_id))


func test_building_requires_valid_dimensions_health_and_materials() -> void:
	var registry := DefinitionRegistry.new()
	var building := BuildingDefinition.new()
	building.definition_id = &"bad_building"
	building.footprint = Vector2i(0, 1)
	assert_eq(registry.register(building).code, &"invalid_footprint")
	building.footprint = Vector2i.ONE
	building.max_health = INF
	assert_eq(registry.register(building).code, &"invalid_health")
	building.max_health = 180.0
	building.duration_game_minutes = NAN
	assert_eq(registry.register(building).code, &"invalid_duration")
	building.duration_game_minutes = 5.0
	building.materials = {&"wood": 0}
	assert_eq(registry.register(building).code, &"invalid_quantity")
	assert_null(registry.get_definition(building.definition_id))


func test_enemy_and_quest_references_are_validated() -> void:
	var registry := DefinitionRegistry.new()
	assert_true(registry.register(_item(&"wood")).ok)
	var enemy := EnemyDefinition.new()
	enemy.definition_id = &"test_enemy"
	enemy.max_health = -1.0
	assert_eq(registry.register(enemy).code, &"invalid_health")
	enemy.max_health = 10.0
	enemy.drops = {&"missing": 1}
	assert_eq(registry.register(enemy).code, &"unknown_definition")
	enemy.drops = {&"wood": 1}
	assert_true(registry.register(enemy).ok)
	var quest := QuestDefinition.new()
	quest.definition_id = &"test_quest"
	quest.prerequisite_ids = [&"missing"]
	assert_eq(registry.register(quest).code, &"unknown_definition")
	quest.prerequisite_ids = [&"wood"]
	assert_eq(registry.register(quest).code, &"invalid_reference_type")
	quest.prerequisite_ids = []
	assert_true(registry.register(quest).ok)


func test_production_catalog_uses_gdd_minimum_values() -> void:
	var registry := DefinitionRegistry.new()
	var catalog: ContentCatalog = load("res://data/catalog.tres")
	assert_true(registry.load_catalog(catalog).ok)
	var wood: ItemDefinition = registry.get_definition(&"wood") as ItemDefinition
	var fiber: ItemDefinition = registry.get_definition(&"fiber") as ItemDefinition
	var fire: BuildingDefinition = registry.get_definition(&"b_firepit") as BuildingDefinition
	var rope: RecipeDefinition = registry.get_definition(&"r_rope") as RecipeDefinition
	assert_not_null(wood)
	assert_not_null(fiber)
	assert_not_null(fire)
	assert_not_null(rope)
	if wood == null or fiber == null or fire == null or rope == null:
		return
	assert_eq(wood.unit_weight, 0.5)
	assert_eq(wood.stack_limit, 20)
	assert_eq(fiber.unit_weight, 0.05)
	assert_eq(fire.materials, {&"wood": 4, &"stone": 6})
	assert_eq(fire.duration_game_minutes, 5.0)
	assert_eq(fire.footprint, Vector2i.ONE)
	assert_eq(fire.max_health, 180.0)
	assert_eq(rope.materials, {&"fiber": 4})
	assert_eq(rope.output_definition_id, &"rope")
	assert_eq(rope.output_quantity, 1)
	assert_eq(rope.duration_game_minutes, 4.0)


func test_runtime_quantities_do_not_mutate_shared_content() -> void:
	var registry := DefinitionRegistry.new()
	assert_true(registry.load_catalog(VALID_CATALOG).ok)
	var wood: ItemDefinition = registry.get_definition(&"wood") as ItemDefinition
	assert_not_null(wood)
	if wood == null:
		return
	var first := RuntimeStack.new()
	first.definition = wood
	first.quantity = 4
	var second := RuntimeStack.new()
	second.definition = wood
	second.quantity = 9
	first.quantity -= 2
	assert_eq(first.quantity, 2)
	assert_eq(second.quantity, 9)
	assert_same(first.definition, second.definition)
	assert_eq(wood.unit_weight, 0.5)
	assert_eq(wood.stack_limit, 20)
	assert_eq(wood.definition_id, &"wood")
	assert_false(_has_property(wood, &"quantity"))


func _item(id: StringName) -> ItemDefinition:
	var item := ItemDefinition.new()
	item.definition_id = id
	item.unit_weight = 0.5
	item.stack_limit = 20
	return item


func _recipe() -> RecipeDefinition:
	var recipe := RecipeDefinition.new()
	recipe.definition_id = &"new_recipe"
	recipe.materials = {&"wood": 1}
	recipe.output_definition_id = &"rope"
	return recipe


func _has_property(resource: Resource, name: StringName) -> bool:
	for property: Dictionary in resource.get_property_list():
		if property.name == name:
			return true
	return false
