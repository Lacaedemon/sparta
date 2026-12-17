class_name PushBackTrade
extends RefCounted
## SoldierPushBack's trading of places: two comrades held up on each other take each other's
## places when that shortens the longer of their two walks.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Two comrades of `c` of a group whose places are dealt by where the men stand (Crowd.group_trades:
## a square, which pairs its men onto its cells by proximity, Unit._ensure_square_slot_assignment),
## one stopped short of the other this tick (`cut`, over `pairs`), trade places when the longer of
## the two walks from where each stands to the place he would take is shorter than the longer of
## their walks to their own: the man held up behind a comrade standing on the way to his place takes
## that comrade's place, and the comrade goes on to his. Each man reads only himself and the comrade
## he touches. A man trades once a tick. Traded pairs are noted in Crowd.trades, and their places
## (Crowd.place) are swapped for the rest of the tick.
##
## Not a drill rule from the sources: the square already deals its cells by proximity rather than by
## file and rank (a man of the line has no cell of his own in the square until it is dealt), and this
## keeps dealing them so between two men in contact. At one cubit a man, bodies touching
## (Asclepiodotus, Tactics 4.1), no man can pass between two others, so a man whose place lies past
## a comrade, or two men on each other's places, would otherwise never reach them.
static func _trade(c: Crowd, pairs: PackedInt32Array, cut: PackedByteArray) -> void:
	if c.group_trades.find(1) < 0:
		return
	var traded := PackedByteArray()
	traded.resize(c.pos.size())
	for k in range(0, pairs.size(), 2):
		if cut[k] == 0 and cut[k + 1] == 0:
			continue
		var i: int = pairs[k]
		var j: int = pairs[k + 1]
		if c.group[i] != c.group[j] or c.group_trades[c.group[i]] == 0 \
				or c.down[i] == 1 or c.down[j] == 1 or traded[i] == 1 or traded[j] == 1:
			continue
		var p_i: Vector2 = c.start[i] + c.place[i]
		var p_j: Vector2 = c.start[j] + c.place[j]
		var own: float = maxf(c.place[i].length(), c.place[j].length())
		var swapped: float = maxf(c.start[i].distance_to(p_j), c.start[j].distance_to(p_i))
		if swapped >= own:
			continue
		c.place[i] = p_j - c.start[i]
		c.place[j] = p_i - c.start[j]
		traded[i] = 1
		traded[j] = 1
		c.trades.append(i)
		c.trades.append(j)
