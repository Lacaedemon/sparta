class_name PushBackHalts
extends RefCounted
## SoldierPushBack's men who may stop short of a comrade this tick, read once before the rounds of
## stopping short (PushBackStopShort._stop_short) walk them.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## The men of `pairs` who may stop short of the comrade they are paired with, each as his index in
## `pairs`, in order: a man on his feet who stops short (PushBackStopShort._stop) and is not rushing
## into him (`rush`), with a step of his own to give up. None of that changes while they stop.
static func _may_stop(c: Crowd, pairs: PackedInt32Array, rush: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	for h in range(pairs.size()):
		var i: int = pairs[h]
		var j: int = pairs[h ^ 1]
		if c.stops[i] == 1 and c.team[i] == c.team[j] and c.down[i] == 0 and c.down[j] == 0 \
				and rush[i] != j and c.step[i] != Vector2.ZERO:
			out.append(h)
	return out


## For each of `halts` (_may_stop), the touching distance of his pair squared, as PushBackTouch._excess
## squares it (in full precision, so the two tests agree).
static func _touch_sq(c: Crowd, pairs: PackedInt32Array, halts: PackedInt32Array) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(halts.size())
	for m in range(halts.size()):
		var t: float = PushBackTouch.touch(c, pairs[halts[m]], pairs[halts[m] ^ 1])
		out[m] = t * t
	return out
