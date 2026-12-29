extends Control
## Lobby for host and clients, shown before the first round and between rounds.

const MODE_HINTS: Array[String] = [
	"Every kill gives you the next weapon. A kill with the last one wins.",
	"One life per round, best of five. Everybody plays the same five weapons in a different order.",
	"Knockout duels in the pit with random pairings. Everybody else watches and throws food.",
]

## Host only: why the last weapon had to be made offline.
var _forge_problem: String = ""

@onready var _title: Label = %Title
@onready var _address: Label = %Address
@onready var _start_button: Button = %StartButton
@onready var _hint: Label = %Hint
@onready var _ai_button: Button = %AiButton
@onready var _mode_label: Label = %ModeLabel
@onready var _mode_option: OptionButton = %ModeOption
@onready var _mode_hint: Label = %ModeHint
@onready var _auto_shuffle: CheckButton = %AutoShuffle
@onready var _shuffle_button: Button = %ShuffleButton
@onready var _switch_button: Button = %SwitchButton
## Heading and names for each team; Weapon Master only uses the first list.
@onready var _team_titles: Array[Label] = [%FirstTeam, %SecondTeam]
@onready var _team_lists: Array[Label] = [%PlayerList, %SecondList]


func _ready() -> void:
	NetworkManager.roster_changed.connect(_refresh)
	WeaponMaster.forging_changed.connect(_on_forging_changed)
	WeaponMaster.generator.fell_back.connect(_on_forge_fell_back)
	_start_button.pressed.connect(WeaponMaster.start_match)
	(%LeaveButton as Button).pressed.connect(NetworkManager.leave_game)
	_ai_button.pressed.connect(%ForgePanel.open)
	%PromptArmory.ideas_requested.connect(%IdeasPanel.open)
	%IdeasPanel.prompt_chosen.connect(%PromptArmory.set_prompt)
	WeaponMaster.teams.changed.connect(_refresh)
	WeaponMaster.mode_changed.connect(_refresh)
	for mode_name: String in WeaponMaster.MODE_NAMES:
		_mode_option.add_item(mode_name)
	_mode_option.item_selected.connect(WeaponMaster.set_mode)
	_auto_shuffle.toggled.connect(WeaponMaster.teams.set_shuffle_after_match)
	_shuffle_button.pressed.connect(WeaponMaster.teams.shuffle)
	_switch_button.pressed.connect(WeaponMaster.teams.switch_team)
	_ai_button.visible = multiplayer.is_server()
	_start_button.visible = multiplayer.is_server()
	_address.visible = multiplayer.is_server()
	_refresh()


func _refresh() -> void:
	_title.text = NetworkManager.server_name
	var addresses: Array[String] = LanDiscovery.get_lan_addresses()
	_address.text = "Join by IP: %s   port %d" % [" or ".join(addresses) if not addresses.is_empty() else "no network", NetworkManager.port]
	_refresh_mode()
	_refresh_players()
	_start_button.disabled = not WeaponMaster.can_start_match()
	if not _forge_problem.is_empty():
		_hint.text = "The AI forge failed: %s. Made offline instead." % _forge_problem
	elif WeaponMaster.is_forging():
		_hint.text = "Forging…"
	elif not multiplayer.is_server():
		_hint.text = "Waiting for the host to start."
	elif WeaponMaster.teams.is_active and NetworkManager.players.size() > 1 and not WeaponMaster.teams.has_both_teams():
		_hint.text = "Both teams need at least one player."
	elif NetworkManager.players.size() == 1:
		_hint.text = "Starting alone puts practice targets in the arena."
	else:
		_hint.text = ""


func _refresh_mode() -> void:
	var is_host: bool = multiplayer.is_server()
	var in_teams: bool = WeaponMaster.teams.is_active
	_mode_label.text = WeaponMaster.get_mode_name()
	_mode_label.visible = not is_host
	_mode_option.visible = is_host
	_mode_option.select(WeaponMaster.mode)
	_mode_hint.text = MODE_HINTS[WeaponMaster.mode]
	_auto_shuffle.visible = is_host and in_teams
	_auto_shuffle.set_pressed_no_signal(WeaponMaster.teams.shuffle_after_match)
	_shuffle_button.visible = is_host and in_teams
	_switch_button.visible = in_teams


func _refresh_players() -> void:
	var in_teams: bool = WeaponMaster.teams.is_active
	for team: int in _team_lists.size():
		var members: Array[int] = []
		if in_teams:
			members = WeaponMaster.teams.get_members(team)
		elif team == 0:
			members = NetworkManager.players.keys()
		var lines: Array[String] = []
		for peer_id: int in members:
			lines.append(NetworkManager.get_player_name(peer_id) + ("  (host)" if peer_id == 1 else ""))
		_team_lists[team].text = "\n".join(lines)
		_team_lists[team].visible = not members.is_empty()
		_team_titles[team].text = TeamMatch.NAMES[team]
		_team_titles[team].add_theme_color_override("font_color", TeamMatch.COLORS[team])
		_team_titles[team].visible = in_teams


func _on_forging_changed() -> void:
	if WeaponMaster.is_forging():
		_forge_problem = ""
	_refresh()


func _on_forge_fell_back(reason: String) -> void:
	_forge_problem = reason
	_refresh()
