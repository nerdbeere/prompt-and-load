extends Control

@onready var _server_list: VBoxContainer = %ServerList
@onready var _empty_label: Label = %EmptyLabel
@onready var _address: LineEdit = %Address
@onready var _port: SpinBox = %Port
@onready var _connect_button: Button = %ConnectButton
@onready var _status: Label = %Status

## Keyed like LanDiscovery.servers. Buttons are updated in place, so a refresh never eats a click.
var _buttons: Dictionary[String, Button] = {}


func _ready() -> void:
	_port.value = NetworkManager.DEFAULT_PORT
	_connect_button.pressed.connect(_on_connect_pressed)
	_address.text_submitted.connect(func(_text: String) -> void: _on_connect_pressed())
	(%BackButton as Button).pressed.connect(_on_back_pressed)
	NetworkManager.join_failed.connect(_on_join_failed)
	NetworkManager.discovery.servers_changed.connect(_refresh)
	if NetworkManager.discovery.start_listening() != OK:
		_empty_label.text = "UDP port %d is in use, so games cannot be found automatically.\nJoin by IP address below." % LanDiscovery.DISCOVERY_PORT


func _exit_tree() -> void:
	NetworkManager.discovery.stop_listening()


func _refresh() -> void:
	var servers: Dictionary[String, LanDiscovery.ServerInfo] = NetworkManager.discovery.servers
	for key: String in _buttons.keys():
		if not servers.has(key):
			_buttons[key].queue_free()
			_buttons.erase(key)
	for key: String in servers:
		var info: LanDiscovery.ServerInfo = servers[key]
		if not _buttons.has(key):
			var button: Button = Button.new()
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.theme_type_variation = &"NavButton"
			button.add_theme_font_size_override("font_size", 18)
			button.pressed.connect(_join.bind(info.address, info.port))
			_server_list.add_child(button)
			_buttons[key] = button
		_buttons[key].text = "%s\n%s,  %d of %d players,  %s" % [info.server_name, info.mode, info.player_count, info.max_players, info.address]
		var is_same: bool = info.version == Updater.get_version()
		if not is_same:
			_buttons[key].text = "%s\n%s, you have %s" % [info.server_name, "Version %s" % info.version if not info.version.is_empty() else "An older version", Updater.get_version()]
		_buttons[key].disabled = info.player_count >= info.max_players or not is_same
	_empty_label.visible = servers.is_empty()


func _on_connect_pressed() -> void:
	var address: String = _address.text.strip_edges()
	if address.is_empty():
		_status.text = "Enter the host's IP address."
		return
	_join(address, int(_port.value))


func _join(address: String, port: int) -> void:
	if _connect_button.disabled:
		return
	if NetworkManager.join_game(address, port) != OK:
		_status.text = "Could not connect to %s." % address
		return
	_connect_button.disabled = true
	_status.text = "Connecting to %s…" % address


func _on_join_failed(reason: String) -> void:
	_connect_button.disabled = false
	_status.text = reason


func _on_back_pressed() -> void:
	NetworkManager.cancel_join()
	SceneChanger.change_to(NetworkManager.MAIN_MENU_SCENE)
