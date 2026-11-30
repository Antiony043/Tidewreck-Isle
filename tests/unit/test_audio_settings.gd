extends "res://addons/gut/test.gd"

const DIRECTORY := preload("res://tests/fixtures/temporary_save_directory.gd")
var _settings: GameSettings
var _path: String


func before_each() -> void:
	var directory: Node = autofree(DIRECTORY.new())
	_path = directory.path.path_join("settings.cfg")
	assert_eq(DirAccess.make_dir_recursive_absolute(_path.get_base_dir()), OK)
	_settings = GameSettings.new()
	assert_eq(_settings.setup(_path), OK)


func after_each() -> void:
	_settings.apply_settings(_settings.defaults())


func test_each_audio_channel_has_an_independent_bus_and_survives_restart() -> void:
	var draft := _settings.snapshot()
	draft.master_volume = 0.6
	draft["music_volume"] = 0.2
	draft["ambient_volume"] = 0.4
	draft.effects_volume = 0.8
	draft["ui_volume"] = 0.0
	assert_eq(_settings.apply_settings(draft), OK)
	var levels := {&"Master": 0.6, &"Music": 0.2, &"Ambient": 0.4, &"Effects": 0.8, &"UI": 0.0}
	for channel: StringName in levels:
		var index := AudioServer.get_bus_index(channel)
		assert_gte(index, 0, "实际音轨必须存在：" + channel)
		if index < 0:
			continue
		assert_eq(AudioServer.is_bus_mute(index), levels[channel] == 0.0)
		if levels[channel] > 0.0:
			assert_almost_eq(
				AudioServer.get_bus_volume_db(index), linear_to_db(levels[channel]), 0.01
			)
		if channel != &"Master":
			assert_eq(AudioServer.get_bus_send(index), &"Master", "各分组独立混入主轨")
	var restarted := GameSettings.new()
	assert_eq(restarted.setup(_path), OK)
	for key: String in ["music_volume", "ambient_volume", "ui_volume"]:
		assert_eq(restarted.values.get(key), draft[key])


func test_legacy_settings_only_gain_new_audio_defaults_without_changing_old_preferences() -> void:
	var old := _settings.defaults()
	for key: String in ["music_volume", "ambient_volume", "ui_volume"]:
		old.erase(key)
	old.effects_volume = 0.35
	old.ui_scale = 1.25
	old.bindings.interact = [KEY_O]
	var config := ConfigFile.new()
	config.set_value("settings", "values", old)
	assert_eq(config.save(_path), OK)
	var original_hash := FileAccess.get_sha256(_path)
	var restarted := GameSettings.new()
	assert_eq(restarted.setup(_path), OK)
	for key: String in old:
		assert_eq(restarted.values[key], old[key], key)
	for key: String in ["music_volume", "ambient_volume", "ui_volume"]:
		assert_eq(restarted.values.get(key), 1.0)
	assert_eq(FileAccess.get_sha256(_path), original_hash, "读取旧配置不重写原件")
	assert_eq(restarted.apply_settings(restarted.snapshot()), OK)
	var second := GameSettings.new()
	assert_eq(second.setup(_path), OK)
	assert_eq(second.values, restarted.values)


func test_bad_new_audio_levels_fail_without_changing_runtime_or_saved_preferences() -> void:
	assert_eq(_settings.apply_settings(_settings.snapshot()), OK)
	var before := _settings.snapshot()
	var original_hash := FileAccess.get_sha256(_path)
	for value: Variant in [-0.1, 1.1, NAN, "0.5"]:
		var draft := before.duplicate(true)
		draft["music_volume"] = value
		assert_eq(_settings.apply_settings(draft), ERR_INVALID_DATA)
		assert_eq(_settings.values, before)
		assert_eq(FileAccess.get_sha256(_path), original_hash)
