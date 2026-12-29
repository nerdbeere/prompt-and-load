class_name WeaponPreview
extends VBoxContainer
## A slowly swaying model and stat bars for one weapon.

const SWAY_SPEED: float = 0.9
const SWAY_ANGLE: float = 0.5
const SHOWN_LENGTH: float = 1.25

var _time: float = 0.0

@onready var _turntable: Node3D = %Turntable
@onready var _view: WeaponView = %View
@onready var _name: Label = %PreviewName
@onready var _summary: Label = %PreviewSummary
@onready var _damage: ProgressBar = %DamageBar
@onready var _rate: ProgressBar = %RateBar
@onready var _accuracy: ProgressBar = %AccuracyBar
@onready var _handling: ProgressBar = %HandlingBar


func show_weapon(weapon: WeaponData) -> void:
	visible = weapon != null
	if weapon == null:
		return
	_view.configure(weapon, false)
	# Every gun fills the frame and turns about its middle.
	var fit: float = SHOWN_LENGTH / _view.bounds.size.z
	_view.scale = Vector3.ONE * fit
	_view.position = -_view.bounds.get_center() * fit
	_name.text = weapon.display_name
	var kind: String = "Explosive" if weapon.blast_radius > 0.0 else weapon.fire_mode.capitalize()
	_summary.text = "%s, %d rounds" % [kind, weapon.magazine_size]
	var tween: Tween = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_damage, "value", weapon.damage * weapon.pellets / WeaponData.MAX_DAMAGE_PER_SHOT, 0.4)
	tween.tween_property(_rate, "value", weapon.fire_rate / WeaponData.LIMITS["fire_rate"].y, 0.4)
	tween.tween_property(_accuracy, "value", 1.0 - weapon.spread / WeaponData.LIMITS["spread"].y, 0.4)
	tween.tween_property(_handling, "value", 1.0 - (weapon.reload_time + weapon.recoil_kick * 0.5) / 6.5, 0.4)


func _process(delta: float) -> void:
	_time += delta
	# A quarter turn shows the gun from the side.
	_turntable.rotation.y = PI * 0.5 + sin(_time * SWAY_SPEED) * SWAY_ANGLE
