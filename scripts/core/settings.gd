extends Node
## Autoload: player preferences, saved per machine.

signal changed

const FILE_PATH: String = "user://settings.cfg"
const SECTION: String = "settings"
const SAVED: Array[String] = ["player_name", "mouse_sensitivity", "field_of_view", "volume", "fullscreen", "share_game", "character", "match_health", "friendly_fire", "destructible", "forge_endpoint", "forge_token", "forge_model"]

## Empty until the player has entered one; the main menu asks for it.
var player_name: String = ""
var mouse_sensitivity: float = 1.0
var field_of_view: float = 85.0
var volume: float = 0.8
var fullscreen: bool = false
## Whether others on the network can download the game from this computer; see GameShare.
var share_game: bool = true
## Index into CharacterCatalog.
var character: int = 0
## The rules this player last chose as a host; see MatchRules.
var match_health: float = MatchRules.DEFAULT_HEALTH
var friendly_fire: int = MatchRules.FriendlyFire.LIGHT
var destructible: bool = true
## The host's own language model. Empty means the built-in default; see LlmWeaponGenerator.
## The token is stored in plain text in this user's settings file and never sent to other players.
var forge_endpoint: String = ""
var forge_token: String = ""
var forge_model: String = ""


func _ready() -> void:
	var file: ConfigFile = ConfigFile.new()
	if file.load(FILE_PATH) == OK:
		player_name = file.get_value(SECTION, "player_name", player_name)
		mouse_sensitivity = clampf(file.get_value(SECTION, "mouse_sensitivity", mouse_sensitivity), 0.1, 3.0)
		field_of_view = clampf(file.get_value(SECTION, "field_of_view", field_of_view), 70.0, 110.0)
		volume = clampf(file.get_value(SECTION, "volume", volume), 0.0, 1.0)
		fullscreen = file.get_value(SECTION, "fullscreen", fullscreen)
		share_game = file.get_value(SECTION, "share_game", share_game)
		character = clampi(file.get_value(SECTION, "character", character), 0, CharacterCatalog.get_count() - 1)
		match_health = file.get_value(SECTION, "match_health", match_health)
		friendly_fire = file.get_value(SECTION, "friendly_fire", friendly_fire)
		destructible = file.get_value(SECTION, "destructible", destructible)
		forge_endpoint = file.get_value(SECTION, "forge_endpoint", forge_endpoint)
		forge_token = file.get_value(SECTION, "forge_token", forge_token)
		forge_model = file.get_value(SECTION, "forge_model", forge_model)
	else:
		character = randi() % CharacterCatalog.get_count()
	_apply()


func update(key: StringName, value: Variant) -> void:
	set(key, value)
	_apply()
	changed.emit()


func save() -> void:
	var file: ConfigFile = ConfigFile.new()
	for key: String in SAVED:
		file.set_value(SECTION, key, get(key))
	file.save(FILE_PATH)


func _apply() -> void:
	AudioServer.set_bus_volume_linear(0, volume)
	var is_fullscreen: bool = DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	if fullscreen != is_fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
