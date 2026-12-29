class_name Tournament
extends Node
## Knockout tournament of 1v1 duels while everybody else watches and throws food.
## The whole bracket is drawn at random before the first duel. Where the numbers do not add up, some
## skip the first stage. The two losers of the semifinals play for third place.
## In the mode 1v1 Duel there is just one duel, over several rounds; whoever wins it stays for the
## next match, against the one who has waited longest.
## Child of WeaponMaster, which runs the phases. The server decides, clients hold a mirror.

signal changed
## `is_decided` is false when the same two go again: a draw, or a final that needs more wins.
signal duel_ended(winner_id: int, is_decided: bool)
signal finished

const DUEL: String = "Duel"
const FINAL: String = "Final"
const SEMIFINAL: String = "Semifinal"
const THIRD_PLACE: String = "Third place"
const DUEL_TIME: float = 75.0
## Long enough for the result and a look at the bracket.
const PAUSE_TIME: float = 5.5
## Between two rounds of the same duel.
const SHORT_PAUSE_TIME: float = 3.0
## Seconds to look at the bracket before the first duel.
const DRAW_TIME: float = 4.5
const RESULTS_TIME: float = 10.0
const WEAPON_COUNT: int = 8
const FINAL_WINS: int = 2
## Practice opponents for a host who plays alone.
const SOLO_TARGETS: int = 3
const NOBODY: int = 0


class Duel:
	var title: String
	## NOBODY until the duel that decides it is over.
	var first: int
	var second: int
	var winner: int = NOBODY
	## Place in the bracket: the winner goes on to the next stage, row / 2.
	var stage: int
	var row: int
	## Rounds won by first and second. Empty while undecided, or if it never had to be fought.
	var score: Array[int] = []

	func get_loser() -> int:
		return second if winner == first else first

	func has(peer_id: int) -> bool:
		return peer_id in [first, second]

	func to_array() -> Array:
		return [title, first, second, winner, stage, row, score]

	static func from_array(data: Array) -> Duel:
		var duel: Duel = Duel.new()
		duel.title = data[0]
		duel.first = data[1]
		duel.second = data[2]
		duel.winner = data[3]
		duel.stage = data[4]
		duel.row = data[5]
		duel.score.assign(data[6])
		return duel


var is_active: bool:
	get:
		return WeaponMaster.mode in [WeaponMaster.Mode.TOURNAMENT, WeaponMaster.Mode.DUEL]
## One long duel instead of a bracket.
var is_single: bool:
	get:
		return WeaponMaster.mode == WeaponMaster.Mode.DUEL
## The whole bracket, in the order it is played.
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
## Server only, kept between matches of 1v1 Duel: who won the last one, and peer_id -> the number
## of the last match that player fought in.
var _champion: int = NOBODY
var _last_fought: Dictionary[int, int] = {}
var _match_count: int = 0


func is_fighter(peer_id: int) -> bool:
	return peer_id in fighters


func get_player_name(peer_id: int) -> String:
	return names.get(peer_id, "Player")


func is_over() -> bool:
	return not podium.is_empty()


func get_wins_needed() -> int:
	if is_single:
		return WeaponMaster.rules.duel_wins
	return FINAL_WINS if not duels.is_empty() and get_title() == FINAL else 1


## How many practice opponents a host who plays alone gets.
func get_target_count() -> int:
	return 1 if is_single else SOLO_TARGETS


## Whether this side wins the duel with the next round.
func has_match_point(side: int) -> bool:
	return wins[side] == get_wins_needed() - 1


## The duel in the pit, or between two duels the next one. Null once all are decided.
func get_next_duel() -> Duel:
	for duel: Duel in duels:
		if duel.winner == NOBODY:
			return duel
	return null


func find_duel(stage: int, row: int) -> Duel:
	for duel: Duel in duels:
		if duel.stage == stage and duel.row == row:
			return duel
	return null


func get_title() -> String:
	var next: Duel = get_next_duel()
	return next.title if next != null else FINAL


func reset() -> void:
	duels.clear()
	fighters.clear()
	podium.clear()
	names.clear()
	wins = [0, 0]
	round_index = 0
	_current = null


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
	if is_single:
		entrants = _pick_duelists(entrants)
	_draw_bracket(entrants)
	if is_single:
		duels[0].title = DUEL
	_go_on()
	_send()


## Everybody is new again.
func forget_turns() -> void:
	_champion = NOBODY
	_last_fought.clear()
	_match_count = 0


## The last winner, and whoever has not fought for the longest time.
func _pick_duelists(entrants: Array[int]) -> Array[int]:
	var queue: Array[int] = entrants.duplicate()
	queue.sort_custom(func(a: int, b: int) -> bool: return _last_fought.get(a, 0) < _last_fought.get(b, 0))
	if _champion in queue:
		queue.erase(_champion)
		queue.push_front(_champion)
	var picked: Array[int] = queue.slice(0, 2)
	_match_count += 1
	for peer_id: int in picked:
		_last_fought[peer_id] = _match_count
	picked.shuffle()
	return picked


## `winner_id` is NOBODY for a draw.
func record_round(winner_id: int) -> void:
	if winner_id != NOBODY:
		wins[fighters.find(winner_id)] += 1
		if wins.max() >= get_wins_needed():
			_decide(winner_id, wins.duplicate())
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
		var next: Duel = get_next_duel()
		var is_first_here: bool = _is_here(next.first)
		if is_first_here and _is_here(next.second) and not (next.first < 0 and next.second < 0):
			_current = next
			if fighters.is_empty():
				_enter_pit()
			return
		_current = next
		# Practice targets among themselves draw lots.
		var is_first_better: bool = is_first_here if is_first_here != _is_here(next.second) else randi() % 2 == 0
		_decide(next.first if is_first_better else next.second, [])


func _decide(winner_id: int, score: Array[int]) -> void:
	_current.winner = winner_id
	_current.score = score
	var loser: int = _current.get_loser()
	match _current.title:
		DUEL:
			podium = [winner_id, loser]
			_champion = winner_id
		FINAL:
			podium = [winner_id, loser]
			for duel: Duel in duels:
				if duel.title == THIRD_PLACE:
					podium.append(duel.winner)
				# With three players there is one semifinal, and nobody else for its loser to play.
				elif duel.title == SEMIFINAL and duels.size() == 2:
					podium.append(duel.get_loser())
		THIRD_PLACE:
			pass
		_:
			_seat(find_duel(_current.stage + 1, _current.row / 2), _current.row, winner_id)
			if _current.title == SEMIFINAL:
				# Row 1 of the last stage, if there is such a duel.
				_seat(find_duel(_current.stage + 1, 1), _current.row, loser)


static func _seat(duel: Duel, from_row: int, peer_id: int) -> void:
	if duel == null:
		return
	if from_row % 2 == 0:
		duel.first = peer_id
	else:
		duel.second = peer_id


## All duels up to the final. Who has no opponent in the first stage starts in the second.
func _draw_bracket(entrants: Array[int]) -> void:
	var entrant_count: int = entrants.size()
	var row_count: int = nearest_po2(entrant_count) / 2
	var free_passes: Dictionary[int, int] = {}
	var pairs: Dictionary[int, Array] = {}
	for index: int in row_count:
		var row: int = _spread(index, row_count)
		if index < entrant_count - row_count:
			pairs[row] = [entrants.pop_back(), entrants.pop_back()]
		else:
			free_passes[row] = entrants.pop_back()
	for row: int in row_count:
		if pairs.has(row):
			_add_duel(_get_stage_title(row_count), 0, row, pairs[row][0], pairs[row][1])
	var stage: int = 0
	while row_count > 1:
		row_count /= 2
		stage += 1
		if row_count == 1 and entrant_count > 3:
			_add_duel(THIRD_PLACE, stage, 1)
		for row: int in row_count:
			_add_duel(_get_stage_title(row_count), stage, row)
	for row: int in free_passes:
		_seat(find_duel(1, row / 2), row, free_passes[row])


## Puts neighbours far apart, so that free passes are spread over the whole bracket.
static func _spread(index: int, count: int) -> int:
	var row: int = 0
	while count > 1:
		row = row * 2 + index % 2
		index /= 2
		count /= 2
	return row


static func _get_stage_title(duel_count: int) -> String:
	match duel_count:
		1:
			return FINAL
		2:
			return SEMIFINAL
		4:
			return "Quarterfinal"
	return "First round"


func _add_duel(title: String, stage: int, row: int, first: int = NOBODY, second: int = NOBODY) -> void:
	var duel: Duel = Duel.new()
	duel.title = title
	duel.stage = stage
	duel.row = row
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
