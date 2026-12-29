class_name CharacterView
extends Node3D
## Third-person body: a Quaternius character that runs with its legs while its arms keep aiming.

const AIM_CLIP: String = "Idle_Gun_Pointing"
const DEATH_CLIP: String = "Death"
## Blend space position (right, forward) -> clip.
const LOCOMOTION: Dictionary[Vector2, String] = {
	Vector2(0, 0): AIM_CLIP,
	Vector2(0, 1): "Run",
	Vector2(0, -1): "Run_Back",
	Vector2(-1, 0): "Run_Left",
	Vector2(1, 0): "Run_Right",
}
const FULL_RUN_SPEED: float = 6.0
const BLEND_RATE: float = 12.0
const FLASH_TIME: float = 0.09
const FLASH_COLOR: Color = Color(1.0, 0.95, 0.85, 0.65)

var _skeleton: Skeleton3D
var _animation_player: AnimationPlayer
var _tree: AnimationTree
var _ik: ArmIk = ArmIk.new()
var _flash_material: StandardMaterial3D = StandardMaterial3D.new()
var _flash_tween: Tween
var _run_blend: Vector2 = Vector2.ZERO


func build(character_scene: PackedScene, animator: WeaponAnimator) -> void:
	var model: Node3D = character_scene.instantiate()
	# The pack's characters look along +Z.
	model.rotation.y = PI
	add_child(model)
	_skeleton = model.find_children("*", "Skeleton3D")[0]
	_animation_player = model.find_children("*", "AnimationPlayer")[0]
	# Some characters ship with a pistol in hand; the ladder weapon replaces it.
	var built_in_pistol: MeshInstance3D = _skeleton.get_node_or_null("Pistol")
	if built_in_pistol != null:
		built_in_pistol.visible = false
	for clip: String in LOCOMOTION.values():
		_animation_player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_animation_player.play(AIM_CLIP)
	_animation_player.advance(0.0)
	_ik.learn_grip(_skeleton)
	_ik.animator = animator
	_skeleton.add_child(_ik)
	_build_animation_tree(model)

	_flash_material.albedo_color = Color.TRANSPARENT
	_flash_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for part: MeshInstance3D in _skeleton.find_children("*", "MeshInstance3D"):
		part.material_overlay = _flash_material


func update_pose(delta: float, local_velocity: Vector3) -> void:
	var target: Vector2 = Vector2(local_velocity.x, -local_velocity.z) / FULL_RUN_SPEED
	_run_blend = _run_blend.lerp(target.limit_length(1.0), 1.0 - exp(-BLEND_RATE * delta))
	_tree.set("parameters/locomotion/blend_position", _run_blend)


## A short bright flash, so hits read from across the arena.
func flash() -> void:
	if _flash_tween != null:
		_flash_tween.kill()
	_flash_material.albedo_color = FLASH_COLOR
	_flash_tween = create_tween()
	_flash_tween.tween_property(_flash_material, "albedo_color:a", 0.0, FLASH_TIME)


func set_alive(alive: bool) -> void:
	_tree.active = alive
	_ik.active = alive
	if not alive:
		_animation_player.play(DEATH_CLIP)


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
