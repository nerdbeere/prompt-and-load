class_name BotBrain
extends RefCounted
## Plays one bot, on the server. It only knows what somebody in its place could know: what is in
## view, what it hears and what hits it. It needs time to react, its aim is off by an error that
## shrinks the longer it follows somebody, and it moves and fires through the same rules as players.

enum Skill { EASY, NORMAL, HARD }

const SKILL_NAMES: Array[String] = ["Easy", "Normal", "Hard"]
## reaction: seconds until a new enemy is noticed. error: degrees the aim is off at first.
## turn: radians per second. smoothing: how directly the aim goes where it should.
## agility: how much it dodges. headshots: share of attacks that go for the head.
## pause: seconds between bursts and single shots, on top of what the weapon needs. burst: how long
## it holds the trigger. grenades: chance per second to throw one when it makes sense. focus: share of the error left once it has followed somebody for a while.
const SKILLS: Array[Dictionary] = [
	{"reaction": 1.0, "error": 9.5, "turn": 3.0, "smoothing": 5.0, "agility": 0.25, "headshots": 0.0, "pause": 0.9, "burst": 0.5, "focus": 0.85, "sight": 30.0, "grenades": 0.2},
	{"reaction": 0.6, "error": 6.2, "turn": 5.5, "smoothing": 8.0, "agility": 0.6, "headshots": 0.06, "pause": 0.5, "burst": 0.65, "focus": 0.65, "sight": 50.0, "grenades": 0.45},
	{"reaction": 0.22, "error": 1.6, "turn": 11.0, "smoothing": 16.0, "agility": 1.0, "headshots": 0.35, "pause": 0.06, "burst": 1.5, "focus": 0.35, "sight": 80.0, "grenades": 0.8},
]
const THINK_INTERVAL: float = 0.1
## Cosine of half the field of view.
const VIEW_CONE: float = 0.42
## Nobody gets closer than this unnoticed, whichever way the bot looks.
const NEARBY: float = 3.5
const HEARING_RANGE: float = 32.0
const MEMORY_TIME: float = 7.0
## Seconds of steady following until the aim is as good as it gets.
const FOCUS_TIME: float = 1.6
const ERROR_INTERVAL: Vector2 = Vector2(0.25, 0.6)
## Share of the error added per metre per second the enemy moves sideways.
const ERROR_PER_SPEED: float = 0.1
const WAYPOINT_REACHED: float = 0.55
const REPATH_INTERVAL: float = 0.7
const STUCK_TIME: float = 0.7
const STUCK_DISTANCE: float = 0.35
const PATROL_RADIUS: float = 16.0
const COVER_RADIUS: float = 9.0
const COVER_TRIES: int = 10
const BURST_TIME: Vector2 = Vector2(0.35, 0.9)
## Metres an enemy may be away for an empty gun to be swapped for the melee weapon.
const PANIC_RANGE: float = 4.0
const TIDY_RELOAD_TIME: float = 1.3
const SAFE_CIRCLE_SHARE: float = 0.75
const GRENADE_RANGE: Vector2 = Vector2(6.5, 19.0)
const GRENADE_AIM_STEPS: int = 24
const FOOD_PAUSE: Vector2 = Vector2(4.0, 11.0)
const FOOD_ERROR: float = 0.07

var player: Player
var arena: MatchArena

var _skill: Dictionary
var _next_think_at: float = 0.0
# Who it fights.
var _target: Player = null
var _sees_target: bool = false
var _seen_since: float = 0.0
var _last_seen_at: float = -INF
var _last_seen: Vector3 = Vector3.ZERO
var _target_velocity: Vector3 = Vector3.ZERO
var _aims_at_head: bool = false
## Somewhere something happened, and until when that is interesting.
var _clue: Vector3 = Vector3.ZERO
var _clue_until: float = 0.0
# Aim, as (pitch, yaw) in radians.
var _error: Vector2 = Vector2.ZERO
var _error_goal: Vector2 = Vector2.ZERO
var _next_error_at: float = 0.0
var _kick: float = 0.0
var _idle_yaw: float = 0.0
var _next_glance_at: float = 0.0
# Trigger.
var _burst_until: float = 0.0
var _hold_fire_until: float = 0.0
var _burst_left: int = 0
var _charging_since: float = 0.0
# Legs.
var _path: PackedVector3Array = []
var _path_index: int = 0
var _next_path_at: float = 0.0
var _strafe: float = 1.0
var _next_strafe_at: float = 0.0
var _is_ducking: bool = false
var _is_hiding: bool = false
var _stuck_since: float = 0.0
var _stuck_place: Vector3 = Vector3.ZERO
var _next_throw_at: float = 0.0
## The grenade it has made up its mind about, and whether it runs from it.
var _judged_grenade: int = 0
var _flees_grenade: bool = false


func _init(new_player: Player) -> void:
	player = new_player
	arena = player.arena
	_skill = SKILLS[WeaponMaster.rules.bot_skill]
	_next_throw_at = _now() + randf_range(FOOD_PAUSE.x, FOOD_PAUSE.y)


## After a respawn everything is new.
func reset() -> void:
	_target = null
	_sees_target = false
	_last_seen_at = -INF
	_clue_until = 0.0
	_error = Vector2.ZERO
	_kick = 0.0
	_burst_left = 0
	_charging_since = 0.0
	_is_hiding = false
	_path = []
	_stuck_since = _now()
	_idle_yaw = player.net_yaw


#region What it notices

## Something hit it: that tells roughly where from.
func on_hurt(source: Vector3, attacker: Player) -> void:
	if attacker == null or not WeaponMaster.is_enemy(player.peer_id, attacker.peer_id):
		return
	if _sees_target and randf() < 0.7:
		return
	_clue = attacker.net_position if source.distance_to(attacker.net_position) < 3.0 else source
	_clue_until = _now() + MEMORY_TIME
	_idle_yaw = _get_yaw_to(_clue)
	_next_glance_at = _now() + 1.0


## A shot was fired somewhere.
func on_noise(place: Vector3, maker: Player) -> void:
	if _sees_target or not WeaponMaster.is_enemy(player.peer_id, maker.peer_id):
		return
	var distance: float = player.net_position.distance_to(place)
	if distance > HEARING_RANGE or randf() > 1.2 - distance / HEARING_RANGE:
		return
	# The ears are less exact than the eyes.
	var blur: float = distance * 0.15
	_clue = place + Vector3(randf_range(-blur, blur), 0.0, randf_range(-blur, blur))
	_clue_until = _now() + MEMORY_TIME


func _look_around() -> void:
	var now: float = _now()
	var best: Player = null
	var best_score: float = INF
	for other: Player in arena.get_players():
		if not other.alive or not WeaponMaster.is_enemy(player.peer_id, other.peer_id) or not _can_see(other):
			continue
		# Rather the one it already fights, and rather somebody who is nearly dead.
		var score: float = player.net_position.distance_to(other.net_position) * lerpf(0.6, 1.0, other.health / WeaponMaster.rules.health)
		if other == _target:
			score *= 0.6
		if score < best_score:
			best = other
			best_score = score
	if best == null:
		_sees_target = false
		if _target != null and (not is_instance_valid(_target) or not _target.alive or now - _last_seen_at > MEMORY_TIME):
			_target = null
		return
	if best != _target or not _sees_target:
		if best != _target or now - _last_seen_at > 1.0:
			_seen_since = now
			_aims_at_head = randf() < _skill["headshots"]
			_next_error_at = 0.0
		_target = best
		_sees_target = true
	_last_seen = best.net_position
	_last_seen_at = now


func _can_see(other: Player) -> bool:
	var eyes: Vector3 = _get_eyes()
	var chest: Vector3 = other.get_chest()
	var distance: float = eyes.distance_to(chest)
	if distance > _skill["sight"]:
		return false
	if distance > NEARBY and other != _target and _get_facing().dot(eyes.direction_to(chest)) < VIEW_CONE:
		return false
	return arena.shots.has_clear_path(eyes, chest) or arena.shots.has_clear_path(eyes, other.get_head())


## It has to see somebody for a moment before it can do something about it.
func _has_reacted() -> bool:
	return _sees_target and _now() - _seen_since >= _skill["reaction"]

#endregion

## Every physics tick while a round runs.
func act(delta: float) -> void:
	var now: float = _now()
	if _target != null and not is_instance_valid(_target):
		_target = null
		_sees_target = false
	if now >= _next_think_at:
		_next_think_at = now + THINK_INTERVAL * randf_range(0.8, 1.2)
		_look_around()
		_plan()
		_consider_grenade()
	player.intent.clear()
	_aim(delta)
	_walk()
	_use_weapon(delta)


#region Legs

## Decides where to go. Runs a few times a second.
func _plan() -> void:
	var now: float = _now()
	var state: WeaponState = player.get_weapon_state()
	_choose_slot(state)
	state = player.get_weapon_state()
	if _is_in_danger():
		_go_to(Vector3.ZERO, true)
		return
	if _sees_target:
		# Nobody likes to reload in the open.
		if state.reloading and not _is_hiding and randf() < _skill["agility"]:
			_is_hiding = _run_for_cover()
		elif not state.reloading:
			_is_hiding = false
		if not _is_hiding and _target.net_position.distance_to(player.net_position) > _get_reach() * 1.15:
			_go_to(_target.net_position)
		elif not _is_hiding:
			_path = []
		return
	_is_hiding = _is_hiding and state.reloading and not _path.is_empty()
	if _is_hiding:
		return
	if not state.weapon.is_melee() and not state.reloading and state.ammo < state.weapon.magazine_size * 0.6 and now - _last_seen_at > TIDY_RELOAD_TIME:
		player.bot_reload(_get_facing())
	if _target != null:
		if player.net_position.distance_to(_last_seen) < 1.5:
			_target = null
		else:
			_go_to(_last_seen)
	elif now < _clue_until:
		if player.net_position.distance_to(_clue) < 2.5:
			_clue_until = 0.0
		else:
			_go_to(_clue)
	elif _path.is_empty():
		_patrol()


## Nothing going on, so it wanders to where the others roughly are. That keeps a match alive.
func _patrol() -> void:
	if _now() < _next_path_at:
		return
	_next_path_at = _now() + REPATH_INTERVAL
	var enemies: Array[Player] = arena.get_players().filter(func(other: Player) -> bool: return other.alive and WeaponMaster.is_enemy(player.peer_id, other.peer_id))
	if enemies.is_empty():
		return
	enemies.sort_custom(func(a: Player, b: Player) -> bool: return a.net_position.distance_squared_to(player.net_position) < b.net_position.distance_squared_to(player.net_position))
	var somebody: Player = enemies[mini(randi() % 3, enemies.size() - 1)]
	_set_path(arena.bot_navigation.find_random_path(player.net_position, somebody.net_position, PATROL_RADIUS))


func _is_in_danger() -> bool:
	if not arena.circle.visible:
		return false
	return Vector2(player.net_position.x, player.net_position.z).length() > arena.circle.get_radius() * SAFE_CIRCLE_SHARE


func _go_to(place: Vector3, is_urgent: bool = false) -> void:
	if _now() < _next_path_at and not _path.is_empty():
		return
	_next_path_at = _now() + REPATH_INTERVAL * randf_range(0.8, 1.3)
	var navigation: BotNavigation = arena.bot_navigation
	var path: PackedVector3Array = navigation.find_path(player.net_position, navigation.get_closest(place))
	if path.size() < 2:
		path = navigation.find_random_path(player.net_position, place, 6.0)
	if path.size() < 2 and not is_urgent:
		_target = null if not _sees_target else _target
		_clue_until = 0.0
	_set_path(path)


func _set_path(path: PackedVector3Array) -> void:
	_path = path
	_path_index = 1


## The nearest place the enemy cannot see.
func _run_for_cover() -> bool:
	var navigation: BotNavigation = arena.bot_navigation
	var threat: Vector3 = _target.get_head()
	for attempt: int in COVER_TRIES:
		var offset: Vector2 = Vector2.from_angle(randf() * TAU) * randf_range(2.0, COVER_RADIUS)
		var place: Vector3 = navigation.get_closest(player.net_position + Vector3(offset.x, 0.0, offset.y))
		if arena.shots.has_clear_path(threat, place + Vector3.UP * 1.2):
			continue
		var path: PackedVector3Array = navigation.find_path(player.net_position, place)
		if path.size() > 1 and _get_length(path) < COVER_RADIUS * 1.8:
			_set_path(path)
			return true
	return false


func _walk() -> void:
	var intent: PlayerIntent = player.intent
	var direction: Vector3 = _follow_path()
	var escape: Vector3 = _flee()
	if not escape.is_zero_approx():
		direction = escape
	elif direction.is_zero_approx() and _sees_target:
		direction = _dance()
	intent.move = direction
	if direction.is_zero_approx():
		_stuck_since = _now()
		_stuck_place = player.net_position
		return
	var facing: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, player.net_yaw)
	intent.is_forward = facing.dot(direction) > 0.75
	intent.sprint = not escape.is_zero_approx() or not _path.is_empty() and (not _sees_target or _is_hiding or player.weapon.is_melee())
	_get_unstuck()


## Away from a live grenade it has noticed, or out of the flames.
func _flee() -> Vector3:
	var place: Vector3 = player.net_position
	var threat: Dictionary = arena.grenades.find_threat(player, 6.0)
	var source: Vector3
	if not threat.is_empty():
		if threat["id"] != _judged_grenade:
			_judged_grenade = threat["id"]
			_flees_grenade = randf() < 0.35 + 0.6 * _skill["agility"]
		source = threat["position"]
	if threat.is_empty() or not _flees_grenade:
		source = arena.grenades.find_fire(place)
		if not source.is_finite():
			return Vector3.ZERO
	var away: Vector3 = Vector3(place.x - source.x, 0.0, place.z - source.z).normalized()
	for turn: float in [0.0, 0.7, -0.7, 1.4, -1.4]:
		var direction: Vector3 = away.rotated(Vector3.UP, turn)
		if not direction.is_zero_approx() and arena.bot_navigation.is_walkable(place + direction * 0.8):
			return direction
	return Vector3.ZERO


func _follow_path() -> Vector3:
	while _path_index < _path.size():
		var step: Vector3 = _path[_path_index] - player.net_position
		var reached: float = WAYPOINT_REACHED if _path_index < _path.size() - 1 else 0.8
		if Vector2(step.x, step.z).length() > reached:
			return Vector3(step.x, 0.0, step.z).normalized()
		_path_index += 1
	_path = []
	return Vector3.ZERO


## Strafes around the enemy at the distance the weapon likes.
func _dance() -> Vector3:
	var now: float = _now()
	if now >= _next_strafe_at:
		_next_strafe_at = now + randf_range(0.45, 1.5)
		_strafe = -_strafe if randf() < 0.7 else _strafe
		if randf() > _skill["agility"]:
			_strafe = 0.0
		elif _strafe == 0.0:
			_strafe = 1.0 if randf() < 0.5 else -1.0
		var distance_now: float = player.net_position.distance_to(_last_seen)
		_is_ducking = distance_now > 7.0 and randf() < 0.2 * _skill["agility"]
		if distance_now < 14.0 and not _is_ducking and randf() < 0.22 * _skill["agility"]:
			player.intent.jump = true
	player.intent.crouch = _is_ducking and not player.weapon.is_melee()
	var to_enemy: Vector3 = _last_seen - player.net_position
	to_enemy.y = 0.0
	var distance: float = to_enemy.length()
	if distance < 0.01:
		return Vector3.ZERO
	to_enemy /= distance
	var wish: float = _get_reach()
	var approach: float = clampf((distance - wish) / maxf(wish * 0.3, 1.0), -1.0, 1.0)
	var direction: Vector3 = (to_enemy * approach + to_enemy.cross(Vector3.UP) * _strafe).limit_length(1.0)
	if direction.length() < 0.15:
		return Vector3.ZERO
	if not arena.bot_navigation.is_walkable(player.net_position + direction.normalized() * 0.7):
		# A wall or an edge: the other way.
		_strafe = -_strafe
		_next_strafe_at = maxf(_next_strafe_at, now + 0.3)
		return to_enemy * maxf(approach, 0.0) if arena.bot_navigation.is_walkable(player.net_position + to_enemy * 0.7) else Vector3.ZERO
	return direction


## The distance it wants to fight at.
func _get_reach() -> float:
	var held: WeaponData = player.weapon
	if held.is_melee():
		return held.reach * 0.6
	return clampf(held.effective_range * 0.5, 4.5, 26.0)


func _get_unstuck() -> void:
	var now: float = _now()
	if player.net_position.distance_to(_stuck_place) > STUCK_DISTANCE:
		_stuck_place = player.net_position
		_stuck_since = now
	elif now - _stuck_since > STUCK_TIME:
		_stuck_since = now
		player.intent.jump = true
		_strafe = -_strafe
		if not _path.is_empty():
			_set_path(arena.bot_navigation.find_random_path(player.net_position, player.net_position, 5.0))
			_next_path_at = now + REPATH_INTERVAL


static func _get_length(path: PackedVector3Array) -> float:
	var length: float = 0.0
	for index: int in range(1, path.size()):
		length += path[index - 1].distance_to(path[index])
	return length

#endregion

#region Aim

func _aim(delta: float) -> void:
	var now: float = _now()
	_kick = lerpf(_kick, 0.0, 1.0 - exp(-Player.RECOIL_RECOVERY * delta))
	var wanted: Vector2 = Vector2(0.0, _idle_yaw)
	if _sees_target and _has_reacted():
		_update_error(now)
		_error = _error.lerp(_error_goal, 1.0 - exp(-5.0 * delta))
		wanted = _get_angles_to(_get_aim_point()) + _error
	elif _target != null and now - _last_seen_at < 2.5:
		# It expects them to come back out where they went.
		wanted = _get_angles_to(_last_seen + Vector3.UP * 1.3)
	elif now >= _next_glance_at:
		_idle_yaw = _choose_idle_yaw(now)
		wanted.y = _idle_yaw
	var weight: float = 1.0 - exp(-_skill["smoothing"] * delta)
	var limit: float = _skill["turn"] * delta
	player.net_yaw = wrapf(player.net_yaw + clampf(angle_difference(player.net_yaw, wanted.y) * weight, -limit, limit), -PI, PI)
	var pitch: float = player.net_pitch + clampf((wanted.x + _kick - player.net_pitch) * weight, -limit, limit)
	player.net_pitch = clampf(pitch, -Player.MAX_PITCH, Player.MAX_PITCH)


## While walking it looks where it goes, and now and then over its shoulder.
func _choose_idle_yaw(now: float) -> float:
	if _path_index < _path.size():
		var ahead: Vector3 = _path[mini(_path_index + 1, _path.size() - 1)]
		_next_glance_at = now + 0.12
		if randf() < 0.012:
			_next_glance_at = now + randf_range(0.35, 0.7)
			return player.net_yaw + randf_range(-1.7, 1.7)
		return _get_yaw_to(ahead) if player.net_position.distance_to(ahead) > 0.6 else player.net_yaw
	_next_glance_at = now + randf_range(0.6, 1.6)
	return _get_yaw_to(_clue) if now < _clue_until else player.net_yaw + randf_range(-1.4, 1.4)


func _update_error(now: float) -> void:
	if now < _next_error_at:
		return
	_next_error_at = now + randf_range(ERROR_INTERVAL.x, ERROR_INTERVAL.y)
	var focus: float = clampf((now - _seen_since - _skill["reaction"]) / FOCUS_TIME, 0.0, 1.0)
	var sideways: Vector3 = _target.velocity - _target.velocity.project(_get_eyes().direction_to(_target.get_chest()))
	var size: float = _skill["error"] * lerpf(1.0, _skill["focus"], focus) * (1.0 + sideways.length() * ERROR_PER_SPEED)
	if player.has_status(StatusEffects.Flag.SHOCKED):
		size *= 2.0
	_error_goal = Vector2.from_angle(randf() * TAU) * deg_to_rad(size) * sqrt(randf())
	# Too high or too low is a rarer mistake than too far left or right.
	_error_goal.x *= 0.6


## Ahead of somebody who runs, above somebody far away.
func _get_aim_point() -> Vector3:
	var held: WeaponData = player.weapon
	var point: Vector3 = _target.get_head() if _aims_at_head and not held.is_melee() else _target.get_chest()
	_target_velocity = _target_velocity.lerp(_target.velocity, 0.2)
	if held.is_melee() or held.is_hitscan():
		return point
	var speed: float = held.projectile_speed
	match held.flight:
		"homing":
			speed = minf(speed, ShotSimulator.HOMING_MAX_SPEED)
		"boomerang":
			speed = minf(speed, ShotSimulator.BOOMERANG_MAX_SPEED)
		"lobbed":
			speed = minf(speed, ShotSimulator.LOB_MAX_SPEED)
	var time: float = minf(_get_eyes().distance_to(point) / speed, 1.2)
	point += Vector3(_target_velocity.x, 0.0, _target_velocity.z) * time * 0.85
	if held.flight == "lobbed":
		point.y += 0.5 * ShotSimulator.LOB_GRAVITY * time * time - ShotSimulator.LOB_LIFT * time
	if held.blast_radius > 0.0 and held.flight != "homing" and _target.velocity.y > -1.0:
		# Rockets go to the feet.
		point.y -= 0.6
	return point


func _get_angles_to(point: Vector3) -> Vector2:
	var direction: Vector3 = _get_eyes().direction_to(point)
	return Vector2(asin(clampf(direction.y, -1.0, 1.0)), atan2(-direction.x, -direction.z))


func _get_yaw_to(point: Vector3) -> float:
	return atan2(player.net_position.x - point.x, player.net_position.z - point.z)


func _get_eyes() -> Vector3:
	return player.net_position + Player.EYE_HEIGHT + Vector3.DOWN * player.get_drop()


func _get_facing() -> Vector3:
	return Basis.from_euler(Vector3(player.net_pitch, player.net_yaw, 0.0)) * Vector3.FORWARD

#endregion

#region Trigger

func _choose_slot(state: WeaponState) -> void:
	var distance: float = player.net_position.distance_to(_target.net_position) if _sees_target else INF
	if player.slot == Player.Slot.GUN:
		var is_out: bool = state.ammo == 0 or state.reloading
		if is_out and distance < PANIC_RANGE and randf() < 0.35 * (0.4 + _skill["agility"]):
			player.bot_select_slot(Player.Slot.MELEE)
	elif distance > PANIC_RANGE * 1.6:
		player.bot_select_slot(Player.Slot.GUN)


## Good for somebody who has just gone behind a corner, or who stands far enough away.
func _consider_grenade() -> void:
	if player.grenades_left <= 0 or _target == null or not is_instance_valid(_target) or not _target.alive:
		return
	if (_sees_target and not _has_reacted()) or _now() - _last_seen_at > 3.0 or randf() > _skill["grenades"] * THINK_INTERVAL:
		return
	var distance: float = player.net_position.distance_to(_last_seen)
	if distance < GRENADE_RANGE.x or distance > GRENADE_RANGE.y:
		return
	for mate: Player in arena.get_players():
		if mate != player and mate.alive and WeaponMaster.teams.are_teammates(player.peer_id, mate.peer_id) and mate.net_position.distance_to(_last_seen) < 6.0:
			return
	var blur: float = _skill["error"] * 0.25
	var direction: Vector3 = _aim_throw(_last_seen + Vector3(randf_range(-blur, blur), 0.0, randf_range(-blur, blur)))
	# Not against the wall right in front of it.
	if arena.shots.has_clear_path(_get_eyes(), _get_eyes() + direction * 2.5):
		player.bot_throw_grenade(direction)


## The flattest throw that comes down where it should, a little short because it rolls on.
func _aim_throw(place: Vector3) -> Vector3:
	var eyes: Vector3 = _get_eyes()
	var flat: Vector3 = Vector3(place.x - eyes.x, 0.0, place.z - eyes.z)
	var distance: float = flat.length() * 0.88
	var drop: float = place.y - eyes.y
	flat = flat.normalized()
	var best: Vector3 = flat
	var best_miss: float = INF
	for step: int in GRENADE_AIM_STEPS:
		var pitch: float = lerpf(-0.7, 0.75, float(step) / (GRENADE_AIM_STEPS - 1))
		var direction: Vector3 = flat * cos(pitch) + Vector3.UP * sin(pitch)
		var velocity: Vector3 = Grenades.get_velocity(direction)
		var time: float = distance / Vector2(velocity.x, velocity.z).length()
		var miss: float = absf(velocity.y * time - 0.5 * Grenades.GRAVITY * time * time - drop)
		if miss < best_miss:
			best_miss = miss
			best = direction
	return best


func _use_weapon(delta: float) -> void:
	var now: float = _now()
	var state: WeaponState = player.get_weapon_state()
	state.update(now)
	if state.ammo == 0 and not state.reloading:
		player.bot_reload(_get_facing())
		_burst_left = 0
		_charging_since = 0.0
	var may_fire: bool = _sees_target and _has_reacted() and not state.reloading and _is_on_target()
	var distance: float = player.net_position.distance_to(_last_seen)
	player.intent.aim = _sees_target and not state.weapon.is_melee() and not state.reloading and distance > (4.0 if state.weapon.is_scoped() else 9.0)
	if state.weapon.is_melee():
		if may_fire and distance < state.weapon.reach + 0.3 and now >= _hold_fire_until and state.is_ready(now):
			_hold_fire_until = now + _skill["pause"]
			player.bot_fire(_get_facing(), 0.0)
		return
	if state.weapon.fire_mode == "charge":
		_use_charge(now, state, may_fire)
		return
	if state.weapon.fire_mode == "burst" and _burst_left > 0:
		player.intent.fire = true
		if state.is_ready(now):
			_burst_left -= 1
			_shoot(state)
		return
	if not may_fire or now < _hold_fire_until:
		return
	player.intent.fire = true
	if not state.is_ready(now):
		return
	if state.weapon.is_automatic():
		# Far away it fires in bursts, so that the aim can settle.
		if now >= _burst_until:
			_burst_until = now + randf_range(BURST_TIME.x, BURST_TIME.y) * _skill["burst"] * (1.8 if distance < 8.0 else 1.0)
		_shoot(state)
		if now + delta >= _burst_until - 0.02:
			_hold_fire_until = now + _skill["pause"] * randf_range(0.7, 1.6)
			_burst_until = 0.0
		return
	if state.weapon.fire_mode == "burst":
		_burst_left = WeaponState.BURST_SIZE - 1
	_shoot(state)
	_hold_fire_until = now + _skill["pause"] * randf_range(0.4, 1.3)


## Pulls back when it sees somebody and lets go once it is worth it.
func _use_charge(now: float, state: WeaponState, may_fire: bool) -> void:
	if not _sees_target or state.reloading or not state.is_ready(now):
		_charging_since = 0.0
		return
	if _charging_since == 0.0:
		_charging_since = now
	player.intent.fire = true
	if may_fire and now - _charging_since >= Player.CHARGE_TIME:
		_charging_since = 0.0
		_shoot(state, 1.0)


func _shoot(state: WeaponState, charge: float = 0.0) -> void:
	player.bot_fire(_get_facing(), charge)
	_kick += deg_to_rad(minf(state.weapon.recoil_kick * Player.RECOIL_STRENGTH, Player.MAX_CLIMB)) * 0.45


## Close enough as far as the bot can tell, in range, and no teammate in between.
func _is_on_target() -> bool:
	var eyes: Vector3 = _get_eyes()
	var held: WeaponData = player.weapon
	var distance: float = eyes.distance_to(_target.get_chest())
	if not held.is_melee() and distance > held.effective_range * 1.8:
		return false
	var angle: float = _get_facing().angle_to(eyes.direction_to(_get_aim_point()))
	if angle > atan(0.55 / maxf(distance, 0.5)) + deg_to_rad(_skill["error"] * 1.2 + held.get_spread(true)):
		return false
	if not WeaponMaster.teams.is_active:
		return true
	for mate: Player in arena.get_players():
		if mate != player and mate.alive and WeaponMaster.teams.are_teammates(player.peer_id, mate.peer_id):
			var to_mate: Vector3 = mate.get_chest() - eyes
			if to_mate.length() < distance and _get_facing().angle_to(to_mate) < atan(0.6 / maxf(to_mate.length(), 0.6)):
				return false
	return true

#endregion

#region In the stands

## Out of the tournament, it still has opinions and vegetables.
func watch(delta: float) -> void:
	var fighters: Array[int] = WeaponMaster.tournament.fighters
	player.intent.clear()
	if fighters.is_empty():
		return
	var victim: Player = arena.get_player(fighters[absi(player.peer_id) % fighters.size()])
	if victim == null:
		return
	var time: float = _get_eyes().distance_to(victim.get_chest()) / CrowdThrows.SPEED
	var point: Vector3 = victim.get_chest() + victim.velocity * time * 0.8 + Vector3.UP * (0.5 * CrowdThrows.GRAVITY * time * time - CrowdThrows.LIFT * time)
	var wanted: Vector2 = _get_angles_to(point)
	var weight: float = 1.0 - exp(-5.0 * delta)
	player.net_yaw = lerp_angle(player.net_yaw, wanted.y, weight)
	player.net_pitch = lerpf(player.net_pitch, wanted.x, weight)
	if WeaponMaster.phase != WeaponMaster.Phase.PLAYING or _now() < _next_throw_at or not victim.alive:
		return
	_next_throw_at = _now() + randf_range(FOOD_PAUSE.x, FOOD_PAUSE.y)
	var direction: Vector3 = _get_facing().rotated(Vector3.UP, randfn(0.0, FOOD_ERROR))
	arena.crowd.throw_food(_get_eyes(), direction)

#endregion

static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0
