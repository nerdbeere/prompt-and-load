class_name WeaponBuilder
extends RefCounted
## Assembles a weapon's parts into one mesh. Results are shared: every player holding the same
## ladder weapon draws the same mesh.


class Assembly:
	var mesh: ArrayMesh
	## Null when nothing dangles from the weapon.
	var charm: ArrayMesh
	## Relative to the grip: where the shot leaves, where the left hand goes, and the top line.
	var muzzle: Vector3
	var support: Vector3
	var has_support: bool
	var vertical_support: bool
	var top: float
	## The glass of an open sight: its middle, and half its width and height. Zero without one.
	var glass_center: Vector3
	var glass_size: Vector2
	var bounds: AABB


const FINISH_SHADER: Shader = preload("res://resources/shaders/weapon_finish.gdshader")
const CHARM_SIZE: float = 0.085
## Keeps the left hand within reach on guns that were scaled up.
const MAX_SUPPORT_DISTANCE: float = 0.33
const CACHE_LIMIT: int = 64
## How far a sight may be raised so that the gun does not stand in its view. Its foot is this long.
const MAX_RISE: float = 0.018

static var _cache: Dictionary[String, Assembly] = {}


static func assemble(weapon: WeaponData) -> Assembly:
	var key: String = "|".join([weapon.model, weapon.barrel, weapon.stock, weapon.magazine, weapon.sight,
			weapon.underbarrel, weapon.charm, str(weapon.scale_modifier)])
	if not _cache.has(key):
		if _cache.size() >= CACHE_LIMIT:
			_cache.clear()
		_cache[key] = _assemble_melee(weapon) if weapon.is_melee() else _assemble_gun(weapon)
	return _cache[key]


static func create_material(weapon: WeaponData, is_viewmodel: bool) -> ShaderMaterial:
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = FINISH_SHADER
	material.set_shader_parameter("primary", weapon.color_primary)
	material.set_shader_parameter("secondary", weapon.color_secondary)
	material.set_shader_parameter("accent", weapon.color_accent)
	material.set_shader_parameter("finish", WeaponData.FINISHES.find(weapon.finish))
	material.set_shader_parameter("viewmodel", is_viewmodel)
	if weapon.element != "none":
		material.set_shader_parameter("glow", WeaponData.ELEMENT_COLORS[weapon.element])
	return material


static func _assemble_gun(weapon: WeaponData) -> Assembly:
	var library: WeaponLibrary = WeaponLibrary.get_instance()
	var gun: Dictionary = library.guns[weapon.model]
	var tool: SurfaceTool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.append_from(gun["core"], 0, Transform3D(Basis.IDENTITY, gun["core_at"]))
	var muzzle: Vector3 = gun["muzzle"]
	var assembly: Assembly = Assembly.new()
	for part: String in ["barrel", "stock", "magazine"]:
		if not gun.has(part):
			continue
		var donor_name: String = weapon.get(part)
		var donor: Dictionary = gun if donor_name.is_empty() else library.guns[donor_name]
		tool.append_from(donor[part], 0, Transform3D(Basis.IDENTITY, gun[part + "_at"]))
		if part == "barrel":
			var tip: Vector3 = donor["muzzle"] - donor["barrel_at"]
			muzzle = gun["barrel_at"] + tip

	if not weapon.sight.is_empty():
		var place: Vector3 = gun["sight_at"]
		if weapon.has_glass() and not gun.has("sight"):
			place.y += clampf(gun["top"] - place.y - 0.008, 0.0, MAX_RISE)
		tool.append_from(library.attachments["sight"][weapon.sight], 0, Transform3D(Basis.IDENTITY, place))
		if weapon.has_glass():
			var glass: Vector4 = WeaponSight.SIGHTS[weapon.sight]["glass"]
			assembly.glass_center = place + Vector3(0.0, glass.x, glass.w)
			assembly.glass_size = Vector2(glass.y, glass.z)
	if not weapon.underbarrel.is_empty():
		tool.append_from(library.attachments["underbarrel"][weapon.underbarrel], 0, Transform3D(Basis.IDENTITY, gun["underbarrel_at"]))

	assembly.has_support = gun.has("support")
	assembly.support = gun.get("support", Vector3.ZERO)
	assembly.vertical_support = gun.get("vertical_support", false)
	assembly.muzzle = muzzle
	assembly.top = gun["top"]
	_finish(assembly, tool, weapon, gun["charm_at"])
	return assembly


static func _assemble_melee(weapon: WeaponData) -> Assembly:
	var entry: Dictionary = WeaponLibrary.get_instance().melee[weapon.model]
	var tool: SurfaceTool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.append_from(entry["mesh"], 0, Transform3D.IDENTITY)
	var assembly: Assembly = Assembly.new()
	assembly.has_support = entry["second_hand"] > 0.0
	assembly.support = Vector3(0.0, entry["second_hand"], 0.0)
	assembly.muzzle = Vector3(0.0, entry["length"], 0.0)
	assembly.top = entry["length"]
	_finish(assembly, tool, weapon, Vector3(0.0, -0.06, 0.03))
	return assembly


## Applies the weapon's proportions and hangs the charm on it, undistorted.
static func _finish(assembly: Assembly, tool: SurfaceTool, weapon: WeaponData, charm_at: Vector3) -> void:
	var scale: Vector3 = weapon.scale_modifier
	if weapon.is_melee():
		# Length means along the blade for melee weapons.
		scale = Vector3(scale.x, scale.z, scale.y)
	var unscaled: ArrayMesh = tool.commit()
	var scaled: SurfaceTool = SurfaceTool.new()
	scaled.begin(Mesh.PRIMITIVE_TRIANGLES)
	scaled.append_from(unscaled, 0, Transform3D(Basis.from_scale(scale)))
	assembly.mesh = scaled.commit()
	assembly.muzzle *= scale
	assembly.top *= scale.y
	assembly.glass_center *= scale
	assembly.glass_size *= Vector2(scale.x, scale.y)
	assembly.support *= scale
	if not weapon.is_melee():
		assembly.support.z = maxf(assembly.support.z, -MAX_SUPPORT_DISTANCE)
	assembly.bounds = assembly.mesh.get_aabb()
	if not weapon.charm.is_empty():
		var charm: SurfaceTool = SurfaceTool.new()
		charm.begin(Mesh.PRIMITIVE_TRIANGLES)
		var place: Vector3 = charm_at * scale + Vector3(CHARM_SIZE * 0.2, -CHARM_SIZE * 0.35, 0.0)
		charm.append_from(WeaponLibrary.get_instance().props[weapon.charm], 0, Transform3D(Basis.from_scale(Vector3.ONE * CHARM_SIZE), place))
		assembly.charm = charm.commit()
