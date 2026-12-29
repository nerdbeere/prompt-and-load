class_name Ragdoll
extends SkeletonModifier3D
## Lets a dead character collapse: a handful of points held together by fixed distances, moved by
## gravity and stopped by the world. Purely for show, so every peer runs its own.
## Works in metres, whatever unit the skeleton uses.

const GRAVITY: float = 16.0
const DRAG: float = 0.4
const FRICTION: float = 0.55
const RADIUS: float = 0.09
const ITERATIONS: int = 7
const REST_TIME: float = 4.0
const FORCE: float = 5.5
## Joints never fold up further than this share of the stretched limb.
const MIN_FOLD: float = 0.5
## Faster than this at the moment of death is a glitch or a teleport, not a run or a jump.
const MAX_START_SPEED: float = 14.0
## Everything that is not simulated hangs on these and moves with the torso.
const CARRIERS: Array[String] = ["Root", "Body"]
const TORSO: Array[String] = ["Hips", "Neck", "UpperArm.L", "UpperArm.R", "UpperLeg.L", "UpperLeg.R"]
## Bones that hang on another point: [parent, bone].
const LIMBS: Array[Array] = [
	["Neck", "Head"], ["UpperArm.L", "LowerArm.L"], ["LowerArm.L", "Wrist.L"], ["UpperArm.R", "LowerArm.R"], ["LowerArm.R", "Wrist.R"],
	["UpperLeg.L", "LowerLeg.L"], ["LowerLeg.L", "Foot.L"], ["UpperLeg.R", "LowerLeg.R"], ["LowerLeg.R", "Foot.R"],
]
## Pairs that may come closer, but not too close.
const SPACERS: Array[Array] = [
	["UpperArm.L", "Wrist.L"], ["UpperArm.R", "Wrist.R"], ["UpperLeg.L", "Foot.L"], ["UpperLeg.R", "Foot.R"], ["Hips", "Head"],
]


class Joint:
	var bone: int
	var position: Vector3
	var previous: Vector3
	## In skeleton space, at the moment of death.
	var start_position: Vector3
	var start_basis: Basis


class Link:
	var from: Joint
	var to: Joint
	var length: float
	var is_minimum: bool


var _joints: Dictionary[String, Joint] = {}
var _links: Array[Link] = []
## Bone -> its pose at the moment of death.
var _carriers: Dictionary[int, Transform3D] = {}
var _start_frame: Basis
var _age: float = 0.0


func _ready() -> void:
	active = false
	set_physics_process(false)


## `velocity` is how the character was moving, `push` what the killing shot adds, both in m/s.
func start(velocity: Vector3, push: Vector3) -> void:
	var skeleton: Skeleton3D = get_skeleton()
	_joints.clear()
	_links.clear()
	_age = 0.0
	velocity = velocity.limit_length(MAX_START_SPEED)
	for bone_name: String in CARRIERS:
		var bone: int = skeleton.find_bone(bone_name)
		_carriers[bone] = skeleton.get_bone_global_pose(bone)
	var names: Array[String] = TORSO.duplicate()
	for limb: Array in LIMBS:
		names.append(limb[1])
	var step: float = 1.0 / Engine.physics_ticks_per_second
	for bone_name: String in names:
		var joint: Joint = Joint.new()
		joint.bone = skeleton.find_bone(bone_name)
		var pose: Transform3D = skeleton.get_bone_global_pose(joint.bone)
		joint.start_position = pose.origin
		joint.start_basis = pose.basis
		joint.position = skeleton.global_transform * pose.origin
		# The push hits the upper body, so people topple instead of sliding away.
		var share: float = 1.25 if bone_name in ["Neck", "Head", "UpperArm.L", "UpperArm.R"] else 0.45
		var jitter: Vector3 = Vector3(randf_range(-0.6, 0.6), randf_range(0.0, 0.6), randf_range(-0.6, 0.6))
		joint.previous = joint.position - (velocity + push * share + jitter) * step
		_joints[bone_name] = joint
	for index: int in TORSO.size():
		for other: int in range(index + 1, TORSO.size()):
			_link(TORSO[index], TORSO[other], 1.0, false)
	for limb: Array in LIMBS:
		_link(limb[0], limb[1], 1.0, false)
	for pair: Array in SPACERS:
		_link(pair[0], pair[1], MIN_FOLD if pair[0] != "Hips" else 0.85, true)
	_link("Wrist.L", "Hips", 0.25, true)
	_link("Wrist.R", "Hips", 0.25, true)
	_link("LowerLeg.L", "LowerLeg.R", 0.7, true)
	_start_frame = _get_frame()
	active = true
	set_physics_process(true)


func stop() -> void:
	active = false
	set_physics_process(false)


func _physics_process(delta: float) -> void:
	_age += delta
	if _age > REST_TIME:
		# It lies still from here on; the pose is kept.
		set_physics_process(false)
		return
	var space: PhysicsDirectSpaceState3D = get_skeleton().get_world_3d().direct_space_state
	var damping: float = exp(-DRAG * delta)
	for joint: Joint in _joints.values():
		var velocity: Vector3 = (joint.position - joint.previous) * damping
		joint.previous = joint.position
		joint.position += velocity + Vector3.DOWN * GRAVITY * delta * delta
	for iteration: int in ITERATIONS:
		for link: Link in _links:
			_solve(link)
	for joint: Joint in _joints.values():
		_collide(joint, space)


func _solve(link: Link) -> void:
	var between: Vector3 = link.to.position - link.from.position
	var distance: float = between.length()
	if distance < 0.0001 or (link.is_minimum and distance >= link.length):
		return
	var correction: Vector3 = between * (0.5 * (distance - link.length) / distance)
	link.from.position += correction
	link.to.position -= correction


func _collide(joint: Joint, space: PhysicsDirectSpaceState3D) -> void:
	var motion: Vector3 = joint.position - joint.previous
	if motion.is_zero_approx():
		return
	var reach: Vector3 = motion.normalized() * RADIUS
	var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(joint.previous, joint.position + reach, ShotSimulator.WORLD_LAYER))
	if hit.is_empty():
		# Sliding along the ground: the ray above runs parallel to it.
		hit = space.intersect_ray(PhysicsRayQueryParameters3D.create(joint.position + Vector3.UP * 0.3, joint.position + Vector3.DOWN * RADIUS, ShotSimulator.WORLD_LAYER))
		if hit.is_empty():
			return
	var normal: Vector3 = hit["normal"]
	joint.position = hit["position"] + normal * RADIUS
	joint.previous = joint.position - motion.slide(normal) * FRICTION


func _process_modification_with_delta(_delta: float) -> void:
	if _joints.is_empty():
		return
	var skeleton: Skeleton3D = get_skeleton()
	var to_skeleton: Transform3D = skeleton.global_transform.affine_inverse()
	var turn: Basis = _get_frame() * _start_frame.inverse()
	var hips: Joint = _joints["Hips"]
	var torso: Transform3D = Transform3D(turn, to_skeleton * hips.position - turn * hips.start_position)
	for bone: int in _carriers:
		skeleton.set_bone_global_pose(bone, torso * _carriers[bone])
	skeleton.set_bone_global_pose(hips.bone, Transform3D(turn * hips.start_basis, to_skeleton * hips.position))
	for limb: Array in LIMBS:
		var from: Joint = _joints[limb[0]]
		var to: Joint = _joints[limb[1]]
		var before: Vector3 = (turn * (to.start_position - from.start_position)).normalized()
		var now: Vector3 = (to_skeleton.basis * (to.position - from.position)).normalized()
		var swing: Basis = Basis(Quaternion(before, now)) * turn
		skeleton.set_bone_global_pose(from.bone, Transform3D(swing * from.start_basis, to_skeleton * from.position))
		# Hands, feet and the head follow the limb they hang on.
		skeleton.set_bone_global_pose(to.bone, Transform3D(swing * to.start_basis, to_skeleton * to.position))


## How the torso is turned, in skeleton space.
func _get_frame() -> Basis:
	var to_skeleton: Basis = get_skeleton().global_basis.inverse()
	var up: Vector3 = (to_skeleton * (_joints["Neck"].position - _joints["Hips"].position)).normalized()
	var side: Vector3 = to_skeleton * (_joints["UpperArm.R"].position - _joints["UpperArm.L"].position)
	var forward: Vector3 = side.cross(up).normalized()
	return Basis(up.cross(forward), up, forward)


func _link(from: String, to: String, share: float, is_minimum: bool) -> void:
	var link: Link = Link.new()
	link.from = _joints[from]
	link.to = _joints[to]
	link.length = link.from.position.distance_to(link.to.position) * share
	link.is_minimum = is_minimum
	if is_minimum and from.begins_with("Upper"):
		# Measured along the limb, because it may be bent when the character dies.
		var middle: String = from.replace("Upper", "Lower")
		link.length = (_joints[from].position.distance_to(_joints[middle].position) + _joints[middle].position.distance_to(_joints[to].position)) * share
	_links.append(link)
