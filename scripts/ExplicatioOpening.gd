class_name ExplicatioOpening
## When an explicatio's files open, against when its men step into the intervals. No source gives
## the order in the lengthening drill, which opens and inserts at once, so both readings are the
## sim's inference (docs/historical-reshaping-maneuvers.md, "The explicatio drills"):
## - TOGETHER, the default: the files open out while the men step out and come up the intervals.
## - FILES_FIRST: each old file opens out as a whole, its men keeping their places in it, and only
##   then do they step into the interval beside it. Bingham's note on Aelian 29.3 (Tactiks of
##   Aelian, 1616, p. 134) has the files "standing in open order" for the doubling on the same
##   ground; Aelian 33 (p. 141) and his note on it (p. 142) have files "moue on till the first
##   distance recouered", how a file opens.
## Asclepiodotus 10.17, Aelian 29.3 and Arrian, Tactica 25.3 to 25.5, insert on the same ground
## and then extend: UnitFormation.ExplicatioGround.SAME_GROUND, not a reading of this one. Pure.

enum Reading { TOGETHER = 0, FILES_FIRST = 1 }

const READINGS := [Reading.TOGETHER, Reading.FILES_FIRST]
const NAMES := {Reading.TOGETHER: "together", Reading.FILES_FIRST: "files first"}

## `plan` (UnitFormation.explicatio_follow_plan) with each man of an unopened old file (new files
## f and f ^ 1) kept a rank pitch behind the man ahead of him in it, so the file opens out as a
## whole. The leader, the front man of the file that stays (rank 0), keeps his own plan. From
## where the men stand (`bodies`), the man ahead of a man is the leader, ahead of him by his own
## facing (`facings`), or a nearer man of his old file within a file pitch (`file_pitch`) of his
## line and ahead of him by both men's facings, so no two men wait on each other (the leader never
## waits; with nobody ahead a man does not wait this tick). A man waits until that man has settled
## and passed the word back on the last tick (ExplicatioSettled.men; `seen` "word"), never this
## tick's, or steps out: a man of the interval file by the deal, over half a file pitch out of the
## file (out_of_file).
## Gone, and half a file pitch off his leader's line, he has stepped out for good; and a man told to
## go, the word passed him from the man ahead, has heard it for good and never waits again, though
## that man's word drops the next tick (jostled off rest, say): the sim's inference, as the word
## itself is. Adds "waiting", "released", "word_passed".
## The men of the old files in the set `shut` (LeavesRoom) all wait for good, having no ground to step out
## on; `shut_only`, nobody else waits, as where the files open and the men step out together.
static func hold_unopened(plan: Dictionary, file_ids: PackedInt32Array, ranks: PackedInt32Array,
		bodies: PackedVector2Array, facings: PackedVector2Array, lane_split: int, inward: bool,
		following: PackedByteArray, seen: Dictionary, released: PackedByteArray,
		file_pitch: float, rank_pitch: float, shut: Dictionary = {},
		shut_only: bool = false) -> Dictionary:
	var n: int = file_ids.size()
	var waiting := PackedByteArray()
	waiting.resize(n)
	var out: PackedByteArray = released.duplicate() if released.size() == n else PackedByteArray()
	out.resize(n)
	plan["waiting"] = waiting
	plan["released"] = out
	if following.size() != n or bodies.size() < n or facings.size() < n or ranks.size() != n:
		return plan
	var leaders: PackedInt32Array = plan["leaders"]
	var dealt: PackedInt32Array = leaders.duplicate()
	var offsets: PackedVector2Array = plan["offsets"]
	var dealt_offsets: PackedVector2Array = offsets.duplicate()
	var guides: PackedInt32Array = plan["guides"]
	var heads: Dictionary = {}
	var files: Dictionary = {}
	var is_head := PackedByteArray()
	is_head.resize(n)
	for i in range(n):
		var k: int = file_ids[i] >> 1
		if ranks[i] == 0 and UnitFormation.explicatio_file_stays(file_ids[i], lane_split, inward):
			heads[k] = i
			is_head[i] = 1
		elif files.has(k):
			files[k].append(i)
		else:
			files[k] = [i]
	var word: PackedByteArray = seen.get("word", PackedByteArray())
	var half: float = 0.5 * file_pitch
	for k in files:
		var head: int = int(heads.get(k, -1))
		if head < 0:
			continue   # no leader to open out on
		var stay: bool = shut.has(k)
		if shut_only and not stay:
			continue
		var hf: Vector2 = facings[head].normalized()
		for i in files[k]:
			if (out[i] == 1 or following[i] == 0) and not stay:
				continue   # he has stepped out, or taken his place: he never waits again
			var f: Vector2 = facings[i].normalized()
			var side := Vector2(-f.y, f.x)
			var a: int = head
			var best: float = (bodies[head] - bodies[i]).dot(f)
			for j in files[k]:
				var d: Vector2 = bodies[j] - bodies[i]
				# The nearest ahead of him in his file, by his eyes and the other's own.
				if d.dot(f) > 0.0 and d.dot(f) < best and j != i and absf(d.dot(side)) < file_pitch \
						and d.dot(facings[j].normalized()) > 0.0:
					a = j
					best = d.dot(f)
			var told: bool = word.size() == n and word[a] == 1   # as passed back on the last tick
			var gone: bool = told
			if a != head and not UnitFormation.explicatio_file_stays(file_ids[a], lane_split, inward):
				gone = gone or out_of_file(bodies[a], bodies[i], bodies[head], side) > half
			if best > 0.0 and (stay or not gone):
				leaders[i] = a
				offsets[i] = Vector2(0.0, rank_pitch)
				guides[i] = SoldierFollow.NOT_FOLLOWING
				waiting[i] = 1
			elif (best > 0.0 and told) \
					or (gone and absf((bodies[i] - bodies[head]).dot(Vector2(-hf.y, hf.x))) > half):
				out[i] = 1   # told to go, or gone and out of his leader's line: he never waits again
	plan["word_passed"] = ExplicatioSettled.men(dealt, is_head, seen.merged({"waiting": waiting,
			"bodies": bodies, "facings": facings, "offsets": dealt_offsets}), n)
	plan["leaders"] = leaders
	plan["offsets"] = offsets
	plan["guides"] = guides
	plan["waiting"] = waiting
	plan["released"] = out
	return plan


## How far the man at `man` stands out of his file, across it (`side`, a unit vector), to the man
## behind him at `behind`, who sees him and their file leader at `head`: how far he is past both
## their lines to the same side, 0 or less while he is between them. As the file opens out sideways
## its men trail its leader, each a little less far over than the man ahead of him, so a man who
## only trails stands between the two, however far off the line of the man behind him.
static func out_of_file(man: Vector2, behind: Vector2, head: Vector2, side: Vector2) -> float:
	var off: float = (man - behind).dot(side)
	var lead: float = (head - behind).dot(side)
	return maxf(off - maxf(lead, 0.0), minf(lead, 0.0) - off)

