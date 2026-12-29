class_name ShotSimulator
extends Node3D
## Flies every shot. All peers move the same projectiles, but only the server decides what they
## hit and tells the others how each one ended.

enum Surface { NONE, WORLD, BODY, HEAD }

const WORLD_LAYER: int = 1
const PLAYER_LAYER: int = 2
const MAX_RANGE: float = 200.0
const HEAD_CENTER: Vector3 = Vector3(0.0, 1.66, 0.0)
const HEAD_RADIUS: float = 0.24
const BODY_RADIUS: float = 0.38

const TRACER_SPEED: float = 320.0
const TRACER_LENGTH: float = 9.0
## A beam is a white core in a coloured glow that burns out in place.
const BEAM_TIME: float = 0.13
const BEAM_CORE: float = 0.035
const BEAM_GLOW: float = 0.1
const BEAM_GLOW_OPACITY: float = 0.5
const TRACER_POOL_SIZE: int = 128
const PROJECTILE_POOL_SIZE: int = 96
const TRAIL_INTERVAL: float = 0.03
## Time a projectile takes to drift from the muzzle onto the crosshair line.
const MUZZLE_BLEND_TIME: float = 0.12

const LIFETIME: float = 5.0
const HITSCAN_BOUNCES: int = 3
const PROJECTILE_BOUNCES: int = 5
const RICOCHET_SEEK_RANGE: float = 25.0
const HOMING_RANGE: float = 35.0
## Radians per second.
const HOMING_TURN: float = 3.6
const HOMING_MAX_SPEED: float = 42.0
const LOB_GRAVITY: float = 20.0
const LOB_LIFT: float = 4.5
const LOB_MAX_SPEED: float = 30.0
const BOOMERANG_TURN_AT: float = 0.65
const BOOMERANG_MAX_SPEED: float = 34.0
const GROWTH_PER_SECOND: float = 2.4
const SPLIT_AT: float = 0.2
const SPLINTERS: int = 5
const SPLINTER_DAMAGE: float = 0.4
const SPLINTER_SPREAD: float = 7.0
const FUSE_TIME: float = 1.1
## Beyond their range hitscan shots end here, as a multiple of it, and projectiles fall to the ground.
const HITSCAN_REACH: float = 2.5
const SPENT_GRAVITY: float = 26.0
const SPENT_DRAG: float = 1.8
const THROWN_GUN_SPEED: float = 24.0


class Projectile:
	var id: int
	var shot: Shot
	var flight: String
	var mesh: MeshInstance3D
	var position: Vector3
	var velocity: Vector3
	var muzzle_offset: Vector3
	var age: float = 0.0
	var travelled: float = 0.0
	var bounces_left: int = PROJECTILE_BOUNCES
	var next_trail_at: float = 0.0
	var returning: bool = false
	## Seconds until a stuck shot goes off; negative while it flies.
	var fuse: float = -1.0
	var stuck_to: Player = null
	var stuck_offset: Vector3
	## Clients: it hit something here, and the server's verdict is on its way.
	var waiting: float = -1.0
	## Server: a boomerang hits everybody once per direction.
	var already_hit: Array[Player] = []
	var is_thrown_gun: bool = false
	var spin: float = 0.0


class Tracer:
	var mesh: MeshInstance3D
	var from: Vector3
	var direction: Vector3
	var length: float
	var travelled: float
	var delay: float
	var width: float
	## Seconds a beam has left; 0 for tracers that fly.
	var beam_left: float = 0.0


var arena: MatchArena

var _tracers: Array[Tracer] = []
var _next_tracer: int = 0
var _free_meshes: Array[MeshInstance3D] = []
var _projectiles: Dictionary[int, Projectile] = {}
var _next_id: int = 0
var _bolt_mesh: SphereMesh = SphereMesh.new()


func _ready() -> void:
	var tracer_mesh: BoxMesh = BoxMesh.new()
	tracer_mesh.size = Vector3.ONE
	for index: int in TRACER_POOL_SIZE:
		var tracer: Tracer = Tracer.new()
		tracer.mesh = _create_pooled_mesh(tracer_mesh)
		tracer.mesh.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		_tracers.append(tracer)
	_bolt_mesh.radius = 0.11
	_bolt_mesh.height = 0.22
	_bolt_mesh.radial_segments = 7
	_bolt_mesh.rings = 3
	for index: int in PROJECTILE_POOL_SIZE:
		_free_meshes.append(_create_pooled_mesh(_bolt_mesh))


#region Firing (server)

## `charge` is 0..1 for charge weapons and 1 for all others.
func fire(shooter: Player, weapon: WeaponData, weapon_tier: int, origin: Vector3, direction: Vector3, spread: float, charge: float, is_last_shot: bool) -> void:
	var shot: Shot = Shot.create(weapon, weapon_tier, shooter.peer_id)
	if weapon.fire_mode == "charge":
		shot.damage *= lerpf(0.4, 2.5, charge)
		shot.size *= lerpf(0.6, 1.8, charge)
	if is_last_shot and weapon.quirk == "big_last_shot":
		shot.damage *= 3.0
		shot.size *= 3.0
		if shot.impact == "none":
			shot.impact = "explode"
			shot.blast_radius = 3.0
	# First of all, because a kill puts the next weapon into the hands and this one would stay silent.
	for peer: int in WeaponMaster.ready_peers:
		_show_shot.rpc_id(peer, shooter.peer_id)
	var directions: PackedVector3Array = []
	for pellet: int in weapon.pellets:
		directions.append(_spread_direction(direction, spread))
	if weapon.is_hitscan():
		_fire_hitscan(shooter, shot, origin, directions)
	else:
		_launch(shot, origin, directions, weapon.projectile_speed, weapon.flight, false, shooter.get_muzzle_position() - origin)


## Tediore style: the fuller the magazine, the bigger the bang.
func throw_gun(shooter: Player, weapon: WeaponData, weapon_tier: int, origin: Vector3, direction: Vector3, ammo_share: float) -> void:
	var shot: Shot = Shot.create(weapon, weapon_tier, shooter.peer_id)
	shot.damage = lerpf(45.0, 120.0, ammo_share)
	shot.size = 1.0
	shot.impact = "explode"
	shot.blast_radius = 3.5
	_launch(shot, origin, [direction], THROWN_GUN_SPEED, "lobbed", true, Vector3.ZERO)


func _fire_hitscan(shooter: Player, shot: Shot, origin: Vector3, directions: PackedVector3Array) -> void:
	var paths: Array[PackedVector3Array] = []
	var normals: PackedVector3Array = []
	var surfaces: PackedByteArray = []
	var hits: Array[Dictionary] = []
	## What it did to the world: [physics hit, damage].
	var dents: Array[Array] = []
	for pellet_direction: Vector3 in directions:
		var path: PackedVector3Array = [origin]
		var direction: Vector3 = pellet_direction
		var bounces: int = HITSCAN_BOUNCES if shot.weapon.flight == "ricochet" else 0
		var excluded: Array[RID] = [shooter.get_rid()]
		var travelled: float = 0.0
		var reach: float = minf(MAX_RANGE, shot.weapon.effective_range * HITSCAN_REACH)
		while true:
			var from: Vector3 = path[-1]
			var hit: Dictionary = _raycast(from, from + direction * maxf(reach - travelled, 0.1), WORLD_LAYER | PLAYER_LAYER, excluded)
			if hit.is_empty():
				path.append(from + direction * maxf(reach - travelled, 0.1))
				normals.append(Vector3.UP)
				surfaces.append(Surface.NONE)
				break
			var victim: Player = hit["collider"] as Player
			path.append(hit["position"])
			travelled += from.distance_to(hit["position"])
			if victim == null and bounces > 0:
				bounces -= 1
				dents.append([hit, shot.damage * Destruction.BOUNCE_FACTOR])
				direction = _bounce(direction, hit["normal"], hit["position"], shot.shooter_id)
				path[-1] += hit["normal"] * 0.02
				continue
			if victim == null:
				dents.append([hit, shot.damage * shot.weapon.get_falloff(travelled)])
			var is_headshot: bool = victim != null and _crosses_head(from, direction, victim)
			normals.append(hit["normal"])
			surfaces.append((Surface.HEAD if is_headshot else Surface.BODY) if victim != null else Surface.WORLD)
			hits.append({"victim": victim, "point": hit["position"], "normal": hit["normal"], "direction": direction, "head": is_headshot, "falloff": shot.weapon.get_falloff(travelled)})
			break
		paths.append(path)
	for peer: int in WeaponMaster.ready_peers:
		_show_hitscan.rpc_id(peer, shot.shooter_id, shot.element, shot.size, shot.weapon.fire_mode == "beam", paths, normals, surfaces)
	_deal_hitscan_damage(shot, hits)
	for dent: Array in dents:
		arena.destruction.hit(dent[0], shot, dent[1])


## Pellets that hit the same player count as one hit. Only the first pellet triggers the impact.
func _deal_hitscan_damage(shot: Shot, hits: Array[Dictionary]) -> void:
	var totals: Dictionary[Player, float] = {}
	var best: Dictionary[Player, Dictionary] = {}
	for hit: Dictionary in hits:
		var victim: Player = hit["victim"]
		if victim == null:
			continue
		totals[victim] = totals.get(victim, 0.0) + shot.damage * hit["falloff"] * (shot.weapon.headshot_multiplier if hit["head"] else 1.0)
		if not best.has(victim) or hit["head"]:
			best[victim] = hit
	for victim: Player in totals:
		var hit: Dictionary = best[victim]
		arena.hits.hit_player(victim, shot.fade(hit["falloff"]), totals[victim], hit["point"], hit["direction"], hit["head"])
	if shot.impact != "none" and not hits.is_empty():
		arena.hits.resolve_impact(shot.fade(hits[0]["falloff"]), hits[0]["point"], hits[0]["normal"], hits[0]["victim"])


func _launch(shot: Shot, origin: Vector3, directions: PackedVector3Array, speed: float, flight: String, is_thrown_gun: bool, muzzle_offset: Vector3) -> void:
	var first_id: int = _next_id
	_next_id += directions.size()
	for peer: int in WeaponMaster.ready_peers:
		if peer != multiplayer.get_unique_id():
			_show_launch.rpc_id(peer, first_id, shot.shooter_id, shot.weapon_tier, shot.element, shot.size, origin, directions, speed, flight, is_thrown_gun)
	_add_projectiles(first_id, shot, origin, directions, speed, flight, is_thrown_gun, muzzle_offset)

#endregion

#region Flight (every peer)

func _add_projectiles(first_id: int, shot: Shot, origin: Vector3, directions: PackedVector3Array, speed: float, flight: String, is_thrown_gun: bool, muzzle_offset: Vector3) -> void:
	for index: int in directions.size():
		if _free_meshes.is_empty():
			_remove(_projectiles.values()[0])
		var projectile: Projectile = Projectile.new()
		projectile.id = first_id + index
		projectile.shot = shot
		projectile.flight = flight
		projectile.is_thrown_gun = is_thrown_gun
		projectile.position = origin
		projectile.muzzle_offset = muzzle_offset
		var capped: float = speed
		match flight:
			"homing":
				capped = minf(speed, HOMING_MAX_SPEED)
			"boomerang":
				capped = minf(speed, BOOMERANG_MAX_SPEED)
			"lobbed":
				capped = minf(speed, LOB_MAX_SPEED)
		projectile.velocity = directions[index] * capped
		if flight == "lobbed":
			projectile.velocity.y += LOB_LIFT
		projectile.mesh = _free_meshes.pop_back()
		_dress(projectile)
		projectile.mesh.global_position = origin + muzzle_offset
		projectile.mesh.visible = true
		projectile.mesh.reset_physics_interpolation()
		_projectiles[projectile.id] = projectile


## A bolt of light, a burger, or the gun itself.
func _dress(projectile: Projectile) -> void:
	var mesh: MeshInstance3D = projectile.mesh
	var weapon: WeaponData = projectile.shot.weapon
	if projectile.is_thrown_gun:
		mesh.mesh = WeaponBuilder.assemble(weapon).mesh
		mesh.material_override = WeaponBuilder.create_material(weapon, false)
	elif not weapon.ammo_model.is_empty():
		mesh.mesh = WeaponLibrary.get_instance().props[weapon.ammo_model]
		mesh.material_override = WeaponView.create_prop_material()
	else:
		mesh.mesh = _bolt_mesh
		mesh.material_override = _create_glow_material(_get_color(weapon, projectile.shot.element))


func _process(delta: float) -> void:
	for tracer: Tracer in _tracers:
		if tracer.mesh.visible or tracer.delay > 0.0:
			_step_tracer(tracer, delta)


func _physics_process(delta: float) -> void:
	for projectile: Projectile in _projectiles.values():
		# A blast earlier in this loop may already have removed it.
		if _projectiles.has(projectile.id):
			_step_projectile(projectile, delta)


func _step_projectile(projectile: Projectile, delta: float) -> void:
	projectile.age += delta
	if projectile.waiting >= 0.0:
		projectile.waiting += delta
		if projectile.waiting > 0.5:
			_remove(projectile)
		return
	if projectile.fuse >= 0.0:
		_step_fuse(projectile, delta)
		return
	_steer(projectile, delta)
	var target: Vector3 = projectile.position + projectile.velocity * delta
	if _collide(projectile, target):
		return
	projectile.position = target
	if multiplayer.is_server():
		if projectile.flight == "splitting" and projectile.age >= SPLIT_AT:
			_split(projectile)
			return
		if projectile.age > LIFETIME:
			_end(projectile, projectile.position, Vector3.UP, Surface.NONE, null)
			return
	_draw_projectile(projectile, delta)


func _steer(projectile: Projectile, delta: float) -> void:
	projectile.travelled += projectile.velocity.length() * delta
	# Boomerangs turn back on their own and lobbed shots fall anyway.
	if projectile.travelled > projectile.shot.range_left and projectile.flight not in ["boomerang", "lobbed"]:
		projectile.velocity *= exp(-SPENT_DRAG * delta)
		projectile.velocity.y -= SPENT_GRAVITY * delta
		return
	match projectile.flight:
		"lobbed":
			projectile.velocity.y -= LOB_GRAVITY * delta
		"homing":
			var target: Player = arena.find_nearest_enemy(projectile.position, projectile.shot.shooter_id, minf(HOMING_RANGE, projectile.shot.range_left), [], projectile.velocity.normalized())
			if target != null:
				var wanted: Vector3 = projectile.position.direction_to(target.get_chest())
				var speed: float = projectile.velocity.length()
				var angle: float = projectile.velocity.angle_to(wanted)
				if angle > 0.001:
					projectile.velocity = projectile.velocity.normalized().slerp(wanted, minf(HOMING_TURN * delta / angle, 1.0)) * speed
		"boomerang":
			if projectile.age >= BOOMERANG_TURN_AT and not projectile.returning:
				projectile.returning = true
				projectile.already_hit.clear()
			var shooter: Player = arena.get_player(projectile.shot.shooter_id)
			if projectile.returning and shooter != null:
				var home: Vector3 = shooter.global_position + Vector3.UP * 1.2
				projectile.velocity = projectile.velocity.lerp(projectile.position.direction_to(home) * BOOMERANG_MAX_SPEED, 1.0 - exp(-7.0 * delta))


## Returns true when the projectile stopped, bounced or ended in this step.
func _collide(projectile: Projectile, target: Vector3) -> bool:
	var victim: Player = _find_player_on_path(projectile, target)
	var world: Dictionary = _raycast(projectile.position, target, WORLD_LAYER, [])
	if victim != null:
		var axis: Vector3 = victim.global_position
		var closest: PackedVector3Array = Geometry3D.get_closest_points_between_segments(projectile.position, target, axis + Vector3.UP * 0.3, axis + Vector3.UP * (1.7 - victim.get_drop()))
		var point: Vector3 = closest[0]
		if world.is_empty() or projectile.position.distance_squared_to(point) < projectile.position.distance_squared_to(world["position"]):
			return _hit_player(projectile, victim, point)
	if world.is_empty():
		if projectile.returning and multiplayer.is_server():
			var shooter: Player = arena.get_player(projectile.shot.shooter_id)
			if shooter == null or projectile.position.distance_to(shooter.global_position + Vector3.UP * 1.2) < 1.2:
				_end(projectile, projectile.position, Vector3.UP, Surface.NONE, null)
				return true
		return false

	var point: Vector3 = world["position"]
	var normal: Vector3 = world["normal"]
	if projectile.flight == "ricochet" and projectile.bounces_left > 0:
		projectile.bounces_left -= 1
		if multiplayer.is_server():
			arena.destruction.hit(world, projectile.shot, projectile.shot.damage * Destruction.BOUNCE_FACTOR)
		projectile.position = point + normal * 0.05
		projectile.velocity = _bounce(projectile.velocity.normalized(), normal, projectile.position, projectile.shot.shooter_id) * projectile.velocity.length()
		projectile.muzzle_offset = Vector3.ZERO
		arena.effects.bounce(point, normal)
		return true
	if projectile.flight == "boomerang" and not projectile.returning:
		projectile.returning = true
		projectile.already_hit.clear()
		projectile.position = point + normal * 0.1
		projectile.velocity = normal * 4.0
		return true
	if not multiplayer.is_server():
		projectile.waiting = 0.0
		projectile.mesh.visible = false
		return true
	if projectile.shot.impact == "sticky":
		_stick(projectile, point + normal * 0.05, null)
	else:
		arena.destruction.hit(world, projectile.shot, projectile.shot.damage * _get_growth(projectile) * _get_falloff(projectile))
		_end(projectile, point, normal, Surface.WORLD, null)
	return true


func _hit_player(projectile: Projectile, victim: Player, point: Vector3) -> bool:
	var pierces: bool = projectile.flight == "boomerang"
	if not multiplayer.is_server():
		if not pierces:
			projectile.waiting = 0.0
			projectile.mesh.visible = false
		return not pierces
	var direction: Vector3 = projectile.velocity.normalized()
	var is_headshot: bool = point.y > victim.get_head().y - HEAD_RADIUS
	var amount: float = projectile.shot.damage * _get_growth(projectile)
	if is_headshot:
		amount *= projectile.shot.weapon.headshot_multiplier
	if projectile.shot.impact == "sticky":
		arena.hits.hit_player(victim, HitResolver._without_impact(projectile.shot), 5.0, point, direction, false)
		_stick(projectile, point, victim)
		return true
	var falloff: float = _get_falloff(projectile)
	projectile.already_hit.append(victim)
	arena.hits.hit_player(victim, projectile.shot.fade(falloff), amount * falloff, point, direction, is_headshot)
	if pierces:
		return false
	_end(projectile, point, -direction, Surface.HEAD if is_headshot else Surface.BODY, victim)
	return true


func _find_player_on_path(projectile: Projectile, target: Vector3) -> Player:
	var radius: float = BODY_RADIUS + 0.1 * projectile.shot.size * _get_growth(projectile)
	var nearest: Player = null
	var nearest_distance: float = INF
	for player: Player in arena.get_players():
		if not player.alive or player.peer_id == projectile.shot.shooter_id or player in projectile.already_hit:
			continue
		var feet: Vector3 = player.global_position
		var closest: PackedVector3Array = Geometry3D.get_closest_points_between_segments(projectile.position, target, feet + Vector3.UP * 0.3, feet + Vector3.UP * (1.7 - player.get_drop()))
		# Somebody close behind a thin wall is near enough, but the wall is in between.
		if closest[0].distance_to(closest[1]) <= radius and has_clear_path(closest[0], closest[1]):
			var distance: float = projectile.position.distance_to(closest[0])
			if distance < nearest_distance:
				nearest = player
				nearest_distance = distance
	return nearest


func _step_fuse(projectile: Projectile, delta: float) -> void:
	projectile.fuse -= delta
	if projectile.stuck_to != null:
		if is_instance_valid(projectile.stuck_to):
			projectile.position = projectile.stuck_to.global_position + projectile.stuck_offset
		else:
			projectile.stuck_to = null
	projectile.mesh.global_position = projectile.position
	projectile.mesh.scale = Vector3.ONE * _get_mesh_scale(projectile) * (1.0 + 0.35 * absf(sin(projectile.age * projectile.age * 9.0)))
	if projectile.fuse < 0.0:
		projectile.fuse = 0.0
		if multiplayer.is_server():
			_end(projectile, projectile.position, Vector3.UP, Surface.NONE, null)


func _draw_projectile(projectile: Projectile, delta: float) -> void:
	var blend: float = clampf(1.0 - projectile.age / MUZZLE_BLEND_TIME, 0.0, 1.0)
	var shown: Vector3 = projectile.position + projectile.muzzle_offset * blend
	var tumbles: bool = projectile.is_thrown_gun or projectile.flight in ["boomerang", "lobbed"]
	projectile.spin += delta * (16.0 if tumbles else 5.0)
	var facing: Basis = _basis_facing(projectile.velocity.normalized())
	facing = facing.rotated(facing.x if projectile.is_thrown_gun or projectile.flight == "lobbed" else (Vector3.UP if tumbles else facing.z), projectile.spin)
	projectile.mesh.global_transform = Transform3D(facing.scaled_local(Vector3.ONE * _get_mesh_scale(projectile)), shown)
	if projectile.age >= projectile.next_trail_at:
		projectile.next_trail_at = projectile.age + TRAIL_INTERVAL
		var smokes: bool = projectile.shot.weapon.impact == "explode" and projectile.shot.element == "none"
		arena.effects.projectile_trail(shown, ArenaEffects.SMOKE if smokes else _get_color(projectile.shot.weapon, projectile.shot.element), projectile.shot.size * _get_growth(projectile))


func _split(projectile: Projectile) -> void:
	var direction: Vector3 = projectile.velocity.normalized()
	var directions: PackedVector3Array = []
	for index: int in SPLINTERS:
		directions.append(_spread_direction(direction, SPLINTER_SPREAD))
	var splinter: Shot = projectile.shot.weaken(SPLINTER_DAMAGE)
	splinter.size *= 0.6
	splinter.range_left = maxf(splinter.range_left - projectile.travelled, 1.0)
	_launch(splinter, projectile.position, directions, projectile.velocity.length(), "straight", false, Vector3.ZERO)
	for peer: int in WeaponMaster.ready_peers:
		_show_end.rpc_id(peer, projectile.id, projectile.position, direction, Surface.NONE)


func _stick(projectile: Projectile, point: Vector3, victim: Player) -> void:
	for peer: int in WeaponMaster.ready_peers:
		_show_stuck.rpc_id(peer, projectile.id, point, victim.peer_id if victim != null else 0)


## Server only: the one place where a projectile's fate is sealed.
func _end(projectile: Projectile, point: Vector3, normal: Vector3, surface: Surface, victim: Player) -> void:
	for peer: int in WeaponMaster.ready_peers:
		_show_end.rpc_id(peer, projectile.id, point, normal, surface)
	if surface != Surface.NONE or projectile.fuse >= 0.0:
		var falloff: float = _get_falloff(projectile)
		var shot: Shot = projectile.shot.weaken(_get_growth(projectile) * falloff).fade(falloff)
		arena.hits.resolve_impact(shot, point, normal, victim)


func _remove(projectile: Projectile) -> void:
	projectile.mesh.visible = false
	_free_meshes.append(projectile.mesh)
	_projectiles.erase(projectile.id)

#endregion

#region News from the server

@rpc("authority", "call_local", "reliable")
func _show_shot(shooter_id: int) -> void:
	var shooter: Player = arena.get_player(shooter_id)
	if shooter != null:
		shooter.play_shot_feedback()


@rpc("authority", "call_local", "reliable")
func _show_hitscan(shooter_id: int, element: String, size: float, is_beam: bool, paths: Array[PackedVector3Array], normals: PackedVector3Array, surfaces: PackedByteArray) -> void:
	var shooter: Player = arena.get_player(shooter_id)
	if shooter == null:
		return
	var color: Color = _get_color(shooter.weapon, element)
	if is_beam and element == "none":
		color = Color.from_hsv(shooter.weapon.color_accent.h, 0.85, 1.0)
	var width: float = 0.028 * size
	for index: int in paths.size():
		var path: PackedVector3Array = paths[index]
		path[0] = shooter.get_muzzle_position()
		var delay: float = 0.0
		for corner: int in range(1, path.size()):
			if is_beam:
				_show_beam(path[corner - 1], path[corner], Color.WHITE, BEAM_CORE * size, 1.0)
				_show_beam(path[corner - 1], path[corner], color, BEAM_GLOW * size, BEAM_GLOW_OPACITY)
			else:
				_show_tracer(path[corner - 1], path[corner], color, width, delay)
			delay += path[corner - 1].distance_to(path[corner]) / TRACER_SPEED
			if corner < path.size() - 1:
				arena.effects.bounce(path[corner], path[corner].direction_to(path[corner + 1]))
		_show_surface_hit(surfaces[index], path[-1], normals[index], color)
		if is_beam and surfaces[index] != Surface.NONE:
			arena.effects.beam_end(path[-1], color)


@rpc("authority", "call_remote", "reliable")
func _show_launch(first_id: int, shooter_id: int, weapon_tier: int, element: String, size: float, origin: Vector3, directions: PackedVector3Array, speed: float, flight: String, is_thrown_gun: bool) -> void:
	if weapon_tier < 0 or weapon_tier >= WeaponMaster.weapon_ladder.size():
		return
	var shot: Shot = Shot.create(WeaponMaster.weapon_ladder[weapon_tier], weapon_tier, shooter_id)
	shot.element = element
	shot.size = size
	var shooter: Player = arena.get_player(shooter_id)
	var is_splinter: bool = shot.weapon.flight == "splitting" and flight == "straight"
	var muzzle_offset: Vector3 = shooter.get_muzzle_position() - origin if shooter != null and not is_thrown_gun and not is_splinter else Vector3.ZERO
	_add_projectiles(first_id, shot, origin, directions, speed, flight, is_thrown_gun, muzzle_offset)


@rpc("authority", "call_local", "reliable")
func _show_stuck(id: int, point: Vector3, victim_id: int) -> void:
	if not _projectiles.has(id):
		return
	var projectile: Projectile = _projectiles[id]
	projectile.waiting = -1.0
	projectile.position = point
	projectile.fuse = FUSE_TIME
	projectile.stuck_to = arena.get_player(victim_id)
	if projectile.stuck_to != null:
		projectile.stuck_offset = point - projectile.stuck_to.global_position
	projectile.mesh.visible = true
	Sfx.play_at(&"stick", point, -2.0)


@rpc("authority", "call_local", "reliable")
func _show_end(id: int, point: Vector3, normal: Vector3, surface: Surface) -> void:
	if not _projectiles.has(id):
		return
	var projectile: Projectile = _projectiles[id]
	_show_surface_hit(surface, point, normal, _get_color(projectile.shot.weapon, projectile.shot.element))
	if not projectile.shot.weapon.ammo_model.is_empty() and surface != Surface.NONE and not projectile.is_thrown_gun:
		Sfx.play_at(&"splat", point, -4.0)
	_remove(projectile)


func _show_surface_hit(surface: Surface, point: Vector3, normal: Vector3, color: Color) -> void:
	match surface:
		Surface.WORLD:
			arena.effects.impact_world(point, normal, color)
		Surface.BODY:
			arena.effects.impact_body(point, normal, color)
		Surface.HEAD:
			arena.effects.impact_head(point)

#endregion

## What a straight line through the world hits first, or nothing.
func cast(from: Vector3, to: Vector3) -> Dictionary:
	return _raycast(from, to, WORLD_LAYER, [])


## What is in front of somebody's eyes: a wall or another player.
func look(viewer: Player, from: Vector3, direction: Vector3) -> Dictionary:
	return _raycast(from, from + direction * MAX_RANGE, WORLD_LAYER | PLAYER_LAYER, [viewer.get_rid()])


func has_clear_path(from: Vector3, to: Vector3) -> bool:
	return _raycast(from, to, WORLD_LAYER, []).is_empty()


## Ricochets lean towards somebody they can reach, like a Jakobs crit would.
func _bounce(direction: Vector3, normal: Vector3, from: Vector3, shooter_id: int) -> Vector3:
	var target: Player = arena.find_nearest_enemy(from, shooter_id, RICOCHET_SEEK_RANGE, [])
	if target != null:
		var wanted: Vector3 = from.direction_to(target.get_chest())
		if wanted.dot(normal) > 0.05 and has_clear_path(from + normal * 0.05, target.get_chest()):
			return wanted
	return direction.bounce(normal).normalized()


func _raycast(from: Vector3, to: Vector3, mask: int, excluded: Array[RID]) -> Dictionary:
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, to, mask, excluded)
	# A shot that bounced in a corner can start inside the next wall. Without this it would not
	# notice that wall at all and fly on through it.
	query.hit_from_inside = true
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty() and (hit["normal"] as Vector3).is_zero_approx():
		hit["normal"] = to.direction_to(from)
	return hit


static func _crosses_head(from: Vector3, direction: Vector3, victim: Player) -> bool:
	var head: Vector3 = victim.get_head()
	var along: float = (head - from).dot(direction)
	return along > 0.0 and (from + direction * along).distance_to(head) <= HEAD_RADIUS


## Lobbed shots keep their punch: hitting anything far away with one is hard enough.
static func _get_falloff(projectile: Projectile) -> float:
	if projectile.flight in ["boomerang", "lobbed"]:
		return 1.0
	var range_: float = projectile.shot.range_left
	return clampf(remap(projectile.travelled, range_, range_ * 2.0, 1.0, WeaponData.FAR_DAMAGE), WeaponData.FAR_DAMAGE, 1.0)


static func _get_growth(projectile: Projectile) -> float:
	return 1.0 + projectile.age * GROWTH_PER_SECOND if projectile.flight == "growing" else 1.0


static func _get_mesh_scale(projectile: Projectile) -> float:
	if projectile.is_thrown_gun:
		return 1.0
	var base: float = 0.42 if not projectile.shot.weapon.ammo_model.is_empty() else 1.0
	return base * projectile.shot.size * _get_growth(projectile)


static func _get_color(weapon: WeaponData, element: String) -> Color:
	return WeaponData.ELEMENT_COLORS[element] if element != "none" else weapon.color_accent.lerp(WeaponData.ELEMENT_COLORS["none"], 0.6)


func _show_tracer(from: Vector3, to: Vector3, color: Color, width: float, delay: float) -> void:
	var length: float = from.distance_to(to)
	if length < 0.3:
		return
	var tracer: Tracer = _tracers[_next_tracer]
	_next_tracer = (_next_tracer + 1) % TRACER_POOL_SIZE
	tracer.from = from
	tracer.direction = (to - from) / length
	tracer.length = length
	tracer.travelled = 0.0
	tracer.beam_left = 0.0
	tracer.delay = delay
	tracer.width = width
	_paint_tracer(tracer, color, 1.0)
	tracer.mesh.visible = false
	_step_tracer(tracer, 0.012)


func _show_beam(from: Vector3, to: Vector3, color: Color, width: float, opacity: float) -> void:
	var length: float = from.distance_to(to)
	if length < 0.1:
		return
	var tracer: Tracer = _tracers[_next_tracer]
	_next_tracer = (_next_tracer + 1) % TRACER_POOL_SIZE
	tracer.from = from
	tracer.direction = (to - from) / length
	tracer.length = length
	tracer.delay = 0.0
	tracer.width = width
	tracer.beam_left = BEAM_TIME
	_paint_tracer(tracer, color, opacity)
	tracer.mesh.visible = true
	_step_beam(tracer, 0.0)


func _step_beam(tracer: Tracer, delta: float) -> void:
	tracer.beam_left -= delta
	if tracer.beam_left <= 0.0:
		tracer.mesh.visible = false
		return
	var width: float = tracer.width * sqrt(tracer.beam_left / BEAM_TIME)
	tracer.mesh.global_transform = Transform3D(_basis_facing(tracer.direction).scaled_local(Vector3(width, width, tracer.length)), tracer.from + tracer.direction * tracer.length * 0.5)


static func _paint_tracer(tracer: Tracer, color: Color, opacity: float) -> void:
	var material: StandardMaterial3D = tracer.mesh.material_override
	material.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED if opacity >= 1.0 else BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(color, opacity)
	material.emission = color


## A streak that leaves the muzzle, travels, and shrinks into the point it hits.
func _step_tracer(tracer: Tracer, delta: float) -> void:
	if tracer.beam_left > 0.0:
		_step_beam(tracer, delta)
		return
	if tracer.delay > 0.0:
		tracer.delay -= delta
		return
	tracer.travelled += TRACER_SPEED * delta
	var head: float = minf(tracer.travelled, tracer.length)
	var tail: float = maxf(tracer.travelled - TRACER_LENGTH, 0.0)
	if tail >= tracer.length:
		tracer.mesh.visible = false
		return
	tracer.mesh.visible = true
	var streak: Basis = _basis_facing(tracer.direction).scaled_local(Vector3(tracer.width, tracer.width, maxf(head - tail, 0.01)))
	tracer.mesh.global_transform = Transform3D(streak, tracer.from + tracer.direction * (head + tail) * 0.5)


func _create_pooled_mesh(mesh: Mesh) -> MeshInstance3D:
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = _create_glow_material(Color.WHITE)
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.visible = false
	add_child(instance)
	return instance


static func _create_glow_material(color: Color) -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 1.6
	return material


static func _basis_facing(direction: Vector3) -> Basis:
	return Basis.looking_at(direction, Vector3.RIGHT if absf(direction.y) > 0.99 else Vector3.UP)


## Uniform over the disc of the spread cone.
static func _spread_direction(direction: Vector3, spread_degrees: float) -> Vector3:
	var radius: float = tan(deg_to_rad(spread_degrees)) * sqrt(randf())
	var angle: float = randf() * TAU
	return (_basis_facing(direction) * Vector3(cos(angle) * radius, sin(angle) * radius, -1.0)).normalized()
