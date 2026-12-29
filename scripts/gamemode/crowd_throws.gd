class_name CrowdThrows
extends Node3D
## Food the audience of a tournament throws into the pit. It does no damage: it splatters over the
## victim's view and nudges a little. The server decides what it hits, every peer draws it.

const COLORS: Dictionary[String, Color] = {
	"tomato": Color("d62828"), "egg": Color("ffd23f"), "cheese_block": Color("ffb703"), "broccoli": Color("4f8a3a"),
	"cupcake": Color("ff8fb8"), "donut": Color("e07aa0"), "pizza_slice": Color("e85d2f"), "eggplant": Color("6a3a8c"),
}
const POOL_SIZE: int = 40
const SPEED: float = 19.0
const LIFT: float = 2.5
const GRAVITY: float = 14.0
const SIZE: float = 0.34
const LIFETIME: float = 4.0
const HIT_RADIUS: float = 0.55
const NUDGE: float = 2.2
## However big the crowd, a fighter still gets to see something between two hits.
const MERCY_TIME: float = 0.9


class Food:
	var id: int
	var position: Vector3
	var velocity: Vector3
	var spin: Vector3
	var color: Color
	var age: float = 0.0
	var mesh: MeshInstance3D


var arena: MatchArena

var _foods: Array[Food] = []
var _pool: Array[MeshInstance3D] = []
var _next_id: int = 0
## Server only: peer_id -> when the next hit counts.
var _mercy_until: Dictionary[int, float] = {}


func _ready() -> void:
	var material: StandardMaterial3D = WeaponView.create_prop_material()
	for index: int in POOL_SIZE:
		var mesh: MeshInstance3D = MeshInstance3D.new()
		mesh.material_override = material
		mesh.scale = Vector3.ONE * SIZE
		mesh.visible = false
		mesh.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(mesh)
		_pool.append(mesh)


## Server only.
func throw_food(origin: Vector3, direction: Vector3) -> void:
	_next_id += 1
	for peer: int in WeaponMaster.ready_peers:
		_show_throw.rpc_id(peer, _next_id, origin + direction * 0.5, direction * SPEED + Vector3.UP * LIFT, randi() % COLORS.size())


@rpc("authority", "call_local", "reliable")
func _show_throw(id: int, origin: Vector3, velocity: Vector3, kind: int) -> void:
	if _pool.is_empty():
		return
	var food: Food = Food.new()
	food.id = id
	food.position = origin
	food.velocity = velocity
	food.spin = Vector3(randf_range(-9.0, 9.0), randf_range(-9.0, 9.0), 0.0)
	food.color = COLORS.values()[kind]
	food.mesh = _pool.pop_back()
	food.mesh.mesh = WeaponLibrary.get_instance().props[COLORS.keys()[kind]]
	food.mesh.position = origin
	food.mesh.visible = true
	_foods.append(food)
	Sfx.play_at(&"land", origin, -8.0, 1.6)


func _process(delta: float) -> void:
	for food: Food in _foods:
		food.mesh.position = food.mesh.position.lerp(food.position, 1.0 - exp(-40.0 * delta))
		food.mesh.rotation += food.spin * delta


func _physics_process(delta: float) -> void:
	for index: int in range(_foods.size() - 1, -1, -1):
		_step(_foods[index], delta)


func _step(food: Food, delta: float) -> void:
	food.age += delta
	food.velocity.y -= GRAVITY * delta
	var target: Vector3 = food.position + food.velocity * delta
	if multiplayer.is_server():
		var victim: Player = _find_victim(food.position, target)
		if victim != null:
			_hit(victim, food)
			for peer: int in WeaponMaster.ready_peers:
				_show_hit.rpc_id(peer, food.id, target)
			return
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(food.position, target, ShotSimulator.WORLD_LAYER)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		_burst(food, hit["position"], hit["normal"])
	elif food.age > LIFETIME:
		_remove(food)
	else:
		food.position = target


func _hit(victim: Player, food: Food) -> void:
	var now: float = Time.get_ticks_msec() / 1000.0
	if now < _mercy_until.get(victim.peer_id, 0.0):
		return
	_mercy_until[victim.peer_id] = now + MERCY_TIME
	victim.push(Vector3(food.velocity.x, 0.0, food.velocity.z).normalized() * NUDGE + Vector3.UP)
	victim.splatter(food.color)


func _find_victim(from: Vector3, to: Vector3) -> Player:
	for peer_id: int in WeaponMaster.tournament.fighters:
		var fighter: Player = arena.get_player(peer_id)
		if fighter == null or not fighter.alive:
			continue
		var feet: Vector3 = fighter.global_position
		var closest: PackedVector3Array = Geometry3D.get_closest_points_between_segments(from, to, feet + Vector3.UP * 0.3, feet + Vector3.UP * (1.6 - fighter.get_drop()))
		if closest[0].distance_to(closest[1]) < HIT_RADIUS:
			return fighter
	return null


@rpc("authority", "call_local", "reliable")
func _show_hit(id: int, point: Vector3) -> void:
	for food: Food in _foods:
		if food.id == id:
			_burst(food, point, Vector3.UP)
			return


func _burst(food: Food, point: Vector3, normal: Vector3) -> void:
	arena.effects.impact_body(point, normal, food.color)
	Sfx.play_at(&"splat", point, 0.0)
	_remove(food)


func _remove(food: Food) -> void:
	food.mesh.visible = false
	_pool.append(food.mesh)
	_foods.erase(food)
