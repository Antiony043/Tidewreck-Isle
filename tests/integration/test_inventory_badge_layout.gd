extends "res://addons/gut/test.gd"


class BadgeRecorder:
	extends InventoryItemGrid
	var quantity_positions: Dictionary[String, Vector2] = {}

	func _badge(at: Vector2, caption: String, _font: Font, _align_right := false) -> void:
		quantity_positions[caption] = at


func test_quantity_stays_with_its_icon_when_backpack_expands_without_external_container() -> void:
	var grid := BadgeRecorder.new()
	autofree(grid)
	grid.max_columns = 3
	grid.same_column_width = true
	grid.fixed_column_width = 88
	grid.fixed_icon_size = Vector2i(48, 48)
	grid.icon_mode = ItemList.ICON_MODE_TOP
	add_child(grid)
	for index: int in 3:
		grid.add_item("物品%d" % index, ItemIcons.texture(&"biscuit"))
		grid.set_item_metadata(
			index,
			{"quantity": index + 1, "worn": false, "reserved": 0, "fill": -1.0, "stale": false}
		)
	for width: int in [300, 680]:
		grid.size = Vector2(width, 302)
		await wait_process_frames(3)
		grid.force_update_list_size()
		# Record actual widget geometry; the recorder issues no manual draw commands.
		grid._draw()
		for index: int in 3:
			var icon_cell := grid.get_item_rect(index, false)
			var number: Vector2 = grid.quantity_positions["×%d" % (index + 1)]
			assert_lte(number.x, icon_cell.end.x, "数量不能因最后一列扩张而离开对应图标格")
			assert_gte(number.x, icon_cell.position.x)
