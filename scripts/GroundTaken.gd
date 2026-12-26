class_name GroundTaken
## The ground a file leader finds taken as his block opens out or widens (OpensAway, LeavesRoom): rock, and
## friends who stand there or are only now marching off. He keeps his file's distance from the man at the end of a friend's rank as he does
## from the file beside him in his own block, so nobody of either is pushed. No drill book found says what a
## block did whose neighbour stood on the ground it was to open onto: this is the sim's own reading.


## The boxes `unit`'s file leaders keep out of, with files `pitch` apart.
static func by(unit: Unit, pitch: float) -> Array[KeepOffBox]:
	var out: Array[KeepOffBox] = []
	for r: Rect2 in GrownRock.grown_rock(unit):
		out.append(KeepOffBox.new(r, 0.0))
	for f: Unit in FriendsGround.standing(unit, true) + FriendsMarching.near(unit):
		# A friend's box runs to the edge of his men's bodies: from there it is a pitch to a man's middle.
		var off: float = maxf(pitch - f.soldier_body_radius(), unit.soldier_body_radius())
		var box: Rect2 = f._ground_box if f._ground_box.has_area() else f._march_box
		out.append(KeepOffBox.new(box.grow(off), f._grid_angle_at_step))
	return out
