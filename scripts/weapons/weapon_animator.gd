class_name WeaponAnimator
extends Node3D
## The WeaponMount: holds every weapon pre-instantiated and animates it purely in code.
## Impulses (recoil, landing, magazine changes) go through springs, so they add up and never snap.

## A mechanical sound belongs to this moment of the animation.
signal cue_reached(cue: StringName)

const VIEWMODEL_POSITION: Vector3 = Vector3(0.135, -0.165, -0.3)
const CHARACTER_POSITION: Vector3 = Vector3(0.14, -0.3, -0.36)
const MELEE_VIEWMODEL_POSITION: Vector3 = Vector3(0.24, -0.26, -0.42)
const MELEE_CHARACTER_POSITION: Vector3 = Vector3(0.24, -0.42, -0.36)
const AIM_DISTANCE: float = -0.26
## Metres from the eye to the glass of an open sight.
const GLASS_DISTANCE: float = 0.17
const SPRINT_OFFSET: Vector3 = Vector3(0.02, -0.07, 0.03)
const SPRINT_ROTATION: Vector3 = Vector3(-0.3, 0.55, 0.12)
const EQUIP_TIME: float = 0.26
const CYCLE_DELAY: float = 0.16
const SWAY_PER_RADIAN: float = 0.6
const MAX_SWAY: float = 0.05
const BOB_PER_METRE: float = 1.55
## Moments within a reload, as fractions of its duration.
const MAGAZINE_OUT: float = 0.18
const MAGAZINE_IN: float = 0.58
const RACK: float = 0.8

## Melee poses: [offset from the rest position, rotation in radians].
const MELEE_REST: Array[Vector3] = [Vector3.ZERO, Vector3(-0.8, 0.1, 0.32)]
## Each swing is [wind-up pose, end pose]; they take turns.
const SLASHES: Array[Array] = [
	[[Vector3(0.06, 0.2, 0.04), Vector3(-0.1, -0.2, -0.75)], [Vector3(-0.42, -0.1, -0.12), Vector3(-1.35, 0.6, 1.35)]],
	[[Vector3(-0.4, 0.1, -0.04), Vector3(-0.5, 0.5, 1.25)], [Vector3(0.1, -0.06, -0.14), Vector3(-1.35, -0.5, -0.95)]],
	[[Vector3(-0.08, 0.28, 0.04), Vector3(0.35, 0.0, 0.1)], [Vector3(-0.16, -0.08, -0.2), Vector3(-1.9, 0.1, 0.2)]],
]
const THRUST: Array[Array] = [[Vector3(0.03, 0.02, 0.16), Vector3(-1.1, 0.1, -0.1)], [Vector3(-0.12, 0.08, -0.42), Vector3(-1.5, 0.15, 0.0)]]
const THRUSTING_MODELS: Array[String] = ["spear", "combat_knife", "bone_knife", "swordfish", "fishing_rod"]


class Spring:
	var value: Vector3 = Vector3.ZERO
	var velocity: Vector3 = Vector3.ZERO

	func step(delta: float, stiffness: float, damping: float) -> void:
		velocity += (-stiffness * value - damping * velocity) * delta
		value += velocity * delta


@export var weapon_view_scene: PackedScene

var _is_viewmodel: bool = false
var _views: Array[WeaponView] = []
var _current: WeaponView = null
var _weapon: WeaponData
var _offset: Spring = Spring.new()
var _tilt: Spring = Spring.new()
var _equip_offset: float = 0.0
var _reload_pose: float = 0.0
## Moves the left hand off the gun, in gun space.
var _support_offset: Vector3 = Vector3.ZERO
var _sway: Vector2 = Vector2.ZERO
var _bob_phase: float = 0.0
var _bob_strength: float = 0.0
var _breath: float = 0.0
var _charge: float = 0.0
var _swing_count: int = 0
var _swing_from: Array = MELEE_REST
var _swing_to: Array = MELEE_REST
var _swing_progress: float = 1.0
var _equip_tween: Tween
var _action_tween: Tween


## Instantiates everything up front, so a swap only toggles visibility.
func build(weapons: Array[WeaponData], is_viewmodel: bool) -> void:
	_is_viewmodel = is_viewmodel
	for weapon: WeaponData in weapons:
		var view: WeaponView = weapon_view_scene.instantiate()
		view.visible = false
		add_child(view)
		view.configure(weapon, is_viewmodel)
		_views.append(view)


func equip(index: int) -> void:
	if _current != null:
		_current.visible = false
	_current = _views[index]
	_weapon = _current.weapon
	_current.visible = true
	_stop(_action_tween)
	_reload_pose = 0.0
	_charge = 0.0
	_support_offset = Vector3.ZERO
	_swing_from = MELEE_REST
	_swing_to = MELEE_REST
	_equip_offset = 1.0
	_equip_tween = _restart(_equip_tween)
	_equip_tween.tween_property(self, "_equip_offset", 0.0, EQUIP_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	cue_reached.emit(&"equip")


## `aim_amount` 0..1 steadies the gun.
func kick(aim_amount: float) -> void:
	_charge = 0.0
	if _weapon.fire_mode == "beam":
		_nudge(Vector3(randf_range(-0.05, 0.05), randf_range(-0.05, 0.05), 0.15), Vector3(randf_range(-0.2, 0.3), randf_range(-0.2, 0.2), 0.0))
		return
	_current.flash()
	var strength: float = clampf(0.7 + _weapon.recoil_kick * 0.27, 0.7, 2.3) * lerpf(1.0, 0.55, aim_amount)
	_offset.velocity += Vector3(randf_range(-0.12, 0.12), 0.25, 2.5) * strength
	_tilt.velocity += Vector3(4.6 * lerpf(1.0, 0.4, aim_amount), randf_range(-1.4, 1.4), randf_range(-3.0, 3.0)) * strength
	var cycle: StringName = _weapon.get_cycle_cue()
	if cycle.is_empty():
		return
	_action_tween = _restart(_action_tween)
	_action_tween.tween_interval(CYCLE_DELAY)
	_action_tween.tween_callback(cue_reached.emit.bind(cycle))
	_action_tween.tween_callback(_nudge.bind(Vector3(0.0, -0.2, 0.5), Vector3(-0.8, 0.0, 2.2)))
	_action_tween.tween_property(self, "_support_offset", Vector3(0.0, 0.0, 0.08), 0.12)
	_action_tween.tween_interval(0.05)
	_action_tween.tween_property(self, "_support_offset", Vector3.ZERO, 0.12)
	_action_tween.parallel().tween_callback(_nudge.bind(Vector3(0.0, 0.0, -0.5), Vector3(0.6, 0.0, -2.0)))


func reload(duration: float) -> void:
	_charge = 0.0
	_action_tween = _restart(_action_tween)
	var tween: Tween = _action_tween
	if _weapon.quirk == "throw_reload":
		# The gun is gone; a new one is conjured up.
		cue_reached.emit(&"knife_swing")
		_nudge(Vector3(0.0, 1.5, -4.0), Vector3(-9.0, 0.0, 4.0))
		tween.tween_property(self, "_equip_offset", 2.2, 0.1)
		tween.tween_interval(duration * 0.6)
		tween.tween_callback(cue_reached.emit.bind(&"equip"))
		tween.tween_property(self, "_equip_offset", 0.0, duration * 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		return
	tween.tween_property(self, "_reload_pose", 1.0, duration * MAGAZINE_OUT).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(cue_reached.emit.bind(&"reload_out"))
	tween.tween_callback(_nudge.bind(Vector3(0.0, -0.5, 0.0), Vector3(1.2, 0.0, -1.5)))
	tween.tween_property(self, "_support_offset", Vector3(-0.05, -0.28, 0.16), duration * 0.18).set_trans(Tween.TRANS_SINE)
	tween.tween_property(self, "_support_offset", Vector3(0.0, -0.08, 0.1), duration * 0.22).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(cue_reached.emit.bind(&"reload_in"))
	tween.tween_callback(_nudge.bind(Vector3(0.0, 0.9, 0.0), Vector3(2.0, 0.0, 1.0)))
	tween.tween_property(self, "_support_offset", Vector3.ZERO, duration * (RACK - MAGAZINE_IN)).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(cue_reached.emit.bind(&"reload_rack"))
	tween.tween_callback(_nudge.bind(Vector3(0.0, 0.0, 0.9), Vector3(1.5, 0.0, 2.0)))
	tween.tween_property(self, "_reload_pose", 0.0, duration * (1.0 - RACK)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func swing() -> void:
	var slash: Array = THRUST if _weapon.model in THRUSTING_MODELS else SLASHES[_swing_count % SLASHES.size()]
	_swing_count += 1
	var duration: float = minf(1.0 / _weapon.fire_rate, 0.75)
	_action_tween = _restart(_action_tween)
	_move_swing(MELEE_REST, slash[0], duration * 0.22, Tween.EASE_OUT)
	_action_tween.tween_callback(cue_reached.emit.bind(&"knife_swing"))
	_move_swing(slash[0], slash[1], duration * 0.2, Tween.EASE_IN)
	_move_swing(slash[1], MELEE_REST, duration * 0.5, Tween.EASE_IN_OUT)


## The gun makes room for a hand that throws something.
func toss(duration: float) -> void:
	_equip_tween = _restart(_equip_tween)
	_equip_tween.tween_property(self, "_equip_offset", 0.75, duration * 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_equip_tween.tween_property(self, "_equip_offset", 0.0, duration * 0.7).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_nudge(Vector3(0.0, 0.3, -1.6), Vector3(-2.0, 0.0, 1.0))


## Shakes the hands when a melee weapon connects.
func jolt() -> void:
	_nudge(Vector3(0.0, 0.4, 1.4), Vector3(3.5, 0.0, 2.0))


## `impact_speed` in metres per second.
func land(impact_speed: float) -> void:
	_nudge(Vector3(0.0, -0.09, 0.0) * impact_speed, Vector3(-0.14, 0.0, 0.0) * impact_speed)


func set_charge(amount: float) -> void:
	_charge = amount


func is_equipped() -> bool:
	return _current != null


func get_grip_transform() -> Transform3D:
	return _current.global_transform


## Whether the left hand wraps the gun from below, rather than holding a handle.
func is_support_below() -> bool:
	return _current.assembly.has_support and not _current.assembly.vertical_support


## However absurd its size, a melee weapon is swung with one hand.
func uses_left_hand() -> bool:
	return not _weapon.is_melee()


func get_support_transform() -> Transform3D:
	return _current.global_transform.translated_local(_current.assembly.support + _support_offset)


func get_muzzle_position() -> Vector3:
	return _current.muzzle_point.global_position


func get_ejection_position() -> Vector3:
	return _current.to_global(Vector3(0.02, _current.assembly.top * 0.7, -0.05))


## Composes all layers. `look_delta` is how far the view turned this frame, in radians.
func animate(delta: float, look_delta: Vector2, local_velocity: Vector3, grounded: bool, aim_amount: float, sprint_amount: float) -> void:
	var step: float = minf(delta, 1.0 / 30.0)
	_offset.step(step, 260.0, 23.0)
	_tilt.step(step, 210.0, 19.0)
	if _charge > 0.0:
		_nudge(Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), 0.0) * _charge * 0.35, Vector3.ZERO)

	_current.show_charm(aim_amount < 0.15)
	var steadiness: float = lerpf(1.0, 0.18, aim_amount)
	var sway_target: Vector2 = (look_delta / maxf(delta, 0.001) * 0.016 * SWAY_PER_RADIAN).limit_length(MAX_SWAY)
	_sway = _sway.lerp(sway_target, 1.0 - exp(-12.0 * delta))
	var speed: float = Vector2(local_velocity.x, local_velocity.z).length()
	_bob_phase = fmod(_bob_phase + speed * BOB_PER_METRE * delta, TAU)
	_bob_strength = move_toward(_bob_strength, clampf(speed / 8.0, 0.0, 1.0) if grounded else 0.0, delta * 5.0)
	_breath = fmod(_breath + delta * 1.7, TAU)
	var bob: Vector3 = Vector3(sin(_bob_phase) * 0.02, -absf(cos(_bob_phase)) * 0.018, 0.0) * _bob_strength * (1.0 + sprint_amount * 0.8)
	bob.y += sin(_breath) * 0.0022
	var lean: Vector3 = Vector3(-local_velocity.x * 0.0022, -local_velocity.y * 0.0035, 0.0).clampf(-0.035, 0.035)

	var base: Vector3
	var pose: Quaternion = Quaternion.IDENTITY
	if _weapon.is_melee():
		base = (MELEE_VIEWMODEL_POSITION if _is_viewmodel else MELEE_CHARACTER_POSITION) + (_swing_from[0] as Vector3).lerp(_swing_to[0], _swing_progress)
		pose = Quaternion.from_euler(_swing_from[1]).slerp(Quaternion.from_euler(_swing_to[1]), _swing_progress)
	else:
		var aim_position: Vector3 = _get_aim_position()
		base = (_get_hip_position() if _is_viewmodel else CHARACTER_POSITION).lerp(aim_position, smoothstep(0.0, 1.0, aim_amount))
		base += SPRINT_OFFSET * sprint_amount
	position = base + (bob + lean + Vector3(_sway.x, -_sway.y, 0.0)) * steadiness + _offset.value \
			+ Vector3(0.0, -_equip_offset * 0.32 - _reload_pose * 0.05, _reload_pose * 0.03 + _charge * 0.03)
	var turn: Vector3 = _tilt.value + (Vector3.ZERO if _weapon.is_melee() else SPRINT_ROTATION * sprint_amount) \
			+ Vector3(-_sway.y * 1.2, _sway.x * 1.6, _sway.x * 2.2 - local_velocity.x * 0.007 + sin(_bob_phase) * 0.02 * _bob_strength) * steadiness \
			+ Vector3(-_equip_offset * 0.9 + _reload_pose * 0.22, _reload_pose * 0.3, _equip_offset * 0.35 - _reload_pose * 0.42)
	quaternion = Quaternion.from_euler(turn) * pose


func _get_aim_position() -> Vector3:
	if not _weapon.has_glass():
		return Vector3(0.0, -_current.assembly.top - 0.008, AIM_DISTANCE)
	var glass: Vector3 = _current.assembly.glass_center
	return Vector3(0.0, -glass.y, -GLASS_DISTANCE - glass.z)


## Bulky guns are held lower, further out and further away, so every gun leaves the view open.
func _get_hip_position() -> Vector3:
	var bounds: AABB = _current.assembly.bounds
	var offset: Vector3 = Vector3(
			clampf(bounds.size.x * 0.5 - 0.035, 0.0, 0.1),
			-clampf(bounds.end.y - 0.1, 0.0, 0.16),
			-clampf((bounds.end.z - 0.12) * 0.55, 0.0, 0.17) - clampf(bounds.size.x - 0.12, 0.0, 0.2))
	return VIEWMODEL_POSITION + offset


func _move_swing(from: Array, to: Array, duration: float, easing: Tween.EaseType) -> void:
	_action_tween.tween_callback(func() -> void:
		_swing_from = from
		_swing_to = to
		_swing_progress = 0.0)
	_action_tween.tween_property(self, "_swing_progress", 1.0, duration).from(0.0).set_trans(Tween.TRANS_QUAD).set_ease(easing)


func _nudge(offset_velocity: Vector3, tilt_velocity: Vector3) -> void:
	_offset.velocity += offset_velocity
	_tilt.velocity += tilt_velocity


func _restart(tween: Tween) -> Tween:
	_stop(tween)
	return create_tween()


func _stop(tween: Tween) -> void:
	if tween != null:
		tween.kill()
