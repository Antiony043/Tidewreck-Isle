class_name SupplyActions
extends RefCounted

signal searched(target: StringName)
signal boarded
signal contact_finished
signal brazier_built
signal battery_crafted
signal timber_felled(at: Vector2)
signal mineral_mined(at: Vector2)
signal feedback(message: String)

const UNSAFE_FOODS: Array[StringName] = [&"shellfish", &"spoiled_food", &"raw_meat", &"raw_fish"]
const MEDICINES := {
	&"salve": {"treatment": &"ointment", "duration": 4.0},
	&"antibiotic": {"treatment": &"antibiotic", "duration": 1.0},
	&"splint": {"treatment": &"splint", "duration": 5.0}
}

var inventory: InventoryService
var equipment: EquipmentService
var lights: PortableLights
var advance_lighting: Callable
var locks: ReservationService
var liquids: LiquidService
var decay: FoodDecayService
var crafting: CraftingService
var buildings: BuildingService
var facilities: FacilityService
var active: PersonalActionState
var origin: Vector2
var _body: SurvivalSystem
var _injuries: InjuryService
var _world: WorldState


func _init(
	registry: DefinitionRegistry, body: SurvivalSystem, injuries: InjuryService, world: WorldState
) -> void:
	inventory = InventoryService.new(registry)
	equipment = EquipmentService.new(inventory)
	lights = PortableLights.new(inventory, equipment)
	injuries.equipment = equipment
	locks = ReservationService.new(inventory)
	crafting = CraftingService.new(registry, inventory, locks)
	liquids = LiquidService.new(inventory)
	decay = FoodDecayService.new(inventory)
	_body = body
	_injuries = injuries
	_world = world


func search(entity: WorldEntityState, position: Vector2) -> OperationResult:
	if active != null:
		return OperationResult.failure(&"action_busy")
	if entity.opened:
		searched.emit(entity.instance_id)
		return OperationResult.success()
	var action := PersonalActionState.new(&"search", &"player_1", entity.instance_id, 2.0)
	return _start(action, [], position)


func skin(entity: WorldEntityState, position: Vector2) -> OperationResult:
	if entity.opened:
		return search(entity, position)
	if active != null:
		return OperationResult.failure(&"action_busy")
	for knife: ItemStack in inventory.get_inventory(&"pack").stacks:
		if (
			knife.definition_id in [&"stone_knife", &"salvage_knife"]
			and knife.durability >= 1
			and inventory.available_quantity(&"pack", knife.instance_id) == 1
		):
			var action := PersonalActionState.new(&"skin", &"player_1", entity.instance_id, 5.0)
			var line := {
				"source_container_id": "pack",
				"action_id": String(action.action_id),
				"material_instance_id": String(knife.instance_id),
				"quantity": 1,
				"wear_tool": true
			}
			return _start(action, [line], position)
	return OperationResult.failure(&"needs_knife")


func covered_by_tide(entity: WorldEntityState, low_tide: bool) -> bool:
	var source: Dictionary = NewGameFactory.LOADOUT.gather_points.get(
		String(entity.instance_id), {}
	)
	return (
		not low_tide
		and (
			source.get("low_tide", false)
			or (source.get("low_tide_after_first", false) and entity.regrow_at >= 0.0)
		)
	)


func fell_tree(tree: WorldEntityState, position: Vector2) -> OperationResult:
	if active != null:
		return OperationResult.failure(&"action_busy")
	if tree.depleted:
		return OperationResult.failure(&"depleted")
	var chosen: ItemStack
	for axe: ItemStack in inventory.get_inventory(&"pack").stacks:
		if (
			axe.definition_id not in [&"stone_axe", &"metal_axe"]
			or axe.durability < 1
			or inventory.available_quantity(&"pack", axe.instance_id) == 0
		):
			continue
		if chosen == null or axe.definition_id == &"metal_axe":
			chosen = axe
		if chosen.definition_id == &"metal_axe":
			break
	if chosen == null:
		return OperationResult.failure(&"needs_axe")
	var action := PersonalActionState.new(
		&"fell_tree",
		&"player_1",
		tree.instance_id,
		2.0 if chosen.definition_id == &"metal_axe" else 4.0
	)
	var lines: Array[Dictionary] = [
		{
			"action_id": String(action.action_id),
			"expected_definition_id": String(chosen.definition_id),
			"material_instance_id": String(chosen.instance_id),
			"source_container_id": "pack",
			"quantity": 1,
			"wear_tool": true
		}
	]
	var room := inventory._craft_exchange(action.action_id, lines, _timber(action), false)
	if not room.ok:
		return room
	return _start(action, lines, position)


func _timber(action: PersonalActionState) -> Array[ItemStack]:
	var batch: Array[ItemStack] = []
	var yield_counts: Dictionary[StringName, int] = {&"wood": 6, &"resin": 1}
	for id: StringName in yield_counts:
		var stack := ItemStack.new()
		stack.instance_id = StringName("%s_%s" % [action.action_id, id])
		stack.definition_id = id
		stack.quantity = yield_counts[id]
		batch.append(stack)
	return batch


func mining_output(action: PersonalActionState) -> ItemStack:
	var ore := ItemStack.new()
	ore.instance_id = StringName(String(action.action_id) + "_ore")
	ore.definition_id = StringName(action.parameters.product)
	ore.quantity = action.parameters.quantity
	return ore


func upgrade_mining_promises() -> OperationResult:
	for action: PersonalActionState in locks._actions.values():
		if action.action_type != &"mine":
			continue
		if not action.parameters.is_empty():
			return OperationResult.failure(&"invalid_mining_action")
		action.parameters = {"product": "ore", "quantity": 3}
	return OperationResult.success()


func validate_mining_action(action: PersonalActionState) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_mining_action")
	var vein := _world.entities.get_entity(action.target_instance_id)
	var row: Dictionary = NewGameFactory.LOADOUT.gather_points.get(
		String(action.target_instance_id), {}
	)
	var promise := action.parameters
	if (
		vein == null
		or vein.kind != &"gather"
		or vein.depleted
		or not row.has("required_tool")
		or promise.size() != 2
		or not promise.get("product") is String
		or not ItemStack.positive_integer(promise.get("quantity"))
		or promise.quantity != row.quantity
		or action.remaining_duration > row.action_minutes
		or action.clock_unit != &"game_minutes"
		or action.reservations.size() != 1
	):
		return invalid
	var legacy_ore: bool = (
		action.target_instance_id in [&"ridge_ore_05", &"ridge_ore_06"] and promise.product == "ore"
	)
	if promise.product != row.item and not legacy_ore:
		return invalid
	var line: Dictionary = action.reservations[0]
	if (
		line.source_container_id != "pack"
		or line.expected_definition_id != row.required_tool
		or line.quantity != 1
		or not line.get("wear_tool", false)
		or line.size() != 6
	):
		return invalid
	return OperationResult.success()


func mine(entity: WorldEntityState, position: Vector2) -> OperationResult:
	if active != null:
		return OperationResult.failure(&"action_busy")
	if entity.depleted:
		return OperationResult.failure(&"depleted")
	var row: Dictionary = NewGameFactory.LOADOUT.gather_points[String(entity.instance_id)]
	for tool: ItemStack in inventory.get_inventory(&"pack").stacks:
		if (
			tool.definition_id != StringName(row.required_tool)
			or tool.durability < 1.0
			or inventory.available_quantity(&"pack", tool.instance_id) == 0
		):
			continue
		var action := PersonalActionState.new(
			&"mine", &"player_1", entity.instance_id, row.action_minutes
		)
		action.parameters = {"product": row.item, "quantity": row.quantity}
		var lines: Array[Dictionary] = [
			{
				"action_id": String(action.action_id),
				"source_container_id": "pack",
				"material_instance_id": String(tool.instance_id),
				"expected_definition_id": String(tool.definition_id),
				"quantity": 1,
				"wear_tool": true
			}
		]
		var room := inventory._craft_exchange(
			action.action_id, lines, [mining_output(action)], false
		)
		if not room.ok:
			return room
		return _start(action, lines, position)
	return OperationResult.failure(&"needs_pickaxe")


func gather_prompt(entity: WorldEntityState, game_minute: float, low_tide: bool) -> String:
	if entity.depleted:
		return "再过 %d 小时可采" % ceili((entity.regrow_at - game_minute) / 60.0)
	if covered_by_tide(entity, low_tide):
		return "低潮可采"
	var row: Dictionary = NewGameFactory.LOADOUT.gather_points.get(String(entity.instance_id), {})
	if row.get("drift", false):
		return "回收漂流包"
	if row.get("item") == "sulfur_ore":
		return "用镐采矿 · 硫质矿×3"
	return "用镐采矿" if row.has("required_tool") else "采集"


func gather(
	entity: WorldEntityState, game_minute: float, low_tide: bool, world_seed: int
) -> OperationResult:
	if active != null:
		return OperationResult.failure(&"action_busy")
	if entity.depleted:
		return OperationResult.failure(&"depleted")
	var row: Dictionary = NewGameFactory.LOADOUT.gather_points.get(String(entity.instance_id), {})
	if row.is_empty():
		return OperationResult.failure(&"unknown_source")
	if row.has("required_tool"):
		return OperationResult.failure(&"needs_pickaxe")
	if covered_by_tide(entity, low_tide):
		return OperationResult.failure(&"high_tide")
	var stack := ItemStack.new()
	stack.instance_id = entity.instance_id if entity.regrow_at < 0 else inventory._new_instance_id()
	stack.definition_id = StringName(row.item)
	stack.quantity = row.quantity
	var definition: ItemDefinition = inventory._registry.get_definition(stack.definition_id)
	if definition.shelf_life_game_minutes > 0.0:
		stack.freshness_remaining_game_minutes = definition.shelf_life_game_minutes
	var outputs: Array[ItemStack] = [stack]
	var grass := String(entity.instance_id).begins_with("forest_grass_")
	var gives_seed := grass and _world.grass_since_seed == 11
	var drift: bool = row.get("drift", false)
	var bonus_title := ""
	if drift:
		var order: Array[StringName] = [&"copper_wire", &"copper_wire", &"electronics", &"resin"]
		var loot_rng := RandomNumberGenerator.new()
		loot_rng.seed = world_seed ^ 0x44524946
		for index: int in range(3, 0, -1):
			var other := loot_rng.randi_range(0, index)
			var held := order[index]
			order[index] = order[other]
			order[other] = held
		var bonus := order[_world.drift_cursor]
		bonus_title = inventory._registry.get_definition(bonus).resource_name
		for extra: Array in [[&"fiber", 2], [bonus, 1]]:
			var material := ItemStack.new()
			material.instance_id = inventory._new_instance_id()
			material.definition_id = extra[0]
			material.quantity = extra[1]
			outputs.append(material)
	if gives_seed:
		var seed := ItemStack.new()
		seed.definition_id = &"seed"
		seed.instance_id = inventory._new_instance_id()
		outputs.append(seed)
	var result := inventory.add_many(&"pack", outputs)
	if result.ok:
		if grass:
			_world.grass_since_seed = (_world.grass_since_seed + 1) % 12
		if drift:
			_world.drift_cursor = (_world.drift_cursor + 1) % 4
		_world.mark_harvested(
			entity, game_minute, row.get("regrow_minutes", WorldState.COAST_RENEWAL_MINUTES)
		)
		feedback.emit(
			(
				"回收废金属 × 2、纤维 × 2、%s × 1。" % bonus_title
				if drift
				else (
					"取得%s × %d。" % [definition.resource_name, stack.quantity]
					+ (" 穗里还找到作物种子 × 1。" if gives_seed else "")
				)
			)
		)
	return result


func use(
	id: StringName, wound: StringName, confirm_raw: bool, position: Vector2
) -> OperationResult:
	if active != null:
		return OperationResult.failure(&"action_busy")
	var stack := inventory.get_item(&"pack", id)
	if stack == null:
		return OperationResult.failure(&"unknown_instance")
	return _prepare_item_action(stack, wound, confirm_raw, position)


func _prepare_item_action(
	stack: ItemStack, wound: StringName, confirm_raw: bool, position: Vector2
) -> OperationResult:
	var id := stack.instance_id
	var type: StringName = &"eat"
	var duration := 1.0
	var parameters := {"effect": String(stack.definition_id)}
	var permission := OperationResult.success()
	var line := {"source_container_id": "pack", "material_instance_id": String(id), "quantity": 1}
	if wound != &"" or stack.definition_id == &"bandage":
		type = &"treatment"
		var treatment: StringName = &"bandage" if stack.definition_id == &"bandage" else &"clean"
		if _injuries.wound_for_treatment(wound, treatment).is_empty():
			return OperationResult.failure(&"wound_unavailable")
		if treatment == &"clean":
			if stack.liquid_definition_id != &"clean_water":
				return OperationResult.failure(&"requires_clean_water")
			line.merge({"liquid_definition_id": "clean_water", "volume_l": LiquidService.SIP_L})
		duration = 3.0 if treatment == &"bandage" else 2.0
		parameters = {"wound": String(wound), "treatment": String(treatment)}
	elif MEDICINES.has(stack.definition_id):
		var medicine: Dictionary = MEDICINES[stack.definition_id]
		type = &"medicate"
		duration = medicine.duration
		parameters = {"treatment": String(medicine.treatment)}
		permission = _injuries.can_medicate(medicine.treatment)
	elif stack.definition_id == &"scent_pouch":
		type = &"apply_scent"
		if _body.state.scent_minutes > 0.0:
			permission = OperationResult.failure(&"effect_active")
	elif stack.definition_id in [&"canteen", &"clay_pot"]:
		permission = liquids.can_drink(id, confirm_raw)
		type = &"drink"
		line.merge(
			{
				"liquid_definition_id": String(stack.liquid_definition_id),
				"volume_l": LiquidService.SIP_L
			}
		)
		parameters = {
			"effect": "clean_water_025", "poison": stack.liquid_definition_id == &"raw_water"
		}
	elif stack.definition_id in UNSAFE_FOODS:
		if not confirm_raw:
			return OperationResult.failure(&"confirm_unsafe_food")
		parameters["poison"] = true
	if not permission.ok:
		return permission
	if (
		type not in [&"treatment", &"medicate", &"apply_scent"]
		and not _body.rules.consumption_effects.has(parameters.effect)
	):
		return OperationResult.failure(&"unknown_effect")
	var action := PersonalActionState.new(type, &"player_1", id, duration)
	action.parameters = parameters
	line["action_id"] = String(action.action_id)
	return _start(action, [line], position)


func _start(
	action: PersonalActionState, lines: Array[Dictionary], position: Vector2
) -> OperationResult:
	var result := locks.start(action, lines)
	if result.ok:
		active = action
		origin = position
	return result


func start_craft(
	recipe_id: StringName,
	other: StringName,
	position: Vector2,
	fire_id: StringName = &"",
	pot: StringName = &"",
	target: StringName = &"",
	bench: StringName = &"",
	batches: int = 1
) -> OperationResult:
	if active != null:
		return OperationResult.failure(&"action_busy")
	if fire_id != &"" and not buildings.can_cook(fire_id, position):
		return OperationResult.failure(&"requires_lit_fire")
	var station := CraftingService.bench_for(recipe_id)
	if (
		(station != &"") != (bench != &"")
		or (bench != &"" and not buildings.at_crafting_bench(bench, position, station))
	):
		return OperationResult.failure(&"requires_bench")
	var result := crafting.start(recipe_id, other, fire_id, pot, target, bench, batches)
	if result.ok:
		active = locks.get_action(result.changed_ids[0])
		origin = position
	return result


func start_facility_repair(id: StringName, position: Vector2) -> OperationResult:
	if active != null:
		return OperationResult.failure(&"action_busy")
	var result := buildings.start_repair(id, position)
	if result.ok:
		active = locks.get_action(result.changed_ids[0])
		origin = position
	return result


func start_dismantle(id: StringName, position: Vector2) -> OperationResult:
	if active != null:
		return OperationResult.failure(&"action_busy")
	var result := buildings.start_dismantle(id, position)
	if result.ok:
		active = locks.get_action(result.changed_ids[0])
		origin = position
	return result


func cancel_for_facility(id: StringName) -> void:
	if (
		active != null
		and (
			active.target_instance_id == id
			or StringName(active.parameters.get("bench", "")) == id
			or StringName(active.parameters.get("fire", "")) == id
		)
	):
		cancel()


func cancel() -> void:
	if active != null:
		var calling := active.action_type == &"contact"
		locks.release_unsettled(active.action_id)
		active = null
		feedback.emit("呼叫中断。可回机房重新联络。" if calling else "动作中断，物资已保留。")


func advance(real_seconds: float, minutes: float, position: Vector2, game_minute: float) -> void:
	if advance_lighting.is_valid():
		advance_lighting.call(minutes)
	decay.advance(minutes)
	if active == null:
		return
	if not position.is_equal_approx(origin) or _body.state.health <= 0:
		cancel()
		return
	var failed_maintenance := (
		(
			active.action_type == &"repair_facility"
			and not buildings.evaluate_repair(active.target_instance_id, position).ok
		)
		or (
			active.action_type == &"dismantle"
			and not (
				buildings
				. evaluate_dismantle(active.target_instance_id, position, active.action_id)
				. ok
			)
		)
	)
	var cold_fire := (
		active.parameters.has("fire")
		and not buildings.can_cook(StringName(active.parameters.fire), position)
	)
	var left_bench := (
		active.parameters.has("bench")
		and not buildings.at_crafting_bench(
			StringName(active.parameters.bench),
			position,
			CraftingService.bench_for(StringName(active.parameters.recipe))
		)
	)
	if cold_fire or left_bench or failed_maintenance:
		cancel()
		feedback.emit(
			(
				"设施状态已变化，维护取消，物资保留。"
				if failed_maintenance
				else ("已离开制作工位，制作取消。" if left_bench else "火已熄灭或距离过远，本批加工已取消。")
			)
		)
		return
	var id := active.action_id
	locks.advance_action(id, real_seconds, minutes)
	if locks.remaining(id) > 0.000000001:
		return
	# The clock accumulates fractional minutes. Finish the floating-point tail before settlement.
	locks.advance_action(id, locks.remaining(id), locks.remaining(id))
	var parameters := active.parameters
	if (
		(
			active.action_type == &"medicate"
			and not _injuries.can_medicate(StringName(parameters.treatment)).ok
		)
		or (
			active.action_type == &"treatment"
			and (
				_injuries
				. wound_for_treatment(
					StringName(parameters.wound), StringName(parameters.treatment)
				)
				. is_empty()
			)
		)
		or (active.action_type == &"apply_scent" and _body.state.scent_minutes > 0.0)
	):
		cancel()
		return
	var output: ItemStack
	var outputs: Array[ItemStack] = []
	if active.action_type == &"craft" and not active.parameters.has("clean_water_target"):
		outputs = crafting.outputs_for(active)
		output = outputs[0]
	var result: OperationResult
	if active.action_type == &"build":
		result = buildings.finish(active, position)
	elif active.action_type == &"dismantle":
		result = buildings.finish_dismantle(active, position)
	elif active.action_type == &"repair_facility":
		result = buildings.finish_repair(active, position)
	elif active.action_type == &"tend_fire":
		result = facilities.finish_drill(active)
	elif active.action_type == &"fell_tree":
		result = locks.complete_outputs(id, _timber(active))
	elif active.action_type == &"mine":
		result = locks.complete_outputs(id, [mining_output(active)])
	elif active.action_type == &"craft":
		result = locks.complete_outputs(id, outputs)
	else:
		result = locks.complete(id, output)
	if not result.ok:
		var chopping := active.action_type == &"fell_tree"
		cancel()
		if result.code == &"no_capacity":
			feedback.emit("背包已满，树木和斧头都完好。" if chopping else "背包已满，制作取消，材料已退回可用。")
		elif result.code == &"needs_firewood":
			feedback.emit("燃料已用尽，取火已取消，钻木器保留。补充木料后再试。")
		return
	var action := active
	active = null
	match action.action_type:
		&"apply_scent":
			_body.apply_effect(&"scent_pouch")
			feedback.emit("已使用驱味包，4小时内野兽嗅觉距离减半；视线和声音仍会暴露位置。")
		&"board":
			boarded.emit()
		&"contact":
			contact_finished.emit()
		&"fell_tree":
			_world.mark_harvested(
				_world.entities.get_entity(action.target_instance_id),
				game_minute,
				WorldState.TREE_RENEWAL_MINUTES
			)
			timber_felled.emit(position)
			feedback.emit("树倒了，取得木料 × 6、树脂 × 1。斧头耐久 −1。")
		&"mine":
			var row: Dictionary = NewGameFactory.LOADOUT.gather_points[String(
				action.target_instance_id
			)]
			_world.mark_harvested(
				_world.entities.get_entity(action.target_instance_id),
				game_minute,
				row.regrow_minutes
			)
			mineral_mined.emit(position)
			var mineral: ItemDefinition = inventory._registry.get_definition(
				StringName(parameters.product)
			)
			feedback.emit("取得%s × %d，矿镐耐久 −1。" % [mineral.resource_name, parameters.quantity])
		&"dismantle":
			feedback.emit("拆除 / 清理完成。可用原位置重新建造。")
		&"repair_facility":
			var repaired: BuildingState = buildings.facilities[action.target_instance_id]
			feedback.emit("设施维修完成，耐久 %.0f。" % repaired.health)
		&"tend_fire":
			feedback.emit("钻出了火星，篝火已经点燃。钻木器耐久 −1。")
		&"build":
			var built: BuildingDefinition = inventory._registry.get_definition(
				StringName(parameters.definition)
			)
			feedback.emit("%s已经建好。" % built.resource_name)
			if built.definition_id == &"b_signal_brazier":
				brazier_built.emit()
		&"craft":
			if parameters.recipe == "r_battery":
				battery_crafted.emit()
			if output == null:
				feedback.emit("水已煮开，得到清水 1.00 L。")
			else:
				var definition: ItemDefinition = inventory._registry.get_definition(
					output.definition_id
				)
				if parameters.has("repair_target"):
					feedback.emit(
						(
							"已修复%s：耐久 %.0f / %.0f。"
							% [
								definition.resource_name,
								output.durability,
								definition.max_durability
							]
						)
					)
				else:
					var recipe: RecipeDefinition = crafting.definitions.get_definition(
						StringName(action.parameters.recipe)
					)
					if (
						recipe.definition_id == &"r_lantern"
						and result.changed_ids.has(action.action_id)
					):
						for produced: ItemStack in outputs:
							lights.initialize_lantern(produced.instance_id)
					feedback.emit(
						(
							"完成制作：%s × %d"
							% [
								definition.resource_name,
								recipe.output_quantity * int(parameters.get("batches", 1))
							]
						)
					)
		&"search", &"skin":
			_world.entities.get_entity(action.target_instance_id).opened = true
			searched.emit(action.target_instance_id)
		&"eat", &"drink":
			_body.apply_effect(StringName(parameters.effect))
			if parameters.effect == "herbal_tea":
				_injuries.apply_treatment(&"herbal_tea")
			if parameters.get("poison", false):
				_injuries.poison()
			if parameters.effect == "herbal_tea":
				feedback.emit("喝完一份药草茶。")
			else:
				feedback.emit("喝下了 0.25 L 水。" if action.action_type == &"drink" else "吃完了一份食物。")
		&"medicate":
			_injuries.apply_treatment(StringName(parameters.treatment))
			feedback.emit(
				{
					"ointment": "已敷药，感染清除；接下来4小时缓慢恢复12生命。",
					"antibiotic": "已服药，感染清除。",
					"splint": "夹板已固定，扭伤解除。"
				}[parameters.treatment]
			)
		&"treatment":
			_injuries.treat_wound(StringName(parameters.wound), StringName(parameters.treatment))
			feedback.emit("伤口已经包扎，流血停止。" if parameters.treatment == "bandage" else "已用清水清洗伤口。")


func action_hint() -> String:
	if active == null:
		return ""
	if active.action_type == &"board":
		return "正在登艇 · %.1f 秒　移动取消" % locks.remaining(active.action_id)
	var names := {
		"contact": "保持无线电联络",
		"search": "搜索",
		"skin": "剥取",
		"eat": "进食",
		"drink": "饮水",
		"treatment": "处理伤口",
		"medicate": "用药",
		"apply_scent": "使用驱味包",
		"craft": "制作",
		"build": "施工",
		"repair_facility": "维修设施",
		"dismantle": "拆除 / 清理",
		"tend_fire": "钻木取火",
		"fell_tree": "伐木",
		"mine": "采矿"
	}
	return (
		"%s中 · %.1f 游戏分钟　移动取消"
		% [names[String(active.action_type)], locks.remaining(active.action_id)]
	)
