extends PanelContainer
## On the start screen, once there is a newer version: get it, or not now.

@onready var _title: Label = %UpdateTitle
@onready var _text: Label = %UpdateText
@onready var _progress: ProgressBar = %UpdateProgress
@onready var _update_button: Button = %UpdateButton
@onready var _later_button: Button = %LaterButton

## The player asked for the update on this screen, so the game may restart by itself.
var _is_wanted: bool = false


func _ready() -> void:
	Updater.changed.connect(_refresh)
	_update_button.pressed.connect(_on_update_pressed)
	_later_button.pressed.connect(hide)
	visible = Updater.state != Updater.State.IDLE
	_refresh()


func _process(_delta: float) -> void:
	if Updater.state == Updater.State.DOWNLOADING:
		_progress.value = Updater.get_progress()


func _refresh() -> void:
	var state: Updater.State = Updater.state
	if state == Updater.State.AVAILABLE:
		show()
	var is_busy: bool = state in [Updater.State.DOWNLOADING, Updater.State.CHECKING, Updater.State.STARTING]
	_title.text = "Version %s is out" % Updater.new_version
	_progress.visible = is_busy
	_update_button.visible = not is_busy
	_later_button.visible = not is_busy
	_update_button.text = "Update and restart"
	match state:
		Updater.State.AVAILABLE:
			_text.text = "You have %s, and everybody needs the same one. The download is %d MB." % [Updater.get_version(), Updater.size / 1048576]
		Updater.State.DOWNLOADING:
			_text.text = "Downloading. The game restarts by itself if you stay here."
		Updater.State.CHECKING:
			_progress.value = 1.0
			_text.text = "Checking the download…"
		Updater.State.STARTING:
			_text.text = "Starting the new version…"
		Updater.State.READY:
			_text.text = "It is ready. The game only has to restart."
			_update_button.text = "Restart now"
			if _is_wanted:
				Updater.restart()
		Updater.State.FAILED:
			_text.text = "That did not work: %s. You can also get it from the website." % Updater.problem
			_update_button.text = "Try again"
			_later_button.text = "Open website"
			if not _later_button.pressed.is_connected(_open_website):
				_later_button.pressed.disconnect(hide)
				_later_button.pressed.connect(_open_website)


func _on_update_pressed() -> void:
	_is_wanted = true
	if Updater.state == Updater.State.READY:
		Updater.restart()
	else:
		Updater.download()


func _open_website() -> void:
	OS.shell_open(Updater.RELEASES_URL)
