class_name SessionRestorer
extends RefCounted


static func capture(s: GameSession) -> Dictionary:
	var buildings: Array[Dictionary] = []
	for b: BuildingState in s.buildings.facilities.values():
		buildings.append(
			{
				"id": String(b.instance_id),
				"type": String(b.definition_id),
				"cell": [b.origin.x, b.origin.y],
				"facing": b.facing,
				"health": b.health,
				"fuel": b.fuel_minutes,
				"lit": b.lit
			}
		)
		if b.definition_id == &"b_hut":
			buildings.back()["hut_water"] = b.hut_water_l
		if b.garden != null:
			buildings.back()["plots"] = b.garden.to_snapshot()
		if b.barrel != null:
			buildings.back()["barrel"] = b.barrel.to_snapshot()
		if b.kiln != null:
			buildings.back()["kiln"] = b.kiln.to_snapshot()
		if b.distiller != null:
			buildings.back()["distiller"] = b.distiller.to_snapshot()
		if b.snare != null:
			buildings.back()["snare"] = b.snare.to_snapshot()
		if b.smoker != null:
			buildings.back()["smoker"] = b.smoker.to_snapshot()
		if b.fish_trap != null:
			buildings.back()["fish_trap"] = b.fish_trap.to_snapshot()
	return {
		"world_id": s.world_id,
		"seed": s.weather_seed,
		"minutes": s.world_clock.game_minutes,
		"played_seconds": s.played_seconds,
		"auto_due": s.next_auto_at,
		"safe_after": s.safe_after,
		"position": SnapshotCodec.encode_position(s.player.position),
		"space": String(s.grid.space_at(s.grid.world_to_cell(s.player.position))),
		"face_left": s.player.get_node("Visual").flip_h,
		"survival": s.survival_state.to_snapshot(),
		"weather": s.weather.to_snapshot(),
		"world": s.world_state.to_snapshot(),
		"interiors": s._island.fixed_interiors.to_snapshot(),
		"expedition": s.expedition.to_snapshot(),
		"rescue": s.expedition.rescue.to_snapshot(),
		"signal_fire": s.bay.to_snapshot(),
		"facilities": buildings,
		"supplies": s.supplies.locks.to_snapshot(),
		"combat": s.combat.to_snapshot(),
		"ranged": s.combat.ranged.to_snapshot(),
		"wildlife": s._wildlife.to_snapshot(),
		"humans": s._wildlife.humans.to_snapshot(),
		"camp_events": s._wildlife.camp_events.to_snapshot(),
		"ground_bags": s.ground_items.to_snapshot(),
		"equipment": s.supplies.equipment.to_snapshot(),
		"portable_lights": s.supplies.lights.to_snapshot(),
		"quickbar": SnapshotCodec.json_copy(s._quickbar.slots),
		"selected": s._quickbar.selected,
		"active": String(s.supplies.active.action_id) if s.supplies.active != null else "",
		"origin": SnapshotCodec.encode_position(s.supplies.origin),
		"sleep":
		s.sleep_controller.action.to_snapshot() if s.sleep_controller.action != null else {}
	}


## The caller owns this fresh session and installs it only after all stages succeed.
static func restore(
	s: GameSession, data: Dictionary, version := SaveRepository.CONTENT_VERSION
) -> OperationResult:
	s._island.fixed_interiors.clear_geometry()
	s.buildings.rules.navigation.invalidate_terrain()
	var invalid := OperationResult.failure(&"invalid_session")
	for key: String in ["world", "survival", "supplies", "combat", "weather", "sleep"]:
		if not data.get(key) is Dictionary:
			return invalid
	if (
		not ItemStack.valid_id(data.get("world_id"))
		or not SurvivalState.finite_nonnegative(data.get("minutes"))
		or not SurvivalState.finite_nonnegative(data.get("played_seconds"))
		or not SurvivalState.finite_nonnegative(data.get("auto_due"))
		or not SurvivalState.finite_nonnegative(data.get("safe_after"))
		or not ItemStack.finite_number(data.get("seed"))
	):
		return invalid
	var position := SnapshotCodec.decode_position(data.get("position"))
	if not position.ok or not data.get("face_left") is bool:
		return invalid
	if version < 37:
		data = data.duplicate(true)
		data.combat["ecology_pending"] = {}
	if version < 34:
		if version < 33:
			data.survival["scent_minutes"] = 0.0
		if version < 32 and not FaunaControls.upgrade_snapshot(s, data, version):
			return invalid
		CampEvents.upgrade_snapshot(data)
	if data.get("space") != String(s.grid.space_at(s.grid.world_to_cell(position.position))):
		return OperationResult.failure(&"invalid_player_space")
	s.world_clock.game_minutes = data.minutes
	s.played_seconds = data.played_seconds
	s.next_auto_at = data.auto_due
	s.safe_after = data.safe_after
	s.world_id = data.world_id
	s.weather_seed = int(data.seed)
	var result := s._wildlife.camp_events.restore(data.get("camp_events"), data.minutes)
	if result.ok:
		result = s.weather.restore(data.weather)
	if not result.ok:
		return result
	if floor(s.world_clock.game_minutes / 1440.0) >= s.weather._plans.size() + 1:
		return invalid
	if version >= 12 and not data.world.has("drift_cursor"):
		return invalid
	if version >= 19 and not data.world.has("snare_catches"):
		return invalid
	if version >= 13 and not data.world.has("fish_catches"):
		return invalid
	if version < 20:
		data = data.duplicate(true)
		if not _upgrade(s, data, version):
			return invalid
	if version < 21:
		data = data.duplicate(true)
		data["wildlife"] = s._wildlife.to_snapshot()
	if version < 22:
		data = data.duplicate(true)
		data["equipment"] = s.supplies.equipment.to_snapshot()
	if (
		not data.get("expedition") is Dictionary
		or (version >= 27 and not data.expedition.has("pois"))
	):
		return invalid
	result = s.expedition.restore(data.expedition, s.island_layout)
	if not result.ok:
		return result
	if version >= 5:
		result = s.expedition.rescue.restore(
			data.get("rescue"), data.minutes, s.weather, s.expedition.done(&"m_08")
		)
		if not result.ok:
			return result
	var new_sites: Array[WorldEntityState] = []
	if version < 27:
		for entity: WorldEntityState in s.world_state.entities.get_all():
			if (
				String(entity.instance_id).begins_with("poi_")
				or String(entity.instance_id).begins_with("supply_")
			):
				new_sites.append(entity)
	var bow_chart := s.world_state.entities.get_entity(&"fishing_bow_chart")
	result = s.world_state.restore_snapshot(data.world, data.minutes)
	if not result.ok:
		return result
	if (
		version < 24
		and bow_chart != null
		and s.world_state.entities.get_entity(bow_chart.instance_id) == null
	):
		s.world_state.entities.register(bow_chart)
	if version < 28:
		for room: Dictionary in s.island_layout.interiors:
			var point := s.world_state.entities.get_entity(StringName(room.poi))
			if point != null:
				point.position = s.island_layout.point_of_interest(point.instance_id).position
	var added_boxes: Array[StringName] = []
	for entity: WorldEntityState in new_sites:
		if s.world_state.entities.get_entity(entity.instance_id) == null:
			s.world_state.entities.register(entity)
			if entity.kind == &"container":
				added_boxes.append(entity.instance_id)
	for key: String in s.world_state.fish_catches:
		var parts := key.split("|")
		if (
			parts[0].to_int() > floori(data.minutes / 1440.0)
			or StringName(parts[1]) not in s.grid.fishing_anchors.values()
		):
			return OperationResult.failure(&"invalid_fishing_budget")
	for key: String in s.world_state.snare_catches:
		var parts := key.split("|")
		if (
			parts[0].to_int() > floori(data.minutes / 1440.0)
			or StringName(parts[1]) != WorldGrid.SNARE_REGION
		):
			return OperationResult.failure(&"invalid_snare_budget")
	result = s.supplies.locks.restore(data.supplies)
	if not result.ok:
		return result
	if version < 33:
		result = s.supplies.upgrade_mining_promises()
		if not result.ok:
			return result
	for id: StringName in added_boxes:
		var box := NewGameFactory.make_container(s.supplies.inventory, id, s.weather_seed)
		result = s.supplies.inventory.register_inventory(box)
		if not result.ok:
			return result
	result = s.supplies.equipment.restore(data.get("equipment"), version < 25)
	if not result.ok:
		return result
	result = s.combat.ranged.restore(
		(
			data.get("ranged")
			if version >= 24
			else {"shots": [], "drops": [], "draw_id": "", "charge": 0.0}
		)
	)
	if not result.ok:
		return result
	result = s._wildlife.restore(data.get("wildlife"), version, data.get("humans"))
	if not result.ok:
		return result
	result = s.ground_items.restore(data.get("ground_bags") if version >= 36 else [], data.minutes)
	if not result.ok:
		return result
	result = IslandRestorer.restore(s, data.get("facilities"), version)
	if not result.ok:
		return result
	if not s.bay.restore(data.get("signal_fire") if version >= 6 else {}):
		return OperationResult.failure(&"invalid_signal_fire")
	if not s.grid.is_walkable(s.grid.world_to_cell(position.position)):
		return OperationResult.failure(&"invalid_player_position")
	s.player.position = position.position
	s.player.get_node("Visual").flip_h = data.face_left
	s.player.get_node("Camera2D").global_position = position.position.round()
	result = s.survival_state.restore(data.survival)
	if not result.ok:
		return result
	if s.survival_state.health <= 0:
		return OperationResult.failure(&"dead_save")
	result = s.combat.restore(data.combat)
	if not result.ok:
		return result
	result = s.supplies.lights.restore(
		data.get("portable_lights") if version >= 25 else {"lit": false, "fuel": {}}
	)
	if not result.ok:
		return result
	var protected: Array[Vector2i] = [s.grid.world_to_cell(s.player.position)]
	for entity: WorldEntityState in s.world_state.entities.get_all():
		protected.append(s.grid.world_to_cell(entity.position))
	for cells: Dictionary in [
		s.grid.occupied, s.grid.floor_owners, s.grid.shelter_doors, s.grid.ruins
	]:
		for cell: Vector2i in cells:
			protected.append(cell)
			if version < 28:
				for offset: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
					protected.append(cell + offset)
	result = s._island.fixed_interiors.restore(data.get("interiors"), version < 28, protected)
	if not result.ok:
		return result
	s.buildings.rules.navigation.invalidate_terrain()
	if not s.ground_items.validate_positions():
		return OperationResult.failure(&"invalid_ground_bags")
	var slots: Variant = data.get("quickbar")
	var valid_slots: bool = slots is Array and slots.size() == 6
	if not valid_slots or not SnapshotCodec.index_in(data.get("selected"), 6):
		return invalid
	for id: Variant in slots:
		if (
			not id is String
			or (
				id != ""
				and (
					slots.count(id) != 1
					or s.supplies.inventory.get_item(&"pack", StringName(id)) == null
				)
			)
		):
			return OperationResult.failure(&"invalid_quickbar")
	s._quickbar.slots.assign(slots)
	s._quickbar.select_slot(int(data.selected))
	result = _restore_actions(s, data)
	if not result.ok:
		return result
	result = s._wildlife.camp_events.validate_world()
	if not result.ok:
		return result
	s.combat.ecology.night = not s.weather.is_daylight(s.world_clock.game_minutes)
	s._wildlife.camp_events._restore_presence()
	if s.expedition.repaired:
		s._island.restore_relay_power()
	s._update_load()
	s.combat.refresh_engagements()
	s.refresh_survival_hud()
	return OperationResult.success()


static func _upgrade(s: GameSession, data: Dictionary, version: int) -> bool:
	if (
		not data.world.get("entities") is Array
		or not data.supplies.get("inventory") is Dictionary
		or not data.supplies.inventory.get("inventories") is Array
	):
		return false
	var added: Array = ["estuary_shellfish"] if version < 5 else []
	if version < 20:
		added.append_array(["line_camp_ledger", "maintenance_quarters_cabinet"])
	if version < 18:
		added.append_array(["clinic_cabinet", "clinic_reward_cache", "sealed_medicine_shelf"])
	if version < 14:
		added.append_array(["charcoal_toolboard", "east_dock_box"])
	if version < 13:
		for belt: String in ["south", "east"]:
			for index: int in range(1, 5):
				added.append("fish_anchor_%s_%02d" % [belt, index])
	if version < 12:
		added.append_array(["drift_south_01", "drift_south_02", "drift_east_01", "drift_east_02"])
	if version < 10:
		added.append("water_treatment_rack")
	if version < 8:
		added.append("ranger_cache")
	if version < 4:
		added.append_array(["rescue_buoy", "ridge_loose_stone"])
	if version < 3:
		added.append_array(
			[
				"fishing_manual",
				"ridge_toolrack",
				"observation_table",
				"fishing_spares",
				"estuary_spares",
				"charcoal_shed"
			]
		)
	if version == 1:
		added.append_array(
			["relay_console", "village_dispatch", "quarry_toolroom", "marsh_monitor"]
		)
		data["expedition"] = s.expedition.to_snapshot()
	elif not data.get("expedition") is Dictionary:
		return false
	elif version == 2:
		data.expedition["battery"] = false
		data.expedition["repaired"] = false
	for entry: Dictionary in s.world_state.to_snapshot().entities:
		if (
			entry.id in added
			or (version < 7 and String(entry.id).begins_with("archive_z"))
			or (version < 8 and String(entry.id).begins_with("forest_grass_"))
			or (version < 8 and String(entry.id).begins_with("forest_herb_"))
			or (version < 5 and String(entry.id).begins_with("forest_berry_"))
			or (
				version < 11
				and NewGameFactory.LOADOUT.gather_points.get(entry.id, {}).has("required_tool")
			)
		):
			if data.world.entities.any(
				func(existing: Variant) -> bool:
					return existing is Dictionary and existing.get("id") == entry.id
			):
				continue
			data.world.entities.append(entry)
			if entry.kind == "container":
				data.supplies.inventory.inventories.append(
					s.supplies.inventory.get_inventory(StringName(entry.id)).to_snapshot()
				)
	return true


static func _restore_actions(s: GameSession, data: Dictionary) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_active_action")
	var origin := SnapshotCodec.decode_position(data.get("origin"))
	if not origin.ok or not data.get("active") is String:
		return invalid
	s.supplies.origin = origin.position
	var active_id := StringName(data.active)
	var locks := s.supplies.locks
	var station_actions: Dictionary[StringName, bool] = {}
	for facility: BuildingState in s.buildings.facilities.values():
		if facility.kiln != null and facility.kiln.action_id != &"":
			station_actions[facility.kiln.action_id] = true
		if facility.snare != null and facility.snare.action_id != &"":
			station_actions[facility.snare.action_id] = true
		if facility.smoker != null:
			for id: StringName in facility.smoker.queue:
				station_actions[id] = true
	for action: PersonalActionState in locks._actions.values():
		if (
			not action.settled
			and s.supplies.inventory._reservations.has(String(action.action_id))
			and action.action_id != active_id
			and not station_actions.has(action.action_id)
		):
			return invalid
	if active_id != &"":
		var action := locks.get_action(active_id)
		if (
			action == null
			or action.settled
			or action.actor_id != &"player_1"
			or not data.sleep.is_empty()
			or not s.supplies.inventory._reservations.has(String(active_id))
		):
			return invalid
		var target := s.world_state.entities.get_entity(action.target_instance_id)
		var p := action.parameters
		match action.action_type:
			&"dismantle":
				if (
					action.clock_unit != &"game_minutes"
					or action.remaining_duration > 10.0
					or not p.is_empty()
					or not action.reservations.is_empty()
				):
					return invalid
				var permission := s.buildings.evaluate_dismantle(
					action.target_instance_id, s.player.position, action.action_id
				)
				# Rain or newly produced contents can invalidate an otherwise legitimate saved action.
				if not permission.ok and permission.code != &"facility_not_empty":
					return invalid
			&"repair_facility":
				if (
					action.clock_unit != &"game_minutes"
					or action.remaining_duration > 10.0
					or not p.is_empty()
				):
					return invalid
				var permission := s.buildings.evaluate_repair(
					action.target_instance_id, s.player.position
				)
				if not permission.ok and permission.code != &"facility_ruined":
					return invalid
				var materials: Dictionary[StringName, int] = {}
				for line: Dictionary in action.reservations:
					if line.size() != 5 or line.source_container_id != "pack":
						return invalid
					var item := StringName(line.expected_definition_id)
					materials[item] = materials.get(item, 0) + int(line.quantity)
				if materials != {&"wood": 2, &"scrap": 1}:
					return invalid
			&"board":
				if (
					action.target_instance_id != &"rescue_buoy"
					or s.expedition.rescue.status != &"arrived"
					or action.clock_unit != &"real_seconds"
					or action.remaining_duration > 3.0
					or not action.reservations.is_empty()
					or s.player.position.distance_to(target.position) > InteractionController.RANGE
				):
					return invalid
			&"contact":
				if (
					action.target_instance_id != &"relay_console"
					or not s.expedition.repaired
					or s.expedition.done(&"m_07")
					or action.clock_unit != &"game_minutes"
					or action.remaining_duration > 12.0
					or not action.reservations.is_empty()
					or s.player.position.distance_to(s.relay_position) > InteractionController.RANGE
				):
					return invalid
			&"mine":
				if not s.supplies.validate_mining_action(action).ok:
					return invalid
			&"fell_tree":
				if (
					target == null
					or target.kind != &"tree"
					or not p.is_empty()
					or action.clock_unit != &"game_minutes"
					or action.reservations.size() != 1
				):
					return invalid
				var line: Dictionary = action.reservations[0]
				if (
					line.source_container_id != "pack"
					or line.expected_definition_id not in ["stone_axe", "metal_axe"]
					or not line.get("wear_tool", false)
					or line.size() != 6
				):
					return invalid
				var axe := s.supplies.inventory.get_item(
					&"pack", StringName(line.material_instance_id)
				)
				if (
					String(axe.definition_id) != line.expected_definition_id
					or (
						action.remaining_duration
						> (2.0 if axe.definition_id == &"metal_axe" else 4.0)
					)
				):
					return invalid
			&"search", &"skin", &"tend_fire":
				var kinds := {
					&"search": [&"container", &"animal_remains"],
					&"skin": [&"carcass", &"animal_remains"],
					&"tend_fire": [&"facility"]
				}
				if target == null or target.kind not in kinds[action.action_type]:
					return invalid
				if (
					action.action_type == &"search"
					and not s.expedition.can_open_cache(action.target_instance_id)
				):
					return invalid
			&"build":
				if (
					not ItemStack.valid_id(p.get("definition"))
					or not (
						s.definitions.get_definition(StringName(p.definition)) is BuildingDefinition
					)
					or not SnapshotCodec.index_in(p.get("facing"), 4)
					or not ItemStack.finite_number(p.get("x"))
					or not ItemStack.finite_number(p.get("y"))
				):
					return invalid
			&"craft":
				if (
					not ItemStack.valid_id(p.get("recipe"))
					or not s.definitions.get_definition(StringName(p.recipe)) is RecipeDefinition
				):
					return invalid
				if (
					action.target_instance_id != &""
					and s.supplies.inventory.get_inventory(action.target_instance_id) == null
				):
					return invalid
				if (
					p.has("fire")
					and (
						not ItemStack.valid_id(p.fire)
						or not s.buildings.facilities.has(StringName(p.fire))
					)
				):
					return invalid
				var station := CraftingService.bench_for(StringName(p.recipe))
				var recipe_id := StringName(p.recipe)
				var recipe: RecipeDefinition = s.definitions.get_definition(recipe_id)
				var cooking := recipe_id in CraftingService.FIRE_RECIPES
				var boils := recipe_id == &"r_boil"
				var soup := recipe_id in [&"r_stew", &"r_tea"]
				var salve := recipe_id == &"r_salve"
				var repair := recipe.restores_durability
				var batches: Variant = p.get("batches", 1)
				if (
					not ItemStack.positive_integer(batches)
					or batches > CraftingService.MAX_BATCHES
					or ((boils or repair) and batches != 1)
				):
					return invalid
				if (
					(
						recipe_id not in CraftingService.HAND_RECIPES
						and not cooking
						and station == &""
					)
					or action.clock_unit != &"game_minutes"
					or action.remaining_duration > recipe.duration_game_minutes * batches
					or cooking != p.has("fire")
					or (station != &"") != p.has("bench")
					or boils != p.has("clean_water_target")
					or repair != p.has("repair_target")
					or (
						p.size()
						!= (
							1
							+ int(cooking)
							+ int(station != &"")
							+ int(boils)
							+ int(repair)
							+ int(p.has("batches"))
						)
					)
				):
					return invalid
				if (
					cooking
					and s.buildings.facilities[StringName(p.fire)].definition_id != &"b_firepit"
				):
					return invalid
				if p.has("bench"):
					if (
						not ItemStack.valid_id(p.bench)
						or (p.recipe == "r_battery" and not s.expedition.has_plan(&"bp_battery"))
						or (salve and not s.expedition.has_plan(&"bp_salve"))
						or (recipe_id == &"r_bow" and not s.expedition.has_plan(&"bp_bow"))
					):
						return invalid
					var bench: BuildingState = s.buildings.facilities.get(StringName(p.bench))
					if bench == null or bench.definition_id != station or p.has("fire"):
						return invalid
				var repair_tool: ItemStack
				if repair:
					if not ItemStack.valid_id(p.repair_target):
						return invalid
					repair_tool = s.supplies.inventory.get_item(
						&"pack", StringName(p.repair_target)
					)
					if (
						repair_tool == null
						or (
							repair_tool.definition_id
							not in CraftingService.repair_types(recipe.definition_id)
						)
						or (
							repair_tool.durability
							>= (
								s
								. definitions
								. get_definition(repair_tool.definition_id)
								. max_durability
							)
						)
					):
						return invalid
				var amounts: Dictionary[StringName, int] = {}
				var repaired_tools := 0
				var water := 0.0
				var water_lines := 0
				var water_uses_pot := false
				var kept_pots := 0
				var kept_knives := 0
				for line: Dictionary in action.reservations:
					var material := StringName(line.expected_definition_id)
					if repair and line.material_instance_id == p.repair_target:
						if (
							line.size() != 5
							or line.source_container_id != "pack"
							or line.quantity != 1
							or material != repair_tool.definition_id
						):
							return invalid
						repaired_tools += 1
					elif line.has("volume_l"):
						if (
							(not boils and not soup and not salve)
							or line.size() != 7
							or line.source_container_id != "pack"
							or line.quantity != 1
							or (
								line.liquid_definition_id
								!= ("raw_water" if boils else "clean_water")
							)
							or (boils and material != &"clay_pot")
						):
							return invalid
						water += float(line.volume_l)
						water_lines += 1
						water_uses_pot = water_uses_pot or material == &"clay_pot"
					elif line.has("keep_tool"):
						if (
							recipe_id not in [&"r_arrow", &"r_spear"]
							or line.size() != 6
							or material not in [&"stone_knife", &"salvage_knife"]
							or line.source_container_id != "pack"
						):
							return invalid
						kept_knives += 1
					elif line.has("keep_pot"):
						if (
							not soup
							or line.size() != 6
							or material != &"clay_pot"
							or line.source_container_id != "pack"
						):
							return invalid
						kept_pots += 1
					else:
						if (
							line.size() != 5
							or (
								line.source_container_id
								not in ["pack", String(action.target_instance_id)]
							)
						):
							return invalid
						amounts[material] = amounts.get(material, 0) + int(line.quantity)
				if (
					amounts != CraftingService.material_cost(recipe, int(batches))
					or repaired_tools != int(repair)
					or kept_knives != int(recipe_id in [&"r_arrow", &"r_spear"])
					or (
						water
						!= (1.0 if boils else (0.5 if soup else (0.25 if salve else 0.0))) * batches
					)
					or (boils and water_lines != 1)
					or (soup and kept_pots != (0 if water_uses_pot else 1))
				):
					return invalid
				if boils:
					if not ItemStack.valid_id(p.clean_water_target):
						return invalid
					var vessel := s.supplies.inventory.get_item(
						&"pack", StringName(p.clean_water_target)
					)
					if (
						vessel == null
						or s.definitions.get_definition(vessel.definition_id).liquid_capacity_l <= 0
					):
						return invalid
			&"medicate":
				var item := s.supplies.inventory.get_item(&"pack", action.target_instance_id)
				if item == null or not SupplyActions.MEDICINES.has(item.definition_id):
					return invalid
				var medicine: Dictionary = SupplyActions.MEDICINES[item.definition_id]
				if (
					p.size() != 1
					or p.get("treatment") != String(medicine.treatment)
					or action.clock_unit != &"game_minutes"
					or action.remaining_duration > medicine.duration
					or action.reservations.size() != 1
					or not s.injury_service.can_medicate(medicine.treatment).ok
				):
					return invalid
				var line: Dictionary = action.reservations[0]
				if (
					line.size() != 5
					or line.source_container_id != "pack"
					or line.material_instance_id != String(item.instance_id)
					or line.expected_definition_id != String(item.definition_id)
					or line.quantity != 1
				):
					return invalid
			&"eat", &"drink", &"treatment", &"apply_scent":
				var item := s.supplies.inventory.get_item(&"pack", action.target_instance_id)
				if (
					item == null
					or action.clock_unit != &"game_minutes"
					or action.reservations.size() != 1
				):
					return invalid
				var line: Dictionary = action.reservations[0]
				if (
					line.source_container_id != "pack"
					or line.material_instance_id != String(item.instance_id)
					or line.quantity != 1
				):
					return invalid
				var expected := StringName(line.expected_definition_id)
				if action.action_type != &"eat" and expected != item.definition_id:
					return invalid
				if action.action_type == &"apply_scent":
					if (
						item.definition_id != &"scent_pouch"
						or p != {"effect": "scent_pouch"}
						or line.size() != 5
						or action.remaining_duration > 1.0
						or s.survival_state.scent_minutes > 0.0
					):
						return invalid
				elif action.action_type == &"eat":
					var unsafe_food := expected in SupplyActions.UNSAFE_FOODS
					if (
						line.size() != 5
						or action.remaining_duration > 1.0
						or p.get("effect") != String(expected)
						or not s.survival_rules.consumption_effects.has(String(expected))
						or p.size() != (2 if p.has("poison") else 1)
						or (p.has("poison") and not p.poison is bool)
						or p.get("poison", false) != unsafe_food
					):
						return invalid
				elif action.action_type == &"drink":
					if (
						item.definition_id not in [&"canteen", &"clay_pot"]
						or line.size() != 7
						or line.get("liquid_definition_id") not in ["clean_water", "raw_water"]
						or line.get("volume_l") != LiquidService.SIP_L
						or action.remaining_duration > 1.0
						or p.size() != 2
						or p.get("effect") != "clean_water_025"
						or not p.get("poison") is bool
						or p.poison != (line.liquid_definition_id == "raw_water")
					):
						return invalid
				else:
					if (
						p.size() != 2
						or not ItemStack.valid_id(p.get("wound"))
						or p.get("treatment") not in ["clean", "bandage"]
						or action.remaining_duration > (3.0 if p.treatment == "bandage" else 2.0)
						or not s.survival_state.wounds.any(
							func(wound: Dictionary) -> bool: return wound.wound_id == p.wound
						)
					):
						return invalid
					if p.treatment == "bandage":
						if line.size() != 5 or expected != &"bandage":
							return invalid
					elif (
						line.size() != 7
						or line.get("liquid_definition_id") != "clean_water"
						or line.get("volume_l") != LiquidService.SIP_L
					):
						return invalid

			_:
				return invalid
		s.supplies.active = action
		if (
			not s.player.position.is_equal_approx(origin.position)
			or (p.has("fire") and not s.buildings.can_cook(StringName(p.fire), s.player.position))
			or (
				p.has("bench")
				and not s.buildings.at_crafting_bench(
					StringName(p.bench),
					s.player.position,
					CraftingService.bench_for(StringName(p.recipe))
				)
			)
		):
			s.supplies.cancel()
	if not data.sleep.is_empty():
		var bed: Variant = data.sleep.get("target_instance_id")
		if not ItemStack.valid_id(bed) or not s.buildings.facilities.has(StringName(bed)):
			return invalid
		if s.buildings.facilities[StringName(bed)].definition_id not in BuildingService.BED_TYPES:
			return invalid
		var restored := s.sleep_controller.restore_sleep(
			data.sleep, s._rest_context(StringName(bed))
		)
		s.player.get_node("Visual").visible = s.sleep_controller.action == null
		return restored
	return OperationResult.success()
