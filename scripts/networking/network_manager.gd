extends Node
## Autoload: owns the ENet connection, the player roster and LAN discovery.

signal roster_changed
## Server only: the peer has introduced itself and can receive game state.
signal player_registered(peer_id: int)
signal player_left(peer_id: int)
signal join_failed(reason: String)
signal session_ended

const DEFAULT_PORT: int = 7777
const MAX_PLAYERS: int = 8
const JOIN_TIMEOUT: float = 6.0
const MAX_NAME_LENGTH: int = 20
const MAIN_MENU_SCENE: String = "res://scenes/menus/main_menu.tscn"
const LOBBY_SCENE: String = "res://scenes/menus/host_lobby.tscn"

var local_player_name: String = _default_player_name()
var server_name: String = ""
var port: int = DEFAULT_PORT
## peer_id -> name. Written by the server, mirrored on clients.
var players: Dictionary[int, String] = {}
## Why the last session ended; the main menu shows it once.
var notice: String = ""
var discovery: LanDiscovery = LanDiscovery.new()

var _join_timer: Timer = Timer.new()


func _ready() -> void:
	discovery.name = "LanDiscovery"
	add_child(discovery)
	_join_timer.one_shot = true
	_join_timer.timeout.connect(_on_join_failed.bind("No answer from that address."))
	add_child(_join_timer)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_join_failed.bind("Could not connect."))
	multiplayer.server_disconnected.connect(leave_game.bind("The host closed the game."))


func host_game(new_server_name: String, new_port: int) -> Error:
	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var error: Error = peer.create_server(new_port, MAX_PLAYERS - 1)
	if error != OK:
		return error
	port = new_port
	server_name = clean_name(new_server_name, "%s's game" % local_player_name)
	multiplayer.multiplayer_peer = peer
	players = {1: local_player_name}
	discovery.start_broadcasting(_describe_server)
	SceneChanger.change_to(LOBBY_SCENE)
	return OK


func join_game(address: String, new_port: int) -> Error:
	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var error: Error = peer.create_client(address, new_port)
	if error != OK:
		return error
	port = new_port
	multiplayer.multiplayer_peer = peer
	_join_timer.start(JOIN_TIMEOUT)
	return OK


## Ends the session on this machine and returns to the main menu.
func leave_game(reason: String = "") -> void:
	_close_connection()
	notice = reason
	session_ended.emit()
	SceneChanger.change_to(MAIN_MENU_SCENE)


func cancel_join() -> void:
	_close_connection()


func get_player_name(peer_id: int) -> String:
	return players.get(peer_id, "Target %d" % -peer_id if peer_id < 0 else "Player")


func clean_name(raw_name: String, fallback: String) -> String:
	var clean: String = raw_name.strip_escapes().strip_edges().left(MAX_NAME_LENGTH)
	return fallback if clean.is_empty() else clean


func _close_connection() -> void:
	_join_timer.stop()
	discovery.stop_broadcasting()
	multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	players.clear()


func _describe_server() -> Dictionary:
	return {
		"server_name": server_name,
		"port": port,
		"player_count": players.size(),
		"max_players": MAX_PLAYERS,
		"mode": "Weapon Master",
	}


@rpc("any_peer", "call_remote", "reliable")
func _register_player(player_name: String) -> void:
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or players.has(peer_id):
		return
	players[peer_id] = clean_name(player_name, "Player %d" % (players.size() + 1))
	_sync_roster.rpc(server_name, players)
	roster_changed.emit()
	player_registered.emit(peer_id)


@rpc("authority", "call_remote", "reliable")
func _sync_roster(new_server_name: String, new_players: Dictionary) -> void:
	var just_joined: bool = players.is_empty()
	server_name = new_server_name
	players.assign(new_players)
	if just_joined and players.has(multiplayer.get_unique_id()):
		_join_timer.stop()
		SceneChanger.change_to(LOBBY_SCENE)
	roster_changed.emit()


func _on_connected_to_server() -> void:
	_register_player.rpc_id(1, local_player_name)


func _on_join_failed(reason: String) -> void:
	_close_connection()
	join_failed.emit(reason)


func _on_peer_disconnected(peer_id: int) -> void:
	if not multiplayer.is_server() or not players.erase(peer_id):
		return
	_sync_roster.rpc(server_name, players)
	roster_changed.emit()
	player_left.emit(peer_id)


func _default_player_name() -> String:
	for variable: String in ["USERNAME", "USER"]:
		if OS.has_environment(variable):
			return clean_name(OS.get_environment(variable), "Player")
	return "Player"
