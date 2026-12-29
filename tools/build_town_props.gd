extends SceneTree
## Turns the raw town and nature models into props the arena can place: real-world size, standing
## on their origin, few materials, detail levels and collision.
##
## Run after changing art_source or tools/town_props.json, then import once in the editor:
##   godot --headless --path . -s tools/build_town_props.gd

const CONFIG: String = "res://tools/town_props.json"
const SOURCE: String = "res://art_source/"
const TARGET: String = "res://assets/models/town/"
const MATERIAL: String = TARGET + "painted.tres"
## Collision of detailed models uses a detail level with at most this many triangles.
const MAX_COLLISION_TRIANGLES: int = 1200
const TRUNK_RADIUS: float = 0.26


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(TARGET)
	var painted: StandardMaterial3D = StandardMaterial3D.new()
	painted.vertex_color_use_as_albedo = true
	painted.vertex_color_is_srgb = true
	painted.roughness = 1.0
	painted.metallic_specular = 0.15
	painted.cull_mode = BaseMaterial3D.CULL_DISABLED
	ResourceSaver.save(painted, MATERIAL)
	painted.take_over_path(MATERIAL)
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CONFIG))
	for prop: String in config:
		_build(prop, config[prop], painted)
	print("Built %d props" % config.size())
	quit()


func _build(prop: String, entry: Dictionary, painted: Material) -> void:
	var document: GLTFDocument = GLTFDocument.new()
	var state: GLTFState = GLTFState.new()
	document.append_from_file(ProjectSettings.globalize_path(SOURCE + entry["file"]), state)
	var model: Node = document.generate_scene(state)
	var size: Transform3D = Transform3D(Basis.from_scale(Vector3.ONE * float(entry["scale"])))
	var flat: SurfaceTool = SurfaceTool.new()
	flat.begin(Mesh.PRIMITIVE_TRIANGLES)
	var has_flat: bool = false
	## Texture -> the tool collecting its triangles.
	var textured: Dictionary[Texture2D, SurfaceTool] = {}
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var place: Transform3D = size * _get_place(part, model)
		for surface: int in part.mesh.get_surface_count():
			var arrays: Array = part.mesh.surface_get_arrays(surface)
			var material: BaseMaterial3D = part.mesh.surface_get_material(surface) as BaseMaterial3D
			var texture: Texture2D = material.albedo_texture if material != null else null
			if texture == null:
				has_flat = true
				_append(flat, arrays, place, material)
			else:
				if not textured.has(texture):
					textured[texture] = SurfaceTool.new()
					textured[texture].begin(Mesh.PRIMITIVE_TRIANGLES)
				_append(textured[texture], arrays, place, material)
	model.free()

	var tools: Array[SurfaceTool] = []
	var materials: Array[Material] = []
	if has_flat:
		tools.append(flat)
		materials.append(painted)
	for texture: Texture2D in textured:
		var material: StandardMaterial3D = painted.duplicate()
		var image: Image = texture.get_image()
		if image.is_compressed():
			image.decompress()
		if image.get_width() > 512:
			image.resize(512, 512 * image.get_height() / image.get_width())
		image.clear_mipmaps()
		image.generate_mipmaps()
		material.albedo_texture = ImageTexture.create_from_image(image)
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR if image.detect_alpha() != Image.ALPHA_NONE else BaseMaterial3D.TRANSPARENCY_DISABLED
		tools.append(textured[texture])
		materials.append(material)

	# Some models are far away from their origin.
	var bounds: AABB = AABB()
	var surfaces: Array[Array] = []
	for tool: SurfaceTool in tools:
		tool.index()
		surfaces.append(tool.commit_to_arrays())
		var points: PackedVector3Array = surfaces.back()[Mesh.ARRAY_VERTEX]
		for point: Vector3 in points:
			bounds = AABB(point, Vector3.ZERO) if bounds == AABB() else bounds.expand(point)
	var offset: Vector3 = Vector3(-bounds.get_center().x, -maxf(bounds.position.y, -0.25), -bounds.get_center().z)
	var importer: ImporterMesh = ImporterMesh.new()
	for index: int in surfaces.size():
		var points: PackedVector3Array = surfaces[index][Mesh.ARRAY_VERTEX]
		for vertex: int in points.size():
			points[vertex] += offset
		surfaces[index][Mesh.ARRAY_VERTEX] = points
		importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, surfaces[index], [], {}, materials[index])
	importer.generate_lods(25.0, 60.0, [])
	bounds.position += offset

	var root: StaticBody3D = StaticBody3D.new()
	root.name = prop.to_pascal_case()
	root.collision_layer = 1
	root.collision_mask = 0
	var visual: MeshInstance3D = MeshInstance3D.new()
	visual.name = "Mesh"
	visual.mesh = importer.get_mesh()
	root.add_child(visual)
	visual.owner = root
	var shape: Shape3D = _create_shape(entry["solid"], importer, bounds)
	if shape != null:
		var collision: CollisionShape3D = CollisionShape3D.new()
		collision.name = "Shape"
		collision.shape = shape
		if shape is CylinderShape3D:
			collision.position.y = (shape as CylinderShape3D).height * 0.5
			collision.position += Vector3(offset.x, 0.0, offset.z)
		root.add_child(collision)
		collision.owner = root
	var scene: PackedScene = PackedScene.new()
	scene.pack(root)
	ResourceSaver.save(scene, TARGET + prop + ".scn", ResourceSaver.FLAG_COMPRESS)
	root.free()


static func _get_place(part: Node3D, model: Node) -> Transform3D:
	var place: Transform3D = Transform3D.IDENTITY
	var node: Node = part
	while node is Node3D:
		place = (node as Node3D).transform * place
		if node == model:
			break
		node = node.get_parent()
	return place


static func _append(tool: SurfaceTool, arrays: Array, place: Transform3D, material: BaseMaterial3D) -> void:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if arrays[Mesh.ARRAY_COLOR] != null else PackedColorArray()
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(points.size()))
	var tint: Color = material.albedo_color if material != null else Color.WHITE
	var uses_colors: bool = material != null and material.vertex_color_use_as_albedo and not colors.is_empty()
	var turn: Basis = place.basis.inverse().transposed()
	for index: int in indices:
		tool.set_color(tint * colors[index] if uses_colors else tint)
		tool.set_normal((turn * normals[index]).normalized())
		tool.set_uv(uvs[index] if not uvs.is_empty() else Vector2.ZERO)
		tool.add_vertex(place * points[index])


static func _create_shape(solid: String, importer: ImporterMesh, bounds: AABB) -> Shape3D:
	match solid:
		"none":
			return null
		"trunk":
			var trunk: CylinderShape3D = CylinderShape3D.new()
			trunk.radius = TRUNK_RADIUS
			trunk.height = bounds.size.y * 0.8
			return trunk
		"hull":
			return importer.get_mesh().create_convex_shape(true, true)
	var faces: PackedVector3Array = []
	for surface: int in importer.get_surface_count():
		var points: PackedVector3Array = importer.get_surface_arrays(surface)[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = importer.get_surface_arrays(surface)[Mesh.ARRAY_INDEX]
		for level: int in importer.get_surface_lod_count(surface):
			if indices.size() <= MAX_COLLISION_TRIANGLES * 3:
				break
			indices = importer.get_surface_lod_indices(surface, level)
		for index: int in indices:
			faces.append(points[index])
	var shape: ConcavePolygonShape3D = ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	return shape
