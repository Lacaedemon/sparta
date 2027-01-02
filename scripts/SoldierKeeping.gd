class_name SoldierKeeping
extends RefCounted
## Relational formation keeping: each man of a block keeps his station on men he can see, not on
## a slot laid out from the unit's position. SoldierKeepingPlan says whom he keeps on; here is
## where that puts him. His place is set in the frame of the man he keeps on: across that man's
## front he covers his leader, or stands his intervals from his dressing man, away from the guide;
## along it he stands level with his dressing man, or, with nobody toward the guide, a rank pitch
## behind his leader for each rank between them. The intervals are the ones the order sets (Asclepiodotus 4).
## Every input is read as the men stood when the tick began, so no man reads another's step of
## the same tick. The guide walks his own path (SoldierKeepingGuide).

const NONE := SoldierKeepingPlan.NONE


## Each man's place under `keeping` (SoldierKeepingPlan.plan's result), index-aligned with
## `bodies`: `bodies`, `facings`, `files` and `ranks` are the men as they stood when the tick
## began; `file_pitch` and `rank_pitch` the intervals between files and ranks. The guide, and a
## man whose kept man has no facing, stand where they are. Passed the men's velocities with zero
## pitches, it gives the velocity each place moves at, axis by axis. Arrays that do not line up
## give an empty result.
## native/src/ copies this in C++ (native/README.md): change both together.
static func places(bodies: PackedVector2Array, facings: PackedVector2Array,
		files: PackedInt32Array, ranks: PackedInt32Array, keeping: Dictionary,
		file_pitch: float, rank_pitch: float) -> PackedVector2Array:
	var n: int = bodies.size()
	var leaders: PackedInt32Array = keeping.get("leaders", PackedInt32Array())
	var dressers: PackedInt32Array = keeping.get("dressers", PackedInt32Array())
	var out := PackedVector2Array()
	if facings.size() < n or files.size() != n or ranks.size() != n or leaders.size() != n \
			or dressers.size() != n:
		return out
	var native: RefCounted = NativeSim.keeping()
	if native != null:
		native.read_men(facings, files, ranks, leaders, dressers)
		return native.places(bodies, file_pitch, rank_pitch)
	out.resize(n)
	for i in range(n):
		out[i] = place_of(i, leaders[i], dressers[i], bodies, facings, files, ranks, file_pitch, rank_pitch)
	return out


## The velocity each man's place moves at under `keeping`, from the men's velocities `vels` (places with
## zero pitches), and none for the guide or a man whose kept man has no facing.
## native/src/ copies this in C++ (native/README.md): change both together.
static func carried(vels: PackedVector2Array, facings: PackedVector2Array, files: PackedInt32Array,
		ranks: PackedInt32Array, keeping: Dictionary) -> PackedVector2Array:
	var native: RefCounted = NativeSim.keeping()
	if native != null:
		native.read_men(facings, files, ranks, keeping["leaders"], keeping["dressers"])
		return native.carried(vels)
	var out: PackedVector2Array = places(vels, facings, files, ranks, keeping, 0.0, 0.0)
	for i in range(out.size()):
		var ref: int = SoldierKeepingPlan.keeps_on(i, keeping["leaders"], keeping["dressers"])
		if ref == NONE or facings[ref].is_zero_approx():
			out[i] = Vector2.ZERO
	return out


## Man `i`'s place behind `lead` and beside `dress` (NONE for nobody); the rest as for places.
static func place_of(i: int, lead: int, dress: int, bodies: PackedVector2Array,
		facings: PackedVector2Array, files: PackedInt32Array, ranks: PackedInt32Array,
		file_pitch: float, rank_pitch: float) -> Vector2:
	var ref: int = lead if lead != NONE else dress
	if ref == NONE or facings[ref].is_zero_approx():
		return bodies[i]
	var front: Vector2 = facings[ref].normalized()
	var right: Vector2 = SoldierFollow.right_of(front)
	# Across the front: cover the man ahead, or stand the intervals from the dressing man.
	var across: Vector2 = bodies[lead] if lead != NONE \
			else bodies[dress] - right * float(files[dress] - files[i]) * file_pitch
	# Along it: level with the dressing man, or a rank pitch a rank behind the man ahead.
	var depth: Vector2 = bodies[dress] - front * float(ranks[i] - ranks[dress]) * rank_pitch \
			if dress != NONE \
			else bodies[lead] - front * float(ranks[i] - ranks[lead]) * rank_pitch
	return right * across.dot(right) + front * depth.dot(front)


## The men who dress on each of `n` men, from each man's dressing man (`dressers`, NONE for none):
## man i's are "by"[k] for k from "start"[i] up to "start"[i + 1]. A man can have one on each side
## (a guide's file inside the block) and, past a gap in a rank, a file leader dressing on him too.
static func dressed_on(dressers: PackedInt32Array, n: int) -> Dictionary:
	return Remembered.answer(_dressed_known, _file_by_dresser, [dressers, n]).duplicate(true)


static var _dressed_known: Dictionary = {}   # the last answers of _file_by_dresser (Remembered)


## dressed_on, worked out.
static func _file_by_dresser(dressers: PackedInt32Array, n: int) -> Dictionary:
	var start := PackedInt32Array()
	start.resize(n + 1)
	start.fill(0)
	for m in range(mini(n, dressers.size())):
		if dressers[m] >= 0 and dressers[m] < n:
			start[dressers[m] + 1] += 1
	for i in range(n):
		start[i + 1] += start[i]
	var by := PackedInt32Array()
	by.resize(start[n])
	var filled: PackedInt32Array = start.slice(0, n)
	for m in range(mini(n, dressers.size())):
		var d: int = dressers[m]
		if d >= 0 and d < n:
			by[filled[d]] = m
			filled[d] += 1
	return {"start": start, "by": by}


## This tick's keeping for `unit`'s first `n` men (Unit.keeps_relationally), read from where
## they stood and how they moved when the tick began, without changing the unit: the plan's
## "leaders", "dressers" and "guide"; "followers", the man behind each in his file (NONE for the
## last); "dressed_start" and "dressed_by", the men who dress on each (dressed_on); "bodies" and "vels"; "places", the guide's being his mark (SoldierKeepingGuide.step),
## or where he stands with no path; "carried", the velocity
## each man's place moves at (zero for a man who stands); "passed", how many points of his route
## (Unit.guide_route) the guide has passed; and "short" and "carry", how far short of his mark he
## turns for the next point and the speed he may have there (SoldierKeepingGuide.step). Nothing
## here reads unit.position or where the slot grid stands; on a march the guide's route alone
## reads the grid's layout, his post in the block laid at the end of each leg he walks. `was`, if
## given, is how the men faced `delta` seconds ago, before a wheel turned them (GuideWheel).
static func targets(unit: Unit, n: int, was := PackedVector2Array(), delta: float = 0.0) -> Dictionary:
	var files: PackedInt32Array = unit._sim_soldier_file.slice(0, n)
	var ranks: PackedInt32Array = unit.soldier_ranks(n)
	var keeping: Dictionary = SoldierKeepingPlan.of(unit, n)
	var bodies: PackedVector2Array = unit._sim_soldier_pos.slice(0, n)
	var vels: PackedVector2Array = unit._sim_body_vel.slice(0, n)
	var facings: PackedVector2Array = GuideFlank.fronts(unit).slice(0, n)
	var leaders: PackedInt32Array = keeping["leaders"]
	var followers := PackedInt32Array()
	followers.resize(n)
	followers.fill(NONE)
	for i in range(leaders.size()):
		if leaders[i] != NONE:
			followers[leaders[i]] = i
	var dressed: Dictionary = dressed_on(keeping["dressers"], n)
	# Whom each looks to for his dressing: past men out of their places (DressOnTheLine).
	var sees: Dictionary = {"leaders": leaders, "dressers": keeping["dressers"]}
	var line: Dictionary = {}
	if unit.dress_past >= 0.0 and leaders.size() == n:
		line = DressOnTheLine.read(bodies, facings, files, ranks, keeping,
				unit.file_pitch_wu(), unit.rank_pitch_wu(), unit.dress_past)
		sees["dressers"] = line["dressers"]
	var out: PackedVector2Array = places(bodies, facings, files, ranks, sees,
			unit.file_pitch_wu(), unit.rank_pitch_wu())
	var moving: PackedVector2Array = carried(vels, facings, files, ranks, sees)
	if delta > 0.0 and was.size() == n and was != facings:
		# The men they keep on turned this tick from `was`: their places swing round with them.
		var unturned: PackedVector2Array = places(bodies, was, files, ranks, sees,
				unit.file_pitch_wu(), unit.rank_pitch_wu())
		for i in range(moving.size()):
			moving[i] += (out[i] - unturned[i]) / delta
	if not line.is_empty():
		out = DressOnTheLine.up_when_open(out, bodies, facings, files, leaders, line, unit.dress_past,
				float(Array(ranks).max() + 1) * unit.rank_pitch_wu())
	out = KeepersFallBack.in_lanes(unit, out, bodies, facings, sees)
	var guide: int = keeping["guide"]
	var passed: int = 0
	var carry: float = 0.0
	var short: float = 0.0
	if guide != NONE and out.size() == n:
		var step: Dictionary = SoldierKeepingGuide.step(bodies[guide], unit.guide_route(guide),
				unit.guide_reach(), maxf(unit.accel, SoldierBodies.BODY_ACCEL_FLOOR))
		passed = step["passed"]
		carry = step["carry"]
		short = step["short"]
		out[guide] = step["mark"]
	keeping["followers"] = followers
	keeping["dressed_start"] = dressed["start"]
	keeping["dressed_by"] = dressed["by"]
	keeping["bodies"] = bodies
	keeping["vels"] = vels
	keeping["places"] = out
	keeping["carried"] = moving
	keeping["passed"] = passed
	keeping["carry"] = carry
	keeping["short"] = short
	return keeping
