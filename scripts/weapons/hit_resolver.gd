class_name HitResolver
extends Node3D
## Server: turns hits into damage, elements, blasts, lightning, black holes and shoves.
## Every peer: draws them.

const KNOCKBACK_SPEED: float = 12.0
const KNOCKBACK_LIFT: float = 5.0
const BLAST_PUSH: float = 6.5
## Share of the damage at the centre and at the edge of a blast.
const SPLASH_AT_CENTER: float = 0.75
const SPLASH_AT_EDGE: float = 0.25
## Standing in your own blast pushes you but does no damage. That is what rocket jumps are for.
const SELF_PUSH: float = 11.0
const CHAIN_RANGE: float = 9.0
const CHAIN_JUMPS: int = 3
const CHAIN_DAMAGE: float = 0.5
const HOLE_TIME: float = 1.6
const HOLE_RANGE: float = 7.5
const HOLE_PULL: float = 2.6
const HOLE_INTERVAL: float = 0.1
const LIFE_STEAL: float = 0.35
const SHAKE_DISTANCE: float = 15.0


class BlackHole:
	var position: Vector3
	var shot: Shot
	var ends_at: float
	var next_pull_at: float


var arena: MatchArena

var _holes: Array[BlackHole] = []


## Server only. `direction` is the way the shot was travelling.
func hit_player(victim: Player, shot: Shot, amount: float, point: Vector3, direction: Vector3, is_headshot: bool) -> void:
	# No harm to spectators, and nothing new happens to anybody between rounds.
	var share: float = WeaponMaster.rules.get_damage_share(shot.shooter_id, victim.peer_id)
	if share <= 0.0 or WeaponMaster.phase != WeaponMaster.Phase.PLAYING:
		return
	var shooter: Player = arena.get_player(shot.shooter_id)
	if shot.element != "none" and share >= 1.0:
		victim.afflict(shot)
	victim.apply_damage(amount * share, shot, point - direction, point, is_headshot)
	if shot.impact == "knockback" and share >= 1.0:
		victim.push(Vector3(direction.x, 0.0, direction.z).normalized() * KNOCKBACK_SPEED + Vector3.UP * KNOCKBACK_LIFT)
	if shooter == null or not shooter.alive or not WeaponMaster.is_enemy(shot.shooter_id, victim.peer_id):
		return
	if shot.weapon.quirk == "life_steal":
		shooter.heal(amount * LIFE_STEAL)
	elif shot.weapon.quirk == "hits_refund_ammo":
		shooter.refund_ammo(shot, 2 if is_headshot else 1)


## Server only. What happens where a shot ends, besides hurting the player it hit.
func resolve_impact(shot: Shot, point: Vector3, normal: Vector3, direct_victim: Player) -> void:
	match shot.impact:
		"explode", "sticky":
			explode(shot, point + normal * 0.1, direct_victim)
		"chain":
			_chain(shot, point + normal * 0.1, direct_victim)
		"black_hole":
			_open_black_hole(shot, point + normal * 0.9)


## Server only.
func explode(shot: Shot, center: Vector3, direct_victim: Player) -> void:
	for peer: int in WeaponMaster.ready_peers:
		_show_explosion.rpc_id(peer, center, shot.blast_radius, shot.element)
	for player: Player in arena.get_players():
		if not player.alive or player == direct_victim or not WeaponMaster.can_hurt(shot.shooter_id, player.peer_id):
			continue
		var chest: Vector3 = player.get_chest()
		var distance: float = maxf(center.distance_to(chest) - 0.5, 0.0)
		if distance > shot.blast_radius or not arena.shots.has_clear_path(center, chest):
			continue
		var closeness: float = 1.0 - distance / shot.blast_radius
		var away: Vector3 = (center.direction_to(chest) + Vector3.UP * 0.6).normalized()
		if player.peer_id == shot.shooter_id:
			player.push(away * SELF_PUSH * maxf(closeness, 0.4))
			continue
		player.push(away * BLAST_PUSH * closeness * WeaponMaster.rules.get_damage_share(shot.shooter_id, player.peer_id))
		hit_player(player, _without_impact(shot), shot.damage * lerpf(SPLASH_AT_EDGE, SPLASH_AT_CENTER, closeness), chest, center.direction_to(chest), false)
	# Last, so that a wall still protects whoever stood behind it from the blast that breaks it.
	arena.destruction.blast(center, shot.blast_radius, shot)


func _physics_process(_delta: float) -> void:
	if not multiplayer.is_server():
		return
	var now: float = Time.get_ticks_msec() / 1000.0
	for index: int in range(_holes.size() - 1, -1, -1):
		var hole: BlackHole = _holes[index]
		if now >= hole.ends_at:
			_holes.remove_at(index)
			hole.shot.blast_radius = 3.0
			explode(hole.shot, hole.position, null)
		elif now >= hole.next_pull_at:
			hole.next_pull_at = now + HOLE_INTERVAL
			_pull(hole)


func _pull(hole: BlackHole) -> void:
	for player: Player in arena.get_players():
		var chest: Vector3 = player.get_chest()
		var distance: float = chest.distance_to(hole.position)
		if player.alive and distance < HOLE_RANGE and distance > 0.4 \
				and WeaponMaster.is_enemy(hole.shot.shooter_id, player.peer_id):
			player.push(chest.direction_to(hole.position) * HOLE_PULL * lerpf(1.0, 0.4, distance / HOLE_RANGE) + Vector3.UP * 0.7)


func _open_black_hole(shot: Shot, position_: Vector3) -> void:
	var hole: BlackHole = BlackHole.new()
	hole.position = position_
	hole.shot = shot
	hole.ends_at = Time.get_ticks_msec() / 1000.0 + HOLE_TIME
	_holes.append(hole)
	for peer: int in WeaponMaster.ready_peers:
		_show_black_hole.rpc_id(peer, position_)


func _chain(shot: Shot, start: Vector3, first_victim: Player) -> void:
	var struck: Array[Player] = []
	if first_victim != null:
		struck.append(first_victim)
	var points: PackedVector3Array = [start]
	var weaker: Shot = _without_impact(shot.weaken(CHAIN_DAMAGE))
	for jump: int in CHAIN_JUMPS:
		var next: Player = arena.find_nearest_enemy(points[-1], shot.shooter_id, CHAIN_RANGE, struck)
		if next == null:
			break
		struck.append(next)
		var chest: Vector3 = next.get_chest()
		points.append(chest)
		hit_player(next, weaker, weaker.damage, chest, points[-2].direction_to(chest), false)
	if points.size() < 2:
		return
	for peer: int in WeaponMaster.ready_peers:
		_show_lightning.rpc_id(peer, points)


## So that a blast does not set off further blasts.
static func _without_impact(shot: Shot) -> Shot:
	var plain: Shot = shot.weaken(1.0)
	plain.impact = "none"
	return plain


@rpc("authority", "call_local", "reliable")
func _show_explosion(center: Vector3, radius: float, element: String) -> void:
	arena.effects.explosion(center, radius, WeaponData.ELEMENT_COLORS[element])
	_shake_view(center, 0.5)


@rpc("authority", "call_local", "reliable")
func _show_black_hole(center: Vector3) -> void:
	arena.effects.black_hole(center, HOLE_TIME)
	_shake_view(center, 0.25)


@rpc("authority", "call_local", "reliable")
func _show_lightning(points: PackedVector3Array) -> void:
	for index: int in range(1, points.size()):
		arena.effects.lightning(points[index - 1], points[index])


func _shake_view(center: Vector3, strength: float) -> void:
	var viewer: Player = arena.get_player(multiplayer.get_unique_id())
	if viewer != null:
		viewer.add_shake(maxf(1.0 - viewer.global_position.distance_to(center) / SHAKE_DISTANCE, 0.0) * strength)
