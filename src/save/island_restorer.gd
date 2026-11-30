class_name IslandRestorer
extends RefCounted


static func restore(s: GameSession, rows: Variant, version: int) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_world_references")
	if not rows is Array:
		return invalid
	var entities := s.world_state.entities
	var expected := {}
	var containers := {&"pack": true}
	for fixed: Dictionary in s.island_layout.entities:
		var entity := entities.get_entity(StringName(fixed.id))
		if entity == null:
			return invalid
		if fixed.kind == "boar":
			if entity.kind not in [&"boar", &"carcass", &"animal_remains"]:
				return invalid
		elif (
			entity.kind != StringName(fixed.kind)
			or not entity.position.is_equal_approx(fixed.position)
		):
			return invalid
		expected[entity.instance_id] = true
		if entity.kind in [&"container", &"carcass", &"animal_remains"]:
			containers[entity.instance_id] = true
		if entity.kind in [&"tree", &"gather"]:
			s._island._show_gather_state(entity)
	for entity: WorldEntityState in s.combat.ranged.drops.values():
		if expected.has(entity.instance_id):
			return invalid
		expected[entity.instance_id] = true
	for entity: WorldEntityState in s.ground_items.references():
		if expected.has(entity.instance_id):
			return invalid
		expected[entity.instance_id] = true
		containers[entity.instance_id] = true
	var ordered: Array = rows.duplicate()
	for entity: WorldEntityState in s._wildlife.references():
		if expected.has(entity.instance_id):
			return invalid
		expected[entity.instance_id] = true
		if entity.kind in [&"container", &"carcass", &"animal_remains"]:
			containers[entity.instance_id] = true
	for row: Variant in ordered:
		if not row is Dictionary:
			return invalid
	ordered.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return (
				a.get("type") in ["b_hut", "b_lean_to"]
				and b.get("type") not in ["b_hut", "b_lean_to"]
			)
	)
	for entry: Variant in ordered:
		if (
			not entry is Dictionary
			or not ItemStack.valid_id(entry.get("id"))
			or not ItemStack.valid_id(entry.get("type"))
		):
			return invalid
		var id := StringName(entry.id)
		var entity := entities.get_entity(id)
		var definition := s.definitions.get_definition(StringName(entry.type)) as BuildingDefinition
		var cell := SnapshotCodec.decode_position(entry.get("cell"))
		if (
			expected.has(id)
			or entity == null
			or entity.kind != &"facility"
			or definition == null
			or not String(id).begins_with("facility_")
			or String(id).validate_node_name() != String(id)
		):
			return invalid
		if (
			not cell.ok
			or cell.position != cell.position.floor()
			or not SnapshotCodec.index_in(entry.get("facing"), 4)
		):
			return invalid
		if (
			not SurvivalState.finite_nonnegative(entry.get("health"))
			or entry.health > definition.max_health
			or not SurvivalState.finite_nonnegative(entry.get("fuel"))
			or entry.fuel > (360 if definition.definition_id == &"b_lamp_post" else 600)
			or not entry.get("lit") is bool
		):
			return invalid
		if (
			(entry.lit or entry.fuel > 0)
			and (
				definition.definition_id not in [&"b_firepit", &"b_signal_brazier", &"b_lamp_post"]
				or entry.fuel <= 0
			)
		):
			return invalid
		var b := BuildingState.new()
		b.instance_id = id
		b.definition_id = definition.definition_id
		b.origin = Vector2i(cell.position)
		b.facing = int(entry.facing)
		b.health = entry.health
		b.fuel_minutes = entry.fuel
		b.lit = entry.lit
		if b.definition_id == &"b_hut":
			if (
				version < 20
				or not SurvivalState.finite_nonnegative(entry.get("hut_water"))
				or entry.hut_water > 20
				or fmod(entry.hut_water, 0.25) != 0
			):
				return invalid
			b.hut_water_l = entry.hut_water
		elif entry.has("hut_water"):
			return invalid
		if b.definition_id == &"b_garden":
			b.garden = GardenBed.new()
			if not b.garden.restore(entry.get("plots")):
				return invalid
		elif entry.has("plots"):
			return invalid
		if b.definition_id == &"b_rain_barrel":
			b.barrel = RainBarrel.new()
			if not b.barrel.restore(entry.get("barrel")):
				return invalid
		elif entry.has("barrel"):
			return invalid
		if b.definition_id == &"b_kiln":
			b.kiln = KilnState.new(id, s.supplies.inventory, s.supplies.locks)
			if not b.kiln.restore(entry.get("kiln")):
				return invalid
			containers[b.kiln.input_id] = true
			containers[b.kiln.output_id] = true
		elif entry.has("kiln"):
			return invalid
		if b.definition_id == &"b_distiller":
			b.distiller = DistillerState.new()
			if not b.distiller.restore(entry.get("distiller")):
				return invalid
		elif entry.has("distiller"):
			return invalid
		if b.definition_id == &"b_smoker":
			b.smoker = SmokerState.new(id, s.supplies.inventory, s.supplies.locks)
			if not b.smoker.restore(entry.get("smoker")):
				return invalid
			containers[b.smoker.input_id] = true
			containers[b.smoker.output_id] = true
		elif entry.has("smoker"):
			return invalid
		if b.definition_id == &"b_snare":
			if version < 19 or s.grid.snare_region(b.origin) == &"":
				return invalid
			b.snare = SnareState.new(id, s.supplies.inventory, s.supplies.locks)
			if not b.snare.restore(entry.get("snare")):
				return invalid
			containers[b.snare.bait_id] = true
			containers[b.snare.output_id] = true
		elif entry.has("snare"):
			return invalid
		if b.definition_id == &"b_fish_trap":
			if not s.grid.fishing_anchors.has(b.origin):
				return invalid
			b.fish_trap = FishTrapState.new(id, s.supplies.inventory, s.supplies.locks)
			if not b.fish_trap.restore(entry.get("fish_trap")):
				return invalid
			containers[b.fish_trap.output_id] = true
		elif entry.has("fish_trap"):
			return invalid
		if b.health <= 0 and version >= 17 and s.buildings.contents.is_working(b):
			return invalid
		var area := PlacementRules.footprint(definition, b.origin, b.facing)
		if (
			entity.position
			!= s.grid.cell_to_world(PlacementRules.entrance(area, b.facing, definition))
		):
			return invalid
		if not s.buildings.rules.can_restore(definition, b.origin, b.facing):
			return invalid
		s.buildings.install(b, area)
		if b.health <= 0 and version < 17:
			s.buildings.contents.stop(b)
		if b.lit:
			s._island.set_fire_lit(id, true)
		expected[id] = true
		if definition.storage_slots > 0:
			containers[id] = true
	if (
		expected.size() != entities.get_all().size()
		or containers.size() != s.supplies.inventory._inventories.size()
		or not s._wildlife.positions_valid()
	):
		return invalid
	for id: StringName in containers:
		if s.supplies.inventory.get_inventory(id) == null:
			return invalid
	return OperationResult.success()
