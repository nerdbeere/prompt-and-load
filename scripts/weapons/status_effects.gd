class_name StatusEffects
extends RefCounted
## What elements do to one player. Lives on the server; clients see the flags.

enum Flag { BURNING = 1, SLOWED = 2, FROZEN = 4, SHOCKED = 8, CORRODED = 16, SLAGGED = 32 }

const TICK: float = 0.5
const SLAG_FACTOR: float = 1.6
const SLOW_FACTOR: float = 0.55
## Ice hits in quick succession that freeze somebody solid.
const HITS_TO_FREEZE: int = 4
const FREEZE_TIME: float = 1.0
## After thawing, so nobody is locked down.
const FREEZE_IMMUNITY: float = 4.0
const DURATIONS: Dictionary[int, float] = {
	Flag.BURNING: 3.0, Flag.SLOWED: 2.2, Flag.SHOCKED: 1.4, Flag.CORRODED: 6.0, Flag.SLAGGED: 5.0,
}
const TICK_DAMAGE: Dictionary[int, float] = {Flag.BURNING: 7.0, Flag.CORRODED: 4.0}


var _until: Dictionary[int, float] = {}
## Flag -> the shot to credit when the element finishes the job.
var _sources: Dictionary[int, Shot] = {}
var _next_tick_at: float = 0.0
var _ice_hits: int = 0
var _unfreezable_until: float = 0.0


func apply(shot: Shot, now: float) -> void:
	var flag: int = 0
	match shot.element:
		"fire":
			flag = Flag.BURNING
		"acid":
			flag = Flag.CORRODED
		"shock":
			flag = Flag.SHOCKED
		"slag":
			flag = Flag.SLAGGED
		"ice":
			flag = Flag.SLOWED
			_ice_hits = _ice_hits + 1 if has(Flag.SLOWED, now) else 1
			if _ice_hits >= HITS_TO_FREEZE and now >= _unfreezable_until:
				_until[Flag.FROZEN] = now + FREEZE_TIME
				_unfreezable_until = now + FREEZE_TIME + FREEZE_IMMUNITY
				_ice_hits = 0
	if flag == 0:
		return
	if not has(Flag.BURNING, now) and not has(Flag.CORRODED, now):
		_next_tick_at = now + TICK
	_until[flag] = now + DURATIONS[flag]
	_sources[flag] = shot


func has(flag: int, now: float) -> bool:
	return now < _until.get(flag, 0.0)


func get_flags(now: float) -> int:
	var flags: int = 0
	for flag: int in _until:
		if now < _until[flag]:
			flags |= flag
	return flags


## Flags whose damage is due now, with the shots to credit.
func take_due_ticks(now: float) -> Dictionary[int, Shot]:
	var due: Dictionary[int, Shot] = {}
	if now < _next_tick_at:
		return due
	_next_tick_at = now + TICK
	for flag: int in TICK_DAMAGE:
		if has(flag, now):
			due[flag] = _sources[flag]
	return due


func clear() -> void:
	_until.clear()
	_sources.clear()
	_ice_hits = 0
