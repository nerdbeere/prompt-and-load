class_name Destruction
extends Node3D
## Walls and objects that break. Everything in the group "breakable" of the current map takes part;
## the node's metadata "material" picks one of MATERIALS.
## Walls are split into bricks while the arena loads, but collide as one piece until the first brick
## is gone. All bricks are one MultiMesh, so showing them costs next to nothing. The server decides what breaks, every peer shows it.

const GROUP: StringName = &"breakable"
## health: of one brick. bullets: share of a bullet's damage that counts, blasts always count in
## full. brick: target size as (length, height, depth); zero keeps the object in one piece.
## joints: whether the bricks show before anything is broken.
const MATERIALS: Dictionary[String, Dictionary] = {
	"brick": {"health": 110.0, "bullets": 0.5, "brick": Vector3(0.66, 0.36, 0.9), "joints": true, "pitch": 1.0},
	"concrete": {"health": 115.0, "bullets": 0.5, "brick": Vector3(0.62, 0.45, 0.9), "joints": true, "pitch": 0.9},
	"wood": {"health": 60.0, "bullets": 1.0, "brick": Vector3(0.5, 0.75, 0.9), "joints": true, "pitch": 1.5},
	"plant": {"health": 45.0, "bullets": 1.0, "brick": Vector3(0.8, 0.6, 0.9), "joints": false, "pitch": 1.8},
	"crate": {"health": 60.0, "bullets": 1.0, "brick": Vector3.ZERO, "joints": false, "pitch": 1.5},
	"barrel": {"health": 40.0, "bullets": 1.0, "brick": Vector3.ZERO, "joints": false, "pitch": 1.2},
}
## A blast reaches this share of its radius into walls, and hits them harder than people.
const BLAST_REACH: float = 0.6
const BLAST_FACTOR: float = 2.4
const BOUNCE_FACTOR: float = 0.5
const MAX_OVERHANG: float = 1.0
const CRACKED_AT: float = 0.5
const CRACKED_SHADE: float = 0.28
const SHADE_VARIATION: float = 0.07
const JOINT: float = 0.012
## The mortar behind the joints of an undamaged wall: how far back and how much darker.
const MORTAR_DEPTH: float = 0.015
const MORTAR_SHADE: float = 0.3
## Metres that still count as touching.
const TOUCH: float = 0.03
## Only in Weapon Master, which has no rounds: seconds after the last hit, with nobody this close.
const REPAIR_TIME: float = 40.0
const REPAIR_DISTANCE: float = 4.0
const BARREL_DAMAGE: float = 90.0
const BARREL_RADIUS: float = 3.6
## So that a row of barrels goes off one after the other.
const BARREL_DELAY: float = 0.12
## Bricks per event that throw debris.
const MAX_DEBRIS: int = 28


class Brick:
	var center: Vector3
	var size: Vector3
	var color: Color
	## Index of its shape on the body, or -1 for the coping, which only lies on top.
	var shape: int = -1
	## Index in the shared MultiMesh.
	var instance: int
	var neighbors: Array[int] = []
	var is_grounded: bool = false
	var is_broken: bool = false
	var is_cracked: bool = false
	## Server only.
	var health: float


class Block:
	var body: StaticBody3D
	var material: Dictionary
	var bricks: Array[Brick] = []
	## Its undamaged looks.
	var meshes: Array[MeshInstance3D] = []
	## In the world, for finding what a blast reaches.
	var bounds: AABB
	var is_open: bool = false
	var is_explosive: bool = false
	## Indices of blocks that stand on this one.
	var above: Array[int] = []
	# Server only.
	var is_touched: bool = false
	var last_hit_at: float = 0.0
	var last_shot: Shot
	var last_point: Vector3
	var new_cracks: PackedInt32Array = []
	var new_gaps: PackedInt32Array = []


class Fuse:
	var at: float
	var point: Vector3
	var shot: Shot


var arena: MatchArena

var _blocks: Array[Block] = []
var _block_of: Dictionary[StaticBody3D, int] = {}
var _bricks: MultiMeshInstance3D = MultiMeshInstance3D.new()
## Size -> shape, shared by all bricks of that size.
var _shapes: Dictionary[Vector3, BoxShape3D] = {}
var _brick_count: int = 0
# Server only.
var _changed: Array[int] = []
var _fuses: Array[Fuse] = []
var _next_repair_check: float = 0.0


## Splits up the map. The order is the same on every peer, so an index is all it takes to name a block.
func setup(map: Node3D) -> void:
	for body: StaticBody3D in map.find_children("*", "StaticBody3D", true, false):
		if body.is_in_group(GROUP):
			_add_block(body)
	for index: int in _blocks.size():
		for other: int in _blocks.size():
			if index != other and _stands_on(_blocks[other].bounds, _blocks[index].bounds):
				_blocks[index].above.append(other)
	_setup_bricks()
	if multiplayer.is_server():
		WeaponMaster.round_starting.connect(func() -> void: _repair(-1))


#region Damage, server only

## `world_hit` is what the physics engine reported for a shot that hit the world.
func hit(world_hit: Dictionary, shot: Shot, amount: float) -> void:
	var index: int = _block_of.get(world_hit["collider"], -1)
	if index < 0 or not _is_enabled():
		return
	var block: Block = _blocks[index]
	var inside: Vector3 = block.body.to_local(world_hit["position"] - world_hit["normal"] * 0.03)
	var nearest: int = -1
	var nearest_distance: float = INF
	for brick: int in block.bricks.size():
		var distance: float = _get_distance(block.bricks[brick], inside)
		if distance < nearest_distance and block.bricks[brick].health > 0.0:
			nearest = brick
			nearest_distance = distance
	if nearest >= 0:
		_damage(index, nearest, amount * block.material["bullets"], shot, world_hit["position"])


func blast(center: Vector3, radius: float, shot: Shot) -> void:
	if not _is_enabled():
		return
	var reach: float = radius * BLAST_REACH
	for index: int in _blocks.size():
		var block: Block = _blocks[index]
		if not block.bounds.grow(reach).has_point(center):
			continue
		var local: Vector3 = block.body.to_local(center)
		for brick: int in block.bricks.size():
			var distance: float = _get_distance(block.bricks[brick], local)
			if distance < reach and block.bricks[brick].health > 0.0:
				_damage(index, brick, shot.damage * BLAST_FACTOR * (1.0 - distance / reach), shot, center)


## Whoever joins late gets to see what is already gone.
func send_state(peer_id: int) -> void:
	for index: int in _blocks.size():
		var cracks: PackedInt32Array = []
		var gaps: PackedInt32Array = []
		for brick: int in _blocks[index].bricks.size():
			if _blocks[index].bricks[brick].is_broken:
				gaps.append(brick)
			elif _blocks[index].bricks[brick].is_cracked:
				cracks.append(brick)
		if not cracks.is_empty() or not gaps.is_empty():
			_show_damage.rpc_id(peer_id, index, cracks, gaps, Vector3.ZERO, false)


func _is_enabled() -> bool:
	return multiplayer.is_server() and WeaponMaster.rules.is_destructible and WeaponMaster.phase == WeaponMaster.Phase.PLAYING


func _damage(index: int, brick_index: int, amount: float, shot: Shot, point: Vector3) -> void:
	var block: Block = _blocks[index]
	var brick: Brick = block.bricks[brick_index]
	brick.health -= amount
	block.is_touched = true
	block.last_hit_at = _now()
	block.last_shot = shot
	block.last_point = point
	if brick.health <= 0.0:
		block.new_gaps.append(brick_index)
	elif not brick.is_cracked and brick.health < block.material["health"] * CRACKED_AT and brick_index not in block.new_cracks:
		block.new_cracks.append(brick_index)
	else:
		return
	if index not in _changed:
		_changed.append(index)


## Everything that happened within one tick goes out together: a shotgun is one message, not nine.
func _physics_process(_delta: float) -> void:
	if not multiplayer.is_server():
		return
	while not _changed.is_empty():
		_flush(_changed.pop_front())
	for index: int in range(_fuses.size() - 1, -1, -1):
		if _now() >= _fuses[index].at:
			var fuse: Fuse = _fuses[index]
			_fuses.remove_at(index)
			if WeaponMaster.phase == WeaponMaster.Phase.PLAYING:
				arena.hits.explode(fuse.shot, fuse.point, null)
	if WeaponMaster.mode == WeaponMaster.Mode.WEAPON_MASTER and _now() >= _next_repair_check:
		_next_repair_check = _now() + 1.0
		_repair_forgotten()


func _flush(index: int) -> void:
	var block: Block = _blocks[index]
	if not block.new_gaps.is_empty():
		_drop_loose_bricks(block)
	for peer: int in WeaponMaster.ready_peers:
		_show_damage.rpc_id(peer, index, block.new_cracks, block.new_gaps, block.last_point, true)
	var is_gone: bool = not block.new_gaps.is_empty() and block.bricks.all(func(brick: Brick) -> bool: return brick.health <= 0.0)
	block.new_cracks = []
	block.new_gaps = []
	if not is_gone:
		return
	if block.is_explosive:
		_light_fuse(block)
	for other: int in block.above:
		for brick: int in _blocks[other].bricks.size():
			if _blocks[other].bricks[brick].health > 0.0:
				_damage(other, brick, INF, block.last_shot, block.last_point)


## Bricks come down as well when nothing holds them: every brick needs a way to the ground that does
## not lead sideways for more than MAX_OVERHANG.
func _drop_loose_bricks(block: Block) -> void:
	## Brick -> metres it hangs out sideways.
	var overhang: Dictionary[int, float] = {}
	var queue: Array[int] = []
	for index: int in block.bricks.size():
		if block.bricks[index].is_grounded and block.bricks[index].health > 0.0:
			overhang[index] = 0.0
			queue.append(index)
	while not queue.is_empty():
		var index: int = queue.pop_front()
		var brick: Brick = block.bricks[index]
		for neighbor: int in brick.neighbors:
			var other: Brick = block.bricks[neighbor]
			if other.health <= 0.0:
				continue
			var is_carried: bool = other.center.y > brick.center.y + TOUCH
			var sideways: float = overhang[index] + (0.0 if is_carried else maxf(absf(other.center.x - brick.center.x), absf(other.center.z - brick.center.z)))
			if sideways <= MAX_OVERHANG and sideways < overhang.get(neighbor, INF) - 0.001:
				overhang[neighbor] = sideways
				queue.append(neighbor)
	for index: int in block.bricks.size():
		if not overhang.has(index) and block.bricks[index].health > 0.0:
			block.bricks[index].health = 0.0
			block.new_gaps.append(index)


func _light_fuse(block: Block) -> void:
	var fuse: Fuse = Fuse.new()
	fuse.at = _now() + BARREL_DELAY
	fuse.point = block.bounds.get_center()
	fuse.shot = block.last_shot.weaken(1.0)
	fuse.shot.damage = BARREL_DAMAGE
	fuse.shot.blast_radius = BARREL_RADIUS
	fuse.shot.element = "fire"
	fuse.shot.impact = "explode"
	_fuses.append(fuse)


func _repair_forgotten() -> void:
	for index: int in _blocks.size():
		var block: Block = _blocks[index]
		if block.is_touched and _now() - block.last_hit_at > REPAIR_TIME and not _is_somebody_near(block):
			_repair(index)


func _is_somebody_near(block: Block) -> bool:
	var area: AABB = block.bounds.grow(REPAIR_DISTANCE)
	return arena.get_players().any(func(player: Player) -> bool: return player.alive and area.has_point(player.net_position + Vector3.UP))


## -1 repairs everything.
func _repair(index: int) -> void:
	_changed.clear()
	_fuses.clear()
	for block: Block in _blocks if index < 0 else [_blocks[index]]:
		block.is_touched = false
		block.new_cracks = []
		block.new_gaps = []
		for brick: Brick in block.bricks:
			brick.health = block.material["health"]
	for peer: int in WeaponMaster.ready_peers:
		_show_repair.rpc_id(peer, index)

#endregion

#region Showing it, every peer

@rpc("authority", "call_local", "reliable")
func _show_damage(index: int, cracks: PackedInt32Array, gaps: PackedInt32Array, point: Vector3, is_live: bool) -> void:
	if index < 0 or index >= _blocks.size():
		return
	var block: Block = _blocks[index]
	for brick: int in cracks:
		block.bricks[brick].is_cracked = true
	if not gaps.is_empty() or not cracks.is_empty():
		_open(block)
	for brick: int in cracks:
		_draw_brick(block, block.bricks[brick])
	var debris: int = 0
	for brick_index: int in gaps:
		var brick: Brick = block.bricks[brick_index]
		if brick.is_broken:
			continue
		brick.is_broken = true
		_remove_brick(block, brick)
		if is_live:
			var center: Vector3 = block.body.to_global(brick.center)
			arena.effects.clear_bullet_holes(center, brick.size.length() * 0.5 + 0.02)
			if debris < MAX_DEBRIS:
				debris += 1
				arena.effects.crumble(center, brick.size, brick.color, point)
	if debris > 0:
		Sfx.play_at(&"crumble", block.body.to_global(block.bricks[gaps[0]].center), minf(-6.0 + debris * 0.6, 4.0), block.material["pitch"])


@rpc("authority", "call_local", "reliable")
func _show_repair(index: int) -> void:
	for block: Block in _blocks if index < 0 else [_blocks[index]]:
		var is_damaged: bool = block.is_open
		for brick: Brick in block.bricks:
			is_damaged = is_damaged or brick.is_broken
			brick.is_broken = false
			brick.is_cracked = false
		if is_damaged:
			_close(block)


## Swaps the one-piece wall for its bricks.
func _open(block: Block) -> void:
	if block.is_open or _is_whole(block):
		return
	block.is_open = true
	for mesh: MeshInstance3D in block.meshes:
		mesh.visible = false
	var body: RID = block.body.get_rid()
	for brick: Brick in block.bricks:
		_draw_brick(block, brick)
		if brick.shape >= 0:
			PhysicsServer3D.body_set_shape_disabled(body, brick.shape, false)
	PhysicsServer3D.body_set_shape_disabled(body, 0, true)


func _close(block: Block) -> void:
	for mesh: MeshInstance3D in block.meshes:
		mesh.visible = true
	if _is_whole(block):
		block.body.collision_layer = ShotSimulator.WORLD_LAYER
		return
	block.is_open = false
	var body: RID = block.body.get_rid()
	PhysicsServer3D.body_set_shape_disabled(body, 0, false)
	for brick: Brick in block.bricks:
		_show_undamaged(block, brick)
		if brick.shape >= 0:
			PhysicsServer3D.body_set_shape_disabled(body, brick.shape, true)


func _remove_brick(block: Block, brick: Brick) -> void:
	if _is_whole(block):
		block.body.collision_layer = 0
		for mesh: MeshInstance3D in block.meshes:
			mesh.visible = false
		return
	_bricks.multimesh.set_instance_transform(brick.instance, _nowhere())
	if brick.shape >= 0:
		PhysicsServer3D.body_set_shape_disabled(block.body.get_rid(), brick.shape, true)


func _show_undamaged(block: Block, brick: Brick) -> void:
	if block.material["joints"]:
		_draw_brick(block, brick)
	else:
		_bricks.multimesh.set_instance_transform(brick.instance, _nowhere())


func _draw_brick(block: Block, brick: Brick) -> void:
	if _is_whole(block) or brick.is_broken:
		return
	var place: Transform3D = Transform3D(Basis.from_scale(brick.size - Vector3.ONE * JOINT), brick.center)
	_bricks.multimesh.set_instance_transform(brick.instance, block.body.global_transform * place)
	_bricks.multimesh.set_instance_color(brick.instance, brick.color.darkened(CRACKED_SHADE) if brick.is_cracked else brick.color)

#endregion

#region Splitting up the map

func _add_block(body: StaticBody3D) -> void:
	var block: Block = Block.new()
	block.body = body
	block.material = MATERIALS[body.get_meta("material")]
	block.is_explosive = body.get_meta("explosive", false)
	block.meshes.append(body.get_node("Mesh"))
	var mesh: MeshInstance3D = block.meshes[0]
	block.bounds = body.global_transform * mesh.mesh.get_aabb()
	if block.material["brick"] == Vector3.ZERO:
		_add_brick(block, mesh.mesh.get_aabb().get_center(), mesh.mesh.get_aabb().size, body.get_meta("debris", Color("8d6a45")), false).is_grounded = true
	else:
		_split(block, (mesh.mesh as BoxMesh).size, (mesh.get_active_material(0) as BaseMaterial3D).albedo_color)
		if body.has_meta("cap"):
			_split_cap(block, body.get_node(body.get_meta("cap") as NodePath) as MeshInstance3D)
		_find_neighbors(block)
		if block.material["joints"]:
			for piece: MeshInstance3D in block.meshes:
				_turn_into_mortar(piece)
	_block_of[body] = _blocks.size()
	_blocks.append(block)


## What used to be the whole wall now fills the joints between the bricks in front of it.
static func _turn_into_mortar(piece: MeshInstance3D) -> void:
	var size: Vector3 = (piece.mesh as BoxMesh).size
	var mortar: BaseMaterial3D = piece.get_active_material(0).duplicate()
	mortar.albedo_color = mortar.albedo_color.darkened(MORTAR_SHADE)
	piece.material_override = mortar
	piece.scale = (size - Vector3.ONE * MORTAR_DEPTH * 2.0) / size


## Rows of bricks, every second one shifted by half a brick.
func _split(block: Block, size: Vector3, color: Color) -> void:
	var target: Vector3 = block.material["brick"]
	var runs_along_z: bool = size.z > size.x
	var length: float = maxf(size.x, size.z)
	var depth: float = minf(size.x, size.z)
	var rows: int = maxi(roundi(size.y / target.y), 1)
	var columns: int = maxi(roundi(length / target.x), 1)
	var layers: int = maxi(roundi(depth / target.z), 1)
	var brick_length: float = length / columns
	for row: int in rows:
		var edges: Array[float] = [0.0]
		var edge: float = brick_length * (0.5 if row % 2 == 1 and columns > 1 else 1.0)
		while edge < length - 0.01:
			edges.append(edge)
			edge += brick_length
		edges.append(length)
		for column: int in edges.size() - 1:
			for layer: int in layers:
				var along: float = (edges[column] + edges[column + 1]) * 0.5 - length * 0.5
				var across: float = (layer + 0.5) * depth / layers - depth * 0.5
				var height: float = (row + 0.5) * size.y / rows - size.y * 0.5
				var span: float = edges[column + 1] - edges[column]
				var center: Vector3 = Vector3(across, height, along) if runs_along_z else Vector3(along, height, across)
				var extent: Vector3 = Vector3(depth / layers, size.y / rows, span) if runs_along_z else Vector3(span, size.y / rows, depth / layers)
				_add_brick(block, center, extent, color, true).is_grounded = row == 0


## The coping breaks together with the brick under it.
func _split_cap(block: Block, cap: MeshInstance3D) -> void:
	var size: Vector3 = (cap.mesh as BoxMesh).size
	var middle: Vector3 = block.body.to_local(cap.global_position)
	var color: Color = (cap.get_active_material(0) as BaseMaterial3D).albedo_color
	var top: float = -INF
	for brick: Brick in block.bricks:
		top = maxf(top, brick.center.y)
	block.meshes.append(cap)
	for brick: Brick in block.bricks.duplicate():
		if brick.center.y < top - 0.01:
			continue
		# As wide as the brick, as deep as the coping.
		var extent: Vector3 = Vector3(minf(brick.size.x, size.x), size.y, size.z)
		_add_brick(block, Vector3(brick.center.x, middle.y, middle.z), extent, color, false)


func _add_brick(block: Block, center: Vector3, size: Vector3, color: Color, is_solid: bool) -> Brick:
	var brick: Brick = Brick.new()
	brick.center = center
	brick.size = size
	# The same everywhere, although it looks random.
	brick.color = color.lightened(SHADE_VARIATION * fposmod(_brick_count * 0.618, 1.0)) if _brick_count % 2 == 0 else color.darkened(SHADE_VARIATION * fposmod(_brick_count * 0.618, 1.0))
	brick.instance = _brick_count
	brick.health = block.material["health"]
	_brick_count += 1
	if is_solid:
		var key: Vector3 = size.snappedf(0.001)
		if not _shapes.has(key):
			_shapes[key] = BoxShape3D.new()
			_shapes[key].size = key
		var body: RID = block.body.get_rid()
		brick.shape = PhysicsServer3D.body_get_shape_count(body)
		PhysicsServer3D.body_add_shape(body, _shapes[key].get_rid(), Transform3D(Basis.IDENTITY, center), true)
	block.bricks.append(brick)
	return brick


func _find_neighbors(block: Block) -> void:
	for first: int in block.bricks.size():
		for second: int in range(first + 1, block.bricks.size()):
			var gap: Vector3 = (block.bricks[first].center - block.bricks[second].center).abs() - (block.bricks[first].size + block.bricks[second].size) * 0.5
			# Sharing a face, not just an edge.
			if maxf(gap.x, maxf(gap.y, gap.z)) < TOUCH and int(gap.x > -TOUCH) + int(gap.y > -TOUCH) + int(gap.z > -TOUCH) <= 1:
				block.bricks[first].neighbors.append(second)
				block.bricks[second].neighbors.append(first)


func _setup_bricks() -> void:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 1.0
	material.metallic_specular = 0.1
	_bricks.multimesh = MultiMesh.new()
	_bricks.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_bricks.multimesh.use_colors = true
	_bricks.multimesh.mesh = BoxMesh.new()
	_bricks.multimesh.instance_count = _brick_count
	_bricks.material_override = material
	_bricks.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_bricks.custom_aabb = AABB(Vector3.ONE * -100.0, Vector3.ONE * 200.0)
	for block: Block in _blocks:
		for brick: Brick in block.bricks:
			_show_undamaged(block, brick)
	add_child(_bricks)


static func _nowhere() -> Transform3D:
	return Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3.DOWN * 50.0)


static func _is_whole(block: Block) -> bool:
	return block.material["brick"] == Vector3.ZERO


static func _stands_on(upper: AABB, lower: AABB) -> bool:
	return absf(upper.position.y - lower.end.y) < TOUCH and upper.position.x < lower.end.x and lower.position.x < upper.end.x \
			and upper.position.z < lower.end.z and lower.position.z < upper.end.z


## From a point to the surface of a brick, both in the block's space.
static func _get_distance(brick: Brick, point: Vector3) -> float:
	return ((point - brick.center).abs() - brick.size * 0.5).max(Vector3.ZERO).length()

#endregion

static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0
