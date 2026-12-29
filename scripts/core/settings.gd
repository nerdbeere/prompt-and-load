extends Node
## Autoload: player preferences, saved per machine.

signal changed

const FILE_PATH: String = "user://settings.cfg"
const SECTION: String = "settings"

var mouse_sensitivity: float = 1.0
var field_of_view: float = 85.0
var volume: float = 0.8
var fullscreen: bool = false


func _ready() -> void:
	var file: ConfigFile = ConfigFile.new()
	if file.load(FILE_PATH) == OK:
		mouse_sensitivity = clampf(file.get_value(SECTION, "mouse_sensitivity", mouse_sensitivity), 0.1, 3.0)
		field_of_view = clampf(file.get_value(SECTION, "field_of_view", field_of_view), 70.0, 110.0)
		volume = clampf(file.get_value(SECTION, "volume", volume), 0.0, 1.0)
		fullscreen = file.get_value(SECTION, "fullscreen", fullscreen)
	_apply()


func update(key: StringName, value: Variant) -> void:
	set(key, value)
	_apply()
	changed.emit()


func save() -> void:
	var file: ConfigFile = ConfigFile.new()
	for key: String in ["mouse_sensitivity", "field_of_view", "volume", "fullscreen"]:
		file.set_value(SECTION, key, get(key))
	file.save(FILE_PATH)


func _apply() -> void:
	AudioServer.set_bus_volume_linear(0, volume)
	var is_fullscreen: bool = DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	if fullscreen != is_fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
