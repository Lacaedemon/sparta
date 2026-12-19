class_name ExplicatioSettled
## Which men of an explicatio drill have settled and passed the word back, so that a man waiting
## in his unopened old file goes (ExplicatioOpening.hold_unopened). Read from what each man's body
## shows (Unit._explicatio_seen), the deal, and the word from the man he dresses on. Pure.


## Each of `n` men has settled, and passes the word back to the man behind him, when:
## - he has stopped on his own place by the deal (`seen` "stopped", else "at_rest"; "placed") and
##   has had the word from the man he dresses on by the deal (`leaders`; "word", that man's word as
##   passed on the last tick; a man who dresses on nobody, SoldierFollow.STAND or HOLD, below 0,
##   needs none; a leader out of range tells nobody); or
## - he is held short of his place by what no man of the drill can move ("pinned": against a rock
##   face with his place across it, ExplicatioRock.in_way, and no nearer his place than on the last
##   tick; or, stopped, a body of another regiment touching him in his way), however far he has
##   gone, so a leader the rock holds still lets his file go; or
## - he has stopped short of his place and is either the leader of his file (`is_head`), gone from
##   where he stood when the drill began ("moved"), or a man with a man of another file
##   standing in his way, by his body alone (stands), and gone from his ground or against rock
##   (body_in_way), or standing so with his body pressed into his, wherever his ground was
##   (pressed_in_way), or a man of an interval file with a man of another file standing so in the
##   lane he comes up (lane_stood) ("blocked"); held so but not at rest, a man who dresses on the
##   man ahead of him in his file (`seen` "offsets", the deal's, with depth behind him; all such
##   when absent) only once his body is behind that man's body by his own facing (`seen` "bodies",
##   "facings"), so a man still shoved about through his file lets nobody behind him walk on past
##   him; a leader who dresses level with the man beside him has nobody of his file ahead. On
##   his place he needs the word, leader or not.
## Stopped (stopped) is his own reading: at rest, or pressed and no nearer his own place. A man
## shoved about by what holds him never reads at rest, but he goes nowhere, so he settles as one
## at rest. The manuals say nothing of men held short in the opening (Bingham's note on Aelian 33,
## Tactiks of Aelian, 1616, p. 142, has the files only "moue on till the first distance
## recouered"), so how a held man is judged settled, and the lane he waits on, are the sim's own
## modelling.
## A man still waiting in his unopened old file ("waiting", his own reading this tick) settles
## nothing: his file holds him, and whatever else stops him there says nothing of the man ahead.
## Sight alone cannot tell a man settled on his place from one trailing at a rank pitch, which is
## his place too, so the word passes back man by man, a tick each: the sim's inference. Aelian 35
## (Tactiks, 1616, p. 143) and Asclepiodotus 12.10-11 give commands by voice, visible sign and
## trumpet and say nothing of a word passed along a file; whether Arrian's Tactica does was not
## checked (that covers only the passed word).
## Gone and stopped alone does not settle a man of the column: the men
## trailing a file as it opens come to rest with it. Settles nobody when the readings do not line
## up.
static func men(leaders: PackedInt32Array, is_head: PackedByteArray, seen: Dictionary,
		n: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(n)
	var at_rest: PackedByteArray = seen.get("at_rest", PackedByteArray())
	var moved: PackedByteArray = seen.get("moved", PackedByteArray())
	var blocked: PackedByteArray = seen.get("blocked", PackedByteArray())
	var placed: PackedByteArray = seen.get("placed", PackedByteArray())
	if leaders.size() != n or at_rest.size() != n or moved.size() != n or blocked.size() != n \
			or placed.size() != n or is_head.size() != n:
		return out
	var word: PackedByteArray = seen.get("word", PackedByteArray())
	var pinned: PackedByteArray = seen.get("pinned", PackedByteArray())
	var waiting: PackedByteArray = seen.get("waiting", PackedByteArray())
	var resting: PackedByteArray = at_rest
	var stood: PackedByteArray = seen.get("stopped", PackedByteArray())
	if stood.size() == n:
		at_rest = stood   # at rest, or pressed where he stands and getting no nearer his place
	var bodies: PackedVector2Array = seen.get("bodies", PackedVector2Array())
	var facings: PackedVector2Array = seen.get("facings", PackedVector2Array())
	var sighted: bool = bodies.size() >= n and facings.size() >= n
	var offsets: PackedVector2Array = seen.get("offsets", PackedVector2Array())
	for i in range(n):
		if waiting.size() == n and waiting[i] == 1:
			continue   # held in his file
		var j: int = leaders[i]
		var told: bool = j < 0 or (j < n and word.size() == n and word[j] == 1)
		var held: bool = placed[i] == 0 and ((moved[i] == 1 and is_head[i] == 1) or blocked[i] == 1)
		# A file leader, or a column's leader, dresses level with the man beside him (his dealt
		# offset has no depth): nobody of his file is ahead of him to walk on past.
		var in_file: bool = offsets.size() != n or offsets[i].y > 0.0
		if held and resting[i] == 0 and j >= 0 and j < n and in_file:
			held = sighted and (bodies[j] - bodies[i]).dot(facings[i]) > 0.0
		if (pinned.size() == n and pinned[i] == 1) \
				or (at_rest[i] == 1 and ((placed[i] == 1 and told) or held)):
			out[i] = 1
	return out


## Which of the men whose bodies stand at `bodies` are pressed, by their own bodies' contact: on or
## inside a rock face (`rock`, grown by the radius, ExplicatioRock.against), a body of his own
## regiment among `near` (`near[j]`, the indices of the men near man j) nearer than two radii `r`
## (the bodies overlap, so the push between them moves him), or a body of another regiment touching
## him in his way on the last tick (`touched`, not ZERO). Nothing of anyone's place is read. A man
## of a column closing up in close order overlaps the men of it too, so pressed alone says nothing
## of whether he is held.
static func pressed(bodies: PackedVector2Array, touched: PackedVector2Array, rock: Array[Rect2],
		r: float, near: Array) -> PackedByteArray:
	var n: int = near.size()
	var out := PackedByteArray()
	out.resize(n)
	if bodies.size() < n:
		return out
	var reach_sq: float = 4.0 * r * r
	for j in range(n):
		if (touched.size() == n and touched[j] != Vector2.ZERO) \
				or ExplicatioRock.against(bodies[j], rock):
			out[j] = 1
			continue
		for k in near[j]:
			if k != j and k < bodies.size() and bodies[k].distance_squared_to(bodies[j]) < reach_sq:
				out[j] = 1
				break
	return out


## Which of the men whose bodies stand at `bodies` have stopped: 1 for a man at rest (`at_rest`),
## or for one pressed (`pressed`) who gets no nearer his own place (`places`) than on the last tick
## (`seen_at`) by more than `still`, the way a body at rest goes in a tick. A man shoved in place
## by what holds him moves every tick and never reads at rest, but he goes nowhere toward his
## place. A man walking free gets nearer his place every tick, pressed or not, so he reads stopped
## only at rest. This is his own reading, for his own settling: what another man reads of him is
## his body alone (stands). Fails closed, at rest alone, with no last tick that lines up.
static func stopped(bodies: PackedVector2Array, places: PackedVector2Array,
		seen_at: PackedVector2Array, at_rest: PackedByteArray, pressed_men: PackedByteArray,
		still: float) -> PackedByteArray:
	var n: int = at_rest.size()
	var out: PackedByteArray = at_rest.duplicate()
	if bodies.size() < n or places.size() != n or seen_at.size() != n or pressed_men.size() != n:
		return out
	for j in range(n):
		if out[j] == 1 or pressed_men[j] == 0:
			continue
		if seen_at[j].distance_to(places[j]) - bodies[j].distance_to(places[j]) <= still:
			out[j] = 1   # pressed, and he got no nearer his place
	return out


## Whether man `k` stands where a man at `from` sees him, by his body alone (`standing`): 1, at
## rest; 2, pressed but not at rest, and he stands only while he draws no farther from `from`
## than on the last tick (`seen_at`) by more than `still`, the way a body at rest goes in a tick.
## A man jostled where he stands stays put by `from`; one walking on or across draws off. Nothing
## of where he is making for is read. 0, or a 2 with no last tick, does not stand.
static func stands(k: int, from: Vector2, bodies: PackedVector2Array, seen_at: PackedVector2Array,
		standing: PackedByteArray, still: float) -> bool:
	if k >= standing.size() or k >= bodies.size():
		return false
	if standing[k] == 1:
		return true
	return standing[k] == 2 and k < seen_at.size() \
			and bodies[k].distance_to(from) - seen_at[k].distance_to(from) <= still


## Whether the lane a man of an interval file at `pos` comes up to his place (`place`) along holds
## a man of another file who stands there (`standing`, `seen_at` and `still` as stands reads them):
## the follow's lane (SoldierFollowSteer.lane_blockers, from level with him to `reach` ahead,
## `clear` off his line along his facing, `r` behind), read along the line through his dealt place
## rather than his follow target, which is read only after who waits is known. `candidates` are the
## men near him. He waits for an empty lane, and a lane a standing man fills never empties, so he
## is held there as surely as by a man touching him.
static func lane_stood(pos: Vector2, facing: Vector2, place: Vector2,
		bodies: PackedVector2Array, candidates: PackedInt32Array, files: PackedInt32Array,
		own_file: int, standing: PackedByteArray, clear: float, reach: float, r: float,
		seen_at: PackedVector2Array = PackedVector2Array(), still: float = 0.0) -> bool:
	var front: Vector2 = facing.normalized()
	var line: Vector2 = place + front * (pos - place).dot(front)   # his place's line, level with him
	for k in SoldierFollowSteer.lane_blockers(pos, facing, line, bodies, candidates, files,
			own_file, clear, reach, r):
		if stands(k, pos, bodies, seen_at, standing, still):
			return true
	return false


## Whether a man of another file (`files`, by index) who stands (`standing`) is directly in man
## `j`'s way to `place`: ahead of him along it, within a body's breadth (twice `r`) of it, and
## touching him, at most twice `r` and `reach` off. Men of his own file are the column he leads or
## trails: counting them settles a man of the column merely at rest behind it. The other half of
## his old file is as solid as any other man, as pressed_in_way reads it: where the rock pins both
## halves into one column, a man of one half stands in the way of the man of the other behind him,
## who follows his own file leader past him and cannot. A man stands
## (`standing`, `seen_at` and `still` as stands reads them, by his body alone) and is gone from his
## starting ground (one still on it goes as his file opens; one walking past is gone the next
## moment), or stands against rock even on his ground, since `j` cannot tell him from a man the
## rock holds there; the caller marks which.
static func body_in_way(j: int, place: Vector2, bodies: PackedVector2Array,
		files: PackedInt32Array, standing: PackedByteArray, r: float, reach: float,
		seen_at: PackedVector2Array = PackedVector2Array(), still: float = 0.0) -> bool:
	var way: Vector2 = (place - bodies[j]).normalized()
	for k in range(mini(mini(bodies.size(), files.size()), standing.size())):
		if files[k] != files[j] and touching_ahead(bodies[k] - bodies[j], way, r, reach) \
				and stands(k, bodies[j], bodies, seen_at, standing, still):
			return true
	return false


## Whether a man of another file (`files`, by index) who stands (`standing`, `seen_at` and `still`
## as stands reads them, by his body alone) is directly in man `j`'s way to `place` with his body
## pressed into `j`'s: ahead of him along it, within a body's breadth (twice `r`) of it, and nearer
## than twice `r`, so the two bodies overlap. Such a man stands in `j`'s way however far he has
## gone from his ground: `j` feels him there and cannot walk on, and one held on his ground by `j`
## himself goes no more than `j` does. Two men a pitch apart that no more than touch do not count,
## so a man still waiting on his ground beside him does not (body_in_way keeps its own reading for
## them). Only the men of his own file are left out, the column he leads or trails; the other half
## of his old file is as solid as any other man.
static func pressed_in_way(j: int, place: Vector2, bodies: PackedVector2Array,
		files: PackedInt32Array, standing: PackedByteArray, r: float,
		seen_at: PackedVector2Array = PackedVector2Array(), still: float = 0.0) -> bool:
	var way: Vector2 = (place - bodies[j]).normalized()
	for k in range(mini(mini(bodies.size(), files.size()), standing.size())):
		var d: Vector2 = bodies[k] - bodies[j]
		if files[k] != files[j] and touching_ahead(d, way, r, 0.0) and d.length() < 2.0 * r \
				and stands(k, bodies[j], bodies, seen_at, standing, still):
			return true
	return false


## Whether a body at offset `d` from a man stands ahead of him along `way`, within a body's
## breadth (twice `r`) of it and no more than twice `r` and `reach` off.
static func touching_ahead(d: Vector2, way: Vector2, r: float, reach: float) -> bool:
	return d.dot(way) > 0.0 and absf(d.cross(way)) < 2.0 * r and d.length() <= 2.0 * r + reach
