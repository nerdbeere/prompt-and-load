extends ColorRect
## The rules of the next match. The host changes them, everybody else can look them up here.

const FIRE_HINTS: Array[String] = [
	"Shots do nothing to teammates.",
	"Teammates take about a third of the damage. They do not burn, freeze or fly away.",
	"Teammates take everything you fire, so look before you shoot.",
]

var _fire_buttons: Array[Button] = []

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
	var group: ButtonGroup = ButtonGroup.new()
	for option_name: String in MatchRules.FRIENDLY_FIRE_NAMES:
		var button: Button = Button.new()
		button.text = option_name
		button.toggle_mode = true
		button.button_group = group
		button.theme_type_variation = &"SegmentButton"
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_change)
		%FireOptions.add_child(button)
		_fire_buttons.append(button)
	_health.value_changed.connect(func(_value: float) -> void: _change())
	_destructible.toggled.connect(func(_is_on: bool) -> void: _change())
	_shuffle.toggled.connect(WeaponMaster.teams.set_shuffle_after_match)
	_default_button.pressed.connect(func() -> void: WeaponMaster.rules.change(MatchRules.DEFAULT_HEALTH, MatchRules.FriendlyFire.LIGHT, true))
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
	WeaponMaster.rules.change(_health.value, _fire_buttons.find_custom(func(button: Button) -> bool: return button.button_pressed) as MatchRules.FriendlyFire, _destructible.button_pressed)


func _refresh() -> void:
	var is_host: bool = multiplayer.is_server()
	var rules: MatchRules = WeaponMaster.rules
	_note.text = "They count from the next match on and are kept for next time." if is_host else "Only the host can change these."
	_health.set_value_no_signal(rules.health)
	_health.editable = is_host
	_health_value.text = str(roundi(rules.health))
	_health_hint.text = _describe_health(rules.health)
	for index: int in _fire_buttons.size():
		_fire_buttons[index].set_pressed_no_signal(index == rules.friendly_fire)
		_fire_buttons[index].disabled = not is_host and index != rules.friendly_fire
		_fire_buttons[index].mouse_filter = Control.MOUSE_FILTER_STOP if is_host else Control.MOUSE_FILTER_IGNORE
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
