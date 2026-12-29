extends Control

@onready var _player_name: LineEdit = %PlayerName
@onready var _server_name: LineEdit = %ServerName
@onready var _port: SpinBox = %Port
@onready var _status: Label = %Status
@onready var _welcome: Control = %Welcome
@onready var _first_name: LineEdit = %FirstName
@onready var _continue_button: Button = %ContinueButton


func _ready() -> void:
	_show_player_name()
	_player_name.focus_exited.connect(_save_player_name)
	_server_name.text = NetworkManager.server_name
	_port.value = NetworkManager.port
	_status.text = NetworkManager.notice
	NetworkManager.notice = ""
	(%HostButton as Button).pressed.connect(_on_host_pressed)
	(%JoinButton as Button).pressed.connect(_on_join_pressed)
	(%QuitButton as Button).pressed.connect(get_tree().quit)
	(%SettingsButton as Button).toggled.connect(_on_settings_toggled)
	_continue_button.pressed.connect(_on_first_name_entered)
	_first_name.text_submitted.connect(func(_text: String) -> void: _on_first_name_entered())
	_first_name.text_changed.connect(func(text: String) -> void: _continue_button.disabled = text.strip_edges().is_empty())
	_welcome.visible = Settings.player_name.is_empty()
	if _welcome.visible:
		_first_name.grab_focus()
	else:
		(%HostButton as Button).grab_focus()


## Only on the first start, or when the saved name got lost.
func _on_first_name_entered() -> void:
	_player_name.text = _first_name.text
	_save_player_name()
	if Settings.player_name.is_empty():
		return
	_welcome.hide()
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
	# An emptied field keeps the old name.
	var player_name: String = NetworkManager.clean_name(_player_name.text, Settings.player_name)
	if player_name != Settings.player_name:
		Settings.update(&"player_name", player_name)
		Settings.save()
	_show_player_name()


func _show_player_name() -> void:
	_player_name.text = Settings.player_name
	_server_name.placeholder_text = "%s's game" % Settings.player_name
