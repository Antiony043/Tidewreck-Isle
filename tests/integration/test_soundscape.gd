extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
var _app: Node


func before_each() -> void:
	_app = autofree(APP.instantiate())
	add_child(_app)


func test_menu_and_live_world_select_music_and_environment_without_changing_game_state() -> void:
	var audio: Node = _app.get_node_or_null("Soundscape")
	assert_not_null(audio, "菜单与游戏使用真实声场，音量设置有对应播放轨")
	if audio == null:
		return
	assert_eq(audio.music.bus, &"Music")
	assert_eq(audio.ui.bus, &"UI")
	assert_eq(audio._theme, &"menu")
	assert_true(audio.music.playing)
	assert_true(_app.start_game().ok)
	var s: GameSession = _app.active_session
	s.set_process(false)
	s._wildlife.humans.advance()
	audio.sync()
	assert_eq(audio._theme, &"explore")
	assert_eq(audio._region, &"coast")
	assert_true(audio.environment.playing)
	assert_eq(audio.environment.bus, &"Ambient")
	var before := SessionRestorer.capture(s)
	audio.sync()
	assert_eq(SessionRestorer.capture(s), before, "混音只读正式世界，不消耗物品或推进时间")
	s.player.position = s.grid.cell_to_world(Vector2i(192, 328))
	s.world_clock.game_minutes = 1200.0
	audio.sync()
	assert_eq(audio._region, &"forest")
	assert_eq(audio._theme, &"night")
	assert_true(audio.night.playing)
	var human: HumanScavenger = s.combat.humans[0]
	human.position = s.player.position + Vector2(80, 0)
	human.phase = &"chase"
	audio.sync()
	assert_eq(audio._theme, &"human", "实际接敌覆盖普通探索音乐")
	human.phase = &"rest"
	s.expedition.rescue.status = &"arrived"
	audio.sync()
	assert_eq(audio._theme, &"rescue")
	s.expedition.rescue.status = &"none"
	s.player.position = s.grid.cell_to_world(Vector2i(24, 64))
	audio.sync()
	assert_eq(audio._theme, &"unknown")
	assert_false(audio.environment.playing, "洞内由原 CaveView 播放独立环境，不叠加地表")
	assert_false(audio.night.playing)
	assert_false(audio.rain.playing)
	_app._ending = autofree(Control.new())
	audio.sync()
	assert_eq(audio._theme, &"ending")
	_app._ending = null


func test_pause_focus_and_late_ui_buttons_use_their_own_audio_channels() -> void:
	var audio: Node = _app.get_node_or_null("Soundscape")
	assert_not_null(audio, "声场须随实际暂停状态同步")
	if audio == null:
		return
	assert_true(_app.start_game().ok)
	var s: GameSession = _app.active_session
	s.set_process(false)
	s.set_paused(true)
	audio.sync()
	for player: AudioStreamPlayer in [audio.music, audio.environment, audio.night, audio.rain]:
		if player.playing:
			assert_true(player.stream_paused)
	var button := Button.new()
	_app.add_child(button)
	button.pressed.emit()
	assert_true(audio.ui.playing, "暂停菜单仍可听见界面操作反馈")
	assert_false(audio.ui.stream_paused)
	s.set_paused(false)
	audio.sync()
	assert_false(audio.music.stream_paused)
	assert_false(audio.environment.stream_paused)
	s.set_focus_paused(true)
	audio.sync()
	assert_true(audio.music.stream_paused)
	assert_true(audio.environment.stream_paused)
	s.set_focus_paused(false)
	audio.sync()
	assert_false(audio.music.stream_paused)
	var draft: Dictionary = _app.settings.snapshot()
	draft.music_volume = 0.0
	assert_eq(_app.settings.apply_settings(draft), OK)
	assert_true(AudioServer.is_bus_mute(AudioServer.get_bus_index(&"Music")))
	assert_false(AudioServer.is_bus_mute(AudioServer.get_bus_index(&"Effects")))
	_app.settings.apply_settings(_app.settings.defaults())


func test_latest_context_wins_pending_fade_and_shared_audio_stays_read_only() -> void:
	var audio: Soundscape = _app.get_node("Soundscape")
	var original: AudioStreamWAV = Soundscape.THEMES[&"ending"]
	var original_loop := original.loop_mode
	assert_true(_app.start_game().ok)
	_app.active_session.set_process(false)
	audio.sync()
	_app._ending = autofree(Control.new())
	audio.sync()
	await get_tree().create_timer(1.1).timeout
	assert_true(audio.music.playing)
	assert_eq(audio.music.stream.data, original.data, "取消旧淡出后仅播放最新结局主题")
	assert_eq(audio.music.stream.loop_mode, AudioStreamWAV.LOOP_FORWARD)
	assert_eq(original.loop_mode, original_loop, "共享音频资源不被播放设置改写")
	_app._ending = null


func test_web_window_focus_freezes_world_and_sound_without_clearing_manual_pause() -> void:
	assert_true(_app.start_game().ok)
	var s: GameSession = _app.active_session
	s.set_process(false)
	var audio: Soundscape = _app.get_node("Soundscape")
	audio.sync()
	var choice := OptionButton.new()
	s.add_child(choice)
	choice.add_item("原生嵌入选项")
	choice.grab_focus()
	_app._on_web_window_focus(true)
	assert_eq(get_viewport().gui_get_focus_owner(), choice, "内部窗口切换不抢走现有GUI焦点")
	var before := SessionRestorer.capture(s)
	_app._on_web_window_focus(false)
	assert_true(s.world_clock.paused, "离开iframe也使用既有焦点暂停")
	assert_true(audio.music.stream_paused)
	assert_true(audio.environment.stream_paused)
	s.world_clock.advance(3.0)
	assert_eq(SessionRestorer.capture(s), before, "焦点处理不推进时钟或修改存档状态")
	s.set_paused(true)
	_app._on_web_window_focus(true)
	assert_false(s.focus_paused)
	assert_true(s.world_clock.paused, "回到画布不解除玩家手动暂停")
	assert_true(audio.music.stream_paused)
	s.set_paused(false)
	audio.sync()
	assert_false(s.world_clock.paused)
	assert_false(audio.music.stream_paused)


func test_web_window_focus_respects_disabled_automatic_pause() -> void:
	assert_true(_app.start_game().ok)
	var s: GameSession = _app.active_session
	s.set_process(false)
	var draft: Dictionary = _app.settings.snapshot()
	draft.pause_unfocused = false
	assert_eq(_app.settings.apply_settings(draft), OK)
	var audio: Soundscape = _app.get_node("Soundscape")
	audio.sync()
	var before := s.world_clock.game_minutes
	_app._on_web_window_focus(false)
	s.world_clock.advance(3.0)
	assert_false(s.focus_paused)
	assert_false(s.world_clock.paused)
	assert_gt(s.world_clock.game_minutes, before)
	assert_false(audio.music.stream_paused, "关闭自动暂停时保留原有继续播放策略")
	_app._on_web_window_focus(true)
	assert_false(s.world_clock.paused)
	assert_false(audio.music.stream_paused)


func test_defeated_signal_fire_raiders_do_not_keep_encounter_music_active() -> void:
	assert_true(_app.start_game().ok)
	var s: GameSession = _app.active_session
	s.set_process(false)
	s.bay.seconds = 45.0
	var raider := BayRaider.new()
	s.bay.add_child(raider)
	raider.setup(false, s.player.position + Vector2(80, 0), s.buildings.rules.navigation)
	s.bay.raiders.append(raider)
	_app._soundscape.sync()
	assert_eq(_app._soundscape._theme, &"human")
	raider.receive_hit(100.0, s.player.position)
	_app._soundscape.sync()
	assert_eq(_app._soundscape._theme, &"rescue", "已倒下且隐藏的守湾敌人不继续触发接敌配乐")
