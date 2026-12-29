extends ColorRect
## The rules of the next match. The host changes them, everybody else can look them up here.

const FIRE_HINTS: Array[String] = [
	"Shots do nothing to teammates.",
	"Teammates take about a third of the damage. They do not burn, freeze or fly away.",
	"Teammates take everything you fire, so look before you shoot.",
]

var _fire_buttons: Array[Button] = []
var _wins_buttons: Array[Button] = []
var _bot_buttons: Array[Button] = []
var _skill_buttons: Array[Button] = []
var _grenade_buttons: Array[Button] = []

@onready var _note: Label = %Note
@onready var _health: HSlider = %Health
@onready var _health_value: Label = %HealthValue
@onready var _health_hint: Label = %HealthHint
@onready var _fire_hint: Label = %FireHint
@onready var _shuffle: CheckButton = %Shuffle
@onready var _destructible: CheckButton = %Destructible
@onready var _default_button: Button = %DefaultButton


func _ready() -> void:
	visible = false
	_health.min_value = MatchRules.MIN_HEALTH
	_health.max_value = MatchRules.MAX_HEALTH
	_health.step = MatchRules.HEALTH_STEP
	_fire_buttons = _add_options(%FireOptions, MatchRules.FRIENDLY_FIRE_NAMES)
	_wins_buttons = _add_options(%WinsOptions, MatchRules.DUEL_WINS.map(func(wins: int) -> String: return "First to %d" % wins))
	_bot_buttons = _add_options(%BotOptions, MatchRules.BOT_FILLS.map(func(fill: int) -> String: return "Up to %d" % fill if fill > 0 else "Only alone"))
	_skill_buttons = _add_options(%SkillOptions, BotBrain.SKILL_NAMES)
	_grenade_buttons = _add_options(%GrenadeOptions, range(MatchRules.MAX_GRENADES + 1).map(func(count: int) -> String: return "%d per life" % count if count > 0 else "None"))
	_health.value_changed.connect(func(_value: float) -> void: _change())
	_destructible.toggled.connect(func(_is_on: bool) -> void: _change())
	_shuffle.toggled.connect(WeaponMaster.teams.set_shuffle_after_match)
	_default_button.pressed.connect(func() -> void: WeaponMaster.rules.change(MatchRules.DEFAULTS))
	(%DoneButton as Button).pressed.connect(_close)
	WeaponMaster.rules.changed.connect(_refresh)
	WeaponMaster.teams.changed.connect(_refresh)
	_refresh()


func open() -> void:
	_refresh()
	visible = true


func _close() -> void:
	if multiplayer.is_server():
		Settings.save()
	hide()


func _change() -> void:
	WeaponMaster.rules.change({
		"health": _health.value,
		"friendly_fire": _get_choice(_fire_buttons),
		"is_destructible": _destructible.button_pressed,
		"duel_wins": MatchRules.DUEL_WINS[_get_choice(_wins_buttons)],
		"bot_fill": MatchRules.BOT_FILLS[_get_choice(_bot_buttons)],
		"bot_skill": _get_choice(_skill_buttons),
		"grenade_count": _get_choice(_grenade_buttons),
	})


func _add_options(parent: Control, names: Array) -> Array[Button]:
	var buttons: Array[Button] = []
	var group: ButtonGroup = ButtonGroup.new()
	for option_name: String in names:
		var button: Button = Button.new()
		button.text = option_name
		button.toggle_mode = true
		button.button_group = group
		button.theme_type_variation = &"SegmentButton"
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_change)
		parent.add_child(button)
		buttons.append(button)
	return buttons


static func _get_choice(buttons: Array[Button]) -> int:
	return buttons.find_custom(func(button: Button) -> bool: return button.button_pressed)


static func _show_choice(buttons: Array[Button], choice: int, is_host: bool) -> void:
	for index: int in buttons.size():
		buttons[index].set_pressed_no_signal(index == choice)
		buttons[index].disabled = not is_host and index != choice
		buttons[index].mouse_filter = Control.MOUSE_FILTER_STOP if is_host else Control.MOUSE_FILTER_IGNORE


func _refresh() -> void:
	var is_host: bool = multiplayer.is_server()
	var rules: MatchRules = WeaponMaster.rules
	_note.text = "They count from the next match on and are kept for next time." if is_host else "Only the host can change these."
	_health.set_value_no_signal(rules.health)
	_health.editable = is_host
	_health_value.text = str(roundi(rules.health))
	_health_hint.text = _describe_health(rules.health)
	_show_choice(_fire_buttons, rules.friendly_fire, is_host)
	_show_choice(_wins_buttons, MatchRules.DUEL_WINS.find(rules.duel_wins), is_host)
	_show_choice(_bot_buttons, MatchRules.BOT_FILLS.find(rules.bot_fill), is_host)
	_show_choice(_skill_buttons, rules.bot_skill, is_host)
	_show_choice(_grenade_buttons, rules.grenade_count, is_host)
	_fire_hint.text = FIRE_HINTS[rules.friendly_fire] + " Only matters in Team Deathmatch."
	_shuffle.set_pressed_no_signal(WeaponMaster.teams.shuffle_after_match)
	_shuffle.disabled = not is_host
	_destructible.set_pressed_no_signal(rules.is_destructible)
	_destructible.disabled = not is_host
	_default_button.visible = is_host


static func _describe_health(health: float) -> String:
	if is_equal_approx(health, MatchRules.DEFAULT_HEALTH):
		return "The usual."
	return "Fights are %s than usual." % ("shorter" if health < MatchRules.DEFAULT_HEALTH else "longer")
