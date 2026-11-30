extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const ORIGIN := Vector2i(248, 413)


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _build(s: GameSession, kind: StringName, origin := ORIGIN) -> BuildingState:
	var definition: BuildingDefinition = s.definitions.get_definition(kind)
	for material: StringName in definition.materials:
		var stack := ItemStack.new()
		stack.instance_id = s.supplies.inventory._new_instance_id()
		stack.definition_id = material
		stack.quantity = definition.materials[material]
		assert_true(s.supplies.inventory.add(&"pack", stack).ok)
	var area := PlacementRules.footprint(definition, origin, 0)
	s.player.position = s.grid.cell_to_world(PlacementRules.entrance(area, 0, definition))
	var started := s.start_building(kind, origin, 0)
	assert_true(started.ok, String(started.code))
	if not started.ok:
		return null
	var id := s.supplies.active.target_instance_id
	s.advance_simulation(definition.duration_game_minutes * 1.5)
	return s.buildings.facilities[id]


func test_chest_lid_follows_visible_container_and_closes_on_crafting_without_settlement() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var first := _build(s, &"b_chest")
	var second := _build(s, &"b_chest", ORIGIN + Vector2i(3, 0))
	if first == null or second == null:
		return
	var first_art: Sprite2D = s._island.get_node("Objects/" + String(first.instance_id) + "/Visual")
	var second_art: Sprite2D = s._island.get_node(
		"Objects/" + String(second.instance_id) + "/Visual"
	)
	var expected_inventory: Dictionary = SnapshotCodec.json_copy(s.supplies.inventory.to_snapshot())
	var expected_buildings: Array = SnapshotCodec.json_copy(SessionRestorer.capture(s).facilities)
	var minute := s.world_clock.game_minutes
	assert_eq(first_art.frame, 0)
	assert_eq(second_art.frame, 0)
	s.player.position = s.world_state.entities.get_entity(first.instance_id).position
	assert_true(s.inspect_target(first.instance_id).ok)
	assert_true(s._inventory_panel.visible)
	assert_eq(first_art.frame, 1, "打开的储物箱须实际抬起箱盖")
	s._show_inventory(first.instance_id)
	assert_eq(first_art.frame, 1, "连续刷新物品栏保持同一个打开状态")
	s.open_crafting()
	assert_false(s._inventory_panel.visible)
	assert_eq(first_art.frame, 0, "转去制作也须合上箱盖")
	s.close_crafting()
	s.player.position = s.world_state.entities.get_entity(second.instance_id).position
	assert_true(s.inspect_target(second.instance_id).ok)
	assert_eq(first_art.frame, 0)
	assert_eq(second_art.frame, 1)
	s.close_inventory()
	assert_eq(second_art.frame, 0)
	assert_eq(SnapshotCodec.json_copy(s.supplies.inventory.to_snapshot()), expected_inventory)
	assert_eq(SnapshotCodec.json_copy(SessionRestorer.capture(s).facilities), expected_buildings)
	assert_eq(s.world_clock.game_minutes, minute, "箱盖表现不推进世界或生产")
	assert_null(s.supplies.active)


func test_chest_restore_starts_closed_and_ruins_never_show_an_open_lid() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var chest := _build(s, &"b_chest")
	if chest == null:
		return
	assert_true(s.inspect_target(chest.instance_id).ok)
	var snapshot: Dictionary = SnapshotCodec.json_copy(SessionRestorer.capture(s))
	var restored_app := _start()
	var restored: GameSession = restored_app.active_session
	assert_true(SessionRestorer.restore(restored, snapshot).ok)
	var art: Sprite2D = restored._island.get_node(
		"Objects/" + String(chest.instance_id) + "/Visual"
	)
	assert_eq(art.frame, 0, "箱盖是界面状态，不从存档恢复")
	assert_true(restored.inspect_target(chest.instance_id).ok)
	assert_eq(art.frame, 1)
	restored.close_inventory()
	var facility: BuildingState = restored.buildings.facilities[chest.instance_id]
	assert_true(restored.buildings.damage(chest.instance_id, facility.health).ok)
	assert_eq(art.hframes, 1)
	assert_eq(art.frame, 0)
	assert_true(restored.inspect_target(chest.instance_id).ok)
	assert_false(restored._inventory_panel.visible)
	assert_eq(art.frame, 0, "损毁残骸不能恢复成打开的完好箱体")


func test_roofs_fade_only_over_walkable_floor_in_all_four_facings() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	s.player.set_physics_process(false)
	for kind: StringName in [&"b_hut", &"b_lean_to"]:
		var definition: BuildingDefinition = s.definitions.get_definition(kind)
		for facing: int in 4:
			# Presentation-only fixture: the real WorldView creates its original sensor and roof.
			var facility := BuildingState.new()
			facility.instance_id = StringName("roof_%s_%d" % [kind, facing])
			facility.definition_id = kind
			facility.origin = ORIGIN
			facility.facing = facing
			facility.health = definition.max_health
			s._island.place_facility(facility, definition)
			var body: StaticBody2D = s._island.get_node("Objects/" + String(facility.instance_id))
			var roof: Sprite2D = body.get_node("Roof")
			var sensor: Area2D
			for child: Node in body.get_children():
				if child is Area2D:
					sensor = child
			var outside := Vector2i(2, 9) if kind == &"b_hut" else Vector2i(0, 3)
			var doorway := Vector2i(2, 6) if kind == &"b_hut" else Vector2i(0, 2)
			var inside := Vector2i(2, 4) if kind == &"b_hut" else Vector2i(0, 1)
			for sample: Dictionary in [
				{"cell": outside, "inside": false, "label": "屋外"},
				{"cell": doorway, "inside": false, "label": "门外"},
				{"cell": inside, "inside": true, "label": "地板内"},
				{"cell": outside, "inside": false, "label": "退出"}
			]:
				s.player.position = s.grid.cell_to_world(
					ORIGIN + PlacementRules.rotate_cell(sample.cell, definition.footprint, facing)
				)
				await get_tree().physics_frame
				await get_tree().physics_frame
				await wait_seconds(0.2)
				var label := "%s 朝向%d %s" % [kind, facing, sample.label]
				assert_eq(sensor.overlaps_body(s.player), sample.inside, label)
				assert_almost_eq(roof.modulate.a, 0.18 if sample.inside else 1.0, 0.01, label)
			body.queue_free()
			await wait_process_frames(2)
