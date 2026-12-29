class_name MatchArena
extends Node3D
## Spawns players through the server and wires them to the arena's shared systems.

## Spawns are picked at random among this many of the safest points.
const SPAWN_CHOICES: int = 5
## Cosine of the angle within which homing shots notice somebody.
const HOMING_CONE: float = 0.55
## Anybody lower than this in the tournament is in the pit.
const STANDS_HEIGHT: float = 3.0
## This many frames in a row faster than this mean that loading is really over.
const SMOOTH_FRAMES: int = 12
const SMOOTH_FRAME_TIME: float = 0.05
## A computer that never gets there still wants to play.
const SETTLE_TIMEOUT: float = 12.0

@export var player_scene: PackedScene

## The map for each WeaponMaster.Mode.
@export var maps: Array[PackedScene] = []

@onready var shots: ShotSimulator = %Shots
@onready var crowd: CrowdThrows = %Crowd
@onready var circle: DeathCircle = %DeathCircle
@onready var hits: HitResolver = %Hits
@onready var destruction: Destruction = %Destruction
@onready var grenades: Grenades = %Grenades
@onready var effects: ArenaEffects = %Effects
@onready var _hud: Hud = %Hud
@onready var _players: Node3D = %Players
@onready var _spawner: MultiplayerSpawner = %PlayerSpawner
@onready var _spectator: SpectatorCamera = %SpectatorCamera


## One node per group of spawn points: SpawnPoints and TeamSpawns, or Pit and Stands.
var _map: Node3D
## Server only, for the bots.
var bot_navigation: BotNavigation = null
var _smooth_frames: int = 0
var _settling_for: float = 0.0


func _ready() -> void:
	_map = maps[WeaponMaster.mode].instantiate()
	# A map with its own light does without the open sky.
	if _map.has_node("WorldEnvironment"):
		$WorldEnvironment.free()
		$Sun.free()
	add_child(_map)
	shots.arena = self
	crowd.arena = self
	grenades.arena = self
	circle.arena = self
	_hud.bind_circle(circle)
	hits.arena = self
	destruction.arena = self
	destruction.setup(_map)
	_spectator.arena = self
	_hud.bind_spectator(_spectator)
	_spawner.spawn_function = _create_player
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Input.use_accumulated_input = false
	if multiplayer.is_server():
		WeaponMaster.peer_arena_ready.connect(_on_peer_arena_ready)
		WeaponMaster.arena_closing.connect(_remove_all_players)
		NetworkManager.player_left.connect(_remove_player)
		NetworkManager.player_left.connect(func(_peer_id: int) -> void: _check_round())
		WeaponMaster.phase_changed.connect(_check_round)
		# Deferred, so that two players who kill each other at once both count as dead.
		WeaponMaster.kill_announced.connect(func(_killer: int, _victim: int, _weapon: String, _head: bool) -> void: _check_round.call_deferred())
		WeaponMaster.round_starting.connect(_restart_players)
		WeaponMaster.round_timed_out.connect(_decide_round)
		# Clients with a faster disk may have reported in before this scene existed.
		for peer_id: int in WeaponMaster.ready_peers:
			_on_peer_arena_ready(peer_id)
		if not WeaponMaster.bots.is_empty():
			_prepare_navigation()
			for peer_id: int in WeaponMaster.bots:
				_spawn_player(peer_id)
	WeaponMaster.notify_arena_ready()


## Tells the server when this computer has got over loading.
func _process(delta: float) -> void:
	_settling_for += delta
	var is_smooth: bool = delta < SMOOTH_FRAME_TIME and WeaponMaster.clock.is_synced and get_player(multiplayer.get_unique_id()) != null
	_smooth_frames = _smooth_frames + 1 if is_smooth else 0
	if _smooth_frames >= SMOOTH_FRAMES or _settling_for > SETTLE_TIMEOUT:
		set_process(false)
		WeaponMaster.notify_settled()


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Input.use_accumulated_input = true


func get_player(peer_id: int) -> Player:
	return _players.get_node_or_null(str(peer_id)) as Player


func get_players() -> Array[Player]:
	var players: Array[Player] = []
	players.assign(_players.get_children())
	return players


func _prepare_navigation() -> void:
	bot_navigation = BotNavigation.new()
	add_child(bot_navigation)
	var places: Array[Vector3] = []
	var group: Node = _map.get_node("Pit") if WeaponMaster.tournament.is_active else _map.get_node("SpawnPoints")
	for point: Marker3D in group.get_children():
		places.append(point.global_position)
	bot_navigation.bake(_map, places)


## Server only. A shot rings out, and bots in the area prick up their ears.
func make_noise(shooter: Player) -> void:
	for peer_id: int in WeaponMaster.bots:
		var bot: Player = get_player(peer_id)
		if bot != null and bot != shooter and bot.alive:
			bot.hear(shooter)


## Closest living player who is not the shooter. With `heading`, only those roughly ahead.
func find_nearest_enemy(from: Vector3, shooter_id: int, reach: float, skipped: Array[Player], heading: Vector3 = Vector3.ZERO) -> Player:
	var nearest: Player = null
	var nearest_distance: float = reach
	for player: Player in get_players():
		if not player.alive or player in skipped or not WeaponMaster.is_enemy(shooter_id, player.peer_id):
			continue
		var chest: Vector3 = player.get_chest()
		var distance: float = from.distance_to(chest)
		if distance >= nearest_distance or (heading != Vector3.ZERO and heading.dot(from.direction_to(chest)) < HOMING_CONE):
			continue
		if shots.has_clear_path(from, chest):
			nearest = player
			nearest_distance = distance
	return nearest


## Where a player starts: next to the team, in the pit or its stands, or far from everybody else.
func pick_spawn_point(peer_id: int) -> Transform3D:
	match WeaponMaster.mode:
		WeaponMaster.Mode.TEAM_DEATHMATCH:
			return _get_team_spawn(peer_id)
		WeaponMaster.Mode.TOURNAMENT, WeaponMaster.Mode.DUEL:
			return _get_tournament_spawn(peer_id)
	return _pick_safe_spawn(_map.get_node("SpawnPoints"))


## The fighters change sides every round.
func _get_tournament_spawn(peer_id: int) -> Transform3D:
	var tournament: Tournament = WeaponMaster.tournament
	if tournament.is_fighter(peer_id):
		var side: int = (tournament.fighters.find(peer_id) + tournament.round_index) % 2
		return (_map.get_node("Pit").get_child(side) as Marker3D).global_transform
	return _pick_safe_spawn(_map.get_node("Stands"))


## The teams change sides every round.
func _get_team_spawn(peer_id: int) -> Transform3D:
	var team: int = WeaponMaster.teams.get_team(peer_id)
	var place: int = maxi(WeaponMaster.teams.get_members(team).find(peer_id), 0)
	var side: Node = _map.get_node("TeamSpawns").get_child((maxi(team, 0) + WeaponMaster.teams.round_index) % 2)
	return (side.get_child(place % side.get_child_count()) as Marker3D).global_transform


## One of the spawn points farthest from everybody alive.
func _pick_safe_spawn(group: Node) -> Transform3D:
	var points: Array[Node] = group.get_children()
	var clearance: Dictionary[Node, float] = {}
	for point: Marker3D in points:
		var nearest: float = INF
		for player: Player in get_players():
			if player.alive:
				nearest = minf(nearest, point.global_position.distance_squared_to(player.net_position))
		clearance[point] = nearest
	points.sort_custom(func(a: Node, b: Node) -> bool: return clearance[a] > clearance[b])
	return (points[randi() % SPAWN_CHOICES] as Marker3D).global_transform


func _on_peer_arena_ready(peer_id: int) -> void:
	# Making a synchronizer visible is what sends the spawn to that peer.
	for player: Player in get_players():
		player.show_to_peer(peer_id)
	destruction.send_state(peer_id)
	_spawn_player(peer_id)


func _spawn_player(peer_id: int) -> void:
	var point: Transform3D = pick_spawn_point(peer_id)
	# Whoever joins a round of Team Deathmatch that is already running watches until the next one.
	var is_waiting: bool = WeaponMaster.teams.is_active and WeaponMaster.phase != WeaponMaster.Phase.COUNTDOWN
	var player: Player = _spawner.spawn({
		"peer_id": peer_id,
		"position": point.origin,
		"yaw": point.basis.get_euler().y,
		"alive": not is_waiting,
		"grenade": grenades.pick_kind(),
		"character": NetworkManager.characters[peer_id] if NetworkManager.characters.has(peer_id) else randi() % CharacterCatalog.get_count(),
	})
	for ready_peer: int in WeaponMaster.ready_peers:
		player.show_to_peer(ready_peer)


## Runs on every peer, for each spawn.
func _create_player(data: Dictionary) -> Node:
	var player: Player = player_scene.instantiate()
	player.name = str(data["peer_id"])
	player.peer_id = data["peer_id"]
	player.arena = self
	player.character_scene = CharacterCatalog.load_scene(data["character"])
	player.position = data["position"]
	player.net_position = data["position"]
	player.net_yaw = data["yaw"]
	player.alive = data["alive"]
	player.grenade_kind = data["grenade"]
	player.health = WeaponMaster.rules.health if player.alive else 0.0
	if player.peer_id == multiplayer.get_unique_id():
		player.ready.connect(_hud.bind_player.bind(player))
	return player


func _restart_players() -> void:
	for player: Player in get_players():
		# Whoever is already in the stands and stays there keeps their seat.
		if not player.is_spectating() or not player.alive or player.net_position.y < STANDS_HEIGHT:
			player.respawn()


## Server only. Ends the round once a team has nobody left standing.
func _check_round() -> void:
	if WeaponMaster.phase != WeaponMaster.Phase.PLAYING:
		return
	if WeaponMaster.tournament.is_active:
		var fighters: Array[Player] = _get_standing_fighters()
		if fighters.size() < 2:
			WeaponMaster.finish_duel(Tournament.NOBODY if fighters.is_empty() else fighters[0].peer_id)
		return
	if not WeaponMaster.teams.is_active:
		return
	var standing: Array[int] = [0, 0]
	for player: Player in get_players():
		var team: int = WeaponMaster.teams.get_team(player.peer_id)
		if player.alive and team != TeamMatch.NO_TEAM:
			standing[team] += 1
	if standing[0] == 0 or standing[1] == 0:
		WeaponMaster.finish_round(TeamMatch.DRAW if standing[0] == standing[1] else int(standing[1] > 0))


## Server only. Out of time: more survivors win, then more health.
func _decide_round() -> void:
	if WeaponMaster.tournament.is_active:
		var fighters: Array[Player] = _get_standing_fighters()
		var lead: float = fighters[0].health - fighters[1].health
		WeaponMaster.finish_duel(Tournament.NOBODY if is_zero_approx(lead) else fighters[int(lead < 0.0)].peer_id)
		return
	var score: Array[float] = [0.0, 0.0]
	for player: Player in get_players():
		var team: int = WeaponMaster.teams.get_team(player.peer_id)
		if player.alive and team != TeamMatch.NO_TEAM:
			score[team] += 1000.0 + player.health
	WeaponMaster.finish_round(TeamMatch.DRAW if is_equal_approx(score[0], score[1]) else int(score[1] > score[0]))


func _get_standing_fighters() -> Array[Player]:
	return get_players().filter(func(player: Player) -> bool: return player.alive and WeaponMaster.tournament.is_fighter(player.peer_id))


func _remove_player(peer_id: int) -> void:
	var player: Player = get_player(peer_id)
	if player != null:
		_players.remove_child(player)
		player.queue_free()


func _remove_all_players() -> void:
	for player: Player in get_players():
		_remove_player(player.peer_id)
