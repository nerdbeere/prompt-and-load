class_name ParticleField
extends MultiMeshInstance3D
## Simple particles in one draw call. Everything is allocated up front.


class Particle:
	var position: Vector3
	var velocity: Vector3
	var color: Color
	var size: float
	## Size change per second, relative to `size`.
	var growth: float = 0.0
	var lifetime: float = 0.5
	var gravity: float = 0.0
	var drag: float = 0.0
	## Below this height the particle bounces; -INF never does.
	var floor_height: float = -INF
	var stretch: Vector3 = Vector3.ONE
	var spin: Vector3 = Vector3.ZERO
	var rotation: Vector3 = Vector3.ZERO
	var age: float = 0.0


var _particles: Array[Particle] = []
var _fades: bool = false


## `fades` lowers alpha over the lifetime; otherwise particles shrink away at the end.
func setup(mesh: Mesh, material: Material, capacity: int, fades: bool) -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_fades = fades
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = mesh
	multimesh.instance_count = capacity
	multimesh.visible_instance_count = 0
	material_override = material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3.ONE * -100.0, Vector3.ONE * 200.0)


func emit(particle: Particle) -> void:
	if _particles.size() >= multimesh.instance_count:
		_particles.pop_front()
	_particles.append(particle)


func _process(delta: float) -> void:
	for index: int in range(_particles.size() - 1, -1, -1):
		_particles[index].age += delta
		if _particles[index].age >= _particles[index].lifetime:
			_particles[index] = _particles[-1]
			_particles.pop_back()
	multimesh.visible_instance_count = _particles.size()
	for index: int in _particles.size():
		_step(_particles[index], delta)
		_draw_particle(index, _particles[index])


func _step(particle: Particle, delta: float) -> void:
	particle.velocity.y -= particle.gravity * delta
	particle.velocity *= exp(-particle.drag * delta)
	particle.position += particle.velocity * delta
	particle.rotation += particle.spin * delta
	if particle.position.y < particle.floor_height and particle.velocity.y < 0.0:
		particle.position.y = particle.floor_height
		particle.velocity = Vector3(particle.velocity.x * 0.5, -particle.velocity.y * 0.35, particle.velocity.z * 0.5)
		particle.spin *= 0.5


func _draw_particle(index: int, particle: Particle) -> void:
	var progress: float = particle.age / particle.lifetime
	var size: float = particle.size * (1.0 + particle.growth * particle.age)
	var color: Color = particle.color
	if _fades:
		color.a *= 1.0 - progress
	else:
		size *= clampf((1.0 - progress) * 4.0, 0.001, 1.0)
	var orientation: Basis = Basis.from_euler(particle.rotation).scaled_local(particle.stretch * size)
	multimesh.set_instance_transform(index, Transform3D(orientation, particle.position))
	multimesh.set_instance_color(index, color)
