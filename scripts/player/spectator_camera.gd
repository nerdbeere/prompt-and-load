class_name SpectatorCamera
extends Camera3D
## Follows a living teammate while the local player is out for the rest of the round.
## Firing switches to the next one. The player's own camera takes over again on respawn.

signal target_changed(player_name: String)

## Long enough to see your own fall.
const DELAY: float = 1.5
const OFFSET: Vector3 = Vector3(0.45, 0.45, 2.9)
const SMOOTHING: float = 9.0

var arena: MatchArena

var _target: Player
var _dead_for: float = 0.0
var _view: Vector2 = Vector2.ZERO


func _process(delta: float) -> void:
	var own: Player = arena.get_player(multiplayer.get_unique_id())
	if own == null or own.alive or not WeaponMaster.teams.is_active:
		_dead_for = 0.0
		_target = null
		return
	_dead_for += delta
	if _dead_for < DELAY:
		return
	if not is_instance_valid(_target) or not _target.alive or Input.is_action_just_pressed("fire"):
		_target = _find_next(own)
		if _target == null:
			return
		_view = Vector2(_target.net_yaw, _target.net_pitch)
		target_changed.emit(NetworkManager.get_player_name(_target.peer_id))
	current = true
	var weight: float = 1.0 - exp(-SMOOTHING * delta)
	_view = Vector2(lerp_angle(_view.x, _target.net_yaw, weight), lerpf(_view.y, _target.net_pitch, weight))
	var facing: Basis = Basis.from_euler(Vector3(_view.y, _view.x, 0.0))
	var head: Vector3 = _target.get_global_transform_interpolated().origin + Player.EYE_HEIGHT + Vector3.DOWN * _target.get_drop()
	var place: Vector3 = head + facing * OFFSET
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(head, place, ShotSimulator.WORLD_LAYER)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		place = head.lerp(hit["position"], 0.9)
	global_transform = Transform3D(facing, place)


## Teammates first; when none are left there is nothing to give away.
func _find_next(own: Player) -> Player:
	var living: Array[Player] = arena.get_players().filter(func(player: Player) -> bool: return player.alive)
	var mates: Array[Player] = living.filter(func(player: Player) -> bool: return WeaponMaster.teams.are_teammates(own.peer_id, player.peer_id))
	var choices: Array[Player] = living if mates.is_empty() else mates
	return null if choices.is_empty() else choices[(choices.find(_target) + 1) % choices.size()]
