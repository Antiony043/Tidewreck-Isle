extends "res://addons/gut/test.gd"

const SESSION := preload("res://scenes/session/game_session.tscn")
const FIXTURE := preload("res://tests/fixtures/world_fixture.gd")


func _start() -> GameSession:
	var s: GameSession = autofree(SESSION.instantiate())
	s.island_layout = FIXTURE.layout()
	add_child(s)
	s.set_process(false)
	return s


func test_discovery_precedes_execution_and_does_not_require_pixel_aim() -> void:
	var s := _start()
	s.player.position = Vector2(60, 168)
	var target := s.interaction.nearest_target(Vector2(-500, -500))
	assert_not_null(target, "80像素内可发现，不必鼠标对准")
	assert_eq(s.interaction.request_interact(&"crate_01").code, &"out_of_range")
	s.player.position = Vector2(80, 168)
	assert_true(s.interaction.request_interact(&"crate_01").ok, "40像素内允许操作")
	s.player.position = Vector2(123, 168)
	assert_eq(s.interaction.request_interact(&"hidden_01").code, &"occluded")


func test_selected_target_stays_stable_until_new_target_is_deliberately_pointed_at() -> void:
	var s := _start()
	s.player.position = Vector2(104, 168)
	var first := s.interaction.nearest_target(Vector2(120, 168))
	assert_eq(first.instance_id, &"crate_01")
	var held := s.interaction.nearest_target(Vector2(-500, -500))
	assert_eq(held.instance_id, first.instance_id)
	var changed := s.interaction.nearest_target(Vector2(104, 152))
	assert_eq(changed.instance_id, &"wood_01")
