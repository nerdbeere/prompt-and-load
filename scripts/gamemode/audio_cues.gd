class_name AudioCues
extends Node
## Match feedback the whole table hears, plus the arena's outdoor bed.

const WIND_PATH: String = "res://assets/audio/wind.wav"


func _ready() -> void:
	WeaponMaster.tier_changed.connect(_on_tier_changed)
	WeaponMaster.match_won.connect(_on_match_won)
	var wind: AudioStreamPlayer = AudioStreamPlayer.new()
	var stream: AudioStreamWAV = load(WIND_PATH)
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = roundi(stream.get_length() * stream.mix_rate)
	wind.stream = stream
	wind.bus = &"Ambience"
	add_child(wind)
	wind.play()


func _on_tier_changed(peer_id: int, tier: int, previous_tier: int) -> void:
	if peer_id == multiplayer.get_unique_id() and tier != previous_tier:
		Sfx.play_interface(&"tier_up" if tier > previous_tier else &"tier_down")


func _on_match_won(winner_id: int) -> void:
	Sfx.play_interface(&"match_won" if winner_id == multiplayer.get_unique_id() else &"match_lost")
