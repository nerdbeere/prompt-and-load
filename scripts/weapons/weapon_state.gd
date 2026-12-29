class_name WeaponState
extends RefCounted
## Ammo, cooldown and reload rules for one equipped weapon.
## The owning client runs one copy for prediction and the server runs the copy that counts.

const BURST_SIZE: int = 3
const BURST_PAUSE: float = 0.32

var weapon: WeaponData
var ammo: int
var reloading: bool = false

var _next_shot_at: float
var _reload_done_at: float = 0.0
var _burst_shots: int = 0


func _init(new_weapon: WeaponData, ready_at: float) -> void:
	weapon = new_weapon
	ammo = weapon.magazine_size
	_next_shot_at = ready_at


## Finishes a due reload. Returns true when it did.
func update(now: float) -> bool:
	if not reloading or now < _reload_done_at:
		return false
	reloading = false
	ammo = weapon.magazine_size
	return true


## `tolerance` lets the server accept shots that network jitter delivered early. The
## cooldown still accumulates from the scheduled time, so it cannot raise the fire rate.
func try_fire(now: float, tolerance: float = 0.0) -> bool:
	update(now + tolerance)
	if reloading or ammo <= 0 or now + tolerance < _next_shot_at:
		return false
	ammo -= 1
	var interval: float = 1.0 / weapon.fire_rate
	if weapon.fire_mode == "burst":
		_burst_shots = (_burst_shots + 1) % BURST_SIZE
		if _burst_shots == 0:
			interval = maxf(interval, BURST_PAUSE)
	_next_shot_at = maxf(_next_shot_at, now) + interval
	return true


func start_reload(now: float) -> bool:
	if reloading or ammo >= weapon.magazine_size:
		return false
	reloading = true
	_burst_shots = 0
	_reload_done_at = now + weapon.reload_time
	return true
