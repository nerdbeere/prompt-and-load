class_name CrouchPose
extends SkeletonModifier3D
## Lowers a character's body and folds its legs, on top of whatever the legs are doing. The packs
## have no crouching clips. The feet hang on the root bone, so they stay where the clip puts them.

const LEAN: float = 0.35
## Which way the knees point, as seen by the character; mirrored for the right one.
const KNEE: Vector3 = Vector3(0.35, 0.0, 1.0)

## Metres to come down.
var drop: float = 0.0

## Turns directions as the character sees them into skeleton space; see ArmIk.
var _to_skeleton: Basis


func learn(skeleton: Skeleton3D, model: Node3D) -> void:
	_to_skeleton = (skeleton.global_basis.inverse() * model.global_basis).orthonormalized()


func _process_modification_with_delta(_delta: float) -> void:
	if drop < 0.005:
		return
	var skeleton: Skeleton3D = get_skeleton()
	var body: int = skeleton.find_bone("Body")
	var shins: Array[Vector3] = []
	var shin_bases: Array[Basis] = []
	for side: String in [".L", ".R"]:
		var shin: Transform3D = skeleton.get_bone_global_pose(skeleton.find_bone("LowerLeg" + side))
		shins.append(shin.origin.direction_to(skeleton.get_bone_global_pose(skeleton.find_bone("Foot" + side)).origin))
		shin_bases.append(shin.basis)
	var pose: Transform3D = skeleton.get_bone_global_pose(body)
	pose.origin += skeleton.global_basis.inverse() * (Vector3.DOWN * drop)
	pose.basis = Basis((_to_skeleton * Vector3.RIGHT).normalized(), LEAN * drop / Player.CROUCH_DROP) * pose.basis
	skeleton.set_bone_global_pose(body, pose)
	_fold_leg(skeleton, ".L", 1.0, shins[0], shin_bases[0])
	_fold_leg(skeleton, ".R", -1.0, shins[1], shin_bases[1])


func _fold_leg(skeleton: Skeleton3D, side: String, mirror: float, shin_direction: Vector3, shin_basis: Basis) -> void:
	var thigh: int = skeleton.find_bone("UpperLeg" + side)
	var shin: int = skeleton.find_bone("LowerLeg" + side)
	var foot: int = skeleton.find_bone("Foot" + side)
	var hip: Vector3 = skeleton.get_bone_global_pose(thigh).origin
	var ankle: Vector3 = skeleton.get_bone_global_pose(foot).origin
	var knee_rest: Vector3 = skeleton.get_bone_global_rest(shin).origin
	var thigh_length: float = skeleton.get_bone_global_rest(thigh).origin.distance_to(knee_rest)
	var shin_length: float = knee_rest.distance_to(skeleton.get_bone_global_rest(foot).origin)
	var distance: float = clampf(hip.distance_to(ankle), absf(thigh_length - shin_length) * 1.05, (thigh_length + shin_length) * 0.995)
	var direction: Vector3 = hip.direction_to(ankle)
	var hint: Vector3 = _to_skeleton * Vector3(KNEE.x * mirror, KNEE.y, KNEE.z)
	var bend: Vector3 = (hint - direction * direction.dot(hint)).normalized()
	var along: float = (thigh_length * thigh_length + distance * distance - shin_length * shin_length) / (2.0 * distance)
	var knee: Vector3 = hip + direction * along + bend * sqrt(maxf(thigh_length * thigh_length - along * along, 0.0))
	ArmIk._point_bone(skeleton, thigh, shin, knee)
	var pose: Transform3D = skeleton.get_bone_global_pose(shin)
	var swing: Basis = Basis(Quaternion(shin_direction, pose.origin.direction_to(ankle)))
	skeleton.set_bone_global_pose(shin, Transform3D(swing * shin_basis, pose.origin))
