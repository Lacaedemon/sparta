class_name ExplicatioRock
## What rock shows a man of an explicatio drill (Unit._explicatio_seen): whether he stands against
## it, and whether it lies across his way to his place. `rock` is the block rects grown by his
## radius (PathField.grown_block_rects), the ground the push-out leaves a body pressed on. Pure.


## Whether a man's `body` stands against rock: on or inside one of `rock`, where the push-out
## leaves a body pressed on a face, whatever his way.
static func against(body: Vector2, rock: Array[Rect2]) -> bool:
	for g in rock:
		if body.x >= g.position.x and body.x <= g.end.x and body.y >= g.position.y and body.y <= g.end.y:
			return true
	return false


## Whether rock lies across a man's way from `body` to his `place`: he stands against one of
## `rock` (against), and his place lies across the face nearest him (the one the push-out would
## move him back through) and within its length. On a corner both faces there are nearest, and
## his place must lie across both: walking along either face away from the corner, the rock is
## not in his way. Walking along a face (either side), toward a place just past its corner, or
## standing clear of the rock, even just off a corner, he has no rock in his way.
static func in_way(body: Vector2, place: Vector2, rock: Array[Rect2]) -> bool:
	for g in rock:
		# How far he stands out from each face's line (negative inside); the largest is his face.
		var out := [g.position.x - body.x, body.x - g.end.x, g.position.y - body.y, body.y - g.end.y]
		var near: float = out.max()
		if near > 0.0:
			continue   # clear of this rock: off its face, or off a corner
		var held: bool = true
		for face in range(4):
			if out[face] == near:
				held = held and _across(face, place, g)
		if held:
			return true
	return false


## Whether `place` lies across face `face` of `g` (0 west, 1 east, 2 north, 3 south: on the rock's
## side of that face's line) and within the face's length.
static func _across(face: int, place: Vector2, g: Rect2) -> bool:
	var across: bool = [place.x > g.position.x, place.x < g.end.x, place.y > g.position.y,
			place.y < g.end.y][face]
	var along: bool = (place.y >= g.position.y and place.y <= g.end.y) if face < 2 \
			else (place.x >= g.position.x and place.x <= g.end.x)
	return across and along
