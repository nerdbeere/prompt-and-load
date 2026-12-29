class_name Player
extends CharacterBody3D
## One combatant. The server owns the node: health, life, weapon and every hit are decided there.
## The owning client predicts its own movement and gun feel and reports its pose, which the
## server checks for speed and then replicates to everybody else.

signal health_changed(health: float)
signal ammo_changed(ammo: int, magazine_size: int)
signal reload_started(duration: float)
signal weapon_changed(weapon: WeaponData)
## Thrown food hit this player in the face.
signal splattered(color: Color)
signal life_changed(alive: bool)
signal charge_changed(amount: float)
signal grenades_changed(count: int, kind: int)
signal hit_confirmed(lethal: bool, is_headshot: bool, amount: float, point: Vector3, element: String, is_friendly: bool)
## Something this player shot got new StatusEffects.Flag bits.
signal effect_confirmed(flags: int, point: Vector3)
signal status_changed(flags: int)
signal damage_taken(source: Vector3, amount: float)

enum Slot { GUN, MELEE }

const EYE_HEIGHT: Vector3 = Vector3(0.0, 1.62, 0.0)
const RESPAWN_TIME: float = 3.0
const KILL_HEIGHT: float = -15.0

const WALK_SPEED: float = 5.0
const SPRINT_SPEED: float = 7.2
const AIM_SPEED: float = 2.9
const CROUCH_SPEED: float = 2.4
const CROUCH_TIME: float = 0.16
## Metres everything above the knees comes down.
const CROUCH_DROP: float = 0.68
const CROUCH_SPREAD: float = 0.75
const CROUCH_RECOIL: float = 0.7
const STANDING_HEIGHT: float = 1.8
const JUMP_VELOCITY: float = 7.2
const GRAVITY: float = 20.0
const GROUND_ACCELERATION: float = 48.0
const AIR_ACCELERATION: float = 14.0
## Grace periods that make jumps work when the key comes a moment early or late.
const COYOTE_TIME: float = 0.1
const JUMP_BUFFER_TIME: float = 0.12
## A click during the cooldown still fires as soon as the weapon is ready.
const FIRE_BUFFER_TIME: float = 0.16

const MOUSE_SENSITIVITY: float = 0.0022
const MAX_PITCH: float = 1.54
const AIM_TIME: float = 0.13
## Seconds of sprinting in a full meter, and seconds to fill it again.
const STAMINA_TIME: float = 5.0
const STAMINA_REFILL_TIME: float = 4.0
## An empty meter only means walking; holding the key resumes the sprint from here.
const STAMINA_TO_RESUME: float = 0.2
const THROW_INTERVAL: float = 3.0
const SPRINT_BLEND_TIME: float = 0.16
const AIMED_THRESHOLD: float = 0.7
const SPRINT_FOV_BONUS: float = 7.0
const STEP_LENGTH: float = 2.0
## Degrees the view climbs per degree of WeaponData.recoil_kick, and how fast it comes back.
const RECOIL_STRENGTH: float = 1.9
const MAX_CLIMB: float = 11.0
const RECOIL_RECOVERY: float = 4.5
const AIMED_RECOIL: float = 0.75
const RECOIL_WANDER: float = 0.45

const SWAP_LOCK_TIME: float = 0.45
const SLOT_SWAP_TIME: float = 0.22
## No firing while the hand throws a grenade.
const GRENADE_TIME: float = 0.45
const FIRE_JITTER_TOLERANCE: float = 0.08
const CHARGE_TIME: float = 0.85
## A swing connects this far into its duration, when the blade crosses the view.
const SWING_CONTACT: float = 0.34
const MELEE_MIN_DOT: float = 0.55
const MAX_CLEAVE: int = 3
const ROCKET_JUMP_PUSH: float = 11.0

## The server's speed check: distance refills at this rate, up to the burst that lag may cause.
const MAX_TRAVEL_SPEED: float = 15.0
const MAX_TRAVEL_BURST: float = 6.0
## Physics runs at 120 Hz for responsiveness; the network does not need every tick.
## Somebody who was just blown up may move faster than their legs allow.
const PUSH_GRACE: float = 2.0
const PUSHED_TRAVEL_SPEED: float = 50.0
const PUSHED_TRAVEL_BURST: float = 16.0
const STATUS_PARTICLES_PER_SECOND: float = 16.0
const POSE_INTERVAL: int = 2
const REMOTE_SMOOTHING: float = 25.0
const TELEPORT_DISTANCE: float = 4.0

## Negative for bots.
var peer_id: int = 0
var arena: MatchArena
var character_scene: PackedScene
var controls_enabled: bool = true
## What the player, or the bot, wants to do in this tick.
var intent: PlayerIntent = PlayerIntent.new()

# Replicated from the server by %StateSync.
var net_position: Vector3 = Vector3.ZERO
var net_yaw: float = 0.0
var net_pitch: float = 0.0
## 0 standing, 1 crouching.
var net_crouch: float = 0.0
var health: float = MatchRules.DEFAULT_HEALTH:
	set(value):
		var was_hit: bool = value < health
		health = value
		health_changed.emit(health)
		if was_hit and is_node_ready() and not _is_local:
			_character.flash()
## Which weapon is in the hands. The owner swaps at once; everybody else hears it from the server.
var slot: int = Slot.GUN:
	set(value):
		slot = value
		if is_node_ready() and not _is_local:
			_hold(slot)
## StatusEffects.Flag bits.
var status_flags: int = 0:
	set(value):
		status_flags = value
		status_changed.emit(status_flags)
		if is_node_ready() and not _is_local:
			_character.show_status(status_flags)
			_show_status_label()
## Sent once with the spawn; later changes arrive through _die and _respawn.
var alive: bool = true
## Index into Grenades.KINDS, for this life. The server picks it.
var grenade_kind: int = 0
## The owner and the server each count.
var grenades_left: int = 0

## The owner's own effects: flag -> (when it ends, how long it lasts in total).
var effect_times: Dictionary[int, Vector2] = {}
var weapon: WeaponData
## The state of `weapon` on the owning client.
var predicted_weapon: WeaponState
## 0 from the hip, 1 down the sights.
var aim_amount: float = 0.0
## Like net_crouch, but smooth, on every peer. Everything that asks how tall somebody is uses this.
var crouch_amount: float = 0.0

var _is_local: bool = false
var _look_yaw: float = 0.0
var _look_pitch: float = 0.0
## Recoil and its target, as (pitch, yaw) in radians. The view chases the target, which recovers.
var _recoil: Vector2 = Vector2.ZERO
var _recoil_target: Vector2 = Vector2.ZERO
var _shake: float = 0.0
## 0 to 1. Only the owning client knows it.
var stamina: float = 1.0
var _is_winded: bool = false
var _next_throw_at: float = 0.0
var _landing_dip: float = 0.0
var _landing_velocity: float = 0.0
var _view_roll: float = 0.0
var _death_fall: float = 0.0
var _sprint_amount: float = 0.0
var _step_distance: float = 0.0
var _last_view: Vector2 = Vector2.ZERO
var _tier: int = 0
## Predicted states by Slot.
var _predicted: Array[WeaponState] = [null, null]
var _burst_left: int = 0
var _is_aiming_grenade: bool = false
var _charge: float = 0.0
var _fire_wanted_until: float = 0.0
var _jump_wanted_until: float = 0.0
var _grounded_until: float = 0.0
var _was_grounded: bool = true
var _fall_speed: float = 0.0
var _pose_countdown: int = 0
var _capsule: CapsuleShape3D
var _name_height: float
var _status_height: float
var _standing_query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()

# Server only.
## States by Slot.
var _server_weapons: Array[WeaponState] = [null, null]
var _status: StatusEffects = StatusEffects.new()
var _swing_at: float = INF
var _last_shot_at: float = 0.0
var _pushed_until: float = 0.0
var _respawn_at: float = 0.0
var _travel_budget: float = MAX_TRAVEL_BURST
var _last_pose_at: float = 0.0
## Null for players.
var _brain: BotBrain = null

@onready var _collision: CollisionShape3D = $CollisionShape
@onready var _character: CharacterView = %Character
@onready var _name_label: Label3D = %NameLabel
@onready var _status_label: Label3D = %StatusLabel
@onready var _view_rig: Node3D = %ViewRig
@onready var _camera: Camera3D = %Camera
@onready var _arms: ViewmodelArms = %Arms
@onready var _weapon_mount: WeaponAnimator = %WeaponMount
@onready var _muzzle_light: OmniLight3D = %MuzzleLight
@onready var _state_sync: MultiplayerSynchronizer = %StateSync


func _ready() -> void:
	_is_local = peer_id == multiplayer.get_unique_id()
	# The scene shares one shape among all players.
	_capsule = _collision.shape.duplicate()
	_collision.shape = _capsule
	var standing: CapsuleShape3D = CapsuleShape3D.new()
	standing.radius = _capsule.radius - 0.06
	standing.height = STANDING_HEIGHT - 0.12
	_standing_query.shape = standing
	_standing_query.collision_mask = ShotSimulator.WORLD_LAYER
	_name_height = _name_label.position.y
	_status_height = _status_label.position.y
	_look_yaw = net_yaw
	_last_view = Vector2(net_yaw, net_pitch)
	_name_label.text = NetworkManager.get_player_name(peer_id)
	_camera.current = _is_local and alive
	set_process_unhandled_input(_is_local)

	var carried: Array[WeaponData] = WeaponMaster.weapon_ladder.duplicate()
	carried.append(WeaponMaster.get_melee_weapon(peer_id))
	_weapon_mount.build(carried, _is_local)
	if _is_local:
		_arms.build(character_scene, _weapon_mount)
	else:
		_character.build(character_scene, _weapon_mount)
	_weapon_mount.cue_reached.connect(_play_sound.bind(-6.0))
	WeaponMaster.tier_changed.connect(_on_tier_changed)
	WeaponMaster.tournament.changed.connect(_show_role)
	_equip_tier(WeaponMaster.player_tiers.get(peer_id, 0))
	grenades_left = WeaponMaster.rules.grenade_count
	_hold(slot)
	_show_team()
	_set_alive(alive)
	reset_physics_interpolation()
	if peer_id < 0 and multiplayer.is_server():
		_brain = BotBrain.new(self)


## Team colours on the body and the name; teammates can be found through walls.
func _show_team() -> void:
	var team: int = WeaponMaster.teams.get_team(peer_id)
	if not WeaponMaster.teams.is_active or team == TeamMatch.NO_TEAM or _is_local:
		return
	_name_label.modulate = TeamMatch.COLORS[team].lightened(0.25)
	_name_label.no_depth_test = WeaponMaster.teams.are_teammates(peer_id, multiplayer.get_unique_id())
	_character.set_team_color(TeamMatch.COLORS[team])


## Above the name, so whoever shoots can see what is still working.
func _show_status_label() -> void:
	_status_label.visible = alive and not _is_local and status_flags != 0
	if _status_label.visible:
		_status_label.text = StatusEffects.describe(status_flags)
		# In a team match only teams have colours.
		_status_label.modulate = StatusEffects.COLORS[StatusEffects.get_worst(status_flags)] if not WeaponMaster.teams.is_active else Color.WHITE


## 1 to 0 while an effect on the owner runs out.
func get_effect_progress(flag: int) -> float:
	var times: Vector2 = effect_times.get(flag, Vector2(0.0, 1.0))
	return clampf((times.x - _now()) / times.y, 0.0, 1.0)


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


func get_drop() -> float:
	return CROUCH_DROP * crouch_amount


## Where explosions, homing shots and lightning aim.
func get_chest() -> Vector3:
	return global_position + Vector3.UP * (1.1 - get_drop() * 0.7)


func get_head() -> Vector3:
	return global_position + ShotSimulator.HEAD_CENTER + Vector3.DOWN * get_drop()


## Server only: the eyes, where the owner last said they were.
func _get_server_eyes() -> Vector3:
	return net_position + EYE_HEIGHT + Vector3.DOWN * CROUCH_DROP * net_crouch


## Cone half-angle in degrees for the owner's next shot.
func get_spread() -> float:
	return predicted_weapon.get_spread(is_aiming()) * lerpf(1.0, CROUCH_SPREAD, crouch_amount)


func _set_crouch(amount: float) -> void:
	if amount == crouch_amount:
		return
	crouch_amount = amount
	_capsule.height = STANDING_HEIGHT - get_drop()
	_collision.position.y = _capsule.height * 0.5
	_name_label.position.y = _name_height - get_drop()
	_status_label.position.y = _status_height - get_drop()


func _update_crouch(delta: float) -> void:
	# Whoever may not act right now stays as they are.
	var wants: bool = intent.crouch if _can_act() else crouch_amount > 0.5
	if not wants and crouch_amount > 0.0:
		_standing_query.transform.origin = global_position + Vector3.UP * (STANDING_HEIGHT * 0.5 + 0.06)
		wants = not get_world_3d().direct_space_state.intersect_shape(_standing_query, 1).is_empty()
	_set_crouch(move_toward(crouch_amount, 1.0 if wants else 0.0, delta / CROUCH_TIME))


func is_aiming() -> bool:
	return aim_amount > AIMED_THRESHOLD


func has_status(flag: int) -> bool:
	return status_flags & flag != 0


## Watching a duel from the stands.
func is_spectating() -> bool:
	return WeaponMaster.is_spectator(peer_id)


## Vertical field of view in degrees, for drawing the spread on the HUD.
func get_view_fov() -> float:
	return _camera.fov


#region Frame updates

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and controls_enabled and alive:
		var zoom: float = _camera.fov / Settings.field_of_view
		var motion: Vector2 = (event as InputEventMouseMotion).screen_relative * MOUSE_SENSITIVITY * Settings.mouse_sensitivity * minf(zoom, 1.0)
		_look_yaw = wrapf(_look_yaw - motion.x, -PI, PI)
		# Pulling down against the recoil uses it up, so the view does not sink once it is over.
		var countered: float = clampf(motion.y, 0.0, maxf(minf(_recoil.x, _recoil_target.x), 0.0))
		_recoil.x -= countered
		_recoil_target.x -= countered
		motion.y -= countered
		_look_pitch = clampf(_look_pitch - motion.y, -MAX_PITCH, MAX_PITCH)


func _show_status_particles(delta: float, feet: Vector3) -> void:
	for flag: int in StatusEffects.Flag.values():
		if status_flags & flag and randf() < delta * STATUS_PARTICLES_PER_SECOND:
			arena.effects.status_particle(feet, flag)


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
	_view_rig.global_position = feet + EYE_HEIGHT + Vector3.UP * (_landing_dip - _death_fall * (1.25 - get_drop()) - get_drop())
	_view_rig.rotation = Vector3(view.y, view.x, _view_roll + _death_fall * 1.1)
	var look_delta: Vector2 = Vector2(angle_difference(_last_view.x, view.x), view.y - _last_view.y)
	_last_view = view

	var local_velocity: Vector3 = velocity.rotated(Vector3.UP, -view.x)
	var grounded: bool = _was_grounded if _is_local else absf(velocity.y) < 2.5
	if not _is_local and alive:
		_character.global_position = feet
		_character.rotation.y = view.x
		_character.update_pose(delta, local_velocity, get_drop())
		_show_status_particles(delta, feet)
	_weapon_mount.animate(delta, look_delta, local_velocity, grounded, aim_amount, _sprint_amount)
	_muzzle_light.light_energy = move_toward(_muzzle_light.light_energy, 0.0, delta * 45.0)
	_muzzle_light.visible = _muzzle_light.light_energy > 0.0
	_update_footsteps(delta, local_velocity, grounded)


func _update_local_view(delta: float) -> void:
	_recoil_target = _recoil_target.lerp(Vector2.ZERO, 1.0 - exp(-RECOIL_RECOVERY * delta))
	_recoil = _recoil.lerp(_recoil_target, 1.0 - exp(-38.0 * delta))
	var step: float = minf(delta, 1.0 / 30.0)
	_landing_velocity += (-_landing_dip * 180.0 - _landing_velocity * 19.0) * step
	_landing_dip += _landing_velocity * step
	_death_fall = move_toward(_death_fall, 0.0 if alive else 1.0, delta * (8.0 if alive else 2.8))

	var wants_aim: bool = Input.is_action_pressed("aim") and _can_act() and not predicted_weapon.reloading and not weapon.is_melee()
	aim_amount = move_toward(aim_amount, 1.0 if wants_aim else 0.0, delta / AIM_TIME)
	_sprint_amount = move_toward(_sprint_amount, 1.0 if _is_sprinting() else 0.0, delta / SPRINT_BLEND_TIME)
	var strafe: float = velocity.dot(Basis(Vector3.UP, _look_yaw).x)
	_view_roll = lerpf(_view_roll, -strafe * 0.0022 * (1.0 - aim_amount), 1.0 - exp(-10.0 * delta))

	var eased_aim: float = smoothstep(0.0, 1.0, aim_amount)
	var hip_fov: float = Settings.field_of_view + SPRINT_FOV_BONUS * _sprint_amount
	_camera.fov = lerpf(hip_fov, Settings.field_of_view / weapon.get_zoom(), eased_aim)
	# Through a scope there is only the scope.
	var through_scope: bool = weapon.is_scoped() and is_aiming()
	_weapon_mount.visible = alive and not through_scope and not is_spectating()
	_arms.visible = _weapon_mount.visible

	_shake = maxf(move_toward(_shake, 0.0, delta * 2.2), 0.55 if has_status(StatusEffects.Flag.SHOCKED) else 0.0)
	var time: float = _now() * 38.0
	var shake: float = _shake * _shake * 0.045
	_camera.rotation = Vector3(sin(time * 1.1), sin(time * 0.93 + 1.7), sin(time * 1.31 + 4.2)) * shake


func _update_footsteps(delta: float, local_velocity: Vector3, grounded: bool) -> void:
	var speed: float = Vector2(local_velocity.x, local_velocity.z).length()
	# Crouching is silent.
	if not grounded or not alive or speed < 1.5 or crouch_amount > 0.5:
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
	elif _brain != null and alive:
		_bot_tick(delta)
	else:
		_remote_tick(delta)


func _server_tick(delta: float) -> void:
	if WeaponMaster.phase != WeaponMaster.Phase.PLAYING:
		return
	if alive:
		if net_position.y < KILL_HEIGHT:
			apply_damage(health, null, net_position, net_position, false)
			return
		_tick_status()
		if _now() >= _swing_at:
			_swing_at = INF
			_land_swing()
	elif WeaponMaster.mode == WeaponMaster.Mode.WEAPON_MASTER and _now() >= _respawn_at:
		respawn()


## Server only. Also puts survivors back at the start of the next round.
func respawn() -> void:
	var point: Transform3D = arena.pick_spawn_point(peer_id)
	var kind: int = arena.grenades.pick_kind()
	health = WeaponMaster.rules.health
	_status.clear()
	status_flags = 0
	_swing_at = INF
	_travel_budget = MAX_TRAVEL_BURST
	_last_pose_at = _now()
	for peer: int in WeaponMaster.ready_peers:
		_respawn.rpc_id(peer, point.origin, point.basis.get_euler().y, kind)


## Bots have no computer of their own, so the server moves them, by the rules for everybody.
func _bot_tick(delta: float) -> void:
	if not _is_released():
		intent.clear()
	elif is_spectating():
		_brain.watch(delta)
	elif not _can_act():
		intent.clear()
	else:
		_brain.act(delta)
	aim_amount = move_toward(aim_amount, 1.0 if intent.aim and _can_act() else 0.0, delta / AIM_TIME)
	_move(delta)
	net_position = global_position
	net_crouch = crouch_amount


## The state that counts for this peer: the owner's prediction, or the server's.
func get_weapon_state() -> WeaponState:
	return predicted_weapon if _is_local else _server_weapons[slot]


## Server only, for bots.
func hear(shooter: Player) -> void:
	_brain.on_noise(shooter.net_position, shooter)


## Server only, for BotBrain.
func bot_fire(direction: Vector3, charge: float) -> void:
	if _can_act():
		_fire_on_server(direction, is_aiming(), charge)


## Server only, for BotBrain.
func bot_throw_grenade(direction: Vector3) -> void:
	if _can_act() and grenades_left > 0:
		grenades_left -= 1
		_throw_on_server(direction)


## Server only, for BotBrain.
func bot_reload(direction: Vector3) -> void:
	if _can_act():
		_reload_on_server(direction)


## Server only, for BotBrain.
func bot_select_slot(wanted: Slot) -> void:
	if _can_act() and wanted != slot and not WeaponMaster.weapon_ladder[_tier].is_melee():
		_select_slot_on_server(wanted)


func _local_tick(delta: float) -> void:
	_read_input()
	# The dead still fall, or their view would hang in the air.
	_move(delta)
	if not alive:
		return
	if not _is_released():
		return
	_pose_countdown -= 1
	if _pose_countdown <= 0:
		_send_pose()
	if is_spectating():
		_handle_throwing()
	else:
		_handle_weapon(delta)


func _read_input() -> void:
	intent.clear()
	if not _can_act():
		return
	var keys: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	intent.move = Vector3(keys.x, 0.0, keys.y).rotated(Vector3.UP, _look_yaw)
	intent.is_forward = Input.is_action_pressed("move_forward")
	intent.sprint = Input.is_action_pressed("sprint")
	intent.jump = Input.is_action_just_pressed("jump")
	intent.crouch = Input.is_action_pressed("crouch")
	intent.aim = Input.is_action_pressed("aim")
	intent.fire = Input.is_action_pressed("fire")


func _send_pose() -> void:
	_pose_countdown = POSE_INTERVAL
	_submit_pose.rpc_id(1, global_position, _look_yaw, _view_pitch(), crouch_amount)


func _move(delta: float) -> void:
	var now: float = _now()
	_update_crouch(delta)
	var direction: Vector3 = intent.move if _can_act() else Vector3.ZERO
	if intent.jump and _can_act():
		_jump_wanted_until = now + JUMP_BUFFER_TIME
	if is_on_floor():
		_grounded_until = now + COYOTE_TIME
	if now < _jump_wanted_until and now < _grounded_until:
		_jump_wanted_until = 0.0
		_grounded_until = 0.0
		velocity.y = JUMP_VELOCITY
		_play_sound(&"jump", -14.0)

	var is_running: bool = _is_sprinting() and not direction.is_zero_approx()
	stamina = clampf(stamina + (-delta / STAMINA_TIME if is_running else delta / STAMINA_REFILL_TIME), 0.0, 1.0)
	if stamina <= 0.0:
		_is_winded = true
	elif stamina >= STAMINA_TO_RESUME or not intent.sprint:
		_is_winded = false
	var speed: float = lerpf(SPRINT_SPEED if _is_sprinting() else WALK_SPEED, AIM_SPEED, aim_amount)
	speed = lerpf(speed, minf(speed, CROUCH_SPEED), crouch_amount)
	if not is_spectating():
		speed *= weapon.move_speed
	if has_status(StatusEffects.Flag.SLOWED):
		speed *= StatusEffects.SLOW_FACTOR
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
	return _can_act() and not _is_winded and not has_status(StatusEffects.Flag.SHOCKED) and intent.sprint and intent.is_forward \
			and crouch_amount < 0.5 and not intent.crouch and not intent.aim and not intent.fire and not get_weapon_state().reloading


func _remote_tick(delta: float) -> void:
	_set_crouch(net_crouch if absf(net_crouch - crouch_amount) < 0.01 else lerpf(crouch_amount, net_crouch, 1.0 - exp(-REMOTE_SMOOTHING * delta)))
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

func _handle_weapon(delta: float) -> void:
	var now: float = _now()
	if predicted_weapon.update(now):
		_emit_ammo()
	if not _can_act():
		_burst_left = 0
		_fire_wanted_until = 0.0
		_set_charge(0.0)
		_stop_aiming_grenade()
		return
	if _handle_grenade():
		return
	if Input.is_action_just_pressed("melee"):
		_select_slot(Slot.GUN if slot == Slot.MELEE else Slot.MELEE)
	elif Input.is_action_just_pressed("select_gun"):
		_select_slot(Slot.GUN)
	elif Input.is_action_just_pressed("select_melee"):
		_select_slot(Slot.MELEE)
	if Input.is_action_just_pressed("reload"):
		_reload()

	if Input.is_action_just_pressed("fire"):
		_fire_wanted_until = now + FIRE_BUFFER_TIME
		if predicted_weapon.reloading:
			_play_sound(&"dry_fire", -12.0)
	var trigger: bool = now < _fire_wanted_until or (Input.is_action_pressed("fire") and (weapon.is_automatic() or weapon.is_melee()))
	if weapon.fire_mode == "burst":
		if trigger and _burst_left == 0 and not predicted_weapon.reloading:
			_burst_left = WeaponState.BURST_SIZE
			_fire_wanted_until = 0.0
		trigger = _burst_left > 0
	elif weapon.fire_mode == "charge":
		trigger = _update_charge(now, delta)
	if trigger and predicted_weapon.try_fire(now):
		_fire()
	if predicted_weapon.ammo == 0:
		_reload()


## Holding the key shows where it would go, letting go throws it. Returns true while the hand is busy.
func _handle_grenade() -> bool:
	if Input.is_action_just_pressed("grenade"):
		_is_aiming_grenade = grenades_left > 0
		if not _is_aiming_grenade:
			_play_sound(&"dry_fire", -12.0)
	if not _is_aiming_grenade:
		return false
	if Input.is_action_pressed("grenade"):
		arena.grenades.show_preview(grenade_kind, _camera.global_position, _aim_direction())
		return true
	_stop_aiming_grenade()
	grenades_left -= 1
	grenades_changed.emit(grenades_left, grenade_kind)
	predicted_weapon.hold_fire_until(_now() + GRENADE_TIME)
	_weapon_mount.toss(GRENADE_TIME)
	_send_pose()
	_request_grenade.rpc_id(1, _aim_direction())
	return true


func _stop_aiming_grenade() -> void:
	if _is_aiming_grenade:
		_is_aiming_grenade = false
		arena.grenades.hide_preview()


## Returns true on the tick in which the charged shot is let go.
func _update_charge(now: float, delta: float) -> bool:
	if Input.is_action_pressed("fire") and predicted_weapon.is_ready(now):
		if _charge == 0.0:
			_play_sound(&"charge", -8.0)
		_set_charge(minf(_charge + delta / CHARGE_TIME, 1.0))
		return false
	return _charge > 0.0


func _set_charge(amount: float) -> void:
	if amount == _charge:
		return
	_charge = amount
	_weapon_mount.set_charge(amount)
	charge_changed.emit(amount)


func _fire() -> void:
	_fire_wanted_until = 0.0
	_burst_left = maxi(_burst_left - 1, 0)
	# Sent before the shot, so the server aims from where this client stands.
	_send_pose()
	var direction: Vector3 = _aim_direction()
	var charge: float = _charge
	_set_charge(0.0)
	if weapon.is_melee():
		_weapon_mount.swing()
	else:
		_show_shot()
		var climb: float = deg_to_rad(minf(weapon.recoil_kick * RECOIL_STRENGTH, MAX_CLIMB)) * lerpf(1.0, AIMED_RECOIL, aim_amount) * lerpf(1.0, CROUCH_RECOIL, crouch_amount)
		_recoil_target += Vector2(climb, climb * randf_range(-RECOIL_WANDER, RECOIL_WANDER))
		add_shake(0.03 if weapon.fire_mode == "beam" else 0.12 + weapon.recoil_kick * 0.05)
		_emit_ammo()
	# Last: on the host a kill swaps the weapon before this returns, and the shot has to be heard first.
	_request_fire.rpc_id(1, _tier, slot, direction, is_aiming(), charge)


func _select_slot(wanted: Slot) -> void:
	# The last weapon is a melee weapon itself, so there is nothing to swap to.
	if wanted == slot or WeaponMaster.weapon_ladder[_tier].is_melee():
		return
	predicted_weapon.cancel_reload()
	slot = wanted
	_hold(slot)
	predicted_weapon.hold_fire_until(_now() + SLOT_SWAP_TIME)
	_request_slot.rpc_id(1, slot)


## Everything one shot looks and sounds like, on any peer.
func _show_shot() -> void:
	_weapon_mount.kick(aim_amount)
	var bigness: float = (weapon.scale_modifier.x + weapon.scale_modifier.y + weapon.scale_modifier.z) / 3.0
	var loudness: float = -9.0 if weapon.fire_mode == "beam" else 0.0
	_play_sound(StringName("fire_" + weapon.sound), loudness + (0.0 if _is_local else 6.0), clampf(1.0 / sqrt(bigness), 0.75, 1.35))
	if not weapon.ammo_model.is_empty():
		_play_sound(&"boing", -9.0)
	_muzzle_light.global_position = get_muzzle_position()
	_muzzle_light.light_color = WeaponData.ELEMENT_COLORS[weapon.element]
	_muzzle_light.light_energy = 2.4
	if weapon.is_hitscan() and weapon.sound != "laser":
		var facing: Basis = Basis.from_euler(Vector3(_last_view.y, _last_view.x, 0.0))
		arena.effects.casing(_weapon_mount.get_ejection_position(), facing, global_position.y)


func _reload() -> void:
	if not predicted_weapon.start_reload(_now()):
		return
	_burst_left = 0
	_fire_wanted_until = 0.0
	_set_charge(0.0)
	_weapon_mount.reload(weapon.reload_time)
	_send_pose()
	_request_reload.rpc_id(1, _aim_direction())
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


## Fighters stand still until the round starts; the audience only once it is all over.
func _is_released() -> bool:
	return WeaponMaster.phase == WeaponMaster.Phase.PLAYING or (is_spectating() and WeaponMaster.phase in [WeaponMaster.Phase.COUNTDOWN, WeaponMaster.Phase.ROUND_OVER])


func _handle_throwing() -> void:
	if not _can_act() or not Input.is_action_pressed("fire") or _now() < _next_throw_at:
		return
	_next_throw_at = _now() + THROW_INTERVAL
	reload_started.emit(THROW_INTERVAL)
	_send_pose()
	_request_throw.rpc_id(1, _aim_direction())


@rpc("any_peer", "call_local", "reliable")
func _request_throw(direction: Vector3) -> void:
	if not _is_valid_request() or not is_spectating() or not direction.is_finite() or direction.is_zero_approx():
		return
	if _now() < _next_throw_at - FIRE_JITTER_TOLERANCE and peer_id != 1:
		return
	_next_throw_at = _now() + THROW_INTERVAL
	arena.crowd.throw_food(_get_server_eyes(), direction.normalized())


## Server only.
func splatter(color: Color) -> void:
	if peer_id in WeaponMaster.ready_peers:
		_get_splattered.rpc_id(peer_id, color)


@rpc("authority", "call_local", "reliable")
func _get_splattered(color: Color) -> void:
	add_shake(0.2)
	splattered.emit(color)


func _can_act() -> bool:
	return controls_enabled and alive and _is_released() and not has_status(StatusEffects.Flag.FROZEN)

#endregion

#region Requests from the owning client, checked on the server

func _is_valid_request() -> bool:
	return multiplayer.is_server() and multiplayer.get_remote_sender_id() == peer_id \
			and alive and _is_released()


@rpc("any_peer", "call_local", "unreliable_ordered")
func _submit_pose(new_position: Vector3, yaw: float, pitch: float, crouch: float) -> void:
	if not _is_valid_request() or not new_position.is_finite() or not is_finite(yaw) or not is_finite(pitch) or not is_finite(crouch):
		return
	var now: float = _now()
	var is_pushed: bool = now < _pushed_until
	var speed_limit: float = PUSHED_TRAVEL_SPEED if is_pushed else MAX_TRAVEL_SPEED
	_travel_budget = minf(_travel_budget + (now - _last_pose_at) * speed_limit, PUSHED_TRAVEL_BURST if is_pushed else MAX_TRAVEL_BURST)
	_last_pose_at = now
	var distance: float = net_position.distance_to(new_position)
	if distance > _travel_budget:
		_correct_position.rpc_id(peer_id, net_position)
		return
	_travel_budget -= distance
	net_position = new_position
	net_yaw = yaw
	net_pitch = clampf(pitch, -MAX_PITCH, MAX_PITCH)
	net_crouch = clampf(crouch, 0.0, 1.0)


@rpc("any_peer", "call_local", "reliable")
func _request_fire(weapon_tier: int, from_slot: int, direction: Vector3, aiming: bool, charge: float) -> void:
	if not _is_valid_request() or not direction.is_finite() or direction.is_zero_approx() or not is_finite(charge):
		return
	# Sent before the client learned about a tier change: that weapon is no longer in its hands.
	if is_spectating() or weapon_tier != WeaponMaster.player_tiers.get(peer_id, -1) or from_slot != slot or _status.has(StatusEffects.Flag.FROZEN, _now()):
		return
	if not _fire_on_server(direction.normalized(), aiming, charge):
		_correct_ammo.rpc_id(peer_id, weapon_tier, from_slot, _server_weapons[slot].ammo)


## Returns whether the weapon was ready.
func _fire_on_server(direction: Vector3, aiming: bool, charge: float) -> bool:
	var now: float = _now()
	var state: WeaponState = _server_weapons[slot]
	var spread: float = state.get_spread(aiming) * lerpf(1.0, CROUCH_SPREAD, net_crouch)
	var is_last_shot: bool = state.ammo == 1
	if not state.try_fire(now, FIRE_JITTER_TOLERANCE if _brain == null else 0.0):
		return false
	var fired: WeaponData = state.weapon
	if state.weapon.is_melee():
		_swing_at = now + SWING_CONTACT * minf(1.0 / state.weapon.fire_rate, 0.75)
		for peer: int in WeaponMaster.ready_peers:
			_show_swing.rpc_id(peer)
	else:
		# Nobody charges faster than time passes.
		var full_charge: float = clampf((now - _last_shot_at) / CHARGE_TIME + FIRE_JITTER_TOLERANCE, 0.0, 1.0)
		arena.make_noise(self)
		arena.shots.fire(self, fired, _tier, _get_server_eyes(), direction, spread, clampf(charge, 0.0, full_charge), is_last_shot)
	_last_shot_at = now
	if fired.quirk == "rocket_jump":
		push(-direction * clampf(ROCKET_JUMP_PUSH / sqrt(fired.fire_rate), 2.0, ROCKET_JUMP_PUSH))
	return true


@rpc("any_peer", "call_local", "reliable")
func _request_grenade(direction: Vector3) -> void:
	if not _is_valid_request() or is_spectating() or not direction.is_finite() or direction.is_zero_approx() or _status.has(StatusEffects.Flag.FROZEN, _now()):
		return
	# The host's own count has already gone down with the key.
	if not _is_local:
		if grenades_left <= 0:
			return
		grenades_left -= 1
	_throw_on_server(direction.normalized())


func _throw_on_server(direction: Vector3) -> void:
	_server_weapons[slot].hold_fire_until(_now() + GRENADE_TIME)
	arena.grenades.throw_grenade(self, grenade_kind, _tier, _get_server_eyes(), direction)
	for peer: int in WeaponMaster.ready_peers:
		_show_toss.rpc_id(peer)


@rpc("authority", "call_local", "reliable")
func _show_toss() -> void:
	if not _is_local:
		_weapon_mount.toss(GRENADE_TIME)


@rpc("any_peer", "call_local", "reliable")
func _request_slot(wanted: int) -> void:
	if not _is_valid_request() or is_spectating() or wanted not in [Slot.GUN, Slot.MELEE] or WeaponMaster.weapon_ladder[_tier].is_melee():
		return
	_select_slot_on_server(wanted)


func _select_slot_on_server(wanted: int) -> void:
	_server_weapons[slot].cancel_reload()
	slot = wanted
	_swing_at = INF
	_server_weapons[slot].hold_fire_until(_now() + SLOT_SWAP_TIME)


@rpc("any_peer", "call_local", "reliable")
func _request_reload(direction: Vector3) -> void:
	if not _is_valid_request() or is_spectating() or not direction.is_finite() or direction.is_zero_approx():
		return
	_reload_on_server(direction)


func _reload_on_server(direction: Vector3) -> void:
	var state: WeaponState = _server_weapons[slot]
	var ammo_share: float = float(state.ammo) / state.weapon.magazine_size
	if not state.start_reload(_now()):
		return
	if state.weapon.quirk == "throw_reload":
		arena.shots.throw_gun(self, state.weapon, _tier, _get_server_eyes(), direction.normalized(), ammo_share)
	for peer: int in WeaponMaster.ready_peers:
		_show_reload.rpc_id(peer)


## Server only: the blade has arrived, so hurt whoever is in front of it now.
func _land_swing() -> void:
	var blade: WeaponData = _server_weapons[slot].weapon
	if not blade.is_melee():
		return
	var shot: Shot = Shot.create(blade, _tier, peer_id)
	var direction: Vector3 = Basis.from_euler(Vector3(net_pitch, net_yaw, 0.0)) * Vector3.FORWARD
	var victims: Array[Player] = _find_melee_victims(direction, blade.reach)
	if victims.is_empty():
		_swing_at_wall(shot, direction, blade.reach)
		return
	var point: Vector3 = victims[0].get_chest()
	for peer: int in WeaponMaster.ready_peers:
		_show_melee_hit.rpc_id(peer, point)
	for victim: Player in victims:
		arena.hits.hit_player(victim, shot, shot.damage, victim.get_chest(), direction, false)
	arena.hits.resolve_impact(shot, point, -direction, victims[0])


func _swing_at_wall(shot: Shot, direction: Vector3, reach: float) -> void:
	var wall: Dictionary = arena.shots.cast(_get_server_eyes(), _get_server_eyes() + direction * reach)
	if wall.is_empty():
		return
	arena.destruction.hit(wall, shot, shot.damage)
	for peer: int in WeaponMaster.ready_peers:
		_show_wall_hit.rpc_id(peer, wall["position"], wall["normal"])


## Nearest first.
func _find_melee_victims(direction: Vector3, reach: float) -> Array[Player]:
	var eye: Vector3 = _get_server_eyes()
	var distances: Dictionary[Player, float] = {}
	for other: Player in arena.get_players():
		if other == self or not other.alive or not WeaponMaster.can_hurt(peer_id, other.peer_id):
			continue
		# Measured to the closest point of the body's axis, so height differences do not matter.
		var target: Vector3 = other.global_position + Vector3.UP * clampf(eye.y - other.global_position.y, 0.4, 1.4 - other.get_drop())
		var distance: float = eye.distance_to(target)
		if distance <= reach and direction.dot(eye.direction_to(target)) >= MELEE_MIN_DOT and arena.shots.has_clear_path(eye, target):
			distances[other] = distance
	var victims: Array[Player] = distances.keys()
	victims.sort_custom(func(a: Player, b: Player) -> bool: return distances[a] < distances[b])
	return victims.slice(0, MAX_CLEAVE)

#endregion

#region Damage and life

## Server only. `shot` is null for the environment; `source` is where the damage came from.
func apply_damage(amount: float, shot: Shot, source: Vector3, point: Vector3, is_headshot: bool) -> void:
	if not alive or is_spectating() or WeaponMaster.phase != WeaponMaster.Phase.PLAYING:
		return
	if _status.has(StatusEffects.Flag.SLAGGED, _now()):
		amount *= StatusEffects.SLAG_FACTOR
	var before: float = health
	health = maxf(health - amount, 0.0)
	var lethal: bool = health <= 0.0
	var attacker_id: int = shot.shooter_id if shot != null else 0
	WeaponMaster.stats.record_damage(attacker_id, peer_id, before - health)
	if attacker_id in WeaponMaster.ready_peers and arena.get_player(attacker_id) != null:
		arena.get_player(attacker_id)._confirm_hit.rpc_id(attacker_id, lethal, is_headshot, amount, point, shot.element, WeaponMaster.teams.are_teammates(attacker_id, peer_id))
	if peer_id in WeaponMaster.ready_peers:
		_feel_damage.rpc_id(peer_id, source, amount)
	if not lethal:
		if _brain != null:
			_brain.on_hurt(source, arena.get_player(attacker_id))
		return
	_respawn_at = _now() + RESPAWN_TIME
	_swing_at = INF
	_status.clear()
	status_flags = 0
	for peer: int in WeaponMaster.ready_peers:
		_die.rpc_id(peer, is_headshot, _get_fall_push(amount, shot, source, point))
	WeaponMaster.register_kill(attacker_id, peer_id, shot, is_headshot)


## Away from where the damage came from; hard hits throw further.
static func _get_fall_push(amount: float, shot: Shot, source: Vector3, point: Vector3) -> Vector3:
	if shot == null:
		return Vector3.ZERO
	var direction: Vector3 = source.direction_to(point)
	var lift: float = 0.7 if shot.blast_radius > 0.0 else 0.2
	return (direction + Vector3.UP * lift).normalized() * Ragdoll.FORCE * clampf(amount / 60.0, 0.7, 2.2)


## Server only.
func afflict(shot: Shot) -> void:
	var added: int = _status.apply(shot, _now())
	status_flags = _status.get_flags(_now())
	if peer_id in WeaponMaster.ready_peers:
		_feel_effects.rpc_id(peer_id, _status.get_times_left(_now()))
	var shooter: Player = arena.get_player(shot.shooter_id)
	if added != 0 and shooter != null and shot.shooter_id in WeaponMaster.ready_peers:
		shooter._confirm_effect.rpc_id(shot.shooter_id, added, get_head() + Vector3.UP * 0.24)


func _tick_status() -> void:
	var now: float = _now()
	var flags: int = _status.get_flags(now)
	if flags != status_flags:
		status_flags = flags
	var due: Dictionary[int, Shot] = _status.take_due_ticks(now)
	for flag: int in due:
		apply_damage(StatusEffects.TICK_DAMAGE[flag], due[flag], global_position, global_position + Vector3.UP * 1.3, false)


## Server only.
func heal(amount: float) -> void:
	health = minf(health + amount, WeaponMaster.rules.health)


## Server only. Ignored when the weapon that hit is no longer in the hands.
func refund_ammo(shot: Shot, shots: int) -> void:
	var state: WeaponState = _server_weapons[Slot.GUN]
	if shot.weapon_tier != _tier or state.weapon != shot.weapon:
		return
	state.refund(shots)
	if peer_id in WeaponMaster.ready_peers:
		_correct_ammo.rpc_id(peer_id, _tier, Slot.GUN, state.ammo)


## Server only.
func push(impulse: Vector3) -> void:
	if _brain != null:
		_get_pushed(impulse)
		return
	_pushed_until = _now() + PUSH_GRACE
	_get_pushed.rpc_id(peer_id, impulse)


@rpc("authority", "call_local", "reliable")
func _get_pushed(impulse: Vector3) -> void:
	velocity += impulse
	_grounded_until = 0.0


@rpc("authority", "call_local", "reliable")
func _die(is_headshot: bool, push_: Vector3) -> void:
	_play_sound(&"death", -2.0)
	_set_alive(false)
	if not _is_local:
		_character.collapse(velocity, push_)
	if is_headshot and not _is_local:
		_character.pop_head()
		arena.effects.head_pop(get_head())


@rpc("authority", "call_local", "reliable")
func _respawn(new_position: Vector3, yaw: float, new_grenade_kind: int) -> void:
	grenade_kind = new_grenade_kind
	grenades_left = WeaponMaster.rules.grenade_count
	grenades_changed.emit(grenades_left, grenade_kind)
	net_position = new_position
	net_yaw = yaw
	net_pitch = 0.0
	net_crouch = 0.0
	_set_crouch(0.0)
	global_position = new_position
	velocity = Vector3.ZERO
	_look_yaw = yaw
	_look_pitch = 0.0
	_recoil = Vector2.ZERO
	_recoil_target = Vector2.ZERO
	_death_fall = 0.0
	_last_view = Vector2(yaw, 0.0)
	reset_physics_interpolation()
	_equip_tier(WeaponMaster.player_tiers.get(peer_id, 0))
	_set_alive(true)
	if _brain != null:
		_brain.reset()
	if _is_local:
		Sfx.play_interface(&"respawn", -4.0)


func _show_role() -> void:
	_weapon_mount.visible = alive and not is_spectating()
	_arms.visible = _weapon_mount.visible
	if _is_local and is_spectating():
		weapon_changed.emit(weapon)


func _set_alive(value: bool) -> void:
	alive = value
	stamina = 1.0
	_show_role()
	_name_label.visible = alive and not _is_local
	_show_status_label()
	if _is_local and alive:
		_camera.current = true
	if not _is_local:
		_character.set_alive(alive)
	collision_layer = ShotSimulator.PLAYER_LAYER if alive else 0
	_burst_left = 0
	_fire_wanted_until = 0.0
	if _is_local:
		_set_charge(0.0)
		_stop_aiming_grenade()
	life_changed.emit(alive)


@rpc("authority", "call_local", "reliable")
func _confirm_hit(lethal: bool, is_headshot: bool, amount: float, point: Vector3, element: String, is_friendly: bool) -> void:
	hit_confirmed.emit(lethal, is_headshot, amount, point, element, is_friendly)


@rpc("authority", "call_local", "reliable")
func _confirm_effect(flags: int, point: Vector3) -> void:
	effect_confirmed.emit(flags, point)


## `times` is flag -> seconds left.
@rpc("authority", "call_local", "reliable")
func _feel_effects(times: Dictionary) -> void:
	for flag: int in times:
		effect_times[flag] = Vector2(_now() + times[flag], times[flag])


@rpc("authority", "call_local", "reliable")
func _feel_damage(source: Vector3, amount: float) -> void:
	add_shake(clampf(amount / 90.0, 0.15, 0.5))
	Sfx.play(&"hurt", -4.0)
	damage_taken.emit(source, amount)


@rpc("authority", "call_local", "reliable")
func _correct_position(server_position: Vector3) -> void:
	global_position = server_position
	velocity = Vector3.ZERO
	reset_physics_interpolation()


@rpc("authority", "call_local", "reliable")
func _correct_ammo(weapon_tier: int, for_slot: int, server_ammo: int) -> void:
	var state: WeaponState = _predicted[for_slot]
	if weapon_tier != _tier or state == null or state.reloading:
		return
	state.ammo = server_ammo
	if state == predicted_weapon:
		_emit_ammo()


@rpc("authority", "call_local", "reliable")
func _show_reload() -> void:
	if not _is_local:
		_weapon_mount.reload(weapon.reload_time)


@rpc("authority", "call_local", "reliable")
func _show_swing() -> void:
	if not _is_local:
		_weapon_mount.swing()


@rpc("authority", "call_local", "reliable")
func _show_wall_hit(point: Vector3, normal: Vector3) -> void:
	arena.effects.impact_world(point, normal, WeaponData.ELEMENT_COLORS[weapon.element])
	if _is_local:
		_weapon_mount.jolt()


@rpc("authority", "call_local", "reliable")
func _show_melee_hit(point: Vector3) -> void:
	arena.effects.impact_body(point, Vector3.UP, WeaponData.ELEMENT_COLORS[weapon.element])
	Sfx.play_at(&"knife_hit" if weapon.damage < 70.0 else &"heavy_hit", point, 2.0)
	if _is_local:
		_weapon_mount.jolt()
		add_shake(0.35)

#endregion

func _on_tier_changed(changed_peer: int, tier: int, _previous_tier: int) -> void:
	if changed_peer == peer_id:
		_equip_tier(tier)


## Fresh weapons in both slots, the ladder weapon in hand, and no firing until the swap is over.
func _equip_tier(tier: int) -> void:
	_tier = tier
	var ready_at: float = _now() + SWAP_LOCK_TIME
	var carried: Array[WeaponData] = [WeaponMaster.weapon_ladder[tier], WeaponMaster.get_melee_weapon(peer_id)]
	for index: int in carried.size():
		if _is_local:
			_predicted[index] = WeaponState.new(carried[index], ready_at)
		if multiplayer.is_server():
			_server_weapons[index] = WeaponState.new(carried[index], ready_at)
	_swing_at = INF
	if multiplayer.is_server() or _is_local:
		slot = Slot.GUN
	_hold(slot)


## Puts the weapon of a slot into the hands.
func _hold(held_slot: int) -> void:
	var is_gun: bool = held_slot == Slot.GUN
	weapon = WeaponMaster.weapon_ladder[_tier] if is_gun else WeaponMaster.get_melee_weapon(peer_id)
	_weapon_mount.equip(_tier if is_gun else WeaponMaster.weapon_ladder.size())
	_burst_left = 0
	if _is_local:
		_set_charge(0.0)
		predicted_weapon = _predicted[held_slot]
		aim_amount = 0.0
		weapon_changed.emit(weapon)
		_emit_ammo()


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0
