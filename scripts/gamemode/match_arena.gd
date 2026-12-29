class_name MatchArena
extends Node3D
## Spawns players through the server and wires them to the arena's shared systems.

## A solo host gets walking targets, so the ladder can be played without a second machine.
const SOLO_TARGET_COUNT: int = 3
## Spawns are picked at random among this many of the safest points.
const SPAWN_CHOICES: int = 3

@export var player_scene: PackedScene
@export var character_scenes: Array[PackedScene] = []

@onready var shots: ShotSimulator = %Shots
@onready var effects: ArenaEffects = %Effects
@onready var _hud: Hud = %Hud
@onready var _players: Node3D = %Players
@onready var _spawner: MultiplayerSpawner = %PlayerSpawner
@onready var _spawn_points: Node3D = %SpawnPoints


func _ready() -> void:
	shots.arena = self
	_spawner.spawn_function = _create_player
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Input.use_accumulated_input = false
	if multiplayer.is_server():
		WeaponMaster.peer_arena_ready.connect(_on_peer_arena_ready)
		WeaponMaster.arena_closing.connect(_remove_all_players)
		NetworkManager.player_left.connect(_remove_player)
		# Clients with a faster disk may have reported in before this scene existed.
		for peer_id: int in WeaponMaster.ready_peers:
			_on_peer_arena_ready(peer_id)
		if NetworkManager.players.size() == 1:
			for index: int in SOLO_TARGET_COUNT:
				_spawn_player(-1 - index)
	WeaponMaster.notify_arena_ready()


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Input.use_accumulated_input = true


func get_player(peer_id: int) -> Player:
	return _players.get_node_or_null(str(peer_id)) as Player


func get_players() -> Array[Player]:
	var players: Array[Player] = []
	players.assign(_players.get_children())
	return players


## One of the spawn points farthest from everybody alive.
func pick_spawn_point() -> Transform3D:
	var points: Array[Node] = _spawn_points.get_children()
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
	_spawn_player(peer_id)


func _spawn_player(peer_id: int) -> void:
	var point: Transform3D = pick_spawn_point()
	var player: Player = _spawner.spawn({
		"peer_id": peer_id,
		"position": point.origin,
		"yaw": point.basis.get_euler().y,
		"character": _pick_character(),
	})
	for ready_peer: int in WeaponMaster.ready_peers:
		player.show_to_peer(ready_peer)


## A look nobody in the match has yet; there are more characters than player slots and targets.
func _pick_character() -> int:
	var free: Array[int] = []
	for index: int in character_scenes.size():
		if not get_players().any(func(player: Player) -> bool: return player.character_scene == character_scenes[index]):
			free.append(index)
	return free.pick_random() if not free.is_empty() else randi() % character_scenes.size()


## Runs on every peer, for each spawn.
func _create_player(data: Dictionary) -> Node:
	var player: Player = player_scene.instantiate()
	player.name = str(data["peer_id"])
	player.peer_id = data["peer_id"]
	player.arena = self
	player.character_scene = character_scenes[data["character"]]
	player.position = data["position"]
	player.net_position = data["position"]
	player.net_yaw = data["yaw"]
	if player.peer_id == multiplayer.get_unique_id():
		player.ready.connect(_hud.bind_player.bind(player))
	return player


func _remove_player(peer_id: int) -> void:
	var player: Player = get_player(peer_id)
	if player != null:
		_players.remove_child(player)
		player.queue_free()


func _remove_all_players() -> void:
	for player: Player in get_players():
		_remove_player(player.peer_id)
