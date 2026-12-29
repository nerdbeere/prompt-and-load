class_name ArenaEffects
extends Node3D
## Impacts, explosions, casings and bullet holes: low-poly chunks and puffs in the pack's palette.

const DUST: Color = Color("c9bfa6")
const SPARK: Color = Color("ffd27a")
const HIT_PUFF: Color = Color("f4ead5")
const SMOKE: Color = Color("5a5650")
const BRASS: Color = Color("c79a45")
const BULLET_HOLE: Color = Color("2b2926")
const MAX_BULLET_HOLES: int = 160
const EXPLOSION_LIGHTS: int = 3

var _chunks: ParticleField = ParticleField.new()
var _puffs: ParticleField = ParticleField.new()
var _holes: MultiMeshInstance3D = MultiMeshInstance3D.new()
var _next_hole: int = 0
var _lights: Array[OmniLight3D] = []
var _next_light: int = 0


func _ready() -> void:
	var chunk_material: StandardMaterial3D = StandardMaterial3D.new()
	chunk_material.vertex_color_use_as_albedo = true
	chunk_material.vertex_color_is_srgb = true
	chunk_material.emission_enabled = true
	chunk_material.emission = Color(0.12, 0.11, 0.1)
	_chunks.setup(BoxMesh.new(), chunk_material, 320, false)
	add_child(_chunks)

	var puff_mesh: SphereMesh = SphereMesh.new()
	puff_mesh.radial_segments = 7
	puff_mesh.rings = 3
	var puff_material: StandardMaterial3D = StandardMaterial3D.new()
	puff_material.vertex_color_use_as_albedo = true
	puff_material.vertex_color_is_srgb = true
	puff_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_puffs.setup(puff_mesh, puff_material, 200, true)
	add_child(_puffs)

	_setup_bullet_holes()
	for index: int in EXPLOSION_LIGHTS:
		var light: OmniLight3D = OmniLight3D.new()
		light.light_color = SPARK
		light.omni_range = 11.0
		light.light_energy = 0.0
		light.visible = false
		add_child(light)
		_lights.append(light)


func impact_world(point: Vector3, normal: Vector3) -> void:
	_puff(point + normal * 0.05, normal * 0.7, Color(DUST, 0.55), 0.09, 0.35, 5.0)
	for index: int in 4:
		_chunk(point, (normal + _random_direction() * 0.7) * randf_range(1.5, 4.0), DUST.darkened(randf() * 0.35), randf_range(0.02, 0.045), 0.6)
	_chunk(point, (normal + _random_direction() * 0.5) * 6.0, SPARK, 0.02, 0.18)
	_stamp_hole(point, normal)
	Sfx.play_at(&"impact_world", point, -8.0)


func impact_body(point: Vector3, normal: Vector3) -> void:
	_puff(point, normal * 0.5, Color(HIT_PUFF, 0.8), 0.1, 0.22, 7.0)
	for index: int in 5:
		_chunk(point, (normal + _random_direction()) * randf_range(1.5, 3.5), HIT_PUFF, randf_range(0.02, 0.04), 0.45)
	Sfx.play_at(&"impact_body", point, -4.0)


func explosion(point: Vector3, radius: float) -> void:
	_puff(point, Vector3.ZERO, Color(1.0, 0.93, 0.72, 0.95), radius * 0.55, 0.13, 9.0)
	for index: int in 9:
		var direction: Vector3 = _random_direction()
		_puff(point + direction * radius * 0.2, direction * radius * 2.0, Color(Color("e8743b"), 0.9), radius * randf_range(0.22, 0.36), randf_range(0.2, 0.35), 2.0)
		_puff(point + direction * radius * 0.25, direction * radius * 0.8 + Vector3.UP * 1.2, Color(SMOKE, 0.6), radius * randf_range(0.25, 0.4), randf_range(0.7, 1.2), 0.9)
	for index: int in 22:
		_chunk(point, (_random_direction() + Vector3.UP * 0.6) * randf_range(4.0, 10.0), [SMOKE, DUST, SPARK].pick_random(), randf_range(0.04, 0.1), randf_range(0.6, 1.1))
	var light: OmniLight3D = _lights[_next_light]
	_next_light = (_next_light + 1) % EXPLOSION_LIGHTS
	light.global_position = point + Vector3.UP * 0.4
	light.light_energy = 9.0
	light.visible = true
	var tween: Tween = light.create_tween()
	tween.tween_property(light, "light_energy", 0.0, 0.3)
	tween.tween_property(light, "visible", false, 0.0)
	Sfx.play_at(&"explosion", point, 4.0)


func projectile_trail(point: Vector3, color: Color) -> void:
	_puff(point, _random_direction() * 0.3, Color(color, 0.45), 0.09, 0.45, 2.5)


func casing(origin: Vector3, facing: Basis, floor_height: float) -> void:
	var particle: ParticleField.Particle = ParticleField.Particle.new()
	particle.position = origin
	particle.velocity = facing * Vector3(randf_range(1.6, 2.4), randf_range(1.6, 2.4), randf_range(0.0, 0.8))
	particle.color = BRASS
	particle.size = 0.0065
	particle.stretch = Vector3(1.0, 1.0, 2.6)
	particle.lifetime = 1.4
	particle.gravity = 12.0
	particle.floor_height = floor_height + 0.02
	particle.rotation = facing.get_euler()
	particle.spin = _random_direction() * 18.0
	_chunks.emit(particle)
	get_tree().create_timer(0.45, false).timeout.connect(Sfx.play_at.bind(&"casing", Vector3(origin.x, floor_height, origin.z), -14.0))


func _chunk(point: Vector3, velocity: Vector3, color: Color, size: float, lifetime: float) -> void:
	var particle: ParticleField.Particle = ParticleField.Particle.new()
	particle.position = point
	particle.velocity = velocity
	particle.color = color
	particle.size = size
	particle.lifetime = lifetime
	particle.gravity = 14.0
	particle.rotation = _random_direction() * PI
	particle.spin = _random_direction() * 12.0
	_chunks.emit(particle)


func _puff(point: Vector3, velocity: Vector3, color: Color, size: float, lifetime: float, growth: float) -> void:
	var particle: ParticleField.Particle = ParticleField.Particle.new()
	particle.position = point
	particle.velocity = velocity
	particle.color = color
	particle.size = size
	particle.lifetime = lifetime
	particle.growth = growth
	particle.drag = 3.0
	particle.rotation = _random_direction() * PI
	_puffs.emit(particle)


func _setup_bullet_holes() -> void:
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(0.09, 0.09)
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = BULLET_HOLE
	material.roughness = 1.0
	_holes.multimesh = MultiMesh.new()
	_holes.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_holes.multimesh.mesh = quad
	_holes.multimesh.instance_count = MAX_BULLET_HOLES
	_holes.multimesh.visible_instance_count = 0
	_holes.material_override = material
	_holes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_holes.custom_aabb = AABB(Vector3.ONE * -100.0, Vector3.ONE * 200.0)
	_holes.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_holes)


func _stamp_hole(point: Vector3, normal: Vector3) -> void:
	var up: Vector3 = Vector3.RIGHT if absf(normal.y) > 0.99 else Vector3.UP
	# A quad faces +Z, so it looks away from the normal.
	var facing: Basis = Basis.looking_at(-normal, up).rotated(normal, randf() * TAU)
	_holes.multimesh.set_instance_transform(_next_hole, Transform3D(facing.scaled(Vector3.ONE * randf_range(0.7, 1.2)), point + normal * 0.006))
	_next_hole = (_next_hole + 1) % MAX_BULLET_HOLES
	_holes.multimesh.visible_instance_count = maxi(_holes.multimesh.visible_instance_count, _next_hole)


static func _random_direction() -> Vector3:
	return Vector3(randfn(0.0, 1.0), randfn(0.0, 1.0), randfn(0.0, 1.0)).normalized()
