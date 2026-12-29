class_name ArenaGate
extends Node3D
## The barred gate of a holding cell in the gulag. It sinks into the ground when the round starts
## and is back up for the next countdown. Only for show: nobody can move before that anyway.

const DEPTH: float = 2.7
const OPEN_TIME: float = 0.4

var _tween: Tween


func _ready() -> void:
	WeaponMaster.phase_changed.connect(_update)
	if WeaponMaster.phase != WeaponMaster.Phase.COUNTDOWN:
		position.y = -DEPTH


func _update() -> void:
	match WeaponMaster.phase:
		WeaponMaster.Phase.COUNTDOWN:
			if _tween != null:
				_tween.kill()
			position.y = 0.0
		WeaponMaster.Phase.PLAYING:
			_tween = create_tween()
			_tween.tween_property(self, "position:y", -DEPTH, OPEN_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			Sfx.play_at(&"gate", global_position + Vector3.UP * 1.5)
