class_name WeaponAnimator
extends Node3D
## The WeaponMount: holds every ladder weapon pre-instantiated and animates it purely in code.
## Impulses (recoil, landing, magazine changes) go through springs, so they add up and never snap.

## A mechanical sound belongs to this moment of the animation.
signal cue_reached(cue: StringName)

const VIEWMODEL_POSITION: Vector3 = Vector3(0.15, -0.17, -0.34)
## Moves long-stocked guns out of the middle of the view.
const STOCK_OFFSET: Vector3 = Vector3(0.035, -0.05, -0.07)
const CHARACTER_POSITION: Vector3 = Vector3(0.14, -0.3, -0.36)
const AIM_DISTANCE: float = -0.3
const SPRINT_OFFSET: Vector3 = Vector3(0.02, -0.07, 0.03)
const SPRINT_ROTATION: Vector3 = Vector3(-0.3, 0.55, 0.12)
const EQUIP_TIME: float = 0.3
const MELEE_TIME: float = 0.3
const CYCLE_DELAY: float = 0.16
const SWAY_PER_RADIAN: float = 0.6
const MAX_SWAY: float = 0.05
const BOB_PER_METRE: float = 1.55
## Moments within a reload, as fractions of its duration.
const MAGAZINE_OUT: float = 0.18
const MAGAZINE_IN: float = 0.58
const RACK: float = 0.8


class Spring:
	var value: Vector3 = Vector3.ZERO
	var velocity: Vector3 = Vector3.ZERO

	func step(delta: float, stiffness: float, damping: float) -> void:
		velocity += (-stiffness * value - damping * velocity) * delta
		value += velocity * delta


@export var weapon_view_scene: PackedScene

var rest_position: Vector3 = VIEWMODEL_POSITION

var _views: Array[WeaponView] = []
var _stock_offset: Vector3 = Vector3.ZERO
var _current: WeaponView = null
var _weapon: WeaponData
var _offset: Spring = Spring.new()
var _tilt: Spring = Spring.new()
var _equip_offset: float = 0.0
var _reload_pose: float = 0.0
var _swing: float = 0.0
## Moves the left hand off the gun, in gun space.
var _support_offset: Vector3 = Vector3.ZERO
var _sway: Vector2 = Vector2.ZERO
var _bob_phase: float = 0.0
var _bob_strength: float = 0.0
var _breath: float = 0.0
var _equip_tween: Tween
var _action_tween: Tween
var _swing_tween: Tween

@onready var _knife: Node3D = %Knife


func _ready() -> void:
	_knife.visible = false


## Instantiates the whole ladder up front, so a tier change only toggles visibility.
func build(ladder: Array[WeaponData], is_viewmodel: bool) -> void:
	rest_position = VIEWMODEL_POSITION if is_viewmodel else CHARACTER_POSITION
	_stock_offset = STOCK_OFFSET if is_viewmodel else Vector3.ZERO
	for weapon: WeaponData in ladder:
		var view: WeaponView = weapon_view_scene.instantiate()
		view.visible = false
		add_child(view)
		view.configure(weapon, is_viewmodel)
		_views.append(view)
	if is_viewmodel:
		for part: MeshInstance3D in _knife.find_children("*", "MeshInstance3D", true, false):
			WeaponView.make_viewmodel(part)


func equip(index: int, weapon: WeaponData) -> void:
	if _current != null:
		_current.visible = false
	_weapon = weapon
	_current = _views[index]
	_current.visible = true
	_stop(_action_tween)
	_reload_pose = 0.0
	_support_offset = Vector3.ZERO
	_equip_offset = 1.0
	_equip_tween = _restart(_equip_tween)
	_equip_tween.tween_property(self, "_equip_offset", 0.0, EQUIP_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	cue_reached.emit(&"equip")


## `aim_amount` 0..1 steadies the gun.
func kick(aim_amount: float) -> void:
	_current.flash()
	var strength: float = clampf(0.55 + _weapon.recoil_kick * 0.22, 0.55, 1.6) * lerpf(1.0, 0.55, aim_amount)
	_offset.velocity += Vector3(randf_range(-0.12, 0.12), 0.25, 2.7) * strength
	_tilt.velocity += Vector3(4.6 * lerpf(1.0, 0.4, aim_amount), randf_range(-1.4, 1.4), randf_range(-3.0, 3.0)) * strength
	var cycle: StringName = _weapon.get_cycle_cue()
	if cycle.is_empty():
		return
	_action_tween = _restart(_action_tween)
	_action_tween.tween_interval(CYCLE_DELAY)
	_action_tween.tween_callback(cue_reached.emit.bind(cycle))
	_action_tween.tween_callback(_nudge.bind(Vector3(0.0, -0.2, 0.5), Vector3(-0.8, 0.0, 2.2)))
	_action_tween.tween_property(self, "_support_offset", Vector3(0.0, 0.0, 0.1), 0.12)
	_action_tween.tween_interval(0.05)
	_action_tween.tween_property(self, "_support_offset", Vector3.ZERO, 0.12)
	_action_tween.parallel().tween_callback(_nudge.bind(Vector3(0.0, 0.0, -0.5), Vector3(0.6, 0.0, -2.0)))


func reload(duration: float) -> void:
	_action_tween = _restart(_action_tween)
	var tween: Tween = _action_tween
	tween.tween_property(self, "_reload_pose", 1.0, duration * MAGAZINE_OUT).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(cue_reached.emit.bind(&"reload_out"))
	tween.tween_callback(_nudge.bind(Vector3(0.0, -0.5, 0.0), Vector3(1.2, 0.0, -1.5)))
	tween.tween_property(self, "_support_offset", Vector3(-0.05, -0.32, 0.18), duration * 0.18).set_trans(Tween.TRANS_SINE)
	tween.tween_property(self, "_support_offset", Vector3(0.0, -0.1, 0.12), duration * 0.22).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(cue_reached.emit.bind(&"reload_in"))
	tween.tween_callback(_nudge.bind(Vector3(0.0, 0.9, 0.0), Vector3(2.0, 0.0, 1.0)))
	tween.tween_property(self, "_support_offset", Vector3.ZERO, duration * (RACK - MAGAZINE_IN)).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(cue_reached.emit.bind(&"reload_rack"))
	tween.tween_callback(_nudge.bind(Vector3(0.0, 0.0, 0.9), Vector3(1.5, 0.0, 2.0)))
	tween.tween_property(self, "_reload_pose", 0.0, duration * (1.0 - RACK)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func melee() -> void:
	_knife.visible = true
	_nudge(Vector3(0.6, -0.8, 0.5), Vector3(-2.0, -3.0, -3.0))
	_swing_tween = _restart(_swing_tween)
	_swing_tween.tween_property(self, "_swing", 1.0, MELEE_TIME * 0.3).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	_swing_tween.tween_property(self, "_swing", 0.0, MELEE_TIME * 0.7)
	_swing_tween.tween_property(_knife, "visible", false, 0.0)


## `impact_speed` in metres per second.
func land(impact_speed: float) -> void:
	_nudge(Vector3(0.0, -0.09, 0.0) * impact_speed, Vector3(-0.14, 0.0, 0.0) * impact_speed)


func is_equipped() -> bool:
	return _current != null


func is_support_on_grip() -> bool:
	return not _current.has_foregrip


func get_grip_transform() -> Transform3D:
	return _current.global_transform.translated_local(_current.grip_position)


func get_support_transform() -> Transform3D:
	# The knife is in the left hand while it swings.
	if _knife.visible:
		return _knife.global_transform
	return _current.global_transform.translated_local(_current.support_position + _support_offset)


func get_muzzle_position() -> Vector3:
	return _current.muzzle_point.global_position


func get_ejection_position() -> Vector3:
	return _current.to_global(Vector3(0.02, _current.top_height * 0.7, -0.05))


## Composes all layers. `look_delta` is how far the view turned this frame, in radians.
func animate(delta: float, look_delta: Vector2, local_velocity: Vector3, grounded: bool, aim_amount: float, sprint_amount: float) -> void:
	var step: float = minf(delta, 1.0 / 30.0)
	_offset.step(step, 260.0, 23.0)
	_tilt.step(step, 210.0, 19.0)

	var steadiness: float = lerpf(1.0, 0.18, aim_amount)
	var sway_target: Vector2 = (look_delta / maxf(delta, 0.001) * 0.016 * SWAY_PER_RADIAN).limit_length(MAX_SWAY)
	_sway = _sway.lerp(sway_target, 1.0 - exp(-12.0 * delta))
	var speed: float = Vector2(local_velocity.x, local_velocity.z).length()
	_bob_phase = fmod(_bob_phase + speed * BOB_PER_METRE * delta, TAU)
	_bob_strength = move_toward(_bob_strength, clampf(speed / 8.0, 0.0, 1.0) if grounded else 0.0, delta * 5.0)
	_breath = fmod(_breath + delta * 1.7, TAU)
	var bob: Vector3 = Vector3(sin(_bob_phase) * 0.02, -absf(cos(_bob_phase)) * 0.018, 0.0) * _bob_strength * (1.0 + sprint_amount * 0.8)
	bob.y += sin(_breath) * 0.0022

	var aim_position: Vector3 = Vector3(0.0, -_current.top_height - 0.008, AIM_DISTANCE)
	var hip_position: Vector3 = rest_position + _stock_offset * _current.stock_length
	var base: Vector3 = hip_position.lerp(aim_position, smoothstep(0.0, 1.0, aim_amount))
	var lean: Vector3 = Vector3(-local_velocity.x * 0.0022, -local_velocity.y * 0.0035, 0.0).clampf(-0.035, 0.035)
	position = base + SPRINT_OFFSET * sprint_amount + (bob + lean + Vector3(_sway.x, -_sway.y, 0.0)) * steadiness + _offset.value \
			+ Vector3(0.0, -_equip_offset * 0.32 - _reload_pose * 0.05, _reload_pose * 0.03)
	rotation = _tilt.value + SPRINT_ROTATION * sprint_amount \
			+ Vector3(-_sway.y * 1.2, _sway.x * 1.6, _sway.x * 2.2 - local_velocity.x * 0.007 + sin(_bob_phase) * 0.02 * _bob_strength) * steadiness \
			+ Vector3(-_equip_offset * 0.9 + _reload_pose * 0.22, _reload_pose * 0.3, _equip_offset * 0.35 - _reload_pose * 0.42)
	# The knife stabs across the view from the off hand.
	_knife.position = Vector3(-0.42 + _swing * 0.26, -0.12 + _swing * 0.17, 0.1 - _swing * 0.3)
	_knife.rotation = Vector3(0.75 - _swing * 0.45, 0.5 - _swing * 1.25, -0.5)


func _nudge(offset_velocity: Vector3, tilt_velocity: Vector3) -> void:
	_offset.velocity += offset_velocity
	_tilt.velocity += tilt_velocity


func _restart(tween: Tween) -> Tween:
	_stop(tween)
	return create_tween()


func _stop(tween: Tween) -> void:
	if tween != null:
		tween.kill()
