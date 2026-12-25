class_name DemoTurnedMen
extends RefCounted
## The men who stand turned with a part of their block, while the rest stand the way the block
## faces. A man of a quarter of the block standing a quarter turn round in place has his leader
## and his dressing man just where a quarter turn of the grid puts them, so no rule that reads him
## in his own turn finds him out of place. A bound on the turn alone cannot tell him from a man
## pressed in the ranks, whose neighbours' drift fits a turn as large. What tells them apart is
## how well the turn fits: men turned together stand on it, and pressed men stand off it. Pure,
## and a leaf (DemoRelational's edges are its input).

## A man turned farther than this (rad) from the way the block faces is turned with his part of it
## or pressed: an eighth of a turn, past which his leader stands nearer to beside him than ahead.
const TURNED_FROM := PI * 0.25


## The men who stand turned with a part of the block, by index, each with the turn (rad) he stands
## in. `edge_list` is DemoRelational.edges among the men who have taken their places, `n` how many
## men there are, `front` the world direction the block's front faces, and `stand` how far (wu) a
## man may stand from where the turn puts him. The turn is read off men whose own edges all fit
## it (RMS), one along the file and one along the rank at the least, since a file bent round a
## corner is no turned part. The men beside them are turned with them when they stand where that
## turn puts them (_spread). When half or more of the men stand turned, the block as a whole
## does, which says nothing of who stands out of his place: none is named.
static func read(edge_list: Array, n: int, front: Vector2, stand: float,
		turned_from: float = TURNED_FROM) -> Dictionary:
	var turns: Dictionary = {}
	if front == Vector2.ZERO:
		return turns
	var way: float = atan2(front.x, -front.y)
	var own: Array = []
	for i in range(n):
		own.append([])
	for e in edge_list:
		own[e[2]].append(e)
		own[e[3]].append(e)
	var tied: int = 0
	for i in range(n):
		tied += 0 if own[i].is_empty() else 1
		if not _both_ways(own[i]):
			continue
		var turn: float = DemoRelational.angle(own[i])
		if absf(wrapf(turn - way, -PI, PI)) > turned_from and _miss(own[i], turn) < stand:
			turns[i] = turn
	_spread(turns, own, stand)
	return turns if turns.size() * 2 < tied else {}


## Adds to `turns` every man who stands where a turned man's own turn puts him, then the men who
## stand so by him, and so on to the edge of the turned part.
static func _spread(turns: Dictionary, own: Array, stand: float) -> void:
	var next: Array = turns.keys()
	while not next.is_empty():
		var i: int = next.pop_back()
		for e in own[i]:
			var other: int = e[3] if int(e[2]) == i else e[2]
			if not turns.has(other) and _miss([e], turns[i]) < stand:
				turns[other] = turns[i]
				next.append(other)


## Whether `edge_list` holds an edge along a file (kind 0) and one along a rank (kind 1).
static func _both_ways(edge_list: Array) -> bool:
	return edge_list.any(func(e: Array) -> bool: return e[4] == 0) \
			and edge_list.any(func(e: Array) -> bool: return e[4] == 1)


## How far (wu, RMS) the edges' men stand from where the grid turned by `turn` puts them.
static func _miss(edge_list: Array, turn: float) -> float:
	var sq: float = 0.0
	for e in edge_list:
		sq += ((e[0] as Vector2) - (e[1] as Vector2).rotated(turn)).length_squared()
	return sqrt(sq / edge_list.size())
