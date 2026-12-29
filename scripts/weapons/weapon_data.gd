class_name WeaponData
extends Resource
## The single data contract for every weapon, default or player-prompted.
## In play, meshes face -Z with the origin at the grip.

const MODEL_FOLDER: String = "res://assets/models/weapons/"
## Quaternius "Ultimate Guns Pack" models a weapon may use, by file name.
const MODELS: Array[String] = [
	"assault_rifle_1", "assault_rifle_3", "assault_rifle_4", "assault_rifle_5",
	"bullpup_1", "bullpup_2", "bullpup_3",
	"pistol_1", "pistol_3", "pistol_5", "revolver_1", "revolver_2",
	"shotgun_1", "shotgun_2", "shotgun_sawed_off", "shotgun_short_stock",
	"sniper_rifle_1", "sniper_rifle_2", "sniper_rifle_4",
	"submachine_gun_1", "submachine_gun_3", "submachine_gun_4",
]
## Firing sounds, each a `fire_<name>` cue.
const SOUNDS: Array[String] = ["pistol", "revolver", "smg", "rifle", "shotgun", "sniper", "laser", "plasma", "launcher"]
const FIRE_MODES: Array[String] = ["semi", "auto", "burst", "shotgun"]

## Per-stat [min, max]. The combined budget below applies on top.
const LIMITS: Dictionary[String, Vector2] = {
	"damage": Vector2(4.0, 100.0),
	"fire_rate": Vector2(0.5, 15.0),
	"magazine_size": Vector2(1.0, 60.0),
	"reload_time": Vector2(0.6, 3.5),
	"spread": Vector2(0.0, 9.0),
	"recoil_kick": Vector2(0.1, 6.0),
	"projectile_speed": Vector2(20.0, 120.0),
	"blast_radius": Vector2(0.0, 3.5),
}
const SHOTGUN_PELLETS: Vector2i = Vector2i(4, 12)
const SCALE_LIMITS: Vector2 = Vector2(0.5, 1.8)
const MAX_DAMAGE_PER_SHOT: float = 110.0
const MIN_DPS: float = 45.0
const MAX_DPS: float = 220.0
## Aiming down the sights divides the field of view by this.
const SIGHT_ZOOM: float = 1.35
const SCOPE_ZOOM: float = 3.6
const AIMED_SPREAD: float = 0.5
## Degrees added to a scoped weapon that is fired from the hip.
const UNSCOPED_SPREAD: float = 3.0
const MAX_NAME_LENGTH: int = 28
const MAX_PROMPT_LENGTH: int = 80

@export var id: String = ""
@export var display_name: String = "Weapon"
@export var prompt_text: String = ""
@export_enum("semi", "auto", "burst", "shotgun") var fire_mode: String = "semi"
@export var damage: float = 25.0
## Shots per second.
@export var fire_rate: float = 4.0
@export var magazine_size: int = 12
@export var reload_time: float = 1.4
## Cone half-angle in degrees.
@export var spread: float = 0.5
## Upward view kick in degrees.
@export var recoil_kick: float = 1.0
@export var pellets: int = 1
## Metres per second; 0 means hitscan.
@export var projectile_speed: float = 0.0
## Metres around a projectile's impact that take splash damage. Needs a projectile_speed.
@export var blast_radius: float = 0.0
## One of SOUNDS.
@export var sound: String = "pistol"
## One of MODELS.
@export var model: String = "pistol_1"
@export var color_primary: Color = Color.GRAY
@export var scale_modifier: Vector3 = Vector3.ONE


func is_hitscan() -> bool:
	return projectile_speed <= 0.0


func is_scoped() -> bool:
	return model.begins_with("sniper")


func get_zoom() -> float:
	return SCOPE_ZOOM if is_scoped() else SIGHT_ZOOM


## Cone half-angle in degrees for a shot from the hip or down the sights.
func get_spread(aiming: bool) -> float:
	if is_scoped():
		return spread if aiming else spread + UNSCOPED_SPREAD
	return spread * AIMED_SPREAD if aiming else spread


## The sound of working the action between shots, or none for self-loading weapons.
func get_cycle_cue() -> StringName:
	if is_scoped():
		return &"cycle_bolt"
	if sound in ["shotgun", "launcher"] and model.begins_with("shotgun") and model != "shotgun_sawed_off":
		return &"cycle_pump"
	return &""


## Forces every stat into the balance budget. Anything a generator produces goes through here.
func clamp_to_budget() -> void:
	display_name = display_name.strip_edges().left(MAX_NAME_LENGTH)
	if display_name.is_empty():
		display_name = "Unnamed Weapon"
	prompt_text = prompt_text.left(MAX_PROMPT_LENGTH)
	if fire_mode not in FIRE_MODES:
		fire_mode = "semi"
	if sound not in SOUNDS:
		sound = "pistol"
	if model not in MODELS:
		model = "pistol_1"
	damage = _clamp_stat("damage", damage)
	fire_rate = _clamp_stat("fire_rate", fire_rate)
	reload_time = _clamp_stat("reload_time", reload_time)
	spread = _clamp_stat("spread", spread)
	recoil_kick = _clamp_stat("recoil_kick", recoil_kick)
	magazine_size = int(_clamp_stat("magazine_size", magazine_size))
	projectile_speed = _clamp_stat("projectile_speed", projectile_speed) if projectile_speed > 0.0 else 0.0
	blast_radius = _clamp_stat("blast_radius", blast_radius) if projectile_speed > 0.0 else 0.0
	pellets = clampi(pellets, SHOTGUN_PELLETS.x, SHOTGUN_PELLETS.y) if fire_mode == "shotgun" else 1

	damage = minf(damage, MAX_DAMAGE_PER_SHOT / pellets)
	var damage_per_shot: float = damage * pellets
	fire_rate = clampf(fire_rate, MIN_DPS / damage_per_shot, MAX_DPS / damage_per_shot)

	for axis: int in 3:
		var value: float = scale_modifier[axis]
		scale_modifier[axis] = clampf(value, SCALE_LIMITS.x, SCALE_LIMITS.y) if is_finite(value) else 1.0
	color_primary.a = 1.0


## Rough strength estimate; orders the ladder from strongest to weakest.
func power_score() -> float:
	var damage_per_magazine: float = damage * pellets * magazine_size
	var sustained_dps: float = damage_per_magazine / (magazine_size / fire_rate + reload_time)
	return sustained_dps * (1.0 - spread / (LIMITS["spread"].y * 1.5))


func to_dict() -> Dictionary:
	return {
		"id": id,
		"display_name": display_name,
		"prompt_text": prompt_text,
		"fire_mode": fire_mode,
		"damage": damage,
		"fire_rate": fire_rate,
		"magazine_size": magazine_size,
		"reload_time": reload_time,
		"spread": spread,
		"recoil_kick": recoil_kick,
		"pellets": pellets,
		"projectile_speed": projectile_speed,
		"blast_radius": blast_radius,
		"sound": sound,
		"model": model,
		"color_primary": color_primary,
		"scale_modifier": scale_modifier,
	}


static func from_dict(data: Dictionary) -> WeaponData:
	var weapon: WeaponData = WeaponData.new()
	for key: String in data:
		weapon.set(key, data[key])
	return weapon


static func _clamp_stat(stat: String, value: float) -> float:
	var limits: Vector2 = LIMITS[stat]
	return clampf(value, limits.x, limits.y) if is_finite(value) else limits.x
