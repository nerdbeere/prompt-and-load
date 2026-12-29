class_name StatusEffects
extends RefCounted
## What elements do to one player. Lives on the server; clients see the flags.

enum Flag { BURNING = 1, SLOWED = 2, FROZEN = 4, SHOCKED = 8, CORRODED = 16, SLAGGED = 32 }

## Worst first.
const NAMES: Dictionary[int, String] = {
	Flag.FROZEN: "Frozen", Flag.BURNING: "On fire", Flag.CORRODED: "Melting", Flag.SHOCKED: "Shocked", Flag.SLAGGED: "Slimed", Flag.SLOWED: "Chilled",
}
const DESCRIPTIONS: Dictionary[int, String] = {
	Flag.FROZEN: "You cannot move", Flag.BURNING: "You are losing health", Flag.CORRODED: "You are losing health",
	Flag.SHOCKED: "No sprint, shaky aim", Flag.SLAGGED: "You take 60% more damage", Flag.SLOWED: "You are slow",
}
const COLORS: Dictionary[int, Color] = {
	Flag.FROZEN: Color("9fe6ff"), Flag.BURNING: Color("ff7a24"), Flag.CORRODED: Color("8ce63c"),
	Flag.SHOCKED: Color("fff04a"), Flag.SLAGGED: Color("b465ff"), Flag.SLOWED: Color("bfeaff"),
}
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


## Returns the flags that were not set before.
func apply(shot: Shot, now: float) -> int:
	var before: int = get_flags(now)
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
		return 0
	if not has(Flag.BURNING, now) and not has(Flag.CORRODED, now):
		_next_tick_at = now + TICK
	_until[flag] = now + DURATIONS[flag]
	_sources[flag] = shot
	return get_flags(now) & ~before


func has(flag: int, now: float) -> bool:
	return now < _until.get(flag, 0.0)


func get_flags(now: float) -> int:
	var flags: int = 0
	for flag: int in _until:
		if now < _until[flag]:
			flags |= flag
	return flags


## Flag -> seconds left, for everything active.
func get_times_left(now: float) -> Dictionary[int, float]:
	var times: Dictionary[int, float] = {}
	for flag: int in _until:
		if now < _until[flag]:
			times[flag] = _until[flag] - now
	return times


## The worst effect among the flags, or 0.
static func get_worst(flags: int) -> int:
	for flag: int in NAMES:
		if flags & flag:
			return flag
	return 0


static func describe(flags: int) -> String:
	var names: Array[String] = []
	for flag: int in NAMES:
		if flags & flag:
			names.append(NAMES[flag])
	return " + ".join(names)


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
