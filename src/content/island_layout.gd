class_name IslandLayout
extends Resource

@export var map_size: Vector2i = Vector2i(512, 512)
@export var spawn_cell: Vector2i = Vector2i(256, 416)
@export var land_polygon: PackedVector2Array = PackedVector2Array()
@export var shallow_polygon: PackedVector2Array = PackedVector2Array()
@export var walls: Array[Rect2i] = []
@export var paths: Array[Rect2i] = []
@export var entities: Array[Dictionary] = []
@export var forest_trail: PackedVector2Array = PackedVector2Array()
@export var relay_trail: PackedVector2Array = PackedVector2Array()
@export var region_centers: Dictionary[String, Vector2i] = {}
@export var listener_spawns: Dictionary[String, Vector2i] = {}
@export var caller_spawns: Dictionary[String, Vector2i] = {}
@export var warden_spawns: Dictionary[String, Vector2i] = {}
@export var deer_spawns: Dictionary[String, Vector2i] = {}
@export var boar_spawns: Dictionary[String, Vector2i] = {}
@export var points_of_interest: Array[Dictionary] = []
@export var terrain_patches: Array[Dictionary] = []
@export var interiors: Array[Dictionary] = []
@export var caves: Array[Dictionary] = []
@export var human_outposts: Array[Dictionary] = []
@export var dog_packs: Array[Dictionary] = []


func space_at(cell: Vector2i) -> StringName:
	var cave := cave_at(cell)
	return StringName(cave.id) if not cave.is_empty() else &"surface"


func cave_at(cell: Vector2i) -> Dictionary:
	for cave: Dictionary in caves:
		if cave.bounds.has_point(cell):
			return cave
	return {}


func portal_for(anchor: StringName) -> Dictionary:
	for cave: Dictionary in caves:
		for portal: Dictionary in cave.portals:
			if anchor in [StringName(portal.surface_anchor), StringName(portal.inside_exit)]:
				return portal
	return {}


func point_of_interest(id: StringName) -> Dictionary:
	for point: Dictionary in points_of_interest:
		if StringName(point.id) == id:
			return point
	return {}


func region_at(cell: Vector2i) -> String:
	var closest := ""
	var distance := INF
	for region: String in region_centers:
		var squared := cell.distance_squared_to(region_centers[region])
		if squared < distance:
			distance = squared
			closest = region
	return closest
