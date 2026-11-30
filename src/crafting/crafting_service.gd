class_name CraftingService
extends RefCounted

const MAX_BATCHES := 99
const HAND_RECIPES: Array[StringName] = [
	&"r_stone_knife",
	&"r_drill",
	&"r_stone_axe",
	&"r_spear",
	&"r_rope",
	&"r_bandage",
	&"r_splint",
	&"r_decoy",
	&"r_bait",
	&"r_arrow",
	&"r_torch",
	&"r_bait_spoiled"
]
const FIRE_RECIPES: Array[StringName] = [
	&"r_pot", &"r_shellfish", &"r_boil", &"r_meat", &"r_stew", &"r_tea", &"r_fish"
]
const BENCH_RECIPES: Array[StringName] = [&"r_battery", &"r_repair_light", &"r_repair_cloth"]
const WORKBENCH_RECIPES: Array[StringName] = [
	&"r_pickaxe",
	&"r_cloth",
	&"r_salve",
	&"r_scent",
	&"r_cloak",
	&"r_vest",
	&"r_pack",
	&"r_bow",
	&"r_lantern",
	&"r_metal_axe",
	&"r_machete"
]
const CLOTH_REPAIR_ITEMS: Array[StringName] = [&"rain_cloak", &"hide_vest"]
const LIGHT_REPAIR_TOOLS: Array[StringName] = [
	&"stone_knife",
	&"salvage_knife",
	&"stone_axe",
	&"metal_axe",
	&"pickaxe",
	&"spear",
	&"machete",
	&"bow",
	&"drill"
]
var knows_plan: Callable
var definitions: DefinitionRegistry
var _inventory: InventoryService
var _locks: ReservationService


func _init(
	registry: DefinitionRegistry, inventory: InventoryService, locks: ReservationService
) -> void:
	definitions = registry
	_inventory = inventory
	_locks = locks


static func bench_for(recipe: StringName) -> StringName:
	if recipe in BENCH_RECIPES:
		return &"b_repair_bench"
	return &"b_workbench" if recipe in WORKBENCH_RECIPES else &""


static func repair_types(recipe: StringName) -> Array[StringName]:
	return CLOTH_REPAIR_ITEMS if recipe == &"r_repair_cloth" else LIGHT_REPAIR_TOOLS


func ingredient_counts(other: StringName) -> Dictionary[StringName, int]:
	var totals: Dictionary[StringName, int] = {}
	for stack: ItemStack in _ingredients(other):
		var owner := _inventory._owner_of(stack.instance_id)
		var available := _inventory.available_quantity(owner.container_id, stack.instance_id)
		totals[stack.definition_id] = totals.get(stack.definition_id, 0) + available
	return totals


func _ingredients(other: StringName) -> Array[ItemStack]:
	var stacks := _inventory.get_inventory(&"pack").stacks
	if other != &"" and other != &"pack":
		stacks.append_array(_inventory.get_inventory(other).stacks)
	return stacks


func start(
	recipe_id: StringName,
	other: StringName,
	fire_id: StringName = &"",
	pot_id: StringName = &"",
	target: StringName = &"",
	bench: StringName = &"",
	batches: int = 1
) -> OperationResult:
	var recipe := definitions.get_definition(recipe_id) as RecipeDefinition
	var allowed := HAND_RECIPES if fire_id == &"" else FIRE_RECIPES
	if bench != &"":
		allowed = BENCH_RECIPES + WORKBENCH_RECIPES
	var missing_plan: bool = (
		bench != &""
		and (
			(recipe_id == &"r_battery" and not knows_plan.call(&"bp_battery"))
			or (recipe_id == &"r_salve" and not knows_plan.call(&"bp_salve"))
			or (recipe_id == &"r_bow" and not knows_plan.call(&"bp_bow"))
		)
	)
	var start_error: StringName = &""
	if (
		recipe == null
		or recipe_id not in allowed
		or missing_plan
		or (recipe_id in [&"r_repair_light", &"r_repair_cloth"] and not recipe.restores_durability)
	):
		start_error = &"missing_blueprint" if missing_plan else &"unknown_recipe"
	elif batches < 1 or batches > MAX_BATCHES:
		start_error = &"invalid_batch"
	elif batches > 1 and (recipe_id == &"r_boil" or recipe.restores_durability):
		start_error = &"single_batch_only"
	if start_error != &"":
		return OperationResult.failure(start_error)
	var action := PersonalActionState.new(
		&"craft", &"player_1", other, recipe.duration_game_minutes * batches
	)
	action.parameters = {"recipe": String(recipe_id)}
	if batches > 1:
		action.parameters["batches"] = batches
	if bench != &"":
		action.parameters["bench"] = String(bench)
	if fire_id != &"":
		action.parameters["fire"] = String(fire_id)
	var lines := _inventory.material_lines(action.action_id, material_cost(recipe, batches), other)
	var input_error: StringName = &"insufficient_items" if lines.is_empty() else &""
	if recipe.restores_durability:
		var tool := _inventory.get_item(&"pack", target)
		if tool == null or tool.definition_id not in repair_types(recipe_id):
			input_error = &"requires_repair_tool"
		else:
			var definition: ItemDefinition = definitions.get_definition(tool.definition_id)
			if tool.durability >= definition.max_durability:
				input_error = &"tool_fully_repaired"
			elif _inventory.available_quantity(&"pack", target) != 1:
				input_error = &"tool_reserved"
		if input_error == &"":
			action.parameters["repair_target"] = String(target)
			lines.append(
				{
					"source_container_id": "pack",
					"material_instance_id": String(target),
					"quantity": 1,
					"expected_definition_id": String(tool.definition_id),
					"action_id": String(action.action_id)
				}
			)
	if input_error != &"":
		return OperationResult.failure(input_error)
	var outputs: Array[ItemStack] = []
	if recipe_id == &"r_boil":
		var pot := _inventory.get_item(&"pack", pot_id)
		if (
			pot == null
			or pot.definition_id != &"clay_pot"
			or pot.liquid_definition_id != &"raw_water"
			or pot.liquid_volume_l < 1.0
		):
			return OperationResult.failure(&"requires_raw_water_pot")
		if pot_id == target and pot.liquid_volume_l != 1.0:
			return OperationResult.failure(&"requires_exact_litre")
		action.parameters["clean_water_target"] = String(target)
		lines.append(
			{
				"source_container_id": "pack",
				"material_instance_id": String(pot_id),
				"quantity": 1,
				"volume_l": 1.0,
				"liquid_definition_id": "raw_water",
				"expected_definition_id": "clay_pot",
				"action_id": String(action.action_id)
			}
		)
		if target == &"":
			return OperationResult.failure(&"requires_output_vessel")
	else:
		target = &""
		outputs = outputs_for(action)
	var result := OperationResult.success()
	if recipe_id in [&"r_stew", &"r_tea"]:
		result = soup_inputs(action.action_id, lines, batches)
	elif recipe_id == &"r_salve":
		var water := _inventory.clean_water_lines(action.action_id, 0.25 * batches)
		if water.is_empty():
			result = OperationResult.failure(&"needs_clean_water")
		else:
			lines.append_array(water)
	elif recipe_id in [&"r_arrow", &"r_spear"]:
		var knives := knife_inputs(action.action_id)
		if knives.is_empty():
			result = OperationResult.failure(&"needs_knife")
		else:
			lines.append_array(knives)
	if result.ok:
		result = _inventory._craft_exchange(action.action_id, lines, outputs, false, target)
	if result.ok:
		result = _locks.start(action, lines)
	return result


static func material_cost(recipe: RecipeDefinition, batches: int) -> Dictionary[StringName, int]:
	var result: Dictionary[StringName, int] = {}
	for id: StringName in recipe.materials:
		result[id] = recipe.materials[id] * batches
	return result


func knife_inputs(action_id: StringName) -> Array[Dictionary]:
	for tool: ItemStack in _inventory.get_inventory(&"pack").stacks:
		if (
			tool.definition_id in [&"stone_knife", &"salvage_knife"]
			and tool.durability >= 1
			and _inventory.available_quantity(&"pack", tool.instance_id) == 1
		):
			return [
				{
					"source_container_id": "pack",
					"material_instance_id": String(tool.instance_id),
					"expected_definition_id": String(tool.definition_id),
					"quantity": 1,
					"action_id": String(action_id),
					"keep_tool": true
				}
			]
	return []


func soup_inputs(
	action_id: StringName, lines: Array[Dictionary], batches: int = 1
) -> OperationResult:
	var water := _inventory.clean_water_lines(action_id, 0.5 * batches)
	if water.is_empty():
		return OperationResult.failure(&"needs_clean_water")
	for line: Dictionary in water:
		if line.expected_definition_id == "clay_pot":
			lines.append_array(water)
			return OperationResult.success()
	for stack: ItemStack in _inventory.get_inventory(&"pack").stacks:
		if (
			stack.definition_id == &"clay_pot"
			and _inventory.available_quantity(&"pack", stack.instance_id) == 1
		):
			lines.append_array(water)
			lines.append(
				{
					"source_container_id": "pack",
					"material_instance_id": String(stack.instance_id),
					"expected_definition_id": "clay_pot",
					"quantity": 1,
					"action_id": String(action_id),
					"keep_pot": true
				}
			)
			return OperationResult.success()
	return OperationResult.failure(&"needs_pot")


## First stack; outputs_for allocates all nonstackable instances in the recipe.
func output_for(action: PersonalActionState) -> ItemStack:
	var recipe: RecipeDefinition = definitions.get_definition(StringName(action.parameters.recipe))
	if recipe.restores_durability:
		var repaired := _inventory.get_item(&"pack", StringName(action.parameters.repair_target))
		var definition: ItemDefinition = definitions.get_definition(repaired.definition_id)
		repaired.durability = minf(
			definition.max_durability, repaired.durability + definition.max_durability * 0.5
		)
		return repaired
	var item: ItemDefinition = definitions.get_definition(recipe.output_definition_id)
	var output := ItemStack.new()
	output.instance_id = StringName("crafted_" + String(action.action_id))
	output.definition_id = item.definition_id
	output.quantity = mini(
		recipe.output_quantity * int(action.parameters.get("batches", 1)), item.stack_limit
	)
	output.durability = item.max_durability
	if item.shelf_life_game_minutes > 0.0:
		output.freshness_remaining_game_minutes = item.shelf_life_game_minutes
	return output


func outputs_for(action: PersonalActionState) -> Array[ItemStack]:
	var first := output_for(action)
	var recipe: RecipeDefinition = definitions.get_definition(StringName(action.parameters.recipe))
	var outputs: Array[ItemStack] = [first]
	var remaining := (
		recipe.output_quantity * int(action.parameters.get("batches", 1)) - first.quantity
	)
	while remaining > 0:
		var next := first.copy()
		next.instance_id = StringName("%s_%d" % [first.instance_id, outputs.size() + 1])
		next.quantity = mini(remaining, first.quantity)
		outputs.append(next)
		remaining -= next.quantity
	return outputs
