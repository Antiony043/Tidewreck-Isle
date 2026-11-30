class_name CraftingPanel
extends ColorRect

signal closed
signal make_requested(recipe: StringName, pot: StringName, target: StringName, batches: int)

const ICONS := preload("res://src/ui/item_icons.gd")
const HINTS := preload("res://src/ui/input_hints.gd")
const CLOCK := preload("res://src/world/world_clock.gd")
const PURPOSE := {
	&"r_stone_knife": "切削与制作的随身工具；制作箭与木矛时保留刀具。",
	&"r_drill": "用于营地生火的弓钻，使用时检查耐久与生火条件。",
	&"r_stone_axe": "砍伐用石斧，也可用于近身自卫。",
	&"r_spear": "近身狩猎与自卫；制作时需保留一把可用刀具。",
	&"r_rope": "用于营地设施、工具和装备的捆扎材料。",
	&"r_bandage": "用于伤口处理；在背包显式使用一份。",
	&"r_splint": "用于固定骨折，配合身体状态判断是否需要治疗。",
	&"r_decoy": "投放声音诱饵，转移附近野生动物的注意。",
	&"r_bait": "捕鱼与诱捕使用的诱饵。",
	&"r_bait_spoiled": "将腐坏食物加工成诱饵，不能当食物吃。",
	&"r_arrow": "木弓使用的箭矢；一批产出多支。",
	&"r_torch": "副手照明；携带火炬时不能同时用弓。",
	&"r_pot": "装水与烹饪用陶锅；可在淡水源取水后煮沸。",
	&"r_shellfish": "将贝类煮熟，进食前可在背包查看食物状态。",
	&"r_boil": "将生水煮成清水，原锅与接水容器保留。",
	&"r_meat": "将生肉烤熟，产物进入随身背包。",
	&"r_fish": "将生鱼烤熟，产物进入随身背包。",
	&"r_stew": "用陶锅和清水烹饪炖食；陶锅保留。",
	&"r_tea": "用陶锅和清水煮茶；陶锅保留。",
	&"r_battery": "修复岛上通信设备需要的蓄电组件。",
	&"r_repair_light": "恢复一件受损工具最多50%的最大耐久；目标工具保留。",
	&"r_repair_cloth": "恢复一件受损衣甲最多50%的最大耐久；目标衣甲保留。",
	&"r_pickaxe": "用于采矿的耐用工具。",
	&"r_cloth": "把纤维织成布，用于医疗用品、衣甲和修补。",
	&"r_salve": "伤口护理用药膏；制作消耗清水，水具保留。",
	&"r_scent": "使用后4小时野兽嗅觉距离减半；视线与声音仍会暴露，不影响人类或未知生物。",
	&"r_cloak": "外层防雨装备，可在背包穿戴。",
	&"r_vest": "身体护甲，可在背包穿戴。",
	&"r_pack": "增强携带能力的背包装备。",
	&"r_bow": "配合箭矢远程狩猎，双手使用。",
	&"r_lantern": "腰挂照明，可同时使用弓；制作含首份燃料。",
	&"r_metal_axe": "金属砍伐工具，也可用于近身自卫。",
	&"r_machete": "近身战斗与野外切削的金属工具。"
}
var other_id: StringName
var fire_id: StringName
var bench_id: StringName
var _crafting: CraftingService
var _totals: Dictionary[StringName, int] = {}
var _pack: InventoryState
var _context: StringName
var _last_recipe: Dictionary[StringName, StringName] = {}
var _last_repair_target: Dictionary[StringName, StringName] = {}
var _requested_batches := 1
var _recipe_ids: Array[StringName] = []
var _refreshing := false
var _ui_scale := 1.0


func apply_preferences(values: Dictionary) -> void:
	_ui_scale = float(values.get("ui_scale", 1.0))
	var adjusted: Theme = load("res://assets/ui/game_theme.tres").duplicate()
	adjusted.default_font_size = roundi(24.0 * _ui_scale * float(values.get("text_scale", 1.0)))
	theme = adjusted
	if is_node_ready():
		%Close.text = HINTS.text("返回岛上 [{pause}]")
		_update_card_layout()


func _ready() -> void:
	%Notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	%Close.pressed.connect(func() -> void: closed.emit())
	%Recipes.item_selected.connect(_select)
	%Targets.item_selected.connect(_target_selected)
	%Make.pressed.connect(_make)
	%Batches.max_value = CraftingService.MAX_BATCHES
	%Batches.value_changed.connect(
		func(value: float) -> void:
			_requested_batches = int(value)
			_refresh_recipes()
	)
	%Search.text_changed.connect(func(_text: String) -> void: _refresh_recipes())
	%Category.item_selected.connect(func(_index: int) -> void: _refresh_recipes())
	%OnlyCraftable.toggled.connect(func(_enabled: bool) -> void: _refresh_recipes())
	%Recipes.resized.connect(_update_card_layout)
	theme_changed.connect(_update_card_layout.call_deferred)


func _make() -> void:
	if %Make.disabled or %Recipes.get_selected_items().is_empty():
		return
	var index: int = %Recipes.get_selected_items()[0]
	var pot: StringName = %Pots.get_item_metadata(%Pots.selected) if %Pots.visible else &""
	var target: StringName = (
		%Targets.get_item_metadata(%Targets.selected) if %Targets.visible else &""
	)
	make_requested.emit(%Recipes.get_item_metadata(index), pot, target, int(%Batches.value))


func _target_selected(index: int) -> void:
	var recipe_index: int = %Recipes.get_selected_items()[0]
	var id: StringName = %Recipes.get_item_metadata(recipe_index)
	var recipe: RecipeDefinition = _crafting.definitions.get_definition(id)
	if recipe.restores_durability:
		_last_repair_target[id] = %Targets.get_item_metadata(index)
	_select(recipe_index)


func present(
	crafting: CraftingService,
	other: StringName,
	stove: StringName = &"",
	pack: InventoryState = null,
	bench: StringName = &"",
	station: StringName = &"b_repair_bench"
) -> void:
	_crafting = crafting
	_pack = pack if pack != null else crafting._inventory.get_inventory(&"pack")
	var context := station if bench != &"" else (&"fire" if stove != &"" else &"hand")
	var changed_context := _context != context
	_context = context
	other_id = other
	fire_id = stove
	bench_id = bench
	_totals = crafting.ingredient_counts(other)
	%Title.text = "手工制作" if stove == &"" else "篝火加工"
	var recipes := CraftingService.HAND_RECIPES if stove == &"" else CraftingService.FIRE_RECIPES
	if bench != &"":
		recipes = (
			CraftingService.WORKBENCH_RECIPES
			if station == &"b_workbench"
			else CraftingService.BENCH_RECIPES
		)
		%Title.text = "工作台" if station == &"b_workbench" else "修理台"
	_recipe_ids = recipes
	_refreshing = true
	var previous_category: String = (
		%Category.get_item_text(%Category.selected)
		if not changed_context and %Category.selected >= 0
		else "全部分类"
	)
	if changed_context:
		%Search.text = ""
		%OnlyCraftable.set_pressed_no_signal(false)
	%Category.clear()
	%Category.add_item("全部分类")
	for id: StringName in _recipe_ids:
		var category := _category(id)
		var found := false
		for index: int in %Category.item_count:
			found = found or %Category.get_item_text(index) == category
		if not found:
			%Category.add_item(category)
	for index: int in %Category.item_count:
		if %Category.get_item_text(index) == previous_category:
			%Category.select(index)
	_refreshing = false
	%Close.text = HINTS.text("返回岛上 [{pause}]")
	%Pots.clear()
	%Targets.clear()
	if _pack != null:
		for vessel: ItemStack in _pack.stacks:
			var definition: ItemDefinition = crafting.definitions.get_definition(
				vessel.definition_id
			)
			if definition.liquid_capacity_l <= 0:
				continue
			var liquid_name: String = (
				{"clean_water": "清水", "raw_water": "生水", "sea_water": "海水", "": "空"}
				. get(String(vessel.liquid_definition_id), "")
			)
			var label := (
				"%s · %s %.2f L" % [definition.resource_name, liquid_name, vessel.liquid_volume_l]
			)
			%Targets.add_item("清水装入　" + label)
			%Targets.set_item_metadata(%Targets.item_count - 1, vessel.instance_id)
			if (
				vessel.definition_id == &"clay_pot"
				and vessel.liquid_definition_id == &"raw_water"
				and vessel.liquid_volume_l >= 1.0
			):
				%Pots.add_item("用锅　" + label)
				%Pots.set_item_metadata(%Pots.item_count - 1, vessel.instance_id)
				if %Pots.item_count == 1 and vessel.liquid_volume_l == 1.0:
					%Targets.select(%Targets.item_count - 1)
	_refresh_recipes()
	show()
	%Recipes.grab_focus()


func _select(index: int, remember: bool = true) -> void:
	var id: StringName = %Recipes.get_item_metadata(index)
	if remember or not _last_recipe.has(_context):
		_last_recipe[_context] = id
	var recipe: RecipeDefinition = _crafting.definitions.get_definition(id)
	var product: Resource = _crafting.definitions.get_definition(recipe.output_definition_id)
	var boils := id == &"r_boil"
	var repair := recipe.restores_durability
	var batches := 1 if boils or repair else _requested_batches
	%Batches.editable = not boils and not repair
	%Batches.set_value_no_signal(batches)
	var repair_target: ItemStack
	if repair:
		var previous: StringName = (
			%Targets.get_item_metadata(%Targets.selected) if %Targets.selected >= 0 else &""
		)
		previous = _last_repair_target.get(id, previous)
		%Targets.clear()
		for tool: ItemStack in _pack.stacks:
			var definition: ItemDefinition = _crafting.definitions.get_definition(
				tool.definition_id
			)
			if (
				tool.definition_id not in CraftingService.repair_types(id)
				or tool.durability >= definition.max_durability
				or _crafting._inventory.available_quantity(&"pack", tool.instance_id) == 0
			):
				continue
			var option: int = %Targets.item_count
			%Targets.add_item(
				(
					"%s · 耐久 %.0f / %.0f"
					% [definition.resource_name, tool.durability, definition.max_durability]
				)
			)
			%Targets.set_item_metadata(option, tool.instance_id)
			if repair_target == null or tool.instance_id == previous:
				%Targets.select(option)
				repair_target = tool
		if repair_target != null:
			_last_repair_target[id] = repair_target.instance_id
	%Pots.visible = boils and %Pots.item_count > 0
	%Targets.visible = (boils or repair) and %Targets.item_count > 0
	if repair:
		%Output.text = "选择一件受损衣甲" if id == &"r_repair_cloth" else "选择一件受损工具"
		if repair_target != null:
			var definition: ItemDefinition = _crafting.definitions.get_definition(
				repair_target.definition_id
			)
			var result := minf(
				definition.max_durability,
				repair_target.durability + definition.max_durability * 0.5
			)
			%Output.text = (
				"%s · 耐久 %.0f → %.0f / %.0f\n%d 分钟"
				% [
					definition.resource_name,
					repair_target.durability,
					result,
					definition.max_durability,
					int(recipe.duration_game_minutes)
				]
			)
	else:
		%Output.text = (
			"清水 1 L　·　5 分钟"
			if boils
			else (
				"%s × %d　·　%d 分钟"
				% [
					product.resource_name,
					recipe.output_quantity * batches,
					int(recipe.duration_game_minutes * batches)
				]
			)
		)
	var lines: Array[String] = []
	var enough: bool = (not boils or %Pots.item_count > 0) and (not repair or repair_target != null)
	%Make.text = "开始修理" if repair else "开始制作"
	if boils:
		lines.append("陶锅中需有生水 1 L")
	if id in [&"r_arrow", &"r_spear"]:
		var has_knife := not _crafting.knife_inputs(&"preview").is_empty()
		lines.append("随身刀具　需要可用石刀或小刀（保留、不磨损）" + ("（足够）" if has_knife else "（缺少）"))
		enough = enough and has_knife
	if id == &"r_salve":
		var water := 0.0
		for stack: ItemStack in _crafting._inventory.get_inventory(&"pack").stacks:
			if (
				stack.liquid_definition_id == &"clean_water"
				and _crafting._inventory.available_quantity(&"pack", stack.instance_id) > 0
			):
				water += stack.liquid_volume_l
		lines.append("清水　随身 %.2f L　需要 %.2f L（水具保留）" % [water, 0.25 * batches])
		enough = enough and water >= 0.25 * batches
	if id in [&"r_stew", &"r_tea"]:
		var soup := _crafting.soup_inputs(&"preview", [], batches)
		lines.append("需陶锅与清水 %.2f L；陶锅保留。" % (0.5 * batches))
		if not soup.ok:
			lines.append("随身清水不足。" if soup.code == &"needs_clean_water" else "缺少可用的陶锅。")
			enough = false
	for material: StringName in recipe.materials:
		var available: int = _totals.get(material, 0)
		var cost: int = recipe.materials[material] * batches
		enough = enough and available >= cost
	%Materials.text = "\n".join(lines) if not lines.is_empty() else "无需额外保留工具。"
	%Make.disabled = not enough
	%Notice.text = (
		HINTS.text("移动或{interact}中断，整批材料保留；完成时统一扣料并收取产物。") if enough else "材料不足，可减少批次或搜集缺少的材料。"
	)
	if id == &"r_lantern":
		%Notice.text += HINTS.text(" 制作已含首份6小时燃料；用尽后每次补木炭1。腰挂后{toggle_light}开关，可同时用弓。")
	elif id == &"r_torch":
		%Notice.text += HINTS.text(" 两支火炬各燃120分钟；副手携带后{toggle_light}开关，收起后才能用弓。")
	if _totals.get(&"stone", 0) < recipe.materials.get(&"stone", 0):
		%Notice.text += " 石料可在山腰仓外拾取，海岸碎石24小时恢复；开局先备篝火和陶锅的用料。"
	if id == &"r_battery" and not _crafting.knows_plan.call(&"bp_battery"):
		%Make.disabled = true
		%Notice.text = "缺少蓄电组图纸。到黑潮入海口的冲毁观察站查看设备台。"
	if id == &"r_salve" and not _crafting.knows_plan.call(&"bp_salve"):
		%Make.disabled = true
		%Notice.text = "缺药膏图纸：读诊所与山腰仓医护记录后打开诊所医疗缓存；封存库医药架另有备份。"
	if id == &"r_bow" and not _crafting.knows_plan.call(&"bp_bow"):
		%Make.disabled = true
		%Notice.text = "缺木弓图纸：渔具铺挂图，或林务员储备页所指的倒木坡埋箱（185东、319南）。"
	if repair:
		%Notice.text = (
			"目标工具和材料一起预留；移动取消，完成时修复并扣料。"
			if enough
			else (
				"没有符合本类的随身受损物品。满耐久或已预留的物品不会列出。" if repair_target == null else "修理材料不足，请核对上方缺少的数量。"
			)
		)
	if boils and %Pots.item_count == 0:
		%Notice.text = "先用陶锅去淡水溪取至少 1 L 生水。"
	_decorate_details(id, recipe)


func _refresh_recipes() -> void:
	if _refreshing or _crafting == null:
		return
	_refreshing = true
	%Recipes.clear()
	if not _last_recipe.has(_context) and not _recipe_ids.is_empty():
		_last_recipe[_context] = _recipe_ids.front()
	for id: StringName in _recipe_ids:
		var index: int = %Recipes.add_item(
			recipe_title(id, _crafting.definitions), ICONS.texture(id)
		)
		%Recipes.set_item_metadata(index, id)
	# 配方数量有限，复用同一份只读详情校验，避免筛选另写扣料与图纸判断。
	for index: int in range(%Recipes.item_count - 1, -1, -1):
		var id: StringName = %Recipes.get_item_metadata(index)
		_select(index, false)
		var ready: bool = not %Make.disabled
		var matches_category: bool = (
			%Category.selected == 0 or %Category.get_item_text(%Category.selected) == _category(id)
		)
		var query: String = %Search.text.strip_edges().to_lower()
		if (
			not matches_category
			or (
				not query.is_empty()
				and not recipe_title(id, _crafting.definitions).to_lower().contains(query)
			)
			or %OnlyCraftable.button_pressed and not ready
		):
			%Recipes.remove_item(index)
			continue
		%Recipes.set_item_text(
			index, recipe_title(id, _crafting.definitions) + ("\n条件齐备" if ready else "\n待备料 / 条件")
		)
		%Recipes.set_item_tooltip(index, %Notice.text)
		%Recipes.set_item_icon_modulate(index, Color.WHITE if ready else Color("9ba9a0"))
	%RecipeCount.text = "%d / %d 项配方" % [%Recipes.item_count, _recipe_ids.size()]
	var has_recipes: bool = %Recipes.item_count > 0
	%Empty.visible = not has_recipes
	%DetailScroll.visible = has_recipes
	$Paper/Column/Body/Workspace/BatchRow.visible = has_recipes
	%Make.visible = has_recipes
	%Make.disabled = not has_recipes
	if has_recipes:
		var selected := 0
		for index: int in %Recipes.item_count:
			if %Recipes.get_item_metadata(index) == _last_recipe.get(_context, &""):
				selected = index
		%Recipes.select(selected)
		_select(selected, false)
		%Recipes.ensure_current_is_visible()
	_update_card_layout()
	_refreshing = false


static func recipe_title(id: StringName, definitions: DefinitionRegistry, batches := 1) -> String:
	var recipe: RecipeDefinition = definitions.get_definition(id)
	if recipe.restores_durability:
		return recipe.resource_name
	if id == &"r_boil":
		return "煮水 %.0f L" % recipe.output_volume_l
	var caption := recipe.resource_name
	if caption.is_empty():
		var product: Resource = definitions.get_definition(recipe.output_definition_id)
		caption = product.resource_name
	return "%s ×%d" % [caption, recipe.output_quantity * batches]


func _category(id: StringName) -> String:
	if id in [&"r_bandage", &"r_splint", &"r_salve", &"r_repair_light", &"r_repair_cloth"]:
		return "医疗与修理"
	if id in CraftingService.FIRE_RECIPES and id != &"r_pot":
		return "食物与饮水"
	if id in [&"r_rope", &"r_cloth", &"r_cloak", &"r_vest", &"r_pack", &"r_battery"]:
		return "材料与装备"
	if (
		id
		in [
			&"r_pot",
			&"r_drill",
			&"r_torch",
			&"r_lantern",
			&"r_bait",
			&"r_bait_spoiled",
			&"r_decoy",
			&"r_scent"
		]
	):
		return "生存与照明"
	return "工具与战斗"


func _decorate_details(id: StringName, recipe: RecipeDefinition) -> void:
	var batches := int(%Batches.value)
	%ProductIcon.texture = ICONS.texture(id)
	%Purpose.text = PURPOSE.get(id, "产物进入随身背包，可继续用于求生与营地建设。")
	%Condition.text = ("场所：%s · %s" % [%Title.text, "条件齐备" if not %Make.disabled else "尚缺材料、工具或图纸"])
	if %Make.disabled and %Notice.text.contains("图纸"):
		%Condition.text = "场所：%s\n%s" % [%Title.text, %Notice.text]
	%Duration.text = (
		"耗时 %d 游戏分钟 · 正常速度约 %.1f 秒"
		% [
			int(recipe.duration_game_minutes * batches),
			recipe.duration_game_minutes * batches * CLOCK.REAL_SECONDS_PER_GAME_MINUTE
		]
	)
	%BatchSummary.text = (
		"一锅煮水 / 一件维修 · 完成后入背包"
		if not %Batches.editable
		else "%d 批 · 产物 ×%d · 完成后入背包" % [batches, recipe.output_quantity * batches]
	)
	%BatchSummary.text += "\n整批完成时结算；移动或交互键可取消。"
	for child: Node in %IngredientRows.get_children():
		child.free()
	for material: StringName in recipe.materials:
		var ingredient: ItemDefinition = _crafting.definitions.get_definition(material)
		var available: int = _totals.get(material, 0)
		var cost: int = recipe.materials[material] * batches
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var icon := TextureRect.new()
		icon.texture = ICONS.texture(material)
		icon.custom_minimum_size = Vector2(40, 40) * _ui_scale
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		row.add_child(icon)
		var caption := Label.new()
		caption.text = (
			"%s　已有 %d / 需要 %d · %s"
			% [
				ingredient.resource_name,
				available,
				cost,
				"缺 %d" % (cost - available) if available < cost else "足够"
			]
		)
		caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		caption.add_theme_color_override(
			"font_color", Color("e5ae8d") if available < cost else Color("a8cfab")
		)
		row.add_child(caption)
		%IngredientRows.add_child(row)


func _update_card_layout() -> void:
	if not is_node_ready():
		return
	var font_size := get_theme_default_font_size()
	var columns := 2 if %Recipes.size.x >= font_size * 18 else 1
	%Recipes.max_columns = columns
	%Recipes.fixed_column_width = maxi(120, int((%Recipes.size.x - 64) / columns) - 8)
	%Recipes.fixed_icon_size = Vector2i(Vector2(56, 56) * _ui_scale)


func show_error(code: StringName) -> void:
	var reasons := {
		"invalid_batch": "单次制作可选择1—99批。",
		"single_batch_only": "煮水按一锅、维修按一件处理，请选择1批。",
		"needs_knife": "随身需要一把有耐久且未被预留的石刀或小刀。刀具保留。",
		"insufficient_items": "可用材料不足。",
		"requires_repair_tool": "请选择一件符合当前修理类别的随身受损物品。",
		"tool_fully_repaired": "这件物品耐久已满，无需修理。",
		"tool_reserved": "这件工具正在别的作业中使用，请先结束该作业。",
		"needs_pot": "需携带一个可用的陶锅。",
		"needs_clean_water": "需随身携带清水 0.50 L。",
		"requires_lit_fire": "靠近仍在燃烧的篝火。",
		"requires_bench": "请到相应的工作台或修理台入口操作。",
		"requires_raw_water_pot": "先将至少 1 L 生水装入陶锅。",
		"requires_output_vessel": "请选择背包里的接水容器。",
		"requires_exact_litre": "原锅煮水须恰好 1 L，请分装或选择另一个接水容器。",
		"mixed_liquids": "此容器装有其他液体，请另选清水容器。",
		"no_capacity": "背包或水具空间不足，请先腾出空间。",
		"action_busy": "当前动作尚未结束。"
	}
	%Notice.text = reasons.get(String(code), "制作未开始 · " + String(code))
	if code == &"needs_clean_water":
		var recipe: StringName = %Recipes.get_item_metadata(%Recipes.get_selected_items()[0])
		%Notice.text = (
			"需要随身携带清水 %.2f L（水具保留）。"
			% ((0.25 if recipe == &"r_salve" else 0.5) * int(%Batches.value))
		)
