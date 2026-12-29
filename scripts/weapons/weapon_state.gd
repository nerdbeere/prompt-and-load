class_name WeaponState
extends RefCounted
## Ammo, cooldown, heat and reload rules for one carried weapon.
## The owning client runs one copy for prediction and the server runs the copy that counts.

const BURST_SIZE: int = 3
const BURST_PAUSE: float = 0.32
## Shots until a spin-up weapon is at full speed, or a steadying one at its steadiest.
const SHOTS_TO_FULL_HEAT: float = 12.0
const COOL_DOWN_TIME: float = 0.45
const COLD_FIRE_RATE: float = 0.3

var weapon: WeaponData
var ammo: int
var reloading: bool = false
## 0 cold, 1 after firing without a pause.
var heat: float = 0.0

var _next_shot_at: float
var _reload_done_at: float = 0.0
var _burst_shots: int = 0


func _init(new_weapon: WeaponData, ready_at: float) -> void:
	weapon = new_weapon
	ammo = weapon.magazine_size
	_next_shot_at = ready_at


## Keeps the weapon from firing before `time`, after it was put in the hands.
func hold_fire_until(time: float) -> void:
	_next_shot_at = maxf(_next_shot_at, time)
	_burst_shots = 0


## Finishes a due reload. Returns true when it did.
func update(now: float) -> bool:
	if not reloading or now < _reload_done_at:
		return false
	reloading = false
	ammo = weapon.magazine_size
	return true


func cancel_reload() -> void:
	reloading = false


func is_ready(now: float) -> bool:
	return not reloading and ammo > 0 and now >= _next_shot_at


## `tolerance` lets the server accept shots that network jitter delivered early. The
## cooldown still accumulates from the scheduled time, so it cannot raise the fire rate.
func try_fire(now: float, tolerance: float = 0.0) -> bool:
	update(now + tolerance)
	if reloading or ammo <= 0 or now + tolerance < _next_shot_at:
		return false
	if now > _next_shot_at + COOL_DOWN_TIME:
		heat = 0.0
	var interval: float = 1.0 / weapon.fire_rate
	if weapon.fire_mode == "spinup":
		interval /= lerpf(COLD_FIRE_RATE, 1.0, heat)
	elif weapon.fire_mode == "burst":
		_burst_shots = (_burst_shots + 1) % BURST_SIZE
		if _burst_shots == 0:
			interval = maxf(interval, BURST_PAUSE)
	if not weapon.is_melee():
		ammo -= 1
	heat = minf(heat + 1.0 / SHOTS_TO_FULL_HEAT, 1.0)
	_next_shot_at = maxf(_next_shot_at, now) + interval
	return true


func start_reload(now: float) -> bool:
	if weapon.is_melee() or reloading or ammo >= weapon.magazine_size:
		return false
	reloading = true
	heat = 0.0
	_burst_shots = 0
	_reload_done_at = now + weapon.reload_time
	return true


func refund(shots: int) -> void:
	ammo = mini(ammo + shots, weapon.magazine_size)


## Cone half-angle in degrees for the next shot.
func get_spread(aiming: bool) -> float:
	var spread: float = weapon.get_spread(aiming)
	if weapon.quirk == "steadies":
		return spread * lerpf(1.6, 0.1, heat)
	return spread + WeaponData.BLOOM[weapon.fire_mode] * heat * (WeaponData.AIMED_SPREAD if aiming else 1.0)
