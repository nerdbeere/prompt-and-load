class_name Reticle
extends Control
## Everything drawn around the crosshair: spread, hit markers, reload progress, damage direction.

const COLOR: Color = Color("f4ead5")
const SHADOW: Color = Color(0.08, 0.08, 0.09, 0.55)
const HEADSHOT_COLOR: Color = Color("ffc531")
const KILL_COLOR: Color = Color("ff7a3d")
const DAMAGE_COLOR: Color = Color("e5383b")
const LINE_LENGTH: float = 7.0
const MIN_GAP: float = 4.0
const HIT_TIME: float = 0.22
const DAMAGE_TIME: float = 1.1
const DAMAGE_RADIUS: float = 120.0
const THREAT_RADIUS: float = 165.0
## Metres around a grenade in which people are warned, on top of its blast.
const THREAT_MARGIN: float = 1.5
const AMOUNT_TIME: float = 0.85
const EFFECT_TIME: float = 1.5
const MAX_AMOUNTS: int = 24


## A number, or the name of an effect, floating up from where a shot landed.
class Amount:
	var value: float
	## Shown instead of the number.
	var text: String = ""
	var duration: float = AMOUNT_TIME
	var point: Vector3
	var drift: Vector2
	var offset: Vector2 = Vector2.ZERO
	var is_headshot: bool
	var color: Color
	var age: float = 0.0

var player: Player

var _gap: float = 12.0
var _bloom: float = 0.0
var _hit_left: float = 0.0
var _hit_was_lethal: bool = false
var _hit_was_headshot: bool = false
var _charge: float = 0.0
var _amounts: Array[Amount] = []
var _reload_time: float = 0.0
var _reload_elapsed: float = 0.0
## Source position -> seconds left to show it.
var _damage_sources: Dictionary[Vector3, float] = {}


func show_hit(lethal: bool, is_headshot: bool) -> void:
	_hit_was_headshot = is_headshot
	_hit_left = HIT_TIME * (1.8 if lethal else 1.0)
	_hit_was_lethal = lethal


func show_charge(amount: float) -> void:
	_charge = amount


## Quick hits on the same spot add up in one number, so beams and shotguns stay readable.
func show_amount(value: float, point: Vector3, is_headshot: bool, color: Color) -> void:
	if not _amounts.is_empty():
		var last: Amount = _amounts.back()
		if last.age < 0.12 and last.text.is_empty() and last.point.distance_to(point) < 1.5:
			last.value += value
			last.is_headshot = last.is_headshot or is_headshot
			last.age = 0.0
			return
	var amount: Amount = Amount.new()
	amount.value = value
	amount.point = point
	amount.drift = Vector2(randf_range(-34.0, 34.0), -62.0)
	amount.is_headshot = is_headshot
	amount.color = color
	_add_amount(amount)


## What a shot did besides damage: set on fire, frozen and so on.
func show_effect(flags: int, point: Vector3) -> void:
	var amount: Amount = Amount.new()
	amount.text = StatusEffects.describe(flags).to_upper()
	amount.point = point
	# Several at once go on top of each other.
	var recent: int = _amounts.filter(func(other: Amount) -> bool: return not other.text.is_empty() and other.age < 0.6).size()
	amount.offset = Vector2(0.0, -26.0 * recent)
	amount.drift = Vector2(0.0, -40.0)
	amount.color = StatusEffects.COLORS[StatusEffects.get_worst(flags)]
	amount.duration = EFFECT_TIME
	_add_amount(amount)


func _add_amount(amount: Amount) -> void:
	_amounts.append(amount)
	if _amounts.size() > MAX_AMOUNTS:
		_amounts.pop_front()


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
	for amount: Amount in _amounts.duplicate():
		amount.age += delta
		if amount.age > amount.duration:
			_amounts.erase(amount)
	for source: Vector3 in _damage_sources.keys():
		_damage_sources[source] -= delta
		if _damage_sources[source] <= 0.0:
			_damage_sources.erase(source)
	var spread: float = player.get_spread()
	var spread_pixels: float = tan(deg_to_rad(spread)) / tan(deg_to_rad(player.get_view_fov()) * 0.5) * size.y * 0.5
	_gap = lerpf(_gap, maxf(spread_pixels, MIN_GAP), 1.0 - exp(-18.0 * delta))
	queue_redraw()


func _draw() -> void:
	if player == null:
		return
	var center: Vector2 = size * 0.5
	if player.alive:
		var held: WeaponData = player.weapon
		var in_sight: bool = player.is_aiming() and (held.is_scoped() or held.has_glass())
		if not in_sight or (_reload_time > 0.0 and held.has_glass()):
			_draw_crosshair(center)
		elif held.is_scoped() and WeaponSight.SIGHTS[held.sight]["view"] == WeaponSight.View.DIGITAL:
			_draw_distance(center, held)
		if _reload_time > 0.0:
			draw_arc(center, 24.0, 0.0, TAU, 40, SHADOW, 5.0, true)
			draw_arc(center, 24.0, -PI * 0.5, -PI * 0.5 + TAU * _reload_elapsed / _reload_time, 40, COLOR, 3.0, true)
	if player.alive and not player.is_spectating():
		_draw_threat(center)
	if _charge > 0.0:
		draw_arc(center, 30.0, 0.0, TAU, 40, SHADOW, 6.0, true)
		draw_arc(center, 30.0, -PI * 0.5, -PI * 0.5 + TAU * _charge, 40, HEADSHOT_COLOR if _charge >= 1.0 else COLOR, 4.0, true)
	for amount: Amount in _amounts:
		_draw_amount(amount)
	if _hit_left > 0.0:
		_draw_hit_marker(center)
	for source: Vector3 in _damage_sources:
		_draw_damage(center, source, _damage_sources[source] / DAMAGE_TIME)


func _draw_crosshair(center: Vector2) -> void:
	draw_circle(center, 2.6, SHADOW)
	draw_circle(center, 1.5, COLOR)
	var visibility: float = 1.0 - player.aim_amount
	if visibility <= 0.0 or _reload_time > 0.0 or player.weapon.is_melee():
		return
	for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		var from: Vector2 = center + direction * (_gap + _bloom + 2.0)
		draw_line(from - direction, from + direction * (LINE_LENGTH + 1.0), Color(SHADOW, SHADOW.a * visibility), 4.0)
		draw_line(from, from + direction * LINE_LENGTH, Color(COLOR, visibility), 2.0)


## Digital scopes measure how far away things are. Red means beyond the weapon's range.
func _draw_distance(center: Vector2, held: WeaponData) -> void:
	var camera: Camera3D = get_viewport().get_camera_3d()
	var hit: Dictionary = player.arena.shots.look(player, camera.global_position, -camera.global_basis.z)
	var text: String = "– m"
	var color: Color = Color("73ff9e")
	if not hit.is_empty():
		var distance: float = camera.global_position.distance_to(hit["position"])
		text = "%d m" % roundi(distance)
		if distance > held.effective_range:
			color = Color("ff6a55")
	var place: Vector2 = center + Vector2(0.115, 0.145) * size.y
	draw_string_outline(get_theme_default_font(), place, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, 5, SHADOW)
	draw_string(get_theme_default_font(), place, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, color)


func _draw_hit_marker(center: Vector2) -> void:
	var progress: float = _hit_left / HIT_TIME
	var inner: float = 6.0 + minf(progress, 1.0) * 4.0
	var length: float = 11.0 if _hit_was_lethal else 7.0
	var tone: Color = KILL_COLOR if _hit_was_lethal else Color.WHITE
	if _hit_was_headshot:
		tone = HEADSHOT_COLOR
		length += 5.0
	var color: Color = Color(tone, minf(progress * 1.5, 1.0))
	for corner: Vector2 in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
		var direction: Vector2 = corner.normalized()
		draw_line(center + direction * inner, center + direction * (inner + length), color, 3.0 if _hit_was_lethal else 2.0, true)


func _draw_amount(amount: Amount) -> void:
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera.is_position_behind(amount.point):
		return
	var progress: float = amount.age / amount.duration
	var font_size: int = 34 if amount.is_headshot else 22
	font_size = roundi(font_size * lerpf(1.6, 1.0, minf(amount.age / 0.12, 1.0)))
	var text: String = amount.text if not amount.text.is_empty() else str(roundi(amount.value)) + ("!" if amount.is_headshot else "")
	var font: Font = get_theme_default_font()
	var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var place: Vector2 = camera.unproject_position(amount.point) + amount.offset + amount.drift * (1.0 - pow(1.0 - progress, 2.0)) + Vector2((18.0 if amount.text.is_empty() else 0.0) - width * 0.5, 0.0)
	var opacity: float = minf((1.0 - progress) * 2.5, 1.0)
	draw_string_outline(font, place, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 7, Color(SHADOW, opacity))
	draw_string(font, place, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(HEADSHOT_COLOR if amount.is_headshot else amount.color, opacity))


## A grenade close enough to hurt: where it is, and that it is urgent.
func _draw_threat(center: Vector2) -> void:
	var threat: Dictionary = player.arena.grenades.find_threat(player, 7.0)
	if threat.is_empty() or threat["is_own"] or player.global_position.distance_to(threat["position"]) > threat["radius"] + THREAT_MARGIN:
		return
	var camera: Camera3D = get_viewport().get_camera_3d()
	var offset: Vector3 = camera.global_transform.affine_inverse() * (threat["position"] as Vector3)
	var direction: Vector2 = Vector2(offset.x, offset.z).normalized()
	var place: Vector2 = center + direction * THREAT_RADIUS
	var side: Vector2 = direction.orthogonal()
	var color: Color = (threat["color"] as Color).lerp(Color.WHITE, 0.35 + 0.35 * sin(Time.get_ticks_msec() * 0.03))
	draw_circle(place, 23.0, Color(SHADOW, 0.8))
	draw_arc(place, 21.0, 0.0, TAU, 32, color, 3.0, true)
	draw_colored_polygon([place + direction * 37.0, place + direction * 25.0 + side * 9.0, place + direction * 25.0 - side * 9.0], color)
	var font: Font = get_theme_default_font()
	var width: float = font.get_string_size("!", HORIZONTAL_ALIGNMENT_LEFT, -1, 28).x
	draw_string(font, place + Vector2(-width * 0.5, 10.0), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, color)


func _draw_damage(center: Vector2, source: Vector3, strength: float) -> void:
	var camera: Camera3D = get_viewport().get_camera_3d()
	var offset: Vector3 = camera.global_transform.affine_inverse() * source
	var angle: float = Vector2(offset.x, offset.z).angle()
	draw_arc(center, DAMAGE_RADIUS, angle - 0.32, angle + 0.32, 20, Color(DAMAGE_COLOR, strength), 9.0 * strength + 2.0, true)
