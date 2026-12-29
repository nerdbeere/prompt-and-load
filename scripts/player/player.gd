class_name Player
extends CharacterBody3D
## One combatant. The server owns the node: health, life, weapon and every hit are decided there.
## The owning client predicts its own movement and gun feel and reports its pose, which the
## server checks for speed and then replicates to everybody else.

signal health_changed(health: float)
signal ammo_changed(ammo: int, magazine_size: int)
signal reload_started(duration: float)
signal weapon_changed(weapon: WeaponData)
signal life_changed(alive: bool)
signal hit_confirmed(lethal: bool)
signal damage_taken(source: Vector3, amount: float)

const EYE_HEIGHT: Vector3 = Vector3(0.0, 1.62, 0.0)
const MAX_HEALTH: float = 100.0
const RESPAWN_TIME: float = 2.0
const KILL_HEIGHT: float = -15.0

const WALK_SPEED: float = 6.2
const SPRINT_SPEED: float = 9.0
const AIM_SPEED: float = 3.8
const JUMP_VELOCITY: float = 7.2
const GRAVITY: float = 20.0
const GROUND_ACCELERATION: float = 80.0
const AIR_ACCELERATION: float = 24.0
## Grace periods that make jumps work when the key comes a moment early or late.
const COYOTE_TIME: float = 0.1
const JUMP_BUFFER_TIME: float = 0.12
## A click during the cooldown still fires as soon as the weapon is ready.
const FIRE_BUFFER_TIME: float = 0.16

const MOUSE_SENSITIVITY: float = 0.0022
const MAX_PITCH: float = 1.54
const AIM_TIME: float = 0.13
const SPRINT_BLEND_TIME: float = 0.16
const AIMED_THRESHOLD: float = 0.7
const SPRINT_FOV_BONUS: float = 7.0
const STEP_LENGTH: float = 2.3

const SWAP_LOCK_TIME: float = 0.35
const FIRE_JITTER_TOLERANCE: float = 0.08
const MELEE_RANGE: float = 2.4
const MELEE_COOLDOWN: float = 0.75
const MELEE_DAMAGE: float = 100.0
const MELEE_MIN_DOT: float = 0.6

## The server's speed check: distance refills at this rate, up to the burst that lag may cause.
const MAX_TRAVEL_SPEED: float = 18.0
const MAX_TRAVEL_BURST: float = 6.0
## Physics runs at 120 Hz for responsiveness; the network does not need every tick.
const POSE_INTERVAL: int = 2
const REMOTE_SMOOTHING: float = 25.0
const TELEPORT_DISTANCE: float = 4.0
const TARGET_WALK_SPEED: float = 2.6

## Negative for solo targets.
var peer_id: int = 0
var arena: MatchArena
var character_scene: PackedScene
var controls_enabled: bool = true

# Replicated from the server by %StateSync.
var net_position: Vector3 = Vector3.ZERO
var net_yaw: float = 0.0
var net_pitch: float = 0.0
var health: float = MAX_HEALTH:
	set(value):
		var was_hit: bool = value < health
		health = value
		health_changed.emit(health)
		if was_hit and is_node_ready() and not _is_local:
			_character.flash()
## Sent once with the spawn; later changes arrive through _die and _respawn.
var alive: bool = true

var weapon: WeaponData
var predicted_weapon: WeaponState
## 0 from the hip, 1 down the sights.
var aim_amount: float = 0.0

var _is_local: bool = false
var _look_yaw: float = 0.0
var _look_pitch: float = 0.0
## Recoil and its target, as (pitch, yaw) in radians. The view chases the target, which recovers.
var _recoil: Vector2 = Vector2.ZERO
var _recoil_target: Vector2 = Vector2.ZERO
var _shake: float = 0.0
var _landing_dip: float = 0.0
var _landing_velocity: float = 0.0
var _view_roll: float = 0.0
var _death_fall: float = 0.0
var _sprint_amount: float = 0.0
var _step_distance: float = 0.0
var _last_view: Vector2 = Vector2.ZERO
var _burst_left: int = 0
var _next_melee_at: float = 0.0
var _fire_wanted_until: float = 0.0
var _jump_wanted_until: float = 0.0
var _grounded_until: float = 0.0
var _was_grounded: bool = true
var _fall_speed: float = 0.0
var _pose_countdown: int = 0

# Server only.
var _server_weapon: WeaponState
var _server_swap_locked_until: float = 0.0
var _server_next_melee_at: float = 0.0
var _respawn_at: float = 0.0
var _travel_budget: float = MAX_TRAVEL_BURST
var _last_pose_at: float = 0.0
var _target_walk: Vector3 = Vector3.ZERO
var _target_turn_at: float = 0.0

@onready var _character: CharacterView = %Character
@onready var _name_label: Label3D = %NameLabel
@onready var _view_rig: Node3D = %ViewRig
@onready var _camera: Camera3D = %Camera
@onready var _arms: ViewmodelArms = %Arms
@onready var _weapon_mount: WeaponAnimator = %WeaponMount
@onready var _muzzle_light: OmniLight3D = %MuzzleLight
@onready var _state_sync: MultiplayerSynchronizer = %StateSync


func _ready() -> void:
	_is_local = peer_id == multiplayer.get_unique_id()
	_look_yaw = net_yaw
	_last_view = Vector2(net_yaw, net_pitch)
	_name_label.text = NetworkManager.get_player_name(peer_id)
	_camera.current = _is_local
	set_process_unhandled_input(_is_local)

	_weapon_mount.build(WeaponMaster.weapon_ladder, _is_local)
	if _is_local:
		_arms.build(character_scene, _weapon_mount)
	else:
		_character.build(character_scene, _weapon_mount)
	_weapon_mount.cue_reached.connect(_play_sound.bind(-6.0))
	WeaponMaster.tier_changed.connect(_on_tier_changed)
	_equip(WeaponMaster.player_tiers.get(peer_id, 0))
	_set_alive(alive)
	reset_physics_interpolation()


## Server only.
func show_to_peer(target_peer: int) -> void:
	if target_peer != multiplayer.get_unique_id():
		_state_sync.set_visibility_for(target_peer, true)


## Where the muzzle appears on screen. The local gun is drawn with its own field of view, so its
## position has to be converted to the world's before anything is drawn from it.
func get_muzzle_position() -> Vector3:
	var muzzle: Vector3 = _weapon_mount.get_muzzle_position()
	if not _is_local:
		return muzzle
	var in_view: Vector3 = _camera.to_local(muzzle)
	var ratio: float = tan(deg_to_rad(_camera.fov) * 0.5) / tan(deg_to_rad(WeaponView.VIEWMODEL_FOV) * 0.5)
	return _camera.to_global(Vector3(in_view.x * ratio, in_view.y * ratio, in_view.z))


## The shooter already predicted its own shot, so this is for everybody else.
func play_shot_feedback() -> void:
	if not _is_local:
		_show_shot()


## Shakes the view for something that happened nearby. 1 is violent.
func add_shake(amount: float) -> void:
	_shake = minf(_shake + amount, 1.0)


func is_aiming() -> bool:
	return aim_amount > AIMED_THRESHOLD


## Vertical field of view in degrees, for drawing the spread on the HUD.
func get_view_fov() -> float:
	return _camera.fov


#region Frame updates

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and controls_enabled and alive:
		var zoom: float = _camera.fov / Settings.field_of_view
		var motion: Vector2 = (event as InputEventMouseMotion).screen_relative * MOUSE_SENSITIVITY * Settings.mouse_sensitivity * minf(zoom, 1.0)
		_look_yaw = wrapf(_look_yaw - motion.x, -PI, PI)
		_look_pitch = clampf(_look_pitch - motion.y, -MAX_PITCH, MAX_PITCH)


func _process(delta: float) -> void:
	var feet: Vector3 = get_global_transform_interpolated().origin
	var view: Vector2
	if _is_local:
		_update_local_view(delta)
		view = Vector2(_look_yaw + _recoil.y, _view_pitch())
	else:
		var weight: float = 1.0 - exp(-REMOTE_SMOOTHING * delta)
		view = Vector2(lerp_angle(_last_view.x, net_yaw, weight), lerpf(_last_view.y, net_pitch, weight))
	# The rig follows the interpolated body but turns every frame, so looking has no tick lag.
	_view_rig.global_position = feet + EYE_HEIGHT + Vector3.UP * (_landing_dip - _death_fall * 1.25)
	_view_rig.rotation = Vector3(view.y, view.x, _view_roll + _death_fall * 1.1)
	var look_delta: Vector2 = Vector2(angle_difference(_last_view.x, view.x), view.y - _last_view.y)
	_last_view = view

	var local_velocity: Vector3 = velocity.rotated(Vector3.UP, -view.x)
	var grounded: bool = _was_grounded if _is_local else absf(velocity.y) < 2.5
	if not _is_local:
		_character.global_position = feet
		if alive:
			_character.rotation.y = view.x
			_character.update_pose(delta, local_velocity)
	_weapon_mount.animate(delta, look_delta, local_velocity, grounded, aim_amount, _sprint_amount)
	_muzzle_light.light_energy = move_toward(_muzzle_light.light_energy, 0.0, delta * 45.0)
	_muzzle_light.visible = _muzzle_light.light_energy > 0.0
	_update_footsteps(delta, local_velocity, grounded)


func _update_local_view(delta: float) -> void:
	_recoil_target = _recoil_target.lerp(Vector2.ZERO, 1.0 - exp(-7.0 * delta))
	_recoil = _recoil.lerp(_recoil_target, 1.0 - exp(-38.0 * delta))
	var step: float = minf(delta, 1.0 / 30.0)
	_landing_velocity += (-_landing_dip * 180.0 - _landing_velocity * 19.0) * step
	_landing_dip += _landing_velocity * step
	_death_fall = move_toward(_death_fall, 0.0 if alive else 1.0, delta * (8.0 if alive else 2.8))

	var wants_aim: bool = Input.is_action_pressed("aim") and _can_act() and not predicted_weapon.reloading
	aim_amount = move_toward(aim_amount, 1.0 if wants_aim else 0.0, delta / AIM_TIME)
	_sprint_amount = move_toward(_sprint_amount, 1.0 if _is_sprinting() else 0.0, delta / SPRINT_BLEND_TIME)
	var strafe: float = velocity.dot(Basis(Vector3.UP, _look_yaw).x)
	_view_roll = lerpf(_view_roll, -strafe * 0.0022 * (1.0 - aim_amount), 1.0 - exp(-10.0 * delta))

	var eased_aim: float = smoothstep(0.0, 1.0, aim_amount)
	var hip_fov: float = Settings.field_of_view + SPRINT_FOV_BONUS * _sprint_amount
	_camera.fov = lerpf(hip_fov, Settings.field_of_view / weapon.get_zoom(), eased_aim)
	# Through a scope there is only the scope.
	var through_scope: bool = weapon.is_scoped() and is_aiming()
	_weapon_mount.visible = alive and not through_scope
	_arms.visible = _weapon_mount.visible

	_shake = move_toward(_shake, 0.0, delta * 2.2)
	var time: float = _now() * 38.0
	var shake: float = _shake * _shake * 0.045
	_camera.rotation = Vector3(sin(time * 1.1), sin(time * 0.93 + 1.7), sin(time * 1.31 + 4.2)) * shake


func _update_footsteps(delta: float, local_velocity: Vector3, grounded: bool) -> void:
	var speed: float = Vector2(local_velocity.x, local_velocity.z).length()
	if not grounded or not alive or speed < 1.5:
		return
	_step_distance += speed * delta
	if _step_distance >= STEP_LENGTH:
		_step_distance = 0.0
		var loudness: float = remap(clampf(speed, AIM_SPEED, SPRINT_SPEED), AIM_SPEED, SPRINT_SPEED, -20.0, -10.0)
		_play_sound(&"step", loudness if _is_local else loudness + 8.0)


func _physics_process(delta: float) -> void:
	if multiplayer.is_server():
		_server_tick(delta)
	if _is_local:
		_local_tick(delta)
	else:
		_remote_tick(delta)


func _server_tick(delta: float) -> void:
	if WeaponMaster.phase != WeaponMaster.Phase.PLAYING:
		return
	if alive:
		if net_position.y < KILL_HEIGHT:
			apply_damage(MAX_HEALTH, 0, -1, false, net_position)
		elif peer_id < 0:
			_walk_target(delta)
	elif _now() >= _respawn_at:
		var point: Transform3D = arena.pick_spawn_point()
		health = MAX_HEALTH
		_travel_budget = MAX_TRAVEL_BURST
		_last_pose_at = _now()
		for peer: int in WeaponMaster.ready_peers:
			_respawn.rpc_id(peer, point.origin, point.basis.get_euler().y)


## Solo targets pace about, facing the host, and turn round at walls.
func _walk_target(delta: float) -> void:
	if _now() >= _target_turn_at:
		_target_turn_at = _now() + randf_range(0.8, 2.4)
		_target_walk = Vector3.RIGHT.rotated(Vector3.UP, randf() * TAU) * TARGET_WALK_SPEED
		if randf() < 0.25:
			_target_walk = Vector3.ZERO
	var knee: Vector3 = net_position + Vector3.UP * 0.5
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(knee, knee + _target_walk.normalized() * 1.0, ShotSimulator.WORLD_LAYER)
	if not _target_walk.is_zero_approx() and not get_world_3d().direct_space_state.intersect_ray(query).is_empty():
		_target_walk = -_target_walk
		return
	net_position += _target_walk * delta
	var host: Player = arena.get_player(1)
	if host != null:
		var to_host: Vector3 = host.net_position - net_position
		net_yaw = atan2(-to_host.x, -to_host.z)


func _local_tick(delta: float) -> void:
	if not alive:
		return
	_move(delta)
	if WeaponMaster.phase != WeaponMaster.Phase.PLAYING:
		return
	_pose_countdown -= 1
	if _pose_countdown <= 0:
		_send_pose()
	_handle_weapon()


func _send_pose() -> void:
	_pose_countdown = POSE_INTERVAL
	_submit_pose.rpc_id(1, global_position, _look_yaw, _view_pitch())


func _move(delta: float) -> void:
	var now: float = _now()
	var input: Vector2 = Vector2.ZERO
	if _can_act():
		input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		if Input.is_action_just_pressed("jump"):
			_jump_wanted_until = now + JUMP_BUFFER_TIME
	if is_on_floor():
		_grounded_until = now + COYOTE_TIME
	if now < _jump_wanted_until and now < _grounded_until:
		_jump_wanted_until = 0.0
		_grounded_until = 0.0
		velocity.y = JUMP_VELOCITY
		_play_sound(&"jump", -14.0)

	var speed: float = lerpf(SPRINT_SPEED if _is_sprinting() else WALK_SPEED, AIM_SPEED, aim_amount)
	var direction: Vector3 = Vector3(input.x, 0.0, input.y).rotated(Vector3.UP, _look_yaw)
	var acceleration: float = GROUND_ACCELERATION if is_on_floor() else AIR_ACCELERATION
	var horizontal: Vector3 = Vector3(velocity.x, 0.0, velocity.z).move_toward(direction * speed, acceleration * delta)
	velocity = Vector3(horizontal.x, velocity.y - GRAVITY * delta, horizontal.z)
	_fall_speed = -velocity.y
	move_and_slide()
	if is_on_floor() and not _was_grounded and _fall_speed > 3.0:
		_landing_velocity -= _fall_speed * 0.17
		_weapon_mount.land(_fall_speed)
		_play_sound(&"land", remap(clampf(_fall_speed, 3.0, 12.0), 3.0, 12.0, -16.0, -6.0))
	_was_grounded = is_on_floor()


func _is_sprinting() -> bool:
	return _can_act() and Input.is_action_pressed("sprint") and Input.is_action_pressed("move_forward") \
			and not Input.is_action_pressed("aim") and not Input.is_action_pressed("fire") and not predicted_weapon.reloading


func _remote_tick(delta: float) -> void:
	var before: Vector3 = global_position
	if before.distance_to(net_position) > TELEPORT_DISTANCE:
		global_position = net_position
		velocity = Vector3.ZERO
		reset_physics_interpolation()
		return
	global_position = before.lerp(net_position, 1.0 - exp(-REMOTE_SMOOTHING * delta))
	velocity = velocity.lerp((global_position - before) / delta, 0.3)

#endregion

#region Weapon handling on the owning client

func _handle_weapon() -> void:
	var now: float = _now()
	if predicted_weapon.update(now):
		_emit_ammo()
	if not _can_act():
		_burst_left = 0
		_fire_wanted_until = 0.0
		return
	if Input.is_action_just_pressed("melee") and now >= _next_melee_at:
		_next_melee_at = now + MELEE_COOLDOWN
		_weapon_mount.melee()
		_play_sound(&"knife_swing", -6.0)
		_send_pose()
		_request_melee.rpc_id(1, _aim_direction())
	if Input.is_action_just_pressed("reload"):
		_reload()

	if Input.is_action_just_pressed("fire"):
		_fire_wanted_until = now + FIRE_BUFFER_TIME
		if predicted_weapon.reloading:
			_play_sound(&"dry_fire", -12.0)
	var trigger: bool = now < _fire_wanted_until
	if weapon.fire_mode == "auto":
		trigger = trigger or Input.is_action_pressed("fire")
	elif weapon.fire_mode == "burst":
		if trigger and _burst_left == 0 and not predicted_weapon.reloading:
			_burst_left = WeaponState.BURST_SIZE
			_fire_wanted_until = 0.0
		trigger = _burst_left > 0
	if trigger and predicted_weapon.try_fire(now):
		_fire()
	if predicted_weapon.ammo == 0:
		_reload()


func _fire() -> void:
	_fire_wanted_until = 0.0
	_burst_left = maxi(_burst_left - 1, 0)
	# Sent before the shot, so the server aims from where this client stands.
	_send_pose()
	_request_fire.rpc_id(1, WeaponMaster.player_tiers[peer_id], _aim_direction(), is_aiming())
	_show_shot()
	var climb: float = deg_to_rad(weapon.recoil_kick) * lerpf(1.0, 0.7, aim_amount)
	_recoil_target += Vector2(climb, climb * randf_range(-0.35, 0.35))
	add_shake(0.12 + weapon.recoil_kick * 0.05)
	_emit_ammo()


## Everything one shot looks and sounds like, on any peer.
func _show_shot() -> void:
	_weapon_mount.kick(aim_amount)
	var bigness: float = (weapon.scale_modifier.x + weapon.scale_modifier.y + weapon.scale_modifier.z) / 3.0
	_play_sound(StringName("fire_" + weapon.sound), 0.0 if _is_local else 6.0, clampf(1.0 / sqrt(bigness), 0.75, 1.35))
	_muzzle_light.global_position = get_muzzle_position()
	_muzzle_light.light_energy = 2.4
	if weapon.is_hitscan() and weapon.sound != "laser":
		var facing: Basis = Basis.from_euler(Vector3(_last_view.y, _last_view.x, 0.0))
		arena.effects.casing(_weapon_mount.get_ejection_position(), facing, global_position.y)


func _reload() -> void:
	if not predicted_weapon.start_reload(_now()):
		return
	_burst_left = 0
	_fire_wanted_until = 0.0
	_weapon_mount.reload(weapon.reload_time)
	_request_reload.rpc_id(1)
	reload_started.emit(weapon.reload_time)


func _emit_ammo() -> void:
	ammo_changed.emit(predicted_weapon.ammo, weapon.magazine_size)


## The player's own sounds are flat, everybody else's come from where they stand.
func _play_sound(cue: StringName, volume_db: float, pitch: float = 1.0) -> void:
	if _is_local:
		Sfx.play(cue, volume_db, pitch)
	elif alive:
		Sfx.play_at(cue, global_position + EYE_HEIGHT * (0.1 if cue == &"step" else 0.85), volume_db, pitch)


func _view_pitch() -> float:
	return clampf(_look_pitch + _recoil.x, -MAX_PITCH, MAX_PITCH)


func _aim_direction() -> Vector3:
	return Basis.from_euler(Vector3(_view_pitch(), _look_yaw + _recoil.y, 0.0)) * Vector3.FORWARD


func _can_act() -> bool:
	return controls_enabled and alive and WeaponMaster.phase == WeaponMaster.Phase.PLAYING

#endregion

#region Requests from the owning client, checked on the server

func _is_valid_request() -> bool:
	return multiplayer.is_server() and multiplayer.get_remote_sender_id() == peer_id \
			and alive and WeaponMaster.phase == WeaponMaster.Phase.PLAYING


@rpc("any_peer", "call_local", "unreliable_ordered")
func _submit_pose(new_position: Vector3, yaw: float, pitch: float) -> void:
	if not _is_valid_request() or not new_position.is_finite() or not is_finite(yaw) or not is_finite(pitch):
		return
	var now: float = _now()
	_travel_budget = minf(_travel_budget + (now - _last_pose_at) * MAX_TRAVEL_SPEED, MAX_TRAVEL_BURST)
	_last_pose_at = now
	var distance: float = net_position.distance_to(new_position)
	if distance > _travel_budget:
		_correct_position.rpc_id(peer_id, net_position)
		return
	_travel_budget -= distance
	net_position = new_position
	net_yaw = yaw
	net_pitch = clampf(pitch, -MAX_PITCH, MAX_PITCH)


@rpc("any_peer", "call_local", "reliable")
func _request_fire(weapon_tier: int, direction: Vector3, aiming: bool) -> void:
	if not _is_valid_request() or not direction.is_finite() or direction.is_zero_approx():
		return
	# Sent before the client learned about a tier change: that weapon is no longer in its hands.
	if weapon_tier != WeaponMaster.player_tiers.get(peer_id, -1):
		return
	if not _server_weapon.try_fire(_now(), FIRE_JITTER_TOLERANCE):
		_correct_ammo.rpc_id(peer_id, weapon_tier, _server_weapon.ammo)
		return
	arena.shots.fire(self, weapon, weapon_tier, net_position + EYE_HEIGHT, direction.normalized(), aiming)


@rpc("any_peer", "call_local", "reliable")
func _request_reload() -> void:
	if _is_valid_request() and _server_weapon.start_reload(_now()):
		for peer: int in WeaponMaster.ready_peers:
			_show_reload.rpc_id(peer)


@rpc("any_peer", "call_local", "reliable")
func _request_melee(direction: Vector3) -> void:
	if not _is_valid_request() or not direction.is_finite() or direction.is_zero_approx():
		return
	var now: float = _now()
	if now < _server_swap_locked_until or now + FIRE_JITTER_TOLERANCE < _server_next_melee_at:
		return
	_server_next_melee_at = maxf(_server_next_melee_at, now) + MELEE_COOLDOWN
	var victim: Player = _find_melee_victim(direction.normalized())
	for peer: int in WeaponMaster.ready_peers:
		_show_melee.rpc_id(peer, victim != null)
	if victim != null:
		victim.apply_damage(MELEE_DAMAGE, peer_id, WeaponMaster.player_tiers[peer_id], true, net_position)


func _find_melee_victim(direction: Vector3) -> Player:
	var eye: Vector3 = net_position + EYE_HEIGHT
	var victim: Player = null
	var nearest: float = MELEE_RANGE
	for other: Player in arena.get_players():
		if other == self or not other.alive:
			continue
		# Measured to the closest point of the body's axis, so height differences do not matter.
		var target: Vector3 = other.global_position + Vector3.UP * clampf(eye.y - other.global_position.y, 0.4, 1.4)
		var distance: float = eye.distance_to(target)
		if distance > nearest or direction.dot(eye.direction_to(target)) < MELEE_MIN_DOT:
			continue
		if arena.shots.has_clear_path(eye, target):
			victim = other
			nearest = distance
	return victim

#endregion

#region Damage and life

## Server only. `attacker_id` 0 is the environment; `source` is where the damage came from.
func apply_damage(amount: float, attacker_id: int, weapon_tier: int, is_melee: bool, source: Vector3) -> void:
	if not alive or WeaponMaster.phase != WeaponMaster.Phase.PLAYING:
		return
	health = maxf(health - amount, 0.0)
	var lethal: bool = health <= 0.0
	if attacker_id in WeaponMaster.ready_peers:
		arena.get_player(attacker_id)._confirm_hit.rpc_id(attacker_id, lethal)
	if peer_id in WeaponMaster.ready_peers:
		_feel_damage.rpc_id(peer_id, source, amount)
	if not lethal:
		return
	_respawn_at = _now() + RESPAWN_TIME
	for peer: int in WeaponMaster.ready_peers:
		_die.rpc_id(peer)
	WeaponMaster.register_kill(attacker_id, peer_id, weapon_tier, is_melee)


@rpc("authority", "call_local", "reliable")
func _die() -> void:
	_play_sound(&"death", -2.0)
	_set_alive(false)


@rpc("authority", "call_local", "reliable")
func _respawn(new_position: Vector3, yaw: float) -> void:
	net_position = new_position
	net_yaw = yaw
	net_pitch = 0.0
	global_position = new_position
	velocity = Vector3.ZERO
	_look_yaw = yaw
	_look_pitch = 0.0
	_recoil = Vector2.ZERO
	_recoil_target = Vector2.ZERO
	_death_fall = 0.0
	_last_view = Vector2(yaw, 0.0)
	reset_physics_interpolation()
	_equip(WeaponMaster.player_tiers.get(peer_id, 0))
	_set_alive(true)
	if _is_local:
		Sfx.play_interface(&"respawn", -4.0)


func _set_alive(value: bool) -> void:
	alive = value
	_weapon_mount.visible = alive
	_arms.visible = alive
	_name_label.visible = alive and not _is_local
	if not _is_local:
		_character.set_alive(alive)
	collision_layer = ShotSimulator.PLAYER_LAYER if alive else 0
	_burst_left = 0
	_fire_wanted_until = 0.0
	life_changed.emit(alive)


@rpc("authority", "call_local", "reliable")
func _confirm_hit(lethal: bool) -> void:
	hit_confirmed.emit(lethal)


@rpc("authority", "call_local", "reliable")
func _feel_damage(source: Vector3, amount: float) -> void:
	add_shake(clampf(amount / 70.0, 0.25, 0.8))
	Sfx.play(&"hurt", -4.0)
	damage_taken.emit(source, amount)


@rpc("authority", "call_local", "reliable")
func _correct_position(server_position: Vector3) -> void:
	global_position = server_position
	velocity = Vector3.ZERO
	reset_physics_interpolation()


@rpc("authority", "call_local", "reliable")
func _correct_ammo(weapon_tier: int, server_ammo: int) -> void:
	if weapon_tier == WeaponMaster.player_tiers.get(peer_id, -1) and not predicted_weapon.reloading:
		predicted_weapon.ammo = server_ammo
		_emit_ammo()


@rpc("authority", "call_local", "reliable")
func _show_reload() -> void:
	if not _is_local:
		_weapon_mount.reload(weapon.reload_time)


@rpc("authority", "call_local", "reliable")
func _show_melee(has_hit: bool) -> void:
	if not _is_local:
		_weapon_mount.melee()
		_play_sound(&"knife_swing", -2.0)
	if has_hit:
		_play_sound(&"knife_hit", 0.0)

#endregion

func _on_tier_changed(changed_peer: int, tier: int, _previous_tier: int) -> void:
	if changed_peer == peer_id:
		_equip(tier)


## Fresh magazine, and no firing until the swap lock runs out.
func _equip(tier: int) -> void:
	var ready_at: float = _now() + SWAP_LOCK_TIME
	weapon = WeaponMaster.weapon_ladder[tier]
	_burst_left = 0
	_weapon_mount.equip(tier, weapon)
	if _is_local:
		predicted_weapon = WeaponState.new(weapon, ready_at)
		_next_melee_at = maxf(_next_melee_at, ready_at)
		aim_amount = 0.0
		weapon_changed.emit(weapon)
		_emit_ammo()
	if multiplayer.is_server():
		_server_weapon = WeaponState.new(weapon, ready_at)
		_server_swap_locked_until = ready_at


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0
