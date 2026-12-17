class_name PushBackFollow
extends RefCounted
## SoldierPushBack's following of the file leader: a man held up who cannot tell which way to get
## round steps after the man ahead of him in his file.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Each man of `c` who stopped short of a comrade this tick (`cut`, over `pairs`) and whose step,
## as stopping short and giving way (PushBackGiveWay._give_way) left it, no longer carries him
## toward his own place, is in doubt: nothing he has done this tick gets him round. When in doubt,
## a soldier follows his leader: he steps toward the body of his file leader (Crowd.leader) at his
## own pace, and no nearer to him than touching. Then he stops short of any comrade that step
## would carry him into (PushBackStopShort._stop), so following never walks him into a body.
##
## Each man reads only his own place and step, whom he follows (the man before him in his file),
## and that man's body where it stood when the tick began. A man with no leader (the head of his
## file, or a man of a unit that deals no files), or who is down, or whose leader is down, keeps
## the step he had.
##
## Ezra's direction for the drill: "when in doubt, soldiers should follow their leaders". It is the
## file's own order: a file is led by its file leader, and each man of it stands behind the man
## before him (Asclepiodotus, Tactics 2).
static func _follow(c: Crowd, pairs: PackedInt32Array, cut: PackedByteArray, delta: float) -> void:
	var n: int = c.pos.size()
	var doubt := PackedByteArray()
	doubt.resize(n)
	for k in range(pairs.size()):
		var m: int = pairs[k]
		if cut[k] == 1 and c.place[m] != Vector2.ZERO \
				and (c.pos[m] - c.start[m]).dot(c.place[m]) <= 0.0:
			doubt[m] = 1
	var moved := PackedByteArray()
	moved.resize(n)
	for m in range(n):
		var l: int = c.leader[m]
		if doubt[m] == 0 or l < 0 or c.down[m] == 1 or c.down[l] == 1:
			continue
		var to: Vector2 = c.start[l] - c.start[m]
		var room: float = to.length() - PushBackTouch.touch(c, m, l)
		if room <= 0.0:
			continue   # already touching him: nowhere to step after him
		var s: Vector2 = to.normalized() * minf(c.pace[m] * delta, room)
		c.pos[m] = c.start[m] + s
		c.vel[m] = s / delta
		moved[m] = 1
	for k in range(0, pairs.size(), 2):
		for side in range(2):
			var i: int = pairs[k + side]
			var j: int = pairs[k + 1 - side]
			if moved[i] == 1 and c.team[i] == c.team[j] and c.down[j] == 0:
				PushBackStopShort._stop(c, i, j)
