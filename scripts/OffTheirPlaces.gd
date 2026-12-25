class_name OffTheirPlaces
extends RefCounted
## The men of a block who are not on their places, filed by where they stand, for those who read the
## comrades about a spot (StandsClear, StepsUp): in a block of thousands a man must not look through
## all of them.

## 1 for each man who is off his place.
var is_off := PackedByteArray()
## The men off their places, first to last.
var men := PackedInt32Array()

var _here: PackedVector2Array
var _cell: float
var _filed: Dictionary = {}   # Vector2i -> PackedInt32Array


## The men at `here` farther than `on_place` from their `places`, filed in squares of side `cell`.
## With an `on_place` of 0 nobody counts as off.
func _init(here: PackedVector2Array, places: PackedVector2Array, on_place: float, cell: float) -> void:
	_here = here
	_cell = cell
	is_off.resize(here.size())
	if on_place <= 0.0:
		return
	for i in range(here.size()):
		if here[i].distance_squared_to(places[i]) > on_place * on_place:
			is_off[i] = 1
			men.append(i)
			var key: Vector2i = _key(here[i])
			var filed: PackedInt32Array = _filed.get(key, PackedInt32Array())
			filed.append(i)
			_filed[key] = filed


func _key(spot: Vector2) -> Vector2i:
	return Vector2i((spot / _cell).floor())


## Those of them nearer than `radius` to `spot`.
func about(spot: Vector2, radius: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	if men.is_empty():
		return out
	var from: Vector2i = _key(spot - Vector2(radius, radius))
	var to: Vector2i = _key(spot + Vector2(radius, radius))
	for x in range(from.x, to.x + 1):
		for y in range(from.y, to.y + 1):
			for k in _filed.get(Vector2i(x, y), PackedInt32Array()):
				if _here[k].distance_squared_to(spot) < radius * radius:
					out.append(k)
	return out
