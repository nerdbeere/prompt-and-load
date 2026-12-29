class_name PlayerIntent
extends RefCounted
## What somebody wants to do in this tick. The keyboard fills it for players and BotBrain for bots;
## Player turns it into movement by the same rules for both.

## World space, up to 1 long.
var move: Vector3 = Vector3.ZERO
## Running only works forwards.
var is_forward: bool = false
var sprint: bool = false
## Only in the tick in which the jump starts.
var jump: bool = false
var crouch: bool = false
var aim: bool = false
var fire: bool = false


func clear() -> void:
	move = Vector3.ZERO
	is_forward = false
	sprint = false
	jump = false
	crouch = false
	aim = false
	fire = false
