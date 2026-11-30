extends "res://addons/gut/test.gd"

const SESSION: PackedScene = preload("res://scenes/session/game_session.tscn")
const FIXTURE = preload("res://tests/fixtures/world_fixture.gd")


func test_world_keeps_640_by_360_logical_view_with_higher_render_resolution() -> void:
	var session: Node = autofree(SESSION.instantiate())
	session.set("island_layout", FIXTURE.layout())
	add_child(session)
	var view: Variant = session.get("world_display")
	assert_not_null(view)
	if view == null:
		return
	var viewport: SubViewport = session.get_node("WorldViewport")
	var camera: Camera2D = session.player.get_node("Camera2D")
	assert_eq(viewport.size, Vector2i(1280, 720))
	assert_eq(
		viewport.canvas_item_default_texture_filter,
		Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST,
		"放大采样必须显式最近邻，SubViewport默认Linear会把像素素材变软"
	)
	assert_eq(camera.zoom, Vector2(2, 2))
	assert_eq(Vector2(viewport.size) / camera.zoom, Vector2(640, 360))
	var sizes: Array[Vector2i] = [
		Vector2i(1280, 720),
		Vector2i(1600, 900),
		Vector2i(1920, 1080),
		Vector2i(2560, 1440),
		Vector2i(1440, 900),
		Vector2i(2560, 1080)
	]
	for physical: Vector2i in sizes:
		var rect: Rect2i = view.physical_display_rect(physical)
		var scale_factor: int = mini(physical.x / 640, physical.y / 360)
		assert_eq(rect.size, Vector2i(640, 360) * scale_factor)
		assert_eq(rect.position, (physical - rect.size) / 2)
		var ui_scale: float = minf(physical.x / 1280.0, physical.y / 720.0)
		var offset: Vector2 = (Vector2(physical) - Vector2(1280, 720) * ui_scale) / 2.0
		var transform := Transform2D(Vector2(ui_scale, 0), Vector2(0, ui_scale), offset)
		var ui_rect: Rect2 = view.ui_rect_for_physical(rect, transform)
		assert_almost_eq(
			(transform * ui_rect).position, Vector2(rect.position), Vector2.ONE * 0.001
		)
		assert_almost_eq((transform * ui_rect).size, Vector2(rect.size), Vector2.ONE * 0.001)


func test_display_mouse_world_roundtrip_with_camera_transform() -> void:
	var session: Node = autofree(SESSION.instantiate())
	session.set("island_layout", FIXTURE.layout())
	add_child(session)
	await wait_process_frames(2)
	var view: Variant = session.get("world_display")
	assert_not_null(view)
	if view == null:
		return
	for point: Vector2 in [Vector2(10.25, 20.75), Vector2(320, 180), Vector2(630, 350)]:
		var local: Vector2 = point / Vector2(640, 360) * view.size
		var world: Vector2 = view.display_to_world(local)
		assert_almost_eq(view.world_to_display(world), local, Vector2.ONE * 0.001)


func test_high_resolution_render_uses_viewport_size_for_mouse_and_world_coordinates() -> void:
	var display := WorldDisplay.new()
	var viewport := SubViewport.new()
	add_child(autofree(display))
	add_child(autofree(viewport))
	display.world_viewport = viewport
	display.size = Vector2(1280, 720)
	viewport.size = Vector2i(1280, 720)
	viewport.canvas_transform = Transform2D(Vector2(2, 0), Vector2(0, 2), Vector2(440, 260))
	assert_almost_eq(
		display.display_to_world(Vector2(640, 360)), Vector2(100, 50), Vector2.ONE * 0.001
	)
	assert_almost_eq(
		display.world_to_display(Vector2(100, 50)), Vector2(640, 360), Vector2.ONE * 0.001
	)
