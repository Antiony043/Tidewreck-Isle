extends "res://addons/gut/test.gd"

const LEGACY_WORLD := preload("res://tests/fixtures/legacy_world.gd")


func test_pre_v20_projection_removes_later_humans_and_loot_without_changing_legacy_state() -> void:
	var boar := {"id": "forest_boar_01", "kind": "boar", "position": [3016.0, 5160.0]}
	var facility := {"id": "facility_old_smoker", "kind": "facility"}
	var pack := {"container_id": "pack", "stacks": [{"quantity": 2}]}
	var smoker_input := {"container_id": "facility_old_smoker_input", "stacks": [{"quantity": 3}]}
	var facilities := [
		{"id": "facility_old_smoker", "health": 0.0, "smoker": {"queue": ["old_batch"]}}
	]
	var snapshot := {
		"minutes": 72.0,
		"facilities": facilities.duplicate(true),
		"world":
		{
			"entities":
			[
				boar.duplicate(true),
				facility.duplicate(true),
				{"id": "human_village_1_s01", "kind": "human"},
				{"id": "human_relay_1_s01", "kind": "carcass"}
			]
		},
		"supplies":
		{
			"inventory":
			{
				"inventories":
				[
					pack.duplicate(true),
					smoker_input.duplicate(true),
					{"container_id": "human_relay_1_s01", "stacks": [{"quantity": 1}]}
				]
			}
		},
		"humans": {"bodies": [{"outpost": "relay"}]}
	}
	LEGACY_WORLD.remove_post_v19_world_content(snapshot)
	assert_eq(snapshot.world.entities, [boar, facility], "人类实体与尸体不属于 v20 前的合成世界")
	assert_eq(
		snapshot.supplies.inventory.inventories, [pack, smoker_input], "仅移除后添人类的战利品容器，保留背包与旧设施原料"
	)
	assert_false(snapshot.has("humans"), "合成旧格式不携带 v31 人类账目")
	assert_eq(snapshot.facilities, facilities, "损毁烟熏队列留给正式恢复入口停工保料")
	assert_eq(snapshot.minutes, 72.0)
