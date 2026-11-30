extends RefCounted

const APP := preload("res://scenes/app/app_root.tscn")
const DIRECTORY := preload("res://tests/fixtures/temporary_save_directory.gd")


static func instantiate() -> Node:
	var app := APP.instantiate()
	var directory := DIRECTORY.new()
	app.add_child(directory)
	app.saves.directory = directory.path
	app.settings_path = directory.path.path_join("settings.cfg")
	app.opening_enabled = false
	return app
