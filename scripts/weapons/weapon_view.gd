class_name WeaponView
extends Node3D
## One pre-built weapon in somebody's hands. The origin is the right hand's grip; guns face -Z,
## melee weapons point up with the edge towards -Z.

const FLASH_TIME: float = 0.05
## Viewmodels keep one field of view whatever the player's setting, and never poke through walls.
const VIEWMODEL_FOV: float = 58.0
const VIEWMODEL_CLIP_SCALE: float = 0.15
const GLASS_SHADER: Shader = preload("res://resources/shaders/sight_glass.gdshader")

var assembly: WeaponBuilder.Assembly
var weapon: WeaponData

var _flash_left: float = 0.0

@onready var muzzle_point: Marker3D = %MuzzlePoint
@onready var _mesh: MeshInstance3D = %Mesh
@onready var _charm: MeshInstance3D = %Charm
@onready var _flash: MeshInstance3D = %Flash
@onready var _glass: MeshInstance3D = %Glass


func _ready() -> void:
	_flash.visible = false
	set_process(false)


func configure(new_weapon: WeaponData, is_viewmodel: bool) -> void:
	weapon = new_weapon
	assembly = WeaponBuilder.assemble(weapon)
	_mesh.mesh = assembly.mesh
	_mesh.set_surface_override_material(0, WeaponBuilder.create_material(weapon, is_viewmodel))
	_charm.mesh = assembly.charm
	if assembly.charm != null:
		_charm.set_surface_override_material(0, create_prop_material())
	muzzle_point.position = assembly.muzzle
	_fit_glass(is_viewmodel)
	if is_viewmodel:
		_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_charm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if assembly.charm != null:
			make_viewmodel(_charm, 0)
		make_viewmodel(_flash, 0)
	var flash_material: StandardMaterial3D = _flash.get_active_material(0).duplicate()
	flash_material.albedo_color = WeaponData.ELEMENT_COLORS[weapon.element]
	_flash.set_surface_override_material(0, flash_material)


func _fit_glass(is_viewmodel: bool) -> void:
	_glass.visible = weapon.has_glass()
	if not _glass.visible:
		return
	_glass.position = assembly.glass_center
	_glass.scale = Vector3(assembly.glass_size.x * 2.0, assembly.glass_size.y * 2.0, 1.0)
	var sight: Dictionary = WeaponSight.SIGHTS[weapon.sight]
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = GLASS_SHADER
	material.set_shader_parameter("reticle", sight["reticle"])
	material.set_shader_parameter("color", sight["color"])
	material.set_shader_parameter("is_round", sight["is_round"])
	material.set_shader_parameter("viewmodel", is_viewmodel)
	_glass.material_override = material


## Scales and centres the weapon for display. Melee weapons are laid on their side.
func fit(length: float) -> void:
	var bounds: AABB = assembly.bounds
	var lay_down: Basis = Basis(Vector3.RIGHT, -PI * 0.5) if weapon.is_melee() else Basis.IDENTITY
	basis = lay_down.scaled(Vector3.ONE * length / maxf(bounds.size.y, bounds.size.z))
	position = -(basis * bounds.get_center())


## Down the sights a charm hangs right in front of the eye.
func show_charm(shown: bool) -> void:
	_charm.visible = shown


func flash() -> void:
	_flash_left = FLASH_TIME
	_flash.visible = true
	_flash.rotation.z = randf() * TAU
	_flash.scale = Vector3(1.0, 1.0, 2.2) * randf_range(0.8, 1.35)
	set_process(true)


## Props carry their colours in the vertices.
static func create_prop_material() -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.9
	return material


static func make_viewmodel(instance: MeshInstance3D, surface: int) -> void:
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
