class_name UncrossedDeal
## The files and ranks an order deals the men of a block, set right so that no two of them have to
## pass each other to get to their places. UnitFormation's lateral deal keeps the block's order from
## left to right, but it splits an old file front from rear between two new ones, so a man sent back
## down his file meets men coming up the next. Bodies do not pass through each other, and the men who
## met so stood pressed against each other for good. Dealt here, two neighbours who walk to their
## places in step never come nearer than the half diagonal of the pitch they stand at.
## It is done once, as the order is given, like the deal it sets right: no man's place changes after.
## No source we hold says how the men of a re-form were told off to their places beyond the named
## doublings, so this is the sim's reading.


## The places `files` and `ranks` deal the men standing at `here` (the block's own frame), exchanged
## between any two men whose places lie the other way about from where the two stand, until there are
## none. Each exchange brings the two nearer their places taken together (the squares of the
## distances), so it ends. Returns [files, ranks].
static func of(here: PackedVector2Array, files: PackedInt32Array, ranks: PackedInt32Array,
		file_pitch: float, rank_pitch: float) -> Array[PackedInt32Array]:
	var f: PackedInt32Array = files.duplicate()
	var r: PackedInt32Array = ranks.duplicate()
	var crossed: bool = true
	while crossed:
		crossed = false
		for i in range(here.size()):
			for j in range(i + 1, here.size()):
				var apart: Vector2 = here[j] - here[i]
				var along: float = apart.x * (f[j] - f[i]) * file_pitch \
						+ apart.y * (r[j] - r[i]) * rank_pitch
				if along >= 0.0 or is_zero_approx(along):
					continue
				var file: int = f[i]
				var rank: int = r[i]
				f[i] = f[j]
				r[i] = r[j]
				f[j] = file
				r[j] = rank
				crossed = true
	return [f, r]


## Whether the men of `unit` are walking to the places such a deal gave them: the hold of an order
## re-forms it on other files.
static func walked(unit: Unit) -> bool:
	return unit._reform_holding() and unit._effective_file_major_reform() and not unit.in_square() \
			and unit.active_leaf().reform_settle_eps == Unit.REFORM_SETTLE_EPS_RESHAPE
