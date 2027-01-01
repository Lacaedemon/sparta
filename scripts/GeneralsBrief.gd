class_name GeneralsBrief
## What the enemy's general knows before the battle, in words, for a model to plan from (ModelPlan):
## his own units, the foes his army can see as it forms up, and how the ground lies. Everything is told
## as he would see it, ahead of him or to his left, never as a point on a map.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")

# As cosines of the angle off his front: nearer it than STRAIGHT is ahead, farther than BESIDE is to a side.
const STRAIGHT := 0.95
const BESIDE := 0.35


## `team`'s general's brief. `in_view` is what his army sees, his own men among it.
static func written(team: int, in_view: Array, terrain: Array, rivers: Array, rises: Array[Rise] = []) -> String:
	var own: Array = in_view.filter(func(u: Unit) -> bool: return u.team == team)
	var foes: Array = in_view.filter(func(u: Unit) -> bool: return u.team != team)
	own.sort_custom(_by_uid)
	foes.sort_custom(_by_uid)
	var at: Vector2 = _middle(own)
	var front: Vector2 = _front(own)
	var lines: PackedStringArray = ["Your army, in order:"]
	var in_lines: bool = ArmyInLines.count(own) > 1
	for u: Unit in own:
		lines.append("- " + _unit(u, at, front) + (", in line %d from the front" % (u.line_index + 1) if in_lines else ""))
	lines.append("")
	if foes.is_empty():
		lines.append("You cannot see the enemy yet.")
	else:
		lines.append("The enemy you can see, about %d m off:" % roundi(DistanceLegend.metres_for_world(
				at.distance_to(_middle(foes)), WorldScaleRef.WU_PER_M)))
		for u: Unit in foes:
			lines.append("- " + _unit(u, at, front))
	lines.append("")
	lines.append("The ground:")
	for patch: Dictionary in terrain:
		var rect: Rect2 = patch["rect"]
		lines.append("- %s%s %s." % [str(patch["type"]),
				", which nobody can cross," if patch.get("kind", "block") == "block" else "",
				_where(rect.get_center(), at, front)])
	for river: River in rivers:
		lines.append("- a river %s, with %d ford(s)." % [
				_where(river.rect.get_center(), at, front), river.fords.size()])
	for rise in rises:
		lines.append("- a hill men can climb, %s m high, %s." % [
				str(snappedf(DistanceLegend.metres_for_world(rise.height, WorldScaleRef.WU_PER_M), 0.1)),
				_where(rise.rect.get_center(), at, front)])
	if terrain.is_empty() and rivers.is_empty() and rises.is_empty():
		lines.append("- open everywhere.")
	return "\n".join(lines) + "\n"


static func _unit(u: Unit, at: Vector2, front: Vector2) -> String:
	var kind: String = ("horse" if u.is_cavalry else "foot") + (" who shoot" if u.is_ranged else "")
	return "%s: %d %s, morale %d, %s" % [
			u.unit_name, u.soldiers, kind, roundi(u.morale), _where(u.position, at, front)]


## Where `spot` lies for a man standing at `at` who faces `front`.
static func _where(spot: Vector2, at: Vector2, front: Vector2) -> String:
	var way: Vector2 = spot - at
	if way.length() < Unit.RADIUS:
		return "in the middle"
	var ahead: float = way.normalized().dot(front)
	# The y axis points down the screen, so a man's right hand is his front turned a quarter clockwise.
	var side: String = "to your right" if way.dot(front.rotated(PI / 2.0)) > 0.0 else "to your left"
	if absf(ahead) < BESIDE:
		return side
	var fore: String = "ahead" if ahead > 0.0 else "behind you"
	return fore if absf(ahead) > STRAIGHT else "%s and %s" % [fore, side]


static func _by_uid(a: Unit, b: Unit) -> bool:
	return a.uid < b.uid


static func _middle(units: Array) -> Vector2:
	var sum := Vector2.ZERO
	for u: Unit in units:
		sum += u.position
	return sum / maxi(units.size(), 1)


static func _front(units: Array) -> Vector2:
	var sum := Vector2.ZERO
	for u: Unit in units:
		sum += u.facing
	return sum.normalized() if sum.length() > 0.0 else Vector2.UP
