extends "res://addons/gut/test.gd"

var grid: WorldGrid
var world: WorldState
var nav: NavigationService
var combat: IslandCombat


func before_each() -> void:
	grid = WorldGrid.new()
	grid.map_size = Vector2i(64, 64)
	grid._layout = IslandLayout.new()
	grid._layout.map_size = grid.map_size
	grid._terrain.resize(4096)
	grid._terrain.fill(WorldGrid.Terrain.GRASS)
	world = WorldState.new()
	nav = NavigationService.new(grid)
	combat = autofree(IslandCombat.new())
	add_child(combat)
	combat.add_child(combat.ranged)
	combat.add_child(combat.hostile_arrows)
	combat.add_child(combat._rattle)
	combat._nav = nav


func _entity(id: StringName, kind: StringName) -> WorldEntityState:
	var entity := WorldEntityState.new()
	entity.instance_id = id
	entity.kind = kind
	entity.position = Vector2(520, 520)
	assert_true(world.entities.register(entity).ok)
	return entity


func _species(id: StringName, health: float) -> EnemyDefinition:
	var species := EnemyDefinition.new()
	species.definition_id = id
	species.max_health = health
	return species


func _dog() -> WildDog:
	var dog: WildDog = autofree(WildDog.new())
	add_child(dog)
	dog.setup(_entity(&"scent_dog", &"dog"), _species(&"e_dog", 45.0), nav, world)
	combat.dogs.append(dog)
	return dog


func test_range_is_independent_of_facing_tree_cover_and_uses_real_wall_and_space() -> void:
	var dog := _dog()
	var source := dog.position + Vector2.UP * 4.0 * WorldGrid.CELL_SIZE
	dog.facing = Vector2.DOWN
	assert_true(combat.scent_reaches(dog.position, source, 6.0))
	assert_false(combat.scent_reaches(dog.position, source, 3.0))
	var tree := _entity(&"scent_tree", &"tree")
	tree.position = dog.position + Vector2.UP * 32
	assert_true(combat.scent_reaches(dog.position, source, 6.0), "树后仍是气味，不读视锥")
	grid.occupied[grid.world_to_cell(tree.position)] = true
	assert_false(combat.scent_reaches(dog.position, source, 6.0), "真实实心墙隔绝")
	grid.occupied.clear()
	grid._layout.caves = [{"id": "scent_cave", "bounds": Rect2i(30, 30, 8, 8)}]
	assert_false(combat.scent_reaches(dog.position, source, 6.0), "洞口不是嗅觉边")


func test_all_three_beasts_react_to_position_while_humans_and_unknown_do_not() -> void:
	var dog := _dog()
	var boar: ForestBoar = autofree(ForestBoar.new())
	add_child(boar)
	boar.setup(_entity(&"scent_boar", &"boar"), _species(&"e_boar", 80.0), nav, world)
	combat.boars.append(boar)
	var deer: ForestDeer = autofree(ForestDeer.new())
	add_child(deer)
	deer.setup(_entity(&"scent_deer", &"deer"), _species(&"e_deer", 35.0), nav, world)
	combat.deer.append(deer)
	var human: HumanScavenger = autofree(HumanScavenger.new())
	var listener: MarshListener = autofree(MarshListener.new())
	add_child(human)
	add_child(listener)
	human.setup(_entity(&"scent_human", &"human"), _species(&"e_scavenger", 65.0), nav, dog.home)
	listener.setup(
		_entity(&"scent_listener", &"listener"), _species(&"e_listener", 50.0), nav, dog.home
	)
	combat.humans.append(human)
	combat.listeners.append(listener)
	var source := dog.position + Vector2.UP * 4.0 * WorldGrid.CELL_SIZE
	combat.smell(source, 6.0)
	assert_eq(dog.phase, &"search")
	assert_eq(boar.phase, &"search")
	assert_eq(deer.phase, &"flee")
	assert_eq(dog.last_known, source)
	assert_eq(boar.last_known, source)
	assert_eq(deer.last_known, source)
	assert_eq(human.phase, &"rest")
	assert_eq(listener.phase, &"rest")
	assert_eq(dog.health, 45.0)
	assert_eq(boar.health, 80.0)
	assert_eq(deer.health, 35.0)


func test_fresh_scent_cannot_overwrite_committed_attack_recovery_retreat_or_territory() -> void:
	var dog := _dog()
	var source := dog.position + Vector2.UP * 4.0 * WorldGrid.CELL_SIZE
	for phase: StringName in [&"warning", &"pounce", &"recover", &"chase", &"retreat", &"dead"]:
		dog.phase = phase
		dog.last_known = dog.home
		dog.remaining = 0.25
		dog.notice_scent(source)
		assert_eq(dog.phase, phase)
		assert_eq(dog.last_known, dog.home)
		assert_eq(dog.remaining, 0.25)
	dog.phase = &"rest"
	dog.notice_scent(dog.home + Vector2.UP * 33 * WorldGrid.CELL_SIZE)
	assert_eq(dog.phase, &"rest")


func test_last_scent_expires_normally_without_repeated_cues() -> void:
	var dog := _dog()
	var source := dog.position + Vector2.UP * 4.0 * WorldGrid.CELL_SIZE
	dog.notice_scent(source)
	dog.advance(6.0, dog.home + Vector2.DOWN * 25 * WorldGrid.CELL_SIZE, false, false)
	assert_eq(dog.phase, &"search")
	assert_almost_eq(dog.remaining, 6.0, 0.0001)
	dog.advance(6.1, dog.home + Vector2.DOWN * 25 * WorldGrid.CELL_SIZE, false, false)
	assert_true(dog.phase in [&"return", &"rest"])


func test_scent_uses_game_minutes_and_expires_exactly_after_four_hours() -> void:
	var state := SurvivalState.new()
	var body := SurvivalSystem.new(state, load("res://data/balance/survival.tres"))
	assert_true(body.apply_effect(&"scent_pouch").ok)
	assert_eq(state.scent_minutes, 240.0)
	body.advance(1.0, 239.5, &"sleep", {"temperature": 22.0, "rain": false})
	assert_eq(state.scent_minutes, 0.5)
	body.advance(0.001, 0.5, &"sleep", {"temperature": 22.0, "rain": false})
	assert_eq(state.scent_minutes, 0.0)
	assert_true(body.apply_effect(&"scent_pouch").ok)
	assert_eq(state.scent_minutes, 240.0)
