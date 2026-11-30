extends "res://addons/gut/test.gd"

const PLAYER := preload("res://scenes/player/player.tscn")
const WORLD := preload("res://tests/fixtures/world_fixture.gd")
var _player: PlayerController


func before_each() -> void:
	_player = autofree(PLAYER.instantiate())
	add_child(_player)
	_player.set_physics_process(false)
	_player.set_process(false)
	_player.grid = WorldGrid.new()
	assert_true(_player.grid.initialize(WORLD.layout()).ok)
	_player.position = _player.grid.cell_to_world(Vector2i(6, 6))


func test_steps_follow_real_distance_and_terrain_without_sounding_against_a_wall() -> void:
	var audio: Node = _player.get_node_or_null("PlayerAudio")
	assert_not_null(audio, "角色需有真实移动与动作声音")
	if audio == null:
		return
	_player.activity = &"idle"
	audio._physics_process(0.016)
	_player.activity = &"walk"
	_player.velocity = Vector2(48, 0)
	audio._physics_process(0.016)
	assert_false(audio.steps.playing, "有移动意图但实际位置没变时不出脚步")
	_player.position += Vector2(24, 0)
	audio._physics_process(0.016)
	assert_true(audio.steps.playing)
	assert_eq(audio.steps.stream.resource_path, "res://assets/audio/player/step_grass.wav")
	audio.steps.stop()
	audio._physics_process(0.016)
	assert_false(audio.steps.playing, "撞墙停住后不凭速度变量循环响")
	_player.position += Vector2(24, 0)
	_player.grid.fixed_floor_cover[_player.grid.world_to_cell(_player.position)] = &"room"
	audio._physics_process(0.016)
	assert_eq(audio.steps.stream.resource_path, "res://assets/audio/player/step_wood.wav")
	_player.activity = &"sneak"
	_player.position += Vector2(24, 0)
	audio._physics_process(0.016)
	assert_lt(audio.steps.volume_db, -20.0)
	audio.steps.stop()
	_player.position += Vector2(1000, 0)
	audio._physics_process(0.016)
	assert_false(audio.steps.playing, "门户或读档定位不当作一步物理行走")


func test_action_audio_reads_formal_identity_and_stops_on_cancel_without_advancing_it() -> void:
	var audio: Node = _player.get_node_or_null("PlayerAudio")
	assert_not_null(audio, "吃喝/翻找/手工声音必须跟正式动作")
	if audio == null:
		return
	for kind: StringName in [&"eat", &"drink", &"search", &"treatment", &"craft"]:
		var action := PersonalActionState.new(kind, &"player", &"target", 2.0)
		_player.personal_action = action
		var original := action.to_snapshot()
		audio.present(action)
		assert_true(audio.actions.playing, String(kind))
		assert_eq(audio.actions.stream.loop_mode, AudioStreamWAV.LOOP_FORWARD)
		var stream: AudioStream = audio.actions.stream
		audio.present(action)
		assert_same(audio.actions.stream, stream, "相同动作身份不逐帧重开声音")
		assert_eq(action.to_snapshot(), original, "声音不拥有业务时钟或结算")
		_player.personal_action = null
		audio.present(null)
		assert_false(audio.actions.playing)
	_player.personal_action = PersonalActionState.new(&"drink", &"player", &"target", 2.0)
	audio.present(_player.personal_action)
	_player.process_mode = Node.PROCESS_MODE_DISABLED
	await wait_process_frames(2)
	assert_true(audio.actions.stream_paused, "跟世界节点一起暂停")
	_player.process_mode = Node.PROCESS_MODE_INHERIT
	await wait_process_frames(2)
	assert_false(audio.actions.stream_paused)
