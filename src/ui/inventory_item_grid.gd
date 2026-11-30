class_name InventoryItemGrid
extends ItemList

signal item_dropped(source: StringName, item: StringName, quantity: int)

@export var container_id: StringName


func _ready() -> void:
	get_v_scroll_bar().value_changed.connect(func(_value: float) -> void: queue_redraw())


func _draw() -> void:
	var font := get_theme_font("font")
	var scroll := get_v_scroll_bar().value
	for index: int in item_count:
		var row: Dictionary = get_item_metadata(index)
		var area := get_item_rect(index, false)
		area.position.y -= scroll
		if area.end.y < 0 or area.position.y > size.y:
			continue
		_badge(area.position + Vector2(area.size.x - 2, 2), "×%d" % row.quantity, font, true)
		if row.worn:
			_badge(area.position + Vector2(1, 2), "装", font)
		elif row.reserved > 0:
			_badge(area.position + Vector2(1, 2), "留%d" % row.reserved, font)
		if row.fill >= 0.0:
			var bar := Rect2(
				area.position + Vector2(12, fixed_icon_size.y + 2), Vector2(area.size.x - 24, 4)
			)
			draw_rect(bar, Color("263d3c"))
			bar.size.x *= row.fill
			draw_rect(bar, Color("82b5b1") if row.liquid != &"" else Color("c8b878"))
		if row.stale:
			_badge(area.position + Vector2(1, fixed_icon_size.y - 14), "将坏", font)


func _badge(position_at: Vector2, caption: String, font: Font, align_right: bool = false) -> void:
	var font_size := maxi(12, roundi(get_theme_font_size("font_size") * 0.8))
	var width := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 4
	if align_right:
		position_at.x -= width
	draw_rect(Rect2(position_at, Vector2(width, font_size + 5)), Color(0.03, 0.06, 0.06, 0.95))
	draw_string(
		font,
		position_at + Vector2(2, font_size + 1),
		caption,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		font_size,
		Color("eee0b6")
	)


func _get_drag_data(at_position: Vector2) -> Variant:
	var index := get_item_at_position(at_position, true)
	if index < 0:
		return null
	select(index)
	item_selected.emit(index)
	var row: Dictionary = get_item_metadata(index)
	var preview := TextureRect.new()
	preview.texture = get_item_icon(index)
	preview.custom_minimum_size = Vector2(48, 48)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_drag_preview(preview)
	return {"inventory_source": container_id, "item": row.id, "quantity": row.quantity}


func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	return (
		data is Dictionary
		and data.has("inventory_source")
		and data.inventory_source != container_id
		and container_id != &""
	)


func _drop_data(_at_position: Vector2, data: Variant) -> void:
	item_dropped.emit(data.inventory_source, data.item, data.quantity)
