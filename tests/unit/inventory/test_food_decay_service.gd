extends "res://addons/gut/test.gd"

const F = preload("res://tests/fixtures/inventory_fixture.gd")


func test_moving_stale_food_does_not_refresh_it_and_all_containers_age() -> void:
	var inventory: InventoryService = F.service()
	var decay := FoodDecayService.new(inventory)
	for id: StringName in [&"pack", &"box", &"bag"]:
		inventory.add(id, F.stack(id, &"food", 2))
	decay.advance(75)
	assert_eq(inventory.get_item(&"pack", &"pack").freshness_stage(inventory._registry), &"stale")
	assert_true(inventory.transfer(&"pack", &"box", &"pack", 2).ok)
	decay.advance(25)
	for id: StringName in [&"box", &"bag"]:
		var food := inventory.get_item(id, id)
		assert_eq(food.definition_id, &"spoiled_food")
		assert_eq(food.freshness_remaining_game_minutes, -1.0)
		assert_eq(food.quantity, 4 if id == &"box" else 2)
		assert_has(food.origin_definition_ids, &"food")
	assert_true(inventory.restore(inventory.to_snapshot()).ok)


func test_expired_reserved_input_fails_settlement_and_can_be_released() -> void:
	var inventory: InventoryService = F.service()
	inventory.add(&"pack", F.stack(&"ration", &"food", 2))
	var locks := ReservationService.new(inventory)
	var job := PersonalActionState.new(&"craft", &"player", &"", 3.0)
	assert_true(locks.register_action(job).ok)
	assert_true(
		(
			locks
			. reserve(
				job.action_id,
				[
					{
						"action_id": String(job.action_id),
						"source_container_id": "pack",
						"material_instance_id": "ration",
						"quantity": 1
					}
				]
			)
			. ok
		)
	)
	FoodDecayService.new(inventory).advance(100)
	locks.advance_action(job.action_id, 0, 3)
	assert_eq(locks.complete(job.action_id).code, &"materials_changed")
	assert_true(locks.release_unsettled(job.action_id).ok)
	assert_eq(inventory.available_quantity(&"pack", &"ration"), 2)
	assert_eq(inventory.get_item(&"pack", &"ration").definition_id, &"spoiled_food")
