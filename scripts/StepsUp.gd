class_name StepsUp
## A man who cannot get by the comrades standing in their places to an empty place among them takes
## the place of the one beside it, and that one steps up into the empty place. So where men stand too
## close to pass between, the gap comes to the man who needs it. It is a change of places like any
## other (NeighboursTrade): each man picks for himself, from where he, the comrades about him and
## their places stood last tick, and only two who picked each other change. No source we hold says how
## men close such a gap: it is the sim's reading.


## The comrade man `i` would change with so, or -1, of those he felt against him (`felt`) that `may`
## allows. `off` says who is not on his place (OffTheirPlaces). One of them picks a man on his own
## place, the one whose place is nearest him, if it is nearer him than his own. A man on his place
## picks one of `off` who would so gain by it, the one whose place is nearest where he stands. Either
## way the empty place must be the settled man's to step into (_is_beside).
static func choice(i: int, here: PackedVector2Array, places: PackedVector2Array, felt: PackedInt32Array,
		may: PackedByteArray, off: OffTheirPlaces) -> int:
	var out: int = -1
	var least: float = INF
	var coming: bool = off.is_off[i] == 1
	for j in felt:
		if j == i or may[j] == 0 or (off.is_off[j] == 1) == coming:
			continue
		var a: int = i if coming else j   # the man coming in, and the one on his place
		var b: int = j if coming else i
		var far: float = here[a].distance_squared_to(places[b])
		if far >= here[a].distance_squared_to(places[a]) or not _is_beside(a, b, here, places, off):
			continue
		var measure: float = far if coming else here[b].distance_squared_to(places[a])
		if measure < least:
			least = measure
			out = j
	return out


## Whether man `b` stands nearer to the place of man `a` than `a` himself and any other man not on his own.
## Were `a` the nearer, the two would change back on the next tick, and so on without end.
static func _is_beside(a: int, b: int, here: PackedVector2Array, places: PackedVector2Array,
		off: OffTheirPlaces) -> bool:
	return off.about(places[a], here[b].distance_to(places[a])).is_empty()
