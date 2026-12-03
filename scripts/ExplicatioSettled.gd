class_name ExplicatioSettled
## Which men of an explicatio drill have settled and passed the word back, so that a man waiting
## in his unopened old file goes (ExplicatioOpening.hold_unopened). Read from what each man's body
## shows (Unit._explicatio_seen), the deal, and the word from the man he dresses on. Pure.


## Each of `n` men has settled, and passes the word back to the man behind him, when:
## - he is at rest on his own place by the deal (`seen` "at_rest", "placed") and has had the word
##   from the man he dresses on by the deal (`leaders`; "word", that man's word as passed on the
##   last tick; a man who dresses on a point, -1, needs none; a leader out of range tells
##   nobody); or
## - he is held short of his place by what no man of the drill can move ("pinned": against a rock
##   face with his place across it, rock_in_way; or, at rest, a body of another regiment touching
##   him in his way), however far he has gone, so a leader the rock holds still lets his file go; or
## - he is at rest short of his place and either the leader of his file (`is_head`), gone from
##   where he stood when the drill began ("moved"), or a man with a man of another old file
##   standing in his way, at rest and gone from his ground or against rock ("blocked",
##   body_in_way). On his place he needs the word, leader or not.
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
	for i in range(n):
		var j: int = leaders[i]
		var told: bool = j < 0 or (j < n and word.size() == n and word[j] == 1)
		var held: bool = placed[i] == 0 and ((moved[i] == 1 and is_head[i] == 1) or blocked[i] == 1)
		if (pinned.size() == n and pinned[i] == 1) \
				or (at_rest[i] == 1 and ((placed[i] == 1 and told) or held)):
			out[i] = 1
	return out


## Whether a man of another old file (`old_files`, by index) who stands, at rest and gone from
## where he stood when the drill began or against rock (`standing`), is directly in man `j`'s way to
## `place`: ahead of him along it, within a body's breadth (twice `r`) of it, and touching him, at
## most twice `r` and `reach` off. The men of his own old file are the column he trails, not men
## in his way: counting them settles a man of the column merely at rest behind it. A man still on
## his starting ground will go as his file opens, and one walking past in front of him is gone the
## next moment: counting either settles a man nothing holds.
static func body_in_way(j: int, place: Vector2, bodies: PackedVector2Array,
		old_files: PackedInt32Array, standing: PackedByteArray, r: float, reach: float) -> bool:
	var way: Vector2 = (place - bodies[j]).normalized()
	for k in range(mini(mini(bodies.size(), old_files.size()), standing.size())):
		if old_files[k] != old_files[j] and standing[k] == 1 \
				and touching_ahead(bodies[k] - bodies[j], way, r, reach):
			return true
	return false


## Whether rock holds a man at `body` from his `place`: he stands against one of `rock` (the block
## rects grown by his radius), on or inside it as against_rock reads him, and his place lies across
## the face nearest him (the one the push-out would move him back through) and within its length.
## Walking along a face (either side), toward a place just past its corner, or standing clear of
## the rock, even just off a corner, he has no rock in his way.
static func rock_in_way(body: Vector2, place: Vector2, rock: Array[Rect2]) -> bool:
	for g in rock:
		# How far he stands out from each face's line (negative inside); the largest is his face.
		var out := [g.position.x - body.x, body.x - g.end.x, g.position.y - body.y, body.y - g.end.y]
		var face: int = out.find(out.max())
		if out[face] > 0.0:
			continue   # clear of this rock: off its face, or off a corner
		var across: bool = [place.x > g.position.x, place.x < g.end.x, place.y > g.position.y,
				place.y < g.end.y][face]
		var along: bool = (place.y >= g.position.y and place.y <= g.end.y) if face < 2 \
				else (place.x >= g.position.x and place.x <= g.end.x)
		if across and along:
			return true
	return false


## Whether a man's `body` stands against rock: on or inside one of `rock`, the block rects grown
## by his radius, where the push-out leaves a body pressed on a face, whatever his way.
static func against_rock(body: Vector2, rock: Array[Rect2]) -> bool:
	for g in rock:
		if body.x >= g.position.x and body.x <= g.end.x and body.y >= g.position.y and body.y <= g.end.y:
			return true
	return false


## Whether a body at offset `d` from a man stands ahead of him along `way`, within a body's
## breadth (twice `r`) of it and no more than twice `r` and `reach` off.
static func touching_ahead(d: Vector2, way: Vector2, r: float, reach: float) -> bool:
	return d.dot(way) > 0.0 and absf(d.cross(way)) < 2.0 * r and d.length() <= 2.0 * r + reach
