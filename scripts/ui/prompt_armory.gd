extends PanelContainer
## Lets each player prompt weapons into the shared ladder.

@onready var _prompt: LineEdit = %Prompt
@onready var _forge_button: Button = %ForgeButton
@onready var _status: Label = %Status
@onready var _weapon_list: VBoxContainer = %WeaponList
@onready var _preview: WeaponPreview = %Preview

var _own_weapon_count: int = 0
## Prompts sent from here that have not come back yet.
var _in_forge: int = 0


func _ready() -> void:
	_prompt.max_length = WeaponData.MAX_PROMPT_LENGTH
	_prompt.text_submitted.connect(func(_text: String) -> void: _forge())
	_forge_button.pressed.connect(_forge)
	WeaponMaster.armory_changed.connect(_refresh)
	WeaponMaster.prompt_rejected.connect(_on_prompt_rejected)
	_own_weapon_count = WeaponMaster.get_weapon_count(multiplayer.get_unique_id())
	_refresh()


func _forge() -> void:
	if _prompt.text.strip_edges().is_empty():
		_status.text = "Describe a weapon first."
		return
	var prompt: String = _prompt.text
	_in_forge += 1
	_prompt.clear()
	_refresh()
	# Last, because on the host a refusal arrives before this returns.
	WeaponMaster.submit_prompt(prompt)


func _on_prompt_rejected(reason: String) -> void:
	_in_forge = maxi(_in_forge - 1, 0)
	_refresh()
	_status.text = reason
	Sfx.play_interface(&"ui_error")


func _refresh() -> void:
	for row: Node in _weapon_list.get_children():
		row.queue_free()
	var own_id: int = multiplayer.get_unique_id()
	for peer_id: int in WeaponMaster.armory:
		for weapon: WeaponData in WeaponMaster.armory[peer_id]:
			_weapon_list.add_child(_create_row(weapon, peer_id, own_id))
	var count: int = WeaponMaster.get_weapon_count(own_id)
	if count > _own_weapon_count:
		_in_forge = maxi(_in_forge - (count - _own_weapon_count), 0)
		Sfx.play_interface(&"ui_forge")
	_own_weapon_count = count
	_preview.show_weapon(WeaponMaster.armory[own_id][-1] if count > 0 else null)
	_forge_button.disabled = count + _in_forge >= WeaponMaster.MAX_WEAPONS_PER_PLAYER
	if _in_forge > 0:
		_status.text = "Forging your weapon…"
	else:
		_status.text = "%d of %d weapons forged. Starter weapons fill the rest of the ladder." % [count, WeaponMaster.MAX_WEAPONS_PER_PLAYER]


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
		remove_button.pressed.connect(WeaponMaster.remove_weapon.bind(weapon.id))
		row.add_child(remove_button)
	return row
