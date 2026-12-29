class_name CharacterView
extends Node3D
## Third-person body: a Quaternius character that runs with its legs while its arms keep aiming.

const AIM_CLIP: String = "Idle_Gun_Pointing"
const STATUS_TINTS: Dictionary[int, Color] = {
	StatusEffects.Flag.FROZEN: Color(0.6, 0.92, 1.0, 0.75), StatusEffects.Flag.BURNING: Color(1.0, 0.4, 0.1, 0.35),
	StatusEffects.Flag.SLAGGED: Color(0.65, 0.3, 1.0, 0.4), StatusEffects.Flag.CORRODED: Color(0.5, 0.95, 0.2, 0.32),
	StatusEffects.Flag.SHOCKED: Color(1.0, 0.95, 0.4, 0.3), StatusEffects.Flag.SLOWED: Color(0.55, 0.85, 1.0, 0.3),
}
## Blend space position (right, forward) -> clip.
const LOCOMOTION: Dictionary[Vector2, String] = {
	Vector2(0, 0): AIM_CLIP,
	Vector2(0, 1): "Run",
	Vector2(0, -1): "Run_Back",
	Vector2(-1, 0): "Run_Left",
	Vector2(1, 0): "Run_Right",
}
const FULL_RUN_SPEED: float = 5.0
const BLEND_RATE: float = 12.0
const FLASH_TIME: float = 0.09
const OVERLAY_SHADER: Shader = preload("res://resources/shaders/body_overlay.gdshader")
const TEAM_FILL: float = 0.42
const FLASH_COLOR: Color = Color(1.0, 0.95, 0.85, 0.65)

var _skeleton: Skeleton3D
var _animation_player: AnimationPlayer
var _tree: AnimationTree
var _ik: ArmIk = ArmIk.new()
var _crouch: CrouchPose = CrouchPose.new()
var _ragdoll: Ragdoll = Ragdoll.new()
var _overlay: ShaderMaterial = ShaderMaterial.new()
var _flash_tween: Tween
## In a team match the body belongs to the team; effects must not be mistaken for a team colour.
var _has_team: bool = false
var _head: MeshInstance3D
var _run_blend: Vector2 = Vector2.ZERO


func build(character_scene: PackedScene, animator: WeaponAnimator) -> void:
	var model: Node3D = character_scene.instantiate()
	# The pack's characters look along +Z.
	model.rotation.y = PI
	add_child(model)
	_skeleton = model.find_children("*", "Skeleton3D")[0]
	_animation_player = model.find_children("*", "AnimationPlayer")[0]
	for part: MeshInstance3D in _skeleton.find_children("*", "MeshInstance3D"):
		# Some characters ship with a pistol or sword in hand; the ladder weapon replaces it.
		if part.name in ["Pistol", "Sword"]:
			part.visible = false
		elif part.name.ends_with("_Head"):
			_head = part
	for clip: String in LOCOMOTION.values():
		_animation_player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_animation_player.play(AIM_CLIP)
	_animation_player.advance(0.0)
	_ik.learn_grip(_skeleton, model)
	_ik.animator = animator
	_crouch.learn(_skeleton, model)
	# Before the arms, which reach for the gun from wherever the shoulders end up.
	_skeleton.add_child(_crouch)
	_skeleton.add_child(_ik)
	_skeleton.add_child(_ragdoll)
	_build_animation_tree(model)

	_overlay.shader = OVERLAY_SHADER
	# A parameter has to have a value before it can be animated.
	_overlay.set_shader_parameter("flash", Color.TRANSPARENT)
	for part: MeshInstance3D in _skeleton.find_children("*", "MeshInstance3D"):
		part.material_overlay = _overlay
		# A falling body leaves the bounds of its standing self.
		part.extra_cull_margin = 4.0


## `drop` is how far a crouching character comes down, in metres.
func update_pose(delta: float, local_velocity: Vector3, drop: float) -> void:
	_crouch.drop = drop
	var target: Vector2 = Vector2(local_velocity.x, -local_velocity.z) / FULL_RUN_SPEED
	_run_blend = _run_blend.lerp(target.limit_length(1.0), 1.0 - exp(-BLEND_RATE * delta))
	_tree.set("parameters/locomotion/blend_position", _run_blend)


## A short bright flash, so hits read from across the arena.
func flash() -> void:
	if _flash_tween != null:
		_flash_tween.kill()
	_flash_tween = create_tween()
	_flash_tween.tween_property(_overlay, "shader_parameter/flash", Color(FLASH_COLOR, 0.0), FLASH_TIME).from(FLASH_COLOR)


func set_team_color(color: Color) -> void:
	_has_team = true
	_overlay.set_shader_parameter("tint", Color(color, TEAM_FILL))
	_overlay.set_shader_parameter("rim", color)


func show_status(flags: int) -> void:
	if _has_team:
		return
	var tint: Color = Color.TRANSPARENT
	for flag: int in STATUS_TINTS:
		if flags & flag:
			tint = STATUS_TINTS[flag]
			break
	_overlay.set_shader_parameter("tint", tint)


## Until the next respawn.
func pop_head() -> void:
	if _head != null:
		_head.visible = false


func set_alive(alive: bool) -> void:
	if alive:
		_ragdoll.stop()
		if _head != null:
			_head.visible = true
	_tree.active = alive
	_ik.active = alive
	_crouch.active = alive


## Drops the body where it stands. See Ragdoll.start.
func collapse(velocity: Vector3, push: Vector3) -> void:
	_ragdoll.start(velocity, push)


func _build_animation_tree(model: Node3D) -> void:
	var locomotion: AnimationNodeBlendSpace2D = AnimationNodeBlendSpace2D.new()
	for blend_position: Vector2 in LOCOMOTION:
		locomotion.add_blend_point(_create_clip_node(LOCOMOTION[blend_position]), blend_position, -1, LOCOMOTION[blend_position])

	var aim: AnimationNodeBlend2 = AnimationNodeBlend2.new()
	aim.filter_enabled = true
	var skeleton_path: String = str(model.get_path_to(_skeleton))
	for bone: int in _collect_bones(_skeleton.find_bone("Torso")):
		aim.set_filter_path(NodePath("%s:%s" % [skeleton_path, _skeleton.get_bone_name(bone)]), true)

	var blend_tree: AnimationNodeBlendTree = AnimationNodeBlendTree.new()
	blend_tree.add_node(&"locomotion", locomotion)
	blend_tree.add_node(&"aim_pose", _create_clip_node(AIM_CLIP))
	blend_tree.add_node(&"aim", aim)
	blend_tree.connect_node(&"aim", 0, &"locomotion")
	blend_tree.connect_node(&"aim", 1, &"aim_pose")
	blend_tree.connect_node(&"output", 0, &"aim")

	_tree = AnimationTree.new()
	_tree.tree_root = blend_tree
	model.add_child(_tree)
	_tree.anim_player = _tree.get_path_to(_animation_player)
	_tree.set("parameters/aim/blend_amount", 1.0)
	_tree.active = true


func _collect_bones(root: int) -> PackedInt32Array:
	var bones: PackedInt32Array = [root]
	for child: int in _skeleton.get_bone_children(root):
		bones.append_array(_collect_bones(child))
	return bones


static func _create_clip_node(clip: String) -> AnimationNodeAnimation:
	var node: AnimationNodeAnimation = AnimationNodeAnimation.new()
	node.animation = clip
	return node
