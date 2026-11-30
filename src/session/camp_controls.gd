class_name CampControls
extends ColorRect

signal kitchen_requested
signal sleep_requested(id: StringName)
signal pause_changed
signal tend_requested(id: StringName, use_drill: bool)
signal lookout_requested(id: StringName)

const PLANS: Array[StringName] = [
	&"b_firepit",
	&"b_lean_to",
	&"b_chest",
	&"b_repair_bench",
	&"b_radio_desk",
	&"b_signal_brazier",
	&"b_garden",
	&"b_rain_barrel",
	&"b_kiln",
	&"b_distiller",
	&"b_workbench",
	&"b_fish_trap",
	&"b_smoker",
	&"b_snare",
	&"b_lookout",
	&"b_barricade",
	&"b_hut",
	&"b_medical_cot",
	&"b_lamp_post"
]
const REASONS := {
	"needs_shelter": "休养床须整块放在完好棚或木屋的地板内",
	"uncleared_ruins": "先回收并清理此处残骸",
	"needs_fishing_anchor": "捕鱼笼须放在空的浅水锚点标桩上",
	"needs_forest": "套索需要棕榈林草地，路面不可放置",
	"indoor_only_furniture": "屋内只可放箱子、工作台、修理台、休养床和收听台",
	"outside_floor": "家具必须完整放在同一屋内地板上",
	"bed_space": "内置床位须留空，并保留通往床的路",
	"needs_soil": "种植床的四格都需要草地或泥土",
	"missing_blueprint": "先获取这座设施的图纸",
	"out_of_reach": "靠近一些，营建范围为 3 米",
	"protected_path": "主路须保持畅通",
	"blocked_ground": "水面、岩墙或已占用位置无法建造",
	"high_tide": "此处低于高潮线",
	"player_space": "给角色和出生点留出空间",
	"blocked_entrance": "交互口被阻挡，按 {rotate_building} 旋转",
	"protected_site": "此处已有物资或设施入口",
	"blocks_route": "此处会封死通路",
	"insufficient_items": "可用建材不足，请在建造菜单核对数量",
	"action_busy": "当前动作尚未完成"
}
var knows_plan: Callable
var previewing := false
var facing := 0
var facility_id: StringName
var building_id: StringName = &"b_firepit"
var _supplies: SupplyActions
var _barrel_panel: RainBarrelPanel
var _kiln_panel: KilnPanel
var _distiller_panel: DistillerPanel
var _fish_panel: FishTrapPanel
var _smoker_panel: SmokerPanel
var _hut_panel: HutPanel
var _snare_panel: SnarePanel
var _registry: DefinitionRegistry
var _counts: Dictionary[StringName, int] = {}
var _ghost: Sprite2D
var _door: Polygon2D
var _site := Vector2i.MAX
var _player_position := Vector2.INF
var _last_facing := -1
var _hint := ""
var _selected_plan := 0


func _ready() -> void:
	%ChooseFire.pressed.connect(_begin)
	%BuildingChoice.item_selected.connect(_choose_plan)
	%Drill.pressed.connect(func() -> void: tend_requested.emit(facility_id, true))
	%Back.pressed.connect(dismiss)
	%Kitchen.pressed.connect(func() -> void: kitchen_requested.emit())
	for primary: Button in [%ChooseFire, %Kitchen]:
		primary.focus_entered.connect(func() -> void: %CampScroll.scroll_vertical = 0)
	%BuildingChoice.visibility_changed.connect(
		func() -> void:
			%Preview.visible = %BuildingChoice.visible
			%Requirement.visible = %BuildingChoice.visible and not %Requirement.text.is_empty()
	)


func attach(island: Node2D, registry: DefinitionRegistry, supplies: SupplyActions) -> void:
	_registry = registry
	_supplies = supplies
	_barrel_panel = preload("res://src/session/rain_barrel_panel.gd").new()
	_barrel_panel.name = "RainBarrelPanel"
	_kiln_panel = preload("res://src/session/kiln_panel.gd").new()
	_kiln_panel.name = "KilnPanel"
	_distiller_panel = preload("res://src/session/distiller_panel.gd").new()
	_distiller_panel.name = "DistillerPanel"
	_fish_panel = preload("res://src/session/fish_trap_panel.gd").new()
	_fish_panel.name = "FishTrapPanel"
	_smoker_panel = preload("res://src/session/smoker_panel.gd").new()
	_smoker_panel.name = "SmokerPanel"
	_snare_panel = preload("res://src/session/snare_panel.gd").new()
	_snare_panel.name = "SnarePanel"
	_snare_panel.focus_requested.connect(focus_available)
	_hut_panel = preload("res://src/session/hut_panel.gd").new()
	_hut_panel.name = "HutPanel"
	_hut_panel.sleep_requested.connect(func() -> void: sleep_requested.emit(facility_id))
	var items: Control = %Stock.get_parent()
	for panel: Control in [
		_barrel_panel,
		_kiln_panel,
		_distiller_panel,
		_fish_panel,
		_smoker_panel,
		_snare_panel,
		_hut_panel
	]:
		items.add_child(panel)
		items.move_child(panel, %Stock.get_index() + 1)
	for i: int in 4:
		var row := Button.new()
		row.pressed.connect(_tend_plot.bind(i))
		%Plots.add_child(row)
	for id: StringName in PLANS:
		var plan: BuildingDefinition = registry.get_definition(id)
		%BuildingChoice.add_icon_item(_preview_texture(plan), plan.resource_name)
	_ghost = Sprite2D.new()
	_ghost.z_index = 8
	_ghost.hide()
	island.add_child(_ghost)
	_door = Polygon2D.new()
	_door.polygon = PackedVector2Array([Vector2(-4, -2), Vector2(4, -2), Vector2(0, 3)])
	_ghost.add_child(_door)


func focus_available() -> void:
	var focused := get_viewport().gui_get_focus_owner()
	if (
		focused != null
		and is_ancestor_of(focused)
		and focused.is_visible_in_tree()
		and not (focused is BaseButton and focused.disabled)
	):
		return
	if _snare_panel.visible and _snare_panel.focus_available():
		return
	if %Kitchen.visible and not %Kitchen.disabled:
		%Kitchen.grab_focus()
	elif %ChooseFire.visible and not %ChooseFire.disabled:
		%ChooseFire.grab_focus()
	else:
		%Back.grab_focus()


func open(counts: Dictionary[StringName, int]) -> void:
	%SignalFire.hide()
	%ChooseFire.show()
	%Back.text = InputHints.text("返回岛上  [{pause}]")
	facility_id = &""
	_counts = counts
	%BuildingChoice.show()
	%BuildingChoice.select(_selected_plan)
	_choose_plan(_selected_plan)
	%Kitchen.hide()
	%Drill.hide()
	%Title.text = "营地建造"
	%ChooseFire.text = "选择位置"
	%CampScroll.scroll_vertical = 0
	show()
	pause_changed.emit()
	%BuildingChoice.grab_focus()


func _choose_plan(index: int) -> void:
	_selected_plan = index
	building_id = PLANS[index]
	var plan: BuildingDefinition = _registry.get_definition(building_id)
	%Preview.texture = _preview_texture(plan)
	%Preview.show()
	%Heading.text = (
		"%s　%d × %d 米　·　施工 %d 分钟"
		% [plan.resource_name, plan.footprint.x, plan.footprint.y, int(plan.duration_game_minutes)]
	)
	var costs: Array[String] = []
	for id: StringName in plan.materials:
		costs.append(
			(
				"%s　可用 %d / 需要 %d%s"
				% [
					_registry.get_definition(id).resource_name,
					_counts.get(id, 0),
					plan.materials[id],
					(
						"　·　缺 %d" % (plan.materials[id] - _counts.get(id, 0))
						if _counts.get(id, 0) < plan.materials[id]
						else "　·　已备齐"
					)
				]
			)
		)
	var unlocked: bool = plan.required_plan == &"" or knows_plan.call(plan.required_plan)
	%ChooseFire.disabled = not unlocked
	%Stock.text = "\n".join(costs)
	%Requirement.text = ""
	if not unlocked:
		%Requirement.text = (
			"尚未掌握图纸：\n"
			+ {
				&"b_hut": "巡线营（286，198）施工册，或维修宿舍（343，119）施工图柜。",
				&"b_smoker": "去旧炭场工具板抄录烟熏图样，或查看东码头渔工图纸箱。",
				&"b_distiller": "去湿地泵房查看检修页，或到观察站水处理架抄录图样。",
				&"b_repair_bench": "去渔具铺读维修册，或到山腰仓查工具架。",
				&"b_radio_desk": "先在岬灯中继站安装备用电源。",
				&"b_signal_brazier": "白天去已通电的岬灯机房联络船台，可取得图纸。"
			}[building_id]
		)
	%Requirement.visible = not unlocked


func _begin() -> void:
	if facility_id != &"":
		if building_id in [&"b_lean_to", &"b_medical_cot"]:
			sleep_requested.emit(facility_id)
		elif building_id == &"b_lookout":
			lookout_requested.emit(facility_id)
		else:
			tend_requested.emit(facility_id, false)
		return
	hide()
	previewing = true
	facing = 0
	_last_facing = -1
	_ghost.show()
	pause_changed.emit()


func dismiss() -> void:
	_barrel_panel.hide()
	_kiln_panel.hide()
	_distiller_panel.hide()
	_fish_panel.hide()
	_smoker_panel.hide()
	_snare_panel.hide()
	_hut_panel.hide()
	%Plots.hide()
	%Board.hide()
	%Stay.hide()
	%Preview.hide()
	hide()
	facility_id = &""
	previewing = false
	_ghost.hide()
	pause_changed.emit()


func inspect_facility(
	facility: BuildingState, rescue: StringName, own_signal: bool, minute := 0.0
) -> void:
	if facility.definition_id == &"b_lamp_post":
		show_lamp(facility)
		return
	if facility.definition_id == &"b_hut":
		facility_id = facility.instance_id
		building_id = facility.definition_id
		%Back.text = InputHints.text("返回岛上  [{pause}]")
		for control: Control in [
			%BuildingChoice, %ChooseFire, %Kitchen, %Drill, %Plots, %SignalFire, %Board, %Stay
		]:
			control.hide()
		%Title.text = "风雨木屋"
		%Heading.text = "一床位 · 遮暴雨 · 保温+6℃"
		%Stock.text = "4×4可走地板，可摆箱子与工位。\n两格门洞须留通路，不额外提供物品格。"
		_hut_panel.present(facility, _supplies)
		show()
		pause_changed.emit()
		%Back.grab_focus()
		return
	if facility.definition_id == &"b_lookout":
		show_lookout(facility)
		return
	if (
		facility.barrel != null
		or facility.kiln != null
		or facility.distiller != null
		or facility.fish_trap != null
		or facility.smoker != null
		or facility.snare != null
	):
		facility_id = facility.instance_id
		building_id = facility.definition_id
		show_facility_preview(facility)
		for control: Control in [
			%SignalFire, %ChooseFire, %BuildingChoice, %Kitchen, %Drill, %Plots, %Board, %Stay
		]:
			control.hide()
		%Back.text = InputHints.text("返回岛上　[{pause}]")
		%Title.text = _registry.get_definition(facility.definition_id).resource_name
		if facility.snare != null:
			%Heading.text = "浆果1、12小时 → 生肉1"
			%Stock.text = "林地专用；同区域每日共4份，猎获最多存2。"
			_snare_panel.present(facility, _supplies, minute)
		elif facility.smoker != null:
			%Heading.text = "用盐与慢烟保存食物　·　开工后可以离开"
			%Stock.text = "原料与产物各 10 格；最多三批依序加工。"
			_smoker_panel.present(facility, _supplies)
		elif facility.fish_trap != null:
			%Heading.text = "鱼饵 1、6 小时 → 生鱼 1"
			%Stock.text = "同一区域每天共 8 鱼；各笼最多存 4。"
			_fish_panel.present(facility, _supplies, minute)
		elif facility.kiln != null:
			%Heading.text = "烧炭或炼矿　·　开工后可以离开"
			%Stock.text = "原料、产物各 10 格；取消保留未用原料。"
			_kiln_panel.present(facility, _supplies)
		elif facility.distiller != null:
			%Heading.text = "海水 2 L、木炭 1 → 清水 1 L　·　10 分钟"
			%Stock.text = "开工后自动续批；缺料或水箱满时停等。"
			_distiller_panel.present(facility, _supplies)
		else:
			%Heading.text = "雨水每小时 2 L，暴雨 4 L；晒盐用海水。"
			%Stock.text = "切换模式前须取空液体和产物。"
			_barrel_panel.present(facility, _supplies)
		show()
		pause_changed.emit()
		return
	if facility.garden == null:
		if facility.definition_id in [&"b_lean_to", &"b_medical_cot"]:
			show_bed(facility)
		else:
			show_fire(facility, rescue, own_signal)
		return
	facility_id = facility.instance_id
	building_id = facility.definition_id
	for control: Control in [%SignalFire, %ChooseFire, %BuildingChoice, %Kitchen, %Drill]:
		control.hide()
	%Title.text = "种植床"
	show_facility_preview(facility)
	%Heading.text = "四穴根菜　·　足水生长 48 小时可收获"
	%Back.text = InputHints.text("返回岛上　[{pause}]")
	%Plots.show()
	_refresh_plots()
	show()
	pause_changed.emit()
	%Plots.get_child(0).grab_focus()


func _refresh_plots() -> void:
	var bed: GardenBed = _supplies.buildings.facilities[facility_id].garden
	var seeds: int = _supplies.crafting.ingredient_counts(&"").get(&"seed", 0)
	%Stock.text = "随身种子 %d　·　播种用清水 0.50 L，第二天 0.25 L，雨天可免浇。" % seeds
	for i: int in 4:
		var button: Button = %Plots.get_child(i)
		var state := bed.stage(i)
		var line: String
		match state:
			GardenBed.Stage.EMPTY:
				line = "空土　·　播种"
			GardenBed.Stage.DRY:
				line = "缺水停长　·　浇清水"
			GardenBed.Stage.RIPE:
				line = "已成熟　·　收获根菜 4、种子 2"
			GardenBed.Stage.ROTTEN:
				line = "已过熟　·　回收腐食 2、种子 1"
			_:
				line = "长叶" if state == GardenBed.Stage.LEAVES else "出苗"
		if state in [GardenBed.Stage.SPROUT, GardenBed.Stage.LEAVES]:
			line += "　·　已生长 %.1f / 48 小时" % (bed.age[i] / 60.0)
		button.text = "第 %d 穴　　 %s" % [i + 1, line]
		button.disabled = state in [GardenBed.Stage.LEAVES, GardenBed.Stage.SPROUT]


func _tend_plot(plot: int) -> void:
	var facility: BuildingState = _supplies.buildings.facilities[facility_id]
	if facility.health <= 0 or _supplies.active != null:
		%Stock.text = "请先完成手上的动作，确认种植床完好。"
		return
	var result := facility.garden.tend(plot, _supplies.inventory, _supplies.locks)
	_refresh_plots()
	if result.ok:
		_supplies.feedback.emit("已照料第 %d 穴。" % (plot + 1))
	else:
		%Stock.text = (
			{
				&"needs_clean_water": "清水不足。请带一壶煮好的清水。",
				&"needs_seed": "缺少种子。去林务小屋找储备页，或在林地采十二次长草。",
				&"no_capacity": "背包已满。作物还在地里，腾出空间再收。",
				&"growing": "根菜还在生长。"
			}
			. get(result.code, String(result.code))
		)


func show_bed(bed: BuildingState) -> void:
	%CampScroll.scroll_vertical = 0
	%SignalFire.hide()
	%ChooseFire.show()
	%Back.text = InputHints.text("返回岛上  [{pause}]")
	facility_id = bed.instance_id
	building_id = bed.definition_id
	%BuildingChoice.hide()
	show_facility_preview(bed)
	%Kitchen.hide()
	%Drill.hide()
	var medical := bed.definition_id == &"b_medical_cot"
	%Title.text = "休养床" if medical else "简易棚"
	%Heading.text = "在有效遮蔽内休养 · 恢复4生命/小时" if medical else "一张床位　·　可避普通雨"
	%Stock.text = (
		"仍需食水均高于40、无流血及感染；失去遮蔽会停用。"
		if medical
		else InputHints.text(
			"睡眠 8 小时　·　暴雨会惊醒。\n" + "饱腹和水分均须大于 20；先止血，避开警戒的敌人。\n" + "床位须保持完好；睡眠中可按 {interact} 起身。"
		)
	)
	%ChooseFire.disabled = medical and _supplies.buildings.bed_cover(bed.instance_id) == &""
	if %ChooseFire.disabled:
		%Stock.text = "当前无有效遮蔽，床已停用。\n重建棚或木屋后才能休养。"
	%ChooseFire.text = "躺下休息 · 8小时"
	show()
	pause_changed.emit()
	focus_available()


func show_lookout(lookout: BuildingState) -> void:
	facility_id = lookout.instance_id
	building_id = lookout.definition_id
	for control: Control in [%BuildingChoice, %Kitchen, %Drill, %Plots, %SignalFire, %Board, %Stay]:
		control.hide()
	%Title.text = "观察台"
	%Heading.text = "远望周围40米的地标轮廓"
	%Stock.text = "不消耗物资；到场后才能调查、取物或读取记录。"
	%Stock.show()
	%ChooseFire.text = "远望并查看岛图"
	%ChooseFire.disabled = lookout.health <= 0
	%ChooseFire.show()
	%Back.text = InputHints.text("返回岛上  [{pause}]")
	show()
	pause_changed.emit()
	focus_available()


func show_fire(
	fire: BuildingState, signal_status: StringName = &"none", own_signal := false
) -> void:
	%CampScroll.scroll_vertical = 0
	%SignalFire.visible = (
		fire.definition_id == &"b_signal_brazier" and (signal_status == &"booked" or own_signal)
	)
	%SignalFire.text = "取消本次信号（燃料不退）" if own_signal else "发出信号　·　木料 8、树脂 2"
	%ChooseFire.show()
	%Back.text = InputHints.text("返回岛上  [{pause}]")
	facility_id = fire.instance_id
	building_id = fire.definition_id
	%BuildingChoice.hide()
	show_facility_preview(fire)
	%Kitchen.visible = fire.lit and fire.definition_id == &"b_firepit"
	%Drill.visible = not fire.lit
	%Drill.text = (
		"钻木重燃　·　10 分钟"
		if fire.fuel_minutes > FacilityService.FUEL_EPSILON_MINUTES
		else "钻木取火　·　木料 × 1　·　10 分钟"
	)
	%ChooseFire.disabled = false
	%Title.text = _registry.get_definition(fire.definition_id).resource_name
	%Heading.text = "正在燃烧　·　3 米内可取暖" if fire.lit else "尚未点燃"
	%Stock.text = "剩余燃料　%.1f / 600 分钟" % fire.fuel_minutes
	%ChooseFire.text = (
		"添加木料 × 1"
		if fire.lit
		else (
			"用火柴 × 1 重燃"
			if fire.fuel_minutes > FacilityService.FUEL_EPSILON_MINUTES
			else "点火　木料 × 1、火柴 × 1"
		)
	)
	if fire.definition_id == &"b_firepit" and _supplies != null:
		_show_fire_supplies(fire)
	%Stock.visible = true
	if own_signal:
		%Heading.text = "烟柱已升起　·　火盆耐久 %d / 300" % ceili(fire.health)
		%Stock.text = "守在浮标 48 米内。取消会立即熄灭信号。"
		%ChooseFire.hide()
		%Drill.hide()
	elif fire.health <= 0:
		%Heading.text = "火盆已被击毁，须在浮标旁另建。"
		%ChooseFire.disabled = true
		%Drill.hide()
		%SignalFire.hide()
	show()
	pause_changed.emit()
	if own_signal:
		%Back.grab_focus()
	elif %Kitchen.visible:
		%Kitchen.grab_focus()
	else:
		%ChooseFire.grab_focus()


func show_facility_preview(facility: BuildingState) -> void:
	var definition: BuildingDefinition = _registry.get_definition(facility.definition_id)
	%Preview.texture = _preview_texture(definition, WorldView.facility_frame(facility))
	%Preview.show()


func _preview_texture(definition: BuildingDefinition, frame_index := 0) -> Texture2D:
	if definition.roof_texture != null:
		return definition.roof_texture
	if definition.visual_frames > 1:
		var frame_width := definition.texture.get_width() / float(definition.visual_frames)
		var frame := AtlasTexture.new()
		frame.atlas = definition.texture
		frame.region = Rect2(
			Vector2(frame_width * frame_index, 0.0),
			Vector2(frame_width, definition.texture.get_height())
		)
		return frame
	return definition.texture


func _show_fire_supplies(fire: BuildingState) -> void:
	var counts := _supplies.crafting.ingredient_counts(&"")
	var wood: int = counts.get(&"wood", 0)
	var matches: int = counts.get(&"match", 0)
	var drills := 0
	for stack: ItemStack in _supplies.inventory.get_inventory(&"pack").stacks:
		if stack.definition_id == &"drill" and stack.durability >= 1.0:
			drills += _supplies.inventory.available_quantity(&"pack", stack.instance_id)
	%Stock.text += "\n可用木料 %d　·　火柴 %d\n可用钻木器 %d（每次磨损耐久 1）" % [wood, matches, drills]
	if fire.lit:
		%Stock.text += "\n木料 1 份可续燃 60 分钟；下方进入炊煮、烧水或烧陶。"
		if wood == 0:
			%ChooseFire.text += "\n缺木料 × 1"
		return
	var needs_wood := fire.fuel_minutes <= FacilityService.FUEL_EPSILON_MINUTES
	if not needs_wood:
		%Stock.text += "\n余燃料可重燃，无须另加木料。"
	%Drill.text += "　·　耐久 × 1"
	var match_missing: Array[String] = []
	var drill_missing: Array[String] = []
	if needs_wood and wood == 0:
		match_missing.append("木料 × 1")
		drill_missing.append("木料 × 1")
	if matches == 0:
		match_missing.append("火柴 × 1")
	if drills == 0:
		drill_missing.append("可用钻木器")
	if not match_missing.is_empty():
		%ChooseFire.text += "\n缺" + "、".join(match_missing)
	if not drill_missing.is_empty():
		%Drill.text += "\n缺" + "、".join(drill_missing)


func show_lamp(lamp: BuildingState) -> void:
	facility_id = lamp.instance_id
	building_id = lamp.definition_id
	for control: Control in [%BuildingChoice, %Kitchen, %Drill, %Plots, %SignalFire, %Board, %Stay]:
		control.hide()
	%Title.text = "营地灯架"
	%Heading.text = "正在照明" if lamp.lit else "灯已关闭 · 余量保留"
	%Stock.text = (
		"照明半径12米；木炭1可用6小时。\n剩余照明 %d 分钟；暴雨十分钟后熄灭。\n灯光会引来附近看得见它的拾荒者。" % ceili(lamp.fuel_minutes)
	)
	var charcoal: int = _supplies.crafting.ingredient_counts(&"").get(&"charcoal", 0)
	%Stock.text += "\n随身木炭 %d" % charcoal
	if lamp.fuel_minutes <= FacilityService.FUEL_EPSILON_MINUTES and charcoal == 0:
		%Stock.text += " · 缺少木炭1"
	%Stock.show()
	%ChooseFire.text = (
		"关灯 · 保留余量"
		if lamp.lit
		else (
			"开灯 · 使用剩余燃料"
			if lamp.fuel_minutes > FacilityService.FUEL_EPSILON_MINUTES
			else "加入木炭 ×1 并开灯"
		)
	)
	%ChooseFire.disabled = lamp.health <= 0
	%ChooseFire.show()
	%Back.text = InputHints.text("返回岛上  [{pause}]")
	show()
	pause_changed.emit()
	focus_available()


func show_arrival() -> void:
	facility_id = &""
	for control: Control in [%BuildingChoice, %Kitchen, %Drill, %SignalFire, %ChooseFire]:
		control.hide()
	%Title.text = "救援艇抵达"
	%Heading.text = "红白浮标旁传来两声短笛。"
	%Stock.text = "小艇等候 60 游戏分钟。可以继续留在岛上。"
	%Back.text = "前往浮标 / 返回岛上"
	show()
	pause_changed.emit()
	%Back.grab_focus()


func show_boarding(minutes_left: int) -> void:
	show_arrival()
	%Title.text = "接应艇靠在岸边"
	%Heading.text = "“要走就把手递给我。还等得起 %d 分钟。”" % minutes_left
	%Stock.text = "登艇后可读回离岛前存档。留下可再约下一次接应。"
	%Back.text = InputHints.text("暂时走开　[{pause}]")
	%Board.show()
	%Stay.show()
	%Board.grab_focus()


func show_facility_error(code: StringName) -> void:
	var reasons := {
		"exposed_storm": "暴雨已持续十分钟，等雨势减弱再点火。",
		"needs_firewood": "还需要 1 份木料作燃料。",
		"wet_tinder": "露天火绒被雨打湿了，等雨停再钻木。",
		"needs_drill": InputHints.text("需要一把可用的钻木器。按 {crafting} 可用 2 木料和 2 纤维制作。"),
		"bed_unavailable": "请靠近仍有遮蔽的可用床位。",
		"unsafe_bed": "暴雨正灌进棚里，现在无法安睡。",
		"needs_food_or_water": "请先吃喝，饱腹和水分都须大于 20。",
		"injured": "先处理流血的伤口。",
		"enemy_alert": "附近的敌人已警戒。",
		"action_busy": "先完成当前动作。",
		"fuel_full": "燃料槽已满。",
		"missing_fuel": "请先将所需的木料和火柴放入背包。",
		"needs_charcoal": "缺少木炭 ×1。可在炭窑用木料6烧制木炭4。"
	}
	%Stock.text = reasons.get(String(code), "操作失败 · " + String(code))


func update_preview(cell: Vector2i, player_position: Vector2, buildings: BuildingService) -> String:
	if cell == _site and player_position == _player_position and _last_facing == facing:
		return _hint
	_site = cell
	_player_position = player_position
	_last_facing = facing
	var definition: BuildingDefinition = _registry.get_definition(building_id)
	var result := buildings.evaluate(building_id, cell, facing, player_position)
	var area := PlacementRules.footprint(definition, cell, facing)
	_ghost.position = (Vector2(area.position) + Vector2(area.size) * 0.5) * WorldGrid.CELL_SIZE
	WorldView.orient_building(_ghost, definition, facing)
	if definition.roof_texture != null:
		_ghost.texture = definition.roof_texture
	_ghost.modulate = Color(0.58, 1.0, 0.72, 0.92) if result.ok else Color(1, 0.34, 0.29, 0.92)
	_door.global_position = buildings.rules.grid.cell_to_world(
		PlacementRules.entrance(area, facing, definition)
	)
	_door.global_rotation = -facing * PI / 2.0
	_hint = (
		definition.resource_name + InputHints.text(" · 左键施工　{rotate_building} 旋转　右键取消")
		if result.ok
		else (
			definition.resource_name
			+ " · "
			+ InputHints.text(str(REASONS.get(String(result.code), result.code)))
		)
	)
	return _hint
