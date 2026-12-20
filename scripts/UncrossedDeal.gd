class_name UncrossedDeal
## The files and ranks an order deals the men of a block, set right so that no two of them have to
## pass each other to get to their places. UnitFormation's lateral deal keeps the block's order from
## left to right, but it splits an old file front from rear between two new ones, so a man sent back
## down his file meets men coming up the next. Bodies do not pass through each other, and the men who
## met so stood pressed against each other for good. Any two men whose places lie the other way about
## from where the two stand exchange them, until there are none: after it, two neighbours who walk to
## their places in step never come nearer than the half diagonal of the pitch they stand at.
## Each exchange brings the two nearer their places taken together (the squares of the distances), so
## it ends. Every pair is looked at in turn, pass after pass. After the first pass a pair is looked at
## again only if one of its two men has changed places since, which deals the same places sooner.
## It is done once, from where the men stood as the order was given: at one go, or so many pairs at a
## time, which deals the same places (DealUnderWay).
## After it two men who still block each other may change places, if both choose to (NeighboursTrade).
## No source we hold says how the men of a re-form were told off to their places beyond the named
## doublings, so this is the sim's reading.

const EVERY_PAIR: int = 1 << 62

var here: PackedVector2Array   # where each man stood, in the block's own frame
var files: PackedInt32Array   # the place each man has so far
var ranks: PackedInt32Array
var file_pitch: float
var rank_pitch: float
var last_pass: PackedInt32Array   # the pass each man last changed places in
var turn: int = 1   # the pass under way
var next: int = 0   # the man whose pairs it looks at next
var crossed: bool = false   # whether anyone has changed places in it


## Begin to set right the places `in_files` and `in_ranks` deal the men standing at `stood`.
func _init(stood: PackedVector2Array, in_files: PackedInt32Array, in_ranks: PackedInt32Array,
		files_apart: float, ranks_apart: float) -> void:
	here = stood
	files = in_files.duplicate()
	ranks = in_ranks.duplicate()
	file_pitch = files_apart
	rank_pitch = ranks_apart
	last_pass.resize(here.size())


## Look at `pairs` more pairs, and at the rest of the last man's. Returns whether the deal is done.
func go_on(pairs: int) -> bool:
	var stood: PackedVector2Array = here
	var n: int = stood.size()
	var place := PackedVector2Array()
	for i in range(n):
		place.append(Vector2(files[i] * file_pitch, ranks[i] * rank_pitch))
	while true:
		# The men who changed in the pass before, and those who do in this one, in order.
		var look := PackedInt32Array()
		for i in range(n):
			if last_pass[i] >= turn - 1:
				look.append(i)
		for i in range(next, n):
			if pairs <= 0:
				next = i
				return false
			var at: Vector2 = stood[i]
			var to: Vector2 = place[i]
			var from: int = i + 1
			if last_pass[i] < turn - 1:
				from = n
				for k in range(look.bsearch(i), look.size()):
					pairs -= 1
					if (stood[look[k]] - at).dot(place[look[k]] - to) < 0.0:
						from = look[k]
						break
			pairs -= n - from
			for j in range(from, n):
				var along: float = (stood[j] - at).dot(place[j] - to)
				if along >= 0.0 or is_zero_approx(along):
					continue
				place[i] = place[j]
				place[j] = to
				to = place[i]
				_exchange(i, j)
				for m in [i, j]:
					if last_pass[m] < turn - 1:
						look.insert(look.bsearch(m), m)
					last_pass[m] = turn
		if not crossed:
			return true
		turn += 1
		next = 0
		crossed = false
	return true


func _exchange(i: int, j: int) -> void:
	var file: int = files[i]
	var rank: int = ranks[i]
	files[i] = files[j]
	ranks[i] = ranks[j]
	files[j] = file
	ranks[j] = rank
	crossed = true
