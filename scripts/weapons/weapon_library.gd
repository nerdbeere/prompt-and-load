class_name WeaponLibrary
extends Resource
## Every gun part, melee weapon and prop, prepared by tools/build_weapon_library.gd.
## Meshes face -Z and share one format, so any combination merges into a single draw call.

const PATH: String = "res://resources/weapon_library.res"

## name -> {"core", "barrel", "stock", "magazine", "sight": ArrayMesh; "<part>_at": Vector3 sockets;
## "grip", "support", "muzzle": Vector3 ...}. Part meshes are stored relative to their socket.
@export var guns: Dictionary[String, Dictionary] = {}
## name -> {"mesh": ArrayMesh, "second_hand": float (0 when one-handed), "length": float}
@export var melee: Dictionary[String, Dictionary] = {}
## Kind -> name -> ArrayMesh, relative to the point where it attaches.
@export var attachments: Dictionary[String, Dictionary] = {}
## Burgers, sharks and the like: one unit long, facing -Z, with their real colours.
@export var props: Dictionary[String, ArrayMesh] = {}

static var _instance: WeaponLibrary


static func get_instance() -> WeaponLibrary:
	if _instance == null:
		_instance = load(PATH)
	return _instance


## Names of the guns that can donate this part.
func get_donors(part: String) -> Array[String]:
	var donors: Array[String] = []
	for gun: String in guns:
		if guns[gun].has(part):
			donors.append(gun)
	return donors
