extends VBoxContainer
## Shared by the main menu and the in-match menu.

@onready var _sensitivity: HSlider = %Sensitivity
@onready var _sensitivity_value: Label = %SensitivityValue
@onready var _field_of_view: HSlider = %FieldOfView
@onready var _field_of_view_value: Label = %FieldOfViewValue
@onready var _volume: HSlider = %Volume
@onready var _volume_value: Label = %VolumeValue
@onready var _fullscreen: CheckButton = %Fullscreen
@onready var _share_game: CheckButton = %ShareGame


func _ready() -> void:
	_sensitivity.value = Settings.mouse_sensitivity
	_field_of_view.value = Settings.field_of_view
	_volume.value = Settings.volume
	_fullscreen.button_pressed = Settings.fullscreen
	_share_game.button_pressed = Settings.share_game
	_refresh()
	_sensitivity.value_changed.connect(func(value: float) -> void: Settings.update(&"mouse_sensitivity", value))
	_field_of_view.value_changed.connect(func(value: float) -> void: Settings.update(&"field_of_view", value))
	_volume.value_changed.connect(func(value: float) -> void: Settings.update(&"volume", value))
	_fullscreen.toggled.connect(func(value: bool) -> void: Settings.update(&"fullscreen", value))
	_share_game.toggled.connect(func(value: bool) -> void: Settings.update(&"share_game", value))
	Settings.changed.connect(_refresh)


func _exit_tree() -> void:
	Settings.save()


func _refresh() -> void:
	_sensitivity_value.text = "%.2f" % Settings.mouse_sensitivity
	_field_of_view_value.text = "%d°" % roundi(Settings.field_of_view)
	_volume_value.text = "%d%%" % roundi(Settings.volume * 100.0)
