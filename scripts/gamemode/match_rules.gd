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
## Rounds it can take to win a match of 1v1 Duel.
const DUEL_WINS: Array[int] = [3, 5, 7, 10]
const DEFAULT_DUEL_WINS: int = 5
## Bots join until this many fight. 0 leaves people among themselves; only who is alone gets company.
const BOT_FILLS: Array[int] = [0, 4, 6, 8, 10]
## How many fight when the host is alone, by WeaponMaster.Mode.
const SOLO_FIGHTERS: Array[int] = [7, 6, 8, 2]
## Share of the damage teammates take with light friendly fire. Elements and shoves spare them.
const LIGHT_DAMAGE: float = 0.35

## What everybody starts a life with.
var health: float = DEFAULT_HEALTH
var friendly_fire: FriendlyFire = FriendlyFire.LIGHT
## Whether walls and crates break; see Destruction.
var is_destructible: bool = true
var duel_wins: int = DEFAULT_DUEL_WINS
var bot_fill: int = 0
var bot_skill: BotBrain.Skill = BotBrain.Skill.NORMAL


## Back to what this player last chose as a host.
func reset() -> void:
	_apply(Settings.match_health, Settings.friendly_fire, Settings.destructible, Settings.duel_wins, Settings.bot_fill, Settings.bot_skill)


## Server only.
func change(new_health: float, new_friendly_fire: FriendlyFire, new_destructible: bool, new_duel_wins: int, new_bot_fill: int, new_bot_skill: int) -> void:
	if not multiplayer.is_server() or WeaponMaster.phase != WeaponMaster.Phase.LOBBY:
		return
	_sync.rpc(new_health, new_friendly_fire, new_destructible, new_duel_wins, new_bot_fill, new_bot_skill)
	Settings.match_health = health
	Settings.friendly_fire = friendly_fire
	Settings.destructible = is_destructible
	Settings.duel_wins = duel_wins
	Settings.bot_fill = bot_fill
	Settings.bot_skill = bot_skill


## Server only.
func send_to(peer_id: int) -> void:
	_sync.rpc_id(peer_id, health, friendly_fire, is_destructible, duel_wins, bot_fill, bot_skill)


## How many bots the next match gets.
func get_bot_count() -> int:
	var people: int = NetworkManager.players.size()
	if WeaponMaster.tournament.is_single:
		return 1 if people == 1 else 0
	var fighters: int = bot_fill
	if fighters == 0 and people == 1:
		fighters = SOLO_FIGHTERS[WeaponMaster.mode]
	return clampi(fighters - people, 0, NetworkManager.MAX_PLAYERS - people)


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
	if WeaponMaster.tournament.is_single:
		text += ", first to %d" % duel_wins
	if not is_destructible:
		text += ", walls do not break"
	if get_bot_count() > 0:
		text += ", %d %s bot%s" % [get_bot_count(), BotBrain.SKILL_NAMES[bot_skill].to_lower(), "" if get_bot_count() == 1 else "s"]
	return text


@rpc("authority", "call_local", "reliable")
func _sync(new_health: float, new_friendly_fire: int, new_destructible: bool, new_duel_wins: int, new_bot_fill: int, new_bot_skill: int) -> void:
	_apply(new_health, new_friendly_fire, new_destructible, new_duel_wins, new_bot_fill, new_bot_skill)


func _apply(new_health: float, new_friendly_fire: int, new_destructible: bool, new_duel_wins: int, new_bot_fill: int, new_bot_skill: int) -> void:
	health = clampf(snappedf(new_health, HEALTH_STEP), MIN_HEALTH, MAX_HEALTH)
	friendly_fire = clampi(new_friendly_fire, 0, FriendlyFire.FULL) as FriendlyFire
	is_destructible = new_destructible
	duel_wins = new_duel_wins if new_duel_wins in DUEL_WINS else DEFAULT_DUEL_WINS
	bot_fill = new_bot_fill if new_bot_fill in BOT_FILLS else 0
	bot_skill = clampi(new_bot_skill, 0, BotBrain.Skill.HARD) as BotBrain.Skill
	changed.emit()
