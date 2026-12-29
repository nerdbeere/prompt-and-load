class_name BracketView
extends Control
## The tournament as a tree: one column per stage, the final on the right, third place below it.
## Shows who beat whom, who is in the pit and who has to wait for whom.

const BOX: Vector2 = Vector2(214, 50)
## From one box to the next, sideways and downwards.
const PITCH: Vector2 = Vector2(268, 62)
const HEADING_HEIGHT: float = 36.0
const FONT_SIZE: int = 16
const HEADING_SIZE: int = 14
const PADDING: float = 12.0
const SCORE_WIDTH: float = 22.0
const TEXT_COLOR: Color = Color("f4ead5")
const NOTE_COLOR: Color = Color("b8b3a6")
const LOST_COLOR: Color = Color("8a877e")
const OWN_COLOR: Color = Color("ffb27a")
const ACCENT: Color = Color("e8743b")
const BOX_COLOR: Color = Color(0.25, 0.26, 0.265)
const LINE_COLOR: Color = Color(0.45, 0.44, 0.42)
const MAX_WIDTH: float = 1150.0
const MAX_ZOOM: float = 1.5
const UNKNOWN: String = "to be decided"

## The tree grows until it is this high, or as wide as the screen allows.
var max_height: float = 390.0:
	set(value):
		if value != max_height:
			max_height = value
			_arrange()

var _tournament: Tournament = WeaponMaster.tournament
## Height of the middle of each box.
var _heights: Dictionary[Tournament.Duel, float] = {}
var _zoom: float = 1.0
var _box_style: StyleBoxFlat = StyleBoxFlat.new()
var _next_style: StyleBoxFlat


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box_style.bg_color = BOX_COLOR
	_box_style.set_corner_radius_all(4)
	_next_style = _box_style.duplicate()
	_next_style.border_color = ACCENT
	_next_style.set_border_width_all(2)
	_tournament.changed.connect(_arrange)
	_arrange()


func _arrange() -> void:
	_heights.clear()
	custom_minimum_size = Vector2.ZERO
	if not _tournament.duels.is_empty():
		var final: Tournament.Duel = _tournament.duels.back()
		var bottom: float = _place(final, HEADING_HEIGHT)
		var third: Tournament.Duel = _tournament.find_duel(final.stage, 1)
		if third != null:
			_heights[third] = _heights[final] + PITCH.y + HEADING_HEIGHT
			bottom = maxf(bottom, _heights[third] + PITCH.y * 0.5)
		var natural: Vector2 = Vector2(final.stage * PITCH.x + BOX.x, bottom)
		_zoom = minf(MAX_ZOOM, minf(MAX_WIDTH / natural.x, max_height / natural.y))
		custom_minimum_size = natural * _zoom
	queue_redraw()


## Puts a duel between the ones it waits for. Returns where the next free line starts.
func _place(duel: Tournament.Duel, top: float) -> float:
	var bottom: float = top
	var sum: float = 0.0
	var feeders: Array[Tournament.Duel] = _get_feeders(duel)
	for feeder: Tournament.Duel in feeders:
		bottom = _place(feeder, bottom)
		sum += _heights[feeder]
	if feeders.is_empty():
		_heights[duel] = top + PITCH.y * 0.5
		return top + PITCH.y
	_heights[duel] = sum / feeders.size()
	return bottom


func _get_feeders(duel: Tournament.Duel) -> Array[Tournament.Duel]:
	var feeders: Array[Tournament.Duel] = []
	for side: int in 2:
		var feeder: Tournament.Duel = _tournament.find_duel(duel.stage - 1, duel.row * 2 + side)
		if feeder != null:
			feeders.append(feeder)
	return feeders


func _draw() -> void:
	var next: Tournament.Duel = _tournament.get_next_duel()
	var titled: Array[String] = []
	for duel: Tournament.Duel in _heights:
		var corner: Vector2 = Vector2(duel.stage * PITCH.x, _heights[duel] - BOX.y * 0.5)
		if duel.title not in titled:
			titled.append(duel.title)
			var heading_top: float = corner.y - 26.0 if duel.title == Tournament.THIRD_PLACE else 0.0
			_write(duel.title, corner.x, heading_top, BOX.x, HEADING_SIZE, NOTE_COLOR)
		if duel.title != Tournament.THIRD_PLACE:
			for feeder: Tournament.Duel in _get_feeders(duel):
				_connect(feeder, duel)
		draw_style_box(_next_style if duel == next else _box_style, Rect2(corner * _zoom, BOX * _zoom))
		_write_player(duel, 0, corner + Vector2(0.0, 3.0))
		_write_player(duel, 1, corner + Vector2(0.0, BOX.y * 0.5 + 1.0))


## An elbow from the middle of one box to the line its winner is on.
func _connect(from: Tournament.Duel, to: Tournament.Duel) -> void:
	var start: Vector2 = Vector2(from.stage * PITCH.x + BOX.x, _heights[from])
	var end: Vector2 = Vector2(to.stage * PITCH.x, _heights[to] + BOX.y * (0.25 if from.row % 2 == 1 else -0.25))
	var middle: float = (start.x + end.x) * 0.5
	var is_decided: bool = from.winner != Tournament.NOBODY
	draw_polyline([start * _zoom, Vector2(middle, start.y) * _zoom, Vector2(middle, end.y) * _zoom, end * _zoom], ACCENT if is_decided else LINE_COLOR, 2.0)


func _write_player(duel: Tournament.Duel, side: int, corner: Vector2) -> void:
	var peer_id: int = duel.second if side == 1 else duel.first
	var is_known: bool = peer_id != Tournament.NOBODY
	var color: Color = OWN_COLOR if peer_id == multiplayer.get_unique_id() else TEXT_COLOR
	if not is_known or duel.winner not in [Tournament.NOBODY, peer_id]:
		color = LOST_COLOR
	_write(_tournament.get_player_name(peer_id) if is_known else UNKNOWN, corner.x + PADDING, corner.y, BOX.x - PADDING * 2.0 - SCORE_WIDTH, FONT_SIZE if is_known else HEADING_SIZE, color)
	var score: Array[int] = duel.score
	if duel == _tournament.get_next_duel() and _tournament.fighters == [duel.first, duel.second]:
		score = _tournament.wins
	if not score.is_empty():
		_write(str(score[side]), corner.x + BOX.x - PADDING - SCORE_WIDTH, corner.y, SCORE_WIDTH, FONT_SIZE, color, HORIZONTAL_ALIGNMENT_RIGHT)


func _write(text: String, left: float, top: float, width: float, font_size: int, color: Color, alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var line: TextLine = TextLine.new()
	line.add_string(text, get_theme_default_font(), roundi(font_size * _zoom))
	line.width = width * _zoom
	line.alignment = alignment
	line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.draw(get_canvas_item(), Vector2(left, top) * _zoom, color)
