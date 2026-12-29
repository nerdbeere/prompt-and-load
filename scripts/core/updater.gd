extends Node
## Autoload "Updater": asks the website once per start whether there is a newer version. Only when
## the player says so does it download that version next to this one, check it, start it and quit.
## The new version then deletes the old file.
##
## Only an exported Windows game updates itself.

signal changed

enum State { IDLE, AVAILABLE, DOWNLOADING, CHECKING, READY, STARTING, FAILED }

const INFO_URL: String = "https://nerdbeere.github.io/prompt-and-load/release_info.json"
## Nothing is ever downloaded from anywhere else.
const DOWNLOAD_PREFIX: String = "https://github.com/nerdbeere/prompt-and-load/releases/download/"
const RELEASES_URL: String = "https://github.com/nerdbeere/prompt-and-load/releases/latest"
const FILE_NAME: String = "prompt_and_load_v%s.exe"
const CHECK_TIMEOUT: float = 8.0
const MAX_INFO_SIZE: int = 65536
const MAX_SIZE: int = 1024 * 1024 * 1024
## The disk needs room for the download, and a little more.
const SPARE_ROOM: int = 32 * 1024 * 1024
const HASH_CHUNK: int = 4 * 1024 * 1024
## Handed to the new version: the name of the file it replaces.
const REPLACES: String = "--replaces="
const CLEANUP_TRIES: int = 40
## The new version has to live this long before the old one quits.
const START_TIME: float = 2.0
const CLEANUP_INTERVAL: float = 0.5

var state: State = State.IDLE
## The newest version, such as "0.10.0", while there is one to get.
var new_version: String = ""
var size: int = 0
## Why the last attempt failed.
var problem: String = ""

var _info_url: String = INFO_URL
var _download_prefix: String = DOWNLOAD_PREFIX
var _folder: String = ""
var _url: String = ""
var _checksum: String = ""
var _request: HTTPRequest = null


func _ready() -> void:
	_folder = OS.get_executable_path().get_base_dir()
	if not OS.has_feature("windows") or OS.has_feature("editor"):
		return
	_clean_up()
	check()


static func get_version() -> String:
	return ProjectSettings.get_setting("application/config/version")


## Compares number by number, so that 0.10.0 is newer than 0.9.0.
static func is_newer(version: String, than: String) -> bool:
	var left: PackedInt32Array = _read_version(version)
	var right: PackedInt32Array = _read_version(than)
	if left.is_empty() or right.is_empty():
		return false
	for index: int in 3:
		if left[index] != right[index]:
			return left[index] > right[index]
	return false


## Empty unless it is exactly three numbers.
static func _read_version(version: String) -> PackedInt32Array:
	var found: RegExMatch = RegEx.create_from_string("^v?(\\d{1,4})\\.(\\d{1,4})\\.(\\d{1,4})$").search(version)
	if found == null:
		return []
	return [found.get_string(1).to_int(), found.get_string(2).to_int(), found.get_string(3).to_int()]


## 0 to 1.
func get_progress() -> float:
	return clampf(float(_request.get_downloaded_bytes()) / size, 0.0, 1.0) if _request != null and size > 0 else 0.0


## Quiet when it does not work: a LAN party without internet is nothing to complain about.
func check() -> void:
	var request: HTTPRequest = HTTPRequest.new()
	request.timeout = CHECK_TIMEOUT
	request.body_size_limit = MAX_INFO_SIZE
	add_child(request)
	if request.request("%s?from=%s" % [_info_url, get_version()]) == OK:
		var response: Array = await request.request_completed
		if response[0] == HTTPRequest.RESULT_SUCCESS and response[1] == 200:
			_read_info((response[3] as PackedByteArray).get_string_from_utf8())
	request.queue_free()


## Everything in it is untrusted until it has the expected form.
func _read_info(text: String) -> void:
	var json: JSON = JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return
	var info: Dictionary = json.data
	if not info.get("tag") is String or not info.get("download_url") is String or not info.get("sha256") is String or not info.get("size_bytes") is float:
		return
	var version: String = (info["tag"] as String).trim_prefix("v")
	var checksum: String = (info["sha256"] as String).to_lower()
	if not is_newer(version, get_version()) or not (info["download_url"] as String).begins_with(_download_prefix):
		return
	if RegEx.create_from_string("^[0-9a-f]{64}$").search(checksum) == null or info["size_bytes"] < 1 or info["size_bytes"] > MAX_SIZE:
		return
	new_version = version
	size = int(info["size_bytes"])
	_url = info["download_url"]
	_checksum = checksum
	_change(State.AVAILABLE)


## Downloads and checks the new version. Ends in READY or FAILED.
func download() -> void:
	if state not in [State.AVAILABLE, State.FAILED]:
		return
	var target: String = _get_target()
	if FileAccess.file_exists(target):
		_change(State.CHECKING)
		if await _has_checksum(target):
			_change(State.READY)
			return
	var partial: String = target + ".part"
	var folder: DirAccess = DirAccess.open(_folder)
	if folder == null or FileAccess.open(partial, FileAccess.WRITE) == null:
		_fail("this folder cannot be written to")
		return
	if folder.get_space_left() < size + SPARE_ROOM:
		_drop(partial)
		_fail("the disk is full")
		return
	_request = HTTPRequest.new()
	_request.use_threads = true
	_request.download_file = partial
	_request.body_size_limit = size
	_request.download_chunk_size = 262144
	add_child(_request)
	_change(State.DOWNLOADING)
	var result: int = HTTPRequest.RESULT_CANT_CONNECT
	var status: int = 0
	if _request.request(_url) == OK:
		var response: Array = await _request.request_completed
		result = response[0]
		status = response[1]
	_request.queue_free()
	_request = null
	if result != HTTPRequest.RESULT_SUCCESS or status != 200:
		_drop(partial)
		_fail("the download broke off")
		return
	_change(State.CHECKING)
	if not await _has_checksum(partial):
		_drop(partial)
		_fail("the file arrived damaged")
		return
	_drop(target)
	if DirAccess.rename_absolute(partial, target) != OK:
		_drop(partial)
		_fail("the file could not be saved")
		return
	_change(State.READY)


## Starts the new version and quits this one.
func restart() -> void:
	if state != State.READY:
		return
	_change(State.STARTING)
	var process: int = OS.create_process(_get_target(), ["--", REPLACES + OS.get_executable_path().get_file()])
	if process > 0:
		await get_tree().create_timer(START_TIME).timeout
	if process <= 0 or not OS.is_process_running(process):
		_fail("the new version did not start")
		return
	get_tree().quit()


func _get_target() -> String:
	return _folder.path_join(FILE_NAME % new_version)


## A few megabytes per frame, so the menu keeps moving.
func _has_checksum(path: String) -> bool:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() != size:
		return false
	var context: HashingContext = HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	while file.get_position() < file.get_length():
		context.update(file.get_buffer(HASH_CHUNK))
		await get_tree().process_frame
	return context.finish().hex_encode() == _checksum


## Deletes the version this one replaces, once that has quit.
func _clean_up() -> void:
	for argument: String in OS.get_cmdline_user_args():
		if not argument.begins_with(REPLACES):
			continue
		var old: String = argument.trim_prefix(REPLACES)
		if not can_replace(old, OS.get_executable_path().get_file()):
			return
		for attempt: int in CLEANUP_TRIES:
			if not FileAccess.file_exists(_folder.path_join(old)) or DirAccess.remove_absolute(_folder.path_join(old)) == OK:
				return
			await get_tree().create_timer(CLEANUP_INTERVAL).timeout


## Only this game's own files, in its own folder. A file somebody has renamed stays.
static func can_replace(old: String, own: String) -> bool:
	return old.to_lower() != own.to_lower() and RegEx.create_from_string("^prompt_and_load[A-Za-z0-9_. ()-]*\\.exe$").search(old) != null


static func _drop(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func _fail(reason: String) -> void:
	problem = reason
	_change(State.FAILED)


func _change(new_state: State) -> void:
	state = new_state
	changed.emit()
