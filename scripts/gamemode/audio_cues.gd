class_name AudioCues
extends Node
## Match feedback the whole table hears, plus the arena's outdoor bed.

const WIND_PATH: String = "res://assets/audio/wind.wav"


func _ready() -> void:
	WeaponMaster.tier_changed.connect(_on_tier_changed)
	WeaponMaster.match_won.connect(func(winner_id: int) -> void: _play_result(winner_id == multiplayer.get_unique_id()))
	WeaponMaster.tournament.finished.connect(func() -> void: _play_result(WeaponMaster.tournament.podium[0] == multiplayer.get_unique_id()))
	WeaponMaster.teams.match_won.connect(func(team: int) -> void: _play_result(team == WeaponMaster.teams.get_team(multiplayer.get_unique_id())))
	var wind: AudioStreamPlayer = AudioStreamPlayer.new()
	var stream: AudioStreamWAV = load(WIND_PATH)
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = roundi(stream.get_length() * stream.mix_rate)
	wind.stream = stream
	wind.bus = &"Ambience"
	add_child(wind)
	wind.play()


func _on_tier_changed(peer_id: int, tier: int, previous_tier: int) -> void:
	# Only in Weapon Master does a new weapon say how well it is going.
	if WeaponMaster.mode != WeaponMaster.Mode.WEAPON_MASTER:
		return
	if peer_id == multiplayer.get_unique_id() and tier != previous_tier:
		Sfx.play_interface(&"tier_up" if tier > previous_tier else &"tier_down")


func _play_result(is_winner: bool) -> void:
	Sfx.play_interface(&"match_won" if is_winner else &"match_lost")
