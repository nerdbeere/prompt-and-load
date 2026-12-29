class_name MatchClock
extends Node
## The server's time, known to every peer, so that things can happen everywhere at the same moment.
## Clients ask for it now and then and trust the answer that took the shortest way.
## Child of WeaponMaster.

const FIRST_ANSWERS: int = 10
const FIRST_INTERVAL: float = 0.12
const INTERVAL: float = 2.0
## An old answer counts for a little less each time, because clocks drift apart.
const AGING: float = 0.0005

var is_synced: bool:
	get:
		return multiplayer.is_server() or _answers > 0

## Server time minus local time.
var _offset: float = 0.0
var _shortest: float = INF
var _answers: int = 0
var _next_ask_at: float = 0.0


## Seconds, the same on every peer.
func get_time() -> float:
	return _now() if multiplayer.is_server() else _now() + _offset


func reset() -> void:
	_offset = 0.0
	_shortest = INF
	_answers = 0


func _process(_delta: float) -> void:
	if multiplayer.is_server() or NetworkManager.players.is_empty() or _now() < _next_ask_at:
		return
	_next_ask_at = _now() + (FIRST_INTERVAL if _answers < FIRST_ANSWERS else INTERVAL)
	_ask.rpc_id(1, _now())


@rpc("any_peer", "call_remote", "unreliable")
func _ask(asked_at: float) -> void:
	if multiplayer.is_server():
		_answer.rpc_id(multiplayer.get_remote_sender_id(), asked_at, _now())


@rpc("authority", "call_remote", "unreliable")
func _answer(asked_at: float, server_time: float) -> void:
	var trip: float = _now() - asked_at
	_answers += 1
	_shortest += AGING
	if trip > _shortest:
		return
	_shortest = trip
	_offset = server_time + trip * 0.5 - _now()


static func _now() -> float:
	return Time.get_ticks_usec() / 1000000.0
