extends PanelContainer
## Lets each player design one weapon for the match.

signal ideas_requested(prompt: String)

const EXAMPLES: Array[String] = [
	"sniper that shoots angry geese which come back",
	"tiny cursed purple shotgun, freezes people",
	"slow bazooka with a black hole, talks a lot",
	"golden laser that bounces and sets things on fire",
]

@onready var _prompt: LineEdit = %Prompt
@onready var _forge_button: Button = %ForgeButton
@onready var _status: Label = %Status
@onready var _weapon_list: VBoxContainer = %WeaponList
@onready var _preview: WeaponPreview = %Preview
@onready var _examples: VBoxContainer = %Examples

var _own_weapon_id: String = ""
## A prompt was sent from here and has not come back yet.
var _is_forging: bool = false


func _ready() -> void:
	_prompt.max_length = WeaponData.MAX_PROMPT_LENGTH
	_prompt.text_submitted.connect(func(_text: String) -> void: _forge())
	_forge_button.pressed.connect(_forge)
	(%IdeasButton as Button).pressed.connect(func() -> void: ideas_requested.emit(_prompt.text))
	for example: String in EXAMPLES:
		var button: Button = Button.new()
		button.text = "“%s”" % example
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.theme_type_variation = &"SegmentButton"
		button.pressed.connect(set_prompt.bind(example))
		_examples.add_child(button)
	WeaponMaster.armory_changed.connect(_refresh)
	WeaponMaster.prompt_rejected.connect(_on_prompt_rejected)
	_own_weapon_id = _get_own_id()
	_refresh()


func set_prompt(text: String) -> void:
	_prompt.text = text
	_prompt.caret_column = text.length()
	_prompt.grab_focus()


func _forge() -> void:
	if _is_forging:
		return
	if _prompt.text.strip_edges().is_empty():
		_status.text = "Describe a weapon first."
		return
	var prompt: String = _prompt.text
	_is_forging = true
	_prompt.clear()
	_refresh()
	# Last, because on the host a refusal arrives before this returns.
	WeaponMaster.submit_prompt(prompt)


func _on_prompt_rejected(reason: String) -> void:
	_is_forging = false
	_refresh()
	_status.text = reason
	Sfx.play_interface(&"ui_error")


func _refresh() -> void:
	for row: Node in _weapon_list.get_children():
		row.queue_free()
	var own_id: int = multiplayer.get_unique_id()
	for peer_id: int in WeaponMaster.armory:
		_weapon_list.add_child(_create_row(WeaponMaster.armory[peer_id], peer_id, own_id))
	if _get_own_id() != _own_weapon_id:
		_own_weapon_id = _get_own_id()
		if not _own_weapon_id.is_empty():
			_is_forging = false
			Sfx.play_interface(&"ui_forge")
	_preview.show_weapon(WeaponMaster.armory.get(own_id))
	_forge_button.disabled = _is_forging
	_examples.visible = _own_weapon_id.is_empty() and not _is_forging
	_forge_button.text = "Forge" if _own_weapon_id.is_empty() else "Forge again"
	if _is_forging:
		_status.text = "Forging your weapon…"
	elif _own_weapon_id.is_empty():
		_status.text = "Describe anything. It becomes a real weapon that everybody gets to use. For example:"
	else:
		_status.text = "This is your weapon. Forging again replaces it."


func _get_own_id() -> String:
	var weapon: WeaponData = WeaponMaster.armory.get(multiplayer.get_unique_id())
	return weapon.id if weapon != null else ""


func _create_row(weapon: WeaponData, owner_id: int, own_id: int) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_entered.connect(_preview.show_weapon.bind(weapon))
	var swatch: ColorRect = ColorRect.new()
	swatch.color = weapon.color_primary
	swatch.custom_minimum_size = Vector2(8, 0)
	row.add_child(swatch)
	var label: Label = Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var damage: String = "%d×%d" % [roundi(weapon.damage), weapon.pellets] if weapon.pellets > 1 else str(roundi(weapon.damage))
	label.text = "%s\n%s, %s dmg, %.1f/s, by %s" % [
		weapon.display_name, weapon.fire_mode, damage, weapon.fire_rate, NetworkManager.get_player_name(owner_id)]
	row.add_child(label)
	if owner_id == own_id:
		var remove_button: Button = Button.new()
		remove_button.text = "Remove"
		remove_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		remove_button.pressed.connect(WeaponMaster.remove_weapon)
		row.add_child(remove_button)
	return row
