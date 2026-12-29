class_name ArenaEffects
extends Node3D
## Impacts, explosions, casings and bullet holes: low-poly chunks and puffs in the pack's palette.

const DUST: Color = Color("c9bfa6")
const SPARK: Color = Color("ffd27a")
const HIT_PUFF: Color = Color("f4ead5")
const SMOKE: Color = Color("5a5650")
const GOLD: Color = Color("ffc531")
const CONFETTI: Array[Color] = [Color("e5383b"), Color("ffd60a"), Color("3a86ff"), Color("38b000"), Color("ff5fa2"), Color("f4ead5")]
const BRASS: Color = Color("c79a45")
const BULLET_HOLE: Color = Color("2b2926")
const MAX_BULLET_HOLES: int = 160
const EXPLOSION_LIGHTS: int = 5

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
	_chunks.setup(BoxMesh.new(), chunk_material, 900, false)
	add_child(_chunks)

	var puff_mesh: SphereMesh = SphereMesh.new()
	puff_mesh.radial_segments = 7
	puff_mesh.rings = 3
	var puff_material: StandardMaterial3D = StandardMaterial3D.new()
	puff_material.vertex_color_use_as_albedo = true
	puff_material.vertex_color_is_srgb = true
	puff_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_puffs.setup(puff_mesh, puff_material, 420, true)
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


func impact_world(point: Vector3, normal: Vector3, color: Color) -> void:
	_puff(point + normal * 0.05, normal * 0.7, Color(DUST.lerp(color, 0.35), 0.55), 0.09, 0.35, 5.0)
	for index: int in 4:
		_chunk(point, (normal + _random_direction() * 0.7) * randf_range(1.5, 4.0), DUST.darkened(randf() * 0.35), randf_range(0.02, 0.045), 0.6)
	_chunk(point, (normal + _random_direction() * 0.5) * 6.0, color, 0.025, 0.2)
	_stamp_hole(point, normal)
	Sfx.play_at(&"impact_world", point, -8.0)


func impact_body(point: Vector3, normal: Vector3, color: Color) -> void:
	_puff(point, normal * 0.5, Color(HIT_PUFF, 0.8), 0.1, 0.22, 7.0)
	for index: int in 5:
		_chunk(point, (normal + _random_direction()) * randf_range(1.5, 3.5), HIT_PUFF.lerp(color, 0.6), randf_range(0.02, 0.04), 0.45)
	Sfx.play_at(&"impact_body", point, -4.0)


## A hit on the head: a gold star burst, brighter and louder than a body hit.
func impact_head(point: Vector3) -> void:
	_puff(point, Vector3.ZERO, Color(1.0, 0.92, 0.55, 0.95), 0.16, 0.12, 9.0)
	for index: int in 14:
		_chunk(point, _random_direction() * randf_range(3.0, 7.0), GOLD if index % 3 else Color.WHITE, randf_range(0.025, 0.05), 0.5)
	Sfx.play_at(&"impact_body", point, 0.0, 1.5)


## The head is gone and confetti is what is left of it.
func head_pop(point: Vector3) -> void:
	_puff(point, Vector3.UP, Color(1.0, 0.95, 0.8, 0.9), 0.3, 0.2, 6.0)
	for index: int in 40:
		var direction: Vector3 = (_random_direction() + Vector3.UP * 1.1) * randf_range(2.0, 6.5)
		_chunk(point, direction, CONFETTI.pick_random(), randf_range(0.03, 0.07), randf_range(0.8, 1.5))
	Sfx.play_at(&"head_pop", point, 4.0)


## Where a beam burns into something.
func beam_end(point: Vector3, color: Color) -> void:
	_puff(point, Vector3.ZERO, Color(color, 0.8), 0.14, 0.1, 1.0)
	_puff(point, Vector3.ZERO, Color(1.0, 1.0, 1.0, 0.95), 0.07, 0.08, 1.0)


func bounce(point: Vector3, direction: Vector3) -> void:
	for index: int in 4:
		_chunk(point, (direction + _random_direction() * 0.6) * randf_range(2.0, 5.0), SPARK, 0.022, 0.25)
	Sfx.play_at(&"ricochet", point, -6.0)


func lightning(from: Vector3, to: Vector3) -> void:
	var length: float = from.distance_to(to)
	var steps: int = clampi(roundi(length * 2.5), 3, 24)
	for index: int in steps + 1:
		var jitter: Vector3 = _random_direction() * 0.16 * sin(PI * index / steps)
		var point: Vector3 = from.lerp(to, float(index) / steps) + jitter
		_puff(point, Vector3.ZERO, Color(1.0, 0.97, 0.45, 0.95), 0.09, randf_range(0.12, 0.24), 1.0)
	Sfx.play_at(&"zap", to, -2.0)


## Swallows light and dust until it bursts.
func black_hole(center: Vector3, duration: float) -> void:
	_puff(center, Vector3.ZERO, Color(0.03, 0.0, 0.07, 1.0), 0.9, duration, 0.5)
	_puff(center, Vector3.ZERO, Color(0.45, 0.1, 0.8, 0.4), 1.5, duration, 0.3)
	Sfx.play_at(&"black_hole", center, 4.0)
	var tween: Tween = create_tween().set_loops(int(duration / 0.05))
	tween.tween_callback(func() -> void:
		var offset: Vector3 = _random_direction() * randf_range(2.0, 4.0)
		var inward: Vector3 = -offset * 2.6 + offset.cross(Vector3.UP) * 1.2
		_streak(center + offset, inward, Color("b465ff"), 0.05, 0.38))
	tween.tween_interval(0.05)


## Flames, frost and drips on somebody who is under an element.
func status_particle(point: Vector3, flag: int) -> void:
	var offset: Vector3 = Vector3(randf_range(-0.3, 0.3), randf_range(0.2, 1.7), randf_range(-0.3, 0.3))
	match flag:
		StatusEffects.Flag.BURNING:
			_puff(point + offset, Vector3.UP * 1.8, Color(1.0, randf_range(0.35, 0.7), 0.1, 0.85), 0.13, 0.4, -1.5)
		StatusEffects.Flag.CORRODED:
			_streak(point + offset, Vector3.DOWN * 0.8, Color("8ce63c"), 0.045, 0.5)
		StatusEffects.Flag.SHOCKED:
			_puff(point + offset, Vector3.ZERO, Color(1.0, 0.95, 0.4, 0.95), 0.05, 0.1, 2.0)
		StatusEffects.Flag.SLOWED, StatusEffects.Flag.FROZEN:
			_streak(point + offset, Vector3.DOWN * 0.3, Color("c8f2ff"), 0.04, 0.6)
		StatusEffects.Flag.SLAGGED:
			_puff(point + offset, Vector3.UP * 0.5, Color(0.7, 0.35, 1.0, 0.6), 0.08, 0.5, 0.5)


## One lick of fire on burning ground.
func flame(point: Vector3) -> void:
	_puff(point, Vector3.UP * randf_range(1.2, 2.4), Color(1.0, randf_range(0.3, 0.65), 0.08, 0.85), randf_range(0.3, 0.6), randf_range(0.35, 0.6), -1.2)


func explosion(point: Vector3, radius: float, tint: Color) -> void:
	_puff(point, Vector3.ZERO, Color(1.0, 0.93, 0.72, 0.95), radius * 0.55, 0.13, 9.0)
	for index: int in 9:
		var direction: Vector3 = _random_direction()
		_puff(point + direction * radius * 0.2, direction * radius * 2.0, Color(Color("e8743b").lerp(tint, 0.6), 0.9), radius * randf_range(0.22, 0.36), randf_range(0.2, 0.35), 2.0)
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


## One brick of a wall falls apart, away from `source`.
func crumble(center: Vector3, size: Vector3, color: Color, source: Vector3) -> void:
	var away: Vector3 = source.direction_to(center)
	_puff(center, away * 0.8, Color(DUST.lerp(color, 0.5), 0.6), size.length() * 0.32, randf_range(0.4, 0.8), 1.8)
	for index: int in 6:
		var offset: Vector3 = Vector3(randf_range(-0.5, 0.5), randf_range(-0.5, 0.5), randf_range(-0.5, 0.5)) * size
		_chunk(center + offset, away * randf_range(0.5, 4.0) + _random_direction() * 1.6 + Vector3.UP * randf_range(0.0, 2.0), color.darkened(randf() * 0.3), randf_range(0.05, 0.14), randf_range(0.7, 1.3))


## The wall behind them is gone.
func clear_bullet_holes(center: Vector3, radius: float) -> void:
	for index: int in _holes.multimesh.visible_instance_count:
		if _holes.multimesh.get_instance_transform(index).origin.distance_squared_to(center) < radius * radius:
			_holes.multimesh.set_instance_transform(index, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3.DOWN * 50.0))


func projectile_trail(point: Vector3, color: Color, size: float) -> void:
	_puff(point, _random_direction() * 0.3, Color(color, 0.45), 0.08 * minf(size, 3.0), 0.4, 2.0)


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


## Like a chunk, but weightless.
func _streak(point: Vector3, velocity: Vector3, color: Color, size: float, lifetime: float) -> void:
	var particle: ParticleField.Particle = ParticleField.Particle.new()
	particle.position = point
	particle.velocity = velocity
	particle.color = color
	particle.size = size
	particle.lifetime = lifetime
	particle.rotation = _random_direction() * PI
	_chunks.emit(particle)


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
