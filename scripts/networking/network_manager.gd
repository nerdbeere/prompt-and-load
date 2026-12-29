extends Node
## Autoload: owns the ENet connection, the player roster and LAN discovery.

signal roster_changed
## Server only: the peer has introduced itself and can receive game state.
signal player_registered(peer_id: int)
signal player_left(peer_id: int)
signal join_failed(reason: String)
signal session_ended

const DEFAULT_PORT: int = 7777
const MAX_PLAYERS: int = 10
const JOIN_TIMEOUT: float = 6.0
const MAX_NAME_LENGTH: int = 20
## Bots have negative peer ids, counting down from -1. The names are the same on every computer.
const BOT_NAMES: Array[String] = ["Rusty", "Biscuit", "Doris", "Sprocket", "Waffles", "Gustav", "Pickle", "Turbo", "Mildred"]
const MAIN_MENU_SCENE: String = "res://scenes/menus/main_menu.tscn"
const LOBBY_SCENE: String = "res://scenes/menus/host_lobby.tscn"

var server_name: String = ""
var port: int = DEFAULT_PORT
## peer_id -> name. Written by the server, mirrored on clients.
var players: Dictionary[int, String] = {}
## peer_id -> index into CharacterCatalog. Same rules as `players`.
var characters: Dictionary[int, int] = {}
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
	server_name = clean_name(new_server_name, "%s's game" % Settings.player_name)
	multiplayer.multiplayer_peer = peer
	players = {1: Settings.player_name}
	characters = {1: Settings.character}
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


## Takes effect the next time this player spawns.
func choose_character(index: int) -> void:
	Settings.update(&"character", index)
	Settings.save()
	if not players.is_empty():
		_request_character.rpc_id(1, index)


func get_player_name(peer_id: int) -> String:
	if peer_id < 0:
		return "Bot %s" % BOT_NAMES[(-peer_id - 1) % BOT_NAMES.size()]
	return players.get(peer_id, "Player")


func clean_name(raw_name: String, fallback: String) -> String:
	var clean: String = raw_name.strip_escapes().strip_edges().left(MAX_NAME_LENGTH)
	return fallback if clean.is_empty() else clean


func _close_connection() -> void:
	_join_timer.stop()
	discovery.stop_broadcasting()
	multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	players.clear()
	characters.clear()


func _describe_server() -> Dictionary:
	return {
		"server_name": server_name,
		"port": port,
		"player_count": players.size(),
		"max_players": MAX_PLAYERS,
		"mode": WeaponMaster.get_mode_name(),
		"version": Updater.get_version(),
	}


@rpc("any_peer", "call_remote", "reliable")
func _register_player(player_name: String, character: int, version: String) -> void:
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or players.has(peer_id):
		return
	if version != Updater.get_version():
		_refuse.rpc_id(peer_id, "This game runs version %s and you have %s. Everybody needs the same one." % [Updater.get_version(), clean_name(version, "another")])
		return
	players[peer_id] = clean_name(player_name, "Player %d" % (players.size() + 1))
	characters[peer_id] = _check_character(character)
	_sync_roster.rpc(server_name, players, characters)
	roster_changed.emit()
	player_registered.emit(peer_id)


@rpc("authority", "call_remote", "reliable")
func _refuse(reason: String) -> void:
	_on_join_failed(reason)


@rpc("any_peer", "call_local", "reliable")
func _request_character(index: int) -> void:
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or not players.has(peer_id):
		return
	characters[peer_id] = _check_character(index)
	_sync_roster.rpc(server_name, players, characters)
	roster_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _sync_roster(new_server_name: String, new_players: Dictionary, new_characters: Dictionary) -> void:
	server_name = new_server_name
	players.assign(new_players)
	characters.assign(new_characters)
	# When several people join at once, the roster of the others can arrive before this player is on it.
	if not _join_timer.is_stopped() and players.has(multiplayer.get_unique_id()):
		_join_timer.stop()
		SceneChanger.change_to(LOBBY_SCENE)
	roster_changed.emit()


static func _check_character(index: int) -> int:
	return clampi(index, 0, CharacterCatalog.get_count() - 1)


func _on_connected_to_server() -> void:
	_register_player.rpc_id(1, Settings.player_name, Settings.character, Updater.get_version())


func _on_join_failed(reason: String) -> void:
	_close_connection()
	join_failed.emit(reason)


func _on_peer_disconnected(peer_id: int) -> void:
	if not multiplayer.is_server() or not players.erase(peer_id):
		return
	characters.erase(peer_id)
	_sync_roster.rpc(server_name, players, characters)
	roster_changed.emit()
	player_left.emit(peer_id)
