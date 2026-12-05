class_name ExplicatioSettled
## Which men of an explicatio drill have settled and passed the word back, so that a man waiting
## in his unopened old file goes (ExplicatioOpening.hold_unopened). Read from what each man's body
## shows (Unit._explicatio_seen), the deal, and the word from the man he dresses on. Pure.


## Each of `n` men has settled, and passes the word back to the man behind him, when:
## - he is at rest on his own place by the deal (`seen` "at_rest", "placed") and has had the word
##   from the man he dresses on by the deal (`leaders`; "word", that man's word as passed on the
##   last tick; a man who dresses on nobody, SoldierFollow.STAND or HOLD, below 0, needs none; a
##   leader out of range tells nobody); or
## - he is held short of his place by what no man of the drill can move ("pinned": against a rock
##   face with his place across it, ExplicatioRock.in_way, and no nearer his place than on the last
##   tick; or, at rest, a body of another regiment touching him in his way), however far he has
##   gone, so a leader the rock holds still lets his file go; or
## - he is at rest short of his place and either the leader of his file (`is_head`), gone from
##   where he stood when the drill began ("moved"), or a man with a man of another old file
##   standing in his way, at rest and gone from his ground or against rock (body_in_way), or at
##   rest with his body pressed into his, wherever his ground was (pressed_in_way) ("blocked"). On
##   his place he needs the word, leader or not.
## A man still waiting in his unopened old file ("waiting", his own reading this tick) settles
## nothing: his file holds him, and whatever else stops him there says nothing of the man ahead.
## Sight alone cannot tell a man settled on his place from one trailing at a rank pitch, which is
## his place too, so the word passes back man by man, a tick each: the sim's inference. Aelian 35
## (Tactiks, 1616, p. 143) and Asclepiodotus 12.10-11 give commands by voice, visible sign and
## trumpet and say nothing of a word passed along a file; whether Arrian's Tactica does was not
## checked (that covers only the passed word).
## Gone and at rest alone does not settle a man of the column: the men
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
	for i in range(n):
		if waiting.size() == n and waiting[i] == 1:
			continue   # held in his file
		var j: int = leaders[i]
		var told: bool = j < 0 or (j < n and word.size() == n and word[j] == 1)
		var held: bool = placed[i] == 0 and ((moved[i] == 1 and is_head[i] == 1) or blocked[i] == 1)
		if (pinned.size() == n and pinned[i] == 1) \
				or (at_rest[i] == 1 and ((placed[i] == 1 and told) or held)):
			out[i] = 1
	return out


## Whether a man of another old file (`old_files`, by index) who stands (`standing`) is directly in
## man `j`'s way to `place`: ahead of him along it, within a body's breadth (twice `r`) of it, and
## touching him, at most twice `r` and `reach` off. Men of his own old file are the column he
## trails: counting them settles a man of the column merely at rest behind it. A man stands at rest
## and gone from his starting ground (one still on it goes as his file opens; one walking past is
## gone the next moment), or at rest against rock even on his ground, since `j` cannot tell him
## from a man the rock holds there.
static func body_in_way(j: int, place: Vector2, bodies: PackedVector2Array,
		old_files: PackedInt32Array, standing: PackedByteArray, r: float, reach: float) -> bool:
	var way: Vector2 = (place - bodies[j]).normalized()
	for k in range(mini(mini(bodies.size(), old_files.size()), standing.size())):
		if old_files[k] != old_files[j] and standing[k] == 1 \
				and touching_ahead(bodies[k] - bodies[j], way, r, reach):
			return true
	return false


## Whether a man of another file (`files`, by index) at rest (`at_rest`) is directly in man `j`'s
## way to `place` with his body pressed into `j`'s: ahead of him along it, within a body's breadth
## (twice `r`) of it, and nearer than twice `r`, so the two bodies overlap. Such a man stands in
## `j`'s way however far he has gone from his ground: `j` feels him there and cannot walk on, and
## one held on his ground by `j` himself goes no more than `j` does. Two men a pitch apart that no
## more than touch do not count, so a man still waiting on his ground beside him does not
## (body_in_way keeps its own reading for them). Only the men of his own file are left out, the
## column he leads or trails; the other half of his old file is as solid as any other man.
static func pressed_in_way(j: int, place: Vector2, bodies: PackedVector2Array,
		files: PackedInt32Array, at_rest: PackedByteArray, r: float) -> bool:
	var way: Vector2 = (place - bodies[j]).normalized()
	for k in range(mini(mini(bodies.size(), files.size()), at_rest.size())):
		var d: Vector2 = bodies[k] - bodies[j]
		if files[k] != files[j] and at_rest[k] == 1 \
				and touching_ahead(d, way, r, 0.0) and d.length() < 2.0 * r:
			return true
	return false


## Whether a body at offset `d` from a man stands ahead of him along `way`, within a body's
## breadth (twice `r`) of it and no more than twice `r` and `reach` off.
static func touching_ahead(d: Vector2, way: Vector2, r: float, reach: float) -> bool:
	return d.dot(way) > 0.0 and absf(d.cross(way)) < 2.0 * r and d.length() <= 2.0 * r + reach
