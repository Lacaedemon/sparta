class_name PushBackFollow
extends RefCounted
## SoldierPushBack's following of the file leader: a man held up who cannot tell which way to get
## round steps after the man ahead of him in his file.

const Crowd = preload("res://scripts/PushBackCrowd.gd")
const Grid = preload("res://scripts/PushBackGrid.gd")


## Each man of `c` who stopped short of a comrade this tick (`cut`, over `pairs`) and whose step,
## as stopping short and giving way (PushBackGiveWay._give_way) left it, no longer carries him
## toward his own place, is in doubt: nothing he has done this tick gets him round. So is a man the
## rule of the road found with his own place under a man of another unit (`taken`, per man, from
## PushBackGiveWay._give_way; _place_taken): there is no side to go round to. When in doubt, a
## soldier follows his leader: he steps toward the body of his file leader (Crowd.leader) at his
## own pace, and no nearer to him than touching. He takes that step whole or not at all: a step
## that would bring him nearer than touching to any other comrade of `pairs`, as that comrade stood
## when the tick began (or nearer than he stood, if he stood nearer), he gives up, standing where he
## began the tick and shedding his speed, as a man gives up a sidestep that would take him into a
## body (PushBackSidestep._sidestep), so following never walks him into a comrade's body. He does
## not slide along that man instead, as a man stopping short of him under his own steering
## would (PushBackStopShort._stop): that is going round him, the very way he is in doubt of, and
## it carries him off with the speed of the slide, away from his leader's line and his own place,
## to come back under his own steering and be in doubt there again. So he waits on the man in his
## way, as a man of a file waits on the man of his file in his way (PushBackLanes._keeps_behind).
## A man already touching his leader has no step to take toward him. The file runs from his own
## place to his leader's (each where it lay when the tick began). If his own place lies behind where
## his leader stands, along the file, he steps along his leader's body, square to the line between
## them, toward the side his place lies, at his pace and no further than his place's own line square
## to it, so he never swings past it. So a man held beside his leader with his place behind that
## leader comes round toward it rather than stand beside him for good. If his place lies ahead of
## where his leader stands along the file, or level with him, reaching it would take him past his
## own file leader: he waits on him, as a man of a file waits on the man of his file in his way
## (PushBackLanes._keeps_behind; Asclepiodotus, Tactics 2.6), standing where he began the tick and
## shedding his speed, and never walks round his file leader to get ahead of him. The step round
## his leader too he takes whole or not at all.
##
## Each man reads only his own place and step, whom he follows (the man before him in his file),
## and that man's body and his comrades' where they stood when the tick began. A man with no
## leader (the head of his file, or a man of a unit that deals no files), or who is down, or whose
## leader is down, keeps the step he had: stopped short of the man in his way, he waits there. The
## head of a file leads it; he acts on the order and on what he himself sees, and nothing he sees
## shows him a way round.
##
## Ezra's direction for the drill: "when in doubt, soldiers should follow their leaders". It is the
## file's own order: a file is led by its file leader, and each man of it stands behind the man
## before him (Asclepiodotus, Tactics 2).
static func _follow(c: Crowd, pairs: PackedInt32Array, cut: PackedByteArray, delta: float,
		taken: PackedByteArray = PackedByteArray()) -> void:
	var n: int = c.pos.size()
	var doubt := taken.duplicate()
	doubt.resize(n)
	for k in range(pairs.size()):
		var m: int = pairs[k]
		if cut[k] == 1 and c.place[m] != Vector2.ZERO \
				and (c.pos[m] - c.start[m]).dot(c.place[m]) <= 0.0:
			doubt[m] = 1
	if doubt.find(1) < 0:
		return   # nobody is in doubt
	var moved := PackedByteArray()
	moved.resize(n)
	for m in range(n):
		var l: int = c.leader[m]
		if doubt[m] == 0 or l < 0 or c.down[m] == 1 or c.down[l] == 1:
			continue
		var to: Vector2 = c.start[l] - c.start[m]
		var room: float = to.length() - PushBackTouch.touch(c, m, l)
		var s: Vector2 = to.normalized() * minf(c.pace[m] * delta, room)
		if room <= 0.0:
			# Already touching him: he goes round his leader's body, along it, toward his own place,
			# unless his place lies ahead of his leader along the file (see above).
			var own: Vector2 = c.start[m] + c.place[m]
			var file: Vector2 = c.start[l] + c.place[l] - own   # from his place to his leader's
			if (own - c.start[l]).dot(file) >= 0.0:
				# His place ahead of his leader, or level with him: he waits on him, standing where
				# he began the tick, and keeps no slide along a body stopping short left him.
				c.pos[m] = c.start[m]
				c.vel[m] = Vector2.ZERO
				continue
			var u: Vector2 = to.normalized()
			s = (c.place[m] - u * c.place[m].dot(u)).limit_length(c.pace[m] * delta)
		c.pos[m] = c.start[m] + s
		c.vel[m] = s / delta
		moved[m] = 1
	# A step after his leader that would bring him nearer than touching to a comrade is given up
	# whole (see above).
	var held := PackedByteArray()
	held.resize(n)
	for k in range(0, pairs.size(), 2):
		for side in range(2):
			var i: int = pairs[k + side]
			var j: int = pairs[k + 1 - side]
			if moved[i] == 0 or held[i] == 1 or j == c.leader[i] or c.team[i] != c.team[j] \
					or c.down[j] == 1:
				continue
			var t: float = PushBackTouch.touch(c, i, j)
			var d_sq: float = c.pos[i].distance_squared_to(c.start[j])
			if d_sq < t * t and d_sq < c.start[i].distance_squared_to(c.start[j]):
				held[i] = 1
	for m in range(n):
		if held[m] == 1:
			c.pos[m] = c.start[m]
			c.vel[m] = Vector2.ZERO


## Whether the own place of man `m` of `c` lies under the body of a man of another unit: nearer
## than touching to where a man of another unit (one on his feet, whose men do not pass through
## his, Crowd.passes) stood when the tick began, as `m` sees it from where he stood then. The men
## are looked up in `grid`, out to `look` from the place (touching, and the steps they took since).
static func _place_taken(c: Crowd, grid: Grid, look: float, m: int) -> bool:
	if c.place[m] == Vector2.ZERO:
		return false
	var q: Vector2 = c.start[m] + c.place[m]
	for b in grid.near(q, look):
		if c.group[b] == c.group[m] or c.down[b] == 1 or c.passes(m, b):
			continue
		var t: float = PushBackTouch.touch(c, m, b)
		if q.distance_squared_to(c.start[b]) < t * t:
			return true
	return false
