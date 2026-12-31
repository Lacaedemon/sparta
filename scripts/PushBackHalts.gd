class_name PushBackHalts
extends RefCounted
## SoldierPushBack's men who may stop short of a comrade this tick, read once before the rounds of
## stopping short (PushBackStopShort._stop_short) walk them.
## native/src/ copies this in C++ (native/README.md): change both together.

const Crowd = preload("res://scripts/PushBackCrowd.gd")

## Per halt, in the order of the pairs: the man's index in `pairs`, the man and the comrade.
var at := PackedInt32Array()
var who := PackedInt32Array()
var whom := PackedInt32Array()
## Per halt: the touching distance of the two squared, as PushBackTouch._excess squares it (in full
## precision, so the two tests agree).
var touch_sq := PackedFloat64Array()


## The men of `pairs` who may stop short of the comrade they are paired with: a man on his feet who
## stops short (PushBackStopShort._stop) and is not rushing into him (`rush`), with a step of his own
## to give up. None of that changes while they stop.
func _init(c: Crowd, pairs: PackedInt32Array, rush: PackedInt32Array) -> void:
	var stops: PackedByteArray = c.stops
	var team: PackedInt32Array = c.team
	var down: PackedByteArray = c.down
	var step: PackedVector2Array = c.step
	for h in range(pairs.size()):
		var i: int = pairs[h]
		var j: int = pairs[h ^ 1]
		if stops[i] == 1 and team[i] == team[j] and down[i] == 0 and down[j] == 0 \
				and rush[i] != j and step[i] != Vector2.ZERO:
			at.append(h)
			who.append(i)
			whom.append(j)
			var t: float = PushBackTouch.touch(c, i, j)
			touch_sq.append(t * t)


## Those of the halts `walked` whose man `fired` marks, in order.
func of_men(walked: PackedInt32Array, fired: PackedByteArray) -> PackedInt32Array:
	var out := PackedInt32Array()
	for m in walked:
		if fired[who[m]] == 1:
			out.append(m)
	return out
