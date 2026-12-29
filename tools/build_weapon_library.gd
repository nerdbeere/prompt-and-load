extends SceneTree
## Splits the source guns into swappable parts and bakes them into resources/weapon_library.res.
##
## Run after changing art_source/ or tools/weapon_parts.json:
##   godot --headless --path . -s tools/build_weapon_library.gd
##
## The guns are built from separate pieces, so the table only says which pieces are the barrel,
## stock, magazine and sight. Vertex colour stores the paint zone (red: 0 primary, 0.5 secondary,
## 1 accent) and the brightness within that zone (green), which the finish shader recolours.

const TABLE: String = "res://tools/weapon_parts.json"
const SOURCE: String = "res://art_source/"
const AXES: Dictionary[String, Vector3] = {
	"+x": Vector3.RIGHT, "-x": Vector3.LEFT, "+y": Vector3.UP, "-y": Vector3.DOWN,
	"+z": Vector3.BACK, "-z": Vector3.FORWARD, "+xy": Vector3(0.7071, 0.7071, 0.0),
}
const PRIMARY: Array[String] = ["Wood", "DarkWood", "LightWood", "Green", "White", "Red", "Barrel", "Handle", "Swordfish_Main", "Yellow", "Blue", "Beige"]
const ACCENT: Array[String] = ["LightMetal", "LightMetal2", "Glass", "Detail", "Details", "Gold", "LightRed", "LightSteel", "BrightYellow", "Swordfish_Light"]


class Triangle:
	var points: Array[Vector3]
	var normals: Array[Vector3]
	var color: Color
	var material: String


func _init() -> void:
	var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TABLE))
	var library: WeaponLibrary = WeaponLibrary.new()
	for gun: String in table["guns"]:
		library.guns[gun] = _build_gun(table["guns"][gun])
	for weapon: String in table["melee"]:
		library.melee[weapon] = _build_melee(table["melee"][weapon])
	for kind: String in table["attachments"]:
		library.attachments[kind] = {}
		for attachment: String in table["attachments"][kind]:
			library.attachments[kind][attachment] = _build_attachment(table, kind, table["attachments"][kind][attachment])
	for file: String in DirAccess.get_files_at(SOURCE + "props"):
		if file.ends_with(".glb"):
			library.props[file.get_basename()] = _build_prop(SOURCE + "props/" + file)
	var error: Error = ResourceSaver.save(library, WeaponLibrary.PATH, ResourceSaver.FLAG_COMPRESS)
	print("Saved %d guns, %d melee weapons and %d props: %s" % [library.guns.size(), library.melee.size(), library.props.size(), error_string(error)])
	quit(error)


func _build_gun(entry: Dictionary) -> Dictionary:
	var pieces: Array = _load_gun_pieces(entry)
	var groups: Dictionary = {"core": [], "barrel": [], "stock": [], "magazine": [], "sight": []}
	for piece: Array in pieces:
		groups[_classify(piece, entry)].append_array(piece)

	var gun: Dictionary = {}
	var everything: Array = []
	for piece: Array in pieces:
		everything.append_array(piece)
	var grip: Vector3 = Vector3(0.0, entry["grip"][1], -entry["grip"][0])
	var whole: AABB = _bounds(everything)
	for part: String in groups:
		if groups[part].is_empty():
			continue
		var socket: Vector3 = _find_socket(part, groups[part])
		gun[part] = _to_mesh(groups[part], everything, socket)
		gun[part + "_at"] = socket - grip
	# Everything below is relative to the hand that holds the gun.
	gun["muzzle"] = _find_muzzle(everything) - grip
	var barrel_length: float = 0.0
	if not groups["barrel"].is_empty():
		barrel_length = _bounds(groups["barrel"]).size.z
	gun["barrel_length"] = barrel_length
	gun["length"] = whole.size.z
	gun["top"] = whole.end.y - grip.y
	var without_magazine: Array = groups["core"] + groups["barrel"]
	if entry.has("support"):
		var support_z: float = -entry["support"]
		gun["support"] = Vector3(0.0, _height_at(without_magazine, support_z, false), support_z) - grip
		gun["vertical_support"] = entry.get("vertical_support", false)
		if gun["vertical_support"]:
			gun["support"] = Vector3(0.0, 0.0, support_z) - grip
	var sight_z: float = -(entry["grip"][0] + 0.08)
	if not gun.has("sight"):
		gun["sight_at"] = Vector3(0.0, _height_at(groups["core"], sight_z, true), sight_z) - grip
	var under_z: float = lerpf(-entry.get("support", 0.12), whole.position.z, 0.55)
	gun["underbarrel_at"] = Vector3(0.0, _height_at(without_magazine, under_z, false), under_z) - grip
	var core: AABB = _bounds(groups["core"])
	gun["charm_at"] = Vector3(core.end.x, core.get_center().y - 0.01, minf(-0.07, core.get_center().z)) - grip
	return gun


func _classify(piece: Array, entry: Dictionary) -> String:
	var bounds: AABB = _bounds(piece)
	var forward: float = -bounds.get_center().z
	for part: String in ["magazine", "sight"]:
		for spot: Array in entry.get(part, []):
			if absf(forward - spot[0]) < 0.004 and absf(bounds.get_center().y - spot[1]) < 0.004:
				return part
	# Small rings and pins inside a scope belong to it.
	for spot: Array in entry.get("sight", []):
		if bounds.get_center().y > spot[1] - 0.012 and bounds.size.length() < 0.12:
			return "sight"
	if entry.has("barrel_from") and forward > entry["barrel_from"]:
		return "barrel"
	if entry.has("stock_until") and forward < entry["stock_until"]:
		return "stock"
	return "core"


## Where a part joins the rest: a barrel at its rear, a stock at its front, a magazine at its top.
func _find_socket(part: String, triangles: Array) -> Vector3:
	var bounds: AABB = _bounds(triangles)
	match part:
		"barrel":
			return Vector3(0.0, _middle(triangles, bounds.end.z, 0.025), bounds.end.z)
		"stock":
			return Vector3(0.0, _middle(triangles, bounds.position.z, 0.025), bounds.position.z)
		"magazine":
			var top: AABB = _bounds(triangles.filter(func(t: Triangle) -> bool: return t.points[0].y > bounds.end.y - 0.03))
			return Vector3(0.0, bounds.end.y, top.get_center().z)
		"sight":
			return Vector3(0.0, bounds.position.y, bounds.get_center().z)
	return Vector3.ZERO


## Average height of the vertices near a plane across the barrel.
func _middle(triangles: Array, plane: float, reach: float) -> float:
	var low: float = INF
	var high: float = -INF
	for triangle: Triangle in triangles:
		for point: Vector3 in triangle.points:
			if absf(point.z - plane) < reach:
				low = minf(low, point.y)
				high = maxf(high, point.y)
	return (low + high) * 0.5


## Highest or lowest surface where the plane at `z` cuts through.
func _height_at(triangles: Array, z: float, highest: bool) -> float:
	var best: float = -INF if highest else INF
	for triangle: Triangle in triangles:
		for corner: int in 3:
			var a: Vector3 = triangle.points[corner]
			var b: Vector3 = triangle.points[(corner + 1) % 3]
			if (a.z - z) * (b.z - z) > 0.0 or is_equal_approx(a.z, b.z):
				continue
			var y: float = lerpf(a.y, b.y, (z - a.z) / (b.z - a.z))
			best = maxf(best, y) if highest else minf(best, y)
	return best if is_finite(best) else _bounds(triangles).get_center().y


func _find_muzzle(triangles: Array) -> Vector3:
	var front: float = _bounds(triangles).position.z
	return Vector3(0.0, _middle(triangles, front, 0.01), front)


func _build_melee(entry: Dictionary) -> Dictionary:
	var tip: Vector3 = AXES[entry["tip"]]
	var edge: Vector3 = AXES[entry["edge"]]
	edge = (edge - tip * tip.dot(edge)).normalized()
	# Source tip -> +Y, source edge -> -Z.
	var upright: Basis = Basis(tip.cross(-edge), tip, -edge).inverse()
	var triangles: Array = _load_triangles(SOURCE + "melee/" + entry["file"], upright)
	var bounds: AABB = _bounds(triangles)
	var size: float = entry["length"] / bounds.size.y
	_scale(triangles, size)
	var middle: Vector3 = _bounds(triangles.filter(func(t: Triangle) -> bool: return absf(t.points[0].y - entry["grip"]) < 0.08)).get_center()
	var grip: Vector3 = Vector3(middle.x, entry["grip"], middle.z)
	bounds = _bounds(triangles)
	return {
		"mesh": _to_mesh(triangles, triangles, grip),
		"second_hand": entry["second_hand"] - entry["grip"] if entry.has("second_hand") else 0.0,
		"length": bounds.end.y - entry["grip"],
	}


func _build_attachment(table: Dictionary, kind: String, entry: Dictionary) -> ArrayMesh:
	var triangles: Array = []
	if entry.has("shapes"):
		triangles = _build_shapes(entry["shapes"])
		# Already placed: the origin is where the sight stands on the gun.
		return _to_mesh(triangles, triangles, Vector3.ZERO)
	if entry.has("from"):
		var source: Dictionary = table["guns"][entry["from"]]
		for piece: Array in _load_gun_pieces(source):
			if entry.has("piece"):
				var center: Vector3 = _bounds(piece).get_center()
				if absf(-center.z - entry["piece"][0]) < 0.004 and absf(center.y - entry["piece"][1]) < 0.004:
					triangles.append_array(piece)
			elif _classify(piece, source) == kind:
				triangles.append_array(piece)
	else:
		for piece: Array in _load_gun_pieces(entry):
			triangles.append_array(piece)
	var bounds: AABB = _bounds(triangles)
	# A sight stands on the gun, everything else hangs below it.
	var joint: Vector3 = Vector3(bounds.get_center().x, bounds.position.y if kind == "sight" else bounds.end.y, bounds.get_center().z)
	return _to_mesh(triangles, triangles, joint)


## Simple sights are described in the table: ["box", x, y, z, width, height, length, material],
## ["ring", x, y, z, outer radius, inner radius, length, material] and ["ear", ...] like a box, but pointed.
func _build_shapes(shapes: Array) -> Array:
	var triangles: Array = []
	for shape: Array in shapes:
		var center: Vector3 = Vector3(shape[1], shape[2], shape[3])
		var material: String = shape[7]
		match shape[0]:
			"box":
				var half: Vector3 = Vector3(shape[4], shape[5], shape[6]) * 0.5
				_add_prism(triangles, center, [Vector2(-half.x, -half.y), Vector2(half.x, -half.y), Vector2(half.x, half.y), Vector2(-half.x, half.y)], half.z, material)
			"ear":
				var size: Vector2 = Vector2(shape[4], shape[5])
				var lean: float = signf(center.x) * size.x * 0.35
				_add_prism(triangles, center, [Vector2(-size.x * 0.5, 0.0), Vector2(size.x * 0.5, 0.0), Vector2(lean, size.y)], shape[6] * 0.5, material)
			"ring":
				_add_ring(triangles, center, shape[4], shape[5], shape[6] * 0.5, material)
	return triangles


## An outline, counterclockwise seen from behind the gun, pulled along it.
func _add_prism(triangles: Array, center: Vector3, outline: Array, half_length: float, material: String) -> void:
	var back: Array[Vector3] = []
	var front: Array[Vector3] = []
	for corner: Vector2 in outline:
		back.append(center + Vector3(corner.x, corner.y, half_length))
		front.append(center + Vector3(corner.x, corner.y, -half_length))
	for index: int in range(1, outline.size() - 1):
		_add_triangle(triangles, [back[0], back[index], back[index + 1]], Vector3.BACK, material)
		_add_triangle(triangles, [front[0], front[index + 1], front[index]], Vector3.FORWARD, material)
	for index: int in outline.size():
		var next: int = (index + 1) % outline.size()
		var edge: Vector2 = outline[next] - outline[index]
		_add_quad(triangles, [back[index], front[index], front[next], back[next]], Vector3(edge.y, -edge.x, 0.0).normalized(), material)


func _add_ring(triangles: Array, center: Vector3, outer: float, inner: float, half_length: float, material: String) -> void:
	const SIDES: int = 14
	for side: int in SIDES:
		var a: Vector3 = Vector3(cos(TAU * side / SIDES), sin(TAU * side / SIDES), 0.0)
		var b: Vector3 = Vector3(cos(TAU * (side + 1) / SIDES), sin(TAU * (side + 1) / SIDES), 0.0)
		var along: Vector3 = Vector3.BACK * half_length
		var outward: Vector3 = (a + b).normalized()
		_add_quad(triangles, [center + a * outer + along, center + a * outer - along, center + b * outer - along, center + b * outer + along], outward, material)
		_add_quad(triangles, [center + b * inner + along, center + b * inner - along, center + a * inner - along, center + a * inner + along], -outward, material)
		_add_quad(triangles, [center + a * inner + along, center + a * outer + along, center + b * outer + along, center + b * inner + along], Vector3.BACK, material)
		_add_quad(triangles, [center + b * inner - along, center + b * outer - along, center + a * outer - along, center + a * inner - along], Vector3.FORWARD, material)


func _add_quad(triangles: Array, corners: Array, normal: Vector3, material: String) -> void:
	_add_triangle(triangles, [corners[0], corners[1], corners[2]], normal, material)
	_add_triangle(triangles, [corners[0], corners[2], corners[3]], normal, material)


func _add_triangle(triangles: Array, points: Array, normal: Vector3, material: String) -> void:
	# Godot shows the side from which the corners run clockwise.
	if (points[1] - points[0]).cross(points[2] - points[0]).dot(normal) > 0.0:
		points = [points[0], points[2], points[1]]
	var triangle: Triangle = Triangle.new()
	triangle.points.assign(points)
	triangle.normals.assign([normal, normal, normal])
	triangle.material = material
	triangle.color = Color.GRAY
	triangles.append(triangle)


func _build_prop(path: String) -> ArrayMesh:
	var triangles: Array = _load_triangles(path, Basis(Vector3.UP, PI))
	var bounds: AABB = _bounds(triangles)
	_scale(triangles, 1.0 / bounds.get_longest_axis_size())
	bounds = _bounds(triangles)
	var tool: SurfaceTool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for triangle: Triangle in triangles:
		for corner: int in 3:
			tool.set_color(triangle.color)
			tool.set_normal(triangle.normals[corner])
			tool.add_vertex(triangle.points[corner] - bounds.get_center())
	tool.index()
	return tool.commit()


func _load_gun_pieces(entry: Dictionary) -> Array:
	var facing: Basis = Basis.looking_at(AXES[entry["forward"]], Vector3.UP).inverse()
	var triangles: Array = _load_triangles(SOURCE + "guns/" + entry["file"], facing)
	_scale(triangles, entry["unit"] if entry.has("unit") else entry["length"] / _bounds(triangles).size.z)
	return _split(triangles)


func _load_triangles(path: String, orientation: Basis) -> Array:
	var root: Node = (load(path) as PackedScene).instantiate()
	var triangles: Array = []
	_collect(root, Transform3D(orientation), triangles)
	root.free()
	return triangles


func _collect(node: Node, parent: Transform3D, triangles: Array) -> void:
	var transform: Transform3D = parent * (node as Node3D).transform if node is Node3D else parent
	if node is MeshInstance3D:
		var mesh: Mesh = (node as MeshInstance3D).mesh
		var normal_basis: Basis = transform.basis.inverse().transposed()
		for surface: int in mesh.get_surface_count():
			var arrays: Array = mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
			var material: BaseMaterial3D = mesh.surface_get_material(surface) as BaseMaterial3D
			var image: Image = null
			if material != null and material.albedo_texture != null and not uvs.is_empty():
				image = material.albedo_texture.get_image()
				if image.is_compressed():
					image.decompress()
			for corner: int in range(0, indices.size(), 3):
				var triangle: Triangle = Triangle.new()
				for offset: int in 3:
					triangle.points.append(transform * vertices[indices[corner + offset]])
					triangle.normals.append((normal_basis * normals[indices[corner + offset]]).normalized())
				triangle.material = material.resource_name if material != null else ""
				triangle.color = material.albedo_color if material != null else Color.GRAY
				if image != null:
					var uv: Vector2 = (uvs[indices[corner]] + uvs[indices[corner + 1]] + uvs[indices[corner + 2]]) / 3.0
					triangle.color = image.get_pixel(
							int(fposmod(uv.x, 1.0) * (image.get_width() - 1)), int(fposmod(uv.y, 1.0) * (image.get_height() - 1)))
				triangles.append(triangle)
	for child: Node in node.get_children():
		_collect(child, transform, triangles)


## Groups triangles that share vertices.
func _split(triangles: Array) -> Array:
	var parents: Dictionary = {}
	var first_corner: Array[Vector3i] = []
	for triangle: Triangle in triangles:
		var corners: Array[Vector3i] = []
		for point: Vector3 in triangle.points:
			var key: Vector3i = Vector3i((point * 4000.0).round())
			if not parents.has(key):
				parents[key] = key
			corners.append(key)
		parents[_find_root(parents, corners[1])] = _find_root(parents, corners[0])
		parents[_find_root(parents, corners[2])] = _find_root(parents, corners[0])
		first_corner.append(corners[0])
	var pieces: Dictionary = {}
	for index: int in triangles.size():
		var root: Vector3i = _find_root(parents, first_corner[index])
		pieces.get_or_add(root, []).append(triangles[index])
	return pieces.values()


func _find_root(parents: Dictionary, key: Vector3i) -> Vector3i:
	while parents[key] != key:
		parents[key] = parents[parents[key]]
		key = parents[key]
	return key


## `whole` decides the zones, so that all parts of one gun agree about them.
func _to_mesh(triangles: Array, whole: Array, origin: Vector3) -> ArrayMesh:
	var brightness: Array[float] = [0.0, 0.0, 0.0]
	var weight: Array[float] = [0.0, 0.0, 0.0]
	for triangle: Triangle in whole:
		var area: float = (triangle.points[1] - triangle.points[0]).cross(triangle.points[2] - triangle.points[0]).length()
		var zone: int = _get_zone(triangle)
		brightness[zone] += triangle.color.get_luminance() * area
		weight[zone] += area
	var tool: SurfaceTool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for triangle: Triangle in triangles:
		var zone: int = _get_zone(triangle)
		var average: float = maxf(brightness[zone] / maxf(weight[zone], 0.000001), 0.02)
		var shade: float = clampf(triangle.color.get_luminance() / average, 0.55, 1.5)
		for corner: int in 3:
			tool.set_color(Color(zone * 0.5, shade * 0.5, 0.0))
			tool.set_normal(triangle.normals[corner])
			tool.add_vertex(triangle.points[corner] - origin)
	tool.index()
	return tool.commit()


func _get_zone(triangle: Triangle) -> int:
	var material: String = triangle.material.get_slice(".", 0)
	if material == "Atlas":
		if triangle.color.s > 0.35 and triangle.color.v > 0.25:
			return 0
		return 1 if triangle.color.v < 0.55 else 2
	# "Main" is the body colour in most packs, but the orange trim on the sci-fi guns.
	if material == "Main":
		return 2 if triangle.color.s > 0.6 and triangle.color.v > 0.5 else 0
	if material in PRIMARY:
		return 0
	return 2 if material in ACCENT else 1


static func _bounds(triangles: Array) -> AABB:
	if triangles.is_empty():
		return AABB()
	var bounds: AABB = AABB((triangles[0] as Triangle).points[0], Vector3.ZERO)
	for triangle: Triangle in triangles:
		for point: Vector3 in triangle.points:
			bounds = bounds.expand(point)
	return bounds


static func _scale(triangles: Array, factor: float) -> void:
	for triangle: Triangle in triangles:
		for corner: int in 3:
			triangle.points[corner] *= factor
