class_name MatchStats
extends Node
## Who did what in this match, for the table behind the Tab key. Child of WeaponMaster.
## The server counts, clients hold a mirror.

signal changed

## At most this often, however much damage is dealt.
const SEND_INTERVAL: float = 0.5
const PING_INTERVAL: float = 2.0


class Entry:
	var kills: int = 0
	var deaths: int = 0
	var headshots: int = 0
	var damage: float = 0.0
	## Milliseconds to the host and back.
	var ping: int = 0


var entries: Dictionary[int, Entry] = {}

var _is_dirty: bool = false
var _next_send_in: float = 0.0
var _next_ping_in: float = 0.0


func reset() -> void:
	entries.clear()
	changed.emit()


## Server only.
func begin() -> void:
	entries.clear()
	for peer_id: int in NetworkManager.players.keys() + WeaponMaster.bots:
		entries[peer_id] = Entry.new()
	_is_dirty = true


## Server only. Damage and kills among teammates bring nothing.
func record_damage(attacker_id: int, victim_id: int, amount: float) -> void:
	if attacker_id != 0 and WeaponMaster.is_enemy(attacker_id, victim_id):
		_get_entry(attacker_id).damage += amount
		_is_dirty = true


## Server only.
func record_kill(killer_id: int, victim_id: int, is_headshot: bool) -> void:
	_get_entry(victim_id).deaths += 1
	if killer_id != 0 and WeaponMaster.is_enemy(killer_id, victim_id):
		_get_entry(killer_id).kills += 1
		_get_entry(killer_id).headshots += int(is_headshot)
	_is_dirty = true


## Server only.
func remove_player(peer_id: int) -> void:
	entries.erase(peer_id)
	_is_dirty = true


## Most kills first, then fewest deaths.
func get_ranking() -> Array[int]:
	var ranking: Array[int] = entries.keys()
	ranking.sort_custom(func(a: int, b: int) -> bool:
		if entries[a].kills != entries[b].kills:
			return entries[a].kills > entries[b].kills
		return entries[a].deaths < entries[b].deaths)
	return ranking


func _get_entry(peer_id: int) -> Entry:
	if not entries.has(peer_id):
		entries[peer_id] = Entry.new()
	return entries[peer_id]


func _process(delta: float) -> void:
	if not multiplayer.is_server() or WeaponMaster.phase == WeaponMaster.Phase.LOBBY:
		return
	_next_send_in -= delta
	_next_ping_in -= delta
	if _next_ping_in <= 0.0:
		_next_ping_in = PING_INTERVAL
		_measure_pings()
	if _is_dirty and _next_send_in <= 0.0:
		_next_send_in = SEND_INTERVAL
		_is_dirty = false
		var data: Dictionary = {}
		for peer_id: int in entries:
			var entry: Entry = entries[peer_id]
			data[peer_id] = [entry.kills, entry.deaths, entry.headshots, entry.damage, entry.ping]
		_sync.rpc(data)


func _measure_pings() -> void:
	var enet: ENetMultiplayerPeer = multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if enet == null:
		return
	for peer_id: int in multiplayer.get_peers():
		if entries.has(peer_id):
			entries[peer_id].ping = roundi(enet.get_peer(peer_id).get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))
			_is_dirty = true


@rpc("authority", "call_local", "reliable")
func _sync(data: Dictionary) -> void:
	if not multiplayer.is_server():
		entries.clear()
		for peer_id: int in data:
			var entry: Entry = _get_entry(peer_id)
			entry.kills = data[peer_id][0]
			entry.deaths = data[peer_id][1]
			entry.headshots = data[peer_id][2]
			entry.damage = data[peer_id][3]
			entry.ping = data[peer_id][4]
	changed.emit()
