extends RefCounted

const MEDICAL_CACHES := ["clinic_cabinet", "clinic_reward_cache", "sealed_medicine_shelf"]


static func remove_medical_caches(snapshot: Dictionary) -> void:
	snapshot.world.entities = snapshot.world.entities.filter(
		func(entity: Dictionary) -> bool: return entity.id not in MEDICAL_CACHES
	)
	snapshot.supplies.inventory.inventories = snapshot.supplies.inventory.inventories.filter(
		func(container: Dictionary) -> bool: return container.container_id not in MEDICAL_CACHES
	)


## Synthetic pre-v20 projection for migration branches; authentic archives are separate evidence.
static func remove_post_v19_world_content(snapshot: Dictionary) -> void:
	snapshot.world.entities = snapshot.world.entities.filter(
		func(entity: Dictionary) -> bool:
			return (
				entity.id != "fishing_bow_chart"
				and not String(entity.id).begins_with("wild_")
				and not String(entity.id).begins_with("human_")
				and not String(entity.id).begins_with("poi_")
				and not String(entity.id).begins_with("supply_")
			)
	)
	snapshot.supplies.inventory.inventories = snapshot.supplies.inventory.inventories.filter(
		func(container: Dictionary) -> bool:
			return (
				not String(container.container_id).begins_with("supply_")
				and not String(container.container_id).begins_with("wild_")
				and not String(container.container_id).begins_with("human_")
			)
	)
	for key: String in [
		"interiors", "wildlife", "equipment", "ranged", "portable_lights", "humans"
	]:
		snapshot.erase(key)
	if snapshot.get("expedition") is Dictionary:
		snapshot.expedition.erase("pois")


static func entity_ids(snapshot: Dictionary) -> Array[String]:
	var ids: Array[String] = []
	for entity: Dictionary in snapshot.world.entities:
		ids.append(entity.id)
	ids.sort()
	return ids


static func expected_entity_ids(legacy: Dictionary, layout: IslandLayout) -> Array[String]:
	var ids := entity_ids(legacy)
	for entity: Dictionary in layout.entities:
		if entity.id not in ids:
			ids.append(entity.id)
	ids.sort()
	return ids
