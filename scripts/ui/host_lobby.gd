extends Control
## Lobby for host and clients, shown before the first round and between rounds.

const MODE_HINTS: Array[String] = [
	"Every kill gives you the next weapon. A kill with the last one wins.",
	"One life per round, best of five. Everybody plays the same five weapons in a different order.",
	"Knockout duels in the gulag with random pairings. Everybody else watches and throws food.",
	"Two fighters, a new weapon each round. The winner stays, the others take turns and watch until then.",
]

const NAME_COLOR: Color = Color("f4ead5")
const NOTE_COLOR: Color = Color("b8b3a6")
const IDLE_COLOR: Color = Color("4a4d50")
const READY_COLOR: Color = Color("e8743b")

## Host only: why the last weapon had to be made offline.
var _forge_problem: String = ""

@onready var _title: Label = %Title
@onready var _address: Label = %Address
@onready var _start_button: Button = %StartButton
@onready var _hint: Label = %Hint
@onready var _ai_button: Button = %AiButton
@onready var _mode_label: Label = %ModeLabel
@onready var _mode_buttons: HBoxContainer = %ModeButtons
@onready var _mode_hint: Label = %ModeHint
@onready var _shuffle_button: Button = %ShuffleButton
@onready var _switch_button: Button = %SwitchButton
@onready var _players_title: Label = %PlayersTitle
@onready var _lists: VBoxContainer = %Lists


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
	WeaponMaster.rules.changed.connect(_refresh)
	WeaponMaster.armory_changed.connect(_refresh)
	_add_mode_buttons()
	(%RulesButton as Button).pressed.connect(%MatchSettingsPanel.open)
	_shuffle_button.pressed.connect(WeaponMaster.teams.shuffle)
	_switch_button.pressed.connect(WeaponMaster.teams.switch_team)
	_ai_button.visible = multiplayer.is_server()
	_start_button.visible = multiplayer.is_server()
	_address.visible = multiplayer.is_server()
	_refresh()


func _add_mode_buttons() -> void:
	var group: ButtonGroup = ButtonGroup.new()
	for mode: int in WeaponMaster.MODE_NAMES.size():
		var button: Button = Button.new()
		button.text = WeaponMaster.MODE_NAMES[mode]
		button.toggle_mode = true
		button.button_group = group
		button.theme_type_variation = &"SegmentButton"
		button.pressed.connect(WeaponMaster.set_mode.bind(mode))
		_mode_buttons.add_child(button)


func _refresh() -> void:
	_title.text = NetworkManager.server_name
	var addresses: Array[String] = LanDiscovery.get_lan_addresses()
	_address.text = "Join by IP: %s   port %d" % [" or ".join(addresses) if not addresses.is_empty() else "no network", NetworkManager.port]
	var urls: Array[String] = GameShare.get_urls()
	if not urls.is_empty():
		_address.text += "\nGet the game: %s" % " or ".join(urls)
	_refresh_mode()
	_refresh_players()
	_start_button.disabled = not WeaponMaster.can_start_match()
	if not _forge_problem.is_empty():
		_hint.text = "The AI forge failed: %s. Made offline instead." % _forge_problem
	elif WeaponMaster.is_forging():
		_hint.text = "Forging…"
	elif not multiplayer.is_server():
		_hint.text = "Waiting for the host to start."
	elif WeaponMaster.teams.is_active and NetworkManager.players.size() > 1 and not WeaponMaster.teams.has_both_teams() and WeaponMaster.rules.get_bot_count() == 0:
		_hint.text = "Both teams need at least one player."
	elif NetworkManager.players.size() == 1:
		_hint.text = "Alone? Bots will keep you company."
	else:
		_hint.text = ""


func _refresh_mode() -> void:
	var is_host: bool = multiplayer.is_server()
	var in_teams: bool = WeaponMaster.teams.is_active
	_mode_label.text = WeaponMaster.get_mode_name()
	_mode_label.visible = not is_host
	_mode_buttons.visible = is_host
	for button: Button in _mode_buttons.get_children():
		button.set_pressed_no_signal(button.get_index() == WeaponMaster.mode)
	_mode_hint.text = "%s  %s." % [MODE_HINTS[WeaponMaster.mode], WeaponMaster.rules.describe()]
	_shuffle_button.visible = is_host and in_teams
	_switch_button.visible = in_teams


func _refresh_players() -> void:
	for row: Node in _lists.get_children():
		row.queue_free()
	_players_title.text = "Players  %d/%d" % [NetworkManager.players.size(), NetworkManager.MAX_PLAYERS]
	if not WeaponMaster.teams.is_active:
		for peer_id: int in NetworkManager.players:
			_lists.add_child(_create_player_row(peer_id, READY_COLOR))
		return
	for team: int in TeamMatch.NAMES.size():
		_lists.add_child(_create_label(TeamMatch.NAMES[team], 18, TeamMatch.COLORS[team]))
		for peer_id: int in WeaponMaster.teams.get_members(team):
			_lists.add_child(_create_player_row(peer_id, TeamMatch.COLORS[team]))


## A bar in the team's colour once the player's weapon is ready, and grey until then.
func _create_player_row(peer_id: int, color: Color) -> Control:
	var is_ready: bool = WeaponMaster.armory.has(peer_id)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var bar: ColorRect = ColorRect.new()
	bar.color = color if is_ready else IDLE_COLOR
	bar.custom_minimum_size.x = 4.0
	row.add_child(bar)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", -2)
	column.add_child(_create_label(NetworkManager.get_player_name(peer_id) + ("  (host)" if peer_id == 1 else ""), 17, NAME_COLOR))
	column.add_child(_create_label(WeaponMaster.armory[peer_id].display_name if is_ready else "no weapon yet", 14, NOTE_COLOR))
	row.add_child(column)
	return row


static func _create_label(text: String, font_size: int, color: Color) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


func _on_forging_changed() -> void:
	if WeaponMaster.is_forging():
		_forge_problem = ""
	_refresh()


func _on_forge_fell_back(reason: String) -> void:
	_forge_problem = reason
	_refresh()
