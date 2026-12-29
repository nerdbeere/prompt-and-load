extends Node
## Autoload "WeaponMaster": the armory, the match phases and the rules of Weapon Master (Gun Game).
## The rules of the other modes are in `teams` and `tournament`.
## Only the server decides; clients hold a mirror that arrives through the authority RPCs below.

signal phase_changed
signal mode_changed
signal armory_changed
signal prompt_rejected(reason: String)
## Server only: a weapon started or finished being generated.
signal forging_changed
signal tier_changed(peer_id: int, tier: int, previous_tier: int)
signal kill_announced(killer_id: int, victim_id: int, weapon_name: String, is_headshot: bool)
## `starts_at` is in MatchClock time; the first `intro_time` seconds introduce the weapons.
signal countdown_started(starts_at: float, intro_time: float)
## Before the first countdown: who is still loading.
signal waiting_changed(names: PackedStringArray)
signal match_won(winner_id: int)
## Server only: everybody has to be put back on their feet at their team's spawn.
signal round_starting
## Server only: the round took too long, so somebody has to decide who won it.
signal round_timed_out
## Server only: the peer has loaded the arena and can receive spawns.
signal peer_arena_ready(peer_id: int)
## Server only: players must leave the tree now, before clients unload the arena.
signal arena_closing

enum Mode { WEAPON_MASTER, TEAM_DEATHMATCH, TOURNAMENT, DUEL }
## ROUND_OVER is the pause between two rounds or duels.
enum Phase { LOBBY, COUNTDOWN, PLAYING, ROUND_OVER, ENDED }

## Guns, and then one melee weapon that wins the match.
const LADDER_SIZE: int = 10
const MELEE_RACK_SIZE: int = 10
const MODE_NAMES: Array[String] = ["Weapon Master", "Team Deathmatch", "1v1 Tournament", "1v1 Duel"]
const RESULTS_TIME: float = 7.0
const COUNTDOWN_TIME: float = 3.0
## Seconds before the first countdown to look at all weapons: some for each, and some for the lot.
const LINEUP_TIME_EACH: float = 0.3
const LINEUP_TIME: float = 2.0
## Seconds before the countdown of a round to read what the next weapon does.
const ROUND_INTRO_TIME: float = 1.5
## The countdown starts without players who take longer than this to load.
const LOADING_TIMEOUT: float = 20.0
const ARENA_SCENE: String = "res://scenes/game/match_arena.tscn"
const STARTER_FOLDER: String = "res://resources/weapons/"

var phase: Phase = Phase.LOBBY
var mode: Mode = Mode.WEAPON_MASTER
## peer_id -> tier index into weapon_ladder.
var player_tiers: Dictionary[int, int] = {}
var weapon_ladder: Array[WeaponData] = []
## What players carry next to their ladder weapon; see get_melee_weapon.
var melee_rack: Array[WeaponData] = []
## peer_id -> the one weapon that player designed. Kept between matches.
var armory: Dictionary[int, WeaponData] = {}
## Server only: the bots of the running match, as peer ids.
var bots: Array[int] = []
## Server only: peers whose arena is loaded. Arena RPCs go to these and nobody else.
var ready_peers: Array[int] = []
var generator: LlmWeaponGenerator = LlmWeaponGenerator.new()
var teams: TeamMatch = TeamMatch.new()
var tournament: Tournament = Tournament.new()
var rules: MatchRules = MatchRules.new()
var clock: MatchClock = MatchClock.new()
var stats: MatchStats = MatchStats.new()

## Server only: players whose weapon is still being generated.
var _pending_prompts: Array[int] = []
## Tells an answer that belongs to an earlier session from one that belongs to this one.
var _session: int = 0
var _forged_count: int = 0
## Server only: peers whose game runs smoothly after loading.
var _settled_peers: Array[int] = []
## In MatchClock time, or 0 while no round is about to start.
var _round_starts_at: float = 0.0
## Server only: ends the loading wait, the round and the results screen.
var _phase_timer: Timer = Timer.new()
var _countdown_running: bool = false


func _ready() -> void:
	generator.name = "PromptWeaponGenerator"
	add_child(generator)
	teams.name = "TeamMatch"
	add_child(teams)
	tournament.name = "Tournament"
	add_child(tournament)
	rules.name = "MatchRules"
	add_child(rules)
	clock.name = "MatchClock"
	add_child(clock)
	stats.name = "MatchStats"
	add_child(stats)
	# That autoload comes later, and the saved rules are in there.
	Settings.ready.connect(rules.reset)
	_phase_timer.one_shot = true
	_phase_timer.timeout.connect(_on_phase_timeout)
	add_child(_phase_timer)
	NetworkManager.player_registered.connect(_on_player_registered)
	NetworkManager.player_left.connect(_on_player_left)
	NetworkManager.session_ended.connect(_reset)


#region Armory

func submit_prompt(prompt: String) -> void:
	_request_weapon.rpc_id(1, PromptWeaponGenerator.clean(prompt))


func remove_weapon() -> void:
	_request_removal.rpc_id(1)


@rpc("any_peer", "call_local", "reliable")
func _request_weapon(prompt: String) -> void:
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or not NetworkManager.players.has(peer_id):
		return
	if phase != Phase.LOBBY:
		_reject_prompt.rpc_id(peer_id, "The armory is closed during a match.")
		return
	if peer_id in _pending_prompts:
		_reject_prompt.rpc_id(peer_id, "Your last idea is still in the forge.")
		return

	var session: int = _session
	_pending_prompts.append(peer_id)
	forging_changed.emit()
	var weapon: WeaponData = await generator.generate_weapon(prompt)
	# The player may have left, or the session ended, while the generator was working.
	if session != _session or peer_id not in _pending_prompts:
		return
	_pending_prompts.erase(peer_id)
	forging_changed.emit()
	if weapon == null:
		_reject_prompt.rpc_id(peer_id, "That prompt did not produce a weapon.")
		return
	weapon.maker = NetworkManager.get_player_name(peer_id)
	# The same prompt twice still makes a new weapon.
	_forged_count += 1
	weapon.id = "p%d_%s_%d" % [peer_id, weapon.id, _forged_count]
	# One design per player: a new one replaces the old one.
	armory[peer_id] = weapon
	_sync_armory.rpc(_serialize_armory())


@rpc("any_peer", "call_local", "reliable")
func _request_removal() -> void:
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or phase != Phase.LOBBY or not armory.has(peer_id):
		return
	armory.erase(peer_id)
	_sync_armory.rpc(_serialize_armory())


@rpc("authority", "call_local", "reliable")
func _reject_prompt(reason: String) -> void:
	prompt_rejected.emit(reason)


@rpc("authority", "call_local", "reliable")
func _sync_armory(data: Dictionary) -> void:
	if not multiplayer.is_server():
		armory.clear()
		for peer_id: int in data:
			armory[peer_id] = WeaponData.from_dict(data[peer_id])
	armory_changed.emit()

#endregion

#region Match flow

func is_forging() -> bool:
	return not _pending_prompts.is_empty()


func can_start_match() -> bool:
	if not multiplayer.is_server() or phase != Phase.LOBBY or is_forging():
		return false
	return not teams.is_active or rules.get_bot_count() > 0 or teams.has_both_teams()


func get_mode_name() -> String:
	return MODE_NAMES[mode]


## Server only.
func set_mode(new_mode: Mode) -> void:
	if phase == Phase.LOBBY:
		_sync_mode.rpc(new_mode)
		teams.add_missing_players()


@rpc("authority", "call_local", "reliable")
func _sync_mode(new_mode: Mode) -> void:
	mode = new_mode
	mode_changed.emit()


## Whether an attack may do anything to this player at all.
func can_hurt(attacker_id: int, victim_id: int) -> bool:
	return rules.get_damage_share(attacker_id, victim_id) > 0.0


## Whom homing shots, ricochets, lightning and black holes go for.
func is_enemy(attacker_id: int, victim_id: int) -> bool:
	return attacker_id != victim_id and can_hurt(attacker_id, victim_id) and not teams.are_teammates(attacker_id, victim_id)


## Watching from the stands of the tournament, free to walk around and throw things.
func is_spectator(peer_id: int) -> bool:
	return tournament.is_active and not tournament.is_fighter(peer_id)


## The index into weapon_ladder a player starts the round with.
func _get_round_weapon(peer_id: int) -> int:
	match mode:
		Mode.TEAM_DEATHMATCH:
			return teams.get_weapon_index(peer_id)
		Mode.TOURNAMENT, Mode.DUEL:
			# The same for both, so only skill decides.
			return tournament.round_index % weapon_ladder.size() if not weapon_ladder.is_empty() else 0
	return 0


## Server only.
func start_match() -> void:
	if not can_start_match():
		return
	var tiers: Dictionary[int, int] = {}
	bots.assign(range(-1, -1 - rules.get_bot_count(), -1))
	match mode:
		Mode.TEAM_DEATHMATCH:
			teams.begin(bots)
		Mode.TOURNAMENT, Mode.DUEL:
			var entrants: Array[int] = NetworkManager.players.keys()
			entrants.append_array(bots)
			tournament.begin(entrants)
	for peer_id: int in NetworkManager.players.keys() + bots:
		tiers[peer_id] = _get_round_weapon(peer_id)
	ready_peers.clear()
	_settled_peers.clear()
	stats.begin()
	var melee: Array[WeaponData] = _build_melee_rack()
	var weapons: Array[WeaponData]
	if mode == Mode.WEAPON_MASTER:
		weapons = _build_ladder(melee)
	else:
		weapons = _pick_guns(TeamMatch.WEAPON_COUNT if teams.is_active else Tournament.WEAPON_COUNT)
		# Same weapons for everybody includes the one in the second slot.
		melee = [_pick_best_melee(melee)]
	var ladder: Array[Dictionary] = _serialize_weapons(weapons)
	var rack: Array[Dictionary] = _serialize_weapons(melee)
	_countdown_running = false
	_phase_timer.start(LOADING_TIMEOUT)
	for peer_id: int in NetworkManager.players:
		_begin_match.rpc_id(peer_id, ladder, rack, tiers, Phase.COUNTDOWN)


## Every arena calls this once it is loaded.
func notify_arena_ready() -> void:
	_report_arena_ready.rpc_id(1)


## And this once it has drawn some frames without a hitch. Only then can its player see and react.
func notify_settled() -> void:
	_report_settled.rpc_id(1)


## A prompted melee weapon goes to its maker; the others are dealt out by peer id.
func get_melee_weapon(peer_id: int) -> WeaponData:
	for weapon: WeaponData in melee_rack:
		if weapon.id.begins_with("p%d_" % peer_id):
			return weapon
	return melee_rack[posmod(peer_id, melee_rack.size())]


## The guns come in random order: this is about surprises, not about a difficulty curve. Only the
## end is fixed.
func _build_ladder(melee: Array[WeaponData]) -> Array[WeaponData]:
	var ladder: Array[WeaponData] = _pick_guns(LADDER_SIZE - 1)
	ladder.append(_pick_best_melee(melee))
	return ladder


## Something a player designed, if there is any.
static func _pick_best_melee(melee: Array[WeaponData]) -> WeaponData:
	var designed: Array[WeaponData] = melee.filter(func(weapon: WeaponData) -> bool: return "_prompt_" in weapon.id)
	return (designed if not designed.is_empty() else melee).pick_random()


## Everybody's design comes first. Free places go to starter weapons and to weapons nobody has ever
## seen, in turns.
func _pick_guns(count: int) -> Array[WeaponData]:
	var picked: Array[WeaponData] = armory.values().filter(func(weapon: WeaponData) -> bool: return not weapon.is_melee())
	picked.shuffle()
	picked.resize(mini(picked.size(), count))
	var starters: Array[WeaponData] = load_starters(false)
	while picked.size() < count:
		picked.append(starters.pop_back() if picked.size() % 2 == 0 else PromptWeaponGenerator.create_random())
	picked.shuffle()
	return picked


func _build_melee_rack() -> Array[WeaponData]:
	var rack: Array[WeaponData] = []
	for weapon: WeaponData in armory.values():
		if weapon.is_melee():
			rack.append(weapon)
	for starter: WeaponData in load_starters(true):
		if rack.size() >= MELEE_RACK_SIZE:
			break
		rack.append(starter)
	return rack


## In random order. ResourceLoader lists exported folders correctly, DirAccess does not.
static func load_starters(melee: bool) -> Array[WeaponData]:
	var starters: Array[WeaponData] = []
	for file: String in ResourceLoader.list_directory(STARTER_FOLDER):
		var weapon: WeaponData = load(STARTER_FOLDER + file) as WeaponData
		if weapon != null and weapon.is_melee() == melee:
			weapon.sanitize()
			starters.append(weapon)
	starters.shuffle()
	return starters


@rpc("authority", "call_local", "reliable")
func _begin_match(ladder: Array, rack: Array, tiers: Dictionary, starting_phase: Phase) -> void:
	weapon_ladder = _deserialize_weapons(ladder)
	melee_rack = _deserialize_weapons(rack)
	player_tiers.assign(tiers)
	_set_phase(starting_phase)
	SceneChanger.change_to(ARENA_SCENE)


@rpc("authority", "call_local", "reliable")
func _set_phase(new_phase: Phase) -> void:
	# Clients start the round on their own clock, and then hear the same from the server.
	if new_phase == phase:
		return
	_round_starts_at = 0.0
	phase = new_phase
	phase_changed.emit()


@rpc("authority", "call_local", "reliable")
func _show_countdown(starts_at: float, intro_time: float) -> void:
	_round_starts_at = starts_at
	countdown_started.emit(starts_at, intro_time)


@rpc("authority", "call_local", "reliable")
func _show_waiting(names: PackedStringArray) -> void:
	waiting_changed.emit(names)


## Every peer lets go of its player at the same moment, however long the news from the server takes.
func _process(_delta: float) -> void:
	if phase != Phase.COUNTDOWN or _round_starts_at == 0.0 or not clock.is_synced or clock.get_time() < _round_starts_at:
		return
	if not multiplayer.is_server():
		_set_phase(Phase.PLAYING)
		return
	if mode != Mode.WEAPON_MASTER:
		_phase_timer.start(TeamMatch.ROUND_TIME if teams.is_active else Tournament.DUEL_TIME)
	_set_phase.rpc(Phase.PLAYING)


## Server only.
func _start_countdown_if_ready() -> void:
	if phase != Phase.COUNTDOWN or _countdown_running:
		return
	var missing: PackedStringArray = []
	for peer_id: int in NetworkManager.players:
		if peer_id not in _settled_peers:
			missing.append(NetworkManager.get_player_name(peer_id))
	if missing.is_empty():
		_start_countdown(_get_first_intro_time())
		return
	for peer_id: int in ready_peers:
		_show_waiting.rpc_id(peer_id, missing)


## Duels introduce their weapons one by one; before a tournament there is the bracket.
func _get_first_intro_time() -> float:
	if tournament.is_active:
		return ROUND_INTRO_TIME if tournament.is_single else Tournament.DRAW_TIME + ROUND_INTRO_TIME
	return LINEUP_TIME + LINEUP_TIME_EACH * weapon_ladder.size()


func _start_countdown(intro_time: float) -> void:
	_countdown_running = true
	_phase_timer.stop()
	var starts_at: float = clock.get_time() + intro_time + COUNTDOWN_TIME
	for peer_id: int in ready_peers:
		_show_countdown.rpc_id(peer_id, starts_at, intro_time)


func _on_phase_timeout() -> void:
	match phase:
		Phase.ENDED:
			_close_arena()
		Phase.ROUND_OVER:
			_start_next_round()
		Phase.PLAYING:
			round_timed_out.emit()
		Phase.COUNTDOWN when not _countdown_running:
			_start_countdown(_get_first_intro_time())


## Server only. `winner` is a team or TeamMatch.DRAW.
func finish_round(winner: int) -> void:
	if not multiplayer.is_server() or phase != Phase.PLAYING:
		return
	teams.record_round(winner)
	if teams.has_winner():
		_finish_team_match.rpc(winner)
		_phase_timer.start(RESULTS_TIME)
	else:
		_end_round.rpc(winner)
		_phase_timer.start(TeamMatch.PAUSE_TIME)


## Server only. `winner_id` is Tournament.NOBODY for a draw.
func finish_duel(winner_id: int) -> void:
	if not multiplayer.is_server() or phase != Phase.PLAYING:
		return
	var duel: Tournament.Duel = tournament.get_current_duel()
	tournament.record_round(winner_id)
	var is_decided: bool = duel.winner != Tournament.NOBODY
	_end_duel.rpc(winner_id, is_decided)
	_phase_timer.start(Tournament.PAUSE_TIME if is_decided and not tournament.is_single else Tournament.SHORT_PAUSE_TIME)


@rpc("authority", "call_local", "reliable")
func _end_duel(winner_id: int, is_decided: bool) -> void:
	_set_phase(Phase.ROUND_OVER)
	tournament.duel_ended.emit(winner_id, is_decided)


@rpc("authority", "call_local", "reliable")
func _finish_tournament() -> void:
	_set_phase(Phase.ENDED)
	tournament.finished.emit()


func _start_next_round() -> void:
	if tournament.is_active:
		if not tournament.is_over():
			tournament.start_round()
		if tournament.is_over():
			_finish_tournament.rpc()
			_phase_timer.start(Tournament.RESULTS_TIME)
			return
	else:
		teams.next_round()
	for peer_id: int in player_tiers:
		_set_tier.rpc(peer_id, _get_round_weapon(peer_id))
	_set_phase.rpc(Phase.COUNTDOWN)
	round_starting.emit()
	_start_countdown(ROUND_INTRO_TIME)


@rpc("authority", "call_local", "reliable")
func _end_round(winner: int) -> void:
	_set_phase(Phase.ROUND_OVER)
	teams.round_won.emit(winner)


@rpc("authority", "call_local", "reliable")
func _finish_team_match(winner: int) -> void:
	_set_phase(Phase.ENDED)
	teams.match_won.emit(winner)


@rpc("any_peer", "call_local", "reliable")
func _report_arena_ready() -> void:
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or phase == Phase.LOBBY:
		return
	if not player_tiers.has(peer_id) or ready_peers.has(peer_id):
		return
	ready_peers.append(peer_id)
	peer_arena_ready.emit(peer_id)
	if phase == Phase.COUNTDOWN and _countdown_running:
		_show_countdown.rpc_id(peer_id, _round_starts_at, 0.0)


@rpc("any_peer", "call_local", "reliable")
func _report_settled() -> void:
	var peer_id: int = multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and peer_id in ready_peers and peer_id not in _settled_peers:
		_settled_peers.append(peer_id)
		_start_countdown_if_ready()


## Server only. `shot` is null when the environment did it.
func register_kill(killer_id: int, victim_id: int, shot: Shot, is_headshot: bool) -> void:
	if not multiplayer.is_server() or phase != Phase.PLAYING:
		return
	var is_melee: bool = shot != null and shot.weapon.is_melee()
	stats.record_kill(killer_id, victim_id, is_headshot)
	_announce_kill.rpc(killer_id, victim_id, shot.weapon.display_name if shot != null else "", is_headshot)
	if mode != Mode.WEAPON_MASTER:
		return
	if is_melee and killer_id != victim_id and player_tiers.get(victim_id, 0) > 0:
		_set_tier.rpc(victim_id, player_tiers[victim_id] - 1)
	# A second kill with the old weapon (another pellet, a projectile still in the air, a fire
	# that keeps burning) arrives after the tier moved on. The victim still dies, but the killer
	# does not advance twice.
	if shot == null or not player_tiers.has(killer_id) or player_tiers[killer_id] != shot.weapon_tier:
		return
	if shot.weapon_tier + 1 >= weapon_ladder.size():
		_finish_match.rpc(killer_id)
		_phase_timer.start(RESULTS_TIME)
	else:
		_set_tier.rpc(killer_id, shot.weapon_tier + 1)


@rpc("authority", "call_local", "reliable")
func _announce_kill(killer_id: int, victim_id: int, weapon_name: String, is_headshot: bool) -> void:
	kill_announced.emit(killer_id, victim_id, weapon_name, is_headshot)


@rpc("authority", "call_local", "reliable")
func _set_tier(peer_id: int, tier: int) -> void:
	var previous_tier: int = player_tiers.get(peer_id, tier)
	player_tiers[peer_id] = tier
	tier_changed.emit(peer_id, tier, previous_tier)


@rpc("authority", "call_local", "reliable")
func _finish_match(winner_id: int) -> void:
	_set_phase(Phase.ENDED)
	match_won.emit(winner_id)


## Server only.
func _close_arena() -> void:
	arena_closing.emit()
	ready_peers.clear()
	bots.clear()
	teams.remove_bots()
	for peer_id: int in NetworkManager.players:
		_return_to_lobby.rpc_id(peer_id)
	if teams.is_active and teams.shuffle_after_match:
		teams.shuffle()


@rpc("authority", "call_local", "reliable")
func _return_to_lobby() -> void:
	# Also reaches players who joined during the results and never left the lobby.
	var was_in_match: bool = phase != Phase.LOBBY
	phase = Phase.LOBBY
	player_tiers.clear()
	weapon_ladder.clear()
	melee_rack.clear()
	phase_changed.emit()
	if was_in_match:
		SceneChanger.change_to(NetworkManager.LOBBY_SCENE)

#endregion

func _on_player_registered(peer_id: int) -> void:
	_sync_mode.rpc_id(peer_id, mode)
	rules.send_to(peer_id)
	_sync_armory.rpc_id(peer_id, _serialize_armory())
	teams.add_missing_players()
	tournament.send_to_newcomer()
	if phase == Phase.LOBBY or phase == Phase.ENDED:
		return
	# Late joiners start level with whoever is last.
	_set_tier.rpc(peer_id, player_tiers.values().min() if mode == Mode.WEAPON_MASTER else _get_round_weapon(peer_id))
	_begin_match.rpc_id(peer_id, _serialize_weapons(weapon_ladder), _serialize_weapons(melee_rack), player_tiers, phase)


func _on_player_left(peer_id: int) -> void:
	ready_peers.erase(peer_id)
	_settled_peers.erase(peer_id)
	stats.remove_player(peer_id)
	_pending_prompts.erase(peer_id)
	forging_changed.emit()
	armory.erase(peer_id)
	teams.remove_player(peer_id)
	_sync_armory.rpc(_serialize_armory())
	_forget_player.rpc(peer_id)
	_start_countdown_if_ready()


@rpc("authority", "call_local", "reliable")
func _forget_player(peer_id: int) -> void:
	player_tiers.erase(peer_id)


func _reset() -> void:
	_phase_timer.stop()
	phase = Phase.LOBBY
	player_tiers.clear()
	weapon_ladder.clear()
	melee_rack.clear()
	armory.clear()
	ready_peers.clear()
	bots.clear()
	_pending_prompts.clear()
	teams.reset()
	tournament.reset()
	tournament.forget_turns()
	rules.reset()
	clock.reset()
	stats.reset()
	_settled_peers.clear()
	_round_starts_at = 0.0
	mode = Mode.WEAPON_MASTER
	_session += 1


## Weapons cross the network as plain dictionaries, never as objects.
func _serialize_armory() -> Dictionary:
	var data: Dictionary = {}
	for peer_id: int in armory:
		data[peer_id] = armory[peer_id].to_dict()
	return data


static func _serialize_weapons(weapons: Array[WeaponData]) -> Array[Dictionary]:
	var data: Array[Dictionary] = []
	for weapon: WeaponData in weapons:
		data.append(weapon.to_dict())
	return data


static func _deserialize_weapons(data: Array) -> Array[WeaponData]:
	var weapons: Array[WeaponData] = []
	for entry: Dictionary in data:
		weapons.append(WeaponData.from_dict(entry))
	return weapons
