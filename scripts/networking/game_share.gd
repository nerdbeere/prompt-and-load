extends Node
## Autoload "GameShare": a tiny web server for the local network, so nobody has to pass the game
## around on a USB stick. It serves a download page and the game's own .exe, and nothing else: no
## request ever turns into a file path, and only private addresses get an answer.
## Off until the player switches it on in the main menu, every time the game starts.
## It runs in a thread of its own, so a download never costs the game a frame.

## What the download is called, with the version.
const FILE_NAME: String = "prompt_and_load_v%s.exe"
## When running from the editor there is no .exe, so the last build is shared instead.
const EDITOR_FILE: String = "res://build/prompt_and_load.exe"
const FIRST_PORT: int = 8080
## Several games on one computer each take the next one.
const PORT_COUNT: int = 10
const MAX_CLIENTS: int = 12
const MAX_REQUEST_SIZE: int = 8192
const CHUNK_SIZE: int = 262144
## Milliseconds without any progress before a connection is dropped.
const PATIENCE: int = 15000
## Bytes per second for all downloads together during a match, so that they cannot cause lag.
const MATCH_SPEED: float = 3000000.0
const IDLE_SLEEP: int = 20000
const BUSY_SLEEP: int = 1000
const PAGE: String = """<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Prompt &amp; Load</title>
<style>
body{margin:0;min-height:100vh;display:grid;place-items:center;background:#1b1c1d;color:#f4ead5;font:18px/1.6 system-ui,sans-serif}
main{width:min(560px,100%% - 48px);padding:40px 0}h1{margin:0;font-size:44px;line-height:1.1}h1 span{color:#d9652f}
a{display:inline-block;margin:28px 0 8px;padding:14px 28px;border-radius:4px;background:#d9652f;color:#17100c;font-weight:700;text-decoration:none}a:hover{background:#ea7a43}
small,li{color:#b8b3a6}ol{margin:28px 0 0;padding-left:22px}li b{color:#f4ead5}
</style></head><body><main>
<h1>Prompt <span>&amp;</span> Load</h1>
<p>Describe a gun. Then survive everyone else's.</p>
<a href="/%s" download>Download for Windows</a><br><small>%s, %.0f MB, straight from a computer on this network</small>
<ol><li>Start the file. There is nothing to install.</li><li>If Windows warns you, choose <b>More info</b>, then <b>Run anyway</b>.</li><li>Allow access to <b>private networks</b>, then choose <b>Find a game</b>.</li></ol>
</main></body></html>"""


class Client:
	var stream: StreamPeerTCP
	var request: PackedByteArray = []
	## What has to go out next, and how much of it already has.
	var outgoing: PackedByteArray = []
	var sent: int = 0
	## The rest of the answer, when it is the game.
	var file: FileAccess = null
	var has_answer: bool = false
	var last_progress: int = 0


var _port: int = 0
var _file_path: String = ""
var _file_name: String = ""
var _page: PackedByteArray = []
var _server: TCPServer = null
var _thread: Thread = null
# Written by the main thread, read by the server's.
var _is_stopping: bool = false
var _is_match_running: bool = false


func _ready() -> void:
	WeaponMaster.phase_changed.connect(func() -> void: _is_match_running = WeaponMaster.phase != WeaponMaster.Phase.LOBBY)


func _exit_tree() -> void:
	_stop()


## What others type into their browser, one address per network this computer is in.
func get_urls() -> Array[String]:
	var urls: Array[String] = []
	if _server != null:
		for address: String in LanDiscovery.get_lan_addresses():
			if is_private(address):
				urls.append("http://%s:%d" % [address, _port])
	return urls


## The address ranges routers hand out at home, and this computer itself.
static func is_private(address: String) -> bool:
	var parts: PackedStringArray = address.split(".")
	if parts.size() != 4 or not address.is_valid_ip_address():
		return false
	var first: int = parts[0].to_int()
	var second: int = parts[1].to_int()
	return first == 10 or first == 127 or (first == 192 and second == 168) or (first == 172 and second >= 16 and second <= 31) or (first == 169 and second == 254)


func is_running() -> bool:
	return _server != null


## Returns whether it worked. Fails without a file to share or a free port.
func set_running(should_run: bool) -> bool:
	if should_run and _server == null:
		_start()
	elif not should_run and _server != null:
		_stop()
	return is_running() == should_run


func _start() -> void:
	_file_path = OS.get_executable_path() if OS.has_feature("windows") and not OS.has_feature("editor") else ProjectSettings.globalize_path(EDITOR_FILE)
	var file: FileAccess = FileAccess.open(_file_path, FileAccess.READ)
	if file == null:
		return
	var version: String = "Last build" if OS.has_feature("editor") else "Version %s" % ProjectSettings.get_setting("application/config/version")
	_file_name = EDITOR_FILE.get_file() if OS.has_feature("editor") else FILE_NAME % ProjectSettings.get_setting("application/config/version")
	_page = (PAGE % [_file_name, version, file.get_length() / 1048576.0]).to_utf8_buffer()
	var server: TCPServer = TCPServer.new()
	for offset: int in PORT_COUNT:
		if server.listen(FIRST_PORT + offset, "0.0.0.0") == OK:
			_port = FIRST_PORT + offset
			_server = server
			_is_stopping = false
			_thread = Thread.new()
			_thread.start(_serve)
			return
	push_warning("Could not share the game: ports %d to %d are taken." % [FIRST_PORT, FIRST_PORT + PORT_COUNT - 1])


func _stop() -> void:
	if _thread == null:
		return
	_is_stopping = true
	_thread.wait_to_finish()
	_thread = null
	_server.stop()
	_server = null


#region The server's thread

func _serve() -> void:
	var clients: Array[Client] = []
	var allowance: float = 0.0
	var before: int = Time.get_ticks_usec()
	while not _is_stopping:
		var now: int = Time.get_ticks_usec()
		allowance = minf(allowance + MATCH_SPEED * (now - before) / 1000000.0, CHUNK_SIZE)
		before = now
		_accept(clients)
		# Everybody gets the same share, or one download would starve the others.
		var limit: int = int(allowance / maxi(clients.size(), 1)) if _is_match_running else CHUNK_SIZE
		var moved: int = 0
		for index: int in range(clients.size() - 1, -1, -1):
			var client: Client = clients[index]
			var amount: int = _step(client, limit)
			if amount > 0:
				moved += amount
				allowance = maxf(allowance - amount, 0.0)
				client.last_progress = Time.get_ticks_msec()
			# A download that has to wait for its turn during a match is not stuck.
			elif amount == 0 and limit > 0 and Time.get_ticks_msec() - client.last_progress > PATIENCE:
				amount = -1
			if amount < 0:
				client.stream.disconnect_from_host()
				clients.remove_at(index)
		if moved == 0 or _is_match_running:
			OS.delay_usec(IDLE_SLEEP if clients.is_empty() else BUSY_SLEEP)
	for client: Client in clients:
		client.stream.disconnect_from_host()


func _accept(clients: Array[Client]) -> void:
	while _server.is_connection_available():
		var stream: StreamPeerTCP = _server.take_connection()
		if clients.size() >= MAX_CLIENTS or not is_private(stream.get_connected_host()):
			stream.disconnect_from_host()
			continue
		var client: Client = Client.new()
		client.stream = stream
		client.last_progress = Time.get_ticks_msec()
		clients.append(client)


## Returns the number of bytes moved, or -1 when the connection is over.
func _step(client: Client, limit: int) -> int:
	client.stream.poll()
	if client.stream.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return -1
	if not client.has_answer:
		return _read_request(client)
	if client.sent >= client.outgoing.size():
		if client.file == null or client.file.get_position() >= client.file.get_length():
			# All of it is on its way. The browser hangs up once it has arrived.
			return 0
		client.outgoing = client.file.get_buffer(CHUNK_SIZE)
		client.sent = 0
	if limit <= 0:
		return 0
	var result: Array = client.stream.put_partial_data(client.outgoing.slice(client.sent, client.sent + limit))
	if result[0] != OK:
		return -1
	client.sent += result[1]
	return result[1]


func _read_request(client: Client) -> int:
	var available: int = client.stream.get_available_bytes()
	if available <= 0:
		return 0
	var result: Array = client.stream.get_partial_data(mini(available, MAX_REQUEST_SIZE))
	if result[0] != OK:
		return -1
	client.request.append_array(result[1])
	if client.request.size() > MAX_REQUEST_SIZE:
		return -1
	var text: String = client.request.get_string_from_ascii()
	if text.contains("\r\n\r\n"):
		_answer(client, text.get_slice("\r\n", 0).split(" "))
	return result[1].size()


func _answer(client: Client, request: PackedStringArray) -> void:
	client.has_answer = true
	var method: String = request[0]
	var path: String = request[1].get_slice("?", 0) if request.size() > 1 else ""
	if method not in ["GET", "HEAD"]:
		client.outgoing = _create_header("405 Method Not Allowed", "text/plain", 0)
	elif path == "/":
		client.outgoing = _create_header("200 OK", "text/html; charset=utf-8", _page.size())
		if method == "GET":
			client.outgoing.append_array(_page)
	elif path == "/" + _file_name:
		var file: FileAccess = FileAccess.open(_file_path, FileAccess.READ)
		if file == null:
			client.outgoing = _create_header("503 Service Unavailable", "text/plain", 0)
			return
		client.outgoing = _create_header("200 OK", "application/octet-stream", file.get_length(), "Content-Disposition: attachment; filename=\"%s\"\r\n" % _file_name)
		if method == "GET":
			client.file = file
	else:
		client.outgoing = _create_header("404 Not Found", "text/plain", 0)


static func _create_header(status: String, type: String, length: int, extra: String = "") -> PackedByteArray:
	return ("HTTP/1.1 %s\r\nContent-Type: %s\r\nContent-Length: %d\r\n%sCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\n" % [status, type, length, extra]).to_ascii_buffer()

#endregion
