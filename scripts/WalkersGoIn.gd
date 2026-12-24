class_name WalkersGoIn
## The men a hold-ground about-face sends round their own flank, and when they may turn in along their
## rank (UnitFormation.apply_traverse_flank_arcs). They come in one behind another. Where the first
## stops short of an empty place further in, the next man comes up behind him and the two change
## places (NeighboursTrade), so the first goes on in.


## Has a man come down the side as far as his own rank? He walks from the far end of the block, so
## a step too far is still round. Half a pitch is the edge of the place itself.
static func is_round(here: Vector2, place: Vector2, spacing: float) -> bool:
	return (place.y - here.y) * signf(place.y) < spacing * 0.5
