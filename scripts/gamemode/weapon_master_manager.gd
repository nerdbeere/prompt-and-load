extends Node
## Autoload "WeaponMaster": server-authoritative Weapon Master (Gun Game) state.
## Only the server decides; clients hold a mirror that arrives through the authority RPCs below.

signal phase_changed
signal armory_changed
signal prompt_rejected(reason: String)
## Server only: a weapon started or finished being generated.
signal forging_changed
signal tier_changed(peer_id: int, tier: int, previous_tier: int)
signal kill_announced(killer_id: int, victim_id: int, weapon_name: String)
signal countdown_started(seconds: float)
signal match_won(winner_id: int)
## Server only: the peer has loaded the arena and can receive spawns.
signal peer_arena_ready(peer_id: int)
## Server only: players must leave the tree now, before clients unload the arena.
signal arena_closing

enum Phase { LOBBY, COUNTDOWN, PLAYING, ENDED }

const LADDER_SIZE: int = 10
const MAX_WEAPONS_PER_PLAYER: int = 3
const RESULTS_TIME: float = 7.0
const COUNTDOWN_TIME: float = 3.0
## The countdown starts without players who take longer than this to load.
const LOADING_TIMEOUT: float = 10.0
const ARENA_SCENE: String = "res://scenes/game/match_arena.tscn"
const STARTER_WEAPONS: Array[String] = [
	"res://resources/weapons/boomstick.tres",
	"res://resources/weapons/burst_carbine.tres",
	"res://resources/weapons/longshot.tres",
	"res://resources/weapons/pea_shooter.tres",
	"res://resources/weapons/plasma_thrower.tres",
	"res://resources/weapons/pocket_smg.tres",
	"res://resources/weapons/rocket_tube.tres",
	"res://resources/weapons/rusty_revolver.tres",
	"res://resources/weapons/service_rifle.tres",
	"res://resources/weapons/sun_beam.tres",
]

var phase: Phase = Phase.LOBBY
## peer_id -> tier index into weapon_ladder.
var player_tiers: Dictionary[int, int] = {}
var weapon_ladder: Array[WeaponData] = []
## peer_id -> Array of that player's prompted WeaponData. Kept between rounds.
var armory: Dictionary[int, Array] = {}
## Server only: peers whose arena is loaded. Arena RPCs go to these and nobody else.
var ready_peers: Array[int] = []
var generator: PromptWeaponGenerator = LlmWeaponGenerator.new()

## Server only: peer_id -> prompts still being generated.
var _pending_prompts: Dictionary[int, int] = {}
## Tells an answer that belongs to an earlier session from one that belongs to this one.
var _session: int = 0
## Server only: ends the loading wait, the countdown and the results screen.
var _phase_timer: Timer = Timer.new()
var _countdown_running: bool = false
var _model_paths: Array[String] = []


func _ready() -> void:
	generator.name = "PromptWeaponGenerator"
	add_child(generator)
	_phase_timer.one_shot = true
	_phase_timer.timeout.connect(_on_phase_timeout)
	add_child(_phase_timer)
	NetworkManager.player_registered.connect(_on_player_registered)
	NetworkManager.player_left.connect(_on_player_left)
	NetworkManager.session_ended.connect(_reset)


#region Armory

func submit_prompt(prompt: String) -> void:
	_request_weapon.rpc_id(1, PromptWeaponGenerator.clean(prompt))


func remove_weapon(weapon_id: String) -> void:
	_request_removal.rpc_id(1, weapon_id)


func get_weapon_count(peer_id: int) -> int:
	return armory[peer_id].size() if armory.has(peer_id) else 0


@rpc("any_peer", "call_local", "reliable")
func _request_weapon(prompt: String) -> void:
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or not NetworkManager.players.has(peer_id):
		return
	if phase != Phase.LOBBY:
		_reject_prompt.rpc_id(peer_id, "The armory is closed during a match.")
		return
	var pending: int = _pending_prompts.get(peer_id, 0)
	if get_weapon_count(peer_id) + pending >= MAX_WEAPONS_PER_PLAYER:
		_reject_prompt.rpc_id(peer_id, "You already have %d weapons. Remove one first." % MAX_WEAPONS_PER_PLAYER)
		return

	var session: int = _session
	_pending_prompts[peer_id] = pending + 1
	forging_changed.emit()
	var weapon: WeaponData = await generator.generate_weapon(prompt)
	# The player may have left, or the session ended, while the generator was working.
	if session != _session or not _pending_prompts.has(peer_id):
		return
	_pending_prompts[peer_id] -= 1
	forging_changed.emit()
	if weapon == null:
		_reject_prompt.rpc_id(peer_id, "That prompt did not produce a weapon.")
		return
	weapon.id = "p%d_%s" % [peer_id, weapon.id]
	var weapons: Array = armory.get_or_add(peer_id, [])
	if weapons.any(func(owned: WeaponData) -> bool: return owned.id == weapon.id):
		_reject_prompt.rpc_id(peer_id, "You already forged that one.")
		return
	weapons.append(weapon)
	_sync_armory.rpc(_serialize_armory())


@rpc("any_peer", "call_local", "reliable")
func _request_removal(weapon_id: String) -> void:
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or phase != Phase.LOBBY or not armory.has(peer_id):
		return
	armory[peer_id] = armory[peer_id].filter(func(owned: WeaponData) -> bool: return owned.id != weapon_id)
	_sync_armory.rpc(_serialize_armory())


@rpc("authority", "call_local", "reliable")
func _reject_prompt(reason: String) -> void:
	prompt_rejected.emit(reason)


@rpc("authority", "call_local", "reliable")
func _sync_armory(data: Dictionary) -> void:
	if not multiplayer.is_server():
		armory.clear()
		for peer_id: int in data:
			armory[peer_id] = _deserialize_weapons(data[peer_id])
	armory_changed.emit()

#endregion

#region Match flow

## Reads the models in the background while players are in the lobby, so the match starts without
## a freeze.
func preload_models() -> void:
	for model: String in WeaponData.MODELS:
		var path: String = WeaponData.MODEL_FOLDER + model + ".fbx"
		if not _model_paths.has(path):
			_model_paths.append(path)
			ResourceLoader.load_threaded_request(path)

func is_forging() -> bool:
	return _pending_prompts.values().any(func(count: int) -> bool: return count > 0)


func can_start_match() -> bool:
	return multiplayer.is_server() and phase == Phase.LOBBY and not is_forging()


## Server only.
func start_match() -> void:
	if not can_start_match():
		return
	var tiers: Dictionary[int, int] = {}
	for peer_id: int in NetworkManager.players:
		tiers[peer_id] = 0
	ready_peers.clear()
	var ladder: Array[Dictionary] = _serialize_weapons(_build_ladder())
	_countdown_running = false
	_phase_timer.start(LOADING_TIMEOUT)
	for peer_id: int in NetworkManager.players:
		_begin_match.rpc_id(peer_id, ladder, tiers, Phase.COUNTDOWN)


## Every arena calls this once it is loaded.
func notify_arena_ready() -> void:
	_report_arena_ready.rpc_id(1)


## Round-robin over the players so everybody is represented, topped up with starter weapons.
func _build_ladder() -> Array[WeaponData]:
	var ladder: Array[WeaponData] = []
	for slot: int in MAX_WEAPONS_PER_PLAYER:
		for peer_id: int in armory:
			if slot < armory[peer_id].size() and ladder.size() < LADDER_SIZE:
				ladder.append(armory[peer_id][slot])
	var starters: Array[String] = STARTER_WEAPONS.duplicate()
	starters.shuffle()
	for path: String in starters:
		if ladder.size() >= LADDER_SIZE:
			break
		ladder.append(load(path))
	# Strongest first: the closer to winning, the harder the kill.
	ladder.sort_custom(func(a: WeaponData, b: WeaponData) -> bool: return a.power_score() > b.power_score())
	return ladder


@rpc("authority", "call_local", "reliable")
func _begin_match(ladder: Array, tiers: Dictionary, starting_phase: Phase) -> void:
	weapon_ladder = _deserialize_weapons(ladder)
	player_tiers.assign(tiers)
	_set_phase(starting_phase)
	SceneChanger.change_to(ARENA_SCENE)


@rpc("authority", "call_local", "reliable")
func _set_phase(new_phase: Phase) -> void:
	phase = new_phase
	phase_changed.emit()


@rpc("authority", "call_local", "reliable")
func _show_countdown(seconds: float) -> void:
	countdown_started.emit(seconds)


## Server only.
func _start_countdown_if_ready() -> void:
	if phase != Phase.COUNTDOWN or _countdown_running:
		return
	if NetworkManager.players.keys().all(func(peer_id: int) -> bool: return ready_peers.has(peer_id)):
		_start_countdown()


func _start_countdown() -> void:
	_countdown_running = true
	_phase_timer.start(COUNTDOWN_TIME)
	for peer_id: int in ready_peers:
		_show_countdown.rpc_id(peer_id, COUNTDOWN_TIME)


func _on_phase_timeout() -> void:
	if phase == Phase.ENDED:
		_close_arena()
	elif not _countdown_running:
		_start_countdown()
	else:
		for peer_id: int in NetworkManager.players:
			_set_phase.rpc_id(peer_id, Phase.PLAYING)


@rpc("any_peer", "call_local", "reliable")
func _report_arena_ready() -> void:
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or phase == Phase.LOBBY:
		return
	if not player_tiers.has(peer_id) or ready_peers.has(peer_id):
		return
	ready_peers.append(peer_id)
	peer_arena_ready.emit(peer_id)
	_start_countdown_if_ready()


## Server only. `weapon_tier` is the tier the weapon had when the shot left it.
func register_kill(killer_id: int, victim_id: int, weapon_tier: int, is_melee: bool) -> void:
	if not multiplayer.is_server() or phase != Phase.PLAYING:
		return
	var weapon_name: String = "Knife"
	if not is_melee:
		weapon_name = weapon_ladder[weapon_tier].display_name if weapon_tier >= 0 else ""
	_announce_kill.rpc(killer_id, victim_id, weapon_name)
	if is_melee and player_tiers.get(victim_id, 0) > 0:
		_set_tier.rpc(victim_id, player_tiers[victim_id] - 1)
	# A second kill with the old weapon (another pellet, a projectile still in the air) arrives
	# after the tier moved on. The victim still dies, but the killer does not advance twice.
	if not player_tiers.has(killer_id) or player_tiers[killer_id] != weapon_tier:
		return
	if weapon_tier + 1 >= weapon_ladder.size():
		_finish_match.rpc(killer_id)
		_phase_timer.start(RESULTS_TIME)
	else:
		_set_tier.rpc(killer_id, weapon_tier + 1)


@rpc("authority", "call_local", "reliable")
func _announce_kill(killer_id: int, victim_id: int, weapon_name: String) -> void:
	kill_announced.emit(killer_id, victim_id, weapon_name)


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
	for peer_id: int in NetworkManager.players:
		_return_to_lobby.rpc_id(peer_id)


@rpc("authority", "call_local", "reliable")
func _return_to_lobby() -> void:
	# Also reaches players who joined during the results and never left the lobby.
	var was_in_match: bool = phase != Phase.LOBBY
	phase = Phase.LOBBY
	player_tiers.clear()
	weapon_ladder.clear()
	phase_changed.emit()
	if was_in_match:
		SceneChanger.change_to(NetworkManager.LOBBY_SCENE)

#endregion

func _on_player_registered(peer_id: int) -> void:
	_sync_armory.rpc_id(peer_id, _serialize_armory())
	if phase != Phase.PLAYING and phase != Phase.COUNTDOWN:
		return
	# Late joiners start level with whoever is last.
	_set_tier.rpc(peer_id, player_tiers.values().min())
	_begin_match.rpc_id(peer_id, _serialize_weapons(weapon_ladder), player_tiers, phase)


func _on_player_left(peer_id: int) -> void:
	ready_peers.erase(peer_id)
	_pending_prompts.erase(peer_id)
	forging_changed.emit()
	armory.erase(peer_id)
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
	armory.clear()
	ready_peers.clear()
	_pending_prompts.clear()
	_session += 1


## Weapons cross the network as plain dictionaries, never as objects.
func _serialize_armory() -> Dictionary:
	var data: Dictionary = {}
	for peer_id: int in armory:
		var weapons: Array[WeaponData] = []
		weapons.assign(armory[peer_id])
		data[peer_id] = _serialize_weapons(weapons)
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
