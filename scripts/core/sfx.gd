extends Node
## Autoload: every sound goes through here. Voices are pooled, so nothing is created mid-fight.

const FOLDER: String = "res://assets/audio/"
## Cue -> number of variants. One variant is `cue.wav`, several are `cue_1.wav`, `cue_2.wav`...
const CUES: Dictionary[StringName, int] = {
	&"fire_pistol": 3, &"fire_revolver": 3, &"fire_smg": 3, &"fire_rifle": 3, &"fire_shotgun": 3,
	&"fire_sniper": 3, &"fire_laser": 3, &"fire_plasma": 3, &"fire_launcher": 3, &"explosion": 3, &"crumble": 3, &"gate": 1,
	&"cycle_pump": 1, &"cycle_bolt": 1, &"reload_out": 1, &"reload_in": 1, &"reload_rack": 1,
	&"charge": 1, &"stick": 1, &"splat": 3, &"ricochet": 3, &"boing": 3, &"zap": 2, &"black_hole": 1,
	&"heavy_hit": 2, &"head_pop": 1, &"headshot": 1, &"talk": 4,
	&"equip": 1, &"dry_fire": 1, &"casing": 3, &"knife_swing": 2, &"knife_hit": 1,
	&"impact_world": 3, &"impact_body": 3, &"step": 6, &"jump": 1, &"land": 1,
	&"hit": 1, &"kill": 1, &"hurt": 1, &"death": 1, &"respawn": 1,
	&"tier_up": 1, &"tier_down": 1, &"match_won": 1, &"match_lost": 1, &"countdown": 1, &"countdown_go": 1,
	&"ui_hover": 1, &"ui_click": 1, &"ui_forge": 1, &"ui_error": 1,
}
const PITCH_VARIATION: float = 0.05
const WORLD_VOICES: int = 56
const FLAT_VOICES: int = 20
const HEARING_DISTANCE: float = 90.0

var _streams: Dictionary[StringName, Array] = {}
var _world_voices: Array[AudioStreamPlayer3D] = []
var _flat_voices: Array[AudioStreamPlayer] = []
var _next_world_voice: int = 0
var _next_flat_voice: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for cue: StringName in CUES:
		var variants: Array[AudioStream] = []
		for index: int in CUES[cue]:
			var suffix: String = "" if CUES[cue] == 1 else "_%d" % (index + 1)
			variants.append(load("%s%s%s.wav" % [FOLDER, cue, suffix]))
		_streams[cue] = variants
	for index: int in WORLD_VOICES:
		var voice: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
		voice.bus = &"World"
		voice.unit_size = 9.0
		voice.max_distance = HEARING_DISTANCE
		voice.attenuation_filter_cutoff_hz = 6000.0
		add_child(voice)
		_world_voices.append(voice)
	for index: int in FLAT_VOICES:
		var voice: AudioStreamPlayer = AudioStreamPlayer.new()
		add_child(voice)
		_flat_voices.append(voice)
	get_tree().node_added.connect(_on_node_added)


## For the listener's own actions and for feedback that has no place in the world.
func play(cue: StringName, volume_db: float = 0.0, pitch: float = 1.0, bus: StringName = &"World") -> void:
	var voice: AudioStreamPlayer = _flat_voices[_next_flat_voice]
	_next_flat_voice = (_next_flat_voice + 1) % FLAT_VOICES
	voice.stream = _streams[cue].pick_random()
	voice.volume_db = volume_db
	voice.pitch_scale = pitch * _vary()
	voice.bus = bus
	voice.play()


## Menus and tuned feedback: always the same pitch, no room reverb.
func play_interface(cue: StringName, volume_db: float = 0.0) -> void:
	play(cue, volume_db, 1.0, &"Interface")
	_flat_voices[posmod(_next_flat_voice - 1, FLAT_VOICES)].pitch_scale = 1.0


func play_at(cue: StringName, position: Vector3, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	var voice: AudioStreamPlayer3D = _world_voices[_next_world_voice]
	_next_world_voice = (_next_world_voice + 1) % WORLD_VOICES
	voice.stream = _streams[cue].pick_random()
	voice.global_position = position
	voice.volume_db = volume_db
	voice.pitch_scale = pitch * _vary()
	voice.play()


func _vary() -> float:
	return randf_range(1.0 - PITCH_VARIATION, 1.0 + PITCH_VARIATION)


## Gives every button in the game its sounds without each scene having to ask.
func _on_node_added(node: Node) -> void:
	var button: BaseButton = node as BaseButton
	if button == null:
		return
	button.pressed.connect(play_interface.bind(&"ui_click"))
	button.mouse_entered.connect(func() -> void:
		if not button.disabled:
			play_interface(&"ui_hover"))
