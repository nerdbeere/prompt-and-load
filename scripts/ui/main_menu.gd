extends Control

const REVEAL_TIME: float = 0.3
const REVEAL_DELAY: float = 0.06

@onready var _home: Control = %Home
@onready var _host_page: Control = %HostPage
@onready var _settings_page: Control = %SettingsPage
@onready var _host_button: Button = %HostButton
@onready var _player_name: LineEdit = %PlayerName
@onready var _server_name: LineEdit = %ServerName
@onready var _port: SpinBox = %Port
@onready var _status: Label = %Status
@onready var _share_button: CheckButton = %ShareButton
@onready var _share_address: Label = %ShareAddress
@onready var _welcome: Control = %Welcome
@onready var _first_name: LineEdit = %FirstName
@onready var _continue_button: Button = %ContinueButton


func _ready() -> void:
	_show_player_name()
	_player_name.focus_exited.connect(_save_player_name)
	_player_name.text_submitted.connect(func(_text: String) -> void: _player_name.release_focus())
	_server_name.text = NetworkManager.server_name
	_port.value = NetworkManager.port
	_status.text = NetworkManager.notice
	NetworkManager.notice = ""
	(%Version as Label).text = "Version %s. Everybody needs the same one." % ProjectSettings.get_setting("application/config/version")
	_share_button.toggled.connect(_on_share_toggled)
	_show_sharing()
	_host_button.pressed.connect(_on_host_pressed)
	(%OpenLobbyButton as Button).pressed.connect(_open_lobby)
	_server_name.text_submitted.connect(func(_text: String) -> void: _open_lobby())
	(%JoinButton as Button).pressed.connect(_on_join_pressed)
	(%SettingsButton as Button).pressed.connect(_show_page.bind(_settings_page))
	(%QuitButton as Button).pressed.connect(get_tree().quit)
	(%HostBackButton as Button).pressed.connect(_show_page.bind(_home))
	(%SettingsBackButton as Button).pressed.connect(_show_page.bind(_home))
	_continue_button.pressed.connect(_on_first_name_entered)
	_first_name.text_submitted.connect(func(_text: String) -> void: _on_first_name_entered())
	_first_name.text_changed.connect(func(text: String) -> void: _continue_button.disabled = text.strip_edges().is_empty())
	_welcome.visible = Settings.player_name.is_empty()
	if _welcome.visible:
		_first_name.grab_focus()
	_reveal(_home)


func _on_share_toggled(is_on: bool) -> void:
	_status.text = "" if GameShare.set_running(is_on) else "The game could not be shared. Is something else using the ports from %d on?" % GameShare.FIRST_PORT
	_show_sharing()


func _show_sharing() -> void:
	_share_button.set_pressed_no_signal(GameShare.is_running())
	_share_address.visible = GameShare.is_running()
	var urls: Array[String] = GameShare.get_urls()
	_share_address.text = "Others open this in a browser:\n%s" % "\n".join(urls) if not urls.is_empty() else "This computer is in no network."


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not _home.visible:
		_show_page(_home)
		get_viewport().set_input_as_handled()


func _show_page(page: Control) -> void:
	for other: Control in [_home, _host_page, _settings_page]:
		other.visible = other == page
	_status.text = ""
	_reveal(page)


## The entries appear one after the other.
func _reveal(page: Control) -> void:
	var tween: Tween = create_tween().set_parallel()
	for index: int in page.get_child_count():
		var entry: Control = page.get_child(index)
		entry.modulate.a = 0.0
		tween.tween_property(entry, "modulate:a", 1.0, REVEAL_TIME).set_delay(index * REVEAL_DELAY)


## Only on the first start, or when the saved name got lost.
func _on_first_name_entered() -> void:
	_player_name.text = _first_name.text
	_save_player_name()
	if not Settings.player_name.is_empty():
		_welcome.hide()


func _on_host_pressed() -> void:
	_save_player_name()
	_show_page(_host_page)
	_server_name.grab_focus()


func _open_lobby() -> void:
	var error: Error = NetworkManager.host_game(_server_name.text, int(_port.value))
	if error != OK:
		_status.text = "Could not host on UDP port %d. Is another game using it?" % int(_port.value)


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
