class_name SaveRepository
extends RefCounted

const CONTENT_VERSION := 37
const SLOTS := [
	"manual_1",
	"manual_2",
	"manual_3",
	"manual_4",
	"manual_5",
	"auto_1",
	"auto_2",
	"auto_3",
	"quick",
	"rest",
	"departure"
]
var directory := "user://saves"


class ReadResult:
	extends OperationResult
	var state: Dictionary
	var content_version: int


func slot_path(profile: int, slot: String, backup := false) -> String:
	if profile not in [1, 2, 3] or slot not in SLOTS:
		return ""
	return directory.path_join(str(profile)).path_join(slot + (".bak" if backup else ".json"))


func has_profile(profile: int) -> bool:
	for slot: String in SLOTS:
		if (
			FileAccess.file_exists(slot_path(profile, slot))
			or FileAccess.file_exists(slot_path(profile, slot, true))
		):
			return true
	return false


## Retire the selected profile in one move before removing known slot files.
func replace_profile(profile: int) -> OperationResult:
	if not has_profile(profile):
		return OperationResult.success()
	var folder := slot_path(profile, "quick").get_base_dir()
	var retired := folder + ".retired-" + Crypto.new().generate_random_bytes(8).hex_encode()
	if DirAccess.rename_absolute(folder, retired) != OK:
		return OperationResult.failure(&"write_failed")
	for slot: String in SLOTS:
		for suffix: String in [".json", ".bak", ".json.tmp", ".bak.tmp"]:
			var file := retired.path_join(slot + suffix)
			if FileAccess.file_exists(file):
				DirAccess.remove_absolute(file)
	DirAccess.remove_absolute(retired)
	return OperationResult.success()


func read_slot(profile: int, slot: String, backup := false) -> ReadResult:
	return _read(slot_path(profile, slot, backup), profile, slot)


func _read(path: String, profile: int, slot: String) -> ReadResult:
	var result := ReadResult.new()
	result.code = &"invalid_slot"
	if path.is_empty():
		return result
	result.code = &"slot_empty"
	if not FileAccess.file_exists(path):
		return result
	var file := FileAccess.open(path, FileAccess.READ)
	result.code = &"read_failed"
	if file == null:
		return result
	return _decode(file.get_as_text(), profile, slot)


func _decode(encoded: String, profile: int, slot: String) -> ReadResult:
	var result := ReadResult.new()
	var json := JSON.new()
	result.code = &"damaged_save"
	if json.parse(encoded) != OK or not json.data is Dictionary:
		return result
	var envelope: Dictionary = json.data
	if not envelope.get("body") is String or envelope.body.sha256_text() != envelope.get("sha256"):
		return result
	if json.parse(envelope.body) != OK or not json.data is Dictionary:
		return result
	var header: Dictionary = json.data
	if (
		header.get("schema_version") != 1
		or not ItemStack.positive_integer(header.get("content_version"))
		or header.content_version > CONTENT_VERSION
	):
		result.code = &"unsupported_save_version"
		return result
	if (
		header.get("profile") != profile
		or header.get("slot") != slot
		or not header.get("state") is Dictionary
	):
		return result
	result.content_version = int(header.content_version)
	result.state = header.state
	result.ok = true
	result.code = &"ok"
	return result


func write_slot(profile: int, slot: String, state: Dictionary) -> OperationResult:
	var path := slot_path(profile, slot)
	if path.is_empty():
		return OperationResult.failure(&"invalid_slot")
	var folder := ProjectSettings.globalize_path(path.get_base_dir())
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		return OperationResult.failure(&"write_failed")
	var body := JSON.stringify(
		{
			"schema_version": 1,
			"content_version": CONTENT_VERSION,
			"profile": profile,
			"slot": slot,
			"saved_at": Time.get_datetime_string_from_system(true),
			"state": state
		},
		"",
		true,
		true
	)
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return OperationResult.failure(&"write_failed")
	var wrote := file.store_string(JSON.stringify({"body": body, "sha256": body.sha256_text()}))
	file.close()
	if not wrote or not _read(temporary, profile, slot).ok:
		return OperationResult.failure(&"write_failed")
	if FileAccess.file_exists(path):
		var backed_up := _keep_previous(profile, slot, path)
		if not backed_up.ok:
			return backed_up
	return (
		OperationResult.success()
		if DirAccess.rename_absolute(temporary, path) == OK
		else OperationResult.failure(&"write_failed")
	)


func _keep_previous(profile: int, slot: String, path: String) -> OperationResult:
	var previous := read_slot(profile, slot)
	if not previous.ok:
		return OperationResult.failure(&"damaged_existing_slot")
	var backup := slot_path(profile, slot, true)
	if (
		DirAccess.copy_absolute(path, backup + ".tmp") != OK
		or not _read(backup + ".tmp", profile, slot).ok
		or DirAccess.rename_absolute(backup + ".tmp", backup) != OK
	):
		return OperationResult.failure(&"backup_failed")
	return OperationResult.success()
