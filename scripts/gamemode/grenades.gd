class_name Grenades
extends Node3D
## Every grenade in the air, and the fires they leave. All peers fly them; the server decides where
## they bounce off people and where they go off, and corrects the others at every bounce.

const SPEED: float = 16.0
const LIFT: float = 3.6
const GRAVITY: float = 20.0
const FUSE_TIME: float = 1.9
## Share of the speed left after a bounce off the ground or a wall, and off a person.
const BOUNCE: float = 0.42
const BODY_BOUNCE: float = 0.2
const REST_SPEED: float = 1.4
const RADIUS: float = 0.09
const HIT_RADIUS: float = 0.5
## The hand that throws does not count as a hit.
const SAFE_TIME: float = 0.25
const POOL_SIZE: int = 32
const PREVIEW_DOTS: int = 36
const PREVIEW_STEP: float = 0.035
const FIRE_TICK: float = 0.4
## Per tick, on top of burning.
const FIRE_DAMAGE: float = 5.0
## Ice hits that freeze somebody solid; the blast itself is the first.
const FREEZE_HITS: int = StatusEffects.HITS_TO_FREEZE - 1

## In the order the numbers go over the network. damage: at the centre three quarters of it arrive.
## bursts: goes off at the first touch. burns: seconds the ground stays on fire.
const KINDS: Array[Dictionary] = [
	{"name": "Frag Grenade", "model": "bomb", "color": Color("ffd08a"), "damage": 200.0, "radius": 5.0, "impact": "explode", "element": "none", "bursts": false, "burns": 0.0},
	{"name": "Firebomb", "model": "soda", "color": Color("ff7a24"), "damage": 50.0, "radius": 3.6, "impact": "explode", "element": "fire", "bursts": true, "burns": 4.5},
	{"name": "Freeze Grenade", "model": "snowflake", "color": Color("9fe6ff"), "damage": 30.0, "radius": 5.0, "impact": "explode", "element": "ice", "bursts": false, "burns": 0.0},
	{"name": "Black Hole Grenade", "model": "puffer", "color": Color("b465ff"), "damage": 120.0, "radius": 3.0, "impact": "black_hole", "element": "none", "bursts": false, "burns": 0.0},
]


class Grenade:
	var id: int
	var kind: int
	var thrower_id: int
	var weapon_tier: int
	var position: Vector3
	var velocity: Vector3
	var age: float = 0.0
	var is_resting: bool = false
	var spin: float = 0.0
	var next_blink_at: float = 0.0
	var mesh: MeshInstance3D


class Fire:
	var position: Vector3
	var radius: float
	var time_left: float
	var next_tick_in: float = 0.0
	## Server only.
	var shot: Shot


var arena: MatchArena
var live: Array[Grenade] = []

var _fires: Array[Fire] = []
var _pool: Array[MeshInstance3D] = []
var _materials: Array[StandardMaterial3D] = []
## What a kill with each kind is credited to.
var _weapons: Array[WeaponData] = []
var _preview: MultiMeshInstance3D = MultiMeshInstance3D.new()
var _next_id: int = 0
## Server only: makes the order of kinds differ from match to match.
var _first_kind: int = randi() % KINDS.size()


func _ready() -> void:
	for kind: Dictionary in KINDS:
		_weapons.append(_create_weapon(kind))
		var material: StandardMaterial3D = WeaponView.create_prop_material()
		material.emission_enabled = true
		material.emission = kind["color"]
		_materials.append(material)
	for index: int in POOL_SIZE:
		var mesh: MeshInstance3D = MeshInstance3D.new()
		mesh.visible = false
		mesh.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(mesh)
		_pool.append(mesh)
	_build_preview()
	WeaponMaster.phase_changed.connect(_on_phase_changed)


static func _create_weapon(kind: Dictionary) -> WeaponData:
	var weapon: WeaponData = WeaponData.new()
	weapon.id = "grenade"
	weapon.display_name = kind["name"]
	weapon.sound = "launcher"
	weapon.damage = kind["damage"]
	weapon.blast_radius = kind["radius"]
	weapon.impact = kind["impact"]
	weapon.element = kind["element"]
	weapon.color_accent = kind["color"]
	weapon.headshot_multiplier = 1.0
	weapon.effective_range = 1000.0
	return weapon


## Server only. One kind for everybody per round, so that only skill decides; a surprise per life
## where there are no rounds.
func pick_kind() -> int:
	if WeaponMaster.teams.is_active:
		return (_first_kind + WeaponMaster.teams.round_index) % KINDS.size()
	if WeaponMaster.tournament.is_active:
		return (_first_kind + WeaponMaster.tournament.round_index) % KINDS.size()
	return randi() % KINDS.size()


#region Throwing

## Server only. With a melee weapon as the last one, a grenade must not win the match.
func throw_grenade(thrower: Player, kind: int, weapon_tier: int, origin: Vector3, direction: Vector3) -> void:
	_next_id += 1
	var tier: int = -1 if WeaponMaster.weapon_ladder[weapon_tier].is_melee() else weapon_tier
	for peer: int in WeaponMaster.ready_peers:
		_show_throw.rpc_id(peer, _next_id, kind, thrower.peer_id, tier, origin + direction * 0.3, get_velocity(direction))


static func get_velocity(direction: Vector3) -> Vector3:
	return direction * SPEED + Vector3.UP * LIFT


@rpc("authority", "call_local", "reliable")
func _show_throw(id: int, kind: int, thrower_id: int, weapon_tier: int, origin: Vector3, velocity: Vector3) -> void:
	if kind < 0 or kind >= KINDS.size():
		return
	if _pool.is_empty():
		_remove(live[0])
	var grenade: Grenade = Grenade.new()
	grenade.id = id
	grenade.kind = kind
	grenade.thrower_id = thrower_id
	grenade.weapon_tier = weapon_tier
	grenade.position = origin
	grenade.velocity = velocity
	grenade.mesh = _pool.pop_back()
	grenade.mesh.mesh = WeaponLibrary.get_instance().props[KINDS[kind]["model"]]
	grenade.mesh.material_override = _materials[kind]
	grenade.mesh.scale = Vector3.ONE * 0.3
	grenade.mesh.position = origin
	grenade.mesh.visible = true
	live.append(grenade)
	Sfx.play_at(&"knife_swing", origin, -4.0, 0.8)

#endregion

#region Flight

func _physics_process(delta: float) -> void:
	for index: int in range(live.size() - 1, -1, -1):
		_step(live[index], delta)
	for index: int in range(_fires.size() - 1, -1, -1):
		_burn(_fires[index], delta)


func _step(grenade: Grenade, delta: float) -> void:
	grenade.age += delta
	if multiplayer.is_server() and grenade.age >= FUSE_TIME:
		_go_off(grenade)
		return
	if grenade.is_resting:
		return
	var is_bursting: bool = KINDS[grenade.kind]["bursts"]
	var before: Vector3 = grenade.position
	var hit: Dictionary = _fly(grenade, delta)
	if multiplayer.is_server():
		var victim: Player = _find_victim(grenade, before)
		if victim != null and is_bursting:
			_go_off(grenade)
			return
		if victim != null:
			var away: Vector3 = victim.get_chest().direction_to(before)
			grenade.position = before
			grenade.velocity = Vector3(away.x, 0.2, away.z).normalized() * grenade.velocity.length() * BODY_BOUNCE
			_send_correction(grenade)
			return
	if hit.is_empty():
		return
	if is_bursting:
		if multiplayer.is_server():
			_go_off(grenade)
		else:
			# The server's word is on its way.
			grenade.is_resting = true
		return
	if multiplayer.is_server():
		_send_correction(grenade)
	if grenade.velocity.length() > 1.0:
		Sfx.play_at(&"stick", grenade.position, -10.0, 1.5)


## Moves it by one step and bounces it off the world. Returns what it hit. The preview uses it too.
func _fly(grenade: Grenade, delta: float) -> Dictionary:
	grenade.velocity.y -= GRAVITY * delta
	var target: Vector3 = grenade.position + grenade.velocity * delta
	var hit: Dictionary = arena.shots.cast(grenade.position, target + grenade.velocity.normalized() * RADIUS)
	if hit.is_empty():
		grenade.position = target
		return hit
	var normal: Vector3 = hit["normal"]
	grenade.position = hit["position"] + normal * (RADIUS + 0.01)
	grenade.velocity = grenade.velocity.bounce(normal) * BOUNCE
	if normal.y > 0.7 and grenade.velocity.length() < REST_SPEED:
		grenade.velocity = Vector3.ZERO
		grenade.is_resting = true
	return hit


func _find_victim(grenade: Grenade, before: Vector3) -> Player:
	for player: Player in arena.get_players():
		if not player.alive or player.is_spectating() or (player.peer_id == grenade.thrower_id and grenade.age < SAFE_TIME):
			continue
		var feet: Vector3 = player.global_position
		var closest: PackedVector3Array = Geometry3D.get_closest_points_between_segments(before, grenade.position, feet + Vector3.UP * 0.3, feet + Vector3.UP * (1.6 - player.get_drop()))
		if closest[0].distance_to(closest[1]) < HIT_RADIUS and grenade.velocity.dot(closest[1] - before) > 0.0:
			return player
	return null


func _send_correction(grenade: Grenade) -> void:
	for peer: int in WeaponMaster.ready_peers:
		if peer != multiplayer.get_unique_id():
			_correct.rpc_id(peer, grenade.id, grenade.position, grenade.velocity, grenade.is_resting)


@rpc("authority", "call_remote", "reliable")
func _correct(id: int, position_: Vector3, velocity: Vector3, is_resting: bool) -> void:
	for grenade: Grenade in live:
		if grenade.id == id:
			grenade.position = position_
			grenade.velocity = velocity
			grenade.is_resting = is_resting


func _process(delta: float) -> void:
	for grenade: Grenade in live:
		grenade.mesh.position = grenade.mesh.position.lerp(grenade.position, 1.0 - exp(-45.0 * delta))
		if not grenade.is_resting:
			grenade.spin += delta * 11.0
			grenade.mesh.basis = Basis.from_euler(Vector3(grenade.spin, grenade.spin * 0.4, 0.0)).scaled(Vector3.ONE * 0.3)
		# Blinks and ticks faster and faster.
		if grenade.age >= grenade.next_blink_at:
			var hurry: float = clampf(grenade.age / FUSE_TIME, 0.0, 1.0)
			grenade.next_blink_at = grenade.age + lerpf(0.3, 0.07, hurry)
			arena.effects.projectile_trail(grenade.position, KINDS[grenade.kind]["color"], 1.0)
			if grenade.is_resting or hurry > 0.35:
				Sfx.play_at(&"dry_fire", grenade.position, -7.0, 1.3 + hurry * 0.6)
	for material_index: int in _materials.size():
		_materials[material_index].emission_energy_multiplier = 0.25 + 0.45 * absf(sin(Time.get_ticks_msec() * 0.012))

#endregion

#region Going off

## Server only.
func _go_off(grenade: Grenade) -> void:
	var kind: Dictionary = KINDS[grenade.kind]
	var shot: Shot = Shot.create(_weapons[grenade.kind], grenade.weapon_tier, grenade.thrower_id)
	var center: Vector3 = grenade.position + Vector3.UP * 0.15
	for peer: int in WeaponMaster.ready_peers:
		_show_end.rpc_id(peer, grenade.id, center, grenade.kind)
	arena.hits.resolve_impact(shot, center, Vector3.UP, null)
	if kind["element"] == "ice":
		_freeze(shot, center)
	if kind["burns"] > 0.0:
		_fires.back().shot = shot


func _freeze(shot: Shot, center: Vector3) -> void:
	for player: Player in arena.get_players():
		if _reaches(shot, player, center, shot.blast_radius):
			for hit: int in FREEZE_HITS:
				player.afflict(shot)


## Enemies only: whoever throws it can walk through their own fire, as with every blast.
func _reaches(shot: Shot, player: Player, center: Vector3, radius: float) -> bool:
	return player.alive and WeaponMaster.is_enemy(shot.shooter_id, player.peer_id) and center.distance_to(player.get_chest()) - 0.5 <= radius \
			and arena.shots.has_clear_path(center, player.get_chest())


@rpc("authority", "call_local", "reliable")
func _show_end(id: int, center: Vector3, kind: int) -> void:
	for grenade: Grenade in live:
		if grenade.id == id:
			_remove(grenade)
			break
	if kind < 0 or kind >= KINDS.size() or KINDS[kind]["burns"] <= 0.0:
		return
	var fire: Fire = Fire.new()
	var ground: Dictionary = arena.shots.cast(center, center + Vector3.DOWN * 4.0)
	fire.position = ground["position"] if not ground.is_empty() else center
	fire.radius = KINDS[kind]["radius"]
	fire.time_left = KINDS[kind]["burns"]
	_fires.append(fire)


func _burn(fire: Fire, delta: float) -> void:
	fire.time_left -= delta
	if fire.time_left <= 0.0:
		_fires.erase(fire)
		return
	# Flames everywhere on the ground, fewer towards the end.
	for index: int in 2:
		if randf() < delta * 60.0 * minf(fire.time_left, 1.0):
			var offset: Vector2 = Vector2.from_angle(randf() * TAU) * fire.radius * sqrt(randf())
			arena.effects.flame(fire.position + Vector3(offset.x, 0.1, offset.y))
	fire.next_tick_in -= delta
	if not multiplayer.is_server() or fire.next_tick_in > 0.0 or fire.shot == null:
		return
	fire.next_tick_in = FIRE_TICK
	for player: Player in arena.get_players():
		var away: Vector3 = player.global_position - fire.position
		if absf(away.y) < 1.2 and Vector2(away.x, away.z).length() < fire.radius and _reaches(fire.shot, player, fire.position + Vector3.UP * 0.4, fire.radius + 1.0):
			arena.hits.hit_player(player, HitResolver._without_impact(fire.shot), FIRE_DAMAGE, player.get_chest(), Vector3.DOWN, false)


## The nearest live grenade that can hurt somebody, or nothing.
func find_threat(player: Player, reach: float) -> Dictionary:
	var threat: Dictionary = {}
	var nearest: float = reach
	for grenade: Grenade in live:
		var distance: float = grenade.position.distance_to(player.global_position)
		if distance < nearest and (grenade.thrower_id == player.peer_id or WeaponMaster.can_hurt(grenade.thrower_id, player.peer_id)):
			nearest = distance
			threat = {"id": grenade.id, "position": grenade.position, "radius": KINDS[grenade.kind]["radius"], "color": KINDS[grenade.kind]["color"], "is_own": grenade.thrower_id == player.peer_id}
	return threat


## The middle of the fire somebody stands in, or Vector3.INF.
func find_fire(point: Vector3) -> Vector3:
	for fire: Fire in _fires:
		if Vector2(point.x - fire.position.x, point.z - fire.position.z).length() < fire.radius and absf(point.y - fire.position.y) < 1.5:
			return fire.position
	return Vector3.INF


func _remove(grenade: Grenade) -> void:
	grenade.mesh.visible = false
	_pool.append(grenade.mesh)
	live.erase(grenade)


## Nothing from the last round goes off in the next one.
func _on_phase_changed() -> void:
	if WeaponMaster.phase == WeaponMaster.Phase.PLAYING:
		return
	for grenade: Grenade in live.duplicate():
		_remove(grenade)
	_fires.clear()
	hide_preview()

#endregion

#region Preview, for whoever is about to throw

func _build_preview() -> void:
	var dot: SphereMesh = SphereMesh.new()
	dot.radius = 0.035
	dot.height = 0.07
	dot.radial_segments = 6
	dot.rings = 3
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	dot.material = material
	_preview.multimesh = MultiMesh.new()
	_preview.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_preview.multimesh.use_colors = true
	_preview.multimesh.mesh = dot
	_preview.multimesh.instance_count = PREVIEW_DOTS
	_preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_preview.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_preview.custom_aabb = AABB(Vector3.ONE * -200.0, Vector3.ONE * 400.0)
	_preview.visible = false
	add_child(_preview)


## Shows the way up to the first bounce, with a bigger dot where it lands.
func show_preview(kind: int, origin: Vector3, direction: Vector3) -> void:
	var ghost: Grenade = Grenade.new()
	ghost.position = origin + direction * 0.3
	ghost.velocity = get_velocity(direction)
	var color: Color = KINDS[kind]["color"]
	var landed: bool = false
	for index: int in PREVIEW_DOTS:
		var size: float = 0.0
		if not landed:
			landed = not _fly(ghost, PREVIEW_STEP).is_empty()
			# The first dots would sit right in front of the eyes.
			size = 4.5 if landed else (0.0 if index < 3 else 1.0)
		_preview.multimesh.set_instance_transform(index, Transform3D(Basis.from_scale(Vector3.ONE * maxf(size, 0.0001)), ghost.position))
		_preview.multimesh.set_instance_color(index, Color(color, 0.85 if landed else 0.6))
	_preview.visible = true


func hide_preview() -> void:
	_preview.visible = false

#endregion
