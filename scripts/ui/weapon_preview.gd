class_name WeaponPreview
extends VBoxContainer
## A slowly swaying model and stat bars for one weapon.

const SWAY_SPEED: float = 0.9
const SWAY_ANGLE: float = 0.5
const SHOWN_LENGTH: float = 1.25
## Damage of one shot that fills the bar.
const FULL_DAMAGE: float = 150.0

var _time: float = 0.0

@onready var _turntable: Node3D = %Turntable
@onready var _view: WeaponView = %View
@onready var _name: Label = %PreviewName
@onready var _summary: Label = %PreviewSummary
@onready var _flavor: Label = %PreviewFlavor
@onready var _damage: ProgressBar = %DamageBar
@onready var _rate: ProgressBar = %RateBar
@onready var _accuracy: ProgressBar = %AccuracyBar
@onready var _handling: ProgressBar = %HandlingBar


func show_weapon(weapon: WeaponData) -> void:
	visible = weapon != null
	if weapon == null:
		return
	_view.configure(weapon, false)
	# Every weapon fills the frame and turns about its middle. Melee weapons are laid on their side.
	var bounds: AABB = _view.assembly.bounds
	var lay_down: Basis = Basis(Vector3.RIGHT, -PI * 0.5) if weapon.is_melee() else Basis.IDENTITY
	var fit: float = SHOWN_LENGTH / maxf(bounds.size.y, bounds.size.z)
	_view.basis = lay_down.scaled(Vector3.ONE * fit)
	_view.position = -(_view.basis * bounds.get_center())
	var rarity: int = weapon.get_rarity()
	_name.text = weapon.display_name
	_name.add_theme_color_override("font_color", WeaponData.RARITY_COLORS[rarity])
	var amount: String = "melee" if weapon.is_melee() else "%d rounds" % weapon.magazine_size
	_summary.text = "\n".join(["%s, %s" % [WeaponData.RARITIES[rarity], amount], "Made by %s" % weapon.maker] + weapon.describe() + weapon.get_drawbacks())
	_flavor.text = weapon.flavor_text
	var tween: Tween = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_damage, "value", weapon.damage * weapon.pellets / FULL_DAMAGE, 0.4)
	tween.tween_property(_rate, "value", weapon.fire_rate / WeaponData.LIMITS["fire_rate"].y, 0.4)
	tween.tween_property(_accuracy, "value", 1.0 - weapon.spread / WeaponData.LIMITS["spread"].y, 0.4)
	tween.tween_property(_handling, "value", 1.0 - (weapon.reload_time + weapon.recoil_kick * 0.5) / 6.5, 0.4)


func _process(delta: float) -> void:
	_time += delta
	# A quarter turn shows the gun from the side.
	_turntable.rotation.y = PI * 0.5 + sin(_time * SWAY_SPEED) * SWAY_ANGLE
