extends Node

var path: String:
	get:
		return _path
var _base := ProjectSettings.globalize_path("res://.local/test-saves/")
var _path := _base.path_join(Crypto.new().generate_random_bytes(12).hex_encode())


func _notification(what: int) -> void:
	if what != NOTIFICATION_PREDELETE or not DirAccess.dir_exists_absolute(_path):
		return
	# The lease owns this allocated directory, even if a repository is redirected later.
	if _path.get_base_dir() != _base.trim_suffix("/"):
		push_error("Unexpected temporary save directory")
		return
	_remove_tree(_path)


func _remove_tree(directory: String) -> void:
	for child: String in DirAccess.get_directories_at(directory):
		_remove_tree(directory.path_join(child))
	for file: String in DirAccess.get_files_at(directory):
		var error := DirAccess.remove_absolute(directory.path_join(file))
		assert(error == OK)
	var error := DirAccess.remove_absolute(directory)
	assert(error == OK)
