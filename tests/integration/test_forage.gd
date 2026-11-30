extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func test_eight_berry_patches_feed_the_player_and_their_two_day_crop_survives_loading() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var patches: Array[WorldEntityState] = []
	for e: WorldEntityState in s.world_state.entities.get_all():
		if String(e.instance_id).begins_with("forest_berry_"):
			patches.append(e)
	assert_eq(patches.size(), 8, "林中八个可辨认的浆果丛")
	if patches.size() != 8:
		return
	var patch := patches[0]
	s.player.position = patch.position
	assert_true(s.inspect_target(patch.instance_id).ok)
	var first := s.supplies.inventory.get_item(&"pack", patch.instance_id)
	assert_eq(first.quantity, 2)
	assert_eq(first.freshness_remaining_game_minutes, 1440.0)
	var due := s.world_clock.game_minutes + 2880.0
	assert_eq(patch.regrow_at, due)
	s._show_inventory(&"")
	var hunger := s.survival_state.satiety
	var water := s.survival_state.hydration
	assert_true(s.use_item(first.instance_id).ok, "新鲜浆果可直接吃")
	s.advance_simulation(1.6)
	assert_gt(s.survival_state.satiety, hunger + 5.8)
	assert_gt(s.survival_state.hydration, water + 1.8)
	assert_eq(s.survival_state.poison_minutes, 0.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	var saved_patch := s.world_state.entities.get_entity(patch.instance_id)
	assert_true(saved_patch.depleted)
	assert_eq(saved_patch.regrow_at, due)
	s.world_state.regrow_due(due - 0.1)
	assert_true(saved_patch.depleted)
	s.world_state.regrow_due(due)
	assert_false(saved_patch.depleted)
	assert_true(s.inspect_target(saved_patch.instance_id).ok)
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"berry"], 3)
	await get_tree().process_frame


func test_estuary_shellfish_wait_for_low_tide_even_on_the_first_visit() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var bed := s.world_state.entities.get_entity(&"estuary_shellfish")
	assert_not_null(bed, "黑潮东岸低潮贝区")
	if bed == null:
		return
	s.player.position = bed.position
	s.world_clock.game_minutes = 360
	assert_eq(s.inspect_target(bed.instance_id).code, &"high_tide")
	assert_false(bed.depleted)
	s.world_clock.game_minutes = 720
	assert_true(s.inspect_target(bed.instance_id).ok)
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"shellfish"], 4)
	assert_eq(bed.regrow_at, 2160.0)
	assert_eq(s.inspect_target(bed.instance_id).code, &"depleted")
