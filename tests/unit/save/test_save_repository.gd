extends "res://addons/gut/test.gd"

const DIRECTORY := preload("res://tests/fixtures/temporary_save_directory.gd")


func test_each_profile_keeps_one_good_backup_and_rejects_damaged_primary() -> void:
	var repo := SaveRepository.new()
	var directory: Node = autofree(DIRECTORY.new())
	repo.directory = directory.path
	for minute: int in [480, 500, 540]:
		assert_true(repo.write_slot(1, "quick", {"minutes": minute}).ok)
	assert_true(repo.write_slot(2, "quick", {"minutes": 900}).ok)
	assert_true(repo.write_slot(1, "manual_1", {"minutes": 700}).ok)
	assert_eq(int(repo.read_slot(1, "quick", true).state.minutes), 500)
	var path := repo.slot_path(1, "quick")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string('{"body":"truncated"}')
	file.close()
	assert_eq(repo.read_slot(1, "quick").code, &"damaged_save")
	assert_eq(repo.write_slot(1, "quick", {"minutes": 600}).code, &"damaged_existing_slot")
	assert_eq(FileAccess.get_file_as_string(path), '{"body":"truncated"}')
	assert_eq(int(repo.read_slot(1, "quick", true).state.minutes), 500)
	assert_eq(int(repo.read_slot(1, "manual_1").state.minutes), 700)
	assert_eq(int(repo.read_slot(2, "quick").state.minutes), 900)

	assert_eq(repo.read_slot(3, "quick").code, &"slot_empty")
	assert_eq(repo.write_slot(0, "../quick", {}).code, &"invalid_slot")
	assert_true(repo.replace_profile(1).ok)
	assert_false(repo.has_profile(1))
	assert_eq(int(repo.read_slot(2, "quick").state.minutes), 900)


func test_directory_lease_removes_nested_files_when_freed() -> void:
	var directory: Node = DIRECTORY.new()
	var allocated: String = directory.path
	assert_eq(DirAccess.make_dir_recursive_absolute(allocated.path_join("1")), OK)
	var file := FileAccess.open(allocated.path_join("1/quick.json"), FileAccess.WRITE)
	file.store_string("fixture")
	file.close()
	directory.free()
	assert_false(DirAccess.dir_exists_absolute(allocated))


func test_redirecting_repository_does_not_transfer_directory_ownership() -> void:
	var external: Node = DIRECTORY.new()
	assert_eq(DirAccess.make_dir_recursive_absolute(external.path), OK)
	var repository := SaveRepository.new()
	repository.directory = external.path
	repository = null
	assert_true(DirAccess.dir_exists_absolute(external.path))
	var allocated: String = external.path
	external.free()
	assert_false(DirAccess.dir_exists_absolute(allocated))
