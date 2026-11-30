extends "res://addons/gut/test.gd"

const MENU_SCENE: PackedScene = preload("res://scenes/ui/main_menu.tscn")
const OPENING_SCENE: PackedScene = preload("res://scenes/ui/opening.tscn")
const ENDING_SCENE: PackedScene = preload("res://scenes/ui/departure_ending.tscn")
const GAME_SESSION_SCENE: PackedScene = preload("res://scenes/session/game_session.tscn")


func test_title_art_is_bound_at_native_pixel_size() -> void:
	var menu: Control = add_child_autofree(MENU_SCENE.instantiate())
	var art: TextureRect = menu.get_node("%TitleArt")
	assert_not_null(art.texture, "主菜单标题美术必须实际绑定")
	assert_eq(art.texture.get_size(), Vector2(480, 480), "标题美术保留可重建的方形画布")
	assert_eq(art.expand_mode, TextureRect.EXPAND_IGNORE_SIZE, "标题美术必须填满独立展示区")
	assert_eq(art.stretch_mode, TextureRect.STRETCH_KEEP_ASPECT_COVERED, "标题美术不能因菜单重排变形")
	assert_eq(art.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST, "像素主视觉不能线性模糊")


func test_opening_backdrop_is_bound_under_readable_shade() -> void:
	var opening: Control = add_child_autofree(OPENING_SCENE.instantiate())
	var backdrop: TextureRect = opening.get_node("Backdrop")
	assert_not_null(backdrop.texture, "前情背景必须实际绑定")
	assert_eq(backdrop.texture.get_size(), Vector2(640, 360), "前情背景保留可重建的16:9画布")
	assert_eq(backdrop.expand_mode, TextureRect.EXPAND_IGNORE_SIZE, "前情背景必须覆盖全屏")
	assert_eq(backdrop.stretch_mode, TextureRect.STRETCH_KEEP_ASPECT_COVERED, "前情背景不能因窗口比例变形")
	assert_eq(backdrop.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST, "像素前情不能线性模糊")
	var shade: ColorRect = opening.get_node("Shade")
	assert_between(shade.color.a, 0.5, 0.75, "暗层需保留画面并维持文字对比")


func test_ending_backdrop_switches_with_records_result() -> void:
	var ending: Control = add_child_autofree(ENDING_SCENE.instantiate())
	ending.present(false, 5, 3, 4)
	var backdrop: TextureRect = ending.get_node("Backdrop")
	assert_not_null(backdrop.texture, "结局背景必须实际绑定")
	assert_eq(backdrop.texture.get_size(), Vector2(640, 360), "结局背景保留可重建的16:9画布")
	assert_eq(backdrop.expand_mode, TextureRect.EXPAND_IGNORE_SIZE, "结局背景必须覆盖全屏")
	assert_eq(backdrop.stretch_mode, TextureRect.STRETCH_KEEP_ASPECT_COVERED, "结局背景不能因窗口比例变形")
	assert_eq(backdrop.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST, "结局像素不能线性模糊")
	var rescue_texture := backdrop.texture
	ending.present(true, 8, 8, 12)
	assert_ne(backdrop.texture, rescue_texture, "带回记录与仅求救必须使用不同结局画面")
	var shade: ColorRect = ending.get_node("Shade")
	assert_between(shade.color.a, 0.35, 0.65, "结局暗层需保留画面并维持正文对比")


func _scene_node_index(state: SceneState, node_name: String) -> int:
	for index: int in state.get_node_count():
		if String(state.get_node_name(index)) == node_name:
			return index
	return -1


func _scene_property(state: SceneState, node_index: int, property: String) -> Variant:
	for index: int in state.get_node_property_count(node_index):
		if String(state.get_node_property_name(node_index, index)) == property:
			return state.get_node_property_value(node_index, index)
	return null


func test_death_panel_has_a_readable_authored_backdrop() -> void:
	var state := GAME_SESSION_SCENE.get_state()
	var panel_index := _scene_node_index(state, "DeathPanel")
	var art_index := _scene_node_index(state, "DeathArt")
	assert_ne(panel_index, -1, "死亡面板必须存在于正式会话场景")
	assert_ne(art_index, -1, "死亡面板必须有作者绘制背景节点")
	if panel_index < 0 or art_index < 0:
		return
	var panel_color: Color = _scene_property(state, panel_index, "color")
	var art_texture: Texture2D = _scene_property(state, art_index, "texture") as Texture2D
	assert_not_null(art_texture, "死亡面板必须绑定作者绘制背景")
	if art_texture == null:
		return
	assert_eq(art_texture.get_size(), Vector2(640, 360), "死亡背景保留可重建的16:9画布")
	assert_eq(
		int(_scene_property(state, art_index, "expand_mode")),
		TextureRect.EXPAND_IGNORE_SIZE,
		"死亡背景必须覆盖全屏"
	)
	assert_eq(
		int(_scene_property(state, art_index, "stretch_mode")),
		TextureRect.STRETCH_KEEP_ASPECT_COVERED,
		"死亡背景不能因窗口比例变形"
	)
	assert_eq(
		int(_scene_property(state, art_index, "texture_filter")),
		CanvasItem.TEXTURE_FILTER_NEAREST,
		"死亡像素不能线性模糊"
	)
	assert_between(panel_color.a, 0.45, 0.65, "遮罩需保留背景并维持死亡正文对比")
