class_name Shot
extends RefCounted
## Everything about one trigger pull that matters after it left the gun.

var weapon: WeaponData
## The shooter's tier at that moment, so late hits cannot advance a newer weapon.
var weapon_tier: int = -1
var shooter_id: int = 0
var damage: float = 0.0
var size: float = 1.0
var element: String = "none"
## A thrown gun or a last-bullet special overrides what the weapon normally does on impact.
var impact: String = "none"
var blast_radius: float = 0.0
## Metres before it fades and drops.
var range_left: float = 0.0


static func create(from_weapon: WeaponData, tier: int, shooter: int) -> Shot:
	var shot: Shot = Shot.new()
	shot.weapon = from_weapon
	shot.weapon_tier = tier
	shot.shooter_id = shooter
	shot.damage = from_weapon.damage
	shot.size = from_weapon.projectile_size
	shot.element = from_weapon.element
	shot.range_left = from_weapon.effective_range
	if from_weapon.quirk == "random_element":
		shot.element = WeaponData.ELEMENTS[randi_range(1, WeaponData.ELEMENTS.size() - 1)]
	shot.impact = from_weapon.impact
	shot.blast_radius = from_weapon.blast_radius
	return shot


## The same shot with a fraction of its damage, for splinters and lightning.
func weaken(factor: float) -> Shot:
	var weaker: Shot = Shot.new()
	weaker.weapon = weapon
	weaker.weapon_tier = weapon_tier
	weaker.shooter_id = shooter_id
	weaker.damage = damage * factor
	weaker.size = size
	weaker.element = element
	weaker.impact = impact
	weaker.blast_radius = blast_radius
	weaker.range_left = range_left
	return weaker


## A spent shot still hurts a little, but its tricks no longer work.
func fade(falloff: float) -> Shot:
	if falloff > 0.5:
		return self
	var spent: Shot = weaken(1.0)
	spent.element = "none"
	spent.impact = "none"
	return spent
