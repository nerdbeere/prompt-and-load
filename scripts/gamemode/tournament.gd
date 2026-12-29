class_name Tournament
extends Node
## Knockout tournament of 1v1 duels while everybody else watches and throws food.
## Random pairings; whoever is left over gets a free pass. The two losers of the semifinals play
## for third place. Child of WeaponMaster, which runs the phases. The server decides, clients
## hold a mirror.

signal changed
## `is_decided` is false when the same two go again: a draw, or a final that needs more wins.
signal duel_ended(winner_id: int, is_decided: bool)
signal finished

const FINAL: String = "Final"
const THIRD_PLACE: String = "Third place"
const DUEL_TIME: float = 60.0
const PAUSE_TIME: float = 4.0
const RESULTS_TIME: float = 10.0
const WEAPON_COUNT: int = 8
const FINAL_WINS: int = 2
## Practice opponents for a host who plays alone.
const SOLO_TARGETS: int = 3
const NOBODY: int = 0


class Duel:
	var title: String
	var first: int
	var second: int
	var winner: int = NOBODY

	func get_loser() -> int:
		return second if winner == first else first

	func to_array() -> Array:
		return [title, first, second, winner]

	static func from_array(data: Array) -> Duel:
		var duel: Duel = Duel.new()
		duel.title = data[0]
		duel.first = data[1]
		duel.second = data[2]
		duel.winner = data[3]
		return duel


var is_active: bool:
	get:
		return WeaponMaster.mode == WeaponMaster.Mode.TOURNAMENT
## Everything played and paired so far, in order.
var duels: Array[Duel] = []
## The two in the pit. Empty before the first and after the last duel.
var fighters: Array[int] = []
var wins: Array[int] = [0, 0]
## First, second and, with three or more players, third.
var podium: Array[int] = []
## Kept here, so whoever leaves still has a name in the bracket.
var names: Dictionary[int, String] = {}
## Counts every round fought. Picks the weapon and the sides.
var round_index: int = 0

## Server only. The duel being fought.
var _current: Duel = null
var _winners: Array[int] = []
var _losers: Array[int] = []
var _had_free_pass: Array[int] = []


func is_fighter(peer_id: int) -> bool:
	return peer_id in fighters


func get_player_name(peer_id: int) -> String:
	return names.get(peer_id, "Player")


func is_over() -> bool:
	return not podium.is_empty()


func get_wins_needed() -> int:
	return FINAL_WINS if not duels.is_empty() and get_title() == FINAL else 1


func get_title() -> String:
	for duel: Duel in duels:
		if duel.winner == NOBODY:
			return duel.title
	return FINAL


func reset() -> void:
	duels.clear()
	fighters.clear()
	podium.clear()
	names.clear()
	wins = [0, 0]
	round_index = 0
	_current = null
	_winners.clear()
	_losers.clear()
	_had_free_pass.clear()


#region Bracket, server only

func get_current_duel() -> Duel:
	return _current


func send_to_newcomer() -> void:
	_send()


func begin(entrants: Array[int]) -> void:
	reset()
	for peer_id: int in entrants:
		names[peer_id] = NetworkManager.get_player_name(peer_id)
	entrants.shuffle()
	_start_stage(entrants)
	_go_on()
	_send()


## `winner_id` is NOBODY for a draw.
func record_round(winner_id: int) -> void:
	if winner_id != NOBODY:
		wins[fighters.find(winner_id)] += 1
		if wins.max() >= get_wins_needed():
			_decide(winner_id)
			_go_on()
	_send()


## Sends the next two into the pit, or the same two again. Whoever left the game loses their duel.
func start_round() -> void:
	round_index += 1
	_go_on()
	_enter_pit()
	_send()


func _enter_pit() -> void:
	if _current == null or (fighters.size() == 2 and fighters[0] == _current.first and fighters[1] == _current.second):
		return
	fighters = [_current.first, _current.second]
	wins = [0, 0]


## Finds the next duel that has to be fought; settles the ones that do not.
func _go_on() -> void:
	while not is_over():
		var next: Duel = null
		for duel: Duel in duels:
			if duel.winner == NOBODY:
				next = duel
				break
		if next == null:
			_start_stage(_winners.duplicate())
			continue
		var is_first_here: bool = _is_here(next.first)
		if is_first_here and _is_here(next.second) and not (next.first < 0 and next.second < 0):
			_current = next
			if fighters.is_empty():
				_enter_pit()
			return
		_current = next
		# Practice targets among themselves draw lots.
		var is_first_better: bool = is_first_here if is_first_here != _is_here(next.second) else randi() % 2 == 0
		_decide(next.first if is_first_better else next.second)


func _decide(winner_id: int) -> void:
	_current.winner = winner_id
	var loser: int = _current.get_loser()
	if _current.title == FINAL:
		var third: Array[int] = _losers.duplicate()
		for duel: Duel in duels:
			if duel.title == THIRD_PLACE:
				third = [duel.winner]
		podium = [winner_id, loser]
		podium.append_array(third.slice(0, 1))
	elif _current.title != THIRD_PLACE:
		_winners.append(winner_id)
		_losers.append(loser)


func _start_stage(entrants: Array[int]) -> void:
	_winners.clear()
	if entrants.size() == 1:
		podium = entrants
		return
	if entrants.size() == 2:
		if _losers.size() == 2:
			_pair(THIRD_PLACE, _losers[0], _losers[1])
		_pair(FINAL, entrants[0], entrants[1])
		return
	_losers.clear()
	if entrants.size() % 2 == 1:
		var candidates: Array[int] = entrants.filter(func(peer_id: int) -> bool: return peer_id not in _had_free_pass)
		var lucky: int = (candidates if not candidates.is_empty() else entrants).pick_random()
		_had_free_pass.append(lucky)
		_winners.append(lucky)
		entrants.erase(lucky)
	var stage_size: int = entrants.size() + _winners.size()
	var title: String = "Semifinal" if stage_size <= 4 else "Quarterfinal" if stage_size <= 8 else "First round"
	for index: int in range(0, entrants.size(), 2):
		_pair(title, entrants[index], entrants[index + 1])


func _pair(title: String, first: int, second: int) -> void:
	var duel: Duel = Duel.new()
	duel.title = title
	duel.first = first
	duel.second = second
	duels.append(duel)


static func _is_here(peer_id: int) -> bool:
	return peer_id < 0 or NetworkManager.players.has(peer_id)

#endregion

func _send() -> void:
	_sync.rpc(duels.map(func(duel: Duel) -> Array: return duel.to_array()), fighters, wins, podium, names, round_index)


@rpc("authority", "call_local", "reliable")
func _sync(new_duels: Array, new_fighters: Array, new_wins: Array, new_podium: Array, new_names: Dictionary, new_round: int) -> void:
	if not multiplayer.is_server():
		duels.clear()
		for data: Array in new_duels:
			duels.append(Duel.from_array(data))
		fighters.assign(new_fighters)
		wins.assign(new_wins)
		podium.assign(new_podium)
		names.assign(new_names)
		round_index = new_round
	changed.emit()
