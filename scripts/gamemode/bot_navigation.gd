class_name BotNavigation
extends NavigationRegion3D
## Where bots can walk. Baked in the background from the map's collision while the match loads, and
## only on the server, only if there are bots. Walls that break later simply stay detours.

const AGENT_RADIUS: float = 0.5
## Higher steps need a jump.
const AGENT_CLIMB: float = 0.25
## Metres around the spawn points that count as part of the arena.
const MARGIN: float = 12.0
## A path that ends further from its goal than this does not lead there.
const REACHED: float = 1.6
const TRIES: int = 8

var is_ready: bool = false


func bake(map: Node3D, spawn_points: Array[Vector3]) -> void:
	var mesh: NavigationMesh = NavigationMesh.new()
	mesh.agent_radius = AGENT_RADIUS
	mesh.agent_height = 1.75
	mesh.agent_max_climb = AGENT_CLIMB
	mesh.agent_max_slope = 46.0
	mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	mesh.geometry_collision_mask = ShotSimulator.WORLD_LAYER
	var bounds: AABB = AABB(spawn_points[0], Vector3.ZERO)
	for point: Vector3 in spawn_points:
		bounds = bounds.expand(point)
	mesh.filter_baking_aabb = bounds.grow(MARGIN)
	var source: NavigationMeshSourceGeometryData3D = NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(mesh, source, map)
	_add_ground(source, map, mesh.filter_baking_aabb)
	NavigationServer3D.bake_from_source_geometry_data_async(mesh, source, _on_baked.bind(mesh))


## The parser skips infinite planes, and the town stands on one.
static func _add_ground(source: NavigationMeshSourceGeometryData3D, map: Node3D, bounds: AABB) -> void:
	for collision: CollisionShape3D in map.find_children("*", "CollisionShape3D", true, false):
		if collision.shape is not WorldBoundaryShape3D:
			continue
		var height: float = collision.global_position.y
		var near: Vector3 = Vector3(bounds.position.x, height, bounds.position.z)
		var far: Vector3 = Vector3(bounds.end.x, height, bounds.end.z)
		var right: Vector3 = Vector3(far.x, height, near.z)
		var left: Vector3 = Vector3(near.x, height, far.z)
		source.add_faces([near, right, far, near, far, left], Transform3D.IDENTITY)


func _on_baked(mesh: NavigationMesh) -> void:
	navigation_mesh = mesh
	# The server takes the region in with its next update.
	await get_tree().physics_frame
	await get_tree().physics_frame
	is_ready = true


## Empty if there is no way.
func find_path(from: Vector3, to: Vector3) -> PackedVector3Array:
	if not is_ready:
		return []
	var path: PackedVector3Array = NavigationServer3D.map_get_path(get_navigation_map(), from, to, true)
	return path if not path.is_empty() and path[-1].distance_to(to) < REACHED else PackedVector3Array()


func get_closest(point: Vector3) -> Vector3:
	return NavigationServer3D.map_get_closest_point(get_navigation_map(), point) if is_ready else point


## Whether somebody can stand there without falling off or into something.
func is_walkable(point: Vector3) -> bool:
	var closest: Vector3 = get_closest(point)
	return Vector2(closest.x - point.x, closest.z - point.z).length() < 0.25 and absf(closest.y - point.y) < 0.8


## A path to a random place up to `radius` from `center`.
func find_random_path(from: Vector3, center: Vector3, radius: float) -> PackedVector3Array:
	for attempt: int in TRIES:
		var offset: Vector2 = Vector2.from_angle(randf() * TAU) * radius * sqrt(randf())
		var path: PackedVector3Array = find_path(from, get_closest(center + Vector3(offset.x, 0.0, offset.y)))
		if path.size() > 1:
			return path
	return []
