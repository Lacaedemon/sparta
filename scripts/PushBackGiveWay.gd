class_name PushBackGiveWay
extends RefCounted
## SoldierPushBack's rule of the road between two comrades in each other's way.

const Crowd = preload("res://scripts/PushBackCrowd.gd")
const Grid = preload("res://scripts/PushBackGrid.gd")


## The rule of the road between two comrades of `c` who both stop short of others (neither is
## running from the enemy, nor riding a runner down). A man under his own steering never walks into
## a comrade, so any passing happens before they touch. A pair is in each other's way when either
## was stopped short of the other (`cut`) and no man who stopped still gets on his way (_gets_on),
## however many he stopped short of: a man coming up on the back of a slower comrade, with another
## at his shoulder, only shortens his step. Or they are when coming down each other's lane
## (_in_lane). Read among the pairs and each man with the comrade he found in his way (`ahead`,
## _look_ahead).
## Then the man who must go round is a walker: of a man heading for the other (his own step `want`
## has some part toward him) and one not, the one heading for him steps aside, and a man standing
## at his place (no step of his own, or within a step of it, PushBackDoubt._on_place) heads for
## nobody and is never in anyone's way, so holds. When both head for each other, the one farther
## from his own place steps aside, and if he has no room on either side, the other does. When
## neither heads for the other, both hold. Stepping aside (_sidestep) is read afresh each tick, so
## he keeps stepping aside until he is out of the other's lane; PushBackBeside._keep_beside then
## stops him closing back in until they are past, and he goes on. One exception to going round: a
## walker stopped short of a man of his own file who stands between him and his place waits on him
## (_keeps_behind), and that man does not step aside for him either, so the file keeps its order.
## And a man whose own place lies under the body of a man of another unit
## (PushBackFollow._place_taken) has no side to go round to: a side read afresh each tick off where
## the two stand turns him back and forth. He is in doubt, so he does not step aside but follows his
## leader (PushBackFollow._follow), at this meet or any other; the man he meets, if heading for him,
## goes round him as round a man with no room on either side. Returns, per man, 1 for each man in
## doubt so.
static func _give_way(c: Crowd, pairs: PackedInt32Array, cut: PackedByteArray,
		want: PackedVector2Array, delta: float, grid: Grid, look: float,
		ahead: PackedInt32Array) -> PackedByteArray:
	var n: int = c.pos.size()
	var doubt := PackedByteArray()   # the men whose place lies under a man of another unit
	doubt.resize(n)
	var meets := pairs.duplicate()   # the pairs, then each man and the comrade in his way
	for m in range(n):
		if ahead[m] >= 0:
			meets.append(m)
			meets.append(ahead[m])
	var stepped := PackedByteArray()   # a man sidesteps once a tick, for the first man he meets
	stepped.resize(n)
	var met: int = pairs.size()
	var team: PackedInt32Array = c.team
	var down: PackedByteArray = c.down
	var stops: PackedByteArray = c.stops
	for k in range(0, meets.size(), 2):
		var i: int = meets[k]
		var j: int = meets[k + 1]
		var stopped: bool = k < met and (cut[k] == 1 or cut[k + 1] == 1)
		if not stopped and want[i].dot(want[j]) >= 0.0:
			continue   # neither stopped short of the other, nor in his lane (_in_lane)
		if stepped[i] == 1 or stepped[j] == 1 or team[i] != team[j] \
				or down[i] == 1 or down[j] == 1 or stops[i] == 0 or stops[j] == 0:
			continue
		# Either man stopped short of the other, and no man who stopped still gets on.
		var blocked: bool = stopped \
				and not (cut[k] == 1 and PushBackYield._gets_on(c, i, want)) \
				and not (cut[k + 1] == 1 and PushBackYield._gets_on(c, j, want))
		if not blocked and not PushBackLanes._in_lane(c, i, j, want):
			continue
		var y: int = PushBackYield._yields(c, i, j, want, delta)
		if y < 0:
			continue
		var o: int = j if y == i else i
		if PushBackLanes._keeps_behind(c, y, o):
			continue
		# A man whose place another man stands on does not step aside, here or at any other meet:
		# he is in doubt, and follows his leader. Then the other, if he heads for him, goes round
		# him as he would round a man with no room on either side.
		if PushBackFollow._place_taken(c, grid, look, y):
			doubt[y] = 1
		elif PushBackSidestep._sidestep(c, grid, look, y, o, want, delta):
			stepped[y] = 1
			continue
		if not PushBackYield._heads(c, o, y, want, delta):
			continue
		if PushBackFollow._place_taken(c, grid, look, o):
			doubt[o] = 1
		elif PushBackSidestep._sidestep(c, grid, look, o, y, want, delta):
			stepped[o] = 1
	return doubt
