class_name Reticle
extends Control
## Everything drawn around the crosshair: spread, hit markers, reload progress, damage direction.

const COLOR: Color = Color("f4ead5")
const SHADOW: Color = Color(0.08, 0.08, 0.09, 0.55)
const KILL_COLOR: Color = Color("ff7a3d")
const DAMAGE_COLOR: Color = Color("e5383b")
const LINE_LENGTH: float = 7.0
const MIN_GAP: float = 4.0
const HIT_TIME: float = 0.22
const DAMAGE_TIME: float = 1.1
const DAMAGE_RADIUS: float = 120.0

var player: Player

var _gap: float = 12.0
var _bloom: float = 0.0
var _hit_left: float = 0.0
var _hit_was_lethal: bool = false
var _reload_time: float = 0.0
var _reload_elapsed: float = 0.0
## Source position -> seconds left to show it.
var _damage_sources: Dictionary[Vector3, float] = {}


func show_hit(lethal: bool) -> void:
	_hit_left = HIT_TIME * (1.8 if lethal else 1.0)
	_hit_was_lethal = lethal


func show_damage(source: Vector3) -> void:
	_damage_sources[source] = DAMAGE_TIME


func show_reload(duration: float) -> void:
	_reload_time = duration
	_reload_elapsed = 0.0


func cancel_reload() -> void:
	_reload_time = 0.0


func bloom() -> void:
	_bloom = minf(_bloom + 5.0, 16.0)


func _process(delta: float) -> void:
	if player == null:
		return
	_hit_left = maxf(_hit_left - delta, 0.0)
	_bloom = lerpf(_bloom, 0.0, 1.0 - exp(-11.0 * delta))
	if _reload_time > 0.0:
		_reload_elapsed += delta
		if _reload_elapsed >= _reload_time:
			_reload_time = 0.0
	for source: Vector3 in _damage_sources.keys():
		_damage_sources[source] -= delta
		if _damage_sources[source] <= 0.0:
			_damage_sources.erase(source)
	var spread: float = player.weapon.get_spread(player.is_aiming())
	var spread_pixels: float = tan(deg_to_rad(spread)) / tan(deg_to_rad(player.get_view_fov()) * 0.5) * size.y * 0.5
	_gap = lerpf(_gap, maxf(spread_pixels, MIN_GAP), 1.0 - exp(-18.0 * delta))
	queue_redraw()


func _draw() -> void:
	if player == null:
		return
	var center: Vector2 = size * 0.5
	if player.alive:
		var in_scope: bool = player.weapon.is_scoped() and player.is_aiming()
		if not in_scope:
			_draw_crosshair(center)
		if _reload_time > 0.0:
			draw_arc(center, 24.0, 0.0, TAU, 40, SHADOW, 5.0, true)
			draw_arc(center, 24.0, -PI * 0.5, -PI * 0.5 + TAU * _reload_elapsed / _reload_time, 40, COLOR, 3.0, true)
	if _hit_left > 0.0:
		_draw_hit_marker(center)
	for source: Vector3 in _damage_sources:
		_draw_damage(center, source, _damage_sources[source] / DAMAGE_TIME)


func _draw_crosshair(center: Vector2) -> void:
	draw_circle(center, 2.6, SHADOW)
	draw_circle(center, 1.5, COLOR)
	var visibility: float = 1.0 - player.aim_amount
	if visibility <= 0.0 or _reload_time > 0.0:
		return
	for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		var from: Vector2 = center + direction * (_gap + _bloom + 2.0)
		draw_line(from - direction, from + direction * (LINE_LENGTH + 1.0), Color(SHADOW, SHADOW.a * visibility), 4.0)
		draw_line(from, from + direction * LINE_LENGTH, Color(COLOR, visibility), 2.0)


func _draw_hit_marker(center: Vector2) -> void:
	var progress: float = _hit_left / HIT_TIME
	var inner: float = 6.0 + minf(progress, 1.0) * 4.0
	var length: float = 11.0 if _hit_was_lethal else 7.0
	var color: Color = Color(KILL_COLOR if _hit_was_lethal else Color.WHITE, minf(progress * 1.5, 1.0))
	for corner: Vector2 in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
		var direction: Vector2 = corner.normalized()
		draw_line(center + direction * inner, center + direction * (inner + length), color, 3.0 if _hit_was_lethal else 2.0, true)


func _draw_damage(center: Vector2, source: Vector3, strength: float) -> void:
	var camera: Camera3D = get_viewport().get_camera_3d()
	var offset: Vector3 = camera.global_transform.affine_inverse() * source
	var angle: float = Vector2(offset.x, offset.z).angle()
	draw_arc(center, DAMAGE_RADIUS, angle - 0.32, angle + 0.32, 20, Color(DAMAGE_COLOR, strength), 9.0 * strength + 2.0, true)
