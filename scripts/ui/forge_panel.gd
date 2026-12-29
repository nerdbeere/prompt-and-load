extends ColorRect
## Host only: which language model designs the weapons. Covers the lobby while open.

@onready var _status: Label = %Status
@onready var _endpoint: LineEdit = %Endpoint
@onready var _token: LineEdit = %Token
@onready var _model: LineEdit = %Model
@onready var _result: Label = %Result
@onready var _test_button: Button = %TestButton


func _ready() -> void:
	visible = false
	_test_button.pressed.connect(_test)
	_endpoint.text_changed.connect(func(_text: String) -> void: _show_token_hint())
	(%SaveButton as Button).pressed.connect(_save)
	(%DefaultButton as Button).pressed.connect(_use_default)
	(%CloseButton as Button).pressed.connect(hide)


func open() -> void:
	_endpoint.text = WeaponMaster.generator.get_endpoint()
	_token.text = Settings.forge_token
	_model.text = WeaponMaster.generator.get_model()
	_result.text = ""
	_refresh()
	_show_token_hint()
	visible = true


func _refresh() -> void:
	_status.text = "In use: %s" % WeaponMaster.generator.describe_backend()


func _show_token_hint() -> void:
	var is_built_in: bool = _endpoint.text.strip_edges() == LlmWeaponGenerator.DEFAULT_ENDPOINT
	if is_built_in and WeaponMaster.generator.has_default_key():
		_token.placeholder_text = "Leave empty to use the built-in key"
	elif is_built_in:
		_token.placeholder_text = "Your Command Code key"
	else:
		_token.placeholder_text = "Leave empty if the server needs none"


## Returns whether the fields make sense.
func _check() -> bool:
	for field: LineEdit in [_endpoint, _token, _model]:
		field.text = field.text.strip_edges()
	var problem: String = LlmWeaponGenerator.check_endpoint(_endpoint.text, _token.text)
	if problem.is_empty() and _model.text.is_empty():
		problem = "enter the name of the model"
	_result.text = "" if problem.is_empty() else "Not possible: %s." % problem
	return problem.is_empty()


func _test() -> void:
	if not _check():
		return
	_test_button.disabled = true
	_result.text = "Asking for a test weapon…"
	var answer: Dictionary = await WeaponMaster.generator.test(_endpoint.text, _token.text, _model.text)
	_test_button.disabled = false
	if answer.has("error"):
		_result.text = "Failed: %s." % answer["error"]
	else:
		_result.text = "Works. It made “%s” in %.1f seconds." % [(answer["weapon"] as WeaponData).display_name, answer["seconds"]]


func _save() -> void:
	if not _check():
		return
	_store(_endpoint.text, _token.text, _model.text)
	hide()


## Also deletes the stored token.
func _use_default() -> void:
	_store("", "", "")
	open()


func _store(endpoint: String, token: String, model: String) -> void:
	Settings.forge_endpoint = endpoint
	Settings.forge_token = token
	Settings.forge_model = model
	Settings.save()
	_refresh()
