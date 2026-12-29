class_name StatsTable
extends PanelContainer
## Everybody's numbers in this match, while Tab is held and once the match is over.
## All rows exist from the start, so opening the table costs nothing in a fight.

const HEADINGS: Array[String] = ["", "Kills", "Deaths", "Headshots", "Damage", "Ping"]
const NAME_WIDTH: float = 230.0
const COLUMN_WIDTH: float = 96.0
## Players and the practice targets of a host who plays alone.
const ROWS: int = 16
const TEXT_COLOR: Color = Color("f4ead5")
const NOTE_COLOR: Color = Color("b8b3a6")
const OWN_COLOR: Color = Color("ffb27a")

var _rows: Array[Array] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var grid: GridContainer = GridContainer.new()
	grid.columns = HEADINGS.size()
	grid.add_theme_constant_override("v_separation", 6)
	add_child(grid)
	for index: int in HEADINGS.size():
		_add_cell(grid, index, 15, NOTE_COLOR).text = HEADINGS[index]
	for row: int in ROWS:
		var cells: Array[Label] = []
		for index: int in HEADINGS.size():
			cells.append(_add_cell(grid, index, 19, TEXT_COLOR))
		_rows.append(cells)
	visibility_changed.connect(_refresh)
	WeaponMaster.stats.changed.connect(_refresh)
	WeaponMaster.tier_changed.connect(func(_peer_id: int, _tier: int, _previous: int) -> void: _refresh())


func _refresh() -> void:
	if not is_visible_in_tree():
		return
	var ranking: Array[int] = WeaponMaster.stats.get_ranking()
	for index: int in ROWS:
		var is_used: bool = index < ranking.size()
		for cell: Label in _rows[index]:
			cell.visible = is_used
		if is_used:
			_fill(_rows[index], ranking[index])


func _fill(cells: Array, peer_id: int) -> void:
	var entry: MatchStats.Entry = WeaponMaster.stats.entries[peer_id]
	var text: String = NetworkManager.get_player_name(peer_id)
	if WeaponMaster.mode == WeaponMaster.Mode.WEAPON_MASTER and WeaponMaster.player_tiers.has(peer_id):
		text += "   weapon %d" % (WeaponMaster.player_tiers[peer_id] + 1)
	var ping: String = "host" if peer_id == 1 else "%d ms" % entry.ping if peer_id > 0 else ""
	var texts: Array[String] = [text, str(entry.kills), str(entry.deaths), str(entry.headshots), str(roundi(entry.damage)), ping]
	var color: Color = OWN_COLOR if peer_id == multiplayer.get_unique_id() else TEXT_COLOR
	var team: int = WeaponMaster.teams.get_team(peer_id)
	for index: int in texts.size():
		cells[index].text = texts[index]
		cells[index].add_theme_color_override("font_color", color)
	if WeaponMaster.teams.is_active and team != TeamMatch.NO_TEAM:
		cells[0].add_theme_color_override("font_color", TeamMatch.COLORS[team])


func _add_cell(parent: Node, column: int, font_size: int, color: Color) -> Label:
	var cell: Label = Label.new()
	cell.custom_minimum_size.x = NAME_WIDTH if column == 0 else COLUMN_WIDTH
	cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if column == 0 else HORIZONTAL_ALIGNMENT_RIGHT
	cell.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	cell.add_theme_font_size_override("font_size", font_size)
	cell.add_theme_color_override("font_color", color)
	parent.add_child(cell)
	return cell
