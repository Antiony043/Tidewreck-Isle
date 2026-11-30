extends "res://addons/gut/test.gd"

const SCRIPT := "res://src/enemies/marsh_listener.gd"
var dark: Array[Vector2] = []


func _listener() -> Variant:
	assert_true(FileAccess.file_exists(SCRIPT), "听行者须有实际可推进的行为，不能只登记定义")
	if not FileAccess.file_exists(SCRIPT):
		return null
	var grid := WorldGrid.new()
	grid.map_size = Vector2i(64, 64)
	grid._terrain.resize(4096)
	grid._terrain.fill(WorldGrid.Terrain.GRASS)
	var entity := WorldEntityState.new()
	entity.instance_id = &"wild_marsh_1"
	entity.kind = &"listener"
	entity.position = Vector2(320, 320)
	var definition := EnemyDefinition.new()
	definition.definition_id = &"e_listener"
	definition.max_health = 70.0
	definition.drops = {&"resin": 2, &"ore": 1}
	var actor: Variant = autofree(load(SCRIPT).new())
	add_child(actor)
	actor.setup(entity, definition, NavigationService.new(grid), entity.position)
	actor.facing = Vector2.RIGHT
	return actor


func test_short_vision_doubled_hearing_and_no_hidden_target_tracking() -> void:
	var actor: Variant = _listener()
	if actor == null:
		return
	actor.advance(1.0, Vector2(400, 320), false, dark)
	assert_eq(actor.phase, &"rest", "5米外安静站立不能被4米视距发现")
	actor.hear_noise(Vector2(464, 320), 4.0)
	assert_eq(actor.phase, &"rest", "9米在普通行走声的两倍范围之外")
	actor.hear_noise(Vector2(432, 320), 4.0)
	assert_eq(actor.phase, &"search")
	assert_eq(actor.last_known, Vector2(432, 320))
	actor.advance(0.5, Vector2(900, 900), false, dark)
	assert_eq(actor.last_known, Vector2(432, 320), "声音只提供当时落点，不持续泄露玩家位置")
	actor.advance(13.0, Vector2(900, 900), false, dark)
	assert_true(actor.phase in [&"return", &"rest"], "搜索有时限，可脱战")


func test_light_is_avoided_with_a_route_and_hit_temporarily_overrides_fear() -> void:
	var actor: Variant = _listener()
	if actor == null:
		return
	actor.position = Vector2(304, 320)
	actor.entity.position = actor.position
	var lights: Array[Vector2] = [Vector2(416, 320)]
	actor.hear_noise(Vector2(512, 320), 24.0)
	for tick: int in 100:
		actor.advance(0.1, Vector2(900, 900), false, lights)
		assert_gte(actor.position.distance_to(lights[0]), 95.9, "冷静时不能直接穿进6米亮区")
	assert_gt(actor.position.x, 320.0, "空地可绕行，不在光圈边缘永久卡住")
	actor.position = Vector2(304, 320)
	actor.entity.position = actor.position
	actor.receive_hit(1.0, Vector2(416, 320))
	actor.advance(1.0, Vector2(416, 320), false, lights)
	assert_lt(actor.position.distance_to(lights[0]), 96.0, "受击后短时允许冲入火光")
	assert_eq(actor.health, 69.0)


func test_attack_has_warning_and_dodge_prevents_contact_damage() -> void:
	var actor: Variant = _listener()
	if actor == null:
		return
	watch_signals(actor)
	actor.advance(0.1, Vector2(336, 320), false, dark)
	assert_eq(actor.phase, &"warning")
	var warning: AudioStreamPlayer2D = actor.get_node_or_null("Warning")
	assert_not_null(warning, "攻击预警须包含可听到的声音")
	if warning == null:
		return
	assert_true(warning.playing)
	assert_signal_emit_count(actor, "struck_player", 0)
	actor.advance(0.9, Vector2(368, 320), false, dark)
	assert_signal_emit_count(actor, "struck_player", 0, "及时离开预警落点可躲开")
	var hit: Variant = _listener()
	watch_signals(hit)
	hit.advance(0.1, Vector2(336, 320), false, dark)
	hit.advance(0.9, Vector2(336, 320), false, dark)
	assert_signal_emit_count(hit, "struck_player", 1)
	hit.advance(0.1, Vector2(336, 320), false, dark)
	assert_signal_emit_count(hit, "struck_player", 1, "站在一起不会每帧扣血")


func test_last_sighting_search_and_health_survive_snapshot_without_reroll() -> void:
	var actor: Variant = _listener()
	if actor == null:
		return
	actor.hear_noise(Vector2(432, 320), 24.0)
	actor.receive_hit(12.0, Vector2(432, 320))
	actor.advance(0.2, Vector2(900, 900), false, dark)
	var snapshot: Dictionary = actor.to_snapshot()
	var resumed: Variant = _listener()
	resumed.entity.position = actor.position
	assert_true(resumed.restore(snapshot).ok)
	assert_eq(resumed.health, 58.0)
	assert_eq(resumed.phase, actor.phase)
	assert_eq(resumed.last_known, actor.last_known)
	assert_eq(resumed.remaining, actor.remaining)
	var invalid := snapshot.duplicate(true)
	invalid.health = 71.0
	assert_false(resumed.restore(invalid).ok)
	assert_eq(resumed.health, 58.0)


func test_death_only_emits_once_and_becomes_searchable_unknown_remains() -> void:
	var actor: Variant = _listener()
	if actor == null:
		return
	watch_signals(actor)
	actor.hear_noise(Vector2(400, 320), 24.0)
	actor.advance(0.1, Vector2(900, 900), false, dark)
	actor.receive_hit(100.0, Vector2(336, 320))
	actor.receive_hit(100.0, Vector2(336, 320))
	assert_eq(actor.health, 0.0)
	assert_eq(actor.phase, &"dead")
	assert_eq(actor.entity.kind, &"container", "未知生物掉落可搜索，不要求动物剥取刀具")
	assert_signal_emit_count(actor, "died", 1)
	assert_eq(actor.get("_caption").text, "", "遗体不能继续显示活体警戒文字")
