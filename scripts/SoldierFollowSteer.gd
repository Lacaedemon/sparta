class_name SoldierFollowSteer
extends RefCounted
## How a following man (SoldierFollow) heads for his place: the way a man in a file does. He
## first gets onto his place's line across his front, and comes up along it only as he gets onto
## that line and as the gap he is stepping into opens. So a man who has to change file steps
## sideways out of the file he stands in before he advances, rather than cutting a diagonal
## through the men beside him. Falling back into his place is always free.
##
## SoldierBodies.step steers each following man on his steer_point instead of his slot.


## Where a man at `pos` facing `facing` heads this tick for `target`: the full step across his
## front, and only the share of the step along it that he is on the target's line, falling from
## all of it on the line to none `line_width` or more off it. `room` (0 to 1) is how much of the
## step along his front the way ahead allows (lane_blockers: 1 while his lane is empty, 0 while
## a man stands in it), so he comes up into the gap once it has opened and not before. A target
## behind him, and a non-positive `line_width`, he heads straight for.
static func steer_point(pos: Vector2, facing: Vector2, target: Vector2, line_width: float,
		room: float = 1.0) -> Vector2:
	if line_width <= 0.0:
		return target
	var front: Vector2 = facing.normalized()
	var right: Vector2 = SoldierFollow.right_of(front)
	var d: Vector2 = target - pos
	var across: float = d.dot(right)
	var along: float = d.dot(front)
	if along <= 0.0:
		return target   # falling back into his place cuts across no file ahead of him
	var share: float = clampf(room, 0.0, 1.0)
	var on_line: float = clampf(1.0 - absf(across) / line_width, 0.0, 1.0)
	# TODO(#1974): the step across is taken whole; a man should not step sideways into a body
	# beside him. Gating it on the space beside him left held drills that never ended.
	return pos + right * across + front * along * minf(on_line, share)


## One tick of a following man's velocity `vel` toward `desired`, the change bounded by `accel`
## (world units/s^2) as anywhere. While he sheds speed across his front (`right`) and only speeds
## up along it, the change goes across first, then along it with what is left. steer_point's
## arrival term asks him for a speed across his front he can shed in his own distance to his
## place's line (sqrt(2 a d) or less), but only if he spends his acceleration on it. Moving his
## whole velocity straight toward `desired` splits the change between the two, and the step
## forward he asks for as he nears his line is far larger than the step across he still has to
## shed, so it would take most of his acceleration and carry him on past his line toward the next
## file's lane. Otherwise the change goes straight toward `desired`, split between the two: while
## he gathers speed across nothing is carrying him past his line, and when he must slow along his
## front as well (he nears his place along it, or a man of another file has come into his lane),
## both are stops, so neither waits on the other.
static func step_onto_line(vel: Vector2, desired: Vector2, right: Vector2, accel: float,
		delta: float) -> Vector2:
	var budget: float = maxf(0.0, accel * delta)
	var side: Vector2 = right.normalized()
	if side == Vector2.ZERO:
		return vel.move_toward(desired, budget)
	var front: Vector2 = Vector2(side.y, -side.x)   # right_of(front) == side
	var across: float = vel.dot(side)
	var along: float = vel.dot(front)
	if along * (desired.dot(front) - along) < 0.0:
		return vel.move_toward(desired, budget)   # slowing along his front too
	if across * (desired.dot(side) - across) >= 0.0:
		return vel.move_toward(desired, budget)   # not shedding speed across his front
	var d_across: float = clampf(desired.dot(side) - across, -budget, budget)
	var left: float = sqrt(maxf(0.0, budget * budget - d_across * d_across))
	var d_along: float = clampf(desired.dot(front) - along, -left, left)
	return side * (across + d_across) + front * (along + d_along)


## The men standing in the lane a man at `pos`, facing `facing`, comes up to his place along the
## line through `line`: of the men `candidates` (indices into `positions`), those of a file other
## than `own_file` (`files`, index-aligned with `positions`; his own file follows him in column)
## less than `clear` off that line across his front, from level with him (`behind` back) to
## `reach` ahead of him along it. `clear` is what he needs: the lesser of a body's width, so that
## two bodies pass side by side without touching, and the file pitch less the distance the men
## stand on their places to, as near as the line will ever let them (Unit.explicatio_lane_clear).
## He comes up only while the lane is empty. With `places` (each man's own place, index-aligned
## with `positions`), a man still on the wrong side of the line stands in it too: one whose body
## stands on the other side of the line, across this man's front, from his own place has still to
## step across the lane to it. Which side is read from where the two stand and the man's own
## facing, never from file numbers, so a block whose files are numbered right to left (a mirror)
## reads the same. The interval beside a file is not open until that file has opened past it:
## bodies do not pass through each other, so a man who came up while a man of the file beside him
## had still to cross his lane would be met by him there, and the two, the column behind the one
## and the file behind the other, would wedge each other in.
static func lane_blockers(pos: Vector2, facing: Vector2, line: Vector2,
		positions: PackedVector2Array, candidates: PackedInt32Array, files: PackedInt32Array,
		own_file: int, clear: float, reach: float, behind: float,
		places: PackedVector2Array = PackedVector2Array()) -> PackedInt32Array:
	var crossing: bool = not places.is_empty()
	var out := PackedInt32Array()
	if crossing and places.size() != positions.size():
		push_error("SoldierFollowSteer.lane_blockers: %d places for %d men" % [places.size(),
				positions.size()])
		return out
	var front: Vector2 = facing.normalized()
	var right: Vector2 = SoldierFollow.right_of(front)
	for j in candidates:
		if files[j] == own_file:
			continue
		var along: float = (positions[j] - pos).dot(front)
		if along < -behind or along > reach:
			continue
		var across: float = (positions[j] - line).dot(right)
		if absf(across) < clear or (crossing and across * (places[j] - line).dot(right) < 0.0):
			out.push_back(j)
	return out
