class_name ArmIk
extends SkeletonModifier3D
## Puts both hands of a Quaternius character onto the weapon it holds.
## The hand poses come from the pack's own pistol grip; the left one is its mirror image.

## Which way the elbows point, as seen by the character.
const RIGHT_ELBOW: Vector3 = Vector3(-0.55, -1.0, -0.25)
const LEFT_ELBOW: Vector3 = Vector3(0.45, -1.0, -0.1)
const FINGERS: Array[String] = ["Index", "Middle", "Ring", "Pinky", "Thumb"]
## Turns the mirrored left hand from "holding a pistol" to "palm up under the handguard".
const SUPPORT_ROLL: float = 1.2
const PALM_BELOW: Vector3 = Vector3(-0.012, -0.012, 0.0)

var animator: WeaponAnimator

## Wrist orientation and palm centre relative to a gun held in the right hand.
var _right_wrist: Basis
var _left_wrist: Basis
var _right_palm: Vector3
var _left_palm: Vector3
## Turns directions as the character sees them into skeleton space, which differs between the packs,
## as does the unit: metres for the men, centimetres for the women.
var _to_skeleton: Basis
var _left_fingers: Dictionary[int, Quaternion] = {}


## The skeleton must be in the pack's aiming pose at this moment. `model` is the character's root.
func learn_grip(skeleton: Skeleton3D, model: Node3D) -> void:
	_to_skeleton = (skeleton.global_basis.inverse() * model.global_basis).orthonormalized()
	# The pack's characters aim along +Z, guns point along -Z.
	var gun: Basis = _to_skeleton * Basis(Vector3.UP, PI)
	var wrist: Transform3D = skeleton.get_bone_global_pose(skeleton.find_bone("Wrist.R"))
	_right_wrist = (gun.inverse() * wrist.basis).orthonormalized()
	var palm: Vector3 = Vector3.ZERO
	for bone: String in ["Middle1.R", "Middle3.R", "Thumb2.R"]:
		palm += skeleton.get_bone_global_pose(skeleton.find_bone(bone)).origin / 3.0
	_right_palm = wrist.affine_inverse() * palm
	var mirror: Basis = Basis.from_scale(Vector3(-1.0, 1.0, 1.0))
	_left_wrist = mirror * _right_wrist * mirror
	_left_palm = mirror * _right_palm
	for finger: String in FINGERS:
		for joint: int in range(1, 5):
			var right: int = skeleton.find_bone("%s%d.R" % [finger, joint])
			var left: int = skeleton.find_bone("%s%d.L" % [finger, joint])
			if right >= 0 and left >= 0:
				var curl: Quaternion = skeleton.get_bone_pose_rotation(right)
				_left_fingers[left] = Quaternion(curl.x, -curl.y, -curl.z, curl.w)


func _process_modification_with_delta(_delta: float) -> void:
	if animator == null or not animator.is_equipped():
		return
	var skeleton: Skeleton3D = get_skeleton()
	var to_skeleton: Transform3D = skeleton.global_transform.affine_inverse()
	var grip: Transform3D = to_skeleton * animator.get_grip_transform()
	var support: Transform3D = to_skeleton * animator.get_support_transform()
	_place_hand(skeleton, ".R", grip, _right_wrist, _right_palm, RIGHT_ELBOW)
	if not animator.uses_left_hand():
		return
	var left_wrist: Basis = _left_wrist
	if animator.is_support_below():
		left_wrist = Basis(Vector3.BACK, SUPPORT_ROLL) * _left_wrist
		# The gun rests on the palm instead of running through the fist.
		support = support.translated_local(PALM_BELOW)
	_place_hand(skeleton, ".L", support, left_wrist, _left_palm, LEFT_ELBOW)
	for bone: int in _left_fingers:
		skeleton.set_bone_pose_rotation(bone, _left_fingers[bone])


## Analytic two-bone solve, all in skeleton space.
func _place_hand(skeleton: Skeleton3D, side: String, target: Transform3D, wrist_in_gun: Basis, palm: Vector3, elbow_hint: Vector3) -> void:
	var upper: int = skeleton.find_bone("UpperArm" + side)
	var lower: int = skeleton.find_bone("LowerArm" + side)
	var wrist: int = skeleton.find_bone("Wrist" + side)
	var wrist_basis: Basis = target.basis.orthonormalized() * wrist_in_gun
	var wrist_position: Vector3 = target.origin - wrist_basis * palm

	var shoulder: Vector3 = skeleton.get_bone_global_pose(upper).origin
	var upper_length: float = skeleton.get_bone_rest(lower).origin.length()
	var lower_length: float = skeleton.get_bone_rest(wrist).origin.length()
	var reach: Vector3 = wrist_position - shoulder
	var distance: float = clampf(reach.length(), absf(upper_length - lower_length) * 1.05, (upper_length + lower_length) * 0.995)
	var direction: Vector3 = reach.normalized()
	var hint: Vector3 = _to_skeleton * elbow_hint
	var bend: Vector3 = (hint - direction * direction.dot(hint)).normalized()
	var along: float = (upper_length * upper_length + distance * distance - lower_length * lower_length) / (2.0 * distance)
	var elbow: Vector3 = shoulder + direction * along + bend * sqrt(maxf(upper_length * upper_length - along * along, 0.0))

	_point_bone(skeleton, upper, lower, elbow)
	_point_bone(skeleton, lower, wrist, shoulder + direction * distance)
	var wrist_pose: Transform3D = skeleton.get_bone_global_pose(wrist)
	skeleton.set_bone_global_pose(wrist, Transform3D(wrist_basis, wrist_pose.origin))


## Swings `bone` so that its child ends up in the direction of `target`.
static func _point_bone(skeleton: Skeleton3D, bone: int, child: int, target: Vector3) -> void:
	var pose: Transform3D = skeleton.get_bone_global_pose(bone)
	var current: Vector3 = pose.origin.direction_to(skeleton.get_bone_global_pose(child).origin)
	var swing: Quaternion = Quaternion(current, pose.origin.direction_to(target))
	skeleton.set_bone_global_pose(bone, Transform3D(Basis(swing) * pose.basis, pose.origin))
