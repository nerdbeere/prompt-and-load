class_name WeaponData
extends Resource
## The single data contract for every weapon: default or prompted, gun or melee.
## Everything a weapon can be is a pick from the lists below, so any combination works.

const FIRE_MODES: Array[String] = ["semi", "auto", "burst", "shotgun", "charge", "spinup", "beam", "melee"]
const FLIGHTS: Array[String] = ["straight", "ricochet", "homing", "boomerang", "lobbed", "growing", "splitting"]
const IMPACTS: Array[String] = ["none", "explode", "sticky", "chain", "black_hole", "knockback"]
const ELEMENTS: Array[String] = ["none", "fire", "ice", "shock", "acid", "slag"]
const QUIRKS: Array[String] = ["none", "throw_reload", "rocket_jump", "life_steal", "big_last_shot", "hits_refund_ammo", "random_element", "steadies", "talks"]
## In the order the finish shader numbers them.
const FINISHES: Array[String] = ["factory", "gold", "rust", "ice", "lava", "glitch", "neon", "chrome", "candy", "camo", "slime", "galaxy"]
## Firing sounds, each a `fire_<name>` cue.
const SOUNDS: Array[String] = ["pistol", "revolver", "smg", "rifle", "shotgun", "sniper", "laser", "plasma", "launcher", "melee"]
const RARITIES: Array[String] = ["Common", "Uncommon", "Rare", "Epic", "Legendary"]
const RARITY_COLORS: Array[Color] = [Color("d8d3c4"), Color("5fbf4a"), Color("4a90e8"), Color("a855e0"), Color("ff9a1f")]
const ELEMENT_COLORS: Dictionary[String, Color] = {
	"none": Color("fff0c8"), "fire": Color("ff7a24"), "ice": Color("7fdcff"),
	"shock": Color("fff04a"), "acid": Color("8ce63c"), "slag": Color("b465ff"),
}

## Fun comes first, so there is no damage budget. These limits only keep a match playable.
const LIMITS: Dictionary[String, Vector2] = {
	"damage": Vector2(3.0, 250.0),
	"fire_rate": Vector2(0.4, 20.0),
	"magazine_size": Vector2(1.0, 150.0),
	"reload_time": Vector2(0.4, 4.0),
	"spread": Vector2(0.0, 12.0),
	"recoil_kick": Vector2(0.0, 9.0),
	"projectile_speed": Vector2(12.0, 140.0),
	"blast_radius": Vector2(0.0, 5.0),
	"projectile_size": Vector2(0.3, 4.0),
	"headshot_multiplier": Vector2(1.0, 4.0),
	"reach": Vector2(1.8, 4.5),
}
const MAX_PELLETS: int = 14
## Metres until a weapon starts to lose its punch, by sound because that tells the kind of weapon.
const RANGES: Dictionary[String, float] = {
	"pistol": 22.0, "revolver": 30.0, "smg": 17.0, "rifle": 34.0, "shotgun": 12.0, "sniper": 95.0,
	"laser": 28.0, "plasma": 28.0, "launcher": 40.0, "melee": 4.0,
}
const MAX_PELLET_RANGE: float = 13.0
## Shots that find their own way have to be fired from closer.
const HOMING_RANGE_FACTOR: float = 0.6
## Damage left at twice the range and beyond.
const FAR_DAMAGE: float = 0.12
## What a behaviour is worth, for weighing one weapon against another.
const POWER_FACTORS: Dictionary[String, float] = {
	"homing": 1.5, "ricochet": 1.15, "boomerang": 1.15, "splitting": 1.25, "growing": 1.1,
	"explode": 1.35, "sticky": 1.25, "chain": 1.3, "black_hole": 1.5, "knockback": 1.1,
	"fire": 1.2, "ice": 1.35, "shock": 1.15, "acid": 1.3, "slag": 1.3,
	"life_steal": 1.25, "hits_refund_ammo": 1.1, "big_last_shot": 1.1, "random_element": 1.2,
}
## The power of a plain, good rifle. Anything above pays for it.
const FAIR_POWER: float = 215.0
const FAIR_MELEE_POWER: float = 190.0
## Beyond this many times the fair power, damage itself is squeezed as well.
const SQUEEZE_FROM: float = 2.0
const SLOWEST: float = 0.68
## Enough for somebody at full health.
const ONE_HIT_KILL: float = 150.0
## Degrees added by firing without a pause. Letting go for a moment brings the aim back, so long
## bursts belong at close range.
const BLOOM: Dictionary[String, float] = {
	"semi": 1.4, "auto": 2.6, "burst": 1.6, "shotgun": 1.0, "charge": 0.0, "spinup": 2.2, "beam": 1.1, "melee": 0.0,
}
## Degrees added when a weapon is not aimed down its sights.
const HIP_SPREAD: float = 0.7
## Slower than this and a weapon is a chore, however funny.
const MIN_DPS: float = 45.0
const MIN_MELEE_DAMAGE: float = 34.0
## Pellets times shots per second; keeps the number of things in the air sane.
const MAX_PROJECTILES_PER_SECOND: float = 45.0
const DEFAULT_PROJECTILE_SPEED: float = 48.0
const SCALE_LIMITS: Vector2 = Vector2(0.5, 1.8)
const AIMED_SPREAD: float = 0.5
## Through the glass of an open sight. The bare gun is a little less exact.
const GLASS_SPREAD: float = 0.4
const MAX_NAME_LENGTH: int = 28
const MAX_PROMPT_LENGTH: int = 140
const MAX_FLAVOR_LENGTH: int = 90
const MAX_QUIPS: int = 4

@export var id: String = ""
@export var display_name: String = "Weapon"
@export var prompt_text: String = ""
## Who came up with it.
@export var maker: String = "Prompt & Load"
## The red line on the weapon card.
@export var flavor_text: String = ""
## What a talking weapon says.
@export var quips: PackedStringArray = []

@export_group("Handling")
@export_enum("semi", "auto", "burst", "shotgun", "charge", "spinup", "beam", "melee") var fire_mode: String = "semi"
@export var damage: float = 25.0
## Shots or swings per second.
@export var fire_rate: float = 4.0
@export var magazine_size: int = 12
@export var reload_time: float = 1.4
## Cone half-angle in degrees.
@export var spread: float = 0.5
## Upward view kick in degrees.
@export var recoil_kick: float = 1.0
@export var pellets: int = 1
## Damage factor for a hit on the head.
@export var headshot_multiplier: float = 1.8
## Metres a melee weapon reaches.
@export var reach: float = 2.4

## Metres; damage fades and shots drop beyond it.
@export var effective_range: float = 0.0
## Factor on the running speed while it is in the hands.
@export var move_speed: float = 1.0
## Set once the drawbacks below have been applied, so they are never applied twice.
@export var is_balanced: bool = false

@export_group("Behaviour")
## Metres per second; 0 means hitscan.
@export var projectile_speed: float = 0.0
@export var projectile_size: float = 1.0
@export var blast_radius: float = 0.0
@export var flight: String = "straight"
@export var impact: String = "none"
@export var element: String = "none"
@export var quirk: String = "none"

@export_group("Looks")
## One of SOUNDS.
@export var sound: String = "pistol"
## A gun or melee weapon in WeaponLibrary.
@export var model: String = "pistol_1"
## Guns that donate their part; empty keeps the model's own.
@export var barrel: String = ""
@export var stock: String = ""
@export var magazine: String = ""
## Attachments in WeaponLibrary, or empty.
@export var sight: String = ""
@export var underbarrel: String = ""
## A prop that dangles from the gun, and one that is fired instead of a bullet.
@export var charm: String = ""
@export var ammo_model: String = ""
@export var finish: String = "factory"
@export var color_primary: Color = Color.GRAY
@export var color_secondary: Color = Color("2b2b2e")
@export var color_accent: Color = Color("8a8a8a")
@export var scale_modifier: Vector3 = Vector3.ONE


func is_melee() -> bool:
	return fire_mode == "melee"


func is_hitscan() -> bool:
	return projectile_speed <= 0.0


## Held down rather than clicked.
func is_automatic() -> bool:
	return fire_mode in ["auto", "spinup", "beam"]


## Looks through a scope that fills the screen, rather than over the gun.
func is_scoped() -> bool:
	return WeaponSight.is_scope(sight)


## Has an open sight, with its reticle in the glass.
func has_glass() -> bool:
	return WeaponSight.has_glass(sight)


func get_zoom() -> float:
	return WeaponSight.get_zoom(sight)


## Cone half-angle in degrees for a shot from the hip or down the sights.
func get_spread(aiming: bool) -> float:
	if is_scoped():
		return spread if aiming else spread + WeaponSight.SIGHTS[sight]["hip_spread"]
	if aiming:
		return spread * (GLASS_SPREAD if has_glass() else AIMED_SPREAD)
	return spread + HIP_SPREAD


## Damage factor for a shot that travelled this far.
func get_falloff(distance: float) -> float:
	return clampf(remap(distance, effective_range, effective_range * 2.0, 1.0, FAR_DAMAGE), FAR_DAMAGE, 1.0)


## The numbers, for the weapon card.
func get_summary() -> String:
	var hit: String = "%d×%d" % [pellets, roundi(damage)] if pellets > 1 else str(roundi(damage))
	if is_melee():
		return "%s damage · %.1f swings a second" % [hit, fire_rate]
	var reach_text: String = "%d m range" % roundi(effective_range)
	return "%s damage · %.1f a second · %d rounds · %s" % [hit, fire_rate, magazine_size, reach_text]


## What the wearer pays for its power.
func get_drawbacks() -> Array[String]:
	var lines: Array[String] = []
	if move_speed <= 0.92:
		lines.append("Heavy: you run %d%% slower" % roundi((1.0 - move_speed) * 100.0))
	if recoil_kick >= 5.0:
		lines.append("Kicks like a mule")
	if reload_time >= 2.6 and not is_melee():
		lines.append("Slow to reload: %.1f s" % reload_time)
	if not is_melee() and effective_range <= MAX_PELLET_RANGE:
		lines.append("Only good up close")
	return lines


## The sound of working the action between shots, or none for self-loading weapons.
func get_cycle_cue() -> StringName:
	if fire_rate > 2.0:
		return &""
	if sound == "sniper":
		return &"cycle_bolt"
	return &"cycle_pump" if sound in ["shotgun", "launcher"] else &""


## How many special things it does, as an index into RARITIES.
func get_rarity() -> int:
	var specials: int = 0
	for is_special: bool in [
		flight != "straight", impact != "none", element != "none", quirk != "none",
		not ammo_model.is_empty(), fire_mode in ["charge", "spinup", "beam"],
	]:
		specials += int(is_special)
	return mini(specials, RARITIES.size() - 1)


## What the weapon does, for the weapon card.
func describe() -> Array[String]:
	var lines: Array[String] = []
	const TEXTS: Dictionary[String, String] = {
		"charge": "Hold to charge a bigger shot", "spinup": "Spins up to full speed", "beam": "Continuous beam",
		"ricochet": "Shots bounce towards enemies", "homing": "Shots chase enemies", "boomerang": "Shots come back",
		"lobbed": "Shots fly in an arc", "growing": "Shots grow as they fly", "splitting": "Shots split in the air",
		"explode": "Explodes", "sticky": "Sticks, then explodes", "chain": "Lightning jumps between enemies",
		"black_hole": "Opens a black hole", "knockback": "Sends people flying",
		"fire": "Sets people on fire", "ice": "Slows, then freezes", "shock": "Scrambles aim", "acid": "Long-lasting acid",
		"slag": "Target takes more damage", "throw_reload": "Reload by throwing it", "rocket_jump": "Recoil launches you",
		"life_steal": "Hits heal you", "big_last_shot": "Huge last shot", "hits_refund_ammo": "Hits refund ammo",
		"random_element": "Random element each shot", "steadies": "Steadier the longer you fire", "talks": "Has opinions",
	}
	for pick: String in [fire_mode, flight, impact, element, quirk]:
		if TEXTS.has(pick):
			lines.append(TEXTS[pick])
	if not ammo_model.is_empty():
		lines.append("Fires %ss" % ammo_model.replace("_", " ").trim_suffix("s"))
	if not sight.is_empty():
		lines.append("%s, %.1fx" % [sight.capitalize(), get_zoom()])
	return lines


## Makes any set of picks valid. Everything a generator produces goes through here.
func sanitize() -> void:
	var library: WeaponLibrary = WeaponLibrary.get_instance()
	display_name = display_name.strip_edges().left(MAX_NAME_LENGTH)
	if display_name.is_empty():
		display_name = "Unnamed Weapon"
	prompt_text = prompt_text.left(MAX_PROMPT_LENGTH)
	maker = maker.strip_escapes().strip_edges().left(MAX_NAME_LENGTH)
	flavor_text = flavor_text.strip_escapes().strip_edges().left(MAX_FLAVOR_LENGTH)
	fire_mode = _pick(fire_mode, FIRE_MODES, "semi")
	flight = _pick(flight, FLIGHTS, "straight")
	impact = _pick(impact, IMPACTS, "none")
	element = _pick(element, ELEMENTS, "none")
	quirk = _pick(quirk, QUIRKS, "none")
	finish = _pick(finish, FINISHES, "factory")
	sound = _pick(sound, SOUNDS, "pistol")
	for stat: String in ["damage", "fire_rate", "reload_time", "spread", "recoil_kick", "projectile_size", "headshot_multiplier", "reach"]:
		set(stat, _clamp_stat(stat, get(stat)))
	magazine_size = int(_clamp_stat("magazine_size", magazine_size))
	pellets = clampi(pellets, 1, MAX_PELLETS)
	for axis: int in 3:
		var value: float = scale_modifier[axis]
		scale_modifier[axis] = clampf(value, SCALE_LIMITS.x, SCALE_LIMITS.y) if is_finite(value) else 1.0
	charm = charm if library.props.has(charm) else ""
	ammo_model = ammo_model if library.props.has(ammo_model) else ""

	if is_melee():
		_sanitize_melee(library)
		_balance()
		return
	if not library.guns.has(model):
		model = "pistol_1"
	barrel = barrel if library.guns.has(barrel) and library.guns[barrel].has("barrel") else ""
	stock = stock if library.guns.has(stock) and library.guns[stock].has("stock") else ""
	magazine = magazine if library.guns.has(magazine) and library.guns[magazine].has("magazine") else ""
	sight = sight if library.attachments["sight"].has(sight) and WeaponSight.SIGHTS.has(sight) else ""
	underbarrel = underbarrel if library.attachments["underbarrel"].has(underbarrel) else ""

	# Some behaviours only make sense for something that flies.
	var needs_projectile: bool = flight not in ["straight", "ricochet"] or impact in ["sticky", "black_hole"] or not ammo_model.is_empty()
	if fire_mode == "beam":
		projectile_speed = 0.0
		ammo_model = ""
		flight = "ricochet" if flight == "ricochet" else "straight"
		impact = "none" if impact in ["sticky", "black_hole"] else impact
	elif needs_projectile and projectile_speed <= 0.0:
		projectile_speed = DEFAULT_PROJECTILE_SPEED
	projectile_speed = _clamp_stat("projectile_speed", projectile_speed) if projectile_speed > 0.0 else 0.0
	if impact in ["explode", "sticky"] and blast_radius <= 0.0:
		blast_radius = 2.5
	blast_radius = _clamp_stat("blast_radius", blast_radius) if impact in ["explode", "sticky"] else 0.0
	fire_rate = maxf(fire_rate, MIN_DPS / (damage * pellets))
	fire_rate = clampf(fire_rate, LIMITS["fire_rate"].x, minf(LIMITS["fire_rate"].y, MAX_PROJECTILES_PER_SECOND / pellets))
	_balance()


## Strong weapons stay strong, but they get heavy, kick harder, take longer to reload and spread
## more. Only the absurd ones lose damage too.
func _balance() -> void:
	if is_balanced:
		return
	is_balanced = true
	effective_range = RANGES[sound]
	if pellets > 1:
		effective_range = minf(effective_range, MAX_PELLET_RANGE)
	if flight == "homing":
		effective_range *= HOMING_RANGE_FACTOR
	move_speed = 1.06 if is_melee() else 0.86 if fire_mode == "spinup" else 0.92 if sound in ["sniper", "launcher"] else 1.0
	var excess: float = get_power() / (FAIR_MELEE_POWER if is_melee() else FAIR_POWER)
	if excess <= 1.0:
		return
	if excess > SQUEEZE_FROM:
		damage = _clamp_stat("damage", damage * pow(SQUEEZE_FROM / excess, 0.6))
	var price: float = minf(log(excess) / log(2.0), 2.0)
	move_speed = maxf(move_speed * (1.0 - 0.13 * price), SLOWEST)
	if is_melee():
		fire_rate = maxf(fire_rate * (1.0 - 0.12 * price), 0.6)
		return
	reload_time = _clamp_stat("reload_time", reload_time * (1.0 + 0.4 * price))
	recoil_kick = _clamp_stat("recoil_kick", recoil_kick * (1.0 + 0.4 * price) + 0.5 * price)
	spread = _clamp_stat("spread", spread + 0.4 * price)


## Roughly the damage per second in practice.
func get_power() -> float:
	var hit: float = damage * pellets
	var power: float = hit * fire_rate
	if fire_mode == "burst":
		# Half of the time is the pause between two bursts.
		power *= 0.6
	if hit >= ONE_HIT_KILL and not is_melee():
		# One hit, one kill.
		power *= 1.5
	for pick: String in [flight, impact, element, quirk]:
		power *= POWER_FACTORS.get(pick, 1.0)
	return power if is_melee() else power * clampf(effective_range / 28.0, 0.6, 1.15)


func _sanitize_melee(library: WeaponLibrary) -> void:
	if not library.melee.has(model):
		model = "combat_knife"
	sound = "melee"
	damage = maxf(damage, MIN_MELEE_DAMAGE)
	fire_rate = clampf(fire_rate, 0.7, 4.0)
	magazine_size = 1
	pellets = 1
	projectile_speed = 0.0
	flight = "straight"
	ammo_model = ""
	sight = ""
	impact = "none" if impact in ["sticky", "black_hole"] else impact
	blast_radius = _clamp_stat("blast_radius", maxf(blast_radius, 2.0)) if impact == "explode" else 0.0
	quirk = "none" if quirk in ["throw_reload", "big_last_shot", "hits_refund_ammo", "steadies"] else quirk


## Weapons cross the network as plain dictionaries, never as objects.
func to_dict() -> Dictionary:
	var data: Dictionary = {}
	for property: Dictionary in get_script().get_script_property_list():
		if property["usage"] & PROPERTY_USAGE_STORAGE:
			data[property["name"]] = get(property["name"])
	return data


static func from_dict(data: Dictionary) -> WeaponData:
	var weapon: WeaponData = WeaponData.new()
	for key: String in data:
		weapon.set(key, data[key])
	return weapon


static func _pick(value: String, options: Array[String], fallback: String) -> String:
	return value if value in options else fallback


static func _clamp_stat(stat: String, value: float) -> float:
	var limits: Vector2 = LIMITS[stat]
	return clampf(value, limits.x, limits.y) if is_finite(value) else limits.x
