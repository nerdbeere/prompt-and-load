class_name MatchRules
extends Node
## What the host can set for a match. Child of WeaponMaster; the server decides, clients hold a
## mirror. The host's choices are kept in Settings for the next session.

signal changed

enum FriendlyFire { OFF, LIGHT, FULL }

const FRIENDLY_FIRE_NAMES: Array[String] = ["Off", "Light", "Full"]
const DEFAULT_HEALTH: float = 150.0
const MIN_HEALTH: float = 50.0
const MAX_HEALTH: float = 500.0
const HEALTH_STEP: float = 25.0
## Share of the damage teammates take with light friendly fire. Elements and shoves spare them.
const LIGHT_DAMAGE: float = 0.35

## What everybody starts a life with.
var health: float = DEFAULT_HEALTH
var friendly_fire: FriendlyFire = FriendlyFire.LIGHT
## Whether walls and crates break; see Destruction.
var is_destructible: bool = true


## Back to what this player last chose as a host.
func reset() -> void:
	_apply(Settings.match_health, Settings.friendly_fire, Settings.destructible)


## Server only.
func change(new_health: float, new_friendly_fire: FriendlyFire, new_destructible: bool) -> void:
	if not multiplayer.is_server() or WeaponMaster.phase != WeaponMaster.Phase.LOBBY:
		return
	_sync.rpc(new_health, new_friendly_fire, new_destructible)
	Settings.match_health = health
	Settings.friendly_fire = friendly_fire
	Settings.destructible = is_destructible


## Server only.
func send_to(peer_id: int) -> void:
	_sync.rpc_id(peer_id, health, friendly_fire, is_destructible)


## How much of an attack's damage arrives: nothing for spectators, less for teammates.
func get_damage_share(attacker_id: int, victim_id: int) -> float:
	if WeaponMaster.tournament.is_active:
		return 1.0 if WeaponMaster.tournament.is_fighter(victim_id) and WeaponMaster.tournament.is_fighter(attacker_id) else 0.0
	if not WeaponMaster.teams.are_teammates(attacker_id, victim_id):
		return 1.0
	match friendly_fire:
		FriendlyFire.LIGHT:
			return LIGHT_DAMAGE
		FriendlyFire.FULL:
			return 1.0
	return 0.0


func describe() -> String:
	var text: String = "%d health" % roundi(health)
	if WeaponMaster.teams.is_active:
		text += ", friendly fire: %s" % FRIENDLY_FIRE_NAMES[friendly_fire].to_lower()
	if not is_destructible:
		text += ", walls do not break"
	return text


@rpc("authority", "call_local", "reliable")
func _sync(new_health: float, new_friendly_fire: int, new_destructible: bool) -> void:
	_apply(new_health, new_friendly_fire, new_destructible)


func _apply(new_health: float, new_friendly_fire: int, new_destructible: bool) -> void:
	health = clampf(snappedf(new_health, HEALTH_STEP), MIN_HEALTH, MAX_HEALTH)
	friendly_fire = clampi(new_friendly_fire, 0, FriendlyFire.FULL) as FriendlyFire
	is_destructible = new_destructible
	changed.emit()
