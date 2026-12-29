class_name ShotSimulator
extends Node3D
## Resolves shots on the server and draws pooled tracers and projectiles on every peer.
## Projectiles fly on all peers, but only the server's copy deals damage.

enum Surface { NONE, WORLD, BODY }

const WORLD_LAYER: int = 1
const PLAYER_LAYER: int = 2
const MAX_RANGE: float = 200.0
const TRACER_SPEED: float = 320.0
const TRACER_LENGTH: float = 9.0
const TRACER_WIDTH: float = 0.022
const TRACER_POOL_SIZE: int = 96
const PROJECTILE_POOL_SIZE: int = 48
const PROJECTILE_LIFETIME: float = 4.0
const TRAIL_INTERVAL: float = 0.025
## Time a projectile takes to drift from the muzzle onto the crosshair line.
const MUZZLE_BLEND_TIME: float = 0.12
## Splash damage as a share of the weapon's damage: at the centre, and at the edge of the blast.
const SPLASH_AT_CENTER: float = 0.75
const SPLASH_AT_EDGE: float = 0.25
const SHAKE_DISTANCE: float = 14.0


class Projectile:
	var mesh: MeshInstance3D
	var weapon: WeaponData
	var weapon_tier: int
	var shooter_id: int
	var shooter_rid: RID
	var position: Vector3
	var velocity: Vector3
	var muzzle_offset: Vector3
	var age: float = 0.0
	var next_trail_at: float = 0.0


class Tracer:
	var mesh: MeshInstance3D
	var from: Vector3
	var direction: Vector3
	var length: float
	var travelled: float


var arena: MatchArena

var _tracers: Array[Tracer] = []
var _next_tracer: int = 0
var _projectile_meshes: Array[MeshInstance3D] = []
var _projectiles: Array[Projectile] = []


func _ready() -> void:
	var tracer_mesh: BoxMesh = BoxMesh.new()
	tracer_mesh.size = Vector3(TRACER_WIDTH, TRACER_WIDTH, 1.0)
	for index: int in TRACER_POOL_SIZE:
		var tracer: Tracer = Tracer.new()
		tracer.mesh = _create_pooled_mesh(tracer_mesh)
		tracer.mesh.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		_tracers.append(tracer)
	var projectile_mesh: SphereMesh = SphereMesh.new()
	projectile_mesh.radius = 0.11
	projectile_mesh.height = 0.22
	projectile_mesh.radial_segments = 7
	projectile_mesh.rings = 3
	for index: int in PROJECTILE_POOL_SIZE:
		_projectile_meshes.append(_create_pooled_mesh(projectile_mesh))


## Server only. `weapon_tier` travels with the shot so late hits cannot advance a newer weapon.
func fire(shooter: Player, weapon: WeaponData, weapon_tier: int, origin: Vector3, direction: Vector3, aiming: bool) -> void:
	var directions: PackedVector3Array = []
	for pellet: int in weapon.pellets:
		directions.append(_spread_direction(direction, weapon.get_spread(aiming)))
	if not weapon.is_hitscan():
		for peer: int in WeaponMaster.ready_peers:
			_launch_projectiles.rpc_id(peer, shooter.peer_id, weapon_tier, origin, directions)
		return

	var points: PackedVector3Array = []
	var normals: PackedVector3Array = []
	var surfaces: PackedByteArray = []
	var damage_by_victim: Dictionary[Player, float] = {}
	for pellet_direction: Vector3 in directions:
		var target: Vector3 = origin + pellet_direction * MAX_RANGE
		var hit: Dictionary = _raycast(origin, target, WORLD_LAYER | PLAYER_LAYER, [shooter.get_rid()])
		if hit.is_empty():
			points.append(target)
			normals.append(Vector3.UP)
			surfaces.append(Surface.NONE)
			continue
		points.append(hit["position"])
		normals.append(hit["normal"])
		var victim: Player = hit["collider"] as Player
		surfaces.append(Surface.BODY if victim != null else Surface.WORLD)
		if victim != null:
			damage_by_victim[victim] = damage_by_victim.get(victim, 0.0) + weapon.damage
	for peer: int in WeaponMaster.ready_peers:
		_show_hitscan.rpc_id(peer, shooter.peer_id, weapon_tier, points, normals, surfaces)
	for victim: Player in damage_by_victim:
		victim.apply_damage(damage_by_victim[victim], shooter.peer_id, weapon_tier, false, origin)


func has_clear_path(from: Vector3, to: Vector3) -> bool:
	return _raycast(from, to, WORLD_LAYER, []).is_empty()


@rpc("authority", "call_local", "reliable")
func _show_hitscan(shooter_id: int, weapon_tier: int, points: PackedVector3Array, normals: PackedVector3Array, surfaces: PackedByteArray) -> void:
	var shooter: Player = arena.get_player(shooter_id)
	if shooter == null:
		return
	shooter.play_shot_feedback()
	var muzzle: Vector3 = shooter.get_muzzle_position()
	var color: Color = WeaponMaster.weapon_ladder[weapon_tier].color_primary
	for index: int in points.size():
		_show_tracer(muzzle, points[index], color)
		if surfaces[index] == Surface.WORLD:
			arena.effects.impact_world(points[index], normals[index])
		elif surfaces[index] == Surface.BODY:
			arena.effects.impact_body(points[index], normals[index])


@rpc("authority", "call_local", "reliable")
func _launch_projectiles(shooter_id: int, weapon_tier: int, origin: Vector3, directions: PackedVector3Array) -> void:
	var shooter: Player = arena.get_player(shooter_id)
	if shooter == null:
		return
	shooter.play_shot_feedback()
	var weapon: WeaponData = WeaponMaster.weapon_ladder[weapon_tier]
	for direction: Vector3 in directions:
		if _projectile_meshes.is_empty():
			_retire_projectile(0)
		var projectile: Projectile = Projectile.new()
		projectile.mesh = _projectile_meshes.pop_back()
		projectile.weapon = weapon
		projectile.weapon_tier = weapon_tier
		projectile.shooter_id = shooter_id
		projectile.shooter_rid = shooter.get_rid()
		projectile.position = origin
		projectile.velocity = direction * weapon.projectile_speed
		projectile.muzzle_offset = shooter.get_muzzle_position() - origin
		_projectiles.append(projectile)
		_tint(projectile.mesh, weapon.color_primary)
		projectile.mesh.global_basis = _basis_facing(direction).scaled_local(Vector3(0.8, 0.8, 1.7))
		projectile.mesh.global_position = origin + projectile.muzzle_offset
		projectile.mesh.visible = true
		projectile.mesh.reset_physics_interpolation()


func _process(delta: float) -> void:
	for tracer: Tracer in _tracers:
		if tracer.mesh.visible:
			_step_tracer(tracer, delta)


func _physics_process(delta: float) -> void:
	# Backwards, because finished projectiles are removed on the way.
	for index: int in range(_projectiles.size() - 1, -1, -1):
		_step_projectile(index, delta)


func _step_projectile(index: int, delta: float) -> void:
	var projectile: Projectile = _projectiles[index]
	projectile.age += delta
	var next_position: Vector3 = projectile.position + projectile.velocity * delta
	var hit: Dictionary = _raycast(projectile.position, next_position, WORLD_LAYER | PLAYER_LAYER, [projectile.shooter_rid])
	if not hit.is_empty() or projectile.age > PROJECTILE_LIFETIME:
		_retire_projectile(index)
		if not hit.is_empty():
			_land_projectile(projectile, hit)
		return
	projectile.position = next_position
	var blend: float = clampf(1.0 - projectile.age / MUZZLE_BLEND_TIME, 0.0, 1.0)
	projectile.mesh.global_position = next_position + projectile.muzzle_offset * blend
	if projectile.age >= projectile.next_trail_at:
		projectile.next_trail_at = projectile.age + TRAIL_INTERVAL
		var color: Color = ArenaEffects.SMOKE if projectile.weapon.blast_radius > 0.0 else projectile.weapon.color_primary
		arena.effects.projectile_trail(projectile.mesh.global_position, color)


func _land_projectile(projectile: Projectile, hit: Dictionary) -> void:
	var victim: Player = hit["collider"] as Player
	var point: Vector3 = hit["position"]
	var radius: float = projectile.weapon.blast_radius
	if radius > 0.0:
		arena.effects.explosion(point, radius)
		var local_player: Player = arena.get_player(multiplayer.get_unique_id())
		if local_player != null:
			var closeness: float = 1.0 - local_player.global_position.distance_to(point) / SHAKE_DISTANCE
			local_player.add_shake(maxf(closeness, 0.0) * 0.8)
	elif victim != null:
		arena.effects.impact_body(point, hit["normal"])
	else:
		arena.effects.impact_world(point, hit["normal"])
	if not multiplayer.is_server():
		return
	if victim != null:
		victim.apply_damage(projectile.weapon.damage, projectile.shooter_id, projectile.weapon_tier, false, point - projectile.velocity)
	if radius > 0.0:
		_apply_splash(projectile, point + (hit["normal"] as Vector3) * 0.1, victim)


func _apply_splash(projectile: Projectile, center: Vector3, direct_victim: Player) -> void:
	for player: Player in arena.get_players():
		if player == direct_victim or player.peer_id == projectile.shooter_id or not player.alive:
			continue
		var chest: Vector3 = player.global_position + Vector3.UP * 0.95
		var distance: float = maxf(center.distance_to(chest) - 0.5, 0.0)
		if distance > projectile.weapon.blast_radius or not has_clear_path(center, chest):
			continue
		var share: float = lerpf(SPLASH_AT_CENTER, SPLASH_AT_EDGE, distance / projectile.weapon.blast_radius)
		player.apply_damage(projectile.weapon.damage * share, projectile.shooter_id, projectile.weapon_tier, false, center)


func _retire_projectile(index: int) -> void:
	var projectile: Projectile = _projectiles[index]
	projectile.mesh.visible = false
	_projectile_meshes.append(projectile.mesh)
	_projectiles.remove_at(index)


func _raycast(from: Vector3, to: Vector3, mask: int, excluded: Array[RID]) -> Dictionary:
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, to, mask, excluded)
	return get_world_3d().direct_space_state.intersect_ray(query)


func _show_tracer(from: Vector3, to: Vector3, color: Color) -> void:
	var length: float = from.distance_to(to)
	if length < 1.0:
		return
	var tracer: Tracer = _tracers[_next_tracer]
	_next_tracer = (_next_tracer + 1) % TRACER_POOL_SIZE
	tracer.from = from
	tracer.direction = (to - from) / length
	tracer.length = length
	tracer.travelled = 0.0
	_tint(tracer.mesh, color)
	tracer.mesh.visible = true
	_step_tracer(tracer, 0.012)


## A streak that leaves the muzzle, travels, and shrinks into the point it hits.
func _step_tracer(tracer: Tracer, delta: float) -> void:
	tracer.travelled += TRACER_SPEED * delta
	var head: float = minf(tracer.travelled, tracer.length)
	var tail: float = maxf(tracer.travelled - TRACER_LENGTH, 0.0)
	if tail >= tracer.length:
		tracer.mesh.visible = false
		return
	var streak: Basis = _basis_facing(tracer.direction).scaled_local(Vector3(1.0, 1.0, maxf(head - tail, 0.01)))
	tracer.mesh.global_transform = Transform3D(streak, tracer.from + tracer.direction * (head + tail) * 0.5)


func _create_pooled_mesh(mesh: Mesh) -> MeshInstance3D:
	var instance: MeshInstance3D = MeshInstance3D.new()
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.visible = false
	add_child(instance)
	return instance


static func _tint(instance: MeshInstance3D, color: Color) -> void:
	(instance.material_override as StandardMaterial3D).albedo_color = color.lerp(Color(1.0, 0.9, 0.65), 0.55).lightened(0.2)


static func _basis_facing(direction: Vector3) -> Basis:
	return Basis.looking_at(direction, Vector3.RIGHT if absf(direction.y) > 0.99 else Vector3.UP)


## Uniform over the disc of the spread cone.
static func _spread_direction(direction: Vector3, spread_degrees: float) -> Vector3:
	var radius: float = tan(deg_to_rad(spread_degrees)) * sqrt(randf())
	var angle: float = randf() * TAU
	return (_basis_facing(direction) * Vector3(cos(angle) * radius, sin(angle) * radius, -1.0)).normalized()
