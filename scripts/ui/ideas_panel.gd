extends ColorRect
## A list of everything a prompt can ask for. Picking an option writes it into the prompt.

signal prompt_chosen(prompt: String)

const IDLE_HINT: String = "Click options to add them, click again to remove. You can still write anything you like."

var _buttons: Dictionary[Button, WeaponCatalog.Option] = {}

@onready var _prompt: LineEdit = %IdeaPrompt
@onready var _sections: VBoxContainer = %Sections
@onready var _hint: Label = %IdeaHint
@onready var _preview: WeaponPreview = %IdeaPreview


func _ready() -> void:
	visible = false
	_prompt.max_length = WeaponData.MAX_PROMPT_LENGTH
	_prompt.text_changed.connect(func(_text: String) -> void: _refresh())
	_prompt.text_submitted.connect(func(_text: String) -> void: _use())
	(%UseButton as Button).pressed.connect(_use)
	(%BackButton as Button).pressed.connect(hide)
	(%ClearButton as Button).pressed.connect(_set_prompt.bind(""))
	(%RandomButton as Button).pressed.connect(func() -> void: _set_prompt(PromptWeaponGenerator.create_random_prompt()))
	for section: WeaponCatalog.Section in WeaponCatalog.get_sections():
		_add_section(section)


func open(prompt: String) -> void:
	_set_prompt(prompt)
	_hint.text = IDLE_HINT
	visible = true


func _add_section(section: WeaponCatalog.Section) -> void:
	var title: Label = Label.new()
	title.text = section.title if section.hint.is_empty() else "%s  ·  %s" % [section.title, section.hint]
	_sections.add_child(title)
	var flow: HFlowContainer = HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 6)
	_sections.add_child(flow)
	for option: WeaponCatalog.Option in section.options:
		var button: Button = Button.new()
		button.text = option.label
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", 14)
		button.pressed.connect(_toggle.bind(option.phrase))
		button.mouse_entered.connect(_show_hint.bind(option))
		flow.add_child(button)
		_buttons[button] = option


func _show_hint(option: WeaponCatalog.Option) -> void:
	_hint.text = "“%s”" % option.phrase if option.hint.is_empty() else "“%s”: %s" % [option.phrase, option.hint]


func _toggle(phrase: String) -> void:
	var parts: Array[String] = _split(_prompt.text)
	if phrase in parts:
		parts.erase(phrase)
	else:
		parts.append(phrase)
	var text: String = ", ".join(parts)
	if text.length() > WeaponData.MAX_PROMPT_LENGTH:
		_hint.text = "The prompt is full. Remove something first."
		_refresh()
		return
	_set_prompt(text)


func _set_prompt(text: String) -> void:
	_prompt.text = text
	_prompt.caret_column = text.length()
	_refresh()


func _refresh() -> void:
	var parts: Array[String] = _split(_prompt.text)
	for button: Button in _buttons:
		var is_picked: bool = _buttons[button].phrase in parts
		button.set_pressed_no_signal(is_picked)
		button.theme_type_variation = &"PrimaryButton" if is_picked else &""
	_preview.show_weapon(null if parts.is_empty() else PromptWeaponGenerator.create_plain(_prompt.text))


func _use() -> void:
	hide()
	prompt_chosen.emit(_prompt.text)


static func _split(text: String) -> Array[String]:
	var parts: Array[String] = []
	for part: String in text.split(",", false):
		if not part.strip_edges().is_empty():
			parts.append(part.strip_edges())
	return parts
