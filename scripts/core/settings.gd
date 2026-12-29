extends Node
## Autoload: player preferences, saved per machine.

signal changed

const FILE_PATH: String = "user://settings.cfg"
const SECTION: String = "settings"
const SAVED: Array[String] = ["player_name", "mouse_sensitivity", "field_of_view", "volume", "full_screen", "character", "match_health", "friendly_fire", "destructible", "duel_wins", "bot_fill", "bot_skill", "grenade_count", "forge_endpoint", "forge_token", "forge_model"]

## Empty until the player has entered one; the main menu asks for it.
var player_name: String = ""
var mouse_sensitivity: float = 1.0
var field_of_view: float = 85.0
var volume: float = 0.8
var full_screen: bool = true
## Index into CharacterCatalog.
var character: int = 0
## The rules this player last chose as a host; see MatchRules.
var match_health: float = MatchRules.DEFAULT_HEALTH
var friendly_fire: int = MatchRules.FriendlyFire.LIGHT
var destructible: bool = true
var duel_wins: int = MatchRules.DEFAULT_DUEL_WINS
var bot_fill: int = 0
var bot_skill: int = BotBrain.Skill.NORMAL
var grenade_count: int = MatchRules.DEFAULT_GRENADES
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
		full_screen = file.get_value(SECTION, "full_screen", full_screen)
		character = clampi(file.get_value(SECTION, "character", character), 0, CharacterCatalog.get_count() - 1)
		match_health = file.get_value(SECTION, "match_health", match_health)
		friendly_fire = file.get_value(SECTION, "friendly_fire", friendly_fire)
		destructible = file.get_value(SECTION, "destructible", destructible)
		duel_wins = file.get_value(SECTION, "duel_wins", duel_wins)
		bot_fill = file.get_value(SECTION, "bot_fill", bot_fill)
		bot_skill = file.get_value(SECTION, "bot_skill", bot_skill)
		grenade_count = file.get_value(SECTION, "grenade_count", grenade_count)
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
	var is_full_screen: bool = DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	if full_screen != is_full_screen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if full_screen else DisplayServer.WINDOW_MODE_WINDOWED)
