extends Node3D
## A line-up of the pack's characters, each holding a random starter weapon.

const EYE_HEIGHT: Vector3 = Vector3(0.0, 1.62, 0.0)

@export var character_scenes: Array[PackedScene] = []
@export var mount_scene: PackedScene

var _mounts: Array[WeaponAnimator] = []
var _time: float = 0.0

@onready var _camera_pivot: Node3D = %CameraPivot


func _ready() -> void:
	var characters: Array[PackedScene] = character_scenes.duplicate()
	var weapons: Array[String] = WeaponMaster.STARTER_WEAPONS.duplicate()
	characters.shuffle()
	weapons.shuffle()
	for spot: Marker3D in %Spots.get_children():
		var weapon: WeaponData = load(weapons.pop_back())
		var mount: WeaponAnimator = mount_scene.instantiate()
		var character: CharacterView = CharacterView.new()
		spot.add_child(character)
		spot.add_child(mount)
		character.build(characters.pop_back(), mount)
		mount.build([weapon], false)
		mount.equip(0, weapon)
		mount.top_level = false
		_mounts.append(mount)


func _process(delta: float) -> void:
	_time += delta
	_camera_pivot.rotation.y = sin(_time * 0.22) * 0.045
	for mount: WeaponAnimator in _mounts:
		mount.animate(delta, Vector2.ZERO, Vector3.ZERO, true, 0.0, 0.0)
		mount.position += EYE_HEIGHT
