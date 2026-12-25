class_name GroupMark
extends RefCounted
## The mark of an order given to several units at once. They march as one line, each the same way and
## as far, so the line keeps its shape. Where part of it would come to stand off the field, the mark is
## moved for the whole line, to the nearest from which every unit stands on the field. Pulling back
## only the units that would not fit (Unit.clamp_order_destination) puts them on their neighbours' ground.

## How often the mark is looked at again: a shorter way ends on another facing, and a block on another
## facing reaches farther one way and less far the other.
const LOOKS := 4   # a search bound, not a gameplay length
## How far inside the edge a unit is kept, so that rounding does not put it over.
const INSIDE := 0.01   # tuned in wu


## The way all of `units` are to go when ordered `shift` from where they stand. Each axis of the field
## is met by itself, and is only ever shortened: a unit that overhangs an edge as it stands may march
## along it, not further off, and one ordered alone is left to its own pull-back.
static func on_field(units: Array[Unit], shift: Vector2, looks: int = LOOKS) -> Vector2:
	if units.size() < 2:
		return shift
	for _look in looks:
		var least := Vector2(minf(shift.x, 0.0), minf(shift.y, 0.0))
		var most := Vector2(maxf(shift.x, 0.0), maxf(shift.y, 0.0))
		for u in units:
			var stands: Dictionary = u._order_clamp_context(u.position + shift)
			var field: Rect2 = stands["bounds"]
			if not field.has_area():
				continue
			var along := Vector2.from_angle(u.ranks_on_arrival(u.position + shift, false))
			var ranks: Vector2 = along.abs() * stands["half"].x
			var files: Vector2 = along.orthogonal().abs() * stands["half"].y
			var reach: Vector2 = ranks + files + Vector2.ONE * INSIDE
			least = least.max((field.position + reach - u.position).min(Vector2.ZERO))
			most = most.min((field.end - reach - u.position).max(Vector2.ZERO))
		var fits: Vector2 = shift.clamp(least, most)
		if fits == shift:
			break
		shift = fits
	return shift


## `dest`, where the middle of `units` (`centre`) was ordered to, or where it is moved to. The first unit
## that would have stood off the field says so to `tell`, as a unit ordered alone does.
static func given(units: Array[Unit], centre: Vector2, dest: Vector2, tell := Callable()) -> Vector2:
	var asked: Vector2 = dest - centre
	var way: Vector2 = on_field(units, asked)
	if way == asked:
		return dest
	if tell.is_valid():
		for u in units:
			if u.clamp_order_destination(u.position + asked) != u.position + asked:
				tell.call(OrderOutcomeReport.create(u, u.position + asked, u.position + way,
						OrderOutcomeReport.Reason.CLAMPED_FIELD_EDGE))
				break
	return centre + way
