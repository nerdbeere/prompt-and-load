class_name ViewmodelArms
extends Node3D
## First-person arms, cut out of the player's own character so the sleeves match.

const ARM_BONES: Array[String] = ["UpperArm", "LowerArm", "Wrist", "Index", "Middle", "Ring", "Pinky", "Thumb"]


func build(character_scene: PackedScene, animator: WeaponAnimator) -> void:
	var model: Node3D = character_scene.instantiate()
	model.rotation.y = PI
	add_child(model)
	var skeleton: Skeleton3D = model.find_children("*", "Skeleton3D")[0]
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D"):
		if part.name.ends_with("_Body"):
			part.mesh = _cut_arms(part.mesh, part.skin, skeleton)
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			part.extra_cull_margin = 10.0
			for surface: int in part.mesh.get_surface_count():
				WeaponView.make_viewmodel(part, surface)
		else:
			part.queue_free()
	var animation_player: AnimationPlayer = model.find_children("*", "AnimationPlayer")[0]
	animation_player.play(CharacterView.AIM_CLIP)
	animation_player.advance(0.0)
	animation_player.pause()
	var ik: ArmIk = ArmIk.new()
	ik.learn_grip(skeleton, model)
	ik.animator = animator
	skeleton.add_child(ik)


## Keeps only the triangles whose vertices all follow an arm bone.
static func _cut_arms(mesh: Mesh, skin: Skin, skeleton: Skeleton3D) -> ArrayMesh:
	var is_arm: Array[bool] = []
	for bind: int in skin.get_bind_count():
		var bone_name: String = skin.get_bind_name(bind)
		if bone_name.is_empty():
			bone_name = skeleton.get_bone_name(skin.get_bind_bone(bind))
		is_arm.append(ARM_BONES.any(func(prefix: String) -> bool: return bone_name.begins_with(prefix)))

	var arms: ArrayMesh = ArrayMesh.new()
	for surface: int in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(surface)
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var vertex_count: int = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var influences: int = bones.size() / vertex_count
		var on_arm: Array[bool] = []
		for vertex: int in vertex_count:
			var arm_weight: float = 0.0
			for slot: int in range(vertex * influences, (vertex + 1) * influences):
				if is_arm[bones[slot]]:
					arm_weight += weights[slot]
			on_arm.append(arm_weight > 0.5)
		var kept: PackedInt32Array = []
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for corner: int in range(0, indices.size(), 3):
			if on_arm[indices[corner]] and on_arm[indices[corner + 1]] and on_arm[indices[corner + 2]]:
				kept.append_array(indices.slice(corner, corner + 3))
		if kept.is_empty():
			continue
		arrays[Mesh.ARRAY_INDEX] = kept
		var flags: int = Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if influences == 8 else 0
		arms.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
		arms.surface_set_material(arms.get_surface_count() - 1, mesh.surface_get_material(surface))
	return arms
