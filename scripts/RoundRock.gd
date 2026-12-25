class_name RoundRock
extends RefCounted
## The way a walker still has to go from a corner of a rock to a point beyond it, round the rock
## and never through it. PathField weighs the corners it could steer for by it: the corner a
## walker has just passed is close, but the way on from it leads back past him.


## Length of the shorter way from corner `k` of `corners` (a rect's four corners, in order round
## it) to `goal`, round `rock`. Straight when no rock lies between, else along the corners,
## whichever way about is shorter, to the first that sees `goal`. A `goal` no corner sees (inside
## the rock) is made for from the last corner.
static func way_on(k: int, corners: Array[Vector2], goal: Vector2, rock: Rect2) -> float:
	var at: Vector2 = corners[k]
	if not lies_between(at, goal, rock):
		return at.distance_to(goal)
	var best: float = INF
	for turn in [1, corners.size() - 1]:   # one way round, and the other
		var here: Vector2 = at
		var walked: float = 0.0
		for step in range(1, corners.size()):
			var next: Vector2 = corners[(k + turn * step) % corners.size()]
			walked += here.distance_to(next)
			here = next
			if not lies_between(here, goal, rock):
				break
		best = minf(best, walked + here.distance_to(goal))
	return best


## The corner `raw` of a rock about `centre`, moved by `lane` to keep a walker off his neighbour's
## path, but only outward: a lane that cut in behind the corner would leave the next one out of his
## sight for good, with the rock in the way. A lane that leads straight in at the corner is turned
## about and walked at `turned_share` of its width, so he shares neither the corner itself nor the
## lane of the neighbour who was given the outward one.
static func lane_corner(raw: Vector2, lane: Vector2, centre: Vector2,
		turned_share: float = 0.5) -> Vector2:
	var out: Vector2 = (raw - centre).sign()
	var outward: Vector2 = lane * out
	if outward.x < 0.0 and outward.y < 0.0:
		return raw - lane * turned_share
	return raw + outward.max(Vector2.ZERO) * out


static func lies_between(a: Vector2, b: Vector2, rock: Rect2) -> bool:
	return PathField.segment_intersects_rect(a, b, rock)
