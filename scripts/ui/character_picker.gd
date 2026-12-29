extends VBoxContainer
## Shows the player's character with a gun in hand, and arrows to go through the others.

const TURN_SPEED: float = 0.5
const EYE_HEIGHT: Vector3 = Vector3(0.0, 1.62, 0.0)

@export var mount_scene: PackedScene

var _index: int = 0
var _time: float = 0.0
var _weapon: WeaponData
var _mount: WeaponAnimator

@onready var _stage: Node3D = %Stage
@onready var _name: Label = %CharacterName


func _ready() -> void:
	_weapon = WeaponMaster.load_starters(false)[0]
	(%PreviousButton as Button).pressed.connect(_step.bind(-1))
	(%NextButton as Button).pressed.connect(_step.bind(1))
	_index = Settings.character
	_show()


func _process(delta: float) -> void:
	_time += delta
	_stage.rotation.y = PI + 0.35 + sin(_time * TURN_SPEED) * 0.5
	_mount.animate(delta, Vector2.ZERO, Vector3.ZERO, true, 0.0, 0.0)
	_mount.position += EYE_HEIGHT


func _step(direction: int) -> void:
	_index = posmod(_index + direction, CharacterCatalog.get_count())
	NetworkManager.choose_character(_index)
	_show()


func _show() -> void:
	_name.text = CharacterCatalog.get_display_name(_index)
	for child: Node in _stage.get_children():
		child.free()
	_mount = mount_scene.instantiate()
	var character: CharacterView = CharacterView.new()
	_stage.add_child(character)
	_stage.add_child(_mount)
	character.build(CharacterCatalog.load_scene(_index), _mount)
	_mount.build([_weapon], false)
	_mount.equip(0)
	_mount.top_level = false
