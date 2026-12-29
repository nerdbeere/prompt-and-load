class_name DeathCircle
extends MeshInstance3D
## Sudden death in Team Deathmatch: when a round drags on, a burning circle closes in on the middle
## of the map. Every peer draws it from its own round clock, the server hurts whoever is outside.

signal warned
signal started

const WARNING_AT: float = 50.0
const START_AT: float = 60.0
const CLOSED_AT: float = 115.0
## Covers the corners of the map.
const START_RADIUS: float = 62.0
const END_RADIUS: float = 8.0
const TICK_TIME: float = 0.5
## Damage per tick when it starts and when it has closed, for players with the usual health.
const DAMAGE: Vector2 = Vector2(6.0, 16.0)

var arena: MatchArena

## Seconds since the round began; negative while there is no circle to come.
var _elapsed: float = -1.0
var _next_tick_at: float = 0.0


func _ready() -> void:
	visible = false
	WeaponMaster.phase_changed.connect(_on_phase_changed)


## True once it has started and the point is outside.
func is_outside(point: Vector3) -> bool:
	return visible and Vector2(point.x, point.z).length() > get_radius()


func get_radius() -> float:
	return lerpf(START_RADIUS, END_RADIUS, clampf(inverse_lerp(START_AT, CLOSED_AT, _elapsed), 0.0, 1.0))


func _on_phase_changed() -> void:
	var runs: bool = WeaponMaster.teams.is_active and WeaponMaster.phase == WeaponMaster.Phase.PLAYING
	_elapsed = 0.0 if runs else -1.0
	_next_tick_at = START_AT
	visible = false


func _physics_process(delta: float) -> void:
	if _elapsed < 0.0:
		return
	var before: float = _elapsed
	_elapsed += delta
	if before < WARNING_AT and _elapsed >= WARNING_AT:
		warned.emit()
	if _elapsed < START_AT:
		return
	if not visible:
		visible = true
		started.emit()
	scale = Vector3(get_radius(), 1.0, get_radius())
	if multiplayer.is_server() and _elapsed >= _next_tick_at:
		_next_tick_at += TICK_TIME
		_burn()


func _burn() -> void:
	var damage: float = remap(get_radius(), START_RADIUS, END_RADIUS, DAMAGE.x, DAMAGE.y) * WeaponMaster.rules.health / MatchRules.DEFAULT_HEALTH
	for player: Player in arena.get_players():
		if player.alive and is_outside(player.net_position):
			player.apply_damage(damage, null, Vector3(player.net_position.x, 0.0, player.net_position.z) * 1.2, player.net_position + Vector3.UP, false)
