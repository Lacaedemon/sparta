class_name UncrossedDeal
## The files and ranks an order deals the men of a block, set right so that no two of them have to
## pass each other to get to their places. UnitFormation's lateral deal keeps the block's order from
## left to right, but it splits an old file front from rear between two new ones, so a man sent back
## down his file meets men coming up the next. Bodies do not pass through each other, and the men who
## met so stood pressed against each other for good. Dealt here, two neighbours who walk to their
## places in step never come nearer than the half diagonal of the pitch they stand at.
## It is done once, as the order is given, like the deal it sets right. After it two men who still
## block each other may change places, if both choose to (NeighboursTrade).
## No source we hold says how the men of a re-form were told off to their places beyond the named
## doublings, so this is the sim's reading.

## The largest block whose deal is set right. Every pair of men is looked at, so the time goes by the
## square of their number: about 2 ms for 150 men, 6 to 22 ms for 500, half a second for 2,000 and
## two to seven seconds for 8,000, with the game stopped meanwhile. Only a battle set up with corps of
## thousands has blocks over this, and theirs have bodies only with an enemy near or none on the field.
## Their men keep the lateral deal and go round each other as they can, and two who block each other
## may still change places.
const MOST_MEN: int = 500


## The places `files` and `ranks` deal the men standing at `here` (the block's own frame), exchanged
## between any two men whose places lie the other way about from where the two stand, until there are
## none. Each exchange brings the two nearer their places taken together (the squares of the
## distances), so it ends. Every pair is looked at in turn, pass after pass. After the first pass a
## pair is looked at again only if one of its two men has changed places since, which deals the same
## places sooner. A block of more than `most` men keeps the deal it came with. Returns [files, ranks].
static func of(here: PackedVector2Array, files: PackedInt32Array, ranks: PackedInt32Array,
		file_pitch: float, rank_pitch: float, most: int = MOST_MEN) -> Array[PackedInt32Array]:
	var n: int = here.size()
	if n > most:
		return [files, ranks]
	var place := PackedVector2Array()
	for i in range(n):
		place.append(Vector2(files[i] * file_pitch, ranks[i] * rank_pitch))
	var dealt := PackedInt32Array(range(n))   # whose place, as first dealt, each man now has
	var last_pass := PackedInt32Array()   # the pass each man last changed places in
	last_pass.resize(n)
	var turn: int = 0
	var crossed: bool = true
	while crossed:
		crossed = false
		turn += 1
		# The men who changed in the pass before, and those who do in this one, in order.
		var look := PackedInt32Array()
		for i in range(n):
			if last_pass[i] >= turn - 1:
				look.append(i)
		for i in range(n):
			var at: Vector2 = here[i]
			var to: Vector2 = place[i]
			var from: int = i + 1
			if last_pass[i] < turn - 1:
				from = n
				for k in range(look.bsearch(i), look.size()):
					if (here[look[k]] - at).dot(place[look[k]] - to) < 0.0:
						from = look[k]
						break
			for j in range(from, n):
				var along: float = (here[j] - at).dot(place[j] - to)
				if along >= 0.0 or is_zero_approx(along):
					continue
				place[i] = place[j]
				place[j] = to
				to = place[i]
				var whose: int = dealt[i]
				dealt[i] = dealt[j]
				dealt[j] = whose
				crossed = true
				for m in [i, j]:
					if last_pass[m] < turn - 1:
						look.insert(look.bsearch(m), m)
					last_pass[m] = turn
	var f := PackedInt32Array()
	var r := PackedInt32Array()
	for i in range(n):
		f.append(files[dealt[i]])
		r.append(ranks[dealt[i]])
	return [f, r]


## Whether the men of `unit` are walking to the places such a deal gave them: the hold of an order
## re-forms it on other files.
static func walked(unit: Unit) -> bool:
	return unit.soldiers <= MOST_MEN and unit._reform_holding() \
			and unit._effective_file_major_reform() and not unit.in_square() \
			and unit.active_leaf().reform_settle_eps == Unit.REFORM_SETTLE_EPS_RESHAPE
