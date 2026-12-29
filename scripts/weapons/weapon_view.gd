class_name WeaponView
extends Node3D
## One ladder weapon: a Quaternius gun model, tinted and scaled from its WeaponData.

## Pack models are about 5.5 units per metre, with the grip at the origin and the barrel along +X.
const MODEL_SCALE: float = 0.17
const FLASH_TIME: float = 0.05
## Viewmodels keep one field of view whatever the player's setting, and never poke through walls.
const VIEWMODEL_FOV: float = 58.0
const VIEWMODEL_CLIP_SCALE: float = 0.15
## The surface that takes `color_primary`: the first of these the model has.
const TINTED_MATERIALS: Array[String] = ["Wood", "DarkWood", "Green", "Main", "LightMetal", "Metal"]
## Keeps prompted colours within the pack's muted palette.
const TINT_SATURATION: float = 0.8
const TINT_VALUE: float = 0.8

## Hand positions in pack units, (forward, up).
const GRIP: Vector2 = Vector2(-0.12, -0.12)
const SUPPORT: Dictionary[String, Vector2] = {
	"assault_rifle_1": Vector2(1.55, 0.3), "assault_rifle_3": Vector2(1.6, 0.3),
	"assault_rifle_4": Vector2(1.9, 0.3), "assault_rifle_5": Vector2(1.0, 0.3),
	"bullpup_1": Vector2(1.5, 0.3), "bullpup_2": Vector2(1.5, 0.3), "bullpup_3": Vector2(1.5, 0.3),
	"shotgun_1": Vector2(2.1, 0.05), "shotgun_2": Vector2(2.1, 0.05),
	"shotgun_sawed_off": Vector2(1.6, 0.1), "shotgun_short_stock": Vector2(2.4, 0.1),
	"sniper_rifle_1": Vector2(1.9, 0.0), "sniper_rifle_2": Vector2(1.9, 0.0), "sniper_rifle_4": Vector2(1.7, 0.0),
	"submachine_gun_3": Vector2(1.4, 0.1),
}

@onready var muzzle_point: Marker3D = %MuzzlePoint
@onready var _gun: MeshInstance3D = %Gun
@onready var _flash: MeshInstance3D = %Flash

## Relative to this node, which is also the gun's frame: -Z forward.
var grip_position: Vector3
var support_position: Vector3
var has_foregrip: bool
## Extent of the whole gun, in the same frame.
var bounds: AABB
var top_height: float
## 0 for a pistol, 1 for a gun whose stock reaches far back towards the eye.
var stock_length: float

var _flash_left: float = 0.0


func _ready() -> void:
	_flash.visible = false
	set_process(false)


func configure(weapon: WeaponData, is_viewmodel: bool) -> void:
	var model: Node = (load(WeaponData.MODEL_FOLDER + weapon.model + ".fbx") as PackedScene).instantiate()
	var source: MeshInstance3D = model.find_children("*", "MeshInstance3D", true, false)[0]
	_gun.mesh = source.mesh
	var to_game_space: Basis = Basis.from_scale(weapon.scale_modifier * MODEL_SCALE) * Basis(Vector3.UP, PI * 0.5)
	_gun.transform = Transform3D(to_game_space) * source.transform
	model.free()
	muzzle_point.position = _find_muzzle()
	bounds = _gun.transform * _gun.mesh.get_aabb()
	top_height = bounds.end.y
	stock_length = clampf((bounds.end.z - 0.1) / 0.3, 0.0, 1.0)
	grip_position = _from_pack(GRIP, weapon.scale_modifier)
	has_foregrip = SUPPORT.has(weapon.model)
	support_position = _from_pack(SUPPORT[weapon.model], weapon.scale_modifier) if has_foregrip else grip_position
	_tint(weapon.color_primary)
	if is_viewmodel:
		_gun.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		make_viewmodel(_gun)
		make_viewmodel(_flash)


func flash() -> void:
	_flash_left = FLASH_TIME
	_flash.visible = true
	_flash.rotation.z = randf() * TAU
	_flash.scale = Vector3(1.0, 1.0, 2.2) * randf_range(0.8, 1.35)
	set_process(true)


static func make_viewmodel(instance: MeshInstance3D) -> void:
	for surface: int in instance.mesh.get_surface_count():
		var material: BaseMaterial3D = instance.get_active_material(surface).duplicate()
		material.use_fov_override = true
		material.fov_override = VIEWMODEL_FOV
		material.use_z_clip_scale = true
		material.z_clip_scale = VIEWMODEL_CLIP_SCALE
		instance.set_surface_override_material(surface, material)


func _process(delta: float) -> void:
	_flash_left -= delta
	if _flash_left <= 0.0:
		_flash.visible = false
		set_process(false)


static func _from_pack(point: Vector2, scale_modifier: Vector3) -> Vector3:
	return Vector3(0.0, point.y, -point.x) * MODEL_SCALE * scale_modifier


## Centre of the foremost vertices, because the models carry no marker of their own.
func _find_muzzle() -> Vector3:
	var front: float = (_gun.transform * _gun.mesh.get_aabb()).position.z
	var tip: AABB = AABB()
	var found: bool = false
	for surface: int in _gun.mesh.get_surface_count():
		var vertices: PackedVector3Array = _gun.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		for vertex: Vector3 in vertices:
			var point: Vector3 = _gun.transform * vertex
			if point.z > front + 0.01:
				continue
			tip = tip.expand(point) if found else AABB(point, Vector3.ZERO)
			found = true
	return tip.get_center()


func _tint(color: Color) -> void:
	for wanted: String in TINTED_MATERIALS:
		for surface: int in _gun.mesh.get_surface_count():
			var material: BaseMaterial3D = _gun.mesh.surface_get_material(surface) as BaseMaterial3D
			if material.resource_name != wanted:
				continue
			var tinted: BaseMaterial3D = material.duplicate()
			tinted.albedo_color = Color.from_hsv(color.h, color.s * TINT_SATURATION, color.v * TINT_VALUE)
			_gun.set_surface_override_material(surface, tinted)
			return
