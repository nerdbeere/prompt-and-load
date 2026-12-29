extends Control

@onready var _player_name: LineEdit = %PlayerName
@onready var _server_name: LineEdit = %ServerName
@onready var _port: SpinBox = %Port
@onready var _status: Label = %Status


func _ready() -> void:
	_player_name.text = NetworkManager.local_player_name
	_server_name.placeholder_text = "%s's game" % NetworkManager.local_player_name
	_server_name.text = NetworkManager.server_name
	_port.value = NetworkManager.port
	_status.text = NetworkManager.notice
	NetworkManager.notice = ""
	(%HostButton as Button).pressed.connect(_on_host_pressed)
	(%JoinButton as Button).pressed.connect(_on_join_pressed)
	(%QuitButton as Button).pressed.connect(get_tree().quit)
	(%SettingsButton as Button).toggled.connect(_on_settings_toggled)
	(%HostButton as Button).grab_focus()


func _on_host_pressed() -> void:
	_save_player_name()
	var error: Error = NetworkManager.host_game(_server_name.text, int(_port.value))
	if error != OK:
		_status.text = "Could not host on UDP port %d. Is another game using it?" % int(_port.value)


## The settings take the form's place, so the column always fits the window.
func _on_settings_toggled(is_open: bool) -> void:
	(%SettingsPanel as Control).visible = is_open
	(%Form as Control).visible = not is_open


func _on_join_pressed() -> void:
	_save_player_name()
	SceneChanger.change_to("res://scenes/menus/lan_browser.tscn")


func _save_player_name() -> void:
	NetworkManager.local_player_name = NetworkManager.clean_name(_player_name.text, "Player")
