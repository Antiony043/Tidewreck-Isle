extends "res://addons/gut/test.gd"

const APP = preload("res://tests/fixtures/isolated_app.gd")


func test_real_tree_canopy_and_coast_wreck_change_visuals_without_moving_trunks_or_entities(
) -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var session: GameSession = app.active_session
	session.set_process(false)
	var tree := session.world_state.entities.get_entity(&"palm_tree_01")
	var sprite: Sprite2D = session._island.get_node("Objects/palm_tree_01")
	assert_eq(sprite.texture.get_size() / Vector2(sprite.hframes, 1), Vector2(64, 80))
	assert_eq(sprite.get_node("Trunk").global_position, tree.position, "树冠体量变化不能搬动根部碰撞")
	assert_eq(sprite.get_node("Trunk").get_child(0).shape.radius, 4.0)
	assert_eq(sprite.hframes, 2, "仍用原来的成树/树桩恢复状态")
	var wreck: Sprite2D = session._island.get_node("Objects/poi_z01_02")
	assert_eq(wreck.region_rect.size, Vector2(128, 96), "出生点应显示真实救生艇破舷和肋骨")
	for room: Dictionary in session.island_layout.interiors:
		assert_false(session._island.get_node("Objects/" + room.poi).visible, "真实建筑不能叠旧小图标")
	await get_tree().process_frame


func test_tree_crown_uses_feet_depth_fades_behind_and_disappears_when_depleted() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var session: GameSession = app.active_session
	session.set_process(false)
	var tree := session.world_state.entities.get_entity(&"palm_tree_01")
	var sprite: Sprite2D = session._island.get_node("Objects/palm_tree_01")
	var crown := sprite.get_node_or_null("Crown") as Sprite2D
	assert_not_null(crown, "冠层需独立于根部碰撞与树干绘制")
	if crown == null:
		return
	session._island._process(0.0)
	assert_eq(session._island._tree_candidates.size(), 1, "出生附近只查询索引中的近树，不遍历全岛")
	var terrain_before := session.grid._terrain.duplicate()
	session.player.position = tree.position + Vector2(0, 24)
	session._island._process(0.0)
	assert_lt(crown.z_index, session.player.z_index, "玩家在树南侧，应画在树冠之前")
	assert_eq(crown.modulate.a, 1.0)
	session.player.position = tree.position + Vector2(0, -40)
	session._island._process(0.0)
	assert_gt(crown.z_index, session.player.z_index, "玩家在树北侧，冠层必须遮挡角色")
	assert_lt(crown.modulate.a, 0.7, "真正挡住角色时只淡化冠层")
	assert_eq(sprite.modulate.a, 1.0, "树干与投影不跟着半透明")
	session.player.position.x += 80
	session._island._process(0.0)
	assert_eq(crown.modulate.a, 1.0, "侧移后未被遮挡，冠层应恢复不透明")
	assert_eq(sprite.get_node("Trunk").global_position, tree.position)
	session.player.position = tree.position + Vector2(0, -40)
	session._island._process(0.0)
	tree.depleted = true
	session._island._show_gather_state(tree)
	session._island._process(0.0)
	assert_false(crown.visible, "采空只剩树桩，不保留浮空树冠")
	assert_eq(sprite.frame, 1)
	assert_eq(session.grid._terrain, terrain_before)
	# Recreated/default crown state must be recomputed even while the player stays still.
	crown.z_index = 1
	crown.modulate.a = 1.0
	tree.depleted = false
	session._island._show_gather_state(tree)
	session._island._process(0.0)
	assert_true(crown.visible, "原再生信号可恢复冠层")
	assert_gt(crown.z_index, session.player.z_index, "静止玩家北侧再生后仍被树冠挡在后方")
	assert_lt(crown.modulate.a, 0.7, "静止再生也重算可见性，不遗留默认不透明冠层")
	await get_tree().process_frame


func test_outdoor_palm_that_crosses_room_floor_is_clipped_without_moving_its_root() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var session: GameSession = app.active_session
	session.set_process(false)
	var tree := session.world_state.entities.get_entity(&"palm_tree_04")
	var sprite: Sprite2D = session._island.get_node("Objects/palm_tree_04")
	var crown: Sprite2D = sprite.get_node("Crown")
	assert_not_null(sprite.material, "室外树干不能穿过真实室内地板")
	assert_not_null(crown.material, "冠层也必须服从室内裁切")
	if sprite.material == null or crown.material == null:
		return
	var floor_area := Vector4(2992, 5152, 3056, 5216)
	for art: Sprite2D in [sprite, crown]:
		assert_eq(art.material.get_shader_parameter("floor_a"), floor_area)
		assert_eq(art.material.get_shader_parameter("floor_count"), 1)
	assert_eq(sprite.get_node("Trunk").global_position, tree.position)
	assert_eq(tree.position, Vector2(3016, 5272))
	assert_true(tree.kind == &"tree" and not tree.depleted)
	for child: Node in session._island.get_node("Objects").get_children():
		if child is Sprite2D and child.material is ShaderMaterial:
			assert_lte(child.material.get_shader_parameter("floor_count"), 2, "只绑定实际相邻地板")
	await get_tree().process_frame
