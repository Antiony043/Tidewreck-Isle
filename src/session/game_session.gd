# gdlint: disable=max-file-lines
# Session owns cross-system wiring; split only at a stable boundary.
class_name GameSession
extends Control

signal return_requested
signal auto_save_due

const WorldClock = preload("res://src/world/world_clock.gd")
@export var content_catalog: ContentCatalog = preload("res://data/catalog.tres")
@export var island_layout: IslandLayout = preload("res://data/world/island_layout.tres")
@export var survival_rules: SurvivalRules = preload("res://data/balance/survival.tres")
@export var weather_rules: WeatherRules = preload("res://data/balance/weather.tres")
@export var weather_seed: int = 2
var world_id := Crypto.new().generate_random_bytes(16).hex_encode()
var played_seconds := 0.0
var next_auto_at := 600.0
var safe_after := 0.0
var world_clock: WorldClock = WorldClock.new()
var survival_state: SurvivalState = SurvivalState.new()
var relay: RelayControls
var expedition := ExpeditionLog.new()
var relay_position: Vector2
var survival_system: SurvivalSystem
var injury_service: InjuryService
var bay: BaySignal
var combat: IslandCombat
var held_items: HeldItemControls
var ground_items: GroundItems
var supplies: SupplyActions
var buildings: BuildingService
var facilities: FacilityService
var rest_service: RestService
var sleep_controller: SleepController
var weather: WeatherSystem
var tide: TideSystem = TideSystem.new()
var rest_context_provider: Callable
var largest_simulation_step: float = 0.0
var definitions: DefinitionRegistry = DefinitionRegistry.new()
var world_state: WorldState = WorldState.new()
var grid: WorldGrid = WorldGrid.new()
var interaction: InteractionController = InteractionController.new()
var startup_result: OperationResult = OperationResult.failure(&"not_started")
var manual_paused: bool = false
var focus_paused: bool = false
var external_input_blocked := false
var guidance_enabled := true
var pause_unfocused := true
var water_source: StringName
var selected_target: StringName = &""
var _cursor_ui: Vector2
var _closing: bool = false
var _maintenance: FacilityMaintenanceControls
var _wildlife: WildlifeControls
var _feedback: SessionFeedback
@onready var world_display: WorldDisplay = $WorldDisplay
@onready var caves: CaveControls = CaveControls.new(self)
@onready var player: PlayerController = $WorldViewport/Player
@onready var _island: WorldView = $WorldViewport/Island
@onready var _viewport: SubViewport = $WorldViewport
@onready var _pause_panel: Control = %PausePanel
@onready var _prompt: Label = %Prompt
@onready var _message: Label = %Message
@onready var _inventory_panel: InventoryPanel = %InventoryPanel
@onready var _craft_panel: CraftingPanel = %CraftingPanel
@onready var _quickbar: Quickbar = %Quickbar
@onready var _journal: ExpeditionPanel = %Journal
@onready var _camp: CampControls = %CampControls


func _ready() -> void:
	survival_system = SurvivalSystem.new(survival_state, survival_rules)
	injury_service = InjuryService.new(survival_state)
	rest_service = RestService.new(survival_state)
	sleep_controller = SleepController.new(rest_service)
	weather = WeatherSystem.new(weather_seed, weather_rules)
	survival_system.died.connect(_on_died)
	injury_service.damaged.connect(_on_damage_received)
	startup_result = definitions.load_catalog(content_catalog)
	if startup_result.ok:
		startup_result = grid.initialize(island_layout)
	if startup_result.ok:
		startup_result = NewGameFactory.create_entities(world_state, grid, island_layout)
	if startup_result.ok:
		supplies = SupplyActions.new(definitions, survival_system, injury_service, world_state)
		startup_result = NewGameFactory.stock(supplies.inventory, world_state, weather_seed)
	if not startup_result.ok:
		_apply_pause()
		return
	var station := world_state.entities.get_entity(&"relay_console")
	expedition.layout = island_layout
	relay_position = station.position if station != null else Vector2.INF
	_journal.get_node("%Chart").grid = grid
	_journal.closed.connect(_apply_pause)
	relay = RelayControls.new(
		_journal, expedition, supplies, player, island_layout, weather, world_clock
	)
	expedition.rescue.hud_changed.connect(%RescueNotice.set_text)
	expedition.rescue.alert.connect(_message.set_text)
	relay.opened.connect(_apply_pause)
	relay.powered.connect(_island.restore_relay_power)
	relay.powered.connect(_update_load)
	relay.feedback.connect(_on_supply_feedback)
	_journal.test_frequency.connect(
		func(dials: Vector3i) -> void: relay.test_frequency(dials, played_seconds)
	)
	_island.initialize(grid, world_state, player)
	buildings = BuildingService.new(
		PlacementRules.new(grid, world_state, island_layout.spawn_cell),
		definitions,
		supplies.inventory,
		supplies.locks,
		(player.get_node("CollisionShape2D").shape as CircleShape2D).radius
	)
	buildings.knows_plan = expedition.has_plan
	interaction.extra_positions = buildings.indoor_interactions
	_camp.knows_plan = expedition.has_plan
	supplies.crafting.knows_plan = expedition.has_plan
	supplies.contact_finished.connect(relay.receive_reply)
	supplies.brazier_built.connect(relay.check_bay)
	supplies.battery_crafted.connect(func() -> void: expedition.battery_made = true)
	supplies.buildings = buildings
	facilities = FacilityService.new(buildings, supplies.inventory, supplies.locks)
	supplies.facilities = facilities
	combat = IslandCombat.new()
	_island.add_child(combat)
	combat.setup(player, supplies.inventory, injury_service, world_state, buildings)
	_wildlife = WildlifeControls.new()
	_island.add_child(_wildlife)
	startup_result = _wildlife.attach(self)
	if not startup_result.ok:
		return
	ground_items = GroundItems.new()
	_island.add_child(ground_items)
	startup_result = ground_items.attach(self)
	if not startup_result.ok:
		return
	relay.ground_marker_provider = ground_items.marker_entries
	bay = BaySignal.new()
	_island.add_child(bay)
	bay.setup(relay, _camp, combat)
	bay.defense_started.connect(_wildlife.camp_events.on_bay_started)
	bay.feedback.connect(_on_supply_feedback)
	relay.noise.connect(combat.hear)
	combat.feedback.connect(_on_supply_feedback)
	supplies.timber_felled.connect(func(at: Vector2) -> void: combat.hear(at, 18.0))
	supplies.mineral_mined.connect(func(at: Vector2) -> void: combat.hear(at, 24.0))
	facilities.flame_changed.connect(_island.set_fire_lit)
	buildings.placed.connect(_on_facility_placed)
	_camp.attach(_island, definitions, supplies)
	_camp.pause_changed.connect(_apply_pause)
	_camp.tend_requested.connect(tend_campfire)
	_camp.kitchen_requested.connect(open_camp_kitchen)
	_camp.sleep_requested.connect(_on_bed_requested)
	sleep_controller.ended.connect(_on_sleep_ended)
	player.grid = grid
	player.survival_system = survival_system
	player.position = grid.cell_to_world(island_layout.spawn_cell)
	player.get_node("Camera2D").global_position = player.position.round()
	interaction.grid = grid
	interaction.world_state = world_state
	interaction.player = player
	_quickbar.held_changed.connect(player.show_held_tool)
	_quickbar.attach(supplies.inventory, definitions)
	held_items = HeldItemControls.new(self, _inventory_panel, _quickbar)
	caves.feedback.connect(_on_supply_feedback)
	_maintenance = preload("res://src/session/facility_maintenance_controls.gd").new()
	_maintenance.attach(self)
	supplies.decay.spoiled.connect(_update_load)
	supplies.searched.connect(_show_inventory)
	supplies.feedback.connect(_on_supply_feedback)
	_inventory_panel.closed.connect(close_inventory)
	_inventory_panel.visibility_changed.connect(
		func() -> void:
			if not _inventory_panel.visible:
				_island.set_open_container(&"")
	)
	_inventory_panel.move_requested.connect(transfer_item)
	_inventory_panel.inventory = supplies.inventory
	_inventory_panel.take_all_requested.connect(held_items.take_all_items)
	_inventory_panel.split_requested.connect(held_items.split_item)
	_inventory_panel.drop_requested.connect(held_items.drop_to_ground)
	_inventory_panel.merge_requested.connect(held_items.merge_ground_bags)
	_inventory_panel.use_requested.connect(use_item)
	_inventory_panel.sort_requested.connect(_sort_pack)
	_inventory_panel.collect_requested.connect(collect_water)
	_inventory_panel.pour_requested.connect(_pour_water)
	_craft_panel.closed.connect(close_crafting)
	_craft_panel.make_requested.connect(start_crafting)
	world_display.world_viewport = _viewport
	world_display.texture = _viewport.get_texture()
	get_viewport().size_changed.connect(world_display.update_layout)
	world_display.update_layout()
	_feedback = SessionFeedback.new(self)
	_cursor_ui = get_viewport().get_mouse_position()
	_apply_pause()
	refresh_survival_hud()
	_feedback.refresh_guidance()
	_feedback.refresh_input_hints()


func _process(delta: float) -> void:
	if not startup_result.ok:
		return
	var ui_focused: bool = get_viewport().gui_get_focus_owner() != null
	player.input_blocked = is_input_blocked() or ui_focused
	interaction.input_blocked = player.input_blocked
	advance_simulation(delta)
	refresh_survival_hud()
	_feedback.update(delta)
	if is_input_blocked():
		return
	if grid.space_at(grid.world_to_cell(player.position)) != &"surface":
		expedition.observe_cave(player.position, grid)
	elif expedition.observe(
		grid.world_to_cell(player.position), player.position, relay_position, island_layout
	):
		_message.text = InputHints.text("发现岬灯中继站。走近机房控制台按 {interact} 检查。")
	var local := world_display.make_canvas_position_local(_cursor_ui)
	var cursor: Vector2 = world_display.display_to_world(local)
	player.aim_tool(cursor)
	if _camp.previewing:
		_island.selected = null
		_prompt.text = _camp.update_preview(grid.world_to_cell(cursor), player.position, buildings)
		return
	var target := interaction.nearest_target(cursor)
	selected_target = &"" if target == null else target.instance_id
	_island.selected = target
	_prompt.text = held_items.target_prompt(target)


func _input(event: InputEvent) -> void:
	if held_items != null and event.is_action_released(&"use_item"):
		held_items.release_use()
	if event is InputEventMouse:
		_cursor_ui = event.position
	var focus := get_viewport().gui_get_focus_owner()
	if (
		external_input_blocked
		or not startup_result.ok
		or manual_paused
		or focus_paused
		or survival_state.health <= 0.0
		or (
			event is InputEventKey
			and (focus is LineEdit or focus is TextEdit)
			and not event.is_action_pressed(&"pause")
		)
	):
		return
	if event.is_echo() or _maintenance.handle_input(event):
		return
	if event.is_action_pressed(&"journal") or event.is_action_pressed(&"island_map"):
		var map_page := event.is_action_pressed(&"island_map")
		if _journal.visible:
			if _journal.on_map == map_page and not _journal.on_schedule:
				_journal.dismiss()
			else:
				_journal.show_page(map_page)
		elif not is_input_blocked() and not _camp.previewing:
			relay.present(&"", &"", map_page)
		get_viewport().set_input_as_handled()
		return
	if _journal.visible:
		if event.is_action_pressed(&"pause"):
			_journal.dismiss()
			get_viewport().set_input_as_handled()
		return
	if held_items.slot_key(event):
		get_viewport().set_input_as_handled()
		return
	if sleep_controller.action != null and event.is_action_pressed(&"interact"):
		sleep_controller.wake()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"building"):
		if _camp.visible or _camp.previewing:
			_camp.dismiss()
		elif not is_input_blocked() and supplies.active == null:
			_camp.open(supplies.crafting.ingredient_counts(&""))
		get_viewport().set_input_as_handled()
	elif (_camp.visible or _camp.previewing) and event.is_action_pressed(&"pause"):
		_camp.dismiss()
		get_viewport().set_input_as_handled()
	elif _camp.previewing and event.is_action_pressed(&"rotate_building"):
		_camp.facing = (_camp.facing + 1) % 4
		get_viewport().set_input_as_handled()
	elif _camp.previewing or _camp.visible:
		return
	elif event.is_action_pressed(&"crafting"):
		if _craft_panel.visible:
			close_crafting()
		else:
			open_crafting()
		get_viewport().set_input_as_handled()
	elif _craft_panel.visible and event.is_action_pressed(&"pause"):
		close_crafting()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"inventory"):
		if _inventory_panel.visible:
			close_inventory()
		else:
			open_inventory()
		get_viewport().set_input_as_handled()
	elif _inventory_panel.visible and event.is_action_pressed(&"pause"):
		close_inventory()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if external_input_blocked or survival_state.health <= 0.0:
		return
	if event.is_action_pressed(&"pause") and not event.is_echo():
		if %ReturnConfirmation.visible:
			_on_return_canceled()
		else:
			set_paused(not manual_paused)
		get_viewport().set_input_as_handled()
		return
	if is_input_blocked() or get_viewport().gui_get_focus_owner() != null:
		return
	for gait: StringName in [&"sprint", &"sneak"]:
		if event.is_action_pressed(gait) and not event.is_echo():
			player.toggle_movement(gait)
	if _camp.previewing:
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_RIGHT:
				_camp.dismiss()
			elif event.button_index == MOUSE_BUTTON_LEFT:
				var cursor := world_display.display_to_world(
					world_display.make_canvas_position_local(event.position)
				)
				_on_place_requested(grid.world_to_cell(cursor), _camp.facing)
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and held_items.world_mouse(event):
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"interact") and not event.is_echo():
		if supplies.active != null:
			supplies.cancel()
		else:
			inspect_target(selected_target)
		get_viewport().set_input_as_handled()


func inspect_target(target_id: StringName) -> OperationResult:
	var result := interaction.request_interact(target_id)
	if result.ok:
		var entity := world_state.entities.get_entity(target_id)
		if entity.kind == &"interest" and target_id not in expedition.visited_pois:
			expedition.visited_pois.append(target_id)
		if not island_layout.portal_for(target_id).is_empty():
			result = caves.traverse(target_id)
		elif entity.kind == &"interest":
			var point := island_layout.point_of_interest(target_id)
			_message.text = point.description
		elif entity.kind == &"quest_site":
			relay.inspect_site(target_id)
		elif entity.kind == &"arrow_drop":
			result = combat.ranged.pickup(target_id)
		elif entity.kind == &"ground_bag":
			if ground_items.reclaim_empty(target_id):
				_message.text = "空地面袋已收起。"
			else:
				_show_inventory(target_id)
		elif entity.kind == &"carcass":
			result = supplies.skin(entity, player.position)
			if result.ok:
				_message.text = "正在剥取材料……" if not entity.opened else entity.display_name
			else:
				_message.text = "剥取需要一把有耐久的石刀或小刀。" if result.code == &"needs_knife" else "先完成当前动作。"
		elif IslandCombat.OBSERVATIONS.has(entity.kind):
			_message.text = IslandCombat.OBSERVATIONS[entity.kind]
		elif entity.kind in [&"container", &"animal_remains"]:
			result = relay.search_cache(entity)
			if result.ok:
				_message.text = "正在翻找物资……" if not entity.opened else entity.display_name
			elif result.code == &"needs_medical_records":
				_message.text = "先读诊所医护交接单、山腰仓转运签收页，再打开医疗缓存。"
			else:
				_message.text = "请先完成当前动作。"
		elif entity.kind in [&"creek", &"sea"]:
			water_source = entity.instance_id
			_show_inventory(&"")
		elif entity.kind == &"facility":
			_maintenance.inspect(target_id)
		elif entity.kind == &"fish_anchor":
			_message.text = InputHints.text(
				"浅水捕鱼锚点：按 {building} 选择捕鱼笼，在标桩处放置；{rotate_building} 调整入口。"
			)
		elif entity.kind == &"tree":
			result = supplies.fell_tree(entity, player.position)
			if not result.ok:
				_message.text = (
					{
						&"needs_axe": InputHints.text("需要一把有耐久的斧头。按 {crafting} 可制作石斧。"),
						&"depleted": "树桩仍在生长。试试附近的其他树。",
						&"no_capacity": "为木料和树脂腾出空间后再砍。",
						&"action_busy": "先完成当前动作。"
					}
					. get(result.code, String(result.code))
				)
		elif entity.instance_id == &"coast_marker_01":
			_message.text = "先建篝火点燃，再制陶锅备水；缺石去山腰仓外，或等海岸24小时恢复。林道↖；中继站↑转东北。"
		elif entity.kind == &"gather":
			if NewGameFactory.LOADOUT.gather_points[String(target_id)].has("required_tool"):
				result = supplies.mine(entity, player.position)
			else:
				result = supplies.gather(
					entity,
					world_clock.game_minutes,
					tide.is_low_tide(world_clock.game_minutes),
					weather_seed
				)
			if not result.ok:
				_message.text = (
					{
						&"depleted": "采集点正在恢复，请稍后回来。",
						&"high_tide": "海水盖住了新贝群，低潮时再来。",
						&"needs_pickaxe": "需要有耐久的矿镐；在工作台用木料、废金属和绳制作。"
					}
					. get(result.code, "未取走物资，请检查背包容量或当前动作。")
				)
		else:
			_message.text = "%s：已仔细查看。" % entity.display_name
	else:
		var reasons: Dictionary[StringName, String] = {
			&"unknown_instance": "附近没有可查看目标",
			&"out_of_range": "再靠近一些，到 2.5 米内即可操作",
			&"occluded": "岩墙阻挡了视线",
			&"input_blocked": "会话已暂停"
		}
		_message.text = reasons.get(result.code, String(result.code))
	return result


func open_inventory() -> void:
	if not is_input_blocked():
		_show_inventory(&"")


func _show_inventory(other: StringName) -> void:
	held_items.present_inventory(other)


func close_inventory() -> void:
	water_source = &""
	_inventory_panel.hide()
	_inventory_panel.other_id = &""
	_apply_pause()


func collect_water(vessel: StringName, amount: float) -> OperationResult:
	if water_source == &"" or not _inventory_panel.visible or manual_paused or focus_paused:
		return OperationResult.failure(&"input_blocked")
	if supplies.inventory.get_item(&"pack", vessel) == null:
		return OperationResult.failure(&"unknown_instance")
	var source := world_state.entities.get_entity(water_source)
	var result := supplies.liquids.fill(
		vessel, &"raw_water" if source.kind == &"creek" else &"sea_water", amount
	)
	if result.ok:
		_update_load()
		_show_inventory(&"")
	else:
		_inventory_panel.show_error(result.code)
	return result


func _pour_water(vessel: StringName, target: StringName) -> void:
	if not _inventory_panel.visible or manual_paused or focus_paused:
		return
	var result := (
		supplies.liquids.empty(vessel, true)
		if target == &""
		else supplies.liquids.transfer(vessel, target, 0.25)
	)
	if result.ok:
		_update_load()
		_show_inventory(_inventory_panel.other_id)
	else:
		_inventory_panel.show_error(result.code)


func _sort_pack() -> void:
	supplies.inventory.sort(&"pack")
	_show_inventory(_inventory_panel.other_id)


func open_crafting() -> void:
	if is_input_blocked() and not _inventory_panel.visible:
		return
	var other := _inventory_panel.other_id if _inventory_panel.visible else &""
	water_source = &""
	_inventory_panel.hide()
	_inventory_panel.other_id = &""
	_craft_panel.present(supplies.crafting, other)
	_apply_pause()


func open_camp_kitchen() -> void:
	if (
		not _camp.visible
		or _camp.facility_id == &""
		or _camp.building_id != &"b_firepit"
		or manual_paused
		or focus_paused
	):
		return
	var stove := _camp.facility_id
	_camp.dismiss()
	_craft_panel.present(supplies.crafting, &"", stove, supplies.inventory.get_inventory(&"pack"))
	_apply_pause()


func close_crafting() -> void:
	_craft_panel.hide()
	_craft_panel.other_id = &""
	_apply_pause()


func start_crafting(
	recipe_id: StringName, pot: StringName = &"", target: StringName = &"", batches: int = 1
) -> OperationResult:
	if not _craft_panel.visible or manual_paused or focus_paused:
		return OperationResult.failure(&"input_blocked")
	var result := supplies.start_craft(
		recipe_id,
		_craft_panel.other_id,
		player.position,
		_craft_panel.fire_id,
		pot,
		target,
		_craft_panel.bench_id,
		batches
	)
	if result.ok:
		close_crafting()
	else:
		_craft_panel.show_error(result.code)
	return result


func transfer_item(source: StringName, id: StringName, quantity: int) -> OperationResult:
	return held_items.transfer_item(source, id, quantity)


func use_item(
	id: StringName, wound: StringName = &"", confirm_raw: bool = false
) -> OperationResult:
	if not _inventory_panel.visible or manual_paused or focus_paused:
		return OperationResult.failure(&"input_blocked")
	var item := supplies.inventory.get_item(&"pack", id)
	if item != null and item.definition_id == &"note_z01_b":
		close_inventory()
		expedition.read_note(item.definition_id)
		relay.present(&"", item.definition_id)
		return OperationResult.success()
	var result := supplies.use(id, wound, confirm_raw, player.position)
	if result.ok:
		close_inventory()
	else:
		_inventory_panel.show_error(result.code)
	return result


func _update_load() -> void:
	_quickbar.refresh()
	player.overburdened = supplies.inventory.get_inventory(&"pack").is_overburdened(definitions)


func start_building(id: StringName, cell: Vector2i, facing: int) -> OperationResult:
	if is_input_blocked() or supplies.active != null:
		return OperationResult.failure(&"action_busy")
	var result := buildings.start(id, cell, facing, player.position)
	if result.ok:
		supplies.active = supplies.locks.get_action(result.changed_ids[0])
		supplies.origin = player.position
	return result


func _on_facility_placed(facility: BuildingState) -> void:
	_island.place_facility(facility, definitions.get_definition(facility.definition_id))
	if facility.barrel != null:
		facility.barrel.contents_changed.connect(_refresh_production.bind(facility.instance_id))
	elif facility.fish_trap != null:
		facility.fish_trap.contents_changed.connect(_refresh_production.bind(facility.instance_id))
	elif facility.kiln != null:
		facility.kiln.contents_changed.connect(_refresh_production.bind(facility.instance_id))
	elif facility.distiller != null:
		facility.distiller.contents_changed.connect(_refresh_production.bind(facility.instance_id))
	elif facility.smoker != null:
		facility.smoker.contents_changed.connect(_refresh_production.bind(facility.instance_id))
	elif facility.snare != null:
		facility.snare.changed.connect(_refresh_production.bind(facility.instance_id))


func _refresh_production(id: StringName) -> void:
	var facility: BuildingState = buildings.facilities[id]
	_island.refresh_facility(facility)
	if _camp.visible and _camp.facility_id == id and facility.health > 0.0:
		_camp.show_facility_preview(facility)


func _on_place_requested(cell: Vector2i, facing: int) -> void:
	var result := start_building(_camp.building_id, cell, facing)
	if result.ok:
		_camp.dismiss()
	else:
		_message.text = str(CampControls.REASONS.get(String(result.code), result.code))


func tend_campfire(id: StringName, use_drill: bool = false) -> OperationResult:
	if (
		not _camp.visible
		or _camp.facility_id != id
		or _camp.building_id not in [&"b_firepit", &"b_signal_brazier", &"b_lamp_post"]
		or manual_paused
		or focus_paused
		or supplies.active != null
	):
		return OperationResult.failure(&"input_blocked")
	var fire: BuildingState = buildings.facilities[id]
	var result: OperationResult
	if fire.definition_id == &"b_lamp_post":
		result = facilities.switch_lamp(fire, weather.storm_elapsed(world_clock.game_minutes))
	elif use_drill:
		result = facilities.start_drill(
			fire, weather.weather_at(world_clock.game_minutes) != &"clear"
		)
		if result.ok:
			supplies.active = supplies.locks.get_action(result.changed_ids[0])
			supplies.origin = player.position
	else:
		result = facilities.tend_fire(fire, weather.storm_elapsed(world_clock.game_minutes))
	if result.ok and fire.definition_id == &"b_lamp_post":
		_camp.show_lamp(fire)
		_on_supply_feedback("灯已打开。" if fire.lit else "灯已关闭，剩余燃料保留。")
	elif result.ok:
		_camp.dismiss()
		if not use_drill:
			_on_supply_feedback("火已点燃，剩余燃料约 %d 游戏分钟。" % ceili(fire.fuel_minutes))
	else:
		_camp.show_facility_error(result.code)
	return result


func _on_supply_feedback(line: String) -> void:
	_message.text = line
	_update_load()


func is_input_blocked() -> bool:
	return _simulation_paused() or (sleep_controller != null and sleep_controller.action != null)


func set_paused(value: bool) -> void:
	manual_paused = value
	_apply_pause()


func set_focus_paused(value: bool) -> void:
	focus_paused = value
	_apply_pause()


func close() -> void:
	_closing = true
	_apply_pause()
	_release_focus()
	for action: StringName in [
		&"move_left", &"move_right", &"move_up", &"move_down", &"sprint", &"sneak", &"interact"
	]:
		Input.action_release(action)


func _apply_pause() -> void:
	if _maintenance != null:
		_maintenance.sync_shortcut()
	if relay != null:
		relay.paused = manual_paused or focus_paused
	var blocked: bool = _simulation_paused()
	if blocked and combat != null:
		combat.set_guard(false, Vector2.ZERO, &"")
	world_clock.set_paused(blocked)
	interaction.input_blocked = blocked
	if not is_node_ready():
		return
	player.input_blocked = is_input_blocked()
	player.velocity = Vector2.ZERO
	_viewport.process_mode = Node.PROCESS_MODE_DISABLED if blocked else Node.PROCESS_MODE_INHERIT
	_pause_panel.visible = (manual_paused or focus_paused) and survival_state.health > 0.0
	%PauseReason.text = "游戏已暂停" if manual_paused else "窗口失去焦点，已自动暂停"
	if %DeathPanel.visible and not _closing:
		%DeathMenuButton.grab_focus()
	elif _pause_panel.visible:
		if %ReturnConfirmation.visible:
			%CancelReturnButton.grab_focus()
		else:
			%ResumeButton.grab_focus()
	elif _journal.visible:
		_journal.get_node("%CloseBook").grab_focus()
	elif _camp.visible:
		_camp.focus_available()
	elif _craft_panel.visible:
		_craft_panel.get_node("%Recipes").grab_focus()
	elif _inventory_panel.visible:
		_inventory_panel.get_node("%Close").grab_focus()
	else:
		_release_focus()
		if _maintenance != null:
			_maintenance.restore_focus()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and pause_unfocused:
		set_focus_paused(true)
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		set_focus_paused(false)


func _release_focus() -> void:
	var focused: Control = get_viewport().gui_get_focus_owner()
	if focused != null and is_ancestor_of(focused):
		focused.release_focus()


func _on_resume_pressed() -> void:
	set_paused(false)


func _on_menu_pressed() -> void:
	set_paused(true)
	%ReturnConfirmation.show()
	%CancelReturnButton.grab_focus()


func _on_return_canceled() -> void:
	%ReturnConfirmation.hide()
	%ResumeButton.grab_focus()


func _on_return_confirmed() -> void:
	%ReturnConfirmation.hide()
	close()
	return_requested.emit()


func advance_simulation(real_seconds: float) -> void:
	if _simulation_paused() or not SurvivalState.finite_nonnegative(real_seconds):
		return
	var remaining: float = real_seconds
	if sleep_controller.action != null:
		sleep_controller.advance(0.0, 0.0)
		sleep_controller.check_continuation(_rest_context())
	while remaining > 0.000000001 and not _simulation_paused():
		facilities.advance_smoking(0.0)
		facilities.advance_snares(0.0, world_clock.game_minutes)
		var scale_factor: float = sleep_controller.time_scale
		var game_step: float = minf(
			1.0, ceil(world_clock.game_minutes + 0.000000001) - world_clock.game_minutes
		)
		# A residual smaller than clock precision must still advance the clock.
		game_step = maxf(0.000000001, facilities.production_step_limit(game_step))
		if sleep_controller.action != null and sleep_controller.action.remaining_duration > 0.0:
			game_step = minf(game_step, sleep_controller.action.remaining_duration)
		var seconds_per_minute := WorldClock.REAL_SECONDS_PER_GAME_MINUTE / scale_factor
		var real_step := minf(remaining, game_step * seconds_per_minute)
		if supplies.active != null:
			var time_left := supplies.locks.remaining(supplies.active.action_id)
			if supplies.active.clock_unit == &"game_minutes":
				time_left *= seconds_per_minute
			if time_left > 0.000000001:
				real_step = minf(real_step, time_left)
		var activity: StringName = &"sleep" if sleep_controller.action != null else player.activity
		if combat.guarding:
			activity = &"guard"
		var environment: Dictionary = current_environment()
		var before_minutes: float = world_clock.game_minutes
		var before_health: float = survival_state.health
		played_seconds += real_step
		world_clock.advance(real_step * scale_factor)
		expedition.rescue.advance(world_clock.game_minutes)
		world_state.regrow_due(world_clock.game_minutes, grid)
		var elapsed: float = world_clock.game_minutes - before_minutes
		largest_simulation_step = maxf(largest_simulation_step, elapsed)
		var scent_before := survival_state.scent_minutes
		survival_system.advance(real_step, elapsed, activity, environment)
		if not buildings.facilities.is_empty():
			var cooking_fire: StringName = &""
			if supplies.active != null and player.position.is_equal_approx(supplies.origin):
				cooking_fire = StringName(supplies.active.parameters.get("fire", ""))
			facilities.advance(
				elapsed,
				weather.storm_elapsed(before_minutes),
				cooking_fire,
				{
					"rain": weather.weather_at(before_minutes) != &"clear",
					"daylight": weather.is_daylight(before_minutes)
				}
			)
		if (
			supplies.active != null
			and supplies.active.action_type == &"tend_fire"
			and weather.weather_at(world_clock.game_minutes) != &"clear"
		):
			supplies.cancel()
			_on_supply_feedback("雨水打湿了火绒，木料和钻木器已收回。")
		relay.advance_contact(before_minutes)
		var hour := fmod(world_clock.game_minutes / 60.0, 24)
		_wildlife.advance()
		var held := _quickbar.slots[_quickbar.selected]
		combat.advance(
			real_step * scale_factor, hour < 6 or hour >= 19, held, real_step, elapsed, scent_before
		)
		supplies.advance(real_step, elapsed, player.position, world_clock.game_minutes)
		facilities.advance_smoking(elapsed)
		facilities.advance_fishing(elapsed, before_minutes)
		facilities.advance_snares(elapsed, before_minutes)
		sleep_controller.advance(real_step, elapsed)
		if survival_state.health < before_health:
			sleep_controller.wake(&"hurt")
		elif sleep_controller.action != null:
			sleep_controller.check_continuation(_rest_context())
		remaining -= real_step
	if played_seconds >= next_auto_at and survival_state.health > 0:
		auto_save_due.emit()
	player.input_blocked = is_input_blocked()


func _on_bed_requested(id: StringName) -> void:
	if not _camp.visible or _camp.facility_id != id or manual_paused or focus_paused:
		return
	var result := start_sleep(id)
	if result.ok:
		_camp.dismiss()
	else:
		_camp.show_facility_error(result.code)


func _on_sleep_ended(reason: StringName) -> void:
	player.get_node("Visual").show()
	_message.text = (
		{
			&"rested": "睡足八小时，醒来了。",
			&"storm": "暴雨灌进简易棚，你惊醒了。",
			&"hurt": "受到伤害，睡眠中断。",
			&"unsafe": "床位已不安全，你醒来了。"
		}
		. get(reason, "提前起身，恢复正常时间。")
	)
	_apply_pause()


func start_sleep(bed_id: StringName) -> OperationResult:
	if supplies != null and supplies.active != null:
		return OperationResult.failure(&"action_busy")
	var result := sleep_controller.start_sleep(bed_id, _rest_context(bed_id))
	if result.ok:
		player.position = buildings.bed_position(bed_id)
		player.get_node("Visual").hide()
		_message.text = "你躺下来休息。"
	_apply_pause()
	return result


func current_environment() -> Dictionary:
	var environment: Dictionary = {
		"near_fire": facilities.near_fire(player.position),
		"temperature": weather.environment_temperature(world_clock.game_minutes),
		"clothing": supplies.equipment.clothing(),
		"shelter":
		buildings.shelter_at(
			player.position, weather.weather_at(world_clock.game_minutes) == &"storm"
		),
		"rain": weather.weather_at(world_clock.game_minutes) != &"clear",
		"daylight": weather.is_daylight(world_clock.game_minutes),
		"shallow_water":
		grid.terrain_at(grid.world_to_cell(player.position)) == WorldGrid.Terrain.SHALLOW_WATER
	}
	var context: Dictionary = _rest_context()
	for field: String in ["clothing", "shelter", "near_fire", "medical_rest"]:
		if context.has(field):
			environment[field] = context[field]
	return caves.local_environment(environment)


func refresh_survival_hud() -> void:
	var minutes: int = int(world_clock.game_minutes)
	%Clock.text = ("第 %d 天  %02d:%02d" % [minutes / 1440 + 1, (minutes / 60) % 24, minutes % 60])
	var cave := island_layout.cave_at(grid.world_to_cell(player.position))
	%Slice.text = "岬灯岛 · " + caves.location_name()
	var weather_names: Dictionary = {&"clear": "晴", &"rain": "雨", &"storm": "暴雨"}
	var current_weather: StringName = weather.weather_at(world_clock.game_minutes)
	%Environment.text = (
		"%s  ·  %s  ·  体感 %.1f℃"
		% [
			"洞内" if not cave.is_empty() else weather_names[current_weather],
			"低潮" if tide.is_low_tide(world_clock.game_minutes) else "涨潮",
			survival_system.felt_temperature(current_environment())
		]
	)
	%SurvivalStats.text = (
		"生命 %.0f   饱腹 %.0f   水分 %.0f   精力 %.0f\n体力 %.0f / %.0f   湿度 %.0f   受寒 %.0f"
		% [
			survival_state.health,
			survival_state.satiety,
			survival_state.hydration,
			survival_state.rest,
			survival_state.stamina,
			survival_system.stamina_limit(),
			survival_state.wetness,
			survival_state.cold_stress
		]
	)
	var warnings := _feedback.survival_warnings()
	if sleep_controller.action != null:
		warnings.append("正在睡眠")
		_prompt.text = (
			InputHints.text("睡眠中　·　还剩 %d 时 %02d 分　·　按 {interact} 起身")
			% [
				ceili(sleep_controller.action.remaining_duration) / 60,
				ceili(sleep_controller.action.remaining_duration) % 60
			]
		)
	%SurvivalWarning.text = " · ".join(warnings)
	($HUD as PlayerHUD).present(survival_state, survival_system.stamina_limit())
	world_display.apply_environment_light(
		world_clock.game_minutes, current_weather, not cave.is_empty()
	)


func _rest_context(bed_id: StringName = &"") -> Dictionary:
	if rest_context_provider.is_valid():
		return rest_context_provider.call()
	var cell := grid.world_to_cell(player.position)
	var standing_bed: StringName = buildings.bed_entrances.get(cell, &"")
	if bed_id == &"":
		bed_id = (
			sleep_controller.action.target_instance_id
			if sleep_controller.action != null
			else standing_bed
		)
	if bed_id == &"" or not buildings.facilities.has(bed_id):
		return {}
	var facility: BuildingState = buildings.facilities[bed_id]
	if facility.definition_id not in BuildingService.BED_TYPES or facility.health <= 0.0:
		return {}
	var cover := buildings.bed_cover(bed_id)
	if facility.definition_id == &"b_medical_cot" and cover == &"":
		return {}
	var available := buildings.bed_available(bed_id, player.position)
	var storm := weather.weather_at(world_clock.game_minutes) == &"storm" and cover != &"hut"
	var threats := combat.rest_threats()
	cover = buildings.bed_cover(bed_id, storm) if available else cover
	return {
		"alert_enemy_within_24m": expedition.rescue.status == &"signaling" or threats.alert,
		"enemy_within_16m": threats.nearby,
		"bed_id": String(bed_id),
		"bed_available": available,
		"storm_intrusion": storm,
		"shelter": cover,
		"medical_rest":
		facility.definition_id == &"b_medical_cot" and available and sleep_controller.action != null
	}


func _simulation_paused() -> bool:
	return (
		not startup_result.ok
		or manual_paused
		or focus_paused
		or external_input_blocked
		or _closing
		or (_inventory_panel != null and _inventory_panel.visible)
		or (_journal != null and _journal.visible)
		or (_craft_panel != null and _craft_panel.visible)
		or (_camp != null and _camp.visible)
		or (_maintenance != null and _maintenance.visible)
		or survival_state.health <= 0.0
	)


func _on_died() -> void:
	if supplies != null:
		supplies.cancel()
	sleep_controller.wake()
	_apply_pause()
	%DeathPanel.show()
	%DeathMenuButton.grab_focus()


func _on_death_menu_pressed() -> void:
	close()
	return_requested.emit()


func _on_damage_received(_actual_damage: float) -> void:
	safe_after = played_seconds + 20.0
	if supplies != null:
		supplies.cancel()
	sleep_controller.wake(&"hurt")
	survival_system.advance(0.0, 0.0, &"idle", {})
	_apply_pause()
