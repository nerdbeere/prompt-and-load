extends Control
## Lobby for host and clients, shown before the first round and between rounds.

## Host only: why the last weapon had to be made offline.
var _forge_problem: String = ""

@onready var _title: Label = %Title
@onready var _address: Label = %Address
@onready var _player_list: Label = %PlayerList
@onready var _start_button: Button = %StartButton
@onready var _hint: Label = %Hint


func _ready() -> void:
	NetworkManager.roster_changed.connect(_refresh)
	WeaponMaster.forging_changed.connect(_on_forging_changed)
	WeaponMaster.generator.fell_back.connect(_on_forge_fell_back)
	_start_button.pressed.connect(WeaponMaster.start_match)
	(%LeaveButton as Button).pressed.connect(NetworkManager.leave_game)
	_start_button.visible = multiplayer.is_server()
	_address.visible = multiplayer.is_server()
	_refresh()
	WeaponMaster.preload_models()


func _refresh() -> void:
	_title.text = NetworkManager.server_name
	var addresses: Array[String] = LanDiscovery.get_lan_addresses()
	_address.text = "Join by IP: %s   port %d" % [" or ".join(addresses) if not addresses.is_empty() else "no network", NetworkManager.port]
	var lines: Array[String] = []
	for peer_id: int in NetworkManager.players:
		var suffix: String = "  (host)" if peer_id == 1 else ""
		lines.append(NetworkManager.players[peer_id] + suffix)
	_player_list.text = "\n".join(lines)
	_start_button.disabled = WeaponMaster.is_forging()
	if not _forge_problem.is_empty():
		_hint.text = "The AI forge failed: %s. Made offline instead." % _forge_problem
	elif WeaponMaster.is_forging():
		_hint.text = "Forging…"
	elif not multiplayer.is_server():
		_hint.text = "Waiting for the host to start."
	elif NetworkManager.players.size() == 1:
		_hint.text = "Starting alone puts practice targets in the arena."
	else:
		_hint.text = ""


func _on_forging_changed() -> void:
	if WeaponMaster.is_forging():
		_forge_problem = ""
	_refresh()


func _on_forge_fell_back(reason: String) -> void:
	_forge_problem = reason
	_refresh()
