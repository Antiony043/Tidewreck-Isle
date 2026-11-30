class_name InventoryPanel
extends ColorRect

signal closed
signal take_all_requested
signal split_requested(source: StringName, item: StringName, quantity: int)
signal move_requested(source: StringName, item: StringName, quantity: int)
signal use_requested(item: StringName, wound: StringName, confirm_raw: bool)
signal collect_requested(vessel: StringName, amount: float)
signal pour_requested(vessel: StringName, target: StringName)
signal sort_requested
signal equip_requested(item: StringName)
signal light_toggle_requested(item: StringName)
signal drop_requested(item_id: StringName, quantity: int)
signal merge_requested(source_id: StringName, target_id: StringName)

var other_id: StringName
var inventory: InventoryService
var equipment: EquipmentService
var lights: PortableLights
var _source_name: String
var _base_notice := ""
var _vessels: Dictionary[StringName, String] = {}
var _dump_pending := false

var _raw_pending: bool = false
var _active_source: StringName = &"pack"
var _base_font_sizes: Dictionary[Control, int] = {}
var _ground_target: StringName = &""


func _ready() -> void:
	%Close.pressed.connect(func() -> void: closed.emit())
	%PackMove.pressed.connect(_move.bind(true))
	%CacheMove.pressed.connect(_move.bind(false))
	%Use.pressed.connect(_use.bind(false))
	%Wash.pressed.connect(_use.bind(true))
	%Quarter.pressed.connect(_collect.bind(0.25))
	%Litre.pressed.connect(_collect.bind(1.0))
	%Dump.pressed.connect(_dump)
	%Pour.pressed.connect(_pour)
	%Sort.pressed.connect(func() -> void: sort_requested.emit())
	%EquipGear.pressed.connect(func() -> void: equip_requested.emit(selected_pack_id()))
	%PackList.item_selected.connect(_select_pack)
	%CacheList.item_selected.connect(_select_cache)
	%PackList.item_activated.connect(_select_pack)
	%CacheList.item_activated.connect(_select_cache)
	%TakeAll.pressed.connect(func() -> void: take_all_requested.emit())
	%PackStack.pressed.connect(_move.bind(true, true))
	%CacheStack.pressed.connect(_move.bind(false, true))
	%MoveQuantity.pressed.connect(_move_quantity)
	%Split.pressed.connect(_split)
	%DropGround.pressed.connect(_request_ground_drop)
	%Quantity.value_changed.connect(func(_value: float) -> void: _update_ground_drop())
	%MergeGround.pressed.connect(_request_ground_merge)
	%PackList.item_dropped.connect(_drop_item)
	%CacheList.item_dropped.connect(_drop_item)
	for slot: StringName in EquipmentService.SLOTS:
		var button := get_node("%%Slot_%s" % slot) as Button
		button.pressed.connect(_select_equipped.bind(slot))


func present(
	pack: InventoryState,
	cache: InventoryState,
	title: String,
	registry: DefinitionRegistry,
	wounds: Array[Dictionary],
	source_name: String = ""
) -> void:
	show()
	_source_name = source_name
	%Close.text = "返回岛上  [%s]" % InputHints.label(&"pause")
	_vessels.clear()
	for vessel: ItemStack in pack.stacks:
		var def: ItemDefinition = registry.get_definition(vessel.definition_id)
		if def.liquid_capacity_l > 0:
			_vessels[vessel.instance_id] = "%s %.2f L" % [def.resource_name, vessel.liquid_volume_l]
	other_id = cache.container_id if cache != null else &""
	refresh_ground_options(&"", [])
	%Cache.visible = cache != null
	%PackMove.visible = cache != null
	%PackStack.visible = cache != null
	%PackList.container_id = &"pack"
	%CacheList.container_id = other_id
	%MoveQuantity.visible = cache != null
	%CacheEmpty.visible = cache != null and cache.stacks.is_empty()
	%CacheTitle.text = "外部 · " + title
	%PackTitle.text = (
		"随身背包　%d / %d 格\n负重 %.2f / %s kg"
		% [
			pack.stacks.size(),
			pack.slot_limit,
			pack.total_weight_kg(registry),
			"∞" if pack.soft_weight_limit_kg == 0.0 else "%.0f" % pack.soft_weight_limit_kg
		]
	)
	_list(%PackList, pack, registry)
	_list(%CacheList, cache, registry)
	%CacheMove.disabled = cache == null or cache.stacks.is_empty()
	%CacheStack.disabled = %CacheMove.disabled
	%TakeAll.disabled = %CacheMove.disabled
	%Wounds.clear()
	for index: int in wounds.size():
		var wound: Dictionary = wounds[index]
		if not wound.bleeding and wound.clean:
			continue
		%Wounds.add_item("伤口 %d · %s" % [index + 1, "流血" if wound.bleeding else "已包扎"])
		%Wounds.set_item_metadata(%Wounds.item_count - 1, StringName(wound.wound_id))
	%Wounds.visible = %Wounds.item_count > 0
	%Notice.text = ("世界已暂停。" if _source_name.is_empty() else _source_name + "　·　选中背包里的水具取水。")
	if cache != null:
		%Notice.text = "全部拿取会尽量装入，剩余留在原处。拖到另一侧转移整组；数量框可拆分。"
	%Notice.text += (
		"　选中只看详情，明确点击才吃喝；快捷绑定 "
		+ InputHints.format_actions([&"quick_slot_1", &"quick_slot_6"], "—")
		+ "。"
	)
	_base_notice = %Notice.text
	_show_equipment(registry)
	if _active_source == other_id and other_id != &"":
		_select_cache(-1)
	else:
		_select_pack(-1)
	%Close.grab_focus()


func _list(list: ItemList, state: InventoryState, registry: DefinitionRegistry) -> void:
	var remembered: StringName = &""
	if not list.get_selected_items().is_empty():
		remembered = list.get_item_metadata(list.get_selected_items()[0]).id
	list.clear()
	if state == null:
		return
	var selected := 0
	for stack: ItemStack in state.stacks:
		var definition: ItemDefinition = registry.get_definition(stack.definition_id)
		var caption: String = definition.resource_name
		if definition.liquid_capacity_l > 0.0:
			var liquids := {"clean_water": "清水", "sea_water": "海水", "raw_water": "生水", "": "空"}
			caption += (
				"　%s %.2f L"
				% [liquids.get(String(stack.liquid_definition_id), "液体"), stack.liquid_volume_l]
			)
		elif definition.equipment_slot == &"light" and lights != null:
			caption += "　余%d分" % ceili(lights.fuel(stack.instance_id))
		elif definition.max_durability > 0.0:
			caption += "　%d/%d" % [int(stack.durability), int(definition.max_durability)]
			if stack.durability <= 0:
				caption += "（破损）"
		else:
			caption += "　× %d" % stack.quantity
		if stack.freshness_stage(registry) == &"stale":
			caption += "　将坏"
		if equipment != null and equipment.is_equipped(stack.instance_id):
			caption += " [已携带]" if definition.equipment_slot == &"light" else " [已穿戴]"
		var index := list.add_item(definition.resource_name, ItemIcons.texture(stack.definition_id))
		list.set_item_tooltip(index, caption)
		if definition.melee_damage > 0.0:
			list.set_item_tooltip(
				index,
				(
					"伤害%.0f · 距离%.2f米 · 体力%.0f\n起手%.2f秒 · 收招%.2f秒\n放入快捷栏后可在岛上持用、攻击和格挡。"
					% [
						definition.melee_damage,
						definition.melee_reach_m,
						definition.melee_stamina,
						definition.melee_windup_seconds,
						definition.melee_recovery_seconds
					]
				)
			)
		list.set_item_metadata(
			index,
			{
				"id": stack.instance_id,
				"item": stack.definition_id,
				"quantity": stack.quantity,
				"liquid": stack.liquid_definition_id,
				"gear_slot": definition.equipment_slot,
				"worn": equipment != null and equipment.is_equipped(stack.instance_id),
				"reserved":
				(
					(
						stack.quantity
						- inventory.available_quantity(state.container_id, stack.instance_id)
					)
					if inventory != null
					else 0
				),
				"fill":
				(
					stack.liquid_volume_l / definition.liquid_capacity_l
					if definition.liquid_capacity_l > 0.0
					else (
						stack.durability / definition.max_durability
						if definition.max_durability > 0.0
						else -1.0
					)
				),
				"stale": stack.freshness_stage(registry) == &"stale",
				"title": definition.resource_name,
				"details": _item_details(stack, definition, caption, registry)
			}
		)
		if stack.instance_id == remembered:
			selected = index
	if list.item_count > 0:
		list.select(selected)
	list.queue_redraw()


func _move(from_pack: bool, whole: bool = false) -> void:
	var list: ItemList = %PackList if from_pack else %CacheList
	if not list.get_selected_items().is_empty():
		var row: Dictionary = list.get_item_metadata(list.get_selected_items()[0])
		move_requested.emit(
			&"pack" if from_pack else other_id,
			row.id,
			int(row.quantity) if whole or Input.is_key_pressed(KEY_SHIFT) else 1
		)


func _select_pack(_index: int) -> void:
	_active_source = &"pack"
	%CacheList.deselect_all()
	%CacheMove.disabled = true
	%CacheStack.disabled = true
	_show_detail(%PackList)
	%Notice.text = _base_notice
	_raw_pending = false
	_dump_pending = false
	%Dump.text = "倒空"
	%Water.hide()
	var list: ItemList = %PackList
	var selected := list.get_selected_items()
	%Use.disabled = true
	%Wash.visible = false
	%PackMove.disabled = selected.is_empty()
	%PackStack.disabled = selected.is_empty()
	%Use.text = "使用一份"
	%EquipGear.hide()
	if selected.is_empty():
		return
	var row: Dictionary = list.get_item_metadata(selected[0])
	if equipment != null and row.gear_slot != &"":
		%EquipGear.show()
		%EquipGear.text = "卸下装备" if row.worn else "穿戴装备"
		var effects := {
			&"rain_cloak": "雨水打湿速度降低60%；衣物保温4℃（湿透后1℃），减伤5%。破损后失效。",
			&"hide_vest": "躯干减伤25%，可与外披叠穿；每次命中磨损1，破损后失效。",
			&"reinforced_pack": "扩容到32格/32kg，仍占格计重；卸下须先整理到24格且不超过30kg。",
			&"torch":
			"火炬可燃120分钟、照明12米；占副手，须收起后才能拉弓。%s开关，关闭保留余燃。" % InputHints.label(&"toggle_light"),
			&"lantern": "提灯腰挂照明10米，可同时用弓；空灯加入木炭1燃烧6小时，关闭保留燃料。"
		}
		%Notice.text += "\n" + effects[row.item]
		if row.gear_slot == &"light" and lights != null:
			%EquipGear.text = "收起照明" if row.worn else ("副手拿起火炬" if row.item == &"torch" else "腰挂提灯")
			var remaining := lights.fuel(row.id)
			%Use.disabled = not row.worn
			%Use.text = "熄灭 · 保留燃料" if row.worn and lights.lit else "点亮照明"
			if row.item == &"torch" and remaining <= 0.0:
				%Use.disabled = true
				%Notice.text += "\n此支火炬已燃尽，请收起并换一支。"
			elif row.item == &"lantern" and remaining <= 0.0:
				var coal := lights.charcoal_count()
				%Use.text = "装炭1并点亮"
				%Use.disabled = not row.worn or coal == 0
				%Notice.text += "\n空灯点亮需要木炭1，随身%d%s。" % [coal, "（缺1）" if coal == 0 else "（足够）"]
		return
	match String(row.item):
		"scent_pouch":
			%Use.text = "使用驱味包 · 1分钟"
			%Use.disabled = false
			%Notice.text += "\n使用后4小时野兽嗅觉距离减半；不影响视听，不对人类或未知生物生效。"
		"note_z01_b":
			%Use.text = "阅读海图"
			%Use.disabled = false
		"canteen", "clay_pot":
			_prepare_water(row)
			%Use.text = "喝 0.25 L"
			%Use.disabled = row.liquid == &""
			%Wash.visible = %Wounds.visible and row.liquid == &"clean_water"
		"salve", "antibiotic", "splint":
			%Use.text = {"salve": "敷药 · 4分钟", "antibiotic": "服用抗感染药 · 1分钟", "splint": "固定夹板 · 5分钟"}[String(
				row.item
			)]
			%Use.disabled = false
			%Notice.text += (
				"\n"
				+ {
					"salve": "清除感染，4小时缓慢恢复12生命；效果不能叠加。",
					"antibiotic": "清除感染，没有额外瞬时回血。",
					"splint": "用于当前扭伤；移动或受伤会中断，完成前不扣物品。"
				}[String(row.item)]
			)
		"bandage":
			%Use.text = "包扎所选伤口"
			%Use.disabled = not %Wounds.visible
		_:
			if (
				row.item
				in [
					&"root_crop",
					&"stew",
					&"herbal_tea",
					&"berry",
					&"biscuit",
					&"cooked_shellfish",
					&"shellfish",
					&"spoiled_food",
					&"raw_meat",
					&"cooked_meat",
					&"raw_fish",
					&"cooked_fish",
					&"smoked_fish",
					&"smoked_meat"
				]
			):
				%Use.text = "使用一份 · 喝茶" if row.item == &"herbal_tea" else "使用一份 · 进食"
				%Use.disabled = false


func _prepare_water(row: Dictionary) -> void:
	%Water.visible = other_id == &""
	%Quarter.visible = not _source_name.is_empty()
	%Litre.visible = %Quarter.visible
	%Dump.disabled = row.liquid == &""
	%PourTarget.clear()
	for vessel_id: StringName in _vessels:
		if vessel_id != row.id:
			%PourTarget.add_item("倒入　" + _vessels[vessel_id])
			%PourTarget.set_item_metadata(%PourTarget.item_count - 1, vessel_id)
	%PourTarget.visible = %PourTarget.item_count > 0
	%Pour.visible = %PourTarget.visible
	%Pour.disabled = row.liquid == &""


func selected_pack_id() -> StringName:
	if _active_source != &"pack":
		return &""
	var index: PackedInt32Array = %PackList.get_selected_items()
	if index.is_empty() or %CacheList.has_focus():
		return &""
	return %PackList.get_item_metadata(index[0]).id


func select_pack_item(id: StringName) -> void:
	for index: int in %PackList.item_count:
		if %PackList.get_item_metadata(index).id == id:
			%PackList.select(index)
			%PackList.ensure_current_is_visible()
			_select_pack(index)
			return


func _selected_vessel() -> StringName:
	var row: Dictionary = %PackList.get_item_metadata(%PackList.get_selected_items()[0])
	return row.id


func _collect(amount: float) -> void:
	collect_requested.emit(_selected_vessel(), amount)


func _pour() -> void:
	pour_requested.emit(_selected_vessel(), %PourTarget.get_item_metadata(%PourTarget.selected))


func _dump() -> void:
	if _dump_pending:
		pour_requested.emit(_selected_vessel(), &"")
	else:
		_dump_pending = true
		%Dump.text = "确认倒空"
		%Notice.text = "再次点击将倒掉所选水具里的全部液体。"


func _use(wash: bool) -> void:
	if (
		_active_source != &"pack"
		or %PackList.get_selected_items().is_empty()
		or %Use.disabled and not wash
	):
		return
	var index: int = %PackList.get_selected_items()[0]
	var row: Dictionary = %PackList.get_item_metadata(index)
	if row.gear_slot == &"light":
		light_toggle_requested.emit(row.id)
		return
	var wound: StringName = &""
	if (wash or row.item == &"bandage") and %Wounds.selected >= 0:
		wound = %Wounds.get_item_metadata(%Wounds.selected)
	use_requested.emit(row.id, wound, _raw_pending)


func show_error(reason: StringName) -> void:
	var messages := {
		"no_capacity": "容器空间或负重不足。剩余物品保留在原处。",
		"invalid_quantity": "数量须大于零；拆分数量须小于整组数量。",
		"nothing_to_take": "已取空 / 暂无可取物品。",
		"partial_transfer": "已拿取可装下的物品。容量不足、预留或穿戴物仍在原处。",
		"mixed_liquids": "水具中装有其他液体。可先分装或倒空。",
		"reserved_items": "物品正在使用。",
		"equipped_item": "先卸下这件装备，再存放或丢弃。",
		"pack_slots_full": "先把随身物资整理到24格以内，再卸下加固背包。物品已保留。",
		"pack_too_heavy": "先把随身总重量减到30kg以内，再卸下加固背包。物品已保留。",
		"confirm_unsafe_food": "生食或腐坏食物会中毒六小时。再次点击进食可确认。",
		"confirm_raw_water": "喝生水会中毒六小时。再次点击饮用可确认。",
		"undrinkable": "海水无法直接饮用。",
		"insufficient_liquid": "水量不足 0.25 L。",
		"wound_unavailable": "所选伤口无需这项处理。",
		"action_busy": "先完成或移动取消当前动作。",
		"effect_active": "当前效果仍在生效，无须重复使用。",
		"treatment_not_needed": "当前没有需要这项药物处理的伤势。"
	}
	_raw_pending = reason in [&"confirm_raw_water", &"confirm_unsafe_food"]
	%Notice.text = messages.get(String(reason), "操作未完成 · " + String(reason))


func _show_equipment(registry: DefinitionRegistry) -> void:
	%EquipmentStatus.visible = equipment != null
	if equipment == null:
		return
	var rows: Array[String] = []
	var titles := {&"body": "躯干", &"outer": "外披", &"pack": "背包", &"light": "照明"}
	for slot: StringName in EquipmentService.SLOTS:
		var item := equipment.equipped_item(slot)
		var title := "普通衣物" if slot == &"body" else ("24格 · 24kg" if slot == &"pack" else "无")
		var short_title := "普通衣物" if slot == &"body" else ("24格/24kg" if slot == &"pack" else "无")
		if item != null:
			var definition: ItemDefinition = registry.get_definition(item.definition_id)
			title = definition.resource_name
			short_title = definition.resource_name
			if definition.max_durability > 0.0:
				title += " %d/%d" % [ceili(item.durability), ceili(definition.max_durability)]
				if item.durability <= 0.0:
					title += "（破损）"
			elif slot == &"pack":
				title += " 32格/32kg"
			elif slot == &"light" and lights != null:
				title += (
					" · 余%d分 · %s"
					% [ceili(lights.fuel(item.instance_id)), "亮" if lights.lit else "灭"]
				)
		var button := get_node("%%Slot_%s" % slot) as Button
		button.text = "%s\n%s" % [titles[slot], short_title]
		button.tooltip_text = "%s：%s\n点击定位背包中的装备；详情可穿戴/卸下。" % [titles[slot], title]
		button.icon = ItemIcons.texture(item.definition_id) if item != null else null
		button.disabled = item == null
		if (
			item != null
			and item.durability <= 0.0
			and registry.get_definition(item.definition_id).max_durability > 0.0
		):
			rows.append("%s破损" % titles[slot])
	%EquipmentStatus.text = "衣甲减伤 %d%%\n穿戴物仍占格计重。" % roundi(equipment.armor() * 100.0)
	if not rows.is_empty():
		%EquipmentStatus.text += "\n" + "、".join(rows)


func _select_equipped(slot: StringName) -> void:
	var stack := equipment.equipped_item(slot)
	if stack != null:
		select_pack_item(stack.instance_id)


func _select_cache(_index: int) -> void:
	_active_source = other_id
	%PackList.deselect_all()
	%PackMove.disabled = true
	%PackStack.disabled = true
	%CacheMove.disabled = %CacheList.get_selected_items().is_empty()
	%CacheStack.disabled = %CacheMove.disabled
	_raw_pending = false
	_dump_pending = false
	%Water.hide()
	%Use.disabled = true
	%EquipGear.hide()
	%Wash.hide()
	_show_detail(%CacheList)


func _show_detail(list: ItemList) -> void:
	var selected := list.get_selected_items()
	%Split.disabled = true
	%MoveQuantity.disabled = selected.is_empty()
	if selected.is_empty():
		%DetailName.text = "选择物品"
		%DetailIcon.texture = null
		%DetailText.text = "选中图标查看数量与状态。"
		_update_ground_drop()
		return
	var row: Dictionary = list.get_item_metadata(selected[0])
	%DetailName.text = row.title
	%DetailIcon.texture = ItemIcons.texture(row.item)
	%DetailText.text = ("随身物品\n" if _active_source == &"pack" else "外部容器 → 随身\n") + row.details
	if row.reserved > 0:
		%DetailText.text += "\n动作预留 %d 件；保留原处。" % row.reserved
	%Quantity.max_value = row.quantity
	%Quantity.value = minf(%Quantity.value, row.quantity)
	%Split.disabled = row.quantity <= 1 or row.quantity - row.reserved <= 0 or row.worn
	%Split.text = "拆分所选数量"
	_update_ground_drop()


func _update_ground_drop() -> void:
	var quantity := int(%Quantity.value)
	%DropGround.text = "丢到脚边 %d 件" % quantity
	%DropGround.disabled = true
	if _active_source != &"pack" or %PackList.get_selected_items().is_empty():
		return
	var row: Dictionary = %PackList.get_item_metadata(%PackList.get_selected_items()[0])
	%DropGround.disabled = row.worn or quantity > row.quantity - row.reserved
	%DropGround.tooltip_text = ("先卸下这件装备，再丢弃。" if row.worn else "丢弃所选数量；动作预留的物品留在原处。")


func _request_ground_drop() -> void:
	if not visible or %DropGround.disabled or _active_source != &"pack":
		return
	var row: Dictionary = %PackList.get_item_metadata(%PackList.get_selected_items()[0])
	drop_requested.emit(row.id, int(%Quantity.value))


func refresh_ground_options(opened_id: StringName, neighbors: Array[Dictionary]) -> void:
	var choices: OptionButton = %GroundSources
	var previous: StringName = &""
	if choices.selected >= 0:
		previous = choices.get_item_metadata(choices.selected)
	choices.clear()
	_ground_target = opened_id if opened_id != &"" and opened_id == other_id else &""
	%GroundMerge.visible = _ground_target != &""
	%MergeGround.disabled = true
	if _ground_target == &"":
		return
	for row: Dictionary in neighbors:
		if row.id == _ground_target:
			continue
		var caption := "%s · %d / 24格 · %.1f米" % [row.name, row.slots, row.distance_m]
		choices.add_item(caption)
		var index := choices.item_count - 1
		choices.set_item_metadata(index, row.id)
		choices.set_item_tooltip(index, caption)
		if row.id == previous:
			choices.select(index)
	%MergeGround.disabled = choices.item_count == 0
	choices.disabled = %MergeGround.disabled
	if choices.item_count == 0:
		choices.add_item("附近没有可合并地面袋")
		choices.set_item_metadata(0, &"")


func _request_ground_merge() -> void:
	if (
		not visible
		or not %GroundMerge.visible
		or %MergeGround.disabled
		or _ground_target != other_id
	):
		return
	var choices: OptionButton = %GroundSources
	merge_requested.emit(choices.get_item_metadata(choices.selected), _ground_target)


func _move_quantity() -> void:
	var list: ItemList = %PackList if _active_source == &"pack" else %CacheList
	if not list.get_selected_items().is_empty():
		var row: Dictionary = list.get_item_metadata(list.get_selected_items()[0])
		move_requested.emit(_active_source, row.id, int(%Quantity.value))


func _split() -> void:
	var list: ItemList = %PackList if _active_source == &"pack" else %CacheList
	if not list.get_selected_items().is_empty():
		var row: Dictionary = list.get_item_metadata(list.get_selected_items()[0])
		split_requested.emit(_active_source, row.id, int(%Quantity.value))


func _drop_item(source: StringName, item: StringName, quantity: int) -> void:
	if other_id != &"":
		move_requested.emit(source, item, quantity)


func _item_details(
	stack: ItemStack, definition: ItemDefinition, caption: String, registry: DefinitionRegistry
) -> String:
	var details := (
		caption
		+ (
			"\n单件 %.2f kg · 共 %.2f kg"
			% [
				definition.unit_weight,
				definition.unit_weight * stack.quantity + stack.liquid_volume_l
			]
		)
	)
	if definition.liquid_capacity_l > 0.0:
		details += "\n容量%.2fL；每次喝0.25L。" % definition.liquid_capacity_l
	elif definition.shelf_life_game_minutes > 0.0:
		details += "\n新鲜期剩余 %.0f 分钟。" % stack.freshness_remaining_game_minutes
	if definition.melee_damage > 0.0:
		details += (
			"\n伤害 %.0f · 距离 %.2f 米\n体力 %.0f · 起手 %.2f 秒"
			% [
				definition.melee_damage,
				definition.melee_reach_m,
				definition.melee_stamina,
				definition.melee_windup_seconds
			]
		)
	if (
		stack.freshness_stage(registry) == &"expired"
		or stack.definition_id in [&"spoiled_food", &"raw_meat", &"raw_fish", &"shellfish"]
	):
		details += "\n生食或腐坏：食用有中毒风险。"
	return details


func apply_preferences(values: Dictionary) -> void:
	var factor := float(values.get("ui_scale", 1.0)) * float(values.get("text_scale", 1.0))
	if _base_font_sizes.is_empty():
		for child: Node in find_children("*", "Control", true, false):
			var control := child as Control
			if control.has_theme_font_size_override("font_size"):
				_base_font_sizes[control] = control.get_theme_font_size("font_size")
	for control: Control in _base_font_sizes:
		control.add_theme_font_size_override(
			"font_size", roundi(_base_font_sizes[control] * factor)
		)
	for grid: InventoryItemGrid in [%PackList, %CacheList]:
		grid.max_columns = 2 if factor > 1.2 else 3
		grid.fixed_column_width = 128 if factor > 1.2 else 88
		grid.fixed_icon_size = Vector2i.ONE * roundi(48 * minf(factor, 1.5))
		grid.custom_minimum_size.y = 302 * minf(factor, 1.5)
	%Close.text = "返回岛上 [%s]" % InputHints.label(&"pause")
