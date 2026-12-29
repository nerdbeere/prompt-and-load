class_name LanDiscovery
extends Node
## Zero-config LAN server discovery over UDP broadcast.

signal servers_changed

const DISCOVERY_PORT: int = 7778
const BROADCAST_INTERVAL: float = 1.0
const SERVER_TIMEOUT: float = 3.5
const MAX_PACKET_SIZE: int = 512
const MAX_SERVERS: int = 64
const MAX_TEXT_LENGTH: int = 32


class ServerInfo:
	var address: String
	var port: int
	var server_name: String
	var player_count: int
	var max_players: int
	var mode: String
	## Empty for games from before 0.10.0, which did not tell.
	var version: String
	var last_seen: float


## Keyed by "address:port".
var servers: Dictionary[String, ServerInfo] = {}

var _broadcaster: PacketPeerUDP = null
var _listener: PacketPeerUDP = null
var _describe_server: Callable
var _broadcast_in: float = 0.0
var _send_failure_reported: bool = false


## `describe_server` returns the packet fields and is asked again for every broadcast.
func start_broadcasting(describe_server: Callable) -> void:
	_describe_server = describe_server
	_broadcaster = PacketPeerUDP.new()
	_broadcaster.set_broadcast_enabled(true)
	_broadcast_in = 0.0
	_send_failure_reported = false


func stop_broadcasting() -> void:
	if _broadcaster != null:
		_broadcaster.close()
		_broadcaster = null


## Fails when another program, or a second game on this machine, holds the port.
func start_listening() -> Error:
	stop_listening()
	var listener: PacketPeerUDP = PacketPeerUDP.new()
	var error: Error = listener.bind(DISCOVERY_PORT, "0.0.0.0")
	if error == OK:
		_listener = listener
	return error


func stop_listening() -> void:
	if _listener != null:
		_listener.close()
		_listener = null
	servers.clear()


func _process(delta: float) -> void:
	if _broadcaster != null:
		_broadcast_in -= delta
		if _broadcast_in <= 0.0:
			_broadcast_in = BROADCAST_INTERVAL
			_broadcast()
	if _listener != null:
		_receive()


func _broadcast() -> void:
	var packet: PackedByteArray = JSON.stringify(_describe_server.call()).to_utf8_buffer()
	var delivered: bool = false
	for address: String in _broadcast_addresses():
		_broadcaster.set_dest_address(address, DISCOVERY_PORT)
		if _broadcaster.put_packet(packet) == OK:
			delivered = true
	if not delivered and not _send_failure_reported:
		_send_failure_reported = true
		push_warning("LAN discovery could not broadcast; players can still join by IP address.")


## 255.255.255.255 leaves through one adapter only, which on Windows may be a virtual one,
## so the /24 broadcast address of every LAN adapter is used too.
func _broadcast_addresses() -> Array[String]:
	var addresses: Array[String] = ["255.255.255.255"]
	for local_address: String in get_lan_addresses():
		addresses.append(local_address.get_slice(".", 0) + "." + local_address.get_slice(".", 1) + "." + local_address.get_slice(".", 2) + ".255")
	return addresses


func _receive() -> void:
	var now: float = Time.get_ticks_msec() / 1000.0
	var changed: bool = false
	while _listener.get_available_packet_count() > 0:
		var packet: PackedByteArray = _listener.get_packet()
		var info: ServerInfo = parse_packet(packet)
		if info == null:
			continue
		info.address = _listener.get_packet_ip()
		info.last_seen = now
		var key: String = "%s:%d" % [info.address, info.port]
		if not servers.has(key) and servers.size() >= MAX_SERVERS:
			continue
		servers[key] = info
		changed = true
	for key: String in servers.keys():
		if now - servers[key].last_seen > SERVER_TIMEOUT:
			servers.erase(key)
			changed = true
	if changed:
		servers_changed.emit()


## Anyone on the LAN can send to this port, so every field is checked. Returns null for foreign data.
static func parse_packet(packet: PackedByteArray) -> ServerInfo:
	if packet.is_empty() or packet.size() > MAX_PACKET_SIZE:
		return null
	var json: JSON = JSON.new()
	if json.parse(packet.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return null
	var data: Dictionary = json.data
	for key: String in ["server_name", "mode"]:
		if not data.get(key) is String:
			return null
	for key: String in ["port", "player_count", "max_players"]:
		if not data.get(key) is float:
			return null
	var info: ServerInfo = ServerInfo.new()
	info.port = int(data["port"])
	if info.port < 1 or info.port > 65535:
		return null
	info.server_name = (data["server_name"] as String).strip_escapes().left(MAX_TEXT_LENGTH)
	info.mode = (data["mode"] as String).strip_escapes().left(MAX_TEXT_LENGTH)
	info.version = (data["version"] as String).strip_escapes().left(MAX_TEXT_LENGTH) if data.get("version") is String else ""
	info.player_count = int(data["player_count"])
	info.max_players = int(data["max_players"])
	return info


static func get_lan_addresses() -> Array[String]:
	var addresses: Array[String] = []
	for address: String in IP.get_local_addresses():
		if address.count(".") == 3 and not address.begins_with("127.") and not address.begins_with("169.254."):
			addresses.append(address)
	return addresses
