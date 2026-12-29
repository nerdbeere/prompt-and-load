class_name TeamMatch
extends Node
## Team Deathmatch: two teams, one life per round, first to three round wins.
## Everybody plays the same five weapons, one per round, each in an order of their own.
## Child of WeaponMaster, which runs the phases. The server decides, clients hold a mirror.

## The teams or the score changed.
signal changed
## `team` is -1 for a draw.
signal round_won(team: int)
signal match_won(team: int)

const NAMES: Array[String] = ["Red", "Blue"]
## Far from the colours of all elements: fire is orange, ice is nearly white.
const COLORS: Array[Color] = [Color("f0283c"), Color("2f74ff")]
const DRAW: int = -1
const NO_TEAM: int = -1
const WEAPON_COUNT: int = 5
const WINS_NEEDED: int = 3
const ROUND_TIME: float = 135.0
const PAUSE_TIME: float = 4.5

var is_active: bool:
	get:
		return WeaponMaster.mode == WeaponMaster.Mode.TEAM_DEATHMATCH
var shuffle_after_match: bool = true
## peer_id -> index into NAMES.
var teams: Dictionary[int, int] = {}
var wins: Array[int] = [0, 0]
## Counts from 0. Draws are played again, so this can pass five.
var round_index: int = 0

## Server only: peer_id -> the player's own order of the shared weapons.
var _orders: Dictionary[int, Array] = {}


func get_team(peer_id: int) -> int:
	return teams.get(peer_id, NO_TEAM)


func are_teammates(peer_id: int, other_id: int) -> bool:
	return is_active and peer_id != other_id and get_team(peer_id) != NO_TEAM and get_team(peer_id) == get_team(other_id)


func get_members(team: int) -> Array[int]:
	var members: Array[int] = []
	for peer_id: int in teams:
		if teams[peer_id] == team:
			members.append(peer_id)
	return members


func has_both_teams() -> bool:
	return not get_members(0).is_empty() and not get_members(1).is_empty()


#region Lobby

## Server only.
func set_shuffle_after_match(enabled: bool) -> void:
	shuffle_after_match = enabled
	_send()


## Server only.
func shuffle() -> void:
	var peers: Array[int] = NetworkManager.players.keys()
	peers.shuffle()
	# With an odd number, either team can be the bigger one.
	var first: int = randi() % 2
	teams.clear()
	for index: int in peers.size():
		teams[peers[index]] = (index + first) % 2
	_send()


func switch_team() -> void:
	_request_switch.rpc_id(1)


@rpc("any_peer", "call_local", "reliable")
func _request_switch() -> void:
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or WeaponMaster.phase != WeaponMaster.Phase.LOBBY or not teams.has(peer_id):
		return
	teams[peer_id] = 1 - teams[peer_id]
	_send()


## Server only. Newcomers strengthen the smaller team.
func add_missing_players() -> void:
	for peer_id: int in NetworkManager.players:
		if not teams.has(peer_id):
			teams[peer_id] = 1 if get_members(1).size() < get_members(0).size() else 0
	_send()


## Server only.
func remove_player(peer_id: int) -> void:
	teams.erase(peer_id)
	_orders.erase(peer_id)
	_send()


func reset() -> void:
	shuffle_after_match = true
	teams.clear()
	_orders.clear()
	wins = [0, 0]
	round_index = 0

#endregion

#region Match, server only

func begin(bots: Array[int]) -> void:
	wins = [0, 0]
	round_index = 0
	_orders.clear()
	add_missing_players()
	# They even out the teams.
	for peer_id: int in bots:
		teams[peer_id] = 1 if get_members(1).size() < get_members(0).size() else 0
	_send()


func remove_bots() -> void:
	for peer_id: int in teams.keys():
		if peer_id < 0:
			teams.erase(peer_id)
	_send()


## The weapon a player has in the current round, as an index into the shared list.
func get_weapon_index(peer_id: int) -> int:
	if not _orders.has(peer_id):
		var order: Array = range(WEAPON_COUNT)
		order.shuffle()
		_orders[peer_id] = order
	return _orders[peer_id][round_index % WEAPON_COUNT]


func record_round(team: int) -> void:
	if team != DRAW:
		wins[team] += 1
	_send()


func has_winner() -> bool:
	return wins.max() >= WINS_NEEDED


func next_round() -> void:
	round_index += 1
	_send()

#endregion

func _send() -> void:
	_sync.rpc(shuffle_after_match, teams, wins, round_index)


@rpc("authority", "call_local", "reliable")
func _sync(shuffles: bool, new_teams: Dictionary, new_wins: Array, new_round: int) -> void:
	if not multiplayer.is_server():
		shuffle_after_match = shuffles
		teams.assign(new_teams)
		wins.assign(new_wins)
		round_index = new_round
	changed.emit()
