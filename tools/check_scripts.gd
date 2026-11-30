extends SceneTree

var _entry: PackedScene
var _loaded: Array[Script] = []


func _init() -> void:
	# Use the application's real dependency graph, then compile every owned script.
	_entry = load("res://scenes/app/app_root.tscn")
	if _entry == null:
		push_error("Application entry could not be loaded")
		quit(1)
		return
	var pending: Array[String] = ["res://src", "res://tests/fixtures", "res://tools"]
	var scripts: Array[String] = []
	while not pending.is_empty():
		var directory: String = pending.pop_back()
		for child: String in DirAccess.get_directories_at(directory):
			pending.append(directory.path_join(child))
		for file: String in DirAccess.get_files_at(directory):
			if file.ends_with(".gd"):
				scripts.append(directory.path_join(file))
	scripts.sort()
	for path: String in scripts:
		print("TYPE_CHECK ", path)
		var script := load(path) as Script
		if script == null or not script.can_instantiate():
			push_error("Script could not be compiled: " + path)
			quit(1)
			return
		_loaded.append(script)
	print("TYPE_CHECK_PASSED ", scripts.size(), " scripts")
	quit()
